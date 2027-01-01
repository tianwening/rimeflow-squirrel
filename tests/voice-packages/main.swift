import CryptoKit
import Foundation

final class StubURLProtocol: URLProtocol {
  struct Stub {
    let status: Int
    let body: Data
    let delay: TimeInterval
  }

  static let lock = NSLock()
  static var responses: [String: Stub] = [:]
  static var failuresRemaining: [String: Int] = [:]
  static var requestCounts: [String: Int] = [:]
  static var activeRequests = 0
  static var maximumActiveRequests = 0

  private let stateLock = NSLock()
  private var stopped = false

  static func reset(
    responses: [String: Stub],
    failuresRemaining: [String: Int] = [:]
  ) {
    lock.lock()
    self.responses = responses
    self.failuresRemaining = failuresRemaining
    requestCounts = [:]
    activeRequests = 0
    maximumActiveRequests = 0
    lock.unlock()
  }

  static func requestCountsSnapshot() -> [String: Int] {
    lock.lock()
    defer { lock.unlock() }
    return requestCounts
  }

  override class func canInit(with request: URLRequest) -> Bool {
    true
  }

  override class func canonicalRequest(for request: URLRequest) -> URLRequest {
    request
  }

  override func startLoading() {
    guard let url = request.url else {
      client?.urlProtocol(self, didFailWithError: URLError(.badURL))
      return
    }
    let key = url.lastPathComponent
    Self.lock.lock()
    Self.requestCounts[key, default: 0] += 1
    Self.activeRequests += 1
    Self.maximumActiveRequests = max(Self.maximumActiveRequests, Self.activeRequests)
    let status: Int
    let body: Data
    let delay: TimeInterval
    if let remaining = Self.failuresRemaining[key], remaining > 0 {
      Self.failuresRemaining[key] = remaining - 1
      status = 503
      body = Data("retry".utf8)
      delay = Self.responses[key]?.delay ?? 0
    } else if let stub = Self.responses[key] {
      status = stub.status
      body = stub.body
      delay = stub.delay
    } else {
      status = 404
      body = Data("missing".utf8)
      delay = 0
    }
    Self.lock.unlock()

    DispatchQueue.global().asyncAfter(deadline: .now() + delay) { [self] in
      stateLock.lock()
      let isStopped = stopped
      stateLock.unlock()
      if isStopped {
        finishActive()
        return
      }
      let response = HTTPURLResponse(
        url: url,
        statusCode: status,
        httpVersion: "HTTP/1.1",
        headerFields: [
          "Content-Length": "\(body.count)",
          "Content-Type": "application/octet-stream",
        ]
      )!
      client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
      if !body.isEmpty {
        client?.urlProtocol(self, didLoad: body)
      }
      client?.urlProtocolDidFinishLoading(self)
      finishActive()
    }
  }

  override func stopLoading() {
    stateLock.lock()
    stopped = true
    stateLock.unlock()
  }

  private func finishActive() {
    Self.lock.lock()
    Self.activeRequests = max(0, Self.activeRequests - 1)
    Self.lock.unlock()
  }
}

func check(_ condition: @autoclosure () -> Bool, _ message: String) {
  guard condition() else {
    fatalError("FAILED: \(message)")
  }
  print("PASS: \(message)")
}

func sha256Hex(_ data: Data) -> String {
  SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
}

func runTar(_ arguments: [String]) throws {
  let process = Process()
  process.executableURL = URL(fileURLWithPath: "/usr/bin/tar")
  process.arguments = arguments
  let pipe = Pipe()
  process.standardError = pipe
  try process.run()
  process.waitUntilExit()
  guard process.terminationStatus == 0 else {
    let message = String(
      decoding: pipe.fileHandleForReading.readDataToEndOfFile(),
      as: UTF8.self
    )
    fatalError("tar failed: \(message)")
  }
}

func waitForMainQueue<T>(
  _ start: (@escaping (T) -> Void) -> Void
) -> T {
  let semaphore = DispatchSemaphore(value: 0)
  var value: T?
  start { result in
    value = result
    semaphore.signal()
  }
  let deadline = Date().addingTimeInterval(90)
  while semaphore.wait(timeout: .now() + 0.02) == .timedOut {
    if Date() > deadline {
      fatalError("timed out waiting for package manager")
    }
    RunLoop.main.run(until: Date().addingTimeInterval(0.01))
  }
  RunLoop.main.run(until: Date().addingTimeInterval(0.01))
  guard let value else {
    fatalError("missing completion value")
  }
  return value
}

