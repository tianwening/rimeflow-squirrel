import AppKit
import Foundation

func check(_ condition: @autoclosure () -> Bool, _ message: String) {
  guard condition() else {
    fatalError("FAILED: \(message)")
  }
  print("PASS: \(message)")
}

func sha256(_ url: URL) throws -> String {
  let process = Process()
  process.executableURL = URL(fileURLWithPath: "/usr/bin/shasum")
  process.arguments = ["-a", "256", url.path]
  let pipe = Pipe()
  process.standardOutput = pipe
  try process.run()
  process.waitUntilExit()
  let data = pipe.fileHandleForReading.readDataToEndOfFile()
  return String(decoding: data, as: UTF8.self)
    .split(separator: " ")
    .first
    .map(String.init) ?? ""
}

func makeBatchStore(
  root: URL,
  shared: URL,
  name: String
) throws -> RimeFlowThemeStore {
  let user = root.appendingPathComponent("batch-\(name)", isDirectory: true)
  try FileManager.default.createDirectory(at: user, withIntermediateDirectories: true)
  return RimeFlowThemeStore(userDirectory: user, sharedSupportDirectory: shared)
}

func createUserTheme(
  in store: RimeFlowThemeStore,
  copying source: RimeFlowThemeRecord,
  title: String
) throws -> RimeFlowThemeRecord {
  let created = try store.createTheme(copying: source, title: title)
  let catalog = store.loadCatalog()
  guard let loaded = catalog.themes.first(where: {
    $0.identifier == created.identifier
  }) else {
    fatalError("created user theme missing from catalog")
  }
  return loaded
}

func captureTarget(
  in store: RimeFlowThemeStore,
  theme: RimeFlowThemeRecord
) throws -> (theme: RimeFlowThemeRecord, identity: RimeFlowThemeFileIdentity) {
  (theme, try store.captureUserThemeIdentity(theme))
}

let root = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
let shared = root.appendingPathComponent("shared", isDirectory: true)
let user = root.appendingPathComponent("user", isDirectory: true)
let store = RimeFlowThemeStore(userDirectory: user, sharedSupportDirectory: shared)
let builtInURL = shared.appendingPathComponent("squirrel.yaml")
let builtInHash = try sha256(builtInURL)
let builtInYAML = try String(contentsOf: builtInURL, encoding: .utf8)
check(builtInYAML.contains("  corner_radius: 13\n"), "built-in style uses rounded corners")
check(builtInYAML.contains("  hilited_corner_radius: 9\n"), "built-in highlight uses rounded corners")
check(builtInYAML.contains("  font_point: 16\n"), "built-in candidate font is 16")
check(builtInYAML.contains("  label_font_point: 14\n"), "built-in label font is larger")
check(builtInYAML.contains("  comment_font_point: 16\n"), "built-in comment font is 16")
check(builtInYAML.contains("  line_spacing: 10\n"), "built-in stacked line spacing is 10")
check(
  builtInYAML.contains("  border_height: 0\n") && builtInYAML.contains("  border_width: 0\n"),
  "built-in panel has no border stroke"
)
check(!builtInYAML.contains("    inline: true\n"), "built-in app options do not force inline preedit")

var catalog = store.loadCatalog()
check(catalog.builtInThemes.count == 5, "five built-in paired themes")
check(catalog.issues.isEmpty, "built-in catalog has no issues")
check(store.loadAppearanceMode() == .system, "appearance defaults to system")
check(
  RimeFlowStylePreferences.defaults.cornerRadius == 13
    && RimeFlowStylePreferences.defaults.hilitedCornerRadius == 9,
  "default candidate corners are rounded"
)
check(
  RimeFlowStylePreferences.defaults.fontPoint == 16
    && RimeFlowStylePreferences.defaults.labelFontPoint == 14
    && RimeFlowStylePreferences.defaults.commentFontPoint == 16
    && RimeFlowStylePreferences.defaults.lineSpacing == 10,
  "default candidate typography and spacing match the skin manager"
)
check(
  RimeFlowStylePreferences.defaults.borderWidth == 0
    && RimeFlowStylePreferences.defaults.borderHeight == 0,
  "default panel border is disabled"
)

var preeditTopPreferences = RimeFlowStylePreferences.defaults
preeditTopPreferences.inlinePreedit = false
let preeditTopUpdates = preeditTopPreferences.patchUpdates(
  from: RimeFlowStylePreferences.defaults
)
check(
  preeditTopUpdates.contains { $0.key == "style/inline_preedit" && $0.value == "false" },
  "candidate-window preedit writes inline_preedit false"
)

guard let ink = catalog.themes.first(where: { $0.identifier == "builtin:ink" }),
      let sea = catalog.themes.first(where: { $0.identifier == "builtin:sea" }),
      let nativeBlue = catalog.themes.first(where: { $0.identifier == "builtin:native_blue" }) else {
  fatalError("missing built-ins")
}
check(
  nativeBlue.lightPalette.accentHex == "0xFFFF7A00",
  "native blue accent round-trips Rime color order"
)
check(
  RimeFlowColor.hex(RimeFlowColor.color(nativeBlue.lightPalette.accentHex)!) == "0xFFFF7A00",
  "NSColor round-trip"
)

