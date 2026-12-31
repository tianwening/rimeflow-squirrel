import AppKit
import CryptoKit
import Darwin
import Foundation

enum RimeFlowAppearanceMode: String, Codable, CaseIterable, Equatable {
  case system
  case light
  case dark

  var title: String {
    switch self {
    case .system:
      return "跟随系统"
    case .light:
      return "浅色"
    case .dark:
      return "深色"
    }
  }

  var appearance: NSAppearance? {
    switch self {
    case .system:
      return nil
    case .light:
      return NSAppearance(named: .aqua)
    case .dark:
      return NSAppearance(named: .darkAqua)
    }
  }

  var previewIsDark: Bool {
    switch self {
    case .system:
      let style = UserDefaults.standard.persistentDomain(
        forName: UserDefaults.globalDomain
      )?["AppleInterfaceStyle"] as? String
      return style == "Dark"
    case .light:
      return false
    case .dark:
      return true
    }
  }
}

enum RimeFlowCandidateLayout: String, Codable, CaseIterable, Equatable {
  case horizontal
  case vertical

  var title: String {
    switch self {
    case .horizontal:
      return "横向"
    case .vertical:
      return "竖向"
    }
  }

  var configValue: String {
    switch self {
    case .horizontal:
      return "linear"
    case .vertical:
      return "stacked"
    }
  }

  init?(configValue: String?) {
    switch configValue {
    case "linear":
      self = .horizontal
    case "stacked":
      self = .vertical
    default:
      return nil
    }
  }
}

enum RimeFlowNotificationMode: String, CaseIterable, Equatable {
  case appropriate
  case always
  case never

  var title: String {
    switch self {
    case .appropriate:
      return "智能"
    case .always:
      return "始终"
    case .never:
      return "关闭"
    }
  }
}

struct RimeFlowStylePreferences: Equatable {
  static let defaultFontFace = "PingFangSC-Medium"
  static let defaultCandidateFormat = "[label]  [candidate] [comment]"
  static let commonFonts: [(title: String, value: String)] = [
    ("苹方 · 中黑（默认）", "PingFangSC-Medium"),
    ("苹方 · 常规", "PingFangSC-Regular"),
    ("系统字体", ".AppleSystemUIFont"),
    ("冬青黑体", "Hiragino Sans GB"),
    ("华文黑体 · 细", "STHeitiSC-Light"),
    ("Avenir", "Avenir"),
    ("Menlo", "Menlo"),
  ]
  static let formatPresets: [(title: String, value: String)] = [
    ("1 词", "[label] [candidate]"),
    ("1. 词", "[label]. [candidate]"),
    ("1 词 注", "[label]  [candidate] [comment]"),
  ]

  var inlinePreedit = true
  var inlineCandidate = false
  var showPaging = false
  var fontFace = RimeFlowStylePreferences.defaultFontFace
  var fontPoint = 16
  var labelFontPoint = 14
  var commentFontPoint = 16
  var candidateFormat = RimeFlowStylePreferences.defaultCandidateFormat
  var lineSpacing = 10
  var preeditSpacing = 8
  var cornerRadius = 13
  var hilitedCornerRadius = 9
  var borderWidth = 0
  var borderHeight = 0
  var alphaPercent = 100
  var translucency = false
  var shadowSize = 0
  var memorizeSize = true
  var notificationMode: RimeFlowNotificationMode = .appropriate

  static let defaults = RimeFlowStylePreferences()

  func patchUpdates(from previous: RimeFlowStylePreferences) -> [(key: String, value: String)] {
    var updates = [(key: String, value: String)]()
    if inlinePreedit != previous.inlinePreedit {
      updates.append(("style/inline_preedit", inlinePreedit ? "true" : "false"))
    }
    if inlineCandidate != previous.inlineCandidate {
      updates.append(("style/inline_candidate", inlineCandidate ? "true" : "false"))
    }
    if showPaging != previous.showPaging {
      updates.append(("style/show_paging", showPaging ? "true" : "false"))
    }
    if fontFace != previous.fontFace {
      updates.append(("style/font_face", fontFace))
    }
    if fontPoint != previous.fontPoint {
      updates.append(("style/font_point", String(fontPoint)))
    }
    if labelFontPoint != previous.labelFontPoint {
      updates.append(("style/label_font_point", String(labelFontPoint)))
    }
    if commentFontPoint != previous.commentFontPoint {
      updates.append(("style/comment_font_point", String(commentFontPoint)))
    }
    if candidateFormat != previous.candidateFormat {
      updates.append(("style/candidate_format", candidateFormat))
    }
    if lineSpacing != previous.lineSpacing {
      updates.append(("style/line_spacing", String(lineSpacing)))
    }
    if preeditSpacing != previous.preeditSpacing {
      updates.append(("style/spacing", String(preeditSpacing)))
    }
    if cornerRadius != previous.cornerRadius {
      updates.append(("style/corner_radius", String(cornerRadius)))
    }
    if hilitedCornerRadius != previous.hilitedCornerRadius {
      updates.append(("style/hilited_corner_radius", String(hilitedCornerRadius)))
    }
    if borderWidth != previous.borderWidth {
      updates.append(("style/border_width", String(borderWidth)))
    }
    if borderHeight != previous.borderHeight {
      updates.append(("style/border_height", String(borderHeight)))
    }
    if alphaPercent != previous.alphaPercent {
      let formatted = String(format: "%.2f", Double(alphaPercent) / 100.0)
      updates.append(("style/alpha", formatted))
    }
    if translucency != previous.translucency {
      updates.append(("style/translucency", translucency ? "true" : "false"))
    }
    if shadowSize != previous.shadowSize {
      updates.append(("style/shadow_size", String(shadowSize)))
    }
    if memorizeSize != previous.memorizeSize {
      updates.append(("style/memorize_size", memorizeSize ? "true" : "false"))
    }
    if notificationMode != previous.notificationMode {
      updates.append(("show_notifications_when", notificationMode.rawValue))
    }
    return updates
  }
}

enum RimeFlowThemeError: LocalizedError {
  case invalidTitle
  case invalidNumber(String)
  case invalidColor(String)
  case invalidThemeFile(String)
  case unsupportedConfig(String)
  case unsafeThemePath(String)
  case themeDirectoryUnavailable(String)
  case builtInThemeIsReadOnly
  case missingTheme(String)
  case themeChanged(String)
  case sharedThemeFile(String)

  var errorDescription: String? {
    switch self {
    case .invalidTitle:
      return "主题名称不能为空，且不能超过 80 个字符。"
    case .invalidNumber(let field):
      return "\(field) 超出允许范围或不是有效数字。"
    case .invalidColor(let field):
      return "\(field) 不是有效的 Rime 颜色值。"
    case .invalidThemeFile(let message):
      return "主题文件格式无效：\(message)"
    case .unsupportedConfig(let message):
      return "无法安全修改现有配置：\(message)"
    case .unsafeThemePath(let message):
      return "主题文件路径不安全：\(message)"
    case .themeDirectoryUnavailable(let message):
      return "不能使用用户主题目录：\(message)"
    case .builtInThemeIsReadOnly:
      return "内置主题为只读，请先复制为我的主题。"
    case .missingTheme(let message):
      return "找不到主题：\(message)"
    case .themeChanged(let message):
      return "主题文件已变化，请刷新列表后重试：\(message)"
    case .sharedThemeFile(let message):
      return "主题文件归属不唯一，已保留只读：\(message)"
    }
  }
}

enum RimeFlowColor {
  static func components(_ value: String) -> (alpha: Int, red: Int, green: Int, blue: Int)? {
    let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
    guard trimmed.lowercased().hasPrefix("0x") else {
      return nil
    }
    let hex = String(trimmed.dropFirst(2))
    guard hex.count == 6 || hex.count == 8,
          hex.allSatisfy(\.isHexDigit) else {
      return nil
    }
    let characters = Array(hex)
    if characters.count == 8 {
      guard let alpha = Int(String(characters[0...1]), radix: 16),
            let blue = Int(String(characters[2...3]), radix: 16),
            let green = Int(String(characters[4...5]), radix: 16),
            let red = Int(String(characters[6...7]), radix: 16) else {
        return nil
      }
      return (alpha, red, green, blue)
    }
    guard let blue = Int(String(characters[0...1]), radix: 16),
          let green = Int(String(characters[2...3]), radix: 16),
          let red = Int(String(characters[4...5]), radix: 16) else {
      return nil
    }
    return (255, red, green, blue)
  }

  static func normalized(_ value: String) -> String? {
    guard let components = components(value) else {
      return nil
    }
    return String(
      format: "0x%02X%02X%02X%02X",
      components.alpha,
      components.blue,
      components.green,
      components.red
    )
  }

  static func color(_ value: String) -> NSColor? {
    guard let components = components(value) else {
      return nil
    }
    return NSColor(
      srgbRed: CGFloat(components.red) / 255,
      green: CGFloat(components.green) / 255,
      blue: CGFloat(components.blue) / 255,
      alpha: CGFloat(components.alpha) / 255
    )
  }

  static func hex(_ color: NSColor) -> String? {
    guard let converted = color.usingColorSpace(.sRGB) else {
      return nil
    }
    func channel(_ value: CGFloat) -> Int {
      Int(round(min(1, max(0, value)) * 255))
    }
    return String(
      format: "0x%02X%02X%02X%02X",
      channel(converted.alphaComponent),
      channel(converted.blueComponent),
      channel(converted.greenComponent),
      channel(converted.redComponent)
    )
  }
}

struct RimeFlowThemePalette: Equatable {
  let name: String
  let backgroundHex: String
  let accentHex: String
  let borderHex: String?

  var background: NSColor {
    RimeFlowColor.color(backgroundHex) ?? .windowBackgroundColor
  }

  var accent: NSColor {
    RimeFlowColor.color(accentHex) ?? .controlAccentColor
  }
}

struct RimeFlowThemeScheme: Equatable {
  let values: [String: String]

  var name: String {
    values["name"] ?? ""
  }