struct TestSigner {
  let privateKey = Curve25519.Signing.PrivateKey()
  let keyID = Data([9, 8, 7, 6, 5, 4, 3, 2])

  var publicKeyBase64: String {
    let record = Data("Ed".utf8) + keyID + privateKey.publicKey.rawRepresentation
    let text =
      "untrusted comment: package test public key\n"
      + record.base64EncodedString()
      + "\n"
    return Data(text.utf8).base64EncodedString()
  }

  func signature(for data: Data) throws -> String {
    let prehashed = RimeFlowMinisignVerifier.blake2b512(data)
    let signature = try privateKey.signature(for: prehashed)
    let record = Data("ED".utf8) + keyID + signature
    let trustedComment = "timestamp:1\tfile:voice-test"
    let global = try privateKey.signature(
      for: signature + Data(trustedComment.utf8)
    )
    let text = """
    untrusted comment: package test signature
    \(record.base64EncodedString())
    trusted comment: \(trustedComment)
    \(global.base64EncodedString())
    """
    return Data(text.utf8).base64EncodedString()
  }
}

let fileManager = FileManager.default
let root = fileManager.temporaryDirectory.appendingPathComponent(
  "rimeflow-voice-package-test-\(UUID().uuidString)",
  isDirectory: true
)
try fileManager.createDirectory(at: root, withIntermediateDirectories: true)
defer {
  try? fileManager.removeItem(at: root)
}

let modelSource = root.appendingPathComponent("model-src", isDirectory: true)
try fileManager.createDirectory(at: modelSource, withIntermediateDirectories: true)
for name in RimeFlowVoicePackageManager.requiredModelFiles {
  let file = modelSource.appendingPathComponent(name)
  try Data("test-\(name)".utf8).write(to: file)
}
let modelArchive = root.appendingPathComponent("model.tar.bz2")
try runTar(["-cjf", modelArchive.path, "-C", modelSource.path, "."])

let runtimeSource = root.appendingPathComponent("runtime-src", isDirectory: true)
let runtimeBin = runtimeSource.appendingPathComponent("bin", isDirectory: true)
try fileManager.createDirectory(at: runtimeBin, withIntermediateDirectories: true)
let helper = runtimeBin.appendingPathComponent("voice-helper")
let helperScript = """
#!/bin/sh
printf '%s\\n' '{"api_version":1,"capabilities":["asr.online","asr.offline"]}'
"""
try Data(helperScript.utf8).write(to: helper)
try fileManager.setAttributes([.posixPermissions: 0o755], ofItemAtPath: helper.path)
let runtimeArchive = root.appendingPathComponent("runtime.tar.gz")
try runTar(["-czf", runtimeArchive.path, "-C", runtimeSource.path, "."])

let releaseRoot = root.appendingPathComponent("release", isDirectory: true)
try fileManager.createDirectory(at: releaseRoot, withIntermediateDirectories: true)
let modelArchiveData = try Data(contentsOf: modelArchive)
let runtimeArchiveData = try Data(contentsOf: runtimeArchive)
let signer = TestSigner()

let chunkSize = max(1, (modelArchiveData.count + 2) / 3)
var chunkNames: [String] = []
var chunkOffset = 0
var chunkIndex = 0
while chunkOffset < modelArchiveData.count {
  let end = min(modelArchiveData.count, chunkOffset + chunkSize)
  let name = String(format: "localx.chunk%03d", chunkIndex)
  let partData = modelArchiveData.subdata(in: chunkOffset..<end)
  try partData.write(
    to: releaseRoot.appendingPathComponent(name),
    options: .atomic
  )
  chunkNames.append(name)
  chunkIndex += 1
  chunkOffset = end
}
check(chunkNames.count == 3, "synthetic model is split into three chunks")

