import AppKit
import Carbon
import Foundation

enum RimeFlowVoiceError: LocalizedError {
  case unsupportedPlatform
  case notInstalled
  case microphoneDenied
  case secureInput
  case shortcutUnavailable(String)
  case invalidManifest(String)
  case signatureInvalid
  case downloadFailed(String)
  case checksumMismatch
  case insufficientDiskSpace(String)
  case archiveUnsafe
  case helperFailed(String)

  var errorDescription: String? {
    switch self {
    case .unsupportedPlatform:
      return "当前平台暂不支持离线语音包。"
    case .notInstalled:
      return "尚未安装离线语音包，请先在设置中下载。"
    case .microphoneDenied:
      return "未获得麦克风权限，请在系统设置中允许 RimeFlow 使用麦克风。"
    case .secureInput:
      return "当前处于安全输入状态，未启动语音输入。"
    case let .shortcutUnavailable(message):
      return message
    case let .invalidManifest(message):
      return "语音包清单无效：\(message)"
    case .signatureInvalid:
      return "语音包签名校验失败，已取消安装。"
    case let .downloadFailed(message):
      return "下载失败：\(message)"
    case .checksumMismatch:
      return "语音包校验失败，请重试。"
    case let .insufficientDiskSpace(message):
      return "磁盘空间不足：\(message)"
    case .archiveUnsafe:
      return "语音包包含不安全的路径，已取消安装。"
    case let .helperFailed(message):
      return "离线语音组件异常：\(message)"
    }
  }
}

struct RimeFlowVoiceShortcut: Codable, Equatable {
  var keyCode: UInt16
  var modifiersRaw: UInt
  var keyLabel: String

  static let defaultShortcut = RimeFlowVoiceShortcut(
    keyCode: 61,
    modifiers: [],
    keyLabel: "右 Option"
  )

  init(keyCode: UInt16, modifiers: NSEvent.ModifierFlags, keyLabel: String) {
    self.keyCode = keyCode
    self.modifiersRaw = Self.normalized(modifiers).rawValue
    self.keyLabel = keyLabel
  }

  var modifiers: NSEvent.ModifierFlags {
    NSEvent.ModifierFlags(rawValue: modifiersRaw)
  }

  var displayName: String {
    if Self.modifierFlag(for: keyCode) != nil {
      return keyLabel
    }
    return Self.modifierPrefix(for: modifiers) + keyLabel
  }

  func matchesPress(_ event: NSEvent) -> Bool {
    if Self.modifierFlag(for: keyCode) != nil {
      guard event.type == .flagsChanged, event.keyCode == keyCode else {
        return false
      }
      return Self.keyIsDown(keyCode)
    }
    guard event.type == .keyDown, !event.isARepeat, event.keyCode == keyCode else {
      return false
    }
    return Self.normalized(event.modifierFlags) == modifiers
  }

  func matchesRelease(_ event: NSEvent) -> Bool {
    if Self.modifierFlag(for: keyCode) != nil {
      guard event.type == .flagsChanged, event.keyCode == keyCode else {
        return false
      }
      return !Self.keyIsDown(keyCode)
    }
    return event.type == .keyUp && event.keyCode == keyCode
  }

  static func capture(from event: NSEvent) -> Result<RimeFlowVoiceShortcut, RimeFlowVoiceError> {
    if event.type == .flagsChanged {
      guard let name = modifierKeyName(for: event.keyCode) else {
        return .failure(.shortcutUnavailable("请使用右侧修饰键或组合键。"))
      }
      guard keyIsDown(event.keyCode) else {
        return .failure(.shortcutUnavailable("请按住要绑定的按键。"))
      }
      let shortcut = RimeFlowVoiceShortcut(
        keyCode: event.keyCode,
        modifiers: [],
        keyLabel: name
      )
      return validate(shortcut)
    }
    guard event.type == .keyDown, !event.isARepeat else {
      return .failure(.shortcutUnavailable("请按下要绑定的按键。"))
    }
    guard event.keyCode != 53 else {
      return .failure(.shortcutUnavailable("已取消快捷键录制。"))
    }
    let modifiers = normalized(event.modifierFlags)
    guard modifiers.contains(.command)
      || modifiers.contains(.option)
      || modifiers.contains(.control)
      || modifiers.contains(.function) else {
      return .failure(.shortcutUnavailable("组合键至少需要 Command、Option、Control 或 Fn。"))
    }
    let label = event.charactersIgnoringModifiers?
      .trimmingCharacters(in: .whitespacesAndNewlines)
      .uppercased()
    let shortcut = RimeFlowVoiceShortcut(
      keyCode: event.keyCode,
      modifiers: modifiers,
      keyLabel: label?.isEmpty == false ? label! : keyName(for: event.keyCode)
    )
    return validate(shortcut)
  }

