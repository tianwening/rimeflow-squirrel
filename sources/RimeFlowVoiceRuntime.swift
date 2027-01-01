import Foundation

final class RimeFlowVoiceHelperConnection {
  static let shared = RimeFlowVoiceHelperConnection()

  private let queue = DispatchQueue(label: "io.github.tianwening.rimeflow.voice.helper")
  private var process: Process?
  private var inputPipe: Pipe?
  private var outputPipe: Pipe?
  private var errorPipe: Pipe?
  private var helperPath: String?
  private var nextID: UInt64 = 1

  private init() {}

  func prewarm(
    helperURL: URL,
    modelDirectory: URL,
    completion: @escaping (Result<Void, Error>) -> Void
  ) {
    queue.async {
      do {
        _ = try self.ensureConnection(helperURL: helperURL)
        _ = try self.send(
          body: [
            "op": "asr_prewarm",
            "model_dir": modelDirectory.path,
          ],
          payload: Data()
        )
        completion(.success(()))
      } catch {
        completion(.failure(error))
      }
    }
  }

  func open(
    helperURL: URL,
    modelDirectory: URL,
    completion: @escaping (Result<UInt64, Error>) -> Void
  ) {
    queue.async {
      do {
        _ = try self.ensureConnection(helperURL: helperURL)
        let body = try self.send(
          body: [
            "op": "asr_online_open",
            "model_dir": modelDirectory.path,
            "hotwords": "",
          ],
          payload: Data()
        )
        guard let sessionID = (body["session_id"] as? NSNumber)?.uint64Value else {
          throw RimeFlowVoiceError.helperFailed("helper 未返回会话编号")
        }
        completion(.success(sessionID))
      } catch {
        completion(.failure(error))
      }
    }
  }

  func feed(
    sessionID: UInt64,
    samples: [Float],
    returnText: Bool,
    completion: @escaping (Result<String?, Error>) -> Void
  ) {
    queue.async {
      do {
        let body = try self.send(
          body: [
            "op": "asr_online_feed",
            "session_id": sessionID,
            "sample_rate": RimeFlowVoiceRefinePlanner.sampleRate,
            "return_text": returnText,
          ],
          payload: Self.floatData(samples)
        )
        let text = body["text"] as? String
        completion(.success(text))
      } catch {
        completion(.failure(error))
      }
    }
  }

  func finish(
    sessionID: UInt64,
    silenceSamples: Int,
    completion: @escaping (Result<String, Error>) -> Void
  ) {
    queue.async {
      do {
        let body = try self.send(
          body: [
            "op": "asr_online_finish",
            "session_id": sessionID,
            "sample_rate": RimeFlowVoiceRefinePlanner.sampleRate,
            "silence_samples": silenceSamples,
          ],
          payload: Data()
        )
        completion(.success(body["text"] as? String ?? ""))
      } catch {
        completion(.failure(error))
      }
    }
  }

  func close(sessionID: UInt64) {
    queue.async {
      _ = try? self.send(
        body: [
          "op": "asr_online_close",
          "session_id": sessionID,
        ],
        payload: Data()
      )
    }
  }

  func offlineDecode(
    modelDirectory: URL,
    samples: [Float],
    completion: @escaping (Result<String, Error>) -> Void
  ) {
    queue.async {
      do {
        let body = try self.send(
          body: [
            "op": "asr_offline_decode",
            "model_dir": modelDirectory.path,
            "hotwords": "",
            "sample_rate": RimeFlowVoiceRefinePlanner.sampleRate,
          ],
          payload: Self.floatData(samples)
        )
        completion(.success(body["text"] as? String ?? ""))
      } catch {
        completion(.failure(error))
      }
    }
  }

  func shutdown() {
    queue.async {
      if self.process?.isRunning == true {
        _ = try? self.send(body: ["op": "shutdown"], payload: Data())
      }
      self.tearDown()
    }
  }

