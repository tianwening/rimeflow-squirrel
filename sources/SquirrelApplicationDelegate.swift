//
//  SquirrelApplicationDelegate.swift
//  Squirrel
//
//  Created by Leo Liu on 5/6/24.
//

import UserNotifications
import Sparkle
import AppKit
import CryptoKit

final class SquirrelApplicationDelegate: NSObject, NSApplicationDelegate, SPUStandardUserDriverDelegate, UNUserNotificationCenterDelegate {
  static let rimeWikiURL = URL(string: "https://github.com/rime/home/wiki")!
  static let updateNotificationIdentifier = "\(SquirrelApp.appName)UpdateNotification"
  static let notificationIdentifier = "\(SquirrelApp.appName)Notification"

  let rimeAPI: RimeApi_stdbool = rime_get_api_stdbool().pointee
  var config: SquirrelConfig?
  var panel: SquirrelPanel?
  var enableNotifications = false
  private var forceFullCheckOnNextMaintenance = false
  private var lastDeployedFingerprints: [String: String] = [:]
  let updateController: SPUStandardUpdaterController? = if SquirrelApp.supportsSelfUpdates {
    SPUStandardUpdaterController(startingUpdater: true, updaterDelegate: nil, userDriverDelegate: nil)
  } else {
    nil
  }
  var supportsGentleScheduledUpdateReminders: Bool {
    true
  }

  func standardUserDriverWillHandleShowingUpdate(_ handleShowingUpdate: Bool, forUpdate update: SUAppcastItem, state: SPUUserUpdateState) {
    NSApp.setActivationPolicy(.regular)
    if !state.userInitiated {
      NSApp.dockTile.badgeLabel = "1"
      let content = UNMutableNotificationContent()
      content.title = NSLocalizedString("A new update is available", comment: "Update")
      content.body = NSLocalizedString("Version [version] is now available", comment: "Update").replacingOccurrences(of: "[version]", with: update.displayVersionString)
      let request = UNNotificationRequest(identifier: Self.updateNotificationIdentifier, content: content, trigger: nil)
      UNUserNotificationCenter.current().add(request)
    }
  }

  func standardUserDriverDidReceiveUserAttention(forUpdate update: SUAppcastItem) {
    NSApp.dockTile.badgeLabel = ""
    UNUserNotificationCenter.current().removeDeliveredNotifications(withIdentifiers: [Self.updateNotificationIdentifier])
  }

  func standardUserDriverWillFinishUpdateSession() {
    NSApp.setActivationPolicy(.accessory)
  }