  var palette: RimeFlowThemePalette {
    RimeFlowThemePalette(
      name: name,
      backgroundHex: RimeFlowColor.normalized(values["back_color"] ?? "") ?? "0xFFFFFFFF",
      accentHex: RimeFlowColor.normalized(
        values["hilited_candidate_back_color"] ?? values["hilited_back_color"] ?? ""
      ) ?? "0xFF808080",
      borderHex: values["border_color"].flatMap(RimeFlowColor.normalized)
    )
  }

  func string(_ key: String) -> String? {
    values[key]
  }

  func integer(_ key: String, default fallback: Int) -> Int {
    guard let raw = values[key], let value = Double(raw) else {
      return fallback
    }
    return Int(value.rounded())
  }

  func validate() throws {
    guard RimeFlowColor.components(values["back_color"] ?? "") != nil else {
      throw RimeFlowThemeError.invalidColor("back_color")
    }
    let highlightedBack = values["hilited_candidate_back_color"] ?? values["hilited_back_color"] ?? ""
    guard RimeFlowColor.components(highlightedBack) != nil else {
      throw RimeFlowThemeError.invalidColor("hilited_candidate_back_color")
    }
    let text = values["candidate_text_color"] ?? values["text_color"] ?? ""
    guard RimeFlowColor.components(text) != nil else {
      throw RimeFlowThemeError.invalidColor("candidate_text_color")
    }
    for key in ["border_color", "text_color", "candidate_text_color", "hilited_candidate_text_color"] {
      if let raw = values[key], RimeFlowColor.components(raw) == nil {
        throw RimeFlowThemeError.invalidColor(key)
      }
    }
    for key in ["corner_radius", "border_height", "border_width", "font_point"] {
      if let raw = values[key], Double(raw) == nil {
        throw RimeFlowThemeError.invalidNumber(key)
      }
    }
  }
}

struct RimeFlowThemeSchemeEdits: Equatable {
  let background: String
  let highlightedBackground: String
  let candidateText: String
  let highlightedCandidateText: String
  let border: String
  let cornerRadius: Int
  let borderHeight: Int
  let borderWidth: Int
  let fontPoint: Int

  var keyValues: [(key: String, value: String)] {
    [
      ("back_color", background),
      ("hilited_candidate_back_color", highlightedBackground),
      ("candidate_text_color", candidateText),
      ("hilited_candidate_text_color", highlightedCandidateText),
      ("border_color", border),
      ("corner_radius", String(cornerRadius)),
      ("border_height", String(borderHeight)),
      ("border_width", String(borderWidth)),
      ("font_point", String(fontPoint)),
    ]
  }

  func validate(mode: String) throws {
    for (key, value) in keyValues {
      if key.hasSuffix("_color") {
        guard RimeFlowColor.components(value) != nil else {
          throw RimeFlowThemeError.invalidColor("\(mode).\(key)")
        }
      }
    }
    guard (0...30).contains(cornerRadius) else {
      throw RimeFlowThemeError.invalidNumber("\(mode).corner_radius")
    }
    guard (-20...20).contains(borderHeight), (-20...20).contains(borderWidth) else {
      throw RimeFlowThemeError.invalidNumber("\(mode).border_height / border_width")
    }
    guard (8...32).contains(fontPoint) else {
      throw RimeFlowThemeError.invalidNumber("\(mode).font_point")
    }
  }
}

struct RimeFlowThemeEdits: Equatable {
  let title: String
  let light: RimeFlowThemeSchemeEdits
  let dark: RimeFlowThemeSchemeEdits
}

enum RimeFlowThemeOrigin: Equatable {
  case builtIn
  case user
}

struct RimeFlowThemeRecord: Equatable {
  let identifier: String
  let title: String
  let detail: String
  let origin: RimeFlowThemeOrigin
  let lightSchemeID: String
  let darkSchemeID: String
  let fileURL: URL?
  let light: RimeFlowThemeScheme
  let dark: RimeFlowThemeScheme

  var isBuiltIn: Bool {
    origin == .builtIn
  }

  var isUserTheme: Bool {
    origin == .user
  }

  var fileDisplayName: String {
    fileURL?.lastPathComponent ?? ""
  }

  var lightPalette: RimeFlowThemePalette {
    light.palette
  }

  var darkPalette: RimeFlowThemePalette {
    dark.palette
  }

  func schemeID(dark: Bool) -> String {
    dark ? darkSchemeID : lightSchemeID
  }
}

struct RimeFlowThemeIssue: Equatable {
  let fileName: String
  let message: String
}

struct RimeFlowThemeCatalog: Equatable {
  let themes: [RimeFlowThemeRecord]
  let issues: [RimeFlowThemeIssue]

  var builtInThemes: [RimeFlowThemeRecord] {
    themes.filter(\.isBuiltIn)
  }

  var userThemes: [RimeFlowThemeRecord] {
    themes.filter(\.isUserTheme)
  }
}

struct RimeFlowThemeFileIdentity: Equatable {
  let device: UInt64
  let inode: UInt64
  let mode: UInt32
  let ownerUserID: UInt32
  let ownerGroupID: UInt32
  let size: Int64
  let modificationSeconds: Int64
  let modificationNanoseconds: Int64
  let contentDigest: String
}

struct RimeFlowThemeDeleteFailure: Equatable {
  let identifier: String
  let title: String
  let reason: String
}

struct RimeFlowThemeBatchDeleteResult: Equatable {
  let deleted: [RimeFlowThemeRecord]
  let failures: [RimeFlowThemeDeleteFailure]
  let fallbackTheme: RimeFlowThemeRecord?
  let darkReferenceFollowedCurrent: Bool
  let configurationUpdated: Bool
  let configurationError: String?
  let reloadFailed: Bool
  let requiresRefresh: Bool
}

enum RimeFlowThemeBatchDeleteError: LocalizedError {
  case emptySelection
  case invalidSelection(String)
  case staleSelection(String)
  case defaultUnavailable
  case configurationUnavailable(String)

  var errorDescription: String? {
    switch self {
    case .emptySelection:
      return "请选择要删除的自定义皮肤。"
    case .invalidSelection(let message):
      return "所选皮肤不可删除：\(message)"
    case .staleSelection(let message):
      return "皮肤列表已发生变化，请刷新后重新选择：\(message)"
    case .defaultUnavailable:
      return "内置默认皮肤不可用，无法安全回退，未删除任何皮肤。"
    case .configurationUnavailable(let message):
      return "无法安全更新外观配置，未删除任何皮肤：\(message)"
    }
  }
}

final class RimeFlowThemeBatchDeletionCoordinator {
  typealias DeleteHandler = (RimeFlowThemeRecord, RimeFlowThemeFileIdentity) throws -> Void
  typealias ReconcileHandler = ([RimeFlowThemeRecord], RimeFlowThemeRecord?, String?) throws -> Void

  private let store: RimeFlowThemeStore
  private let deleteHandler: DeleteHandler?
  private let reconcileHandler: ReconcileHandler?

  init(
    store: RimeFlowThemeStore,
    deleteHandler: DeleteHandler? = nil,
    reconcileHandler: ReconcileHandler? = nil
  ) {
    self.store = store
    self.deleteHandler = deleteHandler
    self.reconcileHandler = reconcileHandler
  }

