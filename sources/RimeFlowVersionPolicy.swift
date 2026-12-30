import Foundation

enum RimeFlowVersionPolicy {
  static func distributionVersion(in installationYAML: String) -> String? {
    for line in installationYAML.components(separatedBy: .newlines) {
      let trimmed = line.trimmingCharacters(in: .whitespaces)
      guard trimmed.hasPrefix("distribution_version:") else {
        continue
      }
      var value = String(trimmed.dropFirst("distribution_version:".count))
        .trimmingCharacters(in: .whitespaces)
      if value.count >= 2, let first = value.first, let last = value.last,
         first == last, first == "\"" || first == "'" {
        value.removeFirst()
        value.removeLast()
      }
      return value.isEmpty ? nil : value
    }
    return nil
  }

  static func shouldForceFullDeployment(
    installedVersion: String?,
    runningVersion: String?
  ) -> Bool {
    guard let installedVersion, !installedVersion.isEmpty,
          let runningVersion, !runningVersion.isEmpty else {
      return false
    }
    return installedVersion != runningVersion
  }
}
