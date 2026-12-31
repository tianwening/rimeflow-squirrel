//
//  Main.swift
//  Squirrel
//
//  Created by Leo Liu on 5/10/24.
//

import Foundation
import InputMethodKit
import Darwin

@main
struct SquirrelApp {
  static let isUpstreamIdentity = Bundle.main.bundleIdentifier == "im.rime.inputmethod.Squirrel"
  static let appName = Bundle.main.bundleURL.deletingPathExtension().lastPathComponent
  static let localizationKey = isUpstreamIdentity ? "Squirrel" : "RimeFlow"
  static let reloadNotification = Notification.Name("\(appName)ReloadNotification")
  static let syncNotification = Notification.Name("\(appName)SyncNotification")
  static let supportsSelfUpdates = true
  static let rimeAppName = isUpstreamIdentity ? "rime.squirrel" : "rime.rimeflow"
  static let rimeBuilderAppName = isUpstreamIdentity ? "rime.squirrel-builder" : "rime.rimeflow-builder"
  static let distributionCodeName = isUpstreamIdentity ? "Squirrel" : "RimeFlow"
  static let distributionName = isUpstreamIdentity ? "鼠鬚管" : "行云笺"
  static let userDirectoryName = isUpstreamIdentity ? "Rime" : "RimeFlow"
  static let logDirectoryName = isUpstreamIdentity ? "rime.squirrel" : "rimeflow"

  static let userDir = if let pwuid = getpwuid(getuid()) {
    URL(fileURLWithFileSystemRepresentation: pwuid.pointee.pw_dir, isDirectory: true, relativeTo: nil).appending(components: "Library", userDirectoryName)
  } else {
    try! FileManager.default.url(for: .libraryDirectory, in: .userDomainMask, appropriateFor: nil, create: false).appendingPathComponent(userDirectoryName, isDirectory: true)
  }
  static let appDir = "/Library/Input Methods/\(appName).app".withCString { dir in
    URL(fileURLWithFileSystemRepresentation: dir, isDirectory: false, relativeTo: nil)
  }
  static let logDir = FileManager.default.temporaryDirectory.appending(component: logDirectoryName, directoryHint: .isDirectory)