  func execute(
    targets: [(theme: RimeFlowThemeRecord, identity: RimeFlowThemeFileIdentity)],
    appliedThemeID: String?,
    appliedLightSchemeID: String?,
    appliedDarkSchemeID: String?,
    defaultThemeID: String?,
    reload: () -> Bool
  ) throws -> RimeFlowThemeBatchDeleteResult {
    guard !targets.isEmpty else {
      throw RimeFlowThemeBatchDeleteError.emptySelection
    }
    let requestedIDs = targets.map(\.theme.identifier)
    guard Set(requestedIDs).count == requestedIDs.count else {
      throw RimeFlowThemeBatchDeleteError.invalidSelection("选择中包含重复项")
    }

    let latestCatalog = store.loadCatalog()
    let byID = Dictionary(uniqueKeysWithValues: latestCatalog.themes.map {
      ($0.identifier, $0)
    })
    var verified: [(theme: RimeFlowThemeRecord, identity: RimeFlowThemeFileIdentity)] = []
    for target in targets {
      guard let current = byID[target.theme.identifier] else {
        throw RimeFlowThemeBatchDeleteError.staleSelection(target.theme.title)
      }
      guard current.isUserTheme else {
        throw RimeFlowThemeBatchDeleteError.invalidSelection(
          "内置皮肤受保护：\(current.title)"
        )
      }
      let sameFileRecords = latestCatalog.userThemes.filter {
        $0.fileURL?.standardizedFileURL == current.fileURL?.standardizedFileURL
      }
      guard sameFileRecords.count == 1 else {
        throw RimeFlowThemeBatchDeleteError.invalidSelection(
          "\(current.title) 的文件由多个方案共用"
        )
      }
      let currentIdentity: RimeFlowThemeFileIdentity
      do {
        currentIdentity = try store.captureUserThemeIdentity(current)
      } catch {
        throw RimeFlowThemeBatchDeleteError.staleSelection(
          "\(current.title)：\(error.localizedDescription)"
        )
      }
      guard currentIdentity == target.identity else {
        throw RimeFlowThemeBatchDeleteError.staleSelection(
          "\(current.title) 的文件内容、身份或权限已变化"
        )
      }
      verified.append((current, currentIdentity))
    }

    let appliedLight = appliedLightSchemeID ?? ""
    let appliedDark = appliedDarkSchemeID ?? ""
    let deletesAppliedLight = verified.contains {
      $0.theme.lightSchemeID == appliedLight
    } || (appliedThemeID != nil &&
      requestedIDs.contains(appliedThemeID!))
    let fallback: RimeFlowThemeRecord?
    if deletesAppliedLight {
      fallback = latestCatalog.themes.first(where: {
        $0.identifier == defaultThemeID && $0.isBuiltIn
      }) ?? store.openBuiltInDefault(in: latestCatalog)
      guard fallback != nil else {
        throw RimeFlowThemeBatchDeleteError.defaultUnavailable
      }
    } else {
      fallback = nil
    }

    do {
      try store.validateManagedConfigurationWritable()
    } catch {
      throw RimeFlowThemeBatchDeleteError.configurationUnavailable(
        error.localizedDescription
      )
    }

    var deleted: [RimeFlowThemeRecord] = []
    var failures: [RimeFlowThemeDeleteFailure] = []
    var requiresRefresh = false
    for (index, item) in verified.enumerated() {
      do {
        if let deleteHandler {
          try deleteHandler(item.theme, item.identity)
        } else {
          try store.deleteUserTheme(
            item.theme,
            matching: item.identity
          )
        }
        deleted.append(item.theme)
      } catch {
        failures.append(RimeFlowThemeDeleteFailure(
          identifier: item.theme.identifier,
          title: item.theme.title,
          reason: error.localizedDescription
        ))
        if case RimeFlowThemeError.themeChanged(_) = error {
          requiresRefresh = true
          for remaining in verified[(index + 1)...] {
            failures.append(RimeFlowThemeDeleteFailure(
              identifier: remaining.theme.identifier,
              title: remaining.theme.title,
              reason: "前一个文件发生变化，已停止操作，请刷新后重试。"
            ))
          }
          break
        }
        if case RimeFlowThemeError.unsafeThemePath(_) = error {
          requiresRefresh = true
        }
      }
    }

    guard !deleted.isEmpty else {
      return RimeFlowThemeBatchDeleteResult(
        deleted: [],
        failures: failures,
        fallbackTheme: nil,
        darkReferenceFollowedCurrent: false,
        configurationUpdated: false,
        configurationError: nil,
        reloadFailed: false,
        requiresRefresh: requiresRefresh
      )
    }

    let catalogAfterDelete = store.loadCatalog()
    let deletedIDs = Set(deleted.map(\.identifier))
    let deletedDarkReferences = deleted.contains {
      $0.darkSchemeID == appliedDark
    }
    let appliedThemeDeleted = deletedIDs.contains(appliedThemeID ?? "")
      || deleted.contains { $0.lightSchemeID == appliedLight }

    var resolvedFallback: RimeFlowThemeRecord?
    if appliedThemeDeleted {
      guard let latestFallback = catalogAfterDelete.themes.first(where: {
        $0.identifier == fallback?.identifier && $0.isBuiltIn
      }) ?? store.openBuiltInDefault(in: catalogAfterDelete) else {
        return RimeFlowThemeBatchDeleteResult(
          deleted: deleted,
          failures: failures,
          fallbackTheme: nil,
          darkReferenceFollowedCurrent: false,
          configurationUpdated: false,
          configurationError: "内置默认皮肤不可用，文件已删除，但配置尚未更新。请恢复内置资源后重新打开设置并再次应用默认皮肤。",
          reloadFailed: false,
          requiresRefresh: true
        )
      }
      resolvedFallback = latestFallback
    }

    var followedCurrent = false
    var darkSchemeID: String?
    if !appliedThemeDeleted && deletedDarkReferences {
      let currentLightTheme = catalogAfterDelete.themes.first {
        $0.lightSchemeID == appliedLight
      }
      if let currentLightTheme {
        darkSchemeID = currentLightTheme.darkSchemeID
      } else if let defaultTheme = store.openBuiltInDefault(in: catalogAfterDelete) {
        darkSchemeID = defaultTheme.darkSchemeID
      }
      followedCurrent = darkSchemeID != nil
    }

    var configurationUpdated = false
    var configurationError: String?
    do {
      let reconcile: ReconcileHandler
      if let reconcileHandler {
        reconcile = reconcileHandler
      } else {
        reconcile = { [store] themes, fallbackTheme, darkID in
          try store.reconcileUserThemes(
            themes,
            fallback: fallbackTheme,
            darkSchemeID: darkID
          )
        }
      }
      try reconcile(
        catalogAfterDelete.userThemes,
        resolvedFallback,
        darkSchemeID
      )
      configurationUpdated = true
    } catch {
      configurationError = error.localizedDescription
    }

    let reloadFailed = configurationError == nil ? !reload() : false
    return RimeFlowThemeBatchDeleteResult(
      deleted: deleted,
      failures: failures,
      fallbackTheme: resolvedFallback,
      darkReferenceFollowedCurrent: followedCurrent,
      configurationUpdated: configurationUpdated,
      configurationError: configurationError,
      reloadFailed: reloadFailed,
      requiresRefresh: requiresRefresh || configurationError != nil || reloadFailed
    )
  }
}

struct RimeFlowBuiltInThemeSpec: Equatable {
  let id: String
  let lightSchemeID: String
  let darkSchemeID: String
  let title: String
  let detail: String
}

enum RimeFlowBuiltInThemes {
  static let all: [RimeFlowBuiltInThemeSpec] = [
    RimeFlowBuiltInThemeSpec(
      id: "ink",
      lightSchemeID: "rimeflow_ink_light",
      darkSchemeID: "rimeflow_ink_dark",
      title: "宣纸 / 墨夜",
      detail: "默认推荐 · 温润纸感，朱砂点睛"
    ),
    RimeFlowBuiltInThemeSpec(
      id: "sea",
      lightSchemeID: "rimeflow_sea_light",
      darkSchemeID: "rimeflow_sea_dark",
      title: "海盐 / 深海",
      detail: "冷白海雾，清透蓝调"
    ),
    RimeFlowBuiltInThemeSpec(
      id: "jade",
      lightSchemeID: "rimeflow_jade_light",
      darkSchemeID: "rimeflow_jade_dark",
      title: "青岚 / 松夜",
      detail: "竹白松绿，清新耐看"
    ),
    RimeFlowBuiltInThemeSpec(
      id: "sunset",
      lightSchemeID: "rimeflow_sunset_light",
      darkSchemeID: "rimeflow_sunset_dark",
      title: "霞光 / 暮紫",
      detail: "杏桃玫瑰，暮紫夜色"
    ),
    RimeFlowBuiltInThemeSpec(
      id: "native_blue",
      lightSchemeID: "rimeflow_native_light",
      darkSchemeID: "rimeflow_native_dark",
      title: "原生蓝 / 暗夜蓝",
      detail: "macOS 原生蓝，明暗成对"
    ),
  ]
}

final class RimeFlowThemeStore {
  let userDirectory: URL
  let sharedSupportDirectory: URL
  let themesDirectory: URL
  let squirrelCustomURL: URL
  let defaultCustomURL: URL
  let appearanceURL: URL

  private let fileManager: FileManager
  private let managedThemeKeyPrefix = "preset_color_schemes/rimeflow_user_"

  init(
    userDirectory: URL,
    sharedSupportDirectory: URL,
    fileManager: FileManager = .default
  ) {
    self.userDirectory = userDirectory.standardizedFileURL
    self.sharedSupportDirectory = sharedSupportDirectory.standardizedFileURL
    themesDirectory = self.userDirectory.appendingPathComponent("themes", isDirectory: true)
    squirrelCustomURL = self.userDirectory.appendingPathComponent("squirrel.custom.yaml")
    defaultCustomURL = self.userDirectory.appendingPathComponent("default.custom.yaml")
    appearanceURL = self.userDirectory.appendingPathComponent("rimeflow.yaml")
    self.fileManager = fileManager
  }