  func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse, withCompletionHandler completionHandler: @escaping () -> Void) {
    if response.notification.request.identifier == Self.updateNotificationIdentifier && response.actionIdentifier == UNNotificationDefaultActionIdentifier {
      updateController?.updater.checkForUpdates()
    }

    completionHandler()
  }

  func applicationWillFinishLaunching(_ notification: Notification) {
    panel = SquirrelPanel(position: .zero)
    if !SquirrelApp.isUpstreamIdentity {
      RimeFlowThemeRuntime.shared.applyApplicationAppearance()
    }
    addObservers()
  }

  func applicationWillTerminate(_ notification: Notification) {
    // swiftlint:disable:next notification_center_detachment
    NotificationCenter.default.removeObserver(self)
    DistributedNotificationCenter.default().removeObserver(self)
    panel?.hide()
  }

  func deploy() {
    print("Start maintenance...")
    if !SquirrelApp.isUpstreamIdentity {
      _ = RimeFlowThemeRuntime.shared.sanitizeManagedConfiguration()
    }
    lastDeployedFingerprints.removeAll()
    self.shutdownRime()
    self.startRime(fullCheck: true)
    self.loadSettings()
    RimeFlowSyncManager.shared.refreshAfterDeploy()
  }

  func reloadThemeConfiguration(
    reloadDefault: Bool = true,
    reloadSquirrel: Bool = true
  ) -> Bool {
    if !SquirrelApp.isUpstreamIdentity {
      _ = RimeFlowThemeRuntime.shared.sanitizeManagedConfiguration()
    }
    var pageOK = true
    var squirrelOK = true
    var didDeploySquirrel = false
    if reloadDefault {
      pageOK = deployConfigIfContentChanged("default.yaml", customFileName: "default.custom.yaml")
    }
    if reloadSquirrel {
      config?.close()
      config = nil
      didDeploySquirrel = true
      squirrelOK = deployConfigIfContentChanged("squirrel.yaml", customFileName: "squirrel.custom.yaml")
    }
    if didDeploySquirrel {
      loadSettings()
    } else if !SquirrelApp.isUpstreamIdentity {
      RimeFlowThemeRuntime.shared.applyApplicationAppearance()
    }
    return pageOK && squirrelOK
  }

  private func deployConfigIfContentChanged(
    _ fileName: String,
    customFileName: String
  ) -> Bool {
    let builtURL = SquirrelApp.userDir
      .appendingPathComponent("build", isDirectory: true)
      .appendingPathComponent(fileName, isDirectory: false)
    let fingerprint = configSourceFingerprint(
      fileName: fileName,
      customFileName: customFileName
    )
    if lastDeployedFingerprints[fileName] == fingerprint,
       FileManager.default.fileExists(atPath: builtURL.path) {
      return true
    }
    let ok = forceDeployConfigFile(fileName)
    if ok {
      lastDeployedFingerprints[fileName] = fingerprint
    }
    return ok
  }

  private func configSourceFingerprint(
    fileName: String,
    customFileName: String
  ) -> String {
    var hasher = SHA256()
    let sharedURL = URL(
      fileURLWithPath: Bundle.main.sharedSupportPath ?? "",
      isDirectory: true
    ).appendingPathComponent(fileName, isDirectory: false)
    let customURL = SquirrelApp.userDir.appendingPathComponent(customFileName, isDirectory: false)
    for url in [sharedURL, customURL] {
      hasher.update(data: Data((url.lastPathComponent + "\0").utf8))
      if let data = try? Data(contentsOf: url) {
        hasher.update(data: Data("1:".utf8))
        hasher.update(data: data)
      } else {
        hasher.update(data: Data("0:".utf8))
      }
    }
    return hasher.finalize().map { String(format: "%02x", $0) }.joined()
  }

  private func forceDeployConfigFile(_ fileName: String) -> Bool {
    // librime ConfigNeedsUpdate compares integer time_t mtimes, so rapid theme
    // changes within the same second are skipped unless the built YAML is absent.
    let builtURL = SquirrelApp.userDir
      .appendingPathComponent("build", isDirectory: true)
      .appendingPathComponent(fileName, isDirectory: false)
    let fileManager = FileManager.default
    let backupData = try? Data(contentsOf: builtURL)
    if fileManager.fileExists(atPath: builtURL.path) {
      try? fileManager.removeItem(at: builtURL)
    }
    let ok = rimeAPI.deploy_config_file(fileName, "config_version")
    if !ok || !fileManager.fileExists(atPath: builtURL.path) {
      if let backupData {
        try? backupData.write(to: builtURL, options: .atomic)
      }
      return false
    }
    return true
  }

  func syncUserData() {
    print("Sync user data")
    _ = rimeAPI.sync_user_data()
  }

  func openLogFolder() {
    NSWorkspace.shared.open(SquirrelApp.logDir)
  }

  func openRimeFolder() {
    NSWorkspace.shared.open(SquirrelApp.userDir)
  }

  func checkForUpdates() {
    guard let updateController else {
      print("Updates are disabled for this build")
      return
    }
    if updateController.updater.canCheckForUpdates {
      print("Checking for updates")
      updateController.updater.checkForUpdates()
    } else {
      print("Cannot check for updates")
    }
  }

  func openWiki() {
    NSWorkspace.shared.open(Self.rimeWikiURL)
  }

  static func showMessage(msgText: String?) {
    let center = UNUserNotificationCenter.current()
    center.requestAuthorization(options: [.alert, .provisional]) { _, error in
      if let error = error {
        print("User notification authorization error: \(error.localizedDescription)")
      }
    }
    center.getNotificationSettings { settings in
      if (settings.authorizationStatus == .authorized || settings.authorizationStatus == .provisional) && settings.alertSetting == .enabled {
        let content = UNMutableNotificationContent()
        content.title = NSLocalizedString(SquirrelApp.localizationKey, comment: "")
        if let msgText = msgText {
          content.subtitle = msgText
        }
        content.interruptionLevel = .active
        let request = UNNotificationRequest(identifier: Self.notificationIdentifier, content: content, trigger: nil)
        center.add(request) { error in
          if let error = error {
            print("User notification request error: \(error.localizedDescription)")
          }
        }
      }
    }
  }

  func setupRime() {
    createDirIfNotExist(path: SquirrelApp.userDir)
    createDirIfNotExist(path: SquirrelApp.logDir)
    if !SquirrelApp.isUpstreamIdentity {
      RimeFlowThemeRuntime.shared.migrateLegacyPreferencesIfNeeded()
      _ = RimeFlowThemeRuntime.shared.sanitizeManagedConfiguration()
    }
    forceFullCheckOnNextMaintenance = shouldForceFullDeploymentForVersionChange()
    // swiftlint:disable identifier_name
    let notification_handler: @convention(c) (UnsafeMutableRawPointer?, RimeSessionId, UnsafePointer<CChar>?, UnsafePointer<CChar>?) -> Void = notificationHandler
    let context_object = Unmanaged.passUnretained(self).toOpaque()
    // swiftlint:enable identifier_name
    rimeAPI.set_notification_handler(notification_handler, context_object)

    var squirrelTraits = RimeTraits.rimeStructInit()
    squirrelTraits.setCString(Bundle.main.sharedSupportPath!, to: \.shared_data_dir)
    squirrelTraits.setCString(SquirrelApp.userDir.path(), to: \.user_data_dir)
    squirrelTraits.setCString(SquirrelApp.logDir.path(), to: \.log_dir)
    squirrelTraits.setCString(SquirrelApp.distributionCodeName, to: \.distribution_code_name)
    squirrelTraits.setCString(SquirrelApp.distributionName, to: \.distribution_name)
    squirrelTraits.setCString(Bundle.main.object(forInfoDictionaryKey: kCFBundleVersionKey as String) as! String, to: \.distribution_version)
    squirrelTraits.setCString(SquirrelApp.rimeAppName, to: \.app_name)
    rimeAPI.setup(&squirrelTraits)
  }

  func startRime(fullCheck: Bool) {
    print("Initializing la rime...")
    rimeAPI.initialize(nil)
    // check for configuration updates
    let shouldForceFullCheck = fullCheck || forceFullCheckOnNextMaintenance
    if rimeAPI.start_maintenance(shouldForceFullCheck) {
      forceFullCheckOnNextMaintenance = false
      // update squirrel config
      // print("[DEBUG] maintenance suceeds")
      _ = rimeAPI.deploy_config_file("squirrel.yaml", "config_version")
    } else {
      // print("[DEBUG] maintenance fails")
    }
  }

  private func shouldForceFullDeploymentForVersionChange() -> Bool {
    let installationFile = SquirrelApp.userDir.appendingPathComponent("installation.yaml")
    guard let text = try? String(contentsOf: installationFile, encoding: .utf8),
          let runningVersion = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String
    else {
      return false
    }
    let installedVersion = RimeFlowVersionPolicy.distributionVersion(in: text)
    return RimeFlowVersionPolicy.shouldForceFullDeployment(
      installedVersion: installedVersion,
      runningVersion: runningVersion
    )
  }

  func loadSettings() {
    // Release the previous handle before reopening so librime drops its weak-cached ConfigData
    // and reads the freshly deployed build/squirrel.yaml from disk.
    config?.close()
    config = nil
    let loadedConfig = SquirrelConfig()
    if !loadedConfig.openBaseConfig() {
      return
    }
    config = loadedConfig

    enableNotifications = config!.getString("show_notifications_when") != "never"
    applyThemePresentation()
  }

  func applyThemePresentation() {
    if !SquirrelApp.isUpstreamIdentity {
      RimeFlowThemeRuntime.shared.applyApplicationAppearance()
    }
    guard let panel, let config else {
      return
    }
    panel.load(config: config, forDarkMode: false)
    panel.load(config: config, forDarkMode: true)
  }

  func loadSettings(for schemaID: String) {
    if schemaID.count == 0 || schemaID.first == "." {
      return
    }
    let schema = SquirrelConfig()
    if let panel = panel, let config = self.config {
      if schema.open(schemaID: schemaID, baseConfig: config) && schema.has(section: "style") {
        panel.load(config: schema, forDarkMode: false)
        panel.load(config: schema, forDarkMode: true)
      } else {
        panel.load(config: config, forDarkMode: false)
        panel.load(config: config, forDarkMode: true)
      }
    }
    schema.close()
  }

  // prevent freezing the system
  func problematicLaunchDetected() -> Bool {
    var detected = false
    let logFile = FileManager.default.temporaryDirectory.appendingPathComponent("squirrel_launch.json", conformingTo: .json)
    // print("[DEBUG] archive: \(logFile)")
    do {
      let archive = try Data(contentsOf: logFile, options: [.uncached])
      let decoder = JSONDecoder()
      decoder.dateDecodingStrategy = .millisecondsSince1970
      let previousLaunch = try decoder.decode(Date.self, from: archive)
      if previousLaunch.timeIntervalSinceNow >= -2 {
        detected = true
      }
    } catch let error as NSError where error.domain == NSCocoaErrorDomain && error.code == NSFileReadNoSuchFileError {

    } catch {
      print("Error occurred during processing launch time archive: \(error.localizedDescription)")
      return detected
    }
    do {
      let encoder = JSONEncoder()
      encoder.dateEncodingStrategy = .millisecondsSince1970
      let record = try encoder.encode(Date.now)
      try record.write(to: logFile)
    } catch {
      print("Error occurred during saving launch time to archive: \(error.localizedDescription)")
    }
    return detected
  }

  // add an awakeFromNib item so that we can set the action method.  Note that
  // any menuItems without an action will be disabled when displayed in the Text
  // Input Menu.
  func addObservers() {
    let center = NSWorkspace.shared.notificationCenter
    center.addObserver(forName: NSWorkspace.willPowerOffNotification, object: nil, queue: nil, using: workspaceWillPowerOff)

    let notifCenter = DistributedNotificationCenter.default()
    notifCenter.addObserver(forName: SquirrelApp.reloadNotification, object: nil, queue: nil, using: rimeNeedsReload)
    notifCenter.addObserver(forName: SquirrelApp.syncNotification, object: nil, queue: nil, using: rimeNeedsSync)
  }

  func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
    print("\(SquirrelApp.appName) is quitting.")
    rimeAPI.cleanup_all_sessions()
    return .terminateNow
  }

}

