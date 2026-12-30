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

let root = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
let shared = root.appendingPathComponent("shared", isDirectory: true)
let user = root.appendingPathComponent("user", isDirectory: true)
let store = RimeFlowThemeStore(userDirectory: user, sharedSupportDirectory: shared)
let builtInURL = shared.appendingPathComponent("squirrel.yaml")
let builtInHash = try sha256(builtInURL)

var catalog = store.loadCatalog()
check(catalog.builtInThemes.count == 5, "five built-in paired themes")
check(catalog.issues.isEmpty, "built-in catalog has no issues")
check(store.loadAppearanceMode() == .system, "appearance defaults to system")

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

let finalBuiltInHash = try sha256(builtInURL)
check(finalBuiltInHash == builtInHash, "built-in squirrel.yaml is never modified")
print("ALL THEME STORE CHECKS PASSED")
