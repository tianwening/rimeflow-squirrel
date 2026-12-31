import Foundation
import CryptoKit

enum RimeFlowDictionaryError: LocalizedError {
  case invalidCatalog(String)
  case missingResource(String)
  case invalidDictionaryFile
  case unmanagedOverride
  case unknownSelection(String)

  var errorDescription: String? {
    switch self {
    case let .invalidCatalog(reason):
      return "词库目录无效：\(reason)"
    case let .missingResource(path):
      return "缺少词库资源：\(path)"
    case .invalidDictionaryFile:
      return "无法识别 rime_ice.dict.yaml 的导入表。"
    case .unmanagedOverride:
      return "检测到手工维护的 rime_ice.dict.yaml；为避免覆盖，行云笺不会改动它。"
    case let .unknownSelection(identifier):
      return "词库目录里没有可选项：\(identifier)"
    }
  }
}

struct RimeFlowDictionaryImport: Codable, Equatable {
  let id: String
  let path: String
  let `import`: String
  let order: Int
  let sizeBytes: Int?
  let sha256: String?
}

struct RimeFlowDictionaryItem: Codable, Equatable, Identifiable {
  let id: String
  let title: String
  private let description: String
  let path: String
  let `import`: String
  let order: Int
  let defaultEnabled: Bool
  let sizeBytes: Int?
  let sha256: String?

  var summary: String {
    description
  }

  var formattedSize: String? {
    guard let sizeBytes else {
      return nil
    }
    return ByteCountFormatter.string(fromByteCount: Int64(sizeBytes), countStyle: .file)
  }
}

struct RimeFlowDictionarySection: Codable, Equatable {
  let id: String
  let title: String
  let itemIDs: [String]
}

struct RimeFlowDictionaryGroup: Codable, Equatable, Identifiable {
  let id: String
  let title: String
  let description: String
  let source: String
  let sourceURL: String
  let version: String
  let license: String
  let defaultExpanded: Bool
  let sections: [RimeFlowDictionarySection]

  var itemIDs: Set<String> {
    Set(sections.flatMap(\.itemIDs))
  }
}

struct RimeFlowDictionaryCatalog: Codable, Equatable {
  let schemaVersion: Int
  let schemaId: String
  let dictionaryFile: String
  let fixedImports: [RimeFlowDictionaryImport]
  let optionalItems: [RimeFlowDictionaryItem]
  let groups: [RimeFlowDictionaryGroup]

  var defaultSelection: Set<String> {
    Set(optionalItems.filter(\.defaultEnabled).map(\.id))
  }

  var optionalItemsByID: [String: RimeFlowDictionaryItem] {
    Dictionary(uniqueKeysWithValues: optionalItems.map { ($0.id, $0) })
  }

  func toggling(
    groupID: String,
    enabled: Bool,
    in currentSelection: Set<String>
  ) -> Set<String>? {
    guard let group = groups.first(where: { $0.id == groupID }) else {
      return nil
    }
    return toggling(
      itemIDs: group.itemIDs,
      enabled: enabled,
      in: currentSelection
    )
  }

  func toggling(
    groupID: String,
    sectionID: String,
    enabled: Bool,
    in currentSelection: Set<String>
  ) -> Set<String>? {
    guard let section = groups
      .first(where: { $0.id == groupID })?
      .sections.first(where: { $0.id == sectionID })
    else {
      return nil
    }
    return toggling(
      itemIDs: Set(section.itemIDs),
      enabled: enabled,
      in: currentSelection
    )
  }

  private func toggling(
    itemIDs: Set<String>,
    enabled: Bool,
    in currentSelection: Set<String>
  ) -> Set<String> {
    var updated = currentSelection
    if enabled {
      updated.formUnion(itemIDs)
    } else {
      updated.subtract(itemIDs)
    }
    return updated
  }
}

final class RimeFlowDictionaryStore {
  static let managedHeader = "# Managed by RimeFlow dictionary manager."
  private static let managedDigestPrefix = "# rimeflow-managed-sha256: "

  let userDirectory: URL
  let sharedSupportDirectory: URL

  private let fileManager: FileManager

  init(
    userDirectory: URL,
    sharedSupportDirectory: URL,
    fileManager: FileManager = .default
  ) {
    self.userDirectory = userDirectory.standardizedFileURL
    self.sharedSupportDirectory = sharedSupportDirectory.standardizedFileURL
    self.fileManager = fileManager
  }