  // swiftlint:disable:next cyclomatic_complexity
  static func main() {
    let rimeAPI: RimeApi_stdbool = rime_get_api_stdbool().pointee

    let handled = autoreleasepool {
      let installer = SquirrelInstaller()
      let args = CommandLine.arguments
      if args.count > 1 {
        switch args[1] {
        case "--quit":
          let bundleId = Bundle.main.bundleIdentifier!
          let runningSquirrels = NSRunningApplication.runningApplications(withBundleIdentifier: bundleId)
          runningSquirrels.forEach { $0.terminate() }
          return true
        case "--reload":
          DistributedNotificationCenter.default().postNotificationName(SquirrelApp.reloadNotification, object: nil)
          return true
        case "--register-input-source", "--install":
          exit(installer.register() ? EXIT_SUCCESS : EXIT_FAILURE)
        case "--is-input-source-enabled":
          exit(installer.enabledModes().contains(.primary) ? EXIT_SUCCESS : EXIT_FAILURE)
        case "--enable-input-source":
          if args.count > 2 {
            let modes = args[2...].map { SquirrelInstaller.InputMode(argument: $0) }.compactMap { $0 }
            if !modes.isEmpty {
              exit(installer.enable(modes: modes) ? EXIT_SUCCESS : EXIT_FAILURE)
            }
          }
          exit(installer.enable() ? EXIT_SUCCESS : EXIT_FAILURE)
        case "--disable-input-source":
          if args.count > 2 {
            let modes = args[2...].map { SquirrelInstaller.InputMode(argument: $0) }.compactMap { $0 }
            if !modes.isEmpty {
              exit(installer.disable(modes: modes) ? EXIT_SUCCESS : EXIT_FAILURE)
            }
          }
          exit(installer.disable() ? EXIT_SUCCESS : EXIT_FAILURE)
        case "--select-input-source":
          if args.count > 2, let mode = SquirrelInstaller.InputMode(argument: args[2]) {
            exit(installer.select(mode: mode) ? EXIT_SUCCESS : EXIT_FAILURE)
          } else {
            exit(installer.select() ? EXIT_SUCCESS : EXIT_FAILURE)
          }
        case "--build":
          // Notification
          SquirrelApplicationDelegate.showMessage(msgText: NSLocalizedString("deploy_update", comment: ""))
          // Build all schemas in current directory
          var builderTraits = RimeTraits.rimeStructInit()
          builderTraits.setCString(SquirrelApp.rimeBuilderAppName, to: \.app_name)
          rimeAPI.setup(&builderTraits)
          rimeAPI.deployer_initialize(nil)
          _ = rimeAPI.deploy()
          return true
        case "--sync":
          DistributedNotificationCenter.default().postNotificationName(SquirrelApp.syncNotification, object: nil)
          return true
        case "--help":
          print(helpDoc)
          return true
        default:
          break
        }
      }
      return false
    }
    if handled {
      return
    }

    autoreleasepool {
      // find the bundle identifier and then initialize the input method server
      let main = Bundle.main
      let connectionName = main.object(forInfoDictionaryKey: "InputMethodConnectionName") as! String
      _ = IMKServer(name: connectionName, bundleIdentifier: main.bundleIdentifier!)
      // load the bundle explicitly because in this case the input method is a
      // background only application
      let app = NSApplication.shared
      let delegate = SquirrelApplicationDelegate()
      app.delegate = delegate
      app.setActivationPolicy(.accessory)

      // opencc will be configured with relative dictionary paths
      FileManager.default.changeCurrentDirectoryPath(main.sharedSupportPath!)

      if InputMethodLaunchGuard.detectsRapidRelaunch(isUpstreamIdentity: SquirrelApp.isUpstreamIdentity) {
        print("Problematic launch detected!")
        let args = ["Problematic launch detected! \(SquirrelApp.appName) may be suffering a crash due to improper configuration. Revert previous modifications to see if the problem recurs."]
        let task = Process()
        task.executableURL = "/usr/bin/say".withCString { dir in
          URL(fileURLWithFileSystemRepresentation: dir, isDirectory: false, relativeTo: nil)
        }
        task.arguments = args
        try? task.run()
      } else {
        NSApp.squirrelAppDelegate.setupRime()
        NSApp.squirrelAppDelegate.startRime(fullCheck: false)
        NSApp.squirrelAppDelegate.loadSettings()
        if !SquirrelApp.isUpstreamIdentity {
          RimeFlowSyncManager.shared.startIfConfigured()
        }
        if ProcessInfo.processInfo.environment["RIMEFLOW_INTERNAL_UI_TEST"] == "1" {
          let rawRoute = ProcessInfo.processInfo.environment[
            "RIMEFLOW_INTERNAL_SETTINGS_ROUTE"
          ] ?? "appearance"
          let route: RimeFlowSettingsRoute
          switch rawRoute {
          case "rules":
            route = .rules
          case "dictionaries":
            route = .dictionaries
          case "clipboard":
            route = .clipboardHistory
          case "devices":
            route = .devices
          default:
            route = .appearance
          }
          DispatchQueue.main.async {
            RimeFlowSettingsWindowController.shared.present(route: route)
          }
        }
        print("\(SquirrelApp.appName) reporting!")
      }

      // finally run everything
      app.run()
      print("\(SquirrelApp.appName) is quitting...")
      rimeAPI.finalize()
    }
    return
  }

  static var helpDoc: String {
    """
Supported arguments:
Perform actions:
  --quit                     quit all \(appName) process
  --reload                   deploy
  --sync                     sync user data
  --build                    build all schemas in current directory
Install \(appName):
  --install, --register-input-source    register input source
  --is-input-source-enabled             exit 0 when primary source is enabled
  --enable-input-source [source id...]  input source list optional
  --disable-input-source [source id...] input source list optional
  --select-input-source [source id]     input source optional
"""
  }
}