let sampleEdits = RimeFlowThemeEdits(
  title: "bad",
  light: RimeFlowThemeSchemeEdits(
    background: "0xFFFFFFFF",
    highlightedBackground: "0xFF0000FF",
    candidateText: "0xFF000000",
    highlightedCandidateText: "0xFFFFFFFF",
    border: "0xFFCCCCCC",
    cornerRadius: 8,
    borderHeight: 1,
    borderWidth: 1,
    fontPoint: 16
  ),
  dark: RimeFlowThemeSchemeEdits(
    background: "0xFF000000",
    highlightedBackground: "0xFFFF9900",
    candidateText: "0xFFFFFFFF",
    highlightedCandidateText: "0xFF000000",
    border: "0xFF444444",
    cornerRadius: 8,
    borderHeight: 1,
    borderWidth: 1,
    fontPoint: 16
  )
)

do {
  _ = try store.saveUserTheme(ink, edits: sampleEdits)
  check(false, "built-in theme cannot be saved")
} catch {
  check(true, "built-in theme is read-only")
}

do {
  try store.deleteUserTheme(ink)
  check(false, "built-in theme cannot be deleted")
} catch {
  check(true, "built-in theme cannot be deleted")
}

try store.saveAppearanceMode(.dark)
check(store.loadAppearanceMode() == .dark, "appearance persists to rimeflow.yaml")

try store.selectTheme(sea, in: catalog)
var squirrel = try String(contentsOf: store.squirrelCustomURL, encoding: .utf8)
check(squirrel.contains("style/color_scheme: rimeflow_sea_light"), "built-in light scheme selected")
check(squirrel.contains("style/color_scheme_dark: rimeflow_sea_dark"), "built-in dark scheme selected")
check(!squirrel.contains("preset_color_schemes/rimeflow_user_"), "no managed entries without user themes")

try store.saveCandidateLayout(.vertical)
squirrel = try String(contentsOf: store.squirrelCustomURL, encoding: .utf8)
check(squirrel.contains("style/candidate_list_layout: stacked"), "layout writes stacked")
check(squirrel.contains("style/color_scheme: rimeflow_sea_light"), "layout preserves selected theme")

try store.savePageSize(9)
let defaultCustom = try String(contentsOf: store.defaultCustomURL, encoding: .utf8)
check(defaultCustom.contains("menu/page_size: 9"), "page size writes default.custom.yaml")

var custom = try store.createTheme(copying: ink, title: "我的宣纸")
check(custom.isUserTheme, "copy creates user theme")
check(
  custom.fileURL?.deletingLastPathComponent().standardizedFileURL
    == store.themesDirectory.standardizedFileURL,
  "user theme stored in user themes directory"
)

catalog = store.loadCatalog()
guard let created = catalog.themes.first(where: { $0.fileURL == custom.fileURL }) else {
  fatalError("created user theme missing from catalog")
}
check(created.title == "我的宣纸", "user theme title loaded from YAML")

try store.selectTheme(created, in: catalog)
squirrel = try String(contentsOf: store.squirrelCustomURL, encoding: .utf8)
check(squirrel.contains("style/color_scheme: \(created.lightSchemeID)"), "user light scheme selected")
check(squirrel.contains("style/color_scheme_dark: \(created.darkSchemeID)"), "user dark scheme selected")
check(squirrel.contains("themes/\(created.fileDisplayName):/light"), "light include registered")
check(squirrel.contains("themes/\(created.fileDisplayName):/dark"), "dark include registered")

let themeURL = created.fileURL!
var themeText = try String(contentsOf: themeURL, encoding: .utf8)
themeText = themeText.replacingOccurrences(
  of: "  back_color:",
  with: "  author: local-test\n  custom_unknown: keep-me\n  back_color:",
  options: [],
  range: themeText.range(of: "  back_color:")
)
try themeText.write(to: themeURL, atomically: true, encoding: .utf8)
catalog = store.loadCatalog()
guard let withUnknown = catalog.themes.first(where: { $0.fileURL == themeURL }) else {
  fatalError("customized user theme missing from catalog")
}
let saved = try store.saveUserTheme(withUnknown, edits: RimeFlowThemeEdits(
  title: "我的宣纸",
  light: RimeFlowThemeSchemeEdits(
    background: "0xFF112233",
    highlightedBackground: "0xFF445566",
    candidateText: "0xFFDDEEFF",
    highlightedCandidateText: "0xFFFFFFFF",
    border: "0xFF778899",
    cornerRadius: 11,
    borderHeight: 2,
    borderWidth: 2,
    fontPoint: 17
  ),
  dark: RimeFlowThemeSchemeEdits(
    background: "0xFF010203",
    highlightedBackground: "0xFF665544",
    candidateText: "0xFFEEEEEE",
    highlightedCandidateText: "0xFF000000",
    border: "0xFF332211",
    cornerRadius: 12,
    borderHeight: 3,
    borderWidth: 3,
    fontPoint: 18
  )
))
check(saved.light.values["back_color"] == "0xFF112233", "UI edit updates YAML color")
check(saved.light.values["corner_radius"] == "11", "UI edit updates YAML number")
check(saved.light.values["custom_unknown"] == "keep-me", "UI edit preserves unknown theme key")
check(saved.light.values["author"] == "local-test", "UI edit preserves authored metadata")

