import Foundation

func check(_ condition: @autoclosure () -> Bool, _ message: String) {
  guard condition() else {
    fatalError("FAILED: \(message)")
  }
  print("PASS: \(message)")
}

func importTable(in text: String) -> [String] {
  let lines = text.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
  guard let start = lines.firstIndex(where: {
    $0.trimmingCharacters(in: .whitespaces) == "import_tables:"
  }), let end = lines[(start + 1)...].firstIndex(where: {
    $0.trimmingCharacters(in: .whitespaces) == "..."
  }) else {
    return []
  }
  return lines[(start + 1)..<end].compactMap { line in
    let trimmed = line.trimmingCharacters(in: .whitespaces)
    guard trimmed.hasPrefix("- ") else {
      return nil
    }
    return String(trimmed.dropFirst(2))
  }
}

let root = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
let shared = root.appendingPathComponent("shared", isDirectory: true)
let user = root.appendingPathComponent("user", isDirectory: true)
let customUser = root.appendingPathComponent("custom-user", isDirectory: true)
let store = RimeFlowDictionaryStore(
  userDirectory: user,
  sharedSupportDirectory: shared
)

let catalog = try store.loadCatalog()
check(catalog.schemaVersion == 2, "catalog uses hierarchical schema version 2")
check(catalog.schemaId == "rime_ice", "catalog targets rime_ice")
check(catalog.optionalItems.count == 25, "catalog contains all 25 optional dictionaries")
check(catalog.groups.map(\.id) == ["rime-ice-builtin", "lufsx", "msime"], "catalog exposes three source groups")
check(catalog.defaultSelection.isEmpty, "optional dictionaries default to disabled")

let builtInGroup = catalog.groups.first { $0.id == "rime-ice-builtin" }!
let lufsxGroup = catalog.groups.first { $0.id == "lufsx" }!
let msimeGroup = catalog.groups.first { $0.id == "msime" }!
check(builtInGroup.itemIDs == ["41448", "ext", "tencent"], "built-in group covers the three bundled optional dictionaries")
check(lufsxGroup.itemIDs.count == 16 && lufsxGroup.sections.count == 4, "LufsX group covers all 16 dictionaries in four layers")
check(msimeGroup.itemIDs.count == 6 && msimeGroup.sections.count == 2, "msime group covers all six professional packs")

let allLuftsX = catalog.toggling(groupID: "lufsx", enabled: true, in: [])!
check(allLuftsX.count == 16 && allLuftsX.isSuperset(of: lufsxGroup.itemIDs), "master switch selects every LufsX child")
let onlyLuftsXDomain = catalog.toggling(groupID: "lufsx", sectionID: "lufsx-l3", enabled: true, in: [])!
check(
  onlyLuftsXDomain == [
    "lufsx-domain-tech", "lufsx-domain-finance", "lufsx-domain-medical",
    "lufsx-domain-food", "lufsx-domain-animal",
  ],
  "secondary switch selects only its five specialist dictionaries"
)
let mixedSelection = allLuftsX.subtracting(["lufsx-domain-food"])
let selectedAfterGroupOff = catalog.toggling(
  groupID: "lufsx",
  enabled: false,
  in: mixedSelection.union(["ext"])
)!
check(selectedAfterGroupOff == ["ext"], "turning off a group clears only that group's children")
let restoredAll = catalog.toggling(
  groupID: "lufsx",
  enabled: true,
  in: selectedAfterGroupOff
)!
check(restoredAll.isSuperset(of: lufsxGroup.itemIDs), "turning on a group after partial selection selects all children")

check(!store.hasUnmanagedOverride(), "fresh user directory has no unmanaged override")
let firstSynchronization = try store.synchronizeManagedOverride()
check(firstSynchronization, "first launch writes the managed override")
check(!store.hasUnmanagedOverride(), "newly generated override validates")
var overrideText = try String(contentsOf: store.managedDictionaryURL, encoding: .utf8)
check(
  overrideText.hasPrefix(RimeFlowDictionaryStore.managedHeader),
  "managed override is clearly marked"
)
check(
  importTable(in: overrideText) == ["cn_dicts/8105", "cn_dicts/base", "cn_dicts/others"],
  "default override loads only the fixed lightweight dictionaries"
)

try store.apply(enabledIDs: ["ext"])
let extImports = importTable(
  in: try String(contentsOf: store.managedDictionaryURL, encoding: .utf8)
)
check(
  extImports == ["cn_dicts/8105", "cn_dicts/base", "cn_dicts/ext", "cn_dicts/others"],
  "enabling ext places it after base and before others"
)
let persistedSelection = try store.loadEnabledIDs()
check(persistedSelection == ["ext"], "selection persists in user state")
let secondSynchronization = try store.synchronizeManagedOverride()
check(secondSynchronization == false, "matching override is not rewritten")

