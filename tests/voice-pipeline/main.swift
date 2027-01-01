import AVFoundation
import Foundation

func check(_ condition: @autoclosure () -> Bool, _ message: String) {
  guard condition() else {
    fatalError("FAILED: \(message)")
  }
  print("PASS: \(message)")
}

guard CommandLine.arguments.count == 4 else {
  fatalError("usage: voice-pipeline-test <voice-helper> <input.wav> <model-dir>")
}
let helperURL = URL(fileURLWithPath: CommandLine.arguments[1])
let wavURL = URL(fileURLWithPath: CommandLine.arguments[2])
let modelDirectory = URL(
  fileURLWithPath: CommandLine.arguments[3],
  isDirectory: true
)

let audioFile = try AVAudioFile(forReading: wavURL)
let format = audioFile.processingFormat
guard format.sampleRate == Double(RimeFlowVoiceRefinePlanner.sampleRate),
      format.channelCount == 1 else {
  fatalError(
    "expected 16 kHz mono WAV, got \(format.sampleRate) Hz / \(format.channelCount)"
  )
}
let frameCount = AVAudioFrameCount(audioFile.length)
guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frameCount) else {
  fatalError("failed to allocate WAV buffer")
}
try audioFile.read(into: buffer)
guard let channel = buffer.floatChannelData?[0] else {
  fatalError("WAV is not float PCM")
}
let samples = Array(
  UnsafeBufferPointer(start: channel, count: Int(buffer.frameLength))
)
check(!samples.isEmpty, "WAV contains 16 kHz mono samples")

let lock = NSLock()
var partials: [String] = []
var finalText: String?
var errorMessage: String?
let done = DispatchSemaphore(value: 0)

let pipeline = RimeFlowVoicePipeline(
  helperURL: helperURL,
  modelDirectory: modelDirectory,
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
let chunkSize = 7_680
var offset = 0
while offset < samples.count {
  let end = min(samples.count, offset + chunkSize)
  pipeline.append(samples: Array(samples[offset..<end]))
  offset = end
}
pipeline.finish()

guard done.wait(timeout: .now() + 120) == .success else {
  fatalError("voice pipeline timed out")
}
RimeFlowVoiceHelperConnection.shared.shutdown()
usleep(300_000)

lock.lock()
let capturedPartials = partials
let capturedFinal = finalText
let capturedError = errorMessage
lock.unlock()

if let capturedError {
  fatalError("voice pipeline failed: \(capturedError)")
}
check(!capturedPartials.isEmpty, "streaming partials are emitted")
guard let capturedFinal, !capturedFinal.isEmpty else {
  fatalError("voice pipeline returned an empty final result")
}
check(
  capturedFinal.contains("离线语音输入"),
  "offline refined final contains expected phrase"
)
check(
  capturedFinal.contains("看看识别结果是否准确"),
  "offline refined final includes the complete ending"
)
print("FINAL: \(capturedFinal)")
print("ALL VOICE PIPELINE CHECKS PASSED")