private func notificationHandler(contextObject: UnsafeMutableRawPointer?, sessionId: RimeSessionId, messageTypeC: UnsafePointer<CChar>?, messageValueC: UnsafePointer<CChar>?) {
  let delegate: SquirrelApplicationDelegate = Unmanaged<SquirrelApplicationDelegate>.fromOpaque(contextObject!).takeUnretainedValue()

  let messageType = messageTypeC.map { String(cString: $0) }
  let messageValue = messageValueC.map { String(cString: $0) }
  if messageType == "deploy" {
    switch messageValue {
    case "start":
      SquirrelApplicationDelegate.showMessage(msgText: NSLocalizedString("deploy_start", comment: ""))
    case "success":
      let successMessage = SquirrelApp.isUpstreamIdentity
        ? NSLocalizedString("deploy_success", comment: "")
        : NSLocalizedString("input_method_ready", comment: "")
      SquirrelApplicationDelegate.showMessage(msgText: successMessage)
    case "failure":
      SquirrelApplicationDelegate.showMessage(msgText: NSLocalizedString("deploy_failure", comment: ""))
    default:
      break
    }
    return
  }
  // off
  if !delegate.enableNotifications {
    return
  }

  if messageType == "schema", let messageValue = messageValue, let schemaName = try? /^[^\/]*\/(.*)$/.firstMatch(in: messageValue)?.output.1 {
    delegate.showStatusMessage(msgTextLong: String(schemaName), msgTextShort: String(schemaName))
    return
  } else if messageType == "option" {
    let state = messageValue?.first != "!"
    let optionName = if state {
      messageValue
    } else {
      String(messageValue![messageValue!.index(after: messageValue!.startIndex)...])
    }
    if let optionName = optionName {
      optionName.withCString { name in
        let stateLabelLong = delegate.rimeAPI.get_state_label_abbreviated(sessionId, name, state, false)
        let stateLabelShort = delegate.rimeAPI.get_state_label_abbreviated(sessionId, name, state, true)
        let longLabel = stateLabelLong.str.map { String(cString: $0) }
        let shortLabel = stateLabelShort.str.map { String(cString: $0) }
        let inputMode = SquirrelApp.isUpstreamIdentity ? nil : SquirrelPanel.InputMode(option: optionName, enabled: state)
        delegate.showStatusMessage(msgTextLong: longLabel, msgTextShort: shortLabel, inputMode: inputMode)
      }
    }
  }
}

