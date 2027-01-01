import CryptoKit
import Foundation

struct RimeFlowVoiceRuntimeAsset: Decodable, Equatable {
  let url: String
  let size: UInt64
  let sha256: String
  let sig: String
}

struct RimeFlowVoiceRuntimeManifest: Decodable, Equatable {
  let version: String
  let apiVersion: Int
  let platforms: [String: RimeFlowVoiceRuntimeAsset]

  enum CodingKeys: String, CodingKey {
    case version
    case apiVersion = "api_version"
    case platforms
  }

  func asset(for platform: String) throws -> RimeFlowVoiceRuntimeAsset {
    guard apiVersion == 1 else {
      throw RimeFlowVoiceError.invalidManifest("运行时不兼容")
    }
    guard let asset = platforms[platform] else {
      throw RimeFlowVoiceError.invalidManifest("缺少当前平台运行时")
    }
    try RimeFlowVoicePackageManager.validateRuntimeAsset(
      asset,
      allowInsecureLocal: false
    )
    return asset
  }

  func asset(
    for platform: String,
    allowInsecureLocal: Bool
  ) throws -> RimeFlowVoiceRuntimeAsset {
    guard apiVersion == 1 else {
      throw RimeFlowVoiceError.invalidManifest("运行时不兼容")
    }
    guard let asset = platforms[platform] else {
      throw RimeFlowVoiceError.invalidManifest("缺少当前平台运行时")
    }
    try RimeFlowVoicePackageManager.validateRuntimeAsset(
      asset,
      allowInsecureLocal: allowInsecureLocal
    )
    return asset
  }
}

struct RimeFlowVoiceModelRelease: Decodable, Equatable {
  let version: UInt32
  let size: UInt64
  let sha256: String
  let chunkSize: UInt64
  let chunks: [String]
  let notesZh: String?
  let notesEn: String?

  enum CodingKeys: String, CodingKey {
    case version
    case size
    case sha256
    case chunkSize = "chunk_size"
    case chunks
    case notesZh = "notes_zh"
    case notesEn = "notes_en"
  }

  func validate() throws {
    guard version > 0, size > 0, chunkSize > 0, !chunks.isEmpty,
          RimeFlowVoicePackageManager.isValidSHA256(sha256) else {
      throw RimeFlowVoiceError.invalidManifest("模型发布信息不完整")
    }
    let wholeChunks = size / chunkSize
    let expectedChunkCount = wholeChunks + (size % chunkSize == 0 ? 0 : 1)
    guard UInt64(chunks.count) == expectedChunkCount else {
      throw RimeFlowVoiceError.invalidManifest("模型分片数量与大小不一致")
    }
    for chunk in chunks where !RimeFlowVoicePackageManager.isSafeBasename(chunk) {
      throw RimeFlowVoiceError.invalidManifest("模型分片文件名不安全")
    }
  }
}

struct RimeFlowVoiceModelManifest: Decodable, Equatable {
  let schema: Int
  let models: [String: RimeFlowVoiceModelRelease]

  func release(for modelID: String) throws -> RimeFlowVoiceModelRelease {
    guard schema == 2 else {
      throw RimeFlowVoiceError.invalidManifest("模型清单版本不支持")
    }
    guard let release = models[modelID] else {
      throw RimeFlowVoiceError.invalidManifest("模型清单中没有所选模型")
    }
    try release.validate()
    return release
  }
}

struct RimeFlowVoiceInstallation: Equatable {
  let helperURL: URL
  let modelDirectory: URL
  let runtimeVersion: String
  let modelVersion: UInt32
  let modelID: String
  let isDevelopmentOverride: Bool
}

private enum RimeFlowVoiceFetchError: Error {
  case httpStatus(Int)
  case transport(Error)
  case invalidResponse
}

final class RimeFlowVoicePackageManager {
  static let shared = RimeFlowVoicePackageManager()
  private static let maximumConcurrentChunkDownloads = 6
  private static let downloadAttempts = 3
  private static let diskSpaceReserveBytes: UInt64 = 128 * 1024 * 1024

  static let defaultReleaseBaseURL =
    "https://github.com/tianwening/voice-core/releases/download/voice-artifacts/"
  static let requiredModelFiles = [
    "encoder.int8.onnx",
    "decoder.onnx",
    "joiner.int8.onnx",
    "encoder-epoch-99-avg-1.int8.onnx",
    "decoder-epoch-99-avg-1.onnx",
    "joiner-epoch-99-avg-1.int8.onnx",
    "tokens.txt",
    "bpe.model",
  ]

  private struct RuntimeActive: Codable {
    let version: String
    let apiVersion: Int
    let helper: String

    enum CodingKeys: String, CodingKey {
      case version
      case apiVersion = "api_version"
      case helper
    }
  }

  private struct InstalledModelMarker: Codable {
    let version: UInt32
    let sha256: String
    let modelID: String

    enum CodingKeys: String, CodingKey {
      case version
      case sha256
      case modelID = "model_id"
    }
  }

  private let dataRoot: URL
  private let releaseBaseURL: URL
  private let publicKeyBase64: String
  private let allowInsecureLocal: Bool
  private let availableDiskSpaceProvider: (URL) -> UInt64?
  private let queue = DispatchQueue(label: "io.github.tianwening.rimeflow.voice.packages")
  private let session: URLSession
  private let stateLock = NSLock()
  private var isInstalling = false
  private var cancelRequested = false
  private var activeTasks: [URLSessionDataTask] = []