  var catalogURL: URL {
    sharedSupportDirectory
      .appendingPathComponent("rimeflow", isDirectory: true)
      .appendingPathComponent("dictionaries.json", isDirectory: false)
  }

  var builtInDictionaryURL: URL {
    sharedSupportDirectory.appendingPathComponent("rime_ice.dict.yaml", isDirectory: false)
  }

  var managedDictionaryURL: URL {
    userDirectory.appendingPathComponent("rime_ice.dict.yaml", isDirectory: false)
  }

  var stateURL: URL {
    userDirectory
      .appendingPathComponent("rimeflow", isDirectory: true)
      .appendingPathComponent("dictionaries.json", isDirectory: false)
  }

  func loadCatalog() throws -> RimeFlowDictionaryCatalog {
    guard fileManager.fileExists(atPath: catalogURL.path) else {
      throw RimeFlowDictionaryError.missingResource("rimeflow/dictionaries.json")
    }
    let catalog: RimeFlowDictionaryCatalog
    do {
      catalog = try JSONDecoder().decode(
        RimeFlowDictionaryCatalog.self,
        from: Data(contentsOf: catalogURL)
      )
    } catch {
      throw RimeFlowDictionaryError.invalidCatalog(error.localizedDescription)
    }
    try validate(catalog)
    return catalog
  }

  func loadEnabledIDs() throws -> Set<String> {
    let catalog = try loadCatalog()
    guard fileManager.fileExists(atPath: stateURL.path) else {
      return catalog.defaultSelection
    }
    guard let data = try? Data(contentsOf: stateURL),
          let state = try? JSONDecoder().decode(State.self, from: data),
          state.schemaVersion == 1 || state.schemaVersion == 2
    else {
      return catalog.defaultSelection
    }
    let knownIDs = Set(catalog.optionalItems.map(\.id))
    return Set(state.enabled).intersection(knownIDs)
  }

  func hasUnmanagedOverride() -> Bool {
    guard fileManager.fileExists(atPath: managedDictionaryURL.path) else {
      return false
    }
    guard let data = try? Data(contentsOf: managedDictionaryURL),
          let text = String(data: data, encoding: .utf8)
    else {
      return true
    }
    return !isGeneratedOverride(text)
  }

  func apply(enabledIDs: Set<String>) throws {
    let catalog = try loadCatalog()
    guard !hasUnmanagedOverride() else {
      throw RimeFlowDictionaryError.unmanagedOverride
    }
    let optionalIDs = Set(catalog.optionalItems.map(\.id))
    if let unknown = enabledIDs.subtracting(optionalIDs).sorted().first {
      throw RimeFlowDictionaryError.unknownSelection(unknown)
    }

    let generated = try makeManagedDictionaryData(
      catalog: catalog,
      enabledIDs: enabledIDs
    )
    let stateData = try JSONEncoder.pretty.encode(
      State(schemaVersion: 2, enabled: enabledIDs.sorted())
    )
    try prepareUserDirectories()

    let previousState = try? Data(contentsOf: stateURL)
    do {
      try stateData.write(to: stateURL, options: .atomic)
      try generated.write(to: managedDictionaryURL, options: .atomic)
    } catch {
      if let previousState {
        try? previousState.write(to: stateURL, options: .atomic)
      } else if fileManager.fileExists(atPath: stateURL.path) {
        try? fileManager.removeItem(at: stateURL)
      }
      throw error
    }
  }

  @discardableResult
  func synchronizeManagedOverride() throws -> Bool {
    let catalog = try loadCatalog()
    guard !hasUnmanagedOverride() else {
      return false
    }
    let enabledIDs = try loadEnabledIDs()
    let generated = try makeManagedDictionaryData(
      catalog: catalog,
      enabledIDs: enabledIDs
    )
    if let current = try? Data(contentsOf: managedDictionaryURL),
       current == generated {
      return false
    }
    try prepareUserDirectories()
    try generated.write(to: managedDictionaryURL, options: .atomic)
    return true
  }

