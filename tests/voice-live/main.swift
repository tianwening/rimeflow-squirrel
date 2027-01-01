import AVFoundation
import Foundation

func check(_ condition: @autoclosure () -> Bool, _ message: String) {
  guard condition() else {
    fatalError("FAILED: \(message)")
  }
  print("PASS: \(message)")
}

func waitForMainQueue<T>(
  timeout: TimeInterval = 600,
  _ start: (@escaping (T) -> Void) -> Void
) -> T {
  let semaphore = DispatchSemaphore(value: 0)
  var value: T?
  start { result in
    value = result
    semaphore.signal()
  }
  let deadline = Date().addingTimeInterval(timeout)
  while semaphore.wait(timeout: .now() + 0.05) == .timedOut {
    if Date() > deadline {
      fatalError("timed out waiting for live voice package")
    }
    RunLoop.main.run(until: Date().addingTimeInterval(0.01))
  }
  RunLoop.main.run(until: Date().addingTimeInterval(0.01))
  guard let value else {
    fatalError("missing live package completion value")
  }
  return value
}

let fileManager = FileManager.default
let root = fileManager.temporaryDirectory.appendingPathComponent(
  "rimeflow-voice-live-test-\(UUID().uuidString)",
  isDirectory: true
)
let dataRoot = root.appendingPathComponent("data", isDirectory: true)
try fileManager.createDirectory(at: root, withIntermediateDirectories: true)
defer {
  try? fileManager.removeItem(at: root)
}

let manager = RimeFlowVoicePackageManager(dataRoot: dataRoot)
let installResult = waitForMainQueue {
  (completion: @escaping (Result<RimeFlowVoiceInstallation, Error>) -> Void) in
  manager.install(progress: { _, _ in }, completion: completion)
}
let installation: RimeFlowVoiceInstallation
switch installResult {
case let .success(value):
  installation = value
case let .failure(error):
  fatalError("live install failed: \(error.localizedDescription)")
}
check(!installation.runtimeVersion.isEmpty, "live runtime version is present")
check(installation.modelID == "localx", "live X-ASR model is installed")
check(
  fileManager.isExecutableFile(atPath: installation.helperURL.path),
  "live runtime helper is executable"
)
check(
  RimeFlowVoicePackageManager.modelFilesComplete(in: installation.modelDirectory),
  "live model files are complete"
)

let selfCheck = Process()
selfCheck.executableURL = installation.helperURL
selfCheck.arguments = ["--self-check"]
let selfCheckPipe = Pipe()
selfCheck.standardOutput = selfCheckPipe
selfCheck.standardError = selfCheckPipe
try selfCheck.run()
selfCheck.waitUntilExit()
guard selfCheck.terminationStatus == 0 else {
  fatalError("live runtime helper self-check failed")
}
let infoData = selfCheckPipe.fileHandleForReading.readDataToEndOfFile()
guard let info = try JSONSerialization.jsonObject(with: infoData) as? [String: Any],
      (info["api_version"] as? NSNumber)?.intValue == 1,
      let capabilities = info["capabilities"] as? [String],
      capabilities.contains("asr.online"),
      capabilities.contains("asr.offline") else {
  fatalError("live runtime helper returned invalid capabilities")
}
print("PASS: live runtime helper reports protocol v1 and ASR capabilities")

if CommandLine.arguments.count == 2 {
  let wavURL = URL(fileURLWithPath: CommandLine.arguments[1])
  let audioFile = try AVAudioFile(forReading: wavURL)
  let format = audioFile.processingFormat
  guard format.sampleRate == Double(RimeFlowVoiceRefinePlanner.sampleRate),
        format.channelCount == 1,
        let buffer = AVAudioPCMBuffer(
          pcmFormat: format,
          frameCapacity: AVAudioFrameCount(audioFile.length)
        ) else {
    fatalError("live test requires a 16 kHz mono WAV")
  }
  try audioFile.read(into: buffer)
  guard let channel = buffer.floatChannelData?[0] else {
    fatalError("live WAV is not float PCM")
  }
  let samples = Array(
    UnsafeBufferPointer(start: channel, count: Int(buffer.frameLength))
  )
  let lock = NSLock()
  var partials: [String] = []
  var finalText: String?
  var errorMessage: String?
  let done = DispatchSemaphore(value: 0)
  let pipeline = RimeFlowVoicePipeline(
    helperURL: installation.helperURL,
    modelDirectory: installation.modelDirectory,
    onPartial: { text in
      lock.lock()
      if partials.last != text {
        partials.append(text)
      }
      lock.unlock()
    },
    onAmplitude: { _ in },
    onFinal: { text in
      lock.lock()
      finalText = text
      lock.unlock()
      done.signal()
    },
    onError: { message in
      lock.lock()
      errorMessage = message
      lock.unlock()
      done.signal()
    }
  )
  pipeline.start()
  var offset = 0
  while offset < samples.count {
    let end = min(samples.count, offset + 7_680)
    pipeline.append(samples: Array(samples[offset..<end]))
    offset = end
  }
  pipeline.finish()
  guard done.wait(timeout: .now() + 120) == .success else {
    fatalError("live voice pipeline timed out")
  }
  RimeFlowVoiceHelperConnection.shared.shutdown()
  usleep(300_000)
  lock.lock()
  let capturedPartials = partials
  let capturedFinal = finalText
  let capturedError = errorMessage
  lock.unlock()
  if let capturedError {
    fatalError("live voice pipeline failed: \(capturedError)")
  }
  check(!capturedPartials.isEmpty, "live package emits streaming partials")
  guard let capturedFinal, !capturedFinal.isEmpty else {
    fatalError("live package returned an empty final result")
  }
  check(
    capturedFinal.contains("离线语音输入"),
    "live package recognizes the WAV phrase"
  )
  print("LIVE FINAL: \(capturedFinal)")
}

let uninstallResult = waitForMainQueue {
  (completion: @escaping (Result<Void, Error>) -> Void) in
  manager.uninstall(completion: completion)
}
switch uninstallResult {
case .success:
  print("PASS: live package uninstall completes")
case let .failure(error):
  fatalError("live uninstall failed: \(error.localizedDescription)")
}

print("ALL LIVE VOICE PACKAGE CHECKS PASSED")