  private func ensureConnection(helperURL: URL) throws {
    if let process, process.isRunning, helperPath == helperURL.path {
      return
    }
    tearDown()
    let process = Process()
    process.executableURL = helperURL
    process.arguments = ["--idle-timeout-secs", "0"]
    let inputPipe = Pipe()
    let outputPipe = Pipe()
    let errorPipe = Pipe()
    process.standardInput = inputPipe
    process.standardOutput = outputPipe
    process.standardError = errorPipe
    errorPipe.fileHandleForReading.readabilityHandler = { handle in
      if handle.availableData.isEmpty {
        handle.readabilityHandler = nil
      }
    }
    try process.run()
    self.process = process
    self.inputPipe = inputPipe
    self.outputPipe = outputPipe
    self.errorPipe = errorPipe
    helperPath = helperURL.path
    do {
      let body = try send(
        body: [
          "op": "handshake",
          "api_version": 1,
        ],
        payload: Data()
      )
      guard body["kind"] as? String == "handshake",
            (body["api_version"] as? NSNumber)?.intValue == 1 else {
        throw RimeFlowVoiceError.helperFailed("协议版本不兼容")
      }
    } catch {
      tearDown()
      throw error
    }
  }

  private func tearDown() {
    process?.terminationHandler = nil
    if process?.isRunning == true {
      process?.terminate()
    }
    _ = process?.waitUntilExit()
    outputPipe?.fileHandleForReading.readabilityHandler = nil
    errorPipe?.fileHandleForReading.readabilityHandler = nil
    try? inputPipe?.fileHandleForWriting.close()
    try? outputPipe?.fileHandleForReading.close()
    try? errorPipe?.fileHandleForReading.close()
    process = nil
    inputPipe = nil
    outputPipe = nil
    errorPipe = nil
    helperPath = nil
  }

  private func send(body: [String: Any], payload: Data) throws -> [String: Any] {
    guard let process, process.isRunning,
          let input = inputPipe?.fileHandleForWriting,
          let output = outputPipe?.fileHandleForReading else {
      throw RimeFlowVoiceError.helperFailed("语音组件尚未启动")
    }
    let requestID = nextID
    nextID += 1
    let envelope: [String: Any] = [
      "id": requestID,
      "body": body,
    ]
    let header = try JSONSerialization.data(withJSONObject: envelope, options: [])
    guard header.count <= 1_048_576, payload.count <= 128 * 1024 * 1024 else {
      throw RimeFlowVoiceError.helperFailed("语音组件请求过大")
    }
    var frame = Data()
    Self.appendUInt32LittleEndian(UInt32(header.count), to: &frame)
    Self.appendUInt32LittleEndian(UInt32(payload.count), to: &frame)
    frame.append(header)
    frame.append(payload)
    try input.write(contentsOf: frame)

    var prefix = try Self.readExactly(4, from: output)
    prefix.append(try Self.readExactly(4, from: output))
    let headerLength = Self.readUInt32LittleEndian(prefix, offset: 0)
    let payloadLength = Self.readUInt32LittleEndian(prefix, offset: 4)
    guard headerLength > 0,
          headerLength <= 1_048_576,
          payloadLength <= 128 * 1024 * 1024 else {
      throw RimeFlowVoiceError.helperFailed("语音组件响应帧无效")
    }
    let replyHeader = try Self.readExactly(Int(headerLength), from: output)
    if payloadLength > 0 {
      _ = try Self.readExactly(Int(payloadLength), from: output)
    }
    guard let json = try JSONSerialization.jsonObject(with: replyHeader) as? [String: Any],
          let replyID = (json["id"] as? NSNumber)?.uint64Value,
          replyID == requestID,
          let replyBody = json["body"] as? [String: Any] else {
      throw RimeFlowVoiceError.helperFailed("语音组件响应格式无效")
    }
    let kind = replyBody["kind"] as? String ?? ""
    if kind == "error" {
      let message = replyBody["message"] as? String ?? "未知错误"
      throw RimeFlowVoiceError.helperFailed(message)
    }
    switch kind {
    case "ok", "handshake", "session", "text":
      return replyBody
    default:
      throw RimeFlowVoiceError.helperFailed("语音组件返回了未知响应")
    }
  }