  func makeManagedDictionaryData(
    catalog: RimeFlowDictionaryCatalog,
    enabledIDs: Set<String>
  ) throws -> Data {
    let optionalIDs = Set(catalog.optionalItems.map(\.id))
    if let unknown = enabledIDs.subtracting(optionalIDs).sorted().first {
      throw RimeFlowDictionaryError.unknownSelection(unknown)
    }
    guard fileManager.fileExists(atPath: builtInDictionaryURL.path) else {
      throw RimeFlowDictionaryError.missingResource("rime_ice.dict.yaml")
    }

    let selectedImports = catalog.fixedImports
      + catalog.optionalItems.filter { enabledIDs.contains($0.id) }.map {
        RimeFlowDictionaryImport(
          id: $0.id,
          path: $0.path,
          import: $0.import,
          order: $0.order,
          sizeBytes: $0.sizeBytes,
          sha256: $0.sha256
        )
      }
    let orderedImports = selectedImports.sorted { lhs, rhs in
      if lhs.order != rhs.order {
        return lhs.order < rhs.order
      }
      return lhs.id < rhs.id
    }
    for item in orderedImports {
      let resourceURL = sharedSupportDirectory.appendingPathComponent(item.path)
      guard fileManager.fileExists(atPath: resourceURL.path) else {
        throw RimeFlowDictionaryError.missingResource(item.path)
      }
    }

    let builtIn = try String(contentsOf: builtInDictionaryURL, encoding: .utf8)
    let replacementLines = orderedImports.map { "  - \($0.import)" }
    let replacement = try replacingImportTable(
      in: builtIn,
      with: replacementLines
    )
    var managedBody = [
      Self.managedHeader,
      "# Change selections in RimeFlow → 词库管理. Manual edits in this file may be replaced.",
      replacement,
    ].joined(separator: "\n")
    if !managedBody.hasSuffix("\n") {
      managedBody += "\n"
    }
    let digest = SHA256.hash(data: Data(managedBody.utf8))
      .map { String(format: "%02x", $0) }
      .joined()
    return Data((managedBody + Self.managedDigestPrefix + digest + "\n").utf8)
  }

  private func isGeneratedOverride(_ text: String) -> Bool {
    guard text.hasPrefix(Self.managedHeader + "\n"),
          let markerRange = text.range(of: Self.managedDigestPrefix, options: .backwards),
          text[..<markerRange.lowerBound].hasSuffix("\n")
    else {
      return false
    }
    let body = text[..<markerRange.lowerBound]
    let suffix = text[markerRange.upperBound...]
    guard let lineBreak = suffix.firstIndex(of: "\n") else {
      return false
    }
    let digest = String(suffix[..<lineBreak])
    let remainder = suffix[suffix.index(after: lineBreak)...]
    guard remainder.isEmpty, digest.count == 64,
          digest.allSatisfy({ $0.isHexDigit })
    else {
      return false
    }
    let actual = SHA256.hash(data: Data(body.utf8))
      .map { String(format: "%02x", $0) }
      .joined()
    return actual == digest
  }

  private func validate(_ catalog: RimeFlowDictionaryCatalog) throws {
    guard catalog.schemaVersion == 2 else {
      throw RimeFlowDictionaryError.invalidCatalog("不支持的目录版本")
    }
    guard catalog.schemaId == "rime_ice", catalog.dictionaryFile == "rime_ice.dict.yaml" else {
      throw RimeFlowDictionaryError.invalidCatalog("方案与词库文件名不匹配")
    }
    let allImports = catalog.fixedImports.map(\.import)
      + catalog.optionalItems.map(\.import)
    let allIDs = catalog.fixedImports.map(\.id)
      + catalog.optionalItems.map(\.id)
    if Set(allImports).count != allImports.count || Set(allIDs).count != allIDs.count {
      throw RimeFlowDictionaryError.invalidCatalog("存在重复的词库条目")
    }
    for item in catalog.fixedImports {
      try validatePath(item.path)
      try validateImport(item.import)
    }
    for item in catalog.optionalItems {
      try validatePath(item.path)
      try validateImport(item.import)
      if item.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        || item.summary.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
        throw RimeFlowDictionaryError.invalidCatalog("\(item.id) 缺少名称或说明")
      }
      if item.defaultEnabled {
        throw RimeFlowDictionaryError.invalidCatalog("扩展词库必须默认关闭")
      }
    }