let copy = try store.createTheme(copying: saved, title: "我的宣纸副本")
check(copy.fileURL != saved.fileURL, "copy gets distinct user file")
catalog = store.loadCatalog()
check(catalog.userThemes.count == 2, "both user themes are listed")

try store.deleteUserTheme(copy)
catalog = store.loadCatalog()
try store.registerUserThemes(catalog.userThemes)
squirrel = try String(contentsOf: store.squirrelCustomURL, encoding: .utf8)
check(!squirrel.contains(copy.fileDisplayName), "deleting user theme removes its include")

let customEdits = RimeFlowThemeEdits(
  title: "新建即定制",
  light: RimeFlowThemeSchemeEdits(
    background: "0xFF336699",
    highlightedBackground: "0xFFCC8844",
    candidateText: "0xFF112233",
    highlightedCandidateText: "0xFFFFFFFF",
    border: "0xFF445566",
    cornerRadius: 10,
    borderHeight: 2,
    borderWidth: 2,
    fontPoint: 17
  ),
  dark: RimeFlowThemeSchemeEdits(
    background: "0xFF182028",
    highlightedBackground: "0xFF886644",
    candidateText: "0xFFE0E0E0",
    highlightedCandidateText: "0xFF101010",
    border: "0xFF304050",
    cornerRadius: 18,
    borderHeight: 3,
    borderWidth: 4,
    fontPoint: 19
  )
)
let composed = try store.createTheme(copying: ink, edits: customEdits)
check(composed.title == "新建即定制", "composed theme uses requested title")
check(composed.isUserTheme, "composed theme is stored as user theme")
check(composed.light.values["back_color"] == "0xFF336699", "composed theme applies light edits")
check(composed.light.values["font_point"] == "17", "composed theme applies light metrics")
check(composed.dark.values["hilited_candidate_back_color"] == "0xFF886644", "composed theme applies dark edits")
check(composed.dark.values["border_width"] == "4", "composed theme applies dark metrics")
check(composed.light.values["hilited_corner_radius"] == ink.light.values["hilited_corner_radius"], "composed theme preserves inherited fields")
let beforeInvalid = store.loadCatalog().userThemes.count
let invalidEdits = RimeFlowThemeEdits(
  title: "不应创建",
  light: RimeFlowThemeSchemeEdits(
    background: "0xFF336699",
    highlightedBackground: "0xFFCC8844",
    candidateText: "0xFF112233",
    highlightedCandidateText: "0xFFFFFFFF",
    border: "0xFF445566",
    cornerRadius: 40,
    borderHeight: 2,
    borderWidth: 2,
    fontPoint: 17
  ),
  dark: customEdits.dark
)
do {
  _ = try store.createTheme(copying: ink, edits: invalidEdits)
  check(false, "invalid composed theme edits are rejected before writing")
} catch {
  check(true, "invalid composed theme edits are rejected before writing")
}
check(store.loadCatalog().userThemes.count == beforeInvalid, "invalid composed theme does not leave a file")
try store.deleteUserTheme(composed)

let badURL = store.themesDirectory.appendingPathComponent("broken.yaml")
try "light:\n  back_color: nope\n".write(to: badURL, atomically: true, encoding: .utf8)
catalog = store.loadCatalog()
check(catalog.issues.contains(where: { $0.fileName == "broken.yaml" }), "malformed theme is reported")
check(!catalog.userThemes.contains(where: { $0.fileURL == badURL }), "malformed theme is not selectable")