  static func validate(
    _ shortcut: RimeFlowVoiceShortcut
  ) -> Result<RimeFlowVoiceShortcut, RimeFlowVoiceError> {
    if let modifierFlag = modifierFlag(for: shortcut.keyCode) {
      let allowed: [NSEvent.ModifierFlags] = [.option, .command, .function]
      guard allowed.contains(modifierFlag), shortcut.keyCode != 58, shortcut.keyCode != 55 else {
        return .failure(.shortcutUnavailable("请使用右 Option、右 Command 或 Fn。"))
      }
      return .success(shortcut)
    }
    let modifiers = shortcut.modifiers
    guard modifiers.contains(.command)
      || modifiers.contains(.option)
      || modifiers.contains(.control)
      || modifiers.contains(.function) else {
      return .failure(.shortcutUnavailable("组合键至少需要 Command、Option、Control 或 Fn。"))
    }
    if isSystemReserved(shortcut) {
      return .failure(.shortcutUnavailable("该组合键与系统快捷键冲突，请更换。"))
    }
    return .success(shortcut)
  }

  private static func isSystemReserved(_ shortcut: RimeFlowVoiceShortcut) -> Bool {
    let modifiers = shortcut.modifiers
    if shortcut.keyCode == 49, modifiers == [.command] || modifiers == [.control] {
      return true
    }
    if shortcut.keyCode == 49, modifiers == [.command, .option] {
      return true
    }
    if shortcut.keyCode == 48, modifiers == [.command] {
      return true
    }
    return false
  }

  private static func normalized(_ flags: NSEvent.ModifierFlags) -> NSEvent.ModifierFlags {
    flags.intersection([.command, .option, .control, .shift, .function])
  }

  private static func keyIsDown(_ keyCode: UInt16) -> Bool {
    CGEventSource.keyState(.combinedSessionState, key: CGKeyCode(keyCode))
  }

  private static func modifierFlag(for keyCode: UInt16) -> NSEvent.ModifierFlags? {
    switch keyCode {
    case 54, 55:
      return .command
    case 58, 61:
      return .option
    case 59, 62:
      return .control
    case 56, 60:
      return .shift
    case 63:
      return .function
    default:
      return nil
    }
  }

  private static func modifierKeyName(for keyCode: UInt16) -> String? {
    switch keyCode {
    case 54: return "右 Command"
    case 55: return "左 Command"
    case 58: return "左 Option"
    case 61: return "右 Option"
    case 59: return "左 Control"
    case 62: return "右 Control"
    case 63: return "Fn"
    default: return nil
    }
  }

  private static func modifierPrefix(for flags: NSEvent.ModifierFlags) -> String {
    var prefix = ""
    if flags.contains(.control) { prefix += "⌃" }
    if flags.contains(.option) { prefix += "⌥" }
    if flags.contains(.shift) { prefix += "⇧" }
    if flags.contains(.command) { prefix += "⌘" }
    if flags.contains(.function) { prefix += "Fn+" }
    return prefix
  }

  private static func keyName(for keyCode: UInt16) -> String {
    switch keyCode {
    case 36: return "Return"
    case 48: return "Tab"
    case 49: return "Space"
    case 51: return "Delete"
    case 53: return "Esc"
    case 123: return "←"
    case 124: return "→"
    case 125: return "↓"
    case 126: return "↑"
    default: return "按键 \(keyCode)"
    }
  }
}

final class RimeFlowVoicePreferencesStore {
  static let shared = RimeFlowVoicePreferencesStore()

  private let defaults: UserDefaults
  private let enabledKey = "rimeflow.voice.enabled"
  private let shortcutKey = "rimeflow.voice.shortcut"
  private let modelKey = "rimeflow.voice.model"

  init(defaults: UserDefaults = .standard) {
    self.defaults = defaults
  }

  var isEnabled: Bool {
    get { defaults.bool(forKey: enabledKey) }
    set { defaults.set(newValue, forKey: enabledKey) }
  }