  init(
    dataRoot: URL? = nil,
    releaseBaseURL: URL? = nil,
    publicKeyBase64: String = RimeFlowMinisignVerifier.releasePublicKeyBase64,
    allowInsecureLocal: Bool = false,
    availableDiskSpaceProvider: ((URL) -> UInt64?)? = nil,
    urlSession: URLSession? = nil
  ) {
    let environment = ProcessInfo.processInfo.environment
    if let override = environment["RIMEFLOW_VOICE_DATA_DIR"], !override.isEmpty {
      self.dataRoot = URL(fileURLWithPath: override, isDirectory: true)
    } else if let dataRoot {
      self.dataRoot = dataRoot
    } else {
      let support = FileManager.default.urls(
        for: .applicationSupportDirectory,
        in: .userDomainMask
      ).first ?? URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
      self.dataRoot = support.appendingPathComponent("RimeFlow/voice", isDirectory: true)
    }
    var localAllowed = allowInsecureLocal
    if let releaseBaseURL {
      self.releaseBaseURL = releaseBaseURL
    } else if let override = environment["RIMEFLOW_VOICE_RELEASE_BASE_URL"],
              let url = URL(string: override) {
      self.releaseBaseURL = url
      if url.scheme?.lowercased() != "https" {
        localAllowed = true
      }
    } else {
      self.releaseBaseURL = URL(string: Self.defaultReleaseBaseURL)!
    }
    self.publicKeyBase64 = publicKeyBase64
    self.allowInsecureLocal = localAllowed
    self.availableDiskSpaceProvider = availableDiskSpaceProvider ?? { url in
      Self.volumeAvailableCapacity(at: url)
    }
    if let urlSession {
      session = urlSession
    } else {
      let configuration = URLSessionConfiguration.ephemeral
      configuration.requestCachePolicy = .reloadIgnoringLocalAndRemoteCacheData
      configuration.timeoutIntervalForRequest = 120
      configuration.timeoutIntervalForResource = 300
      session = URLSession(configuration: configuration)
    }
  }

  var isDownloading: Bool {
    stateLock.lock()
    defer { stateLock.unlock() }
    return isInstalling
  }

  func currentInstallation() -> RimeFlowVoiceInstallation? {
    if let development = developmentInstallation() {
      return development
    }
    let runtimeRoot = dataRoot.appendingPathComponent("runtime", isDirectory: true)
    guard let active = readRuntimeActive(in: runtimeRoot),
          active.apiVersion == 1,
          isRuntimeVersion(active.version),
          let helperURL = resolveHelper(active.helper, under: runtimeRoot),
          FileManager.default.isExecutableFile(atPath: helperURL.path) else {
      return nil
    }
    let modelID = RimeFlowVoicePreferencesStore.shared.modelID
    let modelDirectory = dataRoot
      .appendingPathComponent("models", isDirectory: true)
      .appendingPathComponent(modelID, isDirectory: true)
    guard Self.modelFilesComplete(in: modelDirectory) else {
      return nil
    }
    let marker = readModelMarker(in: modelDirectory)
    return RimeFlowVoiceInstallation(
      helperURL: helperURL,
      modelDirectory: modelDirectory,
      runtimeVersion: active.version,
      modelVersion: marker?.version ?? 0,
      modelID: modelID,
      isDevelopmentOverride: false
    )
  }

  func downloadSizeBytes() -> UInt64 {
    installedSizeBytes()
  }

  func install(
    progress: @escaping (Double, String) -> Void,
    completion: @escaping (Result<RimeFlowVoiceInstallation, Error>) -> Void
  ) {
    queue.async { [self] in
      let result: Result<RimeFlowVoiceInstallation, Error> = Result {
        try performInstall(progress: progress)
      }
      stateLock.lock()
      isInstalling = false
      activeTasks.removeAll(keepingCapacity: false)
      stateLock.unlock()
      DispatchQueue.main.async {
        completion(result)
      }
    }
  }

  func cancelInstall() {
    stateLock.lock()
    cancelRequested = true
    let tasks = activeTasks
    stateLock.unlock()
    for task in tasks {
      task.cancel()
    }
  }

  func uninstall(completion: @escaping (Result<Void, Error>) -> Void) {
    queue.async { [self] in
      let result = Result {
        if FileManager.default.fileExists(atPath: dataRoot.path) {
          try FileManager.default.removeItem(at: dataRoot)
        }
      }
      DispatchQueue.main.async {
        completion(result)
      }
    }
  }

  static func validateRuntimeAsset(
    _ asset: RimeFlowVoiceRuntimeAsset,
    allowInsecureLocal: Bool = false
  ) throws {
    guard let url = URL(string: asset.url),
          isAllowedURL(url, allowInsecureLocal: allowInsecureLocal) else {
      throw RimeFlowVoiceError.invalidManifest("运行时地址不安全")
    }
    guard asset.size > 0, isValidSHA256(asset.sha256), !asset.sig.isEmpty else {
      throw RimeFlowVoiceError.invalidManifest("运行时资产信息不完整")
    }
  }

  static func isValidSHA256(_ value: String) -> Bool {
    value.count == 64 && value.unicodeScalars.allSatisfy {
      CharacterSet(charactersIn: "0123456789abcdefABCDEF").contains($0)
    }
  }