  func loadCatalog() -> RimeFlowThemeCatalog {
    var issues = [RimeFlowThemeIssue]()
    var themes = [RimeFlowThemeRecord]()
    let builtInSchemes: [String: [String: String]]
    do {
      builtInSchemes = try RimeFlowThemeYAML.parseBuiltInSchemes(
        at: sharedSupportDirectory.appendingPathComponent("squirrel.yaml")
      )
    } catch {
      builtInSchemes = [:]
      issues.append(RimeFlowThemeIssue(
        fileName: "squirrel.yaml",
        message: "无法读取内置皮肤：\(error.localizedDescription)"
      ))
    }

    for spec in RimeFlowBuiltInThemes.all {
      guard let lightValues = builtInSchemes[spec.lightSchemeID],
            let darkValues = builtInSchemes[spec.darkSchemeID] else {
        issues.append(RimeFlowThemeIssue(
          fileName: "squirrel.yaml",
          message: "缺少内置皮肤 \(spec.lightSchemeID) / \(spec.darkSchemeID)"
        ))
        continue
      }
      let light = RimeFlowThemeScheme(values: lightValues)
      let dark = RimeFlowThemeScheme(values: darkValues)
      do {
        try light.validate()
        try dark.validate()
        themes.append(RimeFlowThemeRecord(
          identifier: "builtin:\(spec.id)",
          title: spec.title,
          detail: spec.detail,
          origin: .builtIn,
          lightSchemeID: spec.lightSchemeID,
          darkSchemeID: spec.darkSchemeID,
          fileURL: nil,
          light: light,
          dark: dark
        ))
      } catch {
        issues.append(RimeFlowThemeIssue(
          fileName: "squirrel.yaml",
          message: "内置皮肤 \(spec.title) 无效：\(error.localizedDescription)"
        ))
      }
    }

    guard fileManager.fileExists(atPath: themesDirectory.path) else {
      return RimeFlowThemeCatalog(themes: themes, issues: issues)
    }

    do {
      if isSymbolicLink(themesDirectory) {
        issues.append(RimeFlowThemeIssue(
          fileName: "themes",
          message: "主题目录不能是符号链接，已忽略"
        ))
        return RimeFlowThemeCatalog(themes: themes, issues: issues)
      }
      let files = try fileManager.contentsOfDirectory(
        at: themesDirectory,
        includingPropertiesForKeys: [.isRegularFileKey, .isSymbolicLinkKey],
        options: [.skipsHiddenFiles]
      )
      let sortedFiles = files.sorted {
        $0.lastPathComponent.localizedCaseInsensitiveCompare($1.lastPathComponent) == .orderedAscending
      }
      for fileURL in sortedFiles {
        guard Self.isAllowedThemeFile(fileURL) else {
          if fileURL.pathExtension.lowercased() == "yaml" {
            issues.append(RimeFlowThemeIssue(
              fileName: fileURL.lastPathComponent,
              message: "文件名只能包含字母、数字、下划线和连字符"
            ))
          }
          continue
        }
        let resourceValues = try fileURL.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey])
        guard resourceValues.isSymbolicLink != true, resourceValues.isRegularFile == true else {
          issues.append(RimeFlowThemeIssue(
            fileName: fileURL.lastPathComponent,
            message: "不是普通文件，已忽略"
          ))
          continue
        }
        do {
          let text = try String(contentsOf: fileURL, encoding: .utf8)
          let stem = fileURL.deletingPathExtension().lastPathComponent
          let parsed = try RimeFlowThemeYAML.parseThemeFile(text: text, fallbackTitle: stem)
          let light = RimeFlowThemeScheme(values: parsed.light)
          let dark = RimeFlowThemeScheme(values: parsed.dark)
          try light.validate()
          try dark.validate()
          let token = Self.schemeToken(for: stem)
          let title = parsed.title?.trimmingCharacters(in: .whitespacesAndNewlines)
          let resolvedTitle = if let title, !title.isEmpty {
            title
          } else if !light.name.isEmpty {
            light.name
          } else {
            stem
          }
          themes.append(RimeFlowThemeRecord(
            identifier: "user:\(fileURL.lastPathComponent)",
            title: resolvedTitle,
            detail: "我的主题 · \(fileURL.lastPathComponent)",
            origin: .user,
            lightSchemeID: "rimeflow_user_\(token)_light",
            darkSchemeID: "rimeflow_user_\(token)_dark",
            fileURL: fileURL,
            light: light,
            dark: dark
          ))
        } catch {
          issues.append(RimeFlowThemeIssue(
            fileName: fileURL.lastPathComponent,
            message: error.localizedDescription
          ))
        }
      }
    } catch {
      issues.append(RimeFlowThemeIssue(
        fileName: "themes",
        message: "无法读取用户主题目录：\(error.localizedDescription)"
      ))
    }

    let builtIns = themes.filter(\.isBuiltIn)
    let userThemes = themes.filter(\.isUserTheme).sorted {
      $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending
    }
    return RimeFlowThemeCatalog(themes: builtIns + userThemes, issues: issues)
  }

  func createTheme(copying source: RimeFlowThemeRecord, title: String) throws -> RimeFlowThemeRecord {
    let trimmedTitle = try validatedTitle(title)
    let directory = try preparedThemesDirectory()
    let targetURL = try uniqueThemeURL(
      preferredStem: Self.suggestedStem(for: source),
      in: directory
    )
    let content: String
    if source.isBuiltIn {
      var light = source.light.values
      var dark = source.dark.values
      light["name"] = "\(trimmedTitle) · 浅色"
      dark["name"] = "\(trimmedTitle) · 深色"
      content = RimeFlowThemeYAML.renderThemeFile(title: trimmedTitle, light: light, dark: dark)
    } else {
      guard let sourceURL = source.fileURL else {
        throw RimeFlowThemeError.missingTheme(source.title)
      }
      let validatedSourceURL = try validatedThemeFileURL(sourceURL)
      let original = try String(contentsOf: validatedSourceURL, encoding: .utf8)
      content = try RimeFlowThemeYAML.updateTopLevelScalar(
        text: original,
        key: "name",
        value: trimmedTitle
      )
    }
    _ = try RimeFlowThemeYAML.parseThemeFile(
      text: content,
      fallbackTitle: targetURL.deletingPathExtension().lastPathComponent
    )
    try atomicWrite(content, to: targetURL)
    let catalog = loadCatalog()
    guard let created = catalog.themes.first(where: {
      $0.fileURL?.standardizedFileURL == targetURL.standardizedFileURL
    }) else {
      throw RimeFlowThemeError.invalidThemeFile(targetURL.lastPathComponent)
    }
    return created
  }

  func createTheme(
    copying source: RimeFlowThemeRecord,
    edits: RimeFlowThemeEdits
  ) throws -> RimeFlowThemeRecord {
    let title = try validatedTitle(edits.title)
    try edits.light.validate(mode: "light")
    try edits.dark.validate(mode: "dark")
    let directory = try preparedThemesDirectory()
    let targetURL = try uniqueThemeURL(
      preferredStem: Self.suggestedStem(for: source),
      in: directory
    )
    var light = source.light.values
    var dark = source.dark.values
    light["name"] = "\(title) · 浅色"
    dark["name"] = "\(title) · 深色"
    for (key, value) in edits.light.keyValues {
      light[key] = value
    }
    for (key, value) in edits.dark.keyValues {
      dark[key] = value
    }
    let content = RimeFlowThemeYAML.renderThemeFile(title: title, light: light, dark: dark)
    _ = try RimeFlowThemeYAML.parseThemeFile(
      text: content,
      fallbackTitle: targetURL.deletingPathExtension().lastPathComponent
    )
    try atomicWrite(content, to: targetURL)
    let catalog = loadCatalog()
    guard let created = catalog.themes.first(where: {
      $0.fileURL?.standardizedFileURL == targetURL.standardizedFileURL
    }) else {
      throw RimeFlowThemeError.invalidThemeFile(targetURL.lastPathComponent)
    }
    return created
  }

  func saveUserTheme(
    _ theme: RimeFlowThemeRecord,
    edits: RimeFlowThemeEdits
  ) throws -> RimeFlowThemeRecord {
    guard theme.isUserTheme else {
      throw RimeFlowThemeError.builtInThemeIsReadOnly
    }
    let title = try validatedTitle(edits.title)
    try edits.light.validate(mode: "light")
    try edits.dark.validate(mode: "dark")
    let fileURL = try validatedThemeFileURL(theme.fileURL)
    let text = try String(contentsOf: fileURL, encoding: .utf8)
    let updated = try RimeFlowThemeYAML.updateThemeFile(
      text: text,
      title: title,
      light: edits.light,
      dark: edits.dark
    )
    _ = try RimeFlowThemeYAML.parseThemeFile(
      text: updated,
      fallbackTitle: fileURL.deletingPathExtension().lastPathComponent
    )
    try atomicWrite(updated, to: fileURL)
    let catalog = loadCatalog()
    guard let saved = catalog.themes.first(where: {
      $0.fileURL?.standardizedFileURL == fileURL.standardizedFileURL
    }) else {
      throw RimeFlowThemeError.invalidThemeFile(fileURL.lastPathComponent)
    }
    return saved
  }

  func deleteUserTheme(_ theme: RimeFlowThemeRecord) throws {
    guard theme.isUserTheme else {
      throw RimeFlowThemeError.builtInThemeIsReadOnly
    }
    let fileURL = try validatedThemeFileURL(theme.fileURL)
    if fileManager.fileExists(atPath: fileURL.path) {
      let identity = try captureUserThemeIdentity(theme)
      try deleteUserTheme(theme, matching: identity)
      return
    }
    try fileManager.removeItem(at: fileURL)
  }

  func captureUserThemeIdentity(
    _ theme: RimeFlowThemeRecord
  ) throws -> RimeFlowThemeFileIdentity {
    guard theme.isUserTheme else {
      throw RimeFlowThemeError.builtInThemeIsReadOnly
    }
    let fileURL = try validatedThemeFileURL(theme.fileURL)
    let directoryFD = try openThemeDirectoryForIdentityCheck()
    defer { close(directoryFD) }
    var info = stat()
    let name = fileURL.lastPathComponent
    guard fstatat(directoryFD, name, &info, AT_SYMLINK_NOFOLLOW) == 0 else {
      throw posixThemeError(
        path: fileURL,
        fallback: RimeFlowThemeError.missingTheme(theme.title)
      )
    }
    guard (info.st_mode & mode_t(S_IFMT)) == mode_t(S_IFREG) else {
      throw RimeFlowThemeError.unsafeThemePath("不是普通文件")
    }
    let descriptor = openat(
      directoryFD,
      name,
      O_RDONLY | O_NOFOLLOW | O_CLOEXEC
    )
    guard descriptor >= 0 else {
      throw posixThemeError(
        path: fileURL,
        fallback: RimeFlowThemeError.unsafeThemePath("无法安全读取文件")
      )
    }
    defer { close(descriptor) }
    var opened = stat()
    guard fstat(descriptor, &opened) == 0 else {
      throw posixThemeError(
        path: fileURL,
        fallback: RimeFlowThemeError.unsafeThemePath("无法核对文件身份")
      )
    }
    guard opened.st_dev == info.st_dev, opened.st_ino == info.st_ino else {
      throw RimeFlowThemeError.themeChanged(fileURL.lastPathComponent)
    }
    let digest = try digestFileDescriptor(descriptor, path: fileURL)
    return RimeFlowThemeFileIdentity(
      device: UInt64(opened.st_dev),
      inode: UInt64(opened.st_ino),
      mode: UInt32(opened.st_mode),
      ownerUserID: UInt32(opened.st_uid),
      ownerGroupID: UInt32(opened.st_gid),
      size: Int64(opened.st_size),
      modificationSeconds: Int64(opened.st_mtimespec.tv_sec),
      modificationNanoseconds: Int64(opened.st_mtimespec.tv_nsec),
      contentDigest: digest
    )
  }

  func deleteUserTheme(
    _ theme: RimeFlowThemeRecord,
    matching expected: RimeFlowThemeFileIdentity
  ) throws {
    guard theme.isUserTheme else {
      throw RimeFlowThemeError.builtInThemeIsReadOnly
    }
    let fileURL = try validatedThemeFileURL(theme.fileURL)
    let current = try captureUserThemeIdentity(theme)
    guard current == expected else {
      throw RimeFlowThemeError.themeChanged(theme.title)
    }

    let directoryFD = try openThemeDirectoryForIdentityCheck()
    defer { close(directoryFD) }
    let originalName = fileURL.lastPathComponent
    let quarantineName = ".\(originalName).rimeflow-delete-\(UUID().uuidString)"
    guard renameat(directoryFD, originalName, directoryFD, quarantineName) == 0 else {
      throw posixThemeError(
        path: fileURL,
        fallback: RimeFlowThemeError.unsafeThemePath("无法锁定待删除文件")
      )
    }
    var moved = stat()
    guard fstatat(directoryFD, quarantineName, &moved, AT_SYMLINK_NOFOLLOW) == 0,
          (moved.st_mode & mode_t(S_IFMT)) == mode_t(S_IFREG),
          UInt64(moved.st_dev) == expected.device,
          UInt64(moved.st_ino) == expected.inode,
          UInt32(moved.st_mode) == expected.mode,
          UInt32(moved.st_uid) == expected.ownerUserID,
          UInt32(moved.st_gid) == expected.ownerGroupID,
          Int64(moved.st_size) == expected.size else {
      _ = renameat(directoryFD, quarantineName, directoryFD, originalName)
      throw RimeFlowThemeError.themeChanged(theme.title)
    }
    guard unlinkat(directoryFD, quarantineName, 0) == 0 else {
      let code = errno
      _ = renameat(directoryFD, quarantineName, directoryFD, originalName)
      throw NSError(
        domain: NSPOSIXErrorDomain,
        code: Int(code),
        userInfo: [NSFilePathErrorKey: fileURL.path]
      )
    }
  }

  func validateManagedConfigurationWritable() throws {
    if isSymbolicLink(squirrelCustomURL) {
      throw RimeFlowThemeError.unsafeThemePath("外观配置文件不能是符号链接")
    }
    let parent = squirrelCustomURL.deletingLastPathComponent()
    if isSymbolicLink(parent) {
      throw RimeFlowThemeError.unsafeThemePath("用户配置目录不能是符号链接")
    }
    if fileManager.fileExists(atPath: squirrelCustomURL.path) {
      guard fileManager.isWritableFile(atPath: squirrelCustomURL.path) else {
        throw RimeFlowThemeError.unsafeThemePath("外观配置文件不可写")
      }
    } else {
      guard fileManager.fileExists(atPath: parent.path),
            fileManager.isWritableFile(atPath: parent.path) else {
        throw RimeFlowThemeError.unsafeThemePath("用户配置目录不可写")
      }
    }
  }

  func reconcileUserThemes(
    _ themes: [RimeFlowThemeRecord],
    fallback: RimeFlowThemeRecord?,
    darkSchemeID: String?
  ) throws {
    if let fallback, !fallback.isBuiltIn {
      throw RimeFlowThemeError.builtInThemeIsReadOnly
    }
    var scalarUpdates: [(key: String, value: String)] = []
    if let fallback {
      scalarUpdates.append(("style/color_scheme", fallback.lightSchemeID))
      scalarUpdates.append((
        "style/color_scheme_dark",
        darkSchemeID ?? fallback.darkSchemeID
      ))
    } else if let darkSchemeID {
      scalarUpdates.append(("style/color_scheme_dark", darkSchemeID))
    }
    try updatePatchFile(
      at: squirrelCustomURL,
      scalarUpdates: scalarUpdates,
      managedEntries: userThemeEntries(themes)
    )
  }

  func selectTheme(_ theme: RimeFlowThemeRecord, in catalog: RimeFlowThemeCatalog) throws {
    if theme.isUserTheme {
      _ = try validatedThemeFileURL(theme.fileURL)
    }
    try updatePatchFile(
      at: squirrelCustomURL,
      scalarUpdates: [
        ("style/color_scheme", theme.lightSchemeID),
        ("style/color_scheme_dark", theme.darkSchemeID),
      ],
      managedEntries: userThemeEntries(catalog.userThemes)
    )
  }

  func registerUserThemes(_ themes: [RimeFlowThemeRecord]) throws {
    try updatePatchFile(
      at: squirrelCustomURL,
      scalarUpdates: [],
      managedEntries: userThemeEntries(themes)
    )
  }

  func sanitizeManagedConfiguration() throws {
    guard fileManager.fileExists(atPath: squirrelCustomURL.path) else {
      return
    }
    let catalog = loadCatalog()
    try updatePatchFile(
      at: squirrelCustomURL,
      scalarUpdates: [],
      managedEntries: userThemeEntries(catalog.userThemes)
    )
  }

  func saveCandidateLayout(_ layout: RimeFlowCandidateLayout) throws {
    try updatePatchFile(
      at: squirrelCustomURL,
      scalarUpdates: [("style/candidate_list_layout", layout.configValue)],
      managedEntries: nil
    )
  }

  func saveStylePreferences(
    _ draft: RimeFlowStylePreferences,
    previous: RimeFlowStylePreferences
  ) throws -> Bool {
    let updates = draft.patchUpdates(from: previous)
    guard !updates.isEmpty else {
      return false
    }
    try updatePatchFile(
      at: squirrelCustomURL,
      scalarUpdates: updates,
      managedEntries: nil
    )
    return true
  }

  func savePageSize(_ pageSize: Int) throws {
    guard (3...9).contains(pageSize) else {
      throw RimeFlowThemeError.invalidNumber("候选数量")
    }
    try updatePatchFile(
      at: defaultCustomURL,
      scalarUpdates: [("menu/page_size", String(pageSize))],
      managedEntries: nil
    )
  }

  func resetAppearanceAndStyle(
    defaultTheme: RimeFlowThemeRecord,
    catalog: RimeFlowThemeCatalog
  ) throws {
    try saveAppearanceMode(.system)
    try selectTheme(defaultTheme, in: catalog)
    try saveCandidateLayout(.horizontal)
    try savePageSize(7)
  }

  func loadAppearanceMode() -> RimeFlowAppearanceMode {
    guard let text = try? String(contentsOf: appearanceURL, encoding: .utf8),
          let raw = try? RimeFlowThemeYAML.topLevelScalar(in: text, key: "appearance"),
          let mode = RimeFlowAppearanceMode(rawValue: raw) else {
      return .system
    }
    return mode
  }

  func saveAppearanceMode(_ mode: RimeFlowAppearanceMode) throws {
    if isSymbolicLink(appearanceURL) {
      throw RimeFlowThemeError.unsafeThemePath("配置文件不能是符号链接")
    }
    let existing: String
    if fileManager.fileExists(atPath: appearanceURL.path) {
      existing = try String(contentsOf: appearanceURL, encoding: .utf8)
    } else {
      existing = ""
    }
    let updated: String
    if existing.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
      updated = "# RimeFlow appearance preference. Built-in skins are never modified.\nappearance: \(mode.rawValue)\n"
    } else {
      updated = try RimeFlowThemeYAML.updateTopLevelScalar(
        text: existing,
        key: "appearance",
        value: mode.rawValue
      )
    }
    try atomicWrite(updated, to: appearanceURL)
  }

  func prepareThemesDirectory() throws -> URL {
    try preparedThemesDirectory()
  }

  func openBuiltInDefault(in catalog: RimeFlowThemeCatalog) -> RimeFlowThemeRecord? {
    catalog.themes.first {
      $0.lightSchemeID == "rimeflow_ink_light" && $0.darkSchemeID == "rimeflow_ink_dark"
    } ?? catalog.builtInThemes.first
  }

  private func userThemeEntries(_ themes: [RimeFlowThemeRecord]) -> [RimeFlowPatchEntry] {
    themes.flatMap { theme -> [RimeFlowPatchEntry] in
      guard theme.isUserTheme, let fileURL = theme.fileURL else {
        return []
      }
      let include = "themes/\(fileURL.lastPathComponent)"
      return [
        RimeFlowPatchEntry(
          key: "preset_color_schemes/\(theme.lightSchemeID)",
          include: include + ":/light"
        ),
        RimeFlowPatchEntry(
          key: "preset_color_schemes/\(theme.darkSchemeID)",
          include: include + ":/dark"
        ),
      ]
    }
  }

  private func updatePatchFile(
    at url: URL,
    scalarUpdates: [(key: String, value: String)],
    managedEntries: [RimeFlowPatchEntry]?
  ) throws {
    if isSymbolicLink(url) {
      throw RimeFlowThemeError.unsafeThemePath("配置文件不能是符号链接")
    }
    let existing: String
    if fileManager.fileExists(atPath: url.path) {
      existing = try String(contentsOf: url, encoding: .utf8)
    } else {
      existing = ""
    }
    if existing.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
       scalarUpdates.isEmpty,
       managedEntries?.isEmpty != false {
      return
    }
    let updated = try RimeFlowThemeYAML.updatePatchFile(
      text: existing,
      scalarUpdates: scalarUpdates,
      managedEntries: managedEntries ?? [],
      managesUserThemeEntries: managedEntries != nil,
      managedKeyPrefixes: protectedSchemeKeyPrefixes
        + (managedEntries == nil ? [] : [managedThemeKeyPrefix])
    )
    guard updated != existing else {
      return
    }
    try atomicWrite(updated, to: url)
  }

  private var protectedSchemeKeyPrefixes: [String] {
    RimeFlowBuiltInThemes.all.flatMap { spec in
      [spec.lightSchemeID, spec.darkSchemeID]
    }.map { schemeID in
      "preset_color_schemes/\(schemeID)"
    }
  }

  private func validatedTitle(_ raw: String) throws -> String {
    let title = raw.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !title.isEmpty, title.count <= 80 else {
      throw RimeFlowThemeError.invalidTitle
    }
    return title
  }

  private func preparedThemesDirectory() throws -> URL {
    var isDirectory: ObjCBool = false
    if fileManager.fileExists(atPath: themesDirectory.path, isDirectory: &isDirectory) {
      guard isDirectory.boolValue else {
        throw RimeFlowThemeError.themeDirectoryUnavailable("路径不是目录")
      }
      if isSymbolicLink(themesDirectory) {
        throw RimeFlowThemeError.themeDirectoryUnavailable("目录不能是符号链接")
      }
      return themesDirectory.standardizedFileURL
    }
    do {
      try fileManager.createDirectory(at: themesDirectory, withIntermediateDirectories: true)
      if isSymbolicLink(themesDirectory) {
        throw RimeFlowThemeError.themeDirectoryUnavailable("目录不能是符号链接")
      }
      return themesDirectory.standardizedFileURL
    } catch let error as RimeFlowThemeError {
      throw error
    } catch {
      throw RimeFlowThemeError.themeDirectoryUnavailable(error.localizedDescription)
    }
  }

  private func validatedThemeFileURL(_ url: URL?) throws -> URL {
    guard let url else {
      throw RimeFlowThemeError.unsafeThemePath("缺少文件路径")
    }
    let directory = try preparedThemesDirectory()
    let target = url.standardizedFileURL
    guard target.deletingLastPathComponent().path == directory.path else {
      throw RimeFlowThemeError.unsafeThemePath("文件必须直接位于用户主题目录")
    }
    guard Self.isAllowedThemeFile(target) else {
      throw RimeFlowThemeError.unsafeThemePath("文件名不合法")
    }
    if fileManager.fileExists(atPath: target.path) {
      if isSymbolicLink(target) {
        throw RimeFlowThemeError.unsafeThemePath("不允许符号链接")
      }
      let values = try target.resourceValues(forKeys: [.isRegularFileKey])
      guard values.isRegularFile == true else {
        throw RimeFlowThemeError.unsafeThemePath("不是普通文件")
      }
    }
    return target
  }

  private func uniqueThemeURL(preferredStem: String, in directory: URL) throws -> URL {
    let safeStem = preferredStem.isEmpty ? "custom_theme" : preferredStem
    var candidate = directory.appendingPathComponent("\(safeStem).yaml")
    var suffix = 2
    while fileManager.fileExists(atPath: candidate.path) {
      candidate = directory.appendingPathComponent("\(safeStem)_\(suffix).yaml")
      suffix += 1
    }
    return try validatedThemeFileURL(candidate)
  }

  private func isSymbolicLink(_ url: URL) -> Bool {
    (try? url.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink) == true
  }

  private func openThemeDirectoryForIdentityCheck() throws -> Int32 {
    let directory = try preparedThemesDirectory()
    let descriptor = open(
      directory.path,
      O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC
    )
    guard descriptor >= 0 else {
      throw posixThemeError(
        path: directory,
        fallback: RimeFlowThemeError.unsafeThemePath("主题目录不可安全访问")
      )
    }
    return descriptor
  }

  private func digestFileDescriptor(
    _ descriptor: Int32,
    path: URL
  ) throws -> String {
    var hasher = SHA256()
    var buffer = [UInt8](repeating: 0, count: 64 * 1024)
    while true {
      let count = buffer.withUnsafeMutableBytes { rawBuffer -> Int in
        guard let base = rawBuffer.baseAddress else {
          return 0
        }
        return Darwin.read(descriptor, base, rawBuffer.count)
      }
      if count < 0 {
        if errno == EINTR {
          continue
        }
        throw posixThemeError(
          path: path,
          fallback: RimeFlowThemeError.unsafeThemePath("无法读取主题文件")
        )
      }
      if count == 0 {
        break
      }
      hasher.update(data: Data(buffer[0..<count]))
    }
    return hasher.finalize().map { String(format: "%02x", $0) }.joined()
  }

  private func posixThemeError(
    path: URL,
    fallback: RimeFlowThemeError
  ) -> Error {
    let code = errno
    if code == ENOENT {
      return RimeFlowThemeError.missingTheme(path.lastPathComponent)
    }
    if code == ELOOP {
      return RimeFlowThemeError.unsafeThemePath("不允许符号链接")
    }
    if code == EACCES || code == EPERM {
      return RimeFlowThemeError.unsafeThemePath("没有访问权限")
    }
    return fallback
  }

  private func atomicWrite(_ text: String, to url: URL) throws {
    let target = url.standardizedFileURL
    let userRoot = userDirectory.standardizedFileURL
    guard target.path.hasPrefix(userRoot.path + "/") else {
      throw RimeFlowThemeError.unsafeThemePath("只能写入当前用户的 RimeFlow 目录")
    }
    let parent = target.deletingLastPathComponent()
    guard parent.standardizedFileURL.path.hasPrefix(userRoot.path) else {
      throw RimeFlowThemeError.unsafeThemePath("父目录不在当前用户的 RimeFlow 目录内")
    }
    if isSymbolicLink(parent) {
      throw RimeFlowThemeError.unsafeThemePath("父目录不能是符号链接")
    }
    if !fileManager.fileExists(atPath: parent.path) {
      try fileManager.createDirectory(at: parent, withIntermediateDirectories: true)
    }
    if isSymbolicLink(parent) || isSymbolicLink(target) {
      throw RimeFlowThemeError.unsafeThemePath("写入目标不能是符号链接")
    }
    guard let data = text.data(using: .utf8) else {
      throw RimeFlowThemeError.invalidThemeFile("无法编码为 UTF-8")
    }
    try data.write(to: target, options: .atomic)
  }

  private static func suggestedStem(for theme: RimeFlowThemeRecord) -> String {
    let raw: String
    if theme.isBuiltIn {
      raw = theme.identifier.replacingOccurrences(of: "builtin:", with: "") + "_custom"
    } else {
      raw = theme.fileURL?.deletingPathExtension().lastPathComponent ?? "custom_theme"
    }
    let normalized = raw.lowercased().map { character -> Character in
      if character.isASCII && (character.isLetter || character.isNumber) {
        return character
      }
      if character == "_" || character == "-" {
        return character
      }
      return "_"
    }
    let stem = String(normalized).trimmingCharacters(in: CharacterSet(charactersIn: "_-"))
    return String(stem.prefix(64))
  }

  private static func isAllowedThemeFile(_ url: URL) -> Bool {
    guard url.pathExtension.lowercased() == "yaml" else {
      return false
    }
    let stem = url.deletingPathExtension().lastPathComponent
    guard !stem.isEmpty, stem.count <= 80 else {
      return false
    }
    let allowed = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789_-")
    return stem.unicodeScalars.allSatisfy { allowed.contains($0) }
  }

  private static func schemeToken(for stem: String) -> String {
    var hash: UInt64 = 0xcbf29ce484222325
    for byte in stem.utf8 {
      hash ^= UInt64(byte)
      hash = hash &* 0x100000001b3
    }
    return String(format: "%016llx", hash)
  }
}