  private static func floatData(_ samples: [Float]) -> Data {
    samples.withUnsafeBufferPointer { buffer in
      Data(buffer: buffer)
    }
  }

  private static func appendUInt32LittleEndian(_ value: UInt32, to data: inout Data) {
    var littleEndian = value.littleEndian
    withUnsafeBytes(of: &littleEndian) { bytes in
      data.append(contentsOf: bytes)
    }
  }

  private static func readUInt32LittleEndian(_ data: Data, offset: Int) -> UInt32 {
    UInt32(data[offset])
      | (UInt32(data[offset + 1]) << 8)
      | (UInt32(data[offset + 2]) << 16)
      | (UInt32(data[offset + 3]) << 24)
  }

  private static func readExactly(_ count: Int, from handle: FileHandle) throws -> Data {
    var data = Data()
    data.reserveCapacity(count)
    while data.count < count {
      guard let chunk = try handle.read(upToCount: count - data.count),
            !chunk.isEmpty else {
        throw RimeFlowVoiceError.helperFailed("语音组件已退出")
      }
      data.append(chunk)
    }
    return data
  }
}

final class RimeFlowVoicePipeline {
  private static let feedChunkSamples = 7_680
  private static let leadSamples = 3_200
  private static let finishSilenceSamples = 16_000
  private static let maximumRecordedSamples = 16_000 * 60

  private let queue = DispatchQueue(label: "io.github.tianwening.rimeflow.voice.pipeline")
  private let helperURL: URL
  private let modelDirectory: URL
  private let connection: RimeFlowVoiceHelperConnection
  private let onPartial: (String) -> Void
  private let onAmplitude: (Float) -> Void
  private let onFinal: (String) -> Void
  private let onError: (String) -> Void

  private var active = true
  private var ready = false
  private var finishRequested = false
  private var finished = false
  private var sessionID: UInt64?
  private var pending: [Float] = []
  private var pendingOffset = 0
  private var accumulated: [Float] = []
  private var draining = false
  private var lastPartial = ""

  init(
    helperURL: URL,
    modelDirectory: URL,
    connection: RimeFlowVoiceHelperConnection = .shared,
    onPartial: @escaping (String) -> Void,
    onAmplitude: @escaping (Float) -> Void,
    onFinal: @escaping (String) -> Void,
    onError: @escaping (String) -> Void
  ) {
    self.helperURL = helperURL
    self.modelDirectory = modelDirectory
    self.connection = connection
    self.onPartial = onPartial
    self.onAmplitude = onAmplitude
    self.onFinal = onFinal
    self.onError = onError
  }

  func start() {
    queue.async {
      guard self.active else {
        return
      }
      self.connection.open(
        helperURL: self.helperURL,
        modelDirectory: self.modelDirectory
      ) { result in
        self.queue.async {
          guard self.active else {
            if case let .success(sessionID) = result {
              self.connection.close(sessionID: sessionID)
            }
            return
          }
          switch result {
          case let .failure(error):
            self.fail(error)
          case let .success(sessionID):
            self.sessionID = sessionID
            self.feedLeadSilence(sessionID: sessionID)
          }
        }
      }
    }
  }

  func append(samples: [Float]) {
    guard !samples.isEmpty else {
      return
    }
    queue.async {
      guard self.active, !self.finishRequested else {
        return
      }
      let remaining = Self.maximumRecordedSamples - self.accumulated.count
      guard remaining > 0 else {
        return
      }
      let capped = samples.count > remaining ? Array(samples.prefix(remaining)) : samples
      self.accumulated.append(contentsOf: capped)
      self.pending.append(contentsOf: capped)
      self.onAmplitude(RimeFlowVoiceRefinePlanner.amplitude(for: capped))
      if self.ready, !self.draining {
        self.drainNext()
      }
    }
  }

  func finish() {
    queue.async {
      guard self.active, !self.finishRequested else {
        return
      }
      self.finishRequested = true
      if self.ready, !self.draining, self.pendingOffset >= self.pending.count {
        self.finishStream()
      }
    }
  }