let modelManifestObject: [String: Any] = [
  "schema": 2,
  "models": [
    "localx": [
      "version": 1,
      "size": modelArchiveData.count,
      "sha256": sha256Hex(modelArchiveData),
      "chunk_size": chunkSize,
      "chunks": chunkNames,
    ],
  ],
]
let modelManifest = try JSONSerialization.data(
  withJSONObject: modelManifestObject,
  options: [.sortedKeys]
)
let modelSignature = try signer.signature(for: modelManifest)
try modelManifest.write(to: releaseRoot.appendingPathComponent("model-manifest.json"))
try Data(modelSignature.utf8).write(
  to: releaseRoot.appendingPathComponent("model-manifest.json.sig")
)

let platform: String
#if arch(arm64)
platform = "darwin-arm64"
#else
platform = "darwin-x64"
#endif
let runtimeManifestObject: [String: Any] = [
  "version": "2.0.0-test",
  "api_version": 1,
  "platforms": [
    platform: [
      "url": runtimeArchive.absoluteString,
      "size": runtimeArchiveData.count,
      "sha256": sha256Hex(runtimeArchiveData),
      "sig": try signer.signature(for: runtimeArchiveData),
    ],
  ],
]
let runtimeManifest = try JSONSerialization.data(
  withJSONObject: runtimeManifestObject,
  options: [.sortedKeys]
)
try runtimeManifest.write(
  to: releaseRoot.appendingPathComponent("runtime-manifest.json")
)

let dataRoot = root.appendingPathComponent("app-data", isDirectory: true)
let manager = RimeFlowVoicePackageManager(
  dataRoot: dataRoot,
  releaseBaseURL: releaseRoot,
  publicKeyBase64: signer.publicKeyBase64,
  allowInsecureLocal: true
)

let installResult = waitForMainQueue {
  (completion: @escaping (Result<RimeFlowVoiceInstallation, Error>) -> Void) in
  manager.install(progress: { _, _ in }, completion: completion)
}
let installation: RimeFlowVoiceInstallation
switch installResult {
case let .success(value):
  installation = value
case let .failure(error):
  fatalError("install failed: \(error.localizedDescription)")
}
check(installation.runtimeVersion == "2.0.0-test", "runtime version is installed")
check(installation.modelVersion == 1, "model version is installed")
check(installation.modelID == "localx", "model id is installed")
check(
  fileManager.isExecutableFile(atPath: installation.helperURL.path),
  "installed helper is executable"
)
check(
  RimeFlowVoicePackageManager.modelFilesComplete(in: installation.modelDirectory),
  "installed model has every required file"
)
check(manager.currentInstallation() == installation, "installation is discovered")

let uninstallResult = waitForMainQueue {
  (completion: @escaping (Result<Void, Error>) -> Void) in
  manager.uninstall(completion: completion)
}
switch uninstallResult {
case .success:
  print("PASS: package uninstall completes")
case let .failure(error):
  fatalError("uninstall failed: \(error.localizedDescription)")
}
check(!fileManager.fileExists(atPath: dataRoot.path), "uninstall removes data root")
check(manager.currentInstallation() == nil, "uninstall clears installation")

try Data("tampered".utf8).write(
  to: releaseRoot.appendingPathComponent("model-manifest.json")
)
let tamperedResult = waitForMainQueue {
  (completion: @escaping (Result<RimeFlowVoiceInstallation, Error>) -> Void) in
  manager.install(progress: { _, _ in }, completion: completion)
}
switch tamperedResult {
case .success:
  fatalError("tampered model manifest should not install")
case .failure:
  print("PASS: tampered model manifest is rejected")
}

let httpChunkTarget = 12
let httpChunkSize = max(1, (modelArchiveData.count + httpChunkTarget - 1) / httpChunkTarget)
var httpChunkNames: [String] = []
var httpChunks: [String: Data] = [:]
var httpChunkOffset = 0
var httpChunkIndex = 0
while httpChunkOffset < modelArchiveData.count {
  let end = min(modelArchiveData.count, httpChunkOffset + httpChunkSize)
  let name = String(format: "localx.chunk%03d", httpChunkIndex)
  httpChunkNames.append(name)
  httpChunks[name] = modelArchiveData.subdata(in: httpChunkOffset..<end)
  httpChunkOffset = end
  httpChunkIndex += 1
}
check(httpChunkNames.count > 6, "HTTP fixture has enough chunks")

