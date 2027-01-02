import CryptoKit
import Foundation

func check(_ condition: @autoclosure () -> Bool, _ message: String) {
  guard condition() else {
    fatalError("FAILED: \(message)")
  }
  print("PASS: \(message)")
}

func hex(_ data: Data) -> String {
  data.map { String(format: "%02x", $0) }.joined()
}

func expectFailure(_ message: String, _ action: () throws -> Void) {
  do {
    try action()
    fatalError("FAILED: \(message)")
  } catch {
    print("PASS: \(message)")
  }
}

check(
  hex(RimeFlowMinisignVerifier.blake2b512(Data())) ==
    "786a02f742015903c6c6fd852552d272912f4740e15847618a86e217f71f5419"
    + "d25e1031afee585313896444934eb04b903a685b1448b755d56f701afe9be2ce",
  "BLAKE2b-512 empty vector"
)
check(
  hex(RimeFlowMinisignVerifier.blake2b512(Data("abc".utf8))) ==
    "ba80a53f981c4d0d6a2797b69f12f6e94c212f14685ac4b74b12bb6fdbffa2d"
    + "17d87c5392aab792dc252d5de4533cc9518d38aa8dbf1925ab92386edd4009923",
  "BLAKE2b-512 abc vector"
)
let longVector = Data((0..<1000).map { UInt8($0 % 251) })
check(
  hex(RimeFlowMinisignVerifier.blake2b512(longVector)) ==
    "c11e1c0340bd7e5a1b275f1230c962fad215ecb1391486e74e31b960a2f29963"
    + "81a5fad092da06841d5f26e38f6ecfeaf441acbcd1c2de61aef121e7927175f5",
  "BLAKE2b-512 multi-block vector"
)

let privateKey = Curve25519.Signing.PrivateKey()
let keyID = Data([1, 2, 3, 4, 5, 6, 7, 8])
let publicRecord = Data("Ed".utf8) + keyID + privateKey.publicKey.rawRepresentation
let publicText =
  "untrusted comment: test minisign public key\n"
  + publicRecord.base64EncodedString()
  + "\n"
let publicEncoded = Data(publicText.utf8).base64EncodedString()

func signatureText(
  data: Data,
  prehashed: Bool,
  trustedComment: String = "timestamp:1\tfile:voice-test"
) throws -> String {
  let signedBytes: Data
  let algorithm: String
  if prehashed {
    signedBytes = try privateKey.signature(
      for: RimeFlowMinisignVerifier.blake2b512(data)
    )
    algorithm = "ED"
  } else {
    signedBytes = try privateKey.signature(for: data)
    algorithm = "Ed"
  }
  let record = Data(algorithm.utf8) + keyID + signedBytes
  let global = try privateKey.signature(
    for: signedBytes + Data(trustedComment.utf8)
  )
  return """
  untrusted comment: test minisign signature
  \(record.base64EncodedString())
  trusted comment: \(trustedComment)
  \(global.base64EncodedString())
  """
}

let payload = Data("voice-core minisign fixture".utf8)
let prehashedSignature = try signatureText(data: payload, prehashed: true)
try RimeFlowMinisignVerifier.verify(
  data: payload,
  signature: Data(prehashedSignature.utf8).base64EncodedString(),
  publicKey: publicEncoded
)
print("PASS: prehashed minisign signature and trusted comment")

let legacySignature = try signatureText(data: payload, prehashed: false)
try RimeFlowMinisignVerifier.verify(
  data: payload,
  signature: legacySignature,
  publicKey: publicText
)
print("PASS: legacy minisign signature")

expectFailure("tampered payload is rejected") {
  try RimeFlowMinisignVerifier.verify(
    data: Data("tampered".utf8),
    signature: prehashedSignature,
    publicKey: publicEncoded
  )
}
expectFailure("tampered trusted comment is rejected") {
  let tampered = prehashedSignature.replacingOccurrences(
    of: "file:voice-test",
    with: "file:other"
  )
  try RimeFlowMinisignVerifier.verify(
    data: payload,
    signature: tampered,
    publicKey: publicEncoded
  )
}
expectFailure("unknown key id is rejected") {
  let other = Curve25519.Signing.PrivateKey()
  let otherRecord = Data("Ed".utf8) + keyID + other.publicKey.rawRepresentation
  let otherPublic =
    "untrusted comment: other\n"
    + otherRecord.base64EncodedString()
    + "\n"
  try RimeFlowMinisignVerifier.verify(
    data: payload,
    signature: prehashedSignature,
    publicKey: Data(otherPublic.utf8).base64EncodedString()
  )
}