    guard !catalog.groups.isEmpty else {
      throw RimeFlowDictionaryError.invalidCatalog("词库目录没有分组")
    }
    let optionalIDs = Set(catalog.optionalItems.map(\.id))
    var visibleIDs = Set<String>()
    var groupAndSectionIDs = Set<String>()
    for group in catalog.groups {
      try validateNodeID(group.id, existing: &groupAndSectionIDs)
      guard !group.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
            !group.description.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
            !group.source.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
            let sourceURL = URL(string: group.sourceURL),
            sourceURL.scheme == "https",
            !group.version.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
            !group.license.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
      else {
        throw RimeFlowDictionaryError.invalidCatalog("词库分组 \(group.id) 缺少元数据")
      }
      guard !group.sections.isEmpty else {
        throw RimeFlowDictionaryError.invalidCatalog("词库分组 \(group.id) 没有分类")
      }
      for section in group.sections {
        try validateNodeID(section.id, existing: &groupAndSectionIDs)
        guard !section.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              !section.itemIDs.isEmpty
        else {
          throw RimeFlowDictionaryError.invalidCatalog("词库分类 \(section.id) 无效")
        }
        for identifier in section.itemIDs {
          guard optionalIDs.contains(identifier) else {
            throw RimeFlowDictionaryError.invalidCatalog(
              "词库分类引用了不存在的条目：\(identifier)"
            )
          }
          guard visibleIDs.insert(identifier).inserted else {
            throw RimeFlowDictionaryError.invalidCatalog(
              "词库条目出现在多个分类中：\(identifier)"
            )
          }
        }
      }
    }
    guard visibleIDs == optionalIDs else {
      throw RimeFlowDictionaryError.invalidCatalog("存在未归入页面的词库条目")
    }
  }

  private func validateNodeID(
    _ identifier: String,
    existing: inout Set<String>
  ) throws {
    let pattern = "^[a-z0-9][a-z0-9-]*$"
    guard !identifier.isEmpty,
          identifier.range(of: pattern, options: .regularExpression) != nil,
          existing.insert(identifier).inserted
    else {
      throw RimeFlowDictionaryError.invalidCatalog("无效或重复的分组标识：\(identifier)")
    }
  }

  private func validatePath(_ path: String) throws {
    if path.isEmpty || path.hasPrefix("/") || path.split(separator: "/").contains("..") {
      throw RimeFlowDictionaryError.invalidCatalog("不安全的词库路径：\(path)")
    }
  }

  private func validateImport(_ value: String) throws {
    if value.isEmpty || value.hasPrefix("/") || value.split(separator: "/").contains("..") {
      throw RimeFlowDictionaryError.invalidCatalog("不安全的导入项：\(value)")
    }
  }

  private func prepareUserDirectories() throws {
    try fileManager.createDirectory(
      at: stateURL.deletingLastPathComponent(),
      withIntermediateDirectories: true
    )
    try fileManager.createDirectory(
      at: userDirectory,
      withIntermediateDirectories: true
    )
  }

  private func replacingImportTable(
    in source: String,
    with importLines: [String]
  ) throws -> String {
    var lines = source.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
    guard let importIndex = lines.firstIndex(where: {
      $0.trimmingCharacters(in: .whitespaces) == "import_tables:"
    }) else {
      throw RimeFlowDictionaryError.invalidDictionaryFile
    }
    guard let terminatorIndex = lines[(importIndex + 1)...].firstIndex(where: {
      $0.trimmingCharacters(in: .whitespaces) == "..."
    }) else {
      throw RimeFlowDictionaryError.invalidDictionaryFile
    }
    lines.replaceSubrange((importIndex + 1)..<terminatorIndex, with: importLines)
    return lines.joined(separator: "\n")
  }

  private struct State: Codable {
    let schemaVersion: Int
    let enabled: [String]
  }
}

private extension JSONEncoder {
  static var pretty: JSONEncoder {
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
    return encoder
  }
}

final class RimeFlowDictionaryRuntime {
  static let shared = RimeFlowDictionaryRuntime()

  let store: RimeFlowDictionaryStore

  private init() {
    let home = FileManager.default.homeDirectoryForCurrentUser
    let userDirectory = home
      .appendingPathComponent("Library", isDirectory: true)
      .appendingPathComponent("RimeFlow", isDirectory: true)
    let sharedSupportPath = Bundle.main.sharedSupportPath ?? ""
    let sharedSupportDirectory = URL(
      fileURLWithPath: sharedSupportPath,
      isDirectory: true
    )
    store = RimeFlowDictionaryStore(
      userDirectory: userDirectory,
      sharedSupportDirectory: sharedSupportDirectory
    )
  }

  @discardableResult
  func synchronizeBeforeRimeStart() -> Bool {
    do {
      return try store.synchronizeManagedOverride()
    } catch {
      NSLog("RimeFlow dictionary synchronization failed: %@", error.localizedDescription)
      return false
    }
  }
}