private struct RimeFlowPatchEntry: Equatable {
  let key: String
  let include: String
}

private struct RimeFlowParsedThemeFile {
  let title: String?
  let light: [String: String]
  let dark: [String: String]
}

private enum RimeFlowThemeYAML {
  static func parseBuiltInSchemes(at url: URL) throws -> [String: [String: String]] {
    let text = try String(contentsOf: url, encoding: .utf8)
    let lines = try sourceLines(text)
    var result = [String: [String: String]]()
    var inSchemes = false
    var currentScheme: String?
    for line in lines {
      if line.isIgnorable {
        continue
      }
      if !inSchemes {
        if line.indent == 0, let pair = line.keyValue, pair.key == "preset_color_schemes" {
          guard pair.value.trimmingCharacters(in: .whitespaces).isEmpty else {
            throw RimeFlowThemeError.invalidThemeFile("preset_color_schemes 不是映射")
          }
          inSchemes = true
        }
        continue
      }
      if line.indent == 0 {
        break
      }
      guard let pair = line.keyValue else {
        continue
      }
      if line.indent == 2 {
        guard pair.value.trimmingCharacters(in: .whitespaces).isEmpty else {
          continue
        }
        let key = try scalar(pair.key, isKey: true)
        currentScheme = key
        result[key] = [:]
      } else if line.indent == 4, let scheme = currentScheme {
        result[scheme]?[try scalar(pair.key, isKey: true)] = try scalar(pair.value, isKey: false)
      }
    }
    return result
  }