private extension SquirrelApplicationDelegate {
  func showStatusMessage(msgTextLong: String?, msgTextShort: String?, inputMode: SquirrelPanel.InputMode? = nil) {
    if !(msgTextLong ?? "").isEmpty || !(msgTextShort ?? "").isEmpty {
      panel?.updateStatus(long: msgTextLong ?? "", short: msgTextShort ?? "", inputMode: inputMode)
    }
  }

  func shutdownRime() {
    config?.close()
    rimeAPI.finalize()
  }

  func workspaceWillPowerOff(_: Notification) {
    print("Finalizing before logging out.")
    self.shutdownRime()
  }

  func rimeNeedsReload(_: Notification) {
    print("Reloading rime on demand.")
    self.deploy()
  }

  func rimeNeedsSync(_: Notification) {
    print("Sync rime on demand.")
    self.syncUserData()
  }

  func createDirIfNotExist(path: URL) {
    let fileManager = FileManager.default
    if !fileManager.fileExists(atPath: path.path()) {
      do {
        try fileManager.createDirectory(at: path, withIntermediateDirectories: true)
      } catch {
        print("Error creating user data directory: \(path.path())")
      }
    }
  }
}

extension NSApplication {
  var squirrelAppDelegate: SquirrelApplicationDelegate {
    self.delegate as! SquirrelApplicationDelegate
  }
}