  static func isSafeBasename(_ value: String) -> Bool {
    !value.isEmpty
      && value != "."
      && value != ".."
      && !value.contains("/")
      && !value.contains("\\")
      && value.unicodeScalars.allSatisfy {
        CharacterSet(
          charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789._-"
        ).contains($0)
      }
  }

  static func modelFilesComplete(in directory: URL) -> Bool {
    requiredModelFiles.allSatisfy { name in
      let path = directory.appendingPathComponent(name)
      guard let values = try? path.resourceValues(
        forKeys: [.isRegularFileKey, .fileSizeKey]
      ) else {
        return false
      }
      return values.isRegularFile == true && (values.fileSize ?? 0) > 0
    }
  }

  static func estimatedRequiredDiskSpace(
    existingBytes: UInt64,
    downloadBytes: UInt64,
    reserveBytes: UInt64
  ) -> UInt64 {
    var required = existingBytes
    required = saturatingAdd(required, downloadBytes)
    required = saturatingAdd(required, downloadBytes)
    return saturatingAdd(required, reserveBytes)
  }

  private static func saturatingAdd(_ lhs: UInt64, _ rhs: UInt64) -> UInt64 {
    let (sum, overflow) = lhs.addingReportingOverflow(rhs)
    return overflow ? UInt64.max : sum
  }

  private static func formatBytes(_ bytes: UInt64) -> String {
    let formatter = ByteCountFormatter()
    formatter.allowedUnits = [.useMB, .useGB]
    formatter.countStyle = .file
    let clamped = min(bytes, UInt64(Int64.max))
    return formatter.string(fromByteCount: Int64(clamped))
  }

  private static func volumeAvailableCapacity(at url: URL) -> UInt64? {
    var probe = url
    let fileManager = FileManager.default
    while !fileManager.fileExists(atPath: probe.path) {
      let parent = probe.deletingLastPathComponent()
      if parent.path == probe.path {
        break
      }
      probe = parent
    }
    guard let values = try? probe.resourceValues(
      forKeys: [.volumeAvailableCapacityForImportantUsageKey, .volumeAvailableCapacityKey]
    ) else {
      return nil
    }
    if let important = values.volumeAvailableCapacityForImportantUsage, important > 0 {
      return UInt64(important)
    }
    if let capacity = values.volumeAvailableCapacity, capacity > 0 {
      return UInt64(capacity)
    }
    return nil
  }

  private func runtimeIsCurrent(_ manifest: RimeFlowVoiceRuntimeManifest) -> Bool {
    let runtimeRoot = dataRoot.appendingPathComponent("runtime", isDirectory: true)
    guard let active = readRuntimeActive(in: runtimeRoot),
          active.version == manifest.version,
          active.apiVersion == manifest.apiVersion,
          let helper = resolveHelper(active.helper, under: runtimeRoot),
          FileManager.default.isExecutableFile(atPath: helper.path) else {
      return false
    }
    return true
  }

  private func modelIsCurrent(
    release: RimeFlowVoiceModelRelease,
    modelID: String
  ) -> Bool {
    let destination = dataRoot
      .appendingPathComponent("models", isDirectory: true)
      .appendingPathComponent(modelID, isDirectory: true)
    guard Self.modelFilesComplete(in: destination),
          let marker = readModelMarker(in: destination),
          marker.version == release.version,
          marker.sha256.lowercased() == release.sha256.lowercased() else {
      return false
    }
    return true
  }

  private func developmentInstallation() -> RimeFlowVoiceInstallation? {
    let environment = ProcessInfo.processInfo.environment
    guard let helperPath = environment["RIMEFLOW_VOICE_HELPER_PATH"],
          let modelPath = environment["RIMEFLOW_VOICE_MODEL_DIR"],
          !helperPath.isEmpty,
          !modelPath.isEmpty else {
      return nil
    }
    let helperURL = URL(fileURLWithPath: helperPath)
    let modelDirectory = URL(fileURLWithPath: modelPath, isDirectory: true)
    guard FileManager.default.isExecutableFile(atPath: helperURL.path),
          Self.modelFilesComplete(in: modelDirectory) else {
      return nil
    }
    return RimeFlowVoiceInstallation(
      helperURL: helperURL,
      modelDirectory: modelDirectory,
      runtimeVersion: "dev",
      modelVersion: 0,
      modelID: RimeFlowVoicePreferencesStore.shared.modelID,
      isDevelopmentOverride: true
    )
  }