  static func parseThemeFile(text: String, fallbackTitle: String) throws -> RimeFlowParsedThemeFile {
    let lines = try sourceLines(text)
    var title: String?
    var light: [String: String]?
    var dark: [String: String]?
    enum Section {
      case light
      case dark
    }
    var section: Section?

    for line in lines {
      if line.isIgnorable {
        continue
      }
      if line.indent == 0 {
        section = nil
        guard let pair = line.keyValue else {
          continue
        }
        let key = try scalar(pair.key, isKey: true)
        switch key {
        case "name":
          guard title == nil else {
            throw RimeFlowThemeError.invalidThemeFile("name 重复")
          }
          title = try scalar(pair.value, isKey: false)
        case "light", "dark":
          guard pair.value.trimmingCharacters(in: .whitespaces).isEmpty else {
            throw RimeFlowThemeError.invalidThemeFile("\(key) 必须是映射")
          }
          if key == "light" {
            guard light == nil else {
              throw RimeFlowThemeError.invalidThemeFile("light 重复")
            }
            light = [:]
            section = .light
          } else {
            guard dark == nil else {
              throw RimeFlowThemeError.invalidThemeFile("dark 重复")
            }
            dark = [:]
            section = .dark
          }
        default:
          continue
        }
        continue
      }
      guard let section, line.indent == 2, let pair = line.keyValue else {
        continue
      }
      let key = try scalar(pair.key, isKey: true)
      let value = try scalar(pair.value, isKey: false)
      switch section {
      case .light:
        guard light?[key] == nil else {
          throw RimeFlowThemeError.invalidThemeFile("light.\(key) 重复")
        }
        light?[key] = value
      case .dark:
        guard dark?[key] == nil else {
          throw RimeFlowThemeError.invalidThemeFile("dark.\(key) 重复")
        }
        dark?[key] = value
      }
    }

    guard let light, let dark else {
      throw RimeFlowThemeError.invalidThemeFile("必须同时包含 light 和 dark")
    }
    let resolvedTitle = title ?? light["name"] ?? fallbackTitle
    return RimeFlowParsedThemeFile(title: resolvedTitle, light: light, dark: dark)
  }

  static func renderThemeFile(
    title: String,
    light: [String: String],
    dark: [String: String]
  ) -> String {
    let ordered = [
      "name",
      "author",
      "back_color",
      "border_color",
      "text_color",
      "hilited_text_color",
      "candidate_text_color",
      "label_color",
      "comment_text_color",
      "hilited_candidate_text_color",
      "hilited_candidate_label_color",
      "hilited_candidate_back_color",
      "corner_radius",
      "hilited_corner_radius",
      "border_height",
      "border_width",
      "font_face",
      "font_point",
      "label_font_face",
      "label_font_point",
      "comment_font_face",
      "comment_font_point",
      "color_space",
    ]
    var lines = [
      "# RimeFlow user theme. Built-in themes are never modified.",
      "name: \(scalarValue(title))",
      "light:",
    ]
    appendScheme(light, ordered: ordered, to: &lines, indent: "  ")
    lines.append("dark:")
    appendScheme(dark, ordered: ordered, to: &lines, indent: "  ")
    return lines.joined(separator: "\n") + "\n"
  }

