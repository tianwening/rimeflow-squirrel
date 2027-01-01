import AVFoundation
import Foundation

final class RimeFlowVoiceAudioCapture {
  private let queue = DispatchQueue(label: "io.github.tianwening.rimeflow.voice.audio")
  private var engine: AVAudioEngine?

  static func requestMicrophoneAccess(
    completion: @escaping (Result<Void, Error>) -> Void
  ) {
    switch AVCaptureDevice.authorizationStatus(for: .audio) {
    case .authorized:
      DispatchQueue.main.async {
        completion(.success(()))
      }
    case .notDetermined:
      AVCaptureDevice.requestAccess(for: .audio) { granted in
        DispatchQueue.main.async {
          completion(granted ? .success(()) : .failure(RimeFlowVoiceError.microphoneDenied))
        }
      }
    case .denied, .restricted:
      DispatchQueue.main.async {
        completion(.failure(RimeFlowVoiceError.microphoneDenied))
      }
    @unknown default:
      DispatchQueue.main.async {
        completion(.failure(RimeFlowVoiceError.microphoneDenied))
      }
    }
  }

  func start(
    onSamples: @escaping ([Float]) -> Void,
    completion: @escaping (Result<Void, Error>) -> Void
  ) {
    queue.async {
      self.stopOnQueue()
      let engine = AVAudioEngine()
      let input = engine.inputNode
      let inputFormat = input.outputFormat(forBus: 0)
      guard inputFormat.sampleRate > 0, inputFormat.channelCount > 0,
            let targetFormat = AVAudioFormat(
              commonFormat: .pcmFormatFloat32,
              sampleRate: Double(RimeFlowVoiceRefinePlanner.sampleRate),
              channels: 1,
              interleaved: false
            ) else {
        DispatchQueue.main.async {
          completion(.failure(RimeFlowVoiceError.helperFailed("麦克风格式不可用")))
        }
        return
      }
      let direct = inputFormat.sampleRate == targetFormat.sampleRate
        && inputFormat.channelCount == 1
        && inputFormat.commonFormat == .pcmFormatFloat32
        && !inputFormat.isInterleaved
      let converter = direct ? nil : AVAudioConverter(from: inputFormat, to: targetFormat)
      if !direct, converter == nil {
        DispatchQueue.main.async {
          completion(.failure(RimeFlowVoiceError.helperFailed("无法转换麦克风音频格式")))
        }
        return
      }
      input.installTap(onBus: 0, bufferSize: 2048, format: inputFormat) { buffer, _ in
        if direct {
          Self.emit(buffer: buffer, onSamples: onSamples)
          return
        }
        guard let converter else {
          return
        }
        Self.convert(
          buffer: buffer,
          converter: converter,
          targetFormat: targetFormat,
          onSamples: onSamples
        )
      }
      engine.prepare()
      do {
        try engine.start()
        self.engine = engine
        DispatchQueue.main.async {
          completion(.success(()))
        }
      } catch {
        input.removeTap(onBus: 0)
        DispatchQueue.main.async {
          completion(.failure(error))
        }
      }
    }
  }

  func stop() {
    queue.async {
      self.stopOnQueue()
    }
  }

  private func stopOnQueue() {
    guard let engine else {
      return
    }
    engine.inputNode.removeTap(onBus: 0)
    engine.stop()
    self.engine = nil
  }

  private static func convert(
    buffer: AVAudioPCMBuffer,
    converter: AVAudioConverter,
    targetFormat: AVAudioFormat,
    onSamples: @escaping ([Float]) -> Void
  ) {
    let ratio = targetFormat.sampleRate / max(1, buffer.format.sampleRate)
    let capacity = AVAudioFrameCount(Double(buffer.frameLength) * ratio) + 64
    guard let output = AVAudioPCMBuffer(
      pcmFormat: targetFormat,
      frameCapacity: capacity
    ) else {
      return
    }
    var supplied = false
    var conversionError: NSError?
    let status = converter.convert(to: output, error: &conversionError) { _, state in
      if supplied {
        state.pointee = .noDataNow
        return nil
      }
      supplied = true
      state.pointee = .haveData
      return buffer
    }
    guard status != .error, conversionError == nil else {
      return
    }
    emit(buffer: output, onSamples: onSamples)
  }

  private static func emit(
    buffer: AVAudioPCMBuffer,
    onSamples: @escaping ([Float]) -> Void
  ) {
    guard buffer.frameLength > 0,
          let channel = buffer.floatChannelData?[0] else {
      return
    }
    let samples = Array(
      UnsafeBufferPointer(start: channel, count: Int(buffer.frameLength))
    )
    onSamples(samples)
  }
}
