import Darwin
import Foundation

private typealias FFIVersionFn = @convention(c) () -> UnsafeMutablePointer<CChar>?
private typealias FFISetDataDirFn = @convention(c) (UnsafePointer<CChar>?) -> Int32
private typealias FFICapabilitiesFn = @convention(c) (UnsafePointer<CChar>?) -> UnsafeMutablePointer<CChar>?
private typealias FFIProviderCreateFn = @convention(c) (UnsafePointer<CChar>?) -> UnsafeMutableRawPointer?
private typealias FFIProviderFreeFn = @convention(c) (UnsafeMutableRawPointer?) -> Void
private typealias FFIEventCallback = @convention(c) (
  UnsafeMutableRawPointer?,
  UInt64,
  Int32,
  Int32,
  UnsafePointer<CChar>?
) -> Void
private typealias FFISessionStartFn = @convention(c) (
  UnsafeRawPointer?,
  UInt64,
  FFIEventCallback?,
  UnsafeMutableRawPointer?
) -> UnsafeMutableRawPointer?
private typealias FFISessionFeedFn = @convention(c) (
  UnsafeMutableRawPointer?,
  UnsafePointer<Float>?,
  Int
) -> Int32
private typealias FFISessionFinishFn = @convention(c) (UnsafeMutableRawPointer?) -> Int32
private typealias FFISessionCancelFn = @convention(c) (UnsafeMutableRawPointer?) -> Void
private typealias FFISessionFreeFn = @convention(c) (UnsafeMutableRawPointer?) -> Void
private typealias FFIStringFreeFn = @convention(c) (UnsafeMutablePointer<CChar>?) -> Void

private struct RimeFlowVoiceFFISymbols {
  let handle: UnsafeMutableRawPointer
  let version: FFIVersionFn
  let setDataDir: FFISetDataDirFn
  let capabilitiesJSON: FFICapabilitiesFn?
  let providerCreate: FFIProviderCreateFn
  let providerFree: FFIProviderFreeFn
  let sessionStart: FFISessionStartFn
  let sessionFeed: FFISessionFeedFn
  let sessionFinish: FFISessionFinishFn
  let sessionCancel: FFISessionCancelFn
  let sessionFree: FFISessionFreeFn
  let stringFree: FFIStringFreeFn

  static func load(from path: String) throws -> RimeFlowVoiceFFISymbols {
    guard !path.isEmpty, FileManager.default.isReadableFile(atPath: path) else {
      throw RimeFlowVoiceProviderError(
        code: .unavailable,
        message: "Optional online voice library is not installed at \(path)"
      )
    }
    guard let handle = dlopen(path, RTLD_NOW | RTLD_LOCAL) else {
      let detail = dlerror().map { String(cString: $0) } ?? "unknown loader error"
      throw RimeFlowVoiceProviderError(code: .unavailable, message: detail)
    }
    func resolve<T>(_ name: String) throws -> T {
      guard let symbol = dlsym(handle, name) else {
        dlclose(handle)
        throw RimeFlowVoiceProviderError(
          code: .protocolViolation,
          message: "Missing required voice provider symbol \(name)"
        )
      }
      return unsafeBitCast(symbol, to: T.self)
    }
    let optionalCaps: FFICapabilitiesFn? = dlsym(handle, "voice_engine_capabilities_json").map {
      unsafeBitCast($0, to: FFICapabilitiesFn.self)
    }
    return RimeFlowVoiceFFISymbols(
      handle: handle,
      version: try resolve("voice_engine_version"),
      setDataDir: try resolve("voice_engine_set_data_dir"),
      capabilitiesJSON: optionalCaps,
      providerCreate: try resolve("voice_engine_provider_create"),
      providerFree: try resolve("voice_engine_provider_free"),
      sessionStart: try resolve("voice_engine_session_start"),
      sessionFeed: try resolve("voice_engine_session_feed_f32"),
      sessionFinish: try resolve("voice_engine_session_finish"),
      sessionCancel: try resolve("voice_engine_session_cancel"),
      sessionFree: try resolve("voice_engine_session_free"),
      stringFree: try resolve("voice_engine_string_free")
    )
  }
}