  static func updateThemeFile(
    text: String,
    title: String,
    light: RimeFlowThemeSchemeEdits,
    dark: RimeFlowThemeSchemeEdits
  ) throws -> String {
    var lines = try sourceLines(text).map(\.raw)
    lines = try replaceTopLevelScalar(in: lines, key: "name", value: title, insertIfMissing: true)
    lines = try replaceSectionScalars(in: lines, section: "light", values: light.keyValues)
    lines = try replaceSectionScalars(in: lines, section: "dark", values: dark.keyValues)
    return normalizedText(lines)
  }

  static func updateTopLevelScalar(text: String, key: String, value: String) throws -> String {
    let rawLines = try sourceLines(text).map(\.raw)
    let updated = try replaceTopLevelScalar(in: rawLines, key: key, value: value, insertIfMissing: true)
    return normalizedText(updated)
  }

  static func topLevelScalar(in text: String, key: String) throws -> String? {
    let lines = try sourceLines(text)
    for line in lines where !line.isIgnorable && line.indent == 0 {
      guard let pair = line.keyValue, try scalar(pair.key, isKey: true) == key else {
        continue
      }
      return try scalar(pair.value, isKey: false)
    }
    return nil
  }

  static func updatePatchFile(
    text: String,
    scalarUpdates: [(key: String, value: String)],
    managedEntries: [RimeFlowPatchEntry],
    managesUserThemeEntries: Bool,
    managedKeyPrefixes: [String]
  ) throws -> String {
    var source = try sourceLines(text)
    if source.contains(where: { $0.indent > 0 && $0.raw.hasPrefix("\t") }) {
      throw RimeFlowThemeError.unsupportedConfig("缩进中包含制表符")
    }

    guard let patchLine = source.enumerated().first(where: { _, line in
      guard !line.isIgnorable, line.indent == 0, let pair = line.keyValue else {
        return false
      }
      return (try? scalar(pair.key, isKey: true)) == "patch"
    })?.offset else {
      let existing = source.map(\.raw)
      let base = existing.isEmpty ? [] : existing + [""]
      let generated = renderNewPatch(
        scalarUpdates: scalarUpdates,
        managedEntries: managedEntries
      )
      return normalizedText(base + generated)
    }

    guard let patchPair = source[patchLine].keyValue else {
      throw RimeFlowThemeError.unsupportedConfig("patch 行格式无效")
    }
    let patchRawValue = patchPair.value.trimmingCharacters(in: .whitespaces)
    if !patchRawValue.isEmpty, patchRawValue != "{}" {
      throw RimeFlowThemeError.unsupportedConfig("patch 必须是映射")
    }
    source[patchLine] = SourceLine(
      raw: String(source[patchLine].raw.prefix(source[patchLine].indent)) + "patch:",
      indent: 0
    )

    var patchEnd = source.count
    for index in (patchLine + 1)..<source.count {
      let line = source[index]
      if !line.isIgnorable && line.indent == 0 {
        patchEnd = index
        break
      }
    }

    let firstChild = ((patchLine + 1)..<patchEnd).first { !source[$0].isIgnorable }
    let baseIndent = firstChild.map { source[$0].indent } ?? 2
    guard baseIndent > 0 else {
      throw RimeFlowThemeError.unsupportedConfig("patch 子项缩进无效")
    }

    var infoByIndex = [Int: PatchLineInfo]()
    var stack = [(indent: Int, segments: [String])]()
    for index in (patchLine + 1)..<patchEnd {
      let line = source[index]
      if line.isIgnorable {
        continue
      }
      if line.indent == 0 {
        throw RimeFlowThemeError.unsupportedConfig("patch 子项必须缩进")
      }
      while let last = stack.last, last.indent >= line.indent {
        stack.removeLast()
      }
      if line.isSequence {
        stack.append((line.indent, ["[]"]))
        continue
      }
      guard let pair = line.keyValue else {
        continue
      }
      let keySegments = try scalar(pair.key, isKey: true).split(separator: "/").map(String.init)
      let fullPath = stack.flatMap(\.segments) + keySegments
      let value = pair.value.trimmingCharacters(in: .whitespaces)
      let hasChildren = nextMeaningfulLine(after: index, before: patchEnd, in: source)
        .map { source[$0].indent > line.indent } ?? false
      infoByIndex[index] = PatchLineInfo(path: fullPath, hasValue: !value.isEmpty, hasChildren: hasChildren)
      if value.isEmpty, hasChildren {
        stack.append((line.indent, keySegments))
      }
    }

    var removed = Set<Int>()
    if managesUserThemeEntries || !managedKeyPrefixes.isEmpty {
      for (index, info) in infoByIndex
        where managedKeyPrefixes.contains(where: { isManagedPath(info.path, prefix: $0) }) {
        removed.insert(index)
        if info.hasChildren {
          var child = index + 1
          while child < patchEnd, source[child].isIgnorable || source[child].indent > source[index].indent {
            removed.insert(child)
            child += 1
          }
        }
      }
    }

    var replacements = [Int: String]()
    var appendedScalars = [(key: String, value: String)]()
    for update in scalarUpdates {
      let targetPath = update.key.split(separator: "/").map(String.init)
      let matches = infoByIndex.filter { $0.value.path == targetPath }
      if matches.values.contains(where: \.hasChildren) {
        throw RimeFlowThemeError.unsupportedConfig("\(update.key) 不是标量")
      }
      let conflictingScalarAncestor = infoByIndex.values.contains { info in
        guard info.path.count < targetPath.count,
              targetPath.starts(with: info.path),
              info.hasValue || !info.hasChildren else {
          return false
        }
        return true
      }
      if conflictingScalarAncestor {
        throw RimeFlowThemeError.unsupportedConfig("\(update.key) 的父节点不是映射")
      }
      let hasPrefixMap = infoByIndex.values.contains { info in
        info.path.count < targetPath.count
          && targetPath.starts(with: info.path)
          && info.hasChildren
          && !info.hasValue
      }
      if matches.count == 1, !hasPrefixMap, let match = matches.first {
        let raw = source[match.key].raw
        replacements[match.key] = replacingScalarValue(
          in: raw,
          with: update.value,
          forceQuote: false,
          allowBareBoolean: isBooleanPatchKey(update.key)
        )
      } else {
        for index in matches.keys {
          removed.insert(index)
        }
        appendedScalars.append(update)
      }
    }

    var inserted = appendedScalars.map { update -> [String] in
      let indent = String(repeating: " ", count: baseIndent)
      return ["\(indent)\(update.key): \(patchScalarValue(for: update.key, value: update.value))"]
    }
    if managesUserThemeEntries {
      inserted.append(contentsOf: managedEntries.map { entry in
        let indent = String(repeating: " ", count: baseIndent)
        let childIndent = String(repeating: " ", count: baseIndent + 2)
        return [
          "\(indent)\(entry.key):",
          "\(childIndent)__include: \(scalarValue(entry.include))",
        ]
      })
    }

    var output = [String]()
    output.reserveCapacity(source.count + 8)
    for index in 0..<patchEnd {
      if !removed.contains(index) {
        output.append(replacements[index] ?? source[index].raw)
      }
      if index == patchEnd - 1 {
        output.append(contentsOf: inserted.flatMap { $0 })
      }
    }
    output.append(contentsOf: source[patchEnd...].map(\.raw))
    return normalizedText(output)
  }

  private static func renderNewPatch(
    scalarUpdates: [(key: String, value: String)],
    managedEntries: [RimeFlowPatchEntry]
  ) -> [String] {
    var lines = ["patch:"]
    for update in scalarUpdates {
      lines.append("  \(update.key): \(patchScalarValue(for: update.key, value: update.value))")
    }
    for entry in managedEntries {
      lines.append("  \(entry.key):")
      lines.append("    __include: \(scalarValue(entry.include))")
    }
    return lines
  }

  private static func replaceTopLevelScalar(
    in lines: [String],
    key: String,
    value: String,
    insertIfMissing: Bool
  ) throws -> [String] {
    let parsed = try sourceLines(lines.joined(separator: "\n"))
    let matches = parsed.enumerated().filter { _, line in
      guard !line.isIgnorable, line.indent == 0, let pair = line.keyValue else {
        return false
      }
      return (try? scalar(pair.key, isKey: true)) == key
    }
    if matches.count > 1 {
      throw RimeFlowThemeError.invalidThemeFile("\(key) 重复")
    }
    var output = lines
    if let match = matches.first {
      output[match.offset] = replacingScalarValue(
        in: output[match.offset],
        with: value,
        forceQuote: false
      )
      return output
    }
    if insertIfMissing {
      output.insert("\(key): \(scalarValue(value))", at: 0)
    }
    return output
  }

  private static func replaceSectionScalars(
    in lines: [String],
    section: String,
    values: [(key: String, value: String)]
  ) throws -> [String] {
    var output = lines
    for update in values {
      let parsed = try sourceLines(output.joined(separator: "\n"))
      let sectionMatches = parsed.enumerated().filter { _, line in
        guard !line.isIgnorable, line.indent == 0, let pair = line.keyValue else {
          return false
        }
        return (try? scalar(pair.key, isKey: true)) == section
      }
      guard sectionMatches.count == 1, let sectionLine = sectionMatches.first?.offset else {
        throw RimeFlowThemeError.invalidThemeFile("\(section) 段缺失或重复")
      }
      let sectionEnd = ((sectionLine + 1)..<parsed.count).first {
        !parsed[$0].isIgnorable && parsed[$0].indent == 0
      } ?? parsed.count
      let matches = ((sectionLine + 1)..<sectionEnd).filter { index in
        guard let pair = parsed[index].keyValue, parsed[index].indent == 2 else {
          return false
        }
        return (try? scalar(pair.key, isKey: true)) == update.key
      }
      if matches.count > 1 {
        throw RimeFlowThemeError.invalidThemeFile("\(section).\(update.key) 重复")
      }
      if let match = matches.first {
        let hasChildren = nextMeaningfulLine(after: match, before: sectionEnd, in: parsed)
          .map { parsed[$0].indent > parsed[match].indent } ?? false
        if hasChildren {
          throw RimeFlowThemeError.unsupportedConfig("\(section).\(update.key) 不是标量")
        }
        output[match] = replacingScalarValue(
          in: output[match],
          with: update.value,
          forceQuote: false
        )
      } else {
        let lastContent = ((sectionLine + 1)..<sectionEnd).last { !parsed[$0].isIgnorable }
        let insertionIndex = (lastContent ?? sectionLine) + 1
        output.insert("  \(update.key): \(scalarValue(update.value))", at: insertionIndex)
      }
    }
    return output
  }