let outside = root.appendingPathComponent("outside.yaml")
try """
name: outside
light:
  back_color: 0xFF000000
  hilited_candidate_back_color: 0xFFFFFFFF
  candidate_text_color: 0xFFFFFFFF
dark:
  back_color: 0xFF000000
  hilited_candidate_back_color: 0xFFFFFFFF
  candidate_text_color: 0xFFFFFFFF
""".write(to: outside, atomically: true, encoding: .utf8)
let outsideBefore = try String(contentsOf: outside, encoding: .utf8)
let forgedSource = RimeFlowThemeRecord(
  identifier: "user:forged.yaml",
  title: "forged",
  detail: "",
  origin: .user,
  lightSchemeID: "rimeflow_user_forged_light",
  darkSchemeID: "rimeflow_user_forged_dark",
  fileURL: outside,
  light: ink.light,
  dark: ink.dark
)
do {
  _ = try store.createTheme(copying: forgedSource, title: "forged copy")
  check(false, "forged user source outside themes directory is rejected")
} catch {
  check(true, "forged user source outside themes directory is rejected")
}
let outsideAfter = try String(contentsOf: outside, encoding: .utf8)
check(outsideAfter == outsideBefore, "rejected source file is left untouched")
let linkURL = store.themesDirectory.appendingPathComponent("linked.yaml")
try FileManager.default.createSymbolicLink(at: linkURL, withDestinationURL: outside)
catalog = store.loadCatalog()
check(!catalog.userThemes.contains(where: { $0.fileURL == linkURL }), "symlinked theme is ignored")
check(catalog.issues.contains(where: { $0.fileName == "linked.yaml" }), "symlinked theme is reported")

let sanitizedUser = root.appendingPathComponent("sanitized-user", isDirectory: true)
try FileManager.default.createDirectory(at: sanitizedUser, withIntermediateDirectories: true)
let sanitizedStore = RimeFlowThemeStore(
  userDirectory: sanitizedUser,
  sharedSupportDirectory: shared
)
try """
patch:
  # keep this comment
  theme_extra: keep
  preset_color_schemes:
    rimeflow_ink_light:
      back_color: 0xFF000000
    rimeflow_user_stale_light:
      back_color: 0xFF000000
    manual_theme:
      back_color: 0xFFFFFFFF
  style:
    translucency: true
""".write(to: sanitizedStore.squirrelCustomURL, atomically: true, encoding: .utf8)
try sanitizedStore.sanitizeManagedConfiguration()
let sanitizedText = try String(
  contentsOf: sanitizedStore.squirrelCustomURL,
  encoding: .utf8
)
check(!sanitizedText.contains("rimeflow_ink_light"), "built-in scheme override is removed")
check(!sanitizedText.contains("rimeflow_user_stale_light"), "stale user scheme entry is removed")
check(sanitizedText.contains("manual_theme:"), "unrelated manual scheme override is preserved")
check(sanitizedText.contains("theme_extra: keep"), "unrelated top-level patch key is preserved")
check(sanitizedText.contains("translucency: true"), "unrelated style patch key is preserved")
check(sanitizedText.contains("# keep this comment"), "comments survive managed config cleanup")

let emptyUser = root.appendingPathComponent("empty-user", isDirectory: true)
try FileManager.default.createDirectory(at: emptyUser, withIntermediateDirectories: true)
let emptyStore = RimeFlowThemeStore(
  userDirectory: emptyUser,
  sharedSupportDirectory: shared
)
try emptyStore.sanitizeManagedConfiguration()
check(
  !FileManager.default.fileExists(atPath: emptyStore.squirrelCustomURL.path),
  "sanitizing a missing user config does not create one"
)

let linkedConfigTarget = root.appendingPathComponent("linked-config-target.yaml")
try "patch: {}\n".write(to: linkedConfigTarget, atomically: true, encoding: .utf8)
try FileManager.default.createSymbolicLink(
  at: emptyStore.squirrelCustomURL,
  withDestinationURL: linkedConfigTarget
)
do {
  try emptyStore.saveCandidateLayout(.vertical)
  check(false, "symlinked user config write is rejected")
} catch {
  check(true, "symlinked user config write is rejected")
}
let linkedConfigAfter = try String(contentsOf: linkedConfigTarget, encoding: .utf8)
check(linkedConfigAfter == "patch: {}\n", "symlink target is never modified")

let linkedThemesRoot = root.appendingPathComponent("linked-themes-user", isDirectory: true)
let linkedThemesTarget = root.appendingPathComponent("linked-themes-target", isDirectory: true)
try FileManager.default.createDirectory(at: linkedThemesRoot, withIntermediateDirectories: true)
try FileManager.default.createDirectory(at: linkedThemesTarget, withIntermediateDirectories: true)
try FileManager.default.createSymbolicLink(
  at: linkedThemesRoot.appendingPathComponent("themes", isDirectory: true),
  withDestinationURL: linkedThemesTarget
)
let linkedThemesStore = RimeFlowThemeStore(
  userDirectory: linkedThemesRoot,
  sharedSupportDirectory: shared
)
do {
  _ = try linkedThemesStore.prepareThemesDirectory()
  check(false, "symlinked themes directory is rejected for writes")
} catch {
  check(true, "symlinked themes directory is rejected for writes")
}

