import CryptoKit
import Foundation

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
try Data("#!/bin/sh\nexit 0\n".utf8).write(to: helper)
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

print("ALL VOICE PACKAGE CHECKS PASSED")