  private func performInstall(
    progress: @escaping (Double, String) -> Void
  ) throws -> RimeFlowVoiceInstallation {
    stateLock.lock()
    if isInstalling {
      stateLock.unlock()
      throw RimeFlowVoiceError.downloadFailed("语音包正在下载")
    }
    isInstalling = true
    cancelRequested = false
    stateLock.unlock()

    defer {
      // The public install wrapper clears the state as well; this keeps direct
      // test calls and early throws balanced.
    }

    let modelID = RimeFlowVoicePreferencesStore.shared.modelID
    guard modelID == "localx" else {
      throw RimeFlowVoiceError.invalidManifest("不支持的语音模型")
    }
    let platform = try Self.currentPlatformKey()
    report(progress, 0.02, "读取语音包清单")
    let runtimeManifestData = try fetchData(
      url: releaseBaseURL.appendingPathComponent("runtime-manifest.json")
    )
    let modelManifestData = try fetchData(
      url: releaseBaseURL.appendingPathComponent("model-manifest.json")
    )
    let modelSignatureData = try fetchData(
      url: releaseBaseURL.appendingPathComponent("model-manifest.json.sig")
    )
    guard let modelSignature = String(data: modelSignatureData, encoding: .utf8) else {
      throw RimeFlowVoiceError.invalidManifest("模型清单签名不是文本")
    }
    try RimeFlowMinisignVerifier.verify(
      data: modelManifestData,
      signature: modelSignature,
      publicKey: publicKeyBase64
    )
    let runtimeManifest = try JSONDecoder().decode(
      RimeFlowVoiceRuntimeManifest.self,
      from: runtimeManifestData
    )
    let runtimeAsset = try runtimeManifest.asset(
      for: platform,
      allowInsecureLocal: allowInsecureLocal
    )
    let modelManifest = try JSONDecoder().decode(
      RimeFlowVoiceModelManifest.self,
      from: modelManifestData
    )
    let modelRelease = try modelManifest.release(for: modelID)
    guard Self.isValidRuntimeVersion(runtimeManifest.version) else {
      throw RimeFlowVoiceError.invalidManifest("运行时版本号不安全")
    }
    let runtimeDownloadBytes = runtimeIsCurrent(runtimeManifest) ? 0 : runtimeAsset.size
    let modelDownloadBytes = modelIsCurrent(
      release: modelRelease,
      modelID: modelID
    ) ? 0 : modelRelease.size
    let downloadedBytes = Self.saturatingAdd(runtimeDownloadBytes, modelDownloadBytes)
    if downloadedBytes > 0, let available = availableDiskSpaceProvider(dataRoot) {
      let required = Self.estimatedRequiredDiskSpace(
        existingBytes: installedSizeBytes(),
        downloadBytes: downloadedBytes,
        reserveBytes: Self.diskSpaceReserveBytes
      )
      if available < required {
        throw RimeFlowVoiceError.insufficientDiskSpace(
          "需要约 \(Self.formatBytes(required))，当前可用 \(Self.formatBytes(available))"
        )
      }
    }

    try FileManager.default.createDirectory(
      at: dataRoot,
      withIntermediateDirectories: true,
      attributes: [.posixPermissions: 0o700]
    )
    try ensureRuntime(
      manifest: runtimeManifest,
      asset: runtimeAsset,
      progress: progress
    )
    try ensureModel(
      release: modelRelease,
      modelID: modelID,
      progress: progress
    )
    guard let installation = currentInstallation() else {
      throw RimeFlowVoiceError.invalidManifest("安装后的语音包不完整")
    }
    report(progress, 1.0, "语音包已就绪")
    return installation
  }

  private func ensureRuntime(
    manifest: RimeFlowVoiceRuntimeManifest,
    asset: RimeFlowVoiceRuntimeAsset,
    progress: @escaping (Double, String) -> Void
  ) throws {
    let runtimeRoot = dataRoot.appendingPathComponent("runtime", isDirectory: true)
    if runtimeIsCurrent(manifest) {
      return
    }
    guard let url = URL(string: asset.url) else {
      throw RimeFlowVoiceError.invalidManifest("运行时地址无效")
    }
    report(progress, 0.08, "下载离线语音运行时")
    let archiveData = try fetchData(url: url)
    guard UInt64(archiveData.count) == asset.size,
          Self.sha256Hex(archiveData) == asset.sha256.lowercased() else {
      throw RimeFlowVoiceError.checksumMismatch
    }
    try RimeFlowMinisignVerifier.verify(
      data: archiveData,
      signature: asset.sig,
      publicKey: publicKeyBase64
    )
    let tempRoot = try makeTemporaryDirectory(prefix: "runtime")
    defer { try? FileManager.default.removeItem(at: tempRoot) }
    let archiveURL = tempRoot.appendingPathComponent("runtime.tar.gz")
    try archiveData.write(to: archiveURL, options: .atomic)
    let extractedURL = tempRoot.appendingPathComponent("extracted", isDirectory: true)
    try extractTar(archiveURL, to: extractedURL, compressedWithBzip2: false)
    guard let helperURL = locateHelper(in: extractedURL),
          let relativeHelper = relativePath(of: helperURL, under: extractedURL) else {
      throw RimeFlowVoiceError.invalidManifest("运行时中缺少 voice-helper")
    }
    try FileManager.default.setAttributes(
      [.posixPermissions: 0o755],
      ofItemAtPath: helperURL.path
    )
    try validateRuntimeHelper(helperURL)
    let versionsRoot = runtimeRoot.appendingPathComponent("versions", isDirectory: true)
    try FileManager.default.createDirectory(
      at: versionsRoot,
      withIntermediateDirectories: true
    )
    let destination = versionsRoot.appendingPathComponent(
      manifest.version,
      isDirectory: true
    )
    let backup = versionsRoot.appendingPathComponent(
      ".backup-\(UUID().uuidString)",
      isDirectory: true
    )
    let hadOld = FileManager.default.fileExists(atPath: destination.path)
    if hadOld {
      try FileManager.default.moveItem(at: destination, to: backup)
    }
    do {
      try FileManager.default.moveItem(at: extractedURL, to: destination)
      let helperRelative = "versions/\(manifest.version)/\(relativeHelper)"
      let active = RuntimeActive(
        version: manifest.version,
        apiVersion: manifest.apiVersion,
        helper: helperRelative
      )
      let activeData = try JSONEncoder().encode(active)
      try activeData.write(
        to: runtimeRoot.appendingPathComponent("active.json"),
        options: .atomic
      )
      if hadOld {
        try? FileManager.default.removeItem(at: backup)
      }
      removeObsoleteRuntimeVersions(
        in: versionsRoot,
        keeping: manifest.version
      )
    } catch {
      if hadOld, !FileManager.default.fileExists(atPath: destination.path) {
        try? FileManager.default.moveItem(at: backup, to: destination)
      }
      throw error
    }
  }