  private static func appendScheme(
    _ scheme: [String: String],
    ordered: [String],
    to lines: inout [String],
    indent: String
  ) {
    var written = Set<String>()
    for key in ordered {
      if let value = scheme[key] {
        lines.append("\(indent)\(key): \(scalarValue(value))")
        written.insert(key)
      }
    }
    for key in scheme.keys.sorted() where !written.contains(key) {
      lines.append("\(indent)\(key): \(scalarValue(scheme[key] ?? ""))")
    }
  }

  private struct SourceLine {
    let raw: String
    let indent: Int
    let content: String
    let keyValue: (key: String, value: String)?

    var isIgnorable: Bool {
      content.isEmpty || content.hasPrefix("#")
    }

    var isSequence: Bool {
      content == "-" || content.hasPrefix("- ")
    }

    init(raw: String, indent: Int) {
      self.raw = raw
      self.indent = indent
      content = String(raw.dropFirst(indent)).trimmingCharacters(in: .whitespaces)
      keyValue = SourceLine.splitKeyValue(content)
    }

    init(raw: String) throws {
      let leading = raw.prefix { $0 == " " || $0 == "\t" }
      if leading.contains("\t") {
        throw RimeFlowThemeError.unsupportedConfig("缩进中包含制表符")
      }
      self.init(raw: raw, indent: leading.count)
    }

    static func splitKeyValue(_ content: String) -> (key: String, value: String)? {
      if content.isEmpty || content.hasPrefix("#") || content == "-" || content.hasPrefix("- ") {
        return nil
      }
      var quote: Character?
      var escaped = false
      var index = content.startIndex
      while index < content.endIndex {
        let character = content[index]
        if let activeQuote = quote {
          if escaped {
            escaped = false
          } else if activeQuote == "\"", character == "\\" {
            escaped = true
          } else if character == activeQuote {
            quote = nil
          }
        } else if character == "'" || character == "\"" {
          quote = character
        } else if character == ":" {
          let key = String(content[..<index]).trimmingCharacters(in: .whitespaces)
          let valueStart = content.index(after: index)
          let value = String(content[valueStart...]).trimmingCharacters(in: .whitespaces)
          return (key, value)
        }
        index = content.index(after: index)
      }
      return nil
    }
  }

  private struct PatchLineInfo {
    let path: [String]
    let hasValue: Bool
    let hasChildren: Bool
  }

  private static func sourceLines(_ text: String) throws -> [SourceLine] {
    let normalized = text.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
    var rawLines = normalized.components(separatedBy: "\n")
    if rawLines.last == "" {
      rawLines.removeLast()
    }
    return try rawLines.map(SourceLine.init(raw:))
  }

  private static func normalizedText(_ lines: [String]) -> String {
    var copy = lines
    while copy.last?.isEmpty == true {
      copy.removeLast()
    }
    return copy.joined(separator: "\n") + "\n"
  }

  private static func nextMeaningfulLine(
    after index: Int,
    before end: Int,
    in lines: [SourceLine]
  ) -> Int? {
    guard index + 1 < end else {
      return nil
    }
    for candidate in (index + 1)..<end where !lines[candidate].isIgnorable {
      return candidate
    }
    return nil
  }

  private static func isManagedPath(_ path: [String], prefix: String) -> Bool {
    let segments = prefix.split(separator: "/").map(String.init)
    guard segments.count == 2, path.count == 2, path[0] == segments[0] else {
      return false
    }
    return path[1].hasPrefix(segments[1])
  }

  private static func replacingScalarValue(
    in raw: String,
    with value: String,
    forceQuote: Bool,
    allowBareBoolean: Bool = false
  ) -> String {
    let leading = raw.prefix { $0 == " " }
    let content = String(raw.dropFirst(leading.count))
    guard let colon = firstUnquotedColon(in: content) else {
      return raw
    }
    let prefix = String(content[...colon])
    let rest = String(content[content.index(after: colon)...])
    let comment = trailingComment(in: rest)
    let suffix = comment.isEmpty ? "" : " \(comment)"
    let rendered: String
    if allowBareBoolean, value == "true" || value == "false" {
      rendered = value
    } else {
      rendered = scalarValue(value, forceQuote: forceQuote)
    }
    return "\(leading)\(prefix) \(rendered)\(suffix)"
  }

  private static let booleanPatchKeys: Set<String> = [
    "style/inline_preedit",
    "style/inline_candidate",
    "style/show_paging",
    "style/translucency",
    "style/memorize_size",
  ]

  private static func isBooleanPatchKey(_ key: String) -> Bool {
    booleanPatchKeys.contains(key)
  }

  private static func patchScalarValue(for key: String, value: String) -> String {
    if isBooleanPatchKey(key), value == "true" || value == "false" {
      return value
    }
    return scalarValue(value)
  }

  private static func firstUnquotedColon(in text: String) -> String.Index? {
    var quote: Character?
    var escaped = false
    var index = text.startIndex
    while index < text.endIndex {
      let character = text[index]
      if let activeQuote = quote {
        if escaped {
          escaped = false
        } else if activeQuote == "\"", character == "\\" {
          escaped = true
        } else if character == activeQuote {
          quote = nil
        }
      } else if character == "'" || character == "\"" {
        quote = character
      } else if character == ":" {
        return index
      }
      index = text.index(after: index)
    }
    return nil
  }

  private static func trailingComment(in value: String) -> String {
    var quote: Character?
    var escaped = false
    var previousWasWhitespace = true
    var index = value.startIndex
    while index < value.endIndex {
      let character = value[index]
      if let activeQuote = quote {
        if escaped {
          escaped = false
        } else if activeQuote == "\"", character == "\\" {
          escaped = true
        } else if character == activeQuote {
          quote = nil
        }
      } else if character == "'" || character == "\"" {
        quote = character
      } else if character == "#", previousWasWhitespace {
        return String(value[index...])
      }
      previousWasWhitespace = character.isWhitespace
      index = value.index(after: index)
    }
    return ""
  }

  private static func scalar(_ raw: String, isKey: Bool) throws -> String {
    let trimmed = raw.trimmingCharacters(in: .whitespaces)
    if trimmed.isEmpty {
      return ""
    }
    if trimmed.hasPrefix("'") {
      var result = ""
      var index = trimmed.index(after: trimmed.startIndex)
      var closed = false
      while index < trimmed.endIndex {
        let character = trimmed[index]
        if character == "'" {
          let next = trimmed.index(after: index)
          if next < trimmed.endIndex, trimmed[next] == "'" {
            result.append("'")
            index = trimmed.index(after: next)
            continue
          }
          closed = true
          break
        }
        result.append(character)
        index = trimmed.index(after: index)
      }
      guard closed else {
        throw RimeFlowThemeError.invalidThemeFile("引号未闭合")
      }
      let remainder = trimmed[trimmed.index(after: index)...].trimmingCharacters(in: .whitespaces)
      guard remainder.isEmpty || remainder.hasPrefix("#") else {
        throw RimeFlowThemeError.invalidThemeFile("引号后存在多余内容")
      }
      return result
    }
    if trimmed.hasPrefix("\"") {
      var result = ""
      var index = trimmed.index(after: trimmed.startIndex)
      var escaped = false
      var closed = false
      while index < trimmed.endIndex {
        let character = trimmed[index]
        if escaped {
          switch character {
          case "n": result.append("\n")
          case "r": result.append("\r")
          case "t": result.append("\t")
          case "\\": result.append("\\")
          case "\"": result.append("\"")
          default: result.append(character)
          }
          escaped = false
        } else if character == "\\" {
          escaped = true
        } else if character == "\"" {
          closed = true
          break
        } else {
          result.append(character)
        }
        index = trimmed.index(after: index)
      }
      guard closed else {
        throw RimeFlowThemeError.invalidThemeFile("引号未闭合")
      }
      let remainder = trimmed[trimmed.index(after: index)...].trimmingCharacters(in: .whitespaces)
      guard remainder.isEmpty || remainder.hasPrefix("#") else {
        throw RimeFlowThemeError.invalidThemeFile("引号后存在多余内容")
      }
      return result
    }
    if !isKey, trimmed.first == "|" || trimmed.first == ">" {
      throw RimeFlowThemeError.unsupportedConfig("不支持多行标量")
    }
    let withoutComment = stripTrailingComment(trimmed)
    return withoutComment.trimmingCharacters(in: .whitespaces)
  }

  private static func stripTrailingComment(_ value: String) -> String {
    var previousWasWhitespace = true
    var index = value.startIndex
    while index < value.endIndex {
      let character = value[index]
      if character == "#", previousWasWhitespace {
        return String(value[..<index])
      }
      previousWasWhitespace = character.isWhitespace
      index = value.index(after: index)
    }
    return value
  }

  private static func scalarValue(_ value: String, forceQuote: Bool = false) -> String {
    let numeric = Double(value) != nil
    let hex = value.lowercased().hasPrefix("0x")
      && String(value.dropFirst(2)).allSatisfy(\.isHexDigit)
    if !forceQuote, numeric || hex {
      return value
    }
    let safeCharacters = CharacterSet.alphanumerics.union(
      CharacterSet(charactersIn: "_-./")
    )
    let canStayPlain = !value.isEmpty
      && value.unicodeScalars.allSatisfy { safeCharacters.contains($0) }
      && !["true", "false", "null", "~", "yes", "no"].contains(value.lowercased())
    if canStayPlain {
      return value
    }
    return "'" + value.replacingOccurrences(of: "'", with: "''") + "'"
  }
}