let httpModelManifestObject: [String: Any] = [
  "schema": 2,
  "models": [
    "localx": [
      "version": 2,
      "size": modelArchiveData.count,
      "sha256": sha256Hex(modelArchiveData),
      "chunk_size": httpChunkSize,
      "chunks": httpChunkNames,
    ],
  ],
]
let httpModelManifest = try JSONSerialization.data(
  withJSONObject: httpModelManifestObject,
  options: [.sortedKeys]
)
let httpModelSignature = try signer.signature(for: httpModelManifest)

let runtimeSignature = try signer.signature(for: runtimeArchiveData)
let httpRuntimeManifestObject: [String: Any] = [
  "version": "2.0.1-http",
  "api_version": 1,
  "platforms": [
    platform: [
      "url": "https://voice.test/release/runtime.tar.gz",
      "size": runtimeArchiveData.count,
      "sha256": sha256Hex(runtimeArchiveData),
      "sig": runtimeSignature,
    ],
  ],
]
let httpRuntimeManifest = try JSONSerialization.data(
  withJSONObject: httpRuntimeManifestObject,
  options: [.sortedKeys]
)

var stubResponses: [String: StubURLProtocol.Stub] = [
  "runtime-manifest.json": .init(
    status: 200,
    body: httpRuntimeManifest,
    delay: 0
  ),
  "model-manifest.json": .init(
    status: 200,
    body: httpModelManifest,
    delay: 0
  ),
  "model-manifest.json.sig": .init(
    status: 200,
    body: Data(httpModelSignature.utf8),
    delay: 0
  ),
  "runtime.tar.gz": .init(
    status: 200,
    body: runtimeArchiveData,
    delay: 0.01
  ),
]
for name in httpChunkNames {
  stubResponses[name] = .init(
    status: 200,
    body: httpChunks[name]!,
    delay: 0.03
  )
}

let stubConfiguration = URLSessionConfiguration.ephemeral
stubConfiguration.protocolClasses = [StubURLProtocol.self]
stubConfiguration.requestCachePolicy = .reloadIgnoringLocalAndRemoteCacheData
let stubSession = URLSession(configuration: stubConfiguration)
let httpBaseURL = URL(string: "https://voice.test/release/")!
let retryChunk = httpChunkNames[min(5, httpChunkNames.count - 1)]
StubURLProtocol.reset(
  responses: stubResponses,
  failuresRemaining: [retryChunk: 2]
)
let httpDataRoot = root.appendingPathComponent("http-data", isDirectory: true)
let httpManager = RimeFlowVoicePackageManager(
  dataRoot: httpDataRoot,
  releaseBaseURL: httpBaseURL,
  publicKeyBase64: signer.publicKeyBase64,
  availableDiskSpaceProvider: { _ in 10 * 1024 * 1024 * 1024 },
  urlSession: stubSession
)
let httpInstallResult = waitForMainQueue {
  (completion: @escaping (Result<RimeFlowVoiceInstallation, Error>) -> Void) in
  httpManager.install(progress: { _, _ in }, completion: completion)
}
switch httpInstallResult {
case let .success(value):
  check(value.runtimeVersion == "2.0.1-http", "HTTP install updates runtime version")
  check(value.modelVersion == 2, "HTTP install updates model version")
case let .failure(error):
  fatalError("HTTP install failed: \(error.localizedDescription)")
}
check(
  StubURLProtocol.requestCounts[retryChunk] == 3,
  "transient HTTP 503 is retried until success"
)
check(
  StubURLProtocol.maximumActiveRequests > 1
    && StubURLProtocol.maximumActiveRequests <= 6,
  "chunk downloads use bounded concurrency"
)