  private func validateRuntimeHelper(_ helperURL: URL) throws {
    let process = Process()
    process.executableURL = helperURL
    process.arguments = ["--self-check"]
    let outputPipe = Pipe()
    let errorPipe = Pipe()
    process.standardOutput = outputPipe
    process.standardError = errorPipe
    let done = DispatchSemaphore(value: 0)
    process.terminationHandler = { _ in done.signal() }
    do {
      try process.run()
    } catch {
      throw RimeFlowVoiceError.helperFailed("无法启动运行时自检")
    }
    if done.wait(timeout: .now() + 15) == .timedOut {
      process.terminate()
      _ = done.wait(timeout: .now() + 2)
      throw RimeFlowVoiceError.helperFailed("运行时自检超时")
    }
    let output = outputPipe.fileHandleForReading.readDataToEndOfFile()
    guard process.terminationStatus == 0 else {
      let detail = String(decoding: output, as: UTF8.self)
        .trimmingCharacters(in: .whitespacesAndNewlines)
      throw RimeFlowVoiceError.helperFailed(
        detail.isEmpty ? "运行时自检失败" : "运行时自检失败：\(detail)"
      )
    }
    guard let info = try? JSONSerialization.jsonObject(with: output) as? [String: Any],
          let apiVersion = (info["api_version"] as? NSNumber)?.intValue,
          apiVersion == 1,
          let capabilities = info["capabilities"] as? [String],
          capabilities.contains("asr.online"),
          capabilities.contains("asr.offline") else {
      throw RimeFlowVoiceError.helperFailed("运行时不兼容当前语音协议")
    }
  }

  private func removeObsoleteRuntimeVersions(in versionsRoot: URL, keeping version: String) {
    guard let entries = try? FileManager.default.contentsOfDirectory(
      at: versionsRoot,
      includingPropertiesForKeys: nil,
      options: []
    ) else {
      return
    }
    for entry in entries where entry.lastPathComponent != version {
      try? FileManager.default.removeItem(at: entry)
    }
  }

  private func ensureModel(
    release: RimeFlowVoiceModelRelease,
    modelID: String,
    progress: @escaping (Double, String) -> Void
  ) throws {
    let modelsRoot = dataRoot.appendingPathComponent("models", isDirectory: true)
    let destination = modelsRoot.appendingPathComponent(modelID, isDirectory: true)
    if modelIsCurrent(release: release, modelID: modelID) {
      return
    }
    guard let maximumChunkSize = Int(exactly: release.chunkSize),
          maximumChunkSize > 0,
          maximumChunkSize <= 128 * 1024 * 1024 else {
      throw RimeFlowVoiceError.invalidManifest("模型分片大小无效")
    }
    cleanupStaleModelCaches(keepingSHA256: release.sha256.lowercased())
    let tempRoot = try makeModelCacheDirectory(sha256: release.sha256.lowercased())
    do {
      try installModel(
        release: release,
        modelID: modelID,
        modelsRoot: modelsRoot,
        destination: destination,
        tempRoot: tempRoot,
        maximumChunkSize: maximumChunkSize,
        progress: progress
      )
      try? FileManager.default.removeItem(at: tempRoot)
    } catch {
      if !Self.shouldRetainModelCache(after: error) {
        try? FileManager.default.removeItem(at: tempRoot)
      }
      throw error
    }
  }