let nestedUser = root.appendingPathComponent("nested-user", isDirectory: true)
try FileManager.default.createDirectory(at: nestedUser, withIntermediateDirectories: true)
let nestedStore = RimeFlowThemeStore(userDirectory: nestedUser, sharedSupportDirectory: shared)
try """
patch:
  # keep this comment
  theme_extra: keep
  style:
    color_scheme: rimeflow_sea_light
    translucency: true
  preset_color_schemes:
    rimeflow_user_old_light:
      back_color: 0xFF000000
    manual_theme:
      back_color: 0xFFFFFFFF
""".write(to: nestedStore.squirrelCustomURL, atomically: true, encoding: .utf8)
try nestedStore.selectTheme(ink, in: catalog)
try nestedStore.saveCandidateLayout(.vertical)
let nestedText = try String(contentsOf: nestedStore.squirrelCustomURL, encoding: .utf8)
check(nestedText.contains("# keep this comment"), "existing comments are preserved")
check(nestedText.contains("theme_extra: keep"), "unrelated custom config is preserved")
check(nestedText.contains("translucency: true"), "nested style map is preserved")
check(nestedText.contains("manual_theme:"), "manual scheme override is preserved")
check(!nestedText.contains("rimeflow_user_old_light"), "stale managed scheme is removed")
check(nestedText.contains("style/color_scheme: rimeflow_ink_light"), "selected theme wins over nested map")
check(nestedText.contains("style/candidate_list_layout: stacked"), "layout wins over nested map")

try "patch: []\n".write(to: nestedStore.squirrelCustomURL, atomically: true, encoding: .utf8)
do {
  try nestedStore.selectTheme(ink, in: catalog)
  check(false, "malformed patch should be rejected")
} catch {
  let unchanged = try String(contentsOf: nestedStore.squirrelCustomURL, encoding: .utf8)
  check(unchanged == "patch: []\n", "malformed patch is left untouched")
}

// MARK: - Custom skin batch deletion

do {
  let store = try makeBatchStore(root: root, shared: shared, name: "empty")
  let coordinator = RimeFlowThemeBatchDeletionCoordinator(store: store)
  do {
    _ = try coordinator.execute(
      targets: [],
      appliedThemeID: nil,
      appliedLightSchemeID: nil,
      appliedDarkSchemeID: nil,
      defaultThemeID: ink.identifier,
      reload: { true }
    )
    check(false, "batch deletion rejects an empty selection")
  } catch RimeFlowThemeBatchDeleteError.emptySelection {
    check(true, "batch deletion rejects an empty selection")
  }
}

do {
  let store = try makeBatchStore(root: root, shared: shared, name: "applied")
  let target = try createUserTheme(in: store, copying: ink, title: "正在使用")
  try store.selectTheme(target, in: store.loadCatalog())
  let captured = try captureTarget(in: store, theme: target)
  let result = try RimeFlowThemeBatchDeletionCoordinator(store: store).execute(
    targets: [captured],
    appliedThemeID: target.identifier,
    appliedLightSchemeID: target.lightSchemeID,
    appliedDarkSchemeID: target.darkSchemeID,
    defaultThemeID: ink.identifier,
    reload: { true }
  )
  check(result.deleted.map(\.identifier) == [target.identifier], "applied skin is deleted")
  check(result.failures.isEmpty, "applied skin deletion has no failures")
  check(result.fallbackTheme?.identifier == ink.identifier, "applied skin falls back to built-in default")
  check(
    !FileManager.default.fileExists(atPath: target.fileURL!.path),
    "applied skin file is removed"
  )
  let config = try String(contentsOf: store.squirrelCustomURL, encoding: .utf8)
  check(
    config.contains("style/color_scheme: \(ink.lightSchemeID)"),
    "fallback updates the active light scheme"
  )
  check(
    config.contains("style/color_scheme_dark: \(ink.darkSchemeID)"),
    "fallback updates the active dark scheme"
  )
}

do {
  let store = try makeBatchStore(root: root, shared: shared, name: "preview-only")
  let active = try createUserTheme(in: store, copying: ink, title: "已应用")
  let preview = try createUserTheme(in: store, copying: sea, title: "仅预览")
  try store.selectTheme(active, in: store.loadCatalog())
  let captured = try captureTarget(in: store, theme: preview)
  let result = try RimeFlowThemeBatchDeletionCoordinator(store: store).execute(
    targets: [captured],
    appliedThemeID: active.identifier,
    appliedLightSchemeID: active.lightSchemeID,
    appliedDarkSchemeID: active.darkSchemeID,
    defaultThemeID: ink.identifier,
    reload: { true }
  )
  check(result.fallbackTheme == nil, "deleting preview-only skin does not force a fallback")
  check(result.deleted.count == 1, "preview-only skin is deleted")
  let config = try String(contentsOf: store.squirrelCustomURL, encoding: .utf8)
  check(
    config.contains("style/color_scheme: \(active.lightSchemeID)"),
    "preview-only deletion keeps the applied skin"
  )
  check(
    !config.contains(preview.fileDisplayName),
    "preview-only deletion removes its managed include"
  )
}