private func rimeFlowMapFFIErrorCode(_ code: Int32) -> RimeFlowVoiceProviderError.Code {
  switch code {
  case 1: return .timeout
  case 2: return .network
  case 3: return .authentication
  case 4: return .rateLimited
  case 5: return .invalidAudio
  case 6: return .protocolViolation
  case 7: return .cancelled
  case 8: return .unavailable
  default: return .internalFailure
  }
}

private final class RimeFlowVoiceFFICallbackBox {
  private let lock = NSLock()
  private var guardState: RimeFlowVoiceSessionGuard
  private let emit: (RimeFlowVoiceProviderEvent) -> Void

  init(sessionID: UInt64, emit: @escaping (RimeFlowVoiceProviderEvent) -> Void) {
    self.guardState = RimeFlowVoiceSessionGuard(sessionID: sessionID)
    self.emit = emit
  }

  func receive(sessionID: UInt64, kind: Int32, errorCode: Int32, text: String?) {
    let event: RimeFlowVoiceProviderEvent
    switch kind {
    case 1:
      event = .partial(sessionID: sessionID, text: text ?? "")
    case 2:
      event = .final(sessionID: sessionID, text: text ?? "")
    case 3:
      let err = RimeFlowVoiceProviderError(
        code: rimeFlowMapFFIErrorCode(errorCode),
        message: text ?? "online voice provider error"
      )
      event = .error(sessionID: sessionID, error: err)
    case 4:
      event = .closed(sessionID: sessionID)
    default:
      return
    }
    lock.lock()
    let accepted = guardState.accept(event)
    lock.unlock()
    if case .success = accepted {
      emit(event)
    }
  }

  func cancel() {
    lock.lock()
    guardState.cancel()
    lock.unlock()
  }
}

private let rimeFlowFFIEventTrampoline: FFIEventCallback = {
  userData, sessionID, kind, errorCode, textPointer in
  guard let userData else { return }
  let box = Unmanaged<RimeFlowVoiceFFICallbackBox>.fromOpaque(userData).takeUnretainedValue()
  let text = textPointer.map { String(cString: $0) }
  box.receive(sessionID: sessionID, kind: kind, errorCode: errorCode, text: text)
}

final class RimeFlowVoiceFFISession: RimeFlowVoiceProviderSession {
  private let owner: RimeFlowVoiceFFIProvider
  private let symbols: RimeFlowVoiceFFISymbols
  private var sessionHandle: UnsafeMutableRawPointer?
  private var callbackBox: RimeFlowVoiceFFICallbackBox?
  private var callbackPtr: UnsafeMutableRawPointer?
  private var finished = false

  fileprivate init(
    owner: RimeFlowVoiceFFIProvider,
    symbols: RimeFlowVoiceFFISymbols,
    sessionHandle: UnsafeMutableRawPointer,
    callbackBox: RimeFlowVoiceFFICallbackBox,
    callbackPtr: UnsafeMutableRawPointer
  ) {
    self.owner = owner
    self.symbols = symbols
    self.sessionHandle = sessionHandle
    self.callbackBox = callbackBox
    self.callbackPtr = callbackPtr
  }

  deinit {
    if !finished {
      cancel()
    }
    if let sessionHandle {
      symbols.sessionFree(sessionHandle)
      self.sessionHandle = nil
    }
    if let callbackPtr {
      Unmanaged<RimeFlowVoiceFFICallbackBox>.fromOpaque(callbackPtr).release()
      self.callbackPtr = nil
    }
    callbackBox = nil
  }

  func feed(_ pcm: [Float]) throws {
    guard let sessionHandle, !finished else {
      throw RimeFlowVoiceProviderError(code: .cancelled, message: "session is closed")
    }
    let status = pcm.withUnsafeBufferPointer { buffer in
      symbols.sessionFeed(sessionHandle, buffer.baseAddress, buffer.count)
    }
    if status != 0 {
      throw RimeFlowVoiceProviderError(
        code: rimeFlowMapFFIErrorCode(status),
        message: "online voice session rejected audio frame"
      )
    }
  }