  var shortcut: RimeFlowVoiceShortcut {
    get {
      guard let data = defaults.data(forKey: shortcutKey),
            let shortcut = try? JSONDecoder().decode(
              RimeFlowVoiceShortcut.self,
              from: data
            ),
            case .success = RimeFlowVoiceShortcut.validate(shortcut) else {
        return .defaultShortcut
      }
      return shortcut
    }
    set {
      guard case .success = RimeFlowVoiceShortcut.validate(newValue),
            let data = try? JSONEncoder().encode(newValue) else {
        return
      }
      defaults.set(data, forKey: shortcutKey)
    }
  }

  var modelID: String {
    get { defaults.string(forKey: modelKey) ?? "localx" }
    set { defaults.set(newValue, forKey: modelKey) }
  }

  func resetShortcut() {
    shortcut = .defaultShortcut
  }
}

enum RimeFlowVoiceText {
  static func cleanTranscript(_ value: String) -> String {
    let stripped = stripAngleTags(value).trimmingCharacters(in: .whitespacesAndNewlines)
    return normalizeTechTerms(tidyCJKSpacing(stripped))
  }

  static func joinSentences(_ parts: [String]) -> String {
    var output = ""
    for part in parts where !part.isEmpty {
      if let previous = output.last, let next = part.first,
         !isCJK(previous), !isCJK(next) {
        output.append(" ")
      }
      output.append(part)
    }
    return output
  }

  private static func stripAngleTags(_ text: String) -> String {
    var output = ""
    var remainder = Substring(text)
    while let open = remainder.firstIndex(of: "<") {
      output.append(contentsOf: remainder[..<open])
      guard let close = remainder[open...].firstIndex(of: ">") else {
        return output
      }
      remainder = remainder[remainder.index(after: close)...]
    }
    output.append(contentsOf: remainder)
    return output
  }

  private static func tidyCJKSpacing(_ text: String) -> String {
    let characters = Array(text)
    var output = ""
    var index = 0
    while index < characters.count {
      if !characters[index].isWhitespace {
        output.append(characters[index])
        index += 1
        continue
      }
      var next = index
      while next < characters.count, characters[next].isWhitespace {
        next += 1
      }
      if let previous = output.last, next < characters.count {
        let following = characters[next]
        let asciiPunctuation = ",.!?;:%]})\n".contains(following)
        let cjkPair = isCJK(previous) && isCJK(following)
        let beforeCJKPunctuation = isCJK(previous) && isCJKPunctuation(following)
        let afterCJKPunctuation = isCJKPunctuation(previous)
          && (isCJK(following) || isCJKPunctuation(following))
        if !asciiPunctuation && !cjkPair && !beforeCJKPunctuation && !afterCJKPunctuation {
          output.append(" ")
        }
      }
      index = next
    }
    return output
  }

  private static func normalizeTechTerms(_ text: String) -> String {
    let characters = Array(text)
    guard characters.contains(where: isCJK) else {
      return text
    }
    var output = ""
    var index = 0
    while index < characters.count {
      if !isASCIIAlphanumeric(characters[index])
        || (index > 0 && isASCIITermCharacter(characters[index - 1])) {
        output.append(characters[index])
        index += 1
        continue
      }
      let start = index
      while index < characters.count, isASCIITermCharacter(characters[index]) {
        index += 1
      }
      var end = index
      while end > start, characters[end - 1] == "." {
        end -= 1
      }
      let token = String(characters[start..<end])
      if let fixed = canonicalTerm(token.lowercased()) {
        output.append(fixed)
      } else {
        output.append(token)
      }
      if end < index {
        output.append(contentsOf: characters[end..<index])
      }
    }
    return output
  }

  private static func canonicalTerm(_ lowercased: String) -> String? {
    switch lowercased {
    case "api": return "API"
    case "json": return "JSON"
    case "http": return "HTTP"
    case "https": return "HTTPS"
    case "html": return "HTML"
    case "css": return "CSS"
    case "sql": return "SQL"
    case "sdk": return "SDK"
    case "mb": return "MB"
    case "gb": return "GB"
    case "kb": return "KB"
    case "tb": return "TB"
    case "cpu": return "CPU"
    case "gpu": return "GPU"
    case "url": return "URL"
    case "grpc": return "gRPC"
    case "github": return "GitHub"
    case "python": return "Python"
    case "typescript": return "TypeScript"
    case "javascript": return "JavaScript"
    case "node.js": return "Node.js"
    case "docker": return "Docker"
    case "kubernetes": return "Kubernetes"
    case "redis": return "Redis"
    case "websocket": return "WebSocket"
    case "react": return "React"
    case "linux": return "Linux"
    case "macos": return "macOS"
    case "windows": return "Windows"
    case "ios": return "iOS"
    case "android": return "Android"
    case "openai": return "OpenAI"
    case "chatgpt": return "ChatGPT"
    case "codex": return "Codex"
    default: return nil
    }
  }