let badRuntimeSource = root.appendingPathComponent("bad-runtime-src", isDirectory: true)
let badRuntimeBin = badRuntimeSource.appendingPathComponent("bin", isDirectory: true)
try fileManager.createDirectory(at: badRuntimeBin, withIntermediateDirectories: true)
let badHelper = badRuntimeBin.appendingPathComponent("voice-helper")
try Data("#!/bin/sh\nexit 9\n".utf8).write(to: badHelper)
try fileManager.setAttributes([.posixPermissions: 0o755], ofItemAtPath: badHelper.path)
let badRuntimeArchive = root.appendingPathComponent("bad-runtime.tar.gz")
try runTar(["-czf", badRuntimeArchive.path, "-C", badRuntimeSource.path, "."])
let badRuntimeData = try Data(contentsOf: badRuntimeArchive)
let badRuntimeManifestObject: [String: Any] = [
  "version": "2.0.2-bad",
  "api_version": 1,
  "platforms": [
    platform: [
      "url": "https://voice.test/release/bad-runtime.tar.gz",
      "size": badRuntimeData.count,
      "sha256": sha256Hex(badRuntimeData),
      "sig": try signer.signature(for: badRuntimeData),
    ],
  ],
]
let badRuntimeManifest = try JSONSerialization.data(
  withJSONObject: badRuntimeManifestObject,
  options: [.sortedKeys]
)
var badResponses = stubResponses
badResponses["runtime-manifest.json"] = .init(
  status: 200,
  body: badRuntimeManifest,
  delay: 0
)
badResponses["bad-runtime.tar.gz"] = .init(
  status: 200,
  body: badRuntimeData,
  delay: 0
)
StubURLProtocol.reset(responses: badResponses)
let rollbackResult = waitForMainQueue {
  (completion: @escaping (Result<RimeFlowVoiceInstallation, Error>) -> Void) in
  httpManager.install(progress: { _, _ in }, completion: completion)
}
switch rollbackResult {
case .success:
  fatalError("runtime failing self-check should not activate")
case .failure:
  print("PASS: runtime failing self-check is rejected")
}
check(
  httpManager.currentInstallation()?.runtimeVersion == "2.0.1-http",
  "failed runtime update preserves previous active version"
)

let upgradedRuntimeManifestObject: [String: Any] = [
  "version": "2.0.2-http",
  "api_version": 1,
  "platforms": [
    platform: [
      "url": "https://voice.test/release/runtime.tar.gz",
      "size": runtimeArchiveData.count,
      "sha256": sha256Hex(runtimeArchiveData),
      "sig": runtimeSignature,
    ],
  ],
]
let upgradedRuntimeManifest = try JSONSerialization.data(
  withJSONObject: upgradedRuntimeManifestObject,
  options: [.sortedKeys]
)
var upgradeResponses = stubResponses
upgradeResponses["runtime-manifest.json"] = .init(
  status: 200,
  body: upgradedRuntimeManifest,
  delay: 0
)
StubURLProtocol.reset(responses: upgradeResponses)
let upgradeResult = waitForMainQueue {
  (completion: @escaping (Result<RimeFlowVoiceInstallation, Error>) -> Void) in
  httpManager.install(progress: { _, _ in }, completion: completion)
}
switch upgradeResult {
case let .success(value):
  check(value.runtimeVersion == "2.0.2-http", "runtime version updates after self-check")
case let .failure(error):
  fatalError("runtime update failed: \(error.localizedDescription)")
}
let runtimeVersions = try fileManager.contentsOfDirectory(
  at: httpDataRoot.appendingPathComponent("runtime/versions", isDirectory: true),
  includingPropertiesForKeys: nil
).map(\.lastPathComponent)
check(
  runtimeVersions == ["2.0.2-http"],
  "obsolete runtime versions are removed after successful update"
)

let resumeDataRoot = root.appendingPathComponent("http-resume", isDirectory: true)
let resumeManager = RimeFlowVoicePackageManager(
  dataRoot: resumeDataRoot,
  releaseBaseURL: httpBaseURL,
  publicKeyBase64: signer.publicKeyBase64,
  availableDiskSpaceProvider: { _ in 10 * 1024 * 1024 * 1024 },
  urlSession: stubSession
)
let resumeFailedChunk = httpChunkNames[min(4, httpChunkNames.count - 1)]
StubURLProtocol.reset(
  responses: stubResponses,
  failuresRemaining: [resumeFailedChunk: 3]
)
let firstResumeAttempt = waitForMainQueue {
  (completion: @escaping (Result<RimeFlowVoiceInstallation, Error>) -> Void) in
  resumeManager.install(progress: { _, _ in }, completion: completion)
}
switch firstResumeAttempt {
case .success:
  fatalError("model download should fail after retry budget is exhausted")
case .failure:
  print("PASS: exhausted chunk retries fail the install")
}
check(
  resumeManager.currentInstallation() == nil,
  "failed model download does not expose a partial install"
)
let countsAfterFailure = StubURLProtocol.requestCountsSnapshot()
let completedChunks = httpChunkNames.filter { name in
  name != resumeFailedChunk && (countsAfterFailure[name] ?? 0) > 0
}
check(
  !completedChunks.isEmpty,
  "failed download retains completed chunks for resume"
)

