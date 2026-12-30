import AppKit
import Foundation

enum RimeFlowAppInputMode: String, Codable, CaseIterable {
  case chinese
  case english

  var title: String {
    switch self {
    case .chinese:
      return "中文"
    case .english:
      return "英文"
    }
  }

  var asciiMode: Bool {
    self == .english
  }
}

enum RimeFlowAppDefaultMode: String, Codable, CaseIterable {
  case followCurrent
  case chinese
  case english

  var title: String {
    switch self {
    case .followCurrent:
      return "跟随当前"
    case .chinese:
      return "中文"
    case .english:
      return "英文"
    }
  }

  var inputMode: RimeFlowAppInputMode? {
    switch self {
    case .followCurrent:
      return nil
    case .chinese:
      return .chinese
    case .english:
      return .english
    }
  }
}

struct RimeFlowAppRuleEntry: Equatable {
  let appID: String
  let displayName: String
  let ruleMode: RimeFlowAppInputMode?
  let overrideMode: RimeFlowAppInputMode?

  var effectiveMode: RimeFlowAppInputMode? {
    overrideMode ?? ruleMode
  }
}

final class RimeFlowAppRulesStore {
  static let shared = RimeFlowAppRulesStore()
  static let didChangeNotification = Notification.Name("RimeFlowAppRulesStoreDidChange")

  private static let defaultsKey = "RimeFlowAppRules.v1"

  private struct State: Codable {
    var enabled: Bool
    var defaultMode: RimeFlowAppDefaultMode
    var rules: [String: RimeFlowAppInputMode]
    var overrides: [String: RimeFlowAppInputMode]
    var displayNames: [String: String]
  }

  private let defaults: UserDefaults
  private var state: State

  private init(defaults: UserDefaults = .standard) {
    self.defaults = defaults
    if let data = defaults.data(forKey: Self.defaultsKey),
       let decoded = try? JSONDecoder().decode(State.self, from: data) {
      state = decoded
    } else {
      state = State(
        enabled: true,
        defaultMode: .followCurrent,
        rules: [:],
        overrides: [:],
        displayNames: [:]
      )
    }
  }

  var enabled: Bool {
    state.enabled
  }

  var defaultMode: RimeFlowAppDefaultMode {
    state.defaultMode
  }

  func effectiveMode(for appID: String) -> RimeFlowAppInputMode? {
    guard state.enabled, !appID.isEmpty, appID != Bundle.main.bundleIdentifier else {
      return nil
    }
    return state.overrides[appID] ?? state.rules[appID] ?? state.defaultMode.inputMode
  }

  func recordManualMode(asciiMode: Bool, for appID: String) {
    guard state.enabled, !appID.isEmpty, appID != Bundle.main.bundleIdentifier else {
      return
    }
    let mode: RimeFlowAppInputMode = asciiMode ? .english : .chinese
    guard state.overrides[appID] != mode else {
      return
    }
    state.overrides[appID] = mode
    if state.displayNames[appID] == nil {
      state.displayNames[appID] = Self.applicationDisplayName(appID) ?? appID
    }
    persist()
  }

  func setRule(_ mode: RimeFlowAppInputMode?, for appID: String, displayName: String? = nil) {
    guard !appID.isEmpty else {
      return
    }
    if let mode {
      state.rules[appID] = mode
    } else {
      state.rules.removeValue(forKey: appID)
    }
    state.overrides.removeValue(forKey: appID)
    if let displayName, !displayName.isEmpty {
      state.displayNames[appID] = displayName
    }
    removeDisplayNameIfUnused(appID)
    persist()
  }

  func clearOverride(for appID: String) {
    guard state.overrides.removeValue(forKey: appID) != nil else {
      return
    }
    removeDisplayNameIfUnused(appID)
    persist()
  }

  func removeAppRule(for appID: String) {
    state.rules.removeValue(forKey: appID)
    state.overrides.removeValue(forKey: appID)
    state.displayNames.removeValue(forKey: appID)
    persist()
  }

  func setEnabled(_ enabled: Bool) {
    guard state.enabled != enabled else {
      return
    }
    state.enabled = enabled
    persist()
  }

  func setDefaultMode(_ mode: RimeFlowAppDefaultMode) {
    guard state.defaultMode != mode else {
      return
    }
    state.defaultMode = mode
    persist()
  }

  func entries() -> [RimeFlowAppRuleEntry] {
    let appIDs = Set(state.rules.keys).union(state.overrides.keys)
    return appIDs.map { appID in
      RimeFlowAppRuleEntry(
        appID: appID,
        displayName: displayName(for: appID),
        ruleMode: state.rules[appID],
        overrideMode: state.overrides[appID]
      )
    }.sorted { lhs, rhs in
      lhs.displayName.localizedCaseInsensitiveCompare(rhs.displayName) == .orderedAscending
    }
  }

  func displayName(for appID: String) -> String {
    if let name = state.displayNames[appID], !name.isEmpty {
      return name
    }
    return Self.applicationDisplayName(appID) ?? appID
  }

  static func applicationDisplayName(_ appID: String) -> String? {
    if let running = NSWorkspace.shared.runningApplications.first(where: { $0.bundleIdentifier == appID }),
       let name = running.localizedName, !name.isEmpty {
      return name
    }
    guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: appID) else {
      return nil
    }
    if let bundle = Bundle(url: url) {
      if let name = bundle.localizedInfoDictionary?["CFBundleDisplayName"] as? String, !name.isEmpty {
        return name
      }
      if let name = bundle.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String, !name.isEmpty {
        return name
      }
      if let name = bundle.object(forInfoDictionaryKey: "CFBundleName") as? String, !name.isEmpty {
        return name
      }
    }
    return url.deletingPathExtension().lastPathComponent
  }

  private func removeDisplayNameIfUnused(_ appID: String) {
    if state.rules[appID] == nil && state.overrides[appID] == nil {
      state.displayNames.removeValue(forKey: appID)
    }
  }

  private func persist() {
    if let data = try? JSONEncoder().encode(state) {
      defaults.set(data, forKey: Self.defaultsKey)
    }
    NotificationCenter.default.post(name: Self.didChangeNotification, object: self)
  }
}