  private static func isASCIIAlphanumeric(_ character: Character) -> Bool {
    guard character.unicodeScalars.count == 1,
          let scalar = character.unicodeScalars.first else {
      return false
    }
    return (48...57).contains(scalar.value)
      || (65...90).contains(scalar.value)
      || (97...122).contains(scalar.value)
  }

  private static func isASCIITermCharacter(_ character: Character) -> Bool {
    isASCIIAlphanumeric(character) || ".+#-".contains(character)
  }

  private static func isCJK(_ character: Character) -> Bool {
    guard let scalar = character.unicodeScalars.first?.value else {
      return false
    }
    return (0x3400...0x4DBF).contains(scalar)
      || (0x4E00...0x9FFF).contains(scalar)
      || (0xF900...0xFAFF).contains(scalar)
  }

  private static func isCJKPunctuation(_ character: Character) -> Bool {
    "，。！？；：、（）《》〈〉【】「」『』“”‘’".contains(character)
  }
}

struct RimeFlowVoiceStageFailure: Equatable {
  let stage: String
  let message: String
}

struct RimeFlowVoicePostProcessResult: Equatable {
  let text: String
  let appliedStages: [String]
  let failures: [RimeFlowVoiceStageFailure]
}

struct RimeFlowVoicePostProcessStage {
  let name: String
  let transform: (String) throws -> String
}

enum RimeFlowVoicePostProcessor {
  static func process(
    raw: String,
    punctuation: RimeFlowVoicePostProcessStage? = nil,
    polish: RimeFlowVoicePostProcessStage? = nil
  ) -> RimeFlowVoicePostProcessResult {
    var text = RimeFlowVoiceText.cleanTranscript(raw)
    var appliedStages: [String] = []
    var failures: [RimeFlowVoiceStageFailure] = []
    guard !text.isEmpty else {
      return RimeFlowVoicePostProcessResult(
        text: text,
        appliedStages: appliedStages,
        failures: failures
      )
    }
    for stage in [punctuation, polish].compactMap({ $0 }) {
      do {
        let next = try stage.transform(text)
        if next.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
          failures.append(
            RimeFlowVoiceStageFailure(
              stage: stage.name,
              message: "stage returned empty text"
            )
          )
        } else {
          text = next
          appliedStages.append(stage.name)
        }
      } catch {
        failures.append(
          RimeFlowVoiceStageFailure(
            stage: stage.name,
            message: error.localizedDescription
          )
        )
      }
    }
    return RimeFlowVoicePostProcessResult(
      text: text,
      appliedStages: appliedStages,
      failures: failures
    )
  }
}

struct RimeFlowVoiceProviderCapabilities: Equatable {
  let streamingPartials: Bool
  let punctuation: Bool
  let languages: [String]
  let maxUtteranceSeconds: Int?
  let authRequired: Bool
}

struct RimeFlowVoiceSessionOptions: Equatable {
  var language: String?
  var punctuation: Bool
}

struct RimeFlowVoiceProviderError: Error, Equatable {
  enum Code: String {
    case timeout
    case network
    case authentication
    case rateLimited = "rate_limited"
    case invalidAudio = "invalid_audio"
    case protocolViolation = "protocol"
    case cancelled
    case unavailable
    case internalFailure = "internal"
  }

  let code: Code
  let message: String

  var retryable: Bool {
    switch code {
    case .timeout, .network, .rateLimited, .unavailable:
      return true
    case .authentication, .invalidAudio, .protocolViolation, .cancelled, .internalFailure:
      return false
    }
  }
}

enum RimeFlowVoiceProviderEvent: Equatable {
  case partial(sessionID: UInt64, text: String)
  case final(sessionID: UInt64, text: String)
  case error(sessionID: UInt64, error: RimeFlowVoiceProviderError)
  case closed(sessionID: UInt64)