StubURLProtocol.reset(responses: stubResponses)
let secondResumeAttempt = waitForMainQueue {
  (completion: @escaping (Result<RimeFlowVoiceInstallation, Error>) -> Void) in
  resumeManager.install(progress: { _, _ in }, completion: completion)
}
switch secondResumeAttempt {
case let .success(value):
  check(value.modelVersion == 2, "resumed install finishes the model update")
case let .failure(error):
  fatalError("resumed install failed: \(error.localizedDescription)")
}
let countsAfterResume = StubURLProtocol.requestCountsSnapshot()
check(
  completedChunks.contains { (countsAfterResume[$0] ?? 0) == 0 },
  "resumed install reuses previously downloaded model chunks"
)
check(
  (countsAfterResume[resumeFailedChunk] ?? 0) == 1,
  "resumed install downloads only the missing chunk"
)
let remainingModelCaches = (try? fileManager.contentsOfDirectory(
  atPath: resumeDataRoot.appendingPathComponent("tmp", isDirectory: true).path
).filter { $0.hasPrefix("model-") }) ?? []
check(
  remainingModelCaches.isEmpty,
  "successful install removes retained model chunk cache"
)

let corruptModelManifestObject: [String: Any] = [
  "schema": 2,
  "models": [
    "localx": [
      "version": 3,
      "size": modelArchiveData.count,
      "sha256": sha256Hex(modelArchiveData),
      "chunk_size": httpChunkSize,
      "chunks": httpChunkNames,
    ],
  ],
]
let corruptModelManifest = try JSONSerialization.data(
  withJSONObject: corruptModelManifestObject,
  options: [.sortedKeys]
)
let corruptModelSignature = try signer.signature(for: corruptModelManifest)
var corruptResponses = stubResponses
corruptResponses["runtime-manifest.json"] = .init(
  status: 200,
  body: upgradedRuntimeManifest,
  delay: 0
)
corruptResponses["model-manifest.json"] = .init(
  status: 200,
  body: corruptModelManifest,
  delay: 0
)
corruptResponses["model-manifest.json.sig"] = .init(
  status: 200,
  body: Data(corruptModelSignature.utf8),
  delay: 0
)
let corruptChunk = httpChunkNames[min(4, httpChunkNames.count - 1)]
corruptResponses[corruptChunk] = .init(
  status: 200,
  body: Data("corrupted".utf8),
  delay: 0
)
StubURLProtocol.reset(responses: corruptResponses)
let corruptModelResult = waitForMainQueue {
  (completion: @escaping (Result<RimeFlowVoiceInstallation, Error>) -> Void) in
  httpManager.install(progress: { _, _ in }, completion: completion)
}
switch corruptModelResult {
case .success:
  fatalError("corrupted model chunk should not activate")
case .failure:
  print("PASS: corrupted model chunk is rejected")
}
check(
  httpManager.currentInstallation()?.modelVersion == 2,
  "failed model update preserves previous installed model"
)