do {
  let store = try makeBatchStore(root: root, shared: shared, name: "dark-reference")
  let active = try createUserTheme(in: store, copying: ink, title: "当前浅色")
  let dark = try createUserTheme(in: store, copying: sea, title: "独立深色")
  try store.selectTheme(active, in: store.loadCatalog())
  let captured = try captureTarget(in: store, theme: dark)
  let result = try RimeFlowThemeBatchDeletionCoordinator(store: store).execute(
    targets: [captured],
    appliedThemeID: active.identifier,
    appliedLightSchemeID: active.lightSchemeID,
    appliedDarkSchemeID: dark.darkSchemeID,
    defaultThemeID: ink.identifier,
    reload: { true }
  )
  check(
    result.darkReferenceFollowedCurrent,
    "deleting an independent dark reference switches it to follow current"
  )
  check(result.fallbackTheme == nil, "dark reference deletion does not replace the active light theme")
  let config = try String(contentsOf: store.squirrelCustomURL, encoding: .utf8)
  check(
    config.contains("style/color_scheme_dark: \(active.darkSchemeID)"),
    "dark scheme follows the active light theme pair"
  )
  check(
    config.contains("style/color_scheme: \(active.lightSchemeID)"),
    "light scheme remains unchanged"
  )
}

do {
  let store = try makeBatchStore(root: root, shared: shared, name: "same-title")
  let first = try createUserTheme(in: store, copying: ink, title: "同名")
  let second = try createUserTheme(in: store, copying: sea, title: "同名")
  check(first.identifier != second.identifier, "same-title skins retain distinct stable identifiers")
  let captured = try captureTarget(in: store, theme: first)
  let result = try RimeFlowThemeBatchDeletionCoordinator(store: store).execute(
    targets: [captured],
    appliedThemeID: nil,
    appliedLightSchemeID: nil,
    appliedDarkSchemeID: nil,
    defaultThemeID: ink.identifier,
    reload: { true }
  )
  check(result.deleted.map(\.identifier) == [first.identifier], "selected same-title skin is deleted")
  check(
    FileManager.default.fileExists(atPath: second.fileURL!.path),
    "other same-title skin file is preserved"
  )
  check(
    store.loadCatalog().userThemes.contains(where: { $0.identifier == second.identifier }),
    "other same-title skin remains registered"
  )
}

do {
  let store = try makeBatchStore(root: root, shared: shared, name: "stale-content")
  let target = try createUserTheme(in: store, copying: ink, title: "内容变化")
  let captured = try captureTarget(in: store, theme: target)
  let url = target.fileURL!
  let original = try String(contentsOf: url, encoding: .utf8)
  try (original + "\n# changed after selection\n").write(to: url, atomically: true, encoding: .utf8)
  do {
    _ = try RimeFlowThemeBatchDeletionCoordinator(store: store).execute(
      targets: [captured],
      appliedThemeID: nil,
      appliedLightSchemeID: nil,
      appliedDarkSchemeID: nil,
      defaultThemeID: ink.identifier,
      reload: { true }
    )
    check(false, "content change after selection invalidates the selection")
  } catch RimeFlowThemeBatchDeleteError.staleSelection {
    check(true, "content change after selection invalidates the selection")
  }
  check(FileManager.default.fileExists(atPath: url.path), "stale-content file is not deleted")
}

do {
  let store = try makeBatchStore(root: root, shared: shared, name: "stale-mode")
  let target = try createUserTheme(in: store, copying: ink, title: "权限变化")
  let captured = try captureTarget(in: store, theme: target)
  try FileManager.default.setAttributes(
    [.posixPermissions: 0o600],
    ofItemAtPath: target.fileURL!.path
  )
  do {
    _ = try RimeFlowThemeBatchDeletionCoordinator(store: store).execute(
      targets: [captured],
      appliedThemeID: nil,
      appliedLightSchemeID: nil,
      appliedDarkSchemeID: nil,
      defaultThemeID: ink.identifier,
      reload: { true }
    )
    check(false, "permission change after selection requires refresh")
  } catch RimeFlowThemeBatchDeleteError.staleSelection {
    check(true, "permission change after selection requires refresh")
  }
  check(
    FileManager.default.fileExists(atPath: target.fileURL!.path),
    "permission-changed file is not deleted"
  )
}

do {
  let store = try makeBatchStore(root: root, shared: shared, name: "unsafe")
  _ = try store.prepareThemesDirectory()
  let outside = root.appendingPathComponent("batch-outside.yaml")
  try "name: outside\n".write(to: outside, atomically: true, encoding: .utf8)
  let link = store.themesDirectory.appendingPathComponent("linked.yml")
  try FileManager.default.createSymbolicLink(at: link, withDestinationURL: outside)
  let directory = store.themesDirectory.appendingPathComponent("folder.yaml", isDirectory: true)
  try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
  func forged(
    identifier: String,
    title: String,
    url: URL
  ) -> RimeFlowThemeRecord {
    RimeFlowThemeRecord(
      identifier: identifier,
      title: title,
      detail: "",
      origin: .user,
      lightSchemeID: "rimeflow_user_\(identifier)_light",
      darkSchemeID: "rimeflow_user_\(identifier)_dark",
      fileURL: url,
      light: ink.light,
      dark: ink.dark
    )
  }
  for candidate in [
    forged(identifier: "link.yml", title: "link", url: link),
    forged(identifier: "folder.yaml", title: "folder", url: directory),
    forged(identifier: "outside.yaml", title: "outside", url: outside),
  ] {
    do {
      _ = try store.captureUserThemeIdentity(candidate)
      check(false, "unsafe source \(candidate.title) is rejected")
    } catch {
      check(true, "unsafe source \(candidate.title) is rejected")
    }
  }
  let outsideText = try String(contentsOf: outside, encoding: .utf8)
  check(outsideText == "name: outside\n", "rejected outside source remains untouched")
}