  var sessionID: UInt64 {
    switch self {
    case let .partial(sessionID, _),
      let .final(sessionID, _),
      let .error(sessionID, _),
      let .closed(sessionID):
      return sessionID
    }
  }
}

enum RimeFlowVoiceSessionEvent: Equatable {
  case partial(String)
  case final(String)
  case error(RimeFlowVoiceProviderError)
  case closed
}

enum RimeFlowVoiceSessionGateRejection: Error, Equatable {
  case staleSession
  case inactiveSession
}

struct RimeFlowVoiceSessionGuard {
  enum State {
    case active
    case finalized
    case cancelled
    case closed
  }

  let sessionID: UInt64
  private(set) var state: State = .active

  var isActive: Bool {
    state == .active
  }

  mutating func cancel() {
    if state == .active {
      state = .cancelled
    }
  }

  mutating func accept(
    _ event: RimeFlowVoiceProviderEvent
  ) -> Result<RimeFlowVoiceSessionEvent?, RimeFlowVoiceSessionGateRejection> {
    guard event.sessionID == sessionID else {
      return .failure(.staleSession)
    }
    switch event {
    case let .partial(_, text):
      guard state == .active else {
        return .failure(.inactiveSession)
      }
      return .success(.partial(text))
    case let .final(_, text):
      guard state == .active else {
        return .failure(.inactiveSession)
      }
      state = .finalized
      return .success(.final(text))
    case let .error(_, error):
      guard state == .active || state == .finalized else {
        return .failure(.inactiveSession)
      }
      state = .closed
      return .success(.error(error))
    case .closed:
      guard state != .closed else {
        return .failure(.inactiveSession)
      }
      state = .closed
      return .success(.closed)
    }
  }
}

protocol RimeFlowVoiceProviderSession: AnyObject {
  func feed(_ pcm: [Float]) throws
  func finish() throws
  func cancel()
}

protocol RimeFlowVoiceProvider {
  var capabilities: RimeFlowVoiceProviderCapabilities { get }
  func start(
    sessionID: UInt64,
    options: RimeFlowVoiceSessionOptions,
    emit: @escaping (RimeFlowVoiceProviderEvent) -> Void
  ) throws -> RimeFlowVoiceProviderSession
}

enum RimeFlowVoiceRefinePlanner {
  static let sampleRate = 16_000
  static let leadSamples = 3_200
  static let tailSamples = 12_800
  static let maximumOfflineSamples = 320_000
  static let minimumSpeechSamples = 1_600
  private static let searchWindow = 1_600
  private static let searchStep = 320

  static func refinePieces(from samples: [Float]) -> [[Float]] {
    guard samples.count >= minimumSpeechSamples else {
      return []
    }
    let maximumReal = maximumOfflineSamples - leadSamples - tailSamples
    if samples.count <= maximumReal {
      return [wrap(samples)]
    }
    var pieces: [[Float]] = []
    var start = 0
    while samples.count - start > maximumReal {
      let endLimit = start + maximumReal
      let from = start + maximumReal * 3 / 4
      var bestCut = endLimit
      var bestEnergy = Float.greatestFiniteMagnitude
      var position = from
      while position + searchWindow <= endLimit {
        let energy = blockEnergy(samples, start: position, count: searchWindow)
        if energy < bestEnergy {
          bestEnergy = energy
          bestCut = position
        }
        position += searchStep
      }
      if bestCut <= start {
        bestCut = endLimit
      }
      pieces.append(wrap(Array(samples[start..<bestCut])))
      start = bestCut
    }
    if start < samples.count {
      pieces.append(wrap(Array(samples[start...])))
    }
    return pieces
  }

  static func amplitude(for samples: [Float]) -> Float {
    guard !samples.isEmpty else {
      return 0
    }
    let energy = blockEnergy(samples, start: 0, count: samples.count)
    return min(1, sqrt(energy) * 10)
  }

  private static func wrap(_ samples: [Float]) -> [Float] {
    var piece = [Float](repeating: 0, count: leadSamples)
    piece.append(contentsOf: samples)
    piece.append(contentsOf: [Float](repeating: 0, count: tailSamples))
    return piece
  }

  private static func blockEnergy(
    _ samples: [Float],
    start: Int,
    count: Int
  ) -> Float {
    guard count > 0 else {
      return 0
    }
    var sum: Float = 0
    let end = min(samples.count, start + count)
    for index in start..<end {
      sum += samples[index] * samples[index]
    }
    return sum / Float(max(1, end - start))
  }
}