  private func installModel(
    release: RimeFlowVoiceModelRelease,
    modelID: String,
    modelsRoot: URL,
    destination: URL,
    tempRoot: URL,
    maximumChunkSize: Int,
    progress: @escaping (Double, String) -> Void
  ) throws {
    let packageURL = tempRoot.appendingPathComponent("model.tar.bz2")
    let totalChunks = release.chunks.count
    let chunksRoot = tempRoot.appendingPathComponent("chunks", isDirectory: true)
    try FileManager.default.createDirectory(
      at: chunksRoot,
      withIntermediateDirectories: true
    )
    let workerQueue = OperationQueue()
    workerQueue.name = "io.github.tianwening.rimeflow.voice.package-chunks"
    workerQueue.maxConcurrentOperationCount = Self.maximumConcurrentChunkDownloads
    workerQueue.qualityOfService = .utility
    let errorLock = NSLock()
    let progressLock = NSLock()
    var firstError: Error?
    var completedChunks = 0
    report(progress, 0.2, "下载离线模型 0/\(totalChunks)")
    for (index, chunk) in release.chunks.enumerated() {
      guard let expectedSize = Self.expectedChunkSize(for: release, index: index) else {
        throw RimeFlowVoiceError.invalidManifest("模型分片大小无效")
      }
      let partURL = chunksRoot.appendingPathComponent(
        String(format: "%04d.part", index)
      )
      let existingSize = (try? partURL.resourceValues(forKeys: [.fileSizeKey]))?
        .fileSize
      if existingSize == expectedSize {
        progressLock.lock()
        completedChunks += 1
        let completed = completedChunks
        progressLock.unlock()
        let fraction = Double(completed) / Double(max(1, totalChunks))
        report(
          progress,
          0.2 + fraction * 0.55,
          "下载离线模型 \(completed)/\(totalChunks)"
        )
        continue
      }
      workerQueue.addOperation { [self] in
        errorLock.lock()
        let alreadyFailed = firstError != nil
        errorLock.unlock()
        if alreadyFailed {
          return
        }
        do {
          try self.checkCancellation()
          let data = try self.fetchData(
            url: self.releaseBaseURL.appendingPathComponent(chunk)
          )
          guard data.count == expectedSize else {
            throw RimeFlowVoiceError.checksumMismatch
          }
          try data.write(to: partURL, options: .atomic)
          progressLock.lock()
          completedChunks += 1
          let completed = completedChunks
          progressLock.unlock()
          let fraction = Double(completed) / Double(max(1, totalChunks))
          self.report(
            progress,
            0.2 + fraction * 0.55,
            "下载离线模型 \(completed)/\(totalChunks)"
          )
        } catch {
          errorLock.lock()
          if firstError == nil {
            firstError = error
          }
          errorLock.unlock()
        }
      }
    }
    workerQueue.waitUntilAllOperationsAreFinished()
    try checkCancellation()
    if let firstError {
      throw firstError
    }

    try? FileManager.default.removeItem(at: packageURL)
    FileManager.default.createFile(atPath: packageURL.path, contents: nil)
    let output = try FileHandle(forWritingTo: packageURL)
    defer { try? output.close() }
    for index in 0..<totalChunks {
      let partURL = chunksRoot.appendingPathComponent(
        String(format: "%04d.part", index)
      )
      let input = try FileHandle(forReadingFrom: partURL)
      while let chunk = try input.read(upToCount: 1 << 20), !chunk.isEmpty {
        try output.write(contentsOf: chunk)
      }
      try input.close()
    }
    try output.synchronize()
    try output.close()
    let packageSize = try packageURL.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
    guard UInt64(packageSize) == release.size else {
      throw RimeFlowVoiceError.checksumMismatch
    }
    report(progress, 0.8, "校验离线模型")
    guard try Self.sha256Hex(fileAt: packageURL) == release.sha256.lowercased() else {
      throw RimeFlowVoiceError.checksumMismatch
    }
    let extractedURL = tempRoot.appendingPathComponent("extracted", isDirectory: true)
    try? FileManager.default.removeItem(at: extractedURL)
    try extractTar(packageURL, to: extractedURL, compressedWithBzip2: true)
    guard let modelRoot = locateModelRoot(in: extractedURL) else {
      throw RimeFlowVoiceError.invalidManifest("模型包缺少必要文件")
    }
    let marker = InstalledModelMarker(
      version: release.version,
      sha256: release.sha256.lowercased(),
      modelID: modelID
    )
    let markerData = try JSONEncoder().encode(marker)
    try markerData.write(
      to: modelRoot.appendingPathComponent("installed.json"),
      options: .atomic
    )
    try FileManager.default.createDirectory(
      at: modelsRoot,
      withIntermediateDirectories: true
    )
    let backup = modelsRoot.appendingPathComponent(
      ".backup-\(UUID().uuidString)",
      isDirectory: true
    )
    let hadOld = FileManager.default.fileExists(atPath: destination.path)
    if hadOld {
      try FileManager.default.moveItem(at: destination, to: backup)
    }
    do {
      try FileManager.default.moveItem(at: modelRoot, to: destination)
      if hadOld {
        try? FileManager.default.removeItem(at: backup)
      }
    } catch {
      if hadOld, !FileManager.default.fileExists(atPath: destination.path) {
        try? FileManager.default.moveItem(at: backup, to: destination)
      }
      throw error
    }
  }

  private static func expectedChunkSize(
    for release: RimeFlowVoiceModelRelease,
    index: Int
  ) -> Int? {
    let (offset, overflow) = release.chunkSize.multipliedReportingOverflow(
      by: UInt64(index)
    )
    guard !overflow, offset < release.size else {
      return nil
    }
    let remaining = release.size - offset
    return Int(exactly: min(release.chunkSize, remaining))
  }

  private static func shouldRetainModelCache(after error: Error) -> Bool {
    if error is CancellationError {
      return true
    }
    if let voiceError = error as? RimeFlowVoiceError,
       case .downloadFailed = voiceError {
      return true
    }
    return false
  }

  private func makeModelCacheDirectory(sha256: String) throws -> URL {
    let tmpRoot = dataRoot.appendingPathComponent("tmp", isDirectory: true)
    try FileManager.default.createDirectory(
      at: tmpRoot,
      withIntermediateDirectories: true
    )
    let directory = tmpRoot.appendingPathComponent(
      "model-\(sha256)",
      isDirectory: true
    )
    try FileManager.default.createDirectory(
      at: directory,
      withIntermediateDirectories: true
    )
    return directory
  }

  private func cleanupStaleModelCaches(keepingSHA256 sha256: String) {
    let tmpRoot = dataRoot.appendingPathComponent("tmp", isDirectory: true)
    guard let entries = try? FileManager.default.contentsOfDirectory(
      at: tmpRoot,
      includingPropertiesForKeys: nil,
      options: []
    ) else {
      return
    }
    let keep = "model-\(sha256)"
    for entry in entries
    where entry.lastPathComponent.hasPrefix("model-")
      && entry.lastPathComponent != keep {
      try? FileManager.default.removeItem(at: entry)
    }
  }