do {
  let store = try makeBatchStore(root: root, shared: shared, name: "partial")
  let failing = try createUserTheme(in: store, copying: ink, title: "会失败")
  let succeeding = try createUserTheme(in: store, copying: sea, title: "会成功")
  let targets = [
    try captureTarget(in: store, theme: failing),
    try captureTarget(in: store, theme: succeeding),
  ]
  let coordinator = RimeFlowThemeBatchDeletionCoordinator(
    store: store,
    deleteHandler: { theme, _ in
      if theme.identifier == failing.identifier {
        throw NSError(domain: "test", code: 1, userInfo: [
          NSLocalizedDescriptionKey: "simulated delete failure",
        ])
      }
      try store.deleteUserTheme(theme)
    }
  )
  let result = try coordinator.execute(
    targets: targets,
    appliedThemeID: nil,
    appliedLightSchemeID: nil,
    appliedDarkSchemeID: nil,
    defaultThemeID: ink.identifier,
    reload: { true }
  )
  check(result.deleted.map(\.identifier) == [succeeding.identifier], "partial success deletes successful items")
  check(result.failures.map(\.identifier) == [failing.identifier], "partial failure reports only failed items")
  check(
    FileManager.default.fileExists(atPath: failing.fileURL!.path),
    "failed item remains on disk for retry"
  )
  check(
    !FileManager.default.fileExists(atPath: succeeding.fileURL!.path),
    "successful item is removed during partial success"
  )
}

do {
  let store = try makeBatchStore(root: root, shared: shared, name: "changed-stop")
  let first = try createUserTheme(in: store, copying: ink, title: "先变化")
  let second = try createUserTheme(in: store, copying: sea, title: "后处理")
  let targets = [
    try captureTarget(in: store, theme: first),
    try captureTarget(in: store, theme: second),
  ]
  let coordinator = RimeFlowThemeBatchDeletionCoordinator(
    store: store,
    deleteHandler: { theme, _ in
      if theme.identifier == first.identifier {
        throw RimeFlowThemeError.themeChanged(first.title)
      }
      try store.deleteUserTheme(theme)
    }
  )
  let result = try coordinator.execute(
    targets: targets,
    appliedThemeID: nil,
    appliedLightSchemeID: nil,
    appliedDarkSchemeID: nil,
    defaultThemeID: ink.identifier,
    reload: { true }
  )
  check(result.deleted.isEmpty, "theme-changed failure stops the batch without deleting later items")
  check(result.failures.count == 2, "stopped batch reports current and remaining items")
  check(result.requiresRefresh, "theme-changed failure requests refresh")
  check(
    FileManager.default.fileExists(atPath: second.fileURL!.path),
    "unprocessed item remains on disk after stop"
  )
}

do {
  let store = try makeBatchStore(root: root, shared: shared, name: "config-failure")
  let target = try createUserTheme(in: store, copying: ink, title: "配置失败")
  try store.selectTheme(target, in: store.loadCatalog())
  let captured = try captureTarget(in: store, theme: target)
  var reloadCalled = false
  let coordinator = RimeFlowThemeBatchDeletionCoordinator(
    store: store,
    reconcileHandler: { _, _, _ in
      throw NSError(domain: "test", code: 2, userInfo: [
        NSLocalizedDescriptionKey: "simulated config failure",
      ])
    }
  )
  let result = try coordinator.execute(
    targets: [captured],
    appliedThemeID: target.identifier,
    appliedLightSchemeID: target.lightSchemeID,
    appliedDarkSchemeID: target.darkSchemeID,
    defaultThemeID: ink.identifier,
    reload: {
      reloadCalled = true
      return true
    }
  )
  check(result.deleted.count == 1, "file deletion is reported after config write failure")
  check(!result.configurationUpdated, "config failure is not reported as success")
  check(result.configurationError?.contains("simulated config failure") == true, "config failure reason is surfaced")
  check(!reloadCalled, "reload is skipped when configuration was not updated")
  check(result.requiresRefresh, "config failure requires refresh")
  check(
    !FileManager.default.fileExists(atPath: target.fileURL!.path),
    "config failure leaves the file removed so UI can explain recovery"
  )
}