let rightOption = RimeFlowVoiceShortcut(
  keyCode: 61,
  modifiers: [],
  keyLabel: "右 Option"
)
if case .success = RimeFlowVoiceShortcut.validate(rightOption) {
  print("PASS: right Option shortcut is valid")
} else {
  fatalError("FAILED: right Option shortcut should be valid")
}
let leftOption = RimeFlowVoiceShortcut(
  keyCode: 58,
  modifiers: [],
  keyLabel: "左 Option"
)
if case .failure = RimeFlowVoiceShortcut.validate(leftOption) {
  print("PASS: left Option shortcut is rejected")
} else {
  fatalError("FAILED: left Option shortcut should be rejected")
}
let reservedSpace = RimeFlowVoiceShortcut(
  keyCode: 49,
  modifiers: [.command],
  keyLabel: "Space"
)
if case .failure = RimeFlowVoiceShortcut.validate(reservedSpace) {
  print("PASS: Command-Space conflict is rejected")
} else {
  fatalError("FAILED: Command-Space should be rejected")
}
let optionSpace = RimeFlowVoiceShortcut(
  keyCode: 49,
  modifiers: [.option],
  keyLabel: "Space"
)
if case .success = RimeFlowVoiceShortcut.validate(optionSpace) {
  check(optionSpace.displayName == "⌥Space", "combination shortcut display name")
} else {
  fatalError("FAILED: Option-Space should be valid")
}

check(
  RimeFlowVoiceText.cleanTranscript(
    "<zh>今天我们来测试一下， 看看 API 结果是否准确。 </zh>"
  ) == "今天我们来测试一下，看看 API 结果是否准确。",
  "transcript cleanup strips tags and tightens CJK spacing"
)
check(
  RimeFlowVoiceText.cleanTranscript("The HTTP server uses OpenAI API.") ==
    "The HTTP server uses OpenAI API.",
  "English spacing is preserved"
)
check(
  RimeFlowVoiceText.cleanTranscript("打开 Github 上的 json 文件") ==
    "打开 GitHub 上的 JSON 文件",
  "mixed Chinese transcript normalizes common tech terms"
)
check(
  RimeFlowVoiceText.cleanTranscript("github json") == "github json",
  "English-only transcript keeps tech term casing"
)
check(
  RimeFlowVoiceText.joinSentences(["你好", "世界"]) == "你好世界",
  "Chinese refined pieces join without spaces"
)
check(
  RimeFlowVoiceText.joinSentences(["hello", "world"]) == "hello world",
  "English refined pieces join with a space"
)
var punctuationInputs: [String] = []
var polishInputs: [String] = []
let punctuationStage = RimeFlowVoicePostProcessStage(name: "punctuation") { input in
  punctuationInputs.append(input)
  return input + "，完成。"
}
let polishStage = RimeFlowVoicePostProcessStage(name: "polish") { input in
  polishInputs.append(input)
  return input.replacingOccurrences(of: "，完成。", with: "完成！")
}
let ordered = RimeFlowVoicePostProcessor.process(
  raw: "<zh>打开 Github 上的 json 文件 </zh>",
  punctuation: punctuationStage,
  polish: polishStage
)
check(ordered.text == "打开 GitHub 上的 JSON 文件完成！", "post-processing orders cleanup, punctuation, and polish")
check(ordered.appliedStages == ["punctuation", "polish"], "post-processing reports applied stages")
check(ordered.failures.isEmpty, "successful post-processing has no failures")
check(
  punctuationInputs == ["打开 GitHub 上的 JSON 文件"] &&
    polishInputs == ["打开 GitHub 上的 JSON 文件，完成。"],
  "post-processing stages receive the previous stage output"
)
let failingPunctuation = RimeFlowVoicePostProcessStage(name: "punctuation") { _ in
  throw NSError(
    domain: "voice-test",
    code: 1,
    userInfo: [NSLocalizedDescriptionKey: "model unavailable"]
  )
}
let emptyPolish = RimeFlowVoicePostProcessStage(name: "polish") { _ in "   " }
let degraded = RimeFlowVoicePostProcessor.process(
  raw: "打开 Github 上的 json 文件",
  punctuation: failingPunctuation,
  polish: emptyPolish
)
check(degraded.text == "打开 GitHub 上的 JSON 文件", "failing post-processing stages preserve previous text")
check(degraded.appliedStages.isEmpty, "failed post-processing stages are not reported as applied")
check(
  degraded.failures.map(\.stage) == ["punctuation", "polish"],
  "post-processing records both failed stages"
)
check(
  degraded.failures.first?.message == "model unavailable",
  "post-processing preserves localized stage error messages"
)
var disabledStageCalls = 0
let emptyInputStage = RimeFlowVoicePostProcessStage(name: "punctuation") { input in
  disabledStageCalls += 1
  return input
}
let emptyProcessed = RimeFlowVoicePostProcessor.process(
  raw: "<zh>   </zh>",
  punctuation: emptyInputStage
)
check(emptyProcessed.text.isEmpty, "empty transcript stays empty after post-processing")
check(disabledStageCalls == 0, "empty transcript is not forwarded to optional stages")

