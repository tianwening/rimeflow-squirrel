import Foundation

enum InputMethodLaunchGuard {
  static func detectsRapidRelaunch(
    isUpstreamIdentity: Bool,
    directory: URL = FileManager.default.temporaryDirectory,
    now: Date = .now
  ) -> Bool {
    // Preserve Squirrel's existing protection for rapid relaunches of Squirrel itself.
    let filename = isUpstreamIdentity ? "squirrel_launch.json" : "rimeflow_launch.json"
    let record = directory.appendingPathComponent(filename)
    let decoder = JSONDecoder()
    decoder.dateDecodingStrategy = .millisecondsSince1970
    var detected = false
    do {
      let previousLaunch = try decoder.decode(Date.self, from: Data(contentsOf: record, options: .uncached))
      detected = previousLaunch.timeIntervalSince(now) >= -2
    } catch let error as NSError where error.domain == NSCocoaErrorDomain && error.code == NSFileReadNoSuchFileError {
      // A first launch normally has no record yet.
    } catch {
      print("Error reading the input method launch record: \(error.localizedDescription)")
    }
    do {
      let encoder = JSONEncoder()
      encoder.dateEncodingStrategy = .millisecondsSince1970
      try encoder.encode(now).write(to: record, options: .atomic)
    } catch {
      print("Error writing the input method launch record: \(error.localizedDescription)")
    }
    return detected
  }
}