try store.apply(enabledIDs: onlyLuftsXDomain)
overrideText = try String(contentsOf: store.managedDictionaryURL, encoding: .utf8)
check(
  importTable(in: overrideText) == [
    "cn_dicts/8105",
    "cn_dicts/base",
    "cn_dicts/others",
    "rimeflow_extensions/lufsx/domain_tech",
    "rimeflow_extensions/lufsx/domain_finance",
    "rimeflow_extensions/lufsx/domain_medical",
    "rimeflow_extensions/lufsx/domain_food",
    "rimeflow_extensions/lufsx/domain_animal",
  ],
  "secondary-only selection imports only the selected specialist dictionaries"
)
let persistedDomainSelection = try store.loadEnabledIDs()
check(persistedDomainSelection == onlyLuftsXDomain, "secondary-only selection persists")

try store.apply(enabledIDs: allLuftsX)
let allLuftsXImports = importTable(
  in: try String(contentsOf: store.managedDictionaryURL, encoding: .utf8)
)
check(
  allLuftsXImports.count == 19 &&
    allLuftsXImports.filter { $0.hasPrefix("rimeflow_extensions/lufsx/") }.count == 16,
  "LufsX master switch imports all 16 dictionaries alongside the fixed base"
)

try store.apply(enabledIDs: [])
let resetOverrideText = try String(
  contentsOf: store.managedDictionaryURL,
  encoding: .utf8
)
check(
  importTable(in: resetOverrideText) == ["cn_dicts/8105", "cn_dicts/base", "cn_dicts/others"],
  "disabling every option restores the lightweight import table"
)

let migrationState = """
{
  "enabled" : [
    "ext"
  ],
  "schemaVersion" : 1
}
"""
try FileManager.default.createDirectory(
  at: store.stateURL.deletingLastPathComponent(),
  withIntermediateDirectories: true
)
try Data(migrationState.utf8).write(to: store.stateURL, options: .atomic)
let migratedEnabledIDs = try store.loadEnabledIDs()
check(
  migratedEnabledIDs == ["ext"],
  "schema version 1 selections migrate without being discarded"
)
try store.apply(enabledIDs: ["ext"])
let migratedData = try Data(contentsOf: store.stateURL)
let migratedJSON = try JSONSerialization.jsonObject(with: migratedData) as? [String: Any]
check(migratedJSON?["schemaVersion"] as? Int == 2, "subsequent writes upgrade state to schema version 2")

let customStore = RimeFlowDictionaryStore(
  userDirectory: customUser,
  sharedSupportDirectory: shared
)
try FileManager.default.createDirectory(at: customUser, withIntermediateDirectories: true)
try Data("name: personal_override\n...\n".utf8).write(
  to: customStore.managedDictionaryURL,
  options: .atomic
)
check(customStore.hasUnmanagedOverride(), "hand-written rime_ice.dict.yaml is detected")
do {
  try customStore.apply(enabledIDs: ["ext"])
  check(false, "unmanaged override must not be replaced")
} catch RimeFlowDictionaryError.unmanagedOverride {
  check(true, "unmanaged override blocks automatic writes")
} catch {
  check(false, "unexpected unmanaged override error: \(error)")
}
let customOverride = try String(
  contentsOf: customStore.managedDictionaryURL,
  encoding: .utf8
)
check(
  customOverride == "name: personal_override\n...\n",
  "unmanaged override stays byte-for-byte intact"
)

do {
  try store.apply(enabledIDs: ["missing"])
  check(false, "unknown catalog id must fail")
} catch RimeFlowDictionaryError.unknownSelection("missing") {
  check(true, "unknown catalog ids are rejected")
}

let editedUser = root.appendingPathComponent("edited-user", isDirectory: true)
let editedStore = RimeFlowDictionaryStore(
  userDirectory: editedUser,
  sharedSupportDirectory: shared
)
try editedStore.synchronizeManagedOverride()
var editedText = try String(contentsOf: editedStore.managedDictionaryURL, encoding: .utf8)
editedText += "# manual edit\n"
try Data(editedText.utf8).write(to: editedStore.managedDictionaryURL, options: .atomic)
check(
  editedStore.hasUnmanagedOverride(),
  "manual edits invalidate the managed-override checksum"
)
let editedSynchronization = try editedStore.synchronizeManagedOverride()
check(!editedSynchronization, "edited override is not overwritten on synchronization")
let preservedEditedText = try String(
  contentsOf: editedStore.managedDictionaryURL,
  encoding: .utf8
)
check(
  preservedEditedText == editedText,
  "edited override remains byte-for-byte intact"
)