var sessionGuard = RimeFlowVoiceSessionGuard(sessionID: 7)
check(
  sessionGuard.accept(.partial(sessionID: 6, text: "stale")) == .failure(.staleSession),
  "online provider rejects a stale session event"
)
check(
  sessionGuard.accept(.partial(sessionID: 7, text: "你好")) == .success(.partial("你好")),
  "online provider delivers an active partial event"
)
check(
  sessionGuard.accept(.final(sessionID: 7, text: "你好。")) == .success(.final("你好。")),
  "online provider delivers a final event once"
)
check(
  sessionGuard.accept(.partial(sessionID: 7, text: "late")) == .failure(.inactiveSession),
  "online provider rejects late partials after final"
)
check(
  sessionGuard.accept(.final(sessionID: 7, text: "duplicate")) == .failure(.inactiveSession),
  "online provider rejects duplicate final events"
)
var cancelledGuard = RimeFlowVoiceSessionGuard(sessionID: 8)
cancelledGuard.cancel()
check(
  cancelledGuard.accept(.final(sessionID: 8, text: "late")) == .failure(.inactiveSession),
  "cancelled online session drops late results"
)
check(
  RimeFlowVoiceProviderError(code: .network, message: "offline").retryable,
  "network provider errors are retryable"
)
check(
  !RimeFlowVoiceProviderError(code: .authentication, message: "bad key").retryable,
  "authentication errors are not retryable"
)

check(
  RimeFlowVoiceRefinePlanner.refinePieces(
    from: [Float](repeating: 0.01, count: 1_599)
  ).isEmpty,
  "very short audio skips offline refine"
)
let shortPiece = RimeFlowVoiceRefinePlanner.refinePieces(
  from: [Float](repeating: 0.02, count: 1_600)
)
check(shortPiece.count == 1, "short audio produces one refine piece")
check(
  shortPiece[0].count ==
    1_600 + RimeFlowVoiceRefinePlanner.leadSamples
    + RimeFlowVoiceRefinePlanner.tailSamples,
  "refine piece includes configured lead and tail silence"
)
check(
  shortPiece[0].prefix(RimeFlowVoiceRefinePlanner.leadSamples).allSatisfy { $0 == 0 },
  "refine piece lead silence is zero"
)
let longInput = (0..<700_000).map { Float($0 % 251) / 1_000 }
let longPieces = RimeFlowVoiceRefinePlanner.refinePieces(from: longInput)
check(longPieces.count > 1, "long audio is split into multiple refine pieces")
check(
  longPieces.allSatisfy {
    $0.count <= RimeFlowVoiceRefinePlanner.maximumOfflineSamples
  },
  "offline refine pieces stay within model limit"
)
let realSampleCount = longPieces.reduce(0) { partial, piece in
  partial + piece.count
    - RimeFlowVoiceRefinePlanner.leadSamples
    - RimeFlowVoiceRefinePlanner.tailSamples
}
check(
  realSampleCount == longInput.count,
  "offline refine preserves all recorded samples"
)
check(
  RimeFlowVoiceRefinePlanner.amplitude(for: []) == 0,
  "empty audio has zero amplitude"
)
check(
  abs(RimeFlowVoiceRefinePlanner.amplitude(
    for: [Float](repeating: 0.01, count: 160)
  ) - 0.1) < 0.001,
  "amplitude estimate is stable"
)