  private func fetchData(url: URL) throws -> Data {
    guard Self.isAllowedURL(url, allowInsecureLocal: allowInsecureLocal) else {
      throw RimeFlowVoiceError.invalidManifest("只允许 HTTPS 下载")
    }
    if url.isFileURL {
      try checkCancellation()
      return try Data(contentsOf: url)
    }
    var lastError: Error?
    for attempt in 0..<Self.downloadAttempts {
      try checkCancellation()
      do {
        return try fetchDataOnce(url: url)
      } catch {
        let mapped: Error
        let retryable: Bool
        switch error {
        case let RimeFlowVoiceFetchError.httpStatus(status):
          mapped = RimeFlowVoiceError.downloadFailed("HTTP \(status)")
          retryable = status == 408 || status == 429 || (500...599).contains(status)
        case let RimeFlowVoiceFetchError.transport(underlying):
          mapped = RimeFlowVoiceError.downloadFailed(underlying.localizedDescription)
          retryable = Self.isRetryableTransportError(underlying)
        case RimeFlowVoiceFetchError.invalidResponse:
          mapped = RimeFlowVoiceError.downloadFailed("响应为空")
          retryable = false
        default:
          mapped = error
          retryable = false
        }
        lastError = mapped
        guard retryable, attempt + 1 < Self.downloadAttempts else {
          throw mapped
        }
        try waitBeforeRetry(attempt: attempt)
      }
    }
    throw lastError ?? RimeFlowVoiceError.downloadFailed("未知错误")
  }

  private func fetchDataOnce(url: URL) throws -> Data {
    let semaphore = DispatchSemaphore(value: 0)
    var result: Result<Data, RimeFlowVoiceFetchError> = .failure(.invalidResponse)
    let task = session.dataTask(with: url) { data, response, error in
      defer { semaphore.signal() }
      if let error {
        result = .failure(.transport(error))
        return
      }
      if let http = response as? HTTPURLResponse,
         !(200..<300).contains(http.statusCode) {
        result = .failure(.httpStatus(http.statusCode))
        return
      }
      guard let data else {
        result = .failure(.invalidResponse)
        return
      }
      result = .success(data)
    }
    stateLock.lock()
    if cancelRequested {
      stateLock.unlock()
      throw CancellationError()
    }
    activeTasks.append(task)
    stateLock.unlock()
    task.resume()
    semaphore.wait()
    stateLock.lock()
    activeTasks.removeAll { $0 === task }
    stateLock.unlock()
    try checkCancellation()
    return try result.get()
  }

  private func waitBeforeRetry(attempt: Int) throws {
    let delay = Double(250 << attempt) / 1000.0
    let deadline = Date().addingTimeInterval(delay)
    while Date() < deadline {
      try checkCancellation()
      Thread.sleep(forTimeInterval: 0.05)
    }
  }

  private static func isRetryableTransportError(_ error: Error) -> Bool {
    guard let urlError = error as? URLError else {
      return false
    }
    switch urlError.code {
    case .timedOut,
         .networkConnectionLost,
         .cannotConnectToHost,
         .cannotFindHost,
         .dnsLookupFailed,
         .notConnectedToInternet,
         .internationalRoamingOff,
         .callIsActive,
         .dataNotAllowed:
      return true
    default:
      return false
    }
  }

  private func extractTar(
    _ archive: URL,
    to destination: URL,
    compressedWithBzip2: Bool
  ) throws {
    let flag = compressedWithBzip2 ? "-tjf" : "-tzf"
    let listing = try runTar([flag, archive.path])
    for line in listing.split(whereSeparator: \.isNewline) {
      try Self.validateArchivePath(String(line))
    }
    try FileManager.default.createDirectory(
      at: destination,
      withIntermediateDirectories: true
    )
    let extractFlag = compressedWithBzip2 ? "-xjf" : "-xzf"
    _ = try runTar([
      extractFlag,
      archive.path,
      "-C",
      destination.path,
      "--no-same-owner",
    ])
  }

  private func runTar(_ arguments: [String]) throws -> String {
    let process = Process()
    process.executableURL = URL(fileURLWithPath: "/usr/bin/tar")
    process.arguments = arguments
    let outputPipe = Pipe()
    let errorPipe = Pipe()
    process.standardOutput = outputPipe
    process.standardError = errorPipe
    try process.run()
    process.waitUntilExit()
    let output = outputPipe.fileHandleForReading.readDataToEndOfFile()
    let error = errorPipe.fileHandleForReading.readDataToEndOfFile()
    guard process.terminationStatus == 0 else {
      let detail = String(data: error, encoding: .utf8)?
        .trimmingCharacters(in: .whitespacesAndNewlines) ?? "tar 失败"
      throw RimeFlowVoiceError.invalidManifest(detail)
    }
    return String(decoding: output, as: UTF8.self)
  }

  private func locateHelper(in root: URL) -> URL? {
    var fallback: URL?
    let keys: [URLResourceKey] = [.isRegularFileKey, .nameKey]
    guard let enumerator = FileManager.default.enumerator(
      at: root,
      includingPropertiesForKeys: keys
    ) else {
      return nil
    }
    for case let fileURL as URL in enumerator {
      guard let values = try? fileURL.resourceValues(forKeys: Set(keys)),
            values.isRegularFile == true else {
        continue
      }
      if values.name == "voice-helper" {
        return fileURL
      }
      if values.name?.hasSuffix("sherpa-helper") == true {
        fallback = fileURL
      }
    }
    return fallback
  }