let evilBase = root.appendingPathComponent("evil-runtime", isDirectory: true)
let evilSubdir = evilBase.appendingPathComponent("sub", isDirectory: true)
try fileManager.createDirectory(at: evilSubdir, withIntermediateDirectories: true)
try Data("escape".utf8).write(
  to: evilBase.appendingPathComponent("escape")
)
let evilRuntimeArchive = root.appendingPathComponent("evil-runtime.tar.gz")
try runTar([
  "-czf",
  evilRuntimeArchive.path,
  "-C",
  evilSubdir.path,
  "../escape",
])
let evilRuntimeData = try Data(contentsOf: evilRuntimeArchive)
let evilRuntimeManifestObject: [String: Any] = [
  "version": "2.0.3-evil",
  "api_version": 1,
  "platforms": [
    platform: [
      "url": "https://voice.test/release/evil-runtime.tar.gz",
      "size": evilRuntimeData.count,
      "sha256": sha256Hex(evilRuntimeData),
      "sig": try signer.signature(for: evilRuntimeData),
    ],
  ],
]
let evilRuntimeManifest = try JSONSerialization.data(
  withJSONObject: evilRuntimeManifestObject,
  options: [.sortedKeys]
)
var evilResponses = stubResponses
evilResponses["model-manifest.json"] = .init(
  status: 200,
  body: httpModelManifest,
  delay: 0
)
evilResponses["model-manifest.json.sig"] = .init(
  status: 200,
  body: Data(httpModelSignature.utf8),
  delay: 0
)
evilResponses["runtime-manifest.json"] = .init(
  status: 200,
  body: evilRuntimeManifest,
  delay: 0
)
evilResponses["evil-runtime.tar.gz"] = .init(
  status: 200,
  body: evilRuntimeData,
  delay: 0
)
StubURLProtocol.reset(responses: evilResponses)
let evilResult = waitForMainQueue {
  (completion: @escaping (Result<RimeFlowVoiceInstallation, Error>) -> Void) in
  httpManager.install(progress: { _, _ in }, completion: completion)
}
switch evilResult {
case .success:
  fatalError("unsafe runtime archive should not install")
case let .failure(error):
  if let voiceError = error as? RimeFlowVoiceError,
     case .archiveUnsafe = voiceError {
    print("PASS: unsafe runtime archive path is rejected before extraction")
  } else {
    fatalError("unexpected archive error: \(error.localizedDescription)")
  }
}
check(
  httpManager.currentInstallation()?.runtimeVersion == "2.0.2-http",
  "unsafe archive failure preserves previous active runtime"
)

var slowResponses = stubResponses
for name in httpChunkNames {
  slowResponses[name] = .init(
    status: 200,
    body: httpChunks[name]!,
    delay: 0.2
  )
}
StubURLProtocol.reset(responses: slowResponses)
let cancelDataRoot = root.appendingPathComponent("http-cancel", isDirectory: true)
let cancelManager = RimeFlowVoicePackageManager(
  dataRoot: cancelDataRoot,
  releaseBaseURL: httpBaseURL,
  publicKeyBase64: signer.publicKeyBase64,
  availableDiskSpaceProvider: { _ in 10 * 1024 * 1024 * 1024 },
  urlSession: stubSession
)
var didRequestCancel = false
let cancelResult = waitForMainQueue {
  (completion: @escaping (Result<RimeFlowVoiceInstallation, Error>) -> Void) in
  cancelManager.install(
    progress: { _, message in
      if !didRequestCancel, message.hasPrefix("下载离线模型") {
        didRequestCancel = true
        cancelManager.cancelInstall()
      }
    },
    completion: completion
  )
}
switch cancelResult {
case .success:
  fatalError("cancelled HTTP install should not succeed")
case .failure:
  print("PASS: in-flight package download can be cancelled")
}
check(didRequestCancel, "cancellation was requested during model download")
check(!cancelManager.isDownloading, "cancelled download clears busy state")

StubURLProtocol.reset(responses: stubResponses)
let diskDataRoot = root.appendingPathComponent("http-disk", isDirectory: true)
let diskManager = RimeFlowVoicePackageManager(
  dataRoot: diskDataRoot,
  releaseBaseURL: httpBaseURL,
  publicKeyBase64: signer.publicKeyBase64,
  availableDiskSpaceProvider: { _ in 1 },
  urlSession: stubSession
)
let diskResult = waitForMainQueue {
  (completion: @escaping (Result<RimeFlowVoiceInstallation, Error>) -> Void) in
  diskManager.install(progress: { _, _ in }, completion: completion)
}
switch diskResult {
case .success:
  fatalError("insufficient disk space should block install")
case let .failure(error):
  if let voiceError = error as? RimeFlowVoiceError,
     case .insufficientDiskSpace(_) = voiceError {
    print("PASS: insufficient disk space blocks install before writing data")
  } else {
    fatalError("unexpected disk-space error: \(error.localizedDescription)")
  }
}
check(
  !fileManager.fileExists(atPath: diskDataRoot.path),
  "disk-space failure does not create package data"
)

print("ALL VOICE PACKAGE CHECKS PASSED")