do {
  let store = try makeBatchStore(root: root, shared: shared, name: "reload-failure")
  let target = try createUserTheme(in: store, copying: ink, title: "重载失败")
  let captured = try captureTarget(in: store, theme: target)
  let result = try RimeFlowThemeBatchDeletionCoordinator(store: store).execute(
    targets: [captured],
    appliedThemeID: nil,
    appliedLightSchemeID: nil,
    appliedDarkSchemeID: nil,
    defaultThemeID: ink.identifier,
    reload: { false }
  )
  check(result.deleted.count == 1, "skin deletion completes before reload failure")
  check(result.configurationUpdated, "configuration update succeeds before reload failure")
  check(result.reloadFailed, "reload failure is reported separately")
  check(result.requiresRefresh, "reload failure requests refresh")
}

do {
  let store = try makeBatchStore(root: root, shared: shared, name: "config-preflight")
  let target = try createUserTheme(in: store, copying: ink, title: "配置预检")
  let captured = try captureTarget(in: store, theme: target)
  let outsideConfig = root.appendingPathComponent("batch-config-target.yaml")
  try "patch: {}\n".write(to: outsideConfig, atomically: true, encoding: .utf8)
  if FileManager.default.fileExists(atPath: store.squirrelCustomURL.path) {
    try FileManager.default.removeItem(at: store.squirrelCustomURL)
  }
  try FileManager.default.createSymbolicLink(
    at: store.squirrelCustomURL,
    withDestinationURL: outsideConfig
  )
  do {
    _ = try RimeFlowThemeBatchDeletionCoordinator(store: store).execute(
      targets: [captured],
      appliedThemeID: nil,
      appliedLightSchemeID: nil,
      appliedDarkSchemeID: nil,
      defaultThemeID: ink.identifier,
      reload: { true }
    )
    check(false, "unsafe config preflight blocks deletion")
  } catch RimeFlowThemeBatchDeleteError.configurationUnavailable {
    check(true, "unsafe config preflight blocks deletion")
  }
  check(
    FileManager.default.fileExists(atPath: target.fileURL!.path),
    "preflight failure leaves every skin in place"
  )
  let configTargetText = try String(contentsOf: outsideConfig, encoding: .utf8)
  check(
    configTargetText == "patch: {}\n",
    "preflight failure does not modify symlink target"
  )
}

do {
  let store = try makeBatchStore(root: root, shared: shared, name: "no-default")
  let noBuiltInShared = root.appendingPathComponent("batch-no-builtins-shared", isDirectory: true)
  try FileManager.default.createDirectory(at: noBuiltInShared, withIntermediateDirectories: true)
  let noBuiltInUser = root.appendingPathComponent("batch-no-builtins-user", isDirectory: true)
  try FileManager.default.createDirectory(at: noBuiltInUser, withIntermediateDirectories: true)
  let noBuiltInStore = RimeFlowThemeStore(
    userDirectory: noBuiltInUser,
    sharedSupportDirectory: noBuiltInShared
  )
  let orphan = try createUserTheme(in: noBuiltInStore, copying: ink, title: "孤立皮肤")
  let captured = try captureTarget(in: noBuiltInStore, theme: orphan)
  do {
    _ = try RimeFlowThemeBatchDeletionCoordinator(store: noBuiltInStore).execute(
      targets: [captured],
      appliedThemeID: orphan.identifier,
      appliedLightSchemeID: orphan.lightSchemeID,
      appliedDarkSchemeID: orphan.darkSchemeID,
      defaultThemeID: nil,
      reload: { true }
    )
    check(false, "missing built-in fallback blocks applied-skin deletion")
  } catch RimeFlowThemeBatchDeleteError.defaultUnavailable {
    check(true, "missing built-in fallback blocks applied-skin deletion")
  }
  check(
    FileManager.default.fileExists(atPath: orphan.fileURL!.path),
    "missing fallback leaves applied skin untouched"
  )
  _ = store
}

do {
  let store = try makeBatchStore(root: root, shared: shared, name: "delete-then-create")
  let target = try createUserTheme(in: store, copying: ink, title: "唯一皮肤")
  let captured = try captureTarget(in: store, theme: target)
  let result = try RimeFlowThemeBatchDeletionCoordinator(store: store).execute(
    targets: [captured],
    appliedThemeID: nil,
    appliedLightSchemeID: nil,
    appliedDarkSchemeID: nil,
    defaultThemeID: ink.identifier,
    reload: { true }
  )
  check(result.deleted.count == 1, "last custom skin can be deleted")
  check(store.loadCatalog().userThemes.isEmpty, "no custom skins remain after deleting the last one")
  let recreated = try createUserTheme(in: store, copying: ink, title: "重新创建")
  check(store.loadCatalog().userThemes.map(\.identifier) == [recreated.identifier], "custom skin can be created after deleting all")
}

let finalBuiltInHash = try sha256(builtInURL)
check(finalBuiltInHash == builtInHash, "built-in squirrel.yaml is never modified")
print("ALL THEME STORE CHECKS PASSED")