  private func locateModelRoot(in root: URL) -> URL? {
    if Self.modelFilesComplete(in: root) {
      return root
    }
    let keys: [URLResourceKey] = [.isDirectoryKey]
    guard let enumerator = FileManager.default.enumerator(
      at: root,
      includingPropertiesForKeys: keys,
      options: [.skipsHiddenFiles]
    ) else {
      return nil
    }
    for case let directory as URL in enumerator {
      guard (try? directory.resourceValues(forKeys: [.isDirectoryKey]))?
        .isDirectory == true else {
        continue
      }
      if Self.modelFilesComplete(in: directory) {
        return directory
      }
    }
    return nil
  }

  private func relativePath(of file: URL, under root: URL) -> String? {
    let rootPath = root.standardizedFileURL.path
    let filePath = file.standardizedFileURL.path
    let prefix = rootPath.hasSuffix("/") ? rootPath : rootPath + "/"
    guard filePath.hasPrefix(prefix) else {
      return nil
    }
    return String(filePath.dropFirst(prefix.count))
  }

  private func resolveHelper(_ relative: String, under root: URL) -> URL? {
    let candidate = root.appendingPathComponent(relative).standardizedFileURL
    guard let relative = relativePath(of: candidate, under: root),
          !relative.isEmpty,
          !relative.split(separator: "/").contains(".."),
          FileManager.default.isExecutableFile(atPath: candidate.path) else {
      return nil
    }
    return candidate
  }

  private func readRuntimeActive(in runtimeRoot: URL) -> RuntimeActive? {
    let path = runtimeRoot.appendingPathComponent("active.json")
    guard let data = try? Data(contentsOf: path) else {
      return nil
    }
    return try? JSONDecoder().decode(RuntimeActive.self, from: data)
  }

  private func readModelMarker(in directory: URL) -> InstalledModelMarker? {
    let path = directory.appendingPathComponent("installed.json")
    guard let data = try? Data(contentsOf: path) else {
      return nil
    }
    return try? JSONDecoder().decode(InstalledModelMarker.self, from: data)
  }

  private func makeTemporaryDirectory(prefix: String) throws -> URL {
    let root = dataRoot.appendingPathComponent("tmp", isDirectory: true)
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    let directory = root.appendingPathComponent(
      "\(prefix)-\(UUID().uuidString)",
      isDirectory: true
    )
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    return directory
  }

  private func installedSizeBytes() -> UInt64 {
    guard FileManager.default.fileExists(atPath: dataRoot.path),
          let enumerator = FileManager.default.enumerator(
            at: dataRoot,
            includingPropertiesForKeys: [.fileSizeKey]
          ) else {
      return 0
    }
    var total: UInt64 = 0
    for case let file as URL in enumerator {
      let size = (try? file.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
      total &+= UInt64(max(0, size))
    }
    return total
  }

  private func checkCancellation() throws {
    stateLock.lock()
    let cancelled = cancelRequested
    stateLock.unlock()
    if cancelled {
      throw CancellationError()
    }
  }

  private func report(
    _ progress: @escaping (Double, String) -> Void,
    _ value: Double,
    _ message: String
  ) {
    let clamped = min(1, max(0, value))
    DispatchQueue.main.async {
      progress(clamped, message)
    }
  }

  private static func currentPlatformKey() throws -> String {
    #if arch(arm64)
    return "darwin-arm64"
    #elseif arch(x86_64)
    return "darwin-x64"
    #else
    throw RimeFlowVoiceError.unsupportedPlatform
    #endif
  }

  private static func isAllowedURL(
    _ url: URL,
    allowInsecureLocal: Bool
  ) -> Bool {
    if url.scheme?.lowercased() == "https" {
      return true
    }
    guard allowInsecureLocal else {
      return false
    }
    if url.isFileURL {
      return true
    }
    guard url.scheme?.lowercased() == "http", let host = url.host?.lowercased() else {
      return false
    }
    return host == "127.0.0.1" || host == "localhost"
  }

  private static func sha256Hex(_ data: Data) -> String {
    SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
  }

  private static func sha256Hex(fileAt url: URL) throws -> String {
    let handle = try FileHandle(forReadingFrom: url)
    defer { try? handle.close() }
    var hasher = SHA256()
    while true {
      let chunk = try handle.read(upToCount: 1 << 20) ?? Data()
      if chunk.isEmpty {
        break
      }
      hasher.update(data: chunk)
    }
    return hasher.finalize().map { String(format: "%02x", $0) }.joined()
  }

  private static func validateArchivePath(_ raw: String) throws {
    let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmed.isEmpty, !trimmed.hasPrefix("/") else {
      throw RimeFlowVoiceError.archiveUnsafe
    }
    for component in trimmed.split(separator: "/", omittingEmptySubsequences: false) {
      if component == ".." {
        throw RimeFlowVoiceError.archiveUnsafe
      }
    }
  }

  private static func isValidRuntimeVersion(_ value: String) -> Bool {
    !value.isEmpty
      && value != "."
      && value != ".."
      && !value.contains("/")
      && !value.contains("\\")
  }

  private func isRuntimeVersion(_ value: String) -> Bool {
    Self.isValidRuntimeVersion(value)
  }
}