check(
  RimeFlowVoicePackageManager.isValidSHA256(String(repeating: "a", count: 64)),
  "64 hex characters form a valid SHA-256"
)
check(
  !RimeFlowVoicePackageManager.isValidSHA256(String(repeating: "g", count: 64)),
  "non-hex SHA-256 is rejected"
)
check(
  RimeFlowVoicePackageManager.isSafeBasename("localx.chunk000"),
  "safe model chunk basename is accepted"
)
check(
  !RimeFlowVoicePackageManager.isSafeBasename("../escape"),
  "unsafe model chunk basename is rejected"
)
expectFailure("model release rejects chunk count mismatch") {
  let release = RimeFlowVoiceModelRelease(
    version: 1,
    size: 12,
    sha256: String(repeating: "a", count: 64),
    chunkSize: 4,
    chunks: ["localx.chunk000", "localx.chunk001"],
    notesZh: nil,
    notesEn: nil
  )
  try release.validate()
}
check(
  RimeFlowVoicePackageManager.estimatedRequiredDiskSpace(
    existingBytes: 10,
    downloadBytes: 20,
    reserveBytes: 5
  ) == 55,
  "disk space estimate covers existing data, two download copies, and reserve"
)

let validRuntimeAsset = RimeFlowVoiceRuntimeAsset(
  url: "https://example.invalid/voice-helper.tar.gz",
  size: 10,
  sha256: String(repeating: "a", count: 64),
  sig: "signature"
)
try RimeFlowVoicePackageManager.validateRuntimeAsset(validRuntimeAsset)
print("PASS: HTTPS runtime asset is accepted")
expectFailure("HTTP runtime asset is rejected") {
  let insecure = RimeFlowVoiceRuntimeAsset(
    url: "http://example.invalid/voice-helper.tar.gz",
    size: 10,
    sha256: String(repeating: "a", count: 64),
    sig: "signature"
  )
  try RimeFlowVoicePackageManager.validateRuntimeAsset(insecure)
}
expectFailure("local runtime asset requires explicit opt-in") {
  let local = RimeFlowVoiceRuntimeAsset(
    url: "file:///tmp/voice-helper.tar.gz",
    size: 10,
    sha256: String(repeating: "a", count: 64),
    sig: "signature"
  )
  try RimeFlowVoicePackageManager.validateRuntimeAsset(local)
}
try RimeFlowVoicePackageManager.validateRuntimeAsset(
  RimeFlowVoiceRuntimeAsset(
    url: "file:///tmp/voice-helper.tar.gz",
    size: 10,
    sha256: String(repeating: "a", count: 64),
    sig: "signature"
  ),
  allowInsecureLocal: true
)
print("PASS: local runtime asset is accepted only with explicit opt-in")

if CommandLine.arguments.count == 3 {
  let manifestURL = URL(fileURLWithPath: CommandLine.arguments[1])
  let signatureURL = URL(fileURLWithPath: CommandLine.arguments[2])
  let manifest = try Data(contentsOf: manifestURL)
  let signature = String(decoding: try Data(contentsOf: signatureURL), as: UTF8.self)
  try RimeFlowMinisignVerifier.verify(
    data: manifest,
    signature: signature
  )
  print("PASS: real voice model manifest verifies against embedded release key")
}

do {
  _ = try RimeFlowVoiceFFIProvider(libraryPath: "/nonexistent/libvoice_engine_ffi.dylib", channelID: "default")
  fputs("FAIL: missing optional library should throw unavailable\n", stderr)
  exit(1)
} catch let error as RimeFlowVoiceProviderError {
  check(error.code == .unavailable, "optional FFI provider fails cleanly when library is absent")
}

do {
  _ = try RimeFlowVoiceFFIProvider(libraryPath: "/nonexistent/libvoice_engine_ffi.dylib", channelID: "   ")
  fputs("FAIL: blank channel should throw unavailable\n", stderr)
  exit(1)
} catch let error as RimeFlowVoiceProviderError {
  check(error.code == .unavailable, "optional FFI provider rejects blank channel")
}

print("ALL VOICE CORE CHECKS PASSED")