  func finish() throws {
    guard let sessionHandle, !finished else { return }
    finished = true
    let status = symbols.sessionFinish(sessionHandle)
    if status != 0 {
      throw RimeFlowVoiceProviderError(
        code: rimeFlowMapFFIErrorCode(status),
        message: "online voice session failed to finalize"
      )
    }
  }

  func cancel() {
    guard !finished else { return }
    finished = true
    callbackBox?.cancel()
    if let sessionHandle {
      symbols.sessionCancel(sessionHandle)
    }
  }
}

/// Optional runtime loader for an external online voice library implementing
/// the shared C ABI. No provider implementation or credentials live in this
/// public client repository.
final class RimeFlowVoiceFFIProvider: RimeFlowVoiceProvider {
  let capabilities: RimeFlowVoiceProviderCapabilities
  private let symbols: RimeFlowVoiceFFISymbols
  private let providerHandle: UnsafeMutableRawPointer

  init(libraryPath: String, channelID: String, dataDirectory: URL? = nil) throws {
    let trimmedChannel = channelID.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmedChannel.isEmpty else {
      throw RimeFlowVoiceProviderError(
        code: .unavailable,
        message: "Online voice channel identifier must not be empty"
      )
    }
    let symbols = try RimeFlowVoiceFFISymbols.load(from: libraryPath)
    if let dataDirectory {
      _ = dataDirectory.path.withCString { symbols.setDataDir($0) }
    }
    guard let handle = trimmedChannel.withCString({ symbols.providerCreate($0) }) else {
      dlclose(symbols.handle)
      throw RimeFlowVoiceProviderError(
        code: .unavailable,
        message: "Requested online voice channel is unavailable"
      )
    }
    self.symbols = symbols
    self.providerHandle = handle
    self.capabilities = Self.readCapabilities(symbols: symbols, channelID: trimmedChannel)
  }

  deinit {
    symbols.providerFree(providerHandle)
    dlclose(symbols.handle)
  }

  private static func readCapabilities(
    symbols: RimeFlowVoiceFFISymbols,
    channelID: String
  ) -> RimeFlowVoiceProviderCapabilities {
    guard let fetch = symbols.capabilitiesJSON,
      let raw = channelID.withCString({ fetch($0) })
    else {
      return RimeFlowVoiceProviderCapabilities(
        streamingPartials: true,
        punctuation: true,
        languages: ["zh-CN"],
        maxUtteranceSeconds: 120,
        authRequired: false
      )
    }
    defer { symbols.stringFree(raw) }
    let jsonData = Data(String(cString: raw).utf8)
    if let object = (try? JSONSerialization.jsonObject(with: jsonData)) as? [String: Any] {
      let maxMs = object["max_utterance_ms"] as? Int
      return RimeFlowVoiceProviderCapabilities(
        streamingPartials: object["streaming_partials"] as? Bool ?? true,
        punctuation: object["punctuation"] as? Bool ?? true,
        languages: object["languages"] as? [String] ?? ["zh-CN"],
        maxUtteranceSeconds: maxMs.map { $0 / 1_000 },
        authRequired: object["auth_required"] as? Bool ?? false
      )
    }
    return RimeFlowVoiceProviderCapabilities(
      streamingPartials: true,
      punctuation: true,
      languages: ["zh-CN"],
      maxUtteranceSeconds: 120,
      authRequired: false
    )
  }

  func start(
    sessionID: UInt64,
    options _: RimeFlowVoiceSessionOptions,
    emit: @escaping (RimeFlowVoiceProviderEvent) -> Void
  ) throws -> RimeFlowVoiceProviderSession {
    let box = RimeFlowVoiceFFICallbackBox(sessionID: sessionID, emit: emit)
    let userData = Unmanaged.passRetained(box).toOpaque()
    guard let session = symbols.sessionStart(
      providerHandle,
      sessionID,
      rimeFlowFFIEventTrampoline,
      userData
    ) else {
      Unmanaged<RimeFlowVoiceFFICallbackBox>.fromOpaque(userData).release()
      throw RimeFlowVoiceProviderError(
        code: .unavailable,
        message: "Failed to start online voice provider session"
      )
    }
    return RimeFlowVoiceFFISession(
      owner: self,
      symbols: symbols,
      sessionHandle: session,
      callbackBox: box,
      callbackPtr: userData
    )
  }
}