  func cancel() {
    queue.async {
      guard self.active else {
        return
      }
      self.active = false
      self.finished = true
      self.pending.removeAll(keepingCapacity: false)
      if let sessionID = self.sessionID {
        self.connection.close(sessionID: sessionID)
      }
      self.sessionID = nil
    }
  }

  private func feedLeadSilence(sessionID: UInt64) {
    let silence = [Float](repeating: 0, count: Self.leadSamples)
    connection.feed(sessionID: sessionID, samples: silence, returnText: false) { result in
      self.queue.async {
        guard self.active else {
          return
        }
        switch result {
        case let .failure(error):
          self.fail(error)
        case .success:
          self.ready = true
          self.drainNext()
        }
      }
    }
  }

  private func drainNext() {
    guard active, ready, !draining, !finished, let sessionID else {
      return
    }
    let available = pending.count - pendingOffset
    if available > 0 {
      let count = min(Self.feedChunkSamples, available)
      let start = pendingOffset
      let end = start + count
      let chunk = Array(pending[start..<end])
      pendingOffset = end
      if pendingOffset > 32_000, pendingOffset * 2 > pending.count {
        pending.removeFirst(pendingOffset)
        pendingOffset = 0
      }
      draining = true
      connection.feed(sessionID: sessionID, samples: chunk, returnText: true) { result in
        self.queue.async {
          guard self.active else {
            return
          }
          self.draining = false
          switch result {
          case let .failure(error):
            self.fail(error)
          case let .success(text):
            if let text, !text.isEmpty {
              let cleaned = RimeFlowVoiceText.cleanTranscript(text)
              if !cleaned.isEmpty, cleaned != self.lastPartial {
                self.lastPartial = cleaned
                self.onPartial(cleaned)
              }
            }
            self.drainNext()
          }
        }
      }
      return
    }
    if finishRequested {
      finishStream()
    }
  }

  private func finishStream() {
    guard active, ready, !draining, !finished, let sessionID else {
      return
    }
    finished = true
    let recorded = accumulated
    connection.finish(
      sessionID: sessionID,
      silenceSamples: Self.finishSilenceSamples
    ) { result in
      self.queue.async {
        guard self.active else {
          return
        }
        self.sessionID = nil
        switch result {
        case let .failure(error):
          self.fail(error)
        case let .success(raw):
          let streamed = RimeFlowVoiceText.cleanTranscript(raw)
          let pieces = RimeFlowVoiceRefinePlanner.refinePieces(from: recorded)
          if pieces.isEmpty {
            self.deliver(streamed)
          } else {
            self.decodePieces(pieces, index: 0, parts: [], fallback: streamed)
          }
        }
      }
    }
  }

  private func decodePieces(
    _ pieces: [[Float]],
    index: Int,
    parts: [String],
    fallback: String
  ) {
    guard active else {
      return
    }
    guard index < pieces.count else {
      let joined = RimeFlowVoiceText.joinSentences(parts)
      deliver(joined.isEmpty ? fallback : joined)
      return
    }
    connection.offlineDecode(
      modelDirectory: modelDirectory,
      samples: pieces[index]
    ) { result in
      self.queue.async {
        guard self.active else {
          return
        }
        switch result {
        case let .failure(error):
          if fallback.isEmpty {
            self.fail(error)
          } else {
            self.deliver(fallback)
          }
        case let .success(raw):
          let cleaned = RimeFlowVoiceText.cleanTranscript(raw)
          var updated = parts
          if !cleaned.isEmpty {
            updated.append(cleaned)
          }
          self.decodePieces(pieces, index: index + 1, parts: updated, fallback: fallback)
        }
      }
    }
  }

  private func deliver(_ raw: String) {
    guard active else {
      return
    }
    active = false
    let text = RimeFlowVoicePostProcessor.process(raw: raw).text
    onFinal(text)
  }

  private func fail(_ error: Error) {
    guard active else {
      return
    }
    active = false
    finished = true
    if let sessionID {
      connection.close(sessionID: sessionID)
      self.sessionID = nil
    }
    let message = (error as? LocalizedError)?.errorDescription ?? "离线识别失败"
    onError(message)
  }
}
