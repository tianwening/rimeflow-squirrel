//
//  InputSource.swift
//  Squirrel
//
//  Created by Leo Liu on 5/10/24.
//

import Foundation
import InputMethodKit

final class SquirrelInstaller {
  enum InputMode: String, CaseIterable {
    static let primary = Self.hans
    static var sourcePrefix: String {
      Bundle.main.bundleIdentifier ?? "im.rime.inputmethod.Squirrel"
    }

    case hans = "Hans"
    case hant = "Hant"

    var identifier: String {
      "\(Self.sourcePrefix).\(rawValue)"
    }

    init?(argument: String) {
      if let mode = Self(rawValue: argument) {
        self = mode
        return
      }
      let prefix = "\(Self.sourcePrefix)."
      guard argument.hasPrefix(prefix), let mode = Self(rawValue: String(argument.dropFirst(prefix.count))) else {
        return nil
      }
      self = mode
    }
  }
  private func inputSources() -> [String: TISInputSource] {
    var inputSources = [String: TISInputSource]()
    let sourceList = TISCreateInputSourceList(nil, true).takeRetainedValue() as! [TISInputSource]
    for inputSource in sourceList {
      let sourceIDRef = TISGetInputSourceProperty(inputSource, kTISPropertyInputSourceID)
      guard let sourceID = unsafeBitCast(sourceIDRef, to: CFString?.self) as String? else { continue }
      inputSources[sourceID] = inputSource
    }
    return inputSources
  }

  func enabledModes() -> [InputMode] {
    var enabledModes = Set<InputMode>()
    for (mode, inputSource) in getInputSource(modes: InputMode.allCases) {
      if let enabled = getBool(for: inputSource, key: kTISPropertyInputSourceIsEnabled), enabled {
        enabledModes.insert(mode)
      }
      if enabledModes.count == InputMode.allCases.count {
        break
      }
    }
    return Array(enabledModes)
  }

  func register() -> Bool {
    if getuid() != 0 {
      let enabledInputModes = enabledModes()
      if !enabledInputModes.isEmpty {
        print("User already registered \(SquirrelApp.appName) method(s): \(enabledInputModes.map { $0.identifier })")
        // Already registered.
        return true
      }
    }
    let error = TISRegisterInputSource(SquirrelApp.appDir as CFURL)
    print("Register \(error == noErr ? "succeeds" : "fails") for input source from \(SquirrelApp.appDir) (status: \(error))")
    return error == noErr
  }

  func enable(modes: [InputMode] = []) -> Bool {
    let enabledInputModes = enabledModes()
    if !enabledInputModes.isEmpty && modes.isEmpty {
      print("User already enabled \(SquirrelApp.appName) method(s): \(enabledInputModes.map { $0.identifier })")
      // keep user's manually enabled input modes.
      return true
    }
    let modesToEnable = modes.isEmpty ? [.primary] : modes
    let sources = getInputSource(modes: modesToEnable)
    var succeeded = true
    for mode in modesToEnable {
      guard let inputSource = sources[mode] else {
        print("Input source not registered yet: \(mode.identifier)")
        succeeded = false
        continue
      }
      if getBool(for: inputSource, key: kTISPropertyInputSourceIsEnabled) == true {
        print("Input source already enabled: \(mode.identifier)")
        continue
      }
      let error = TISEnableInputSource(inputSource)
      print("Enable \(error == noErr ? "succeeds" : "fails") for input source: \(mode.identifier)")
      succeeded = succeeded && error == noErr
    }
    return succeeded
  }

  func select(mode: InputMode? = nil) -> Bool {
    let modeToSelect = mode ?? .primary
    var sources = getInputSource(modes: [modeToSelect])
    guard let inputSource = sources[modeToSelect] else {
      print("Input source not registered yet: \(modeToSelect.identifier)")
      return false
    }
    if getBool(for: inputSource, key: kTISPropertyInputSourceIsEnabled) != true {
      guard enable(modes: [modeToSelect]) else { return false }
      sources = getInputSource(modes: [modeToSelect])
      guard let enabledSource = sources[modeToSelect] else { return false }
      return selectEnabledSource(enabledSource, mode: modeToSelect)
    }
    return selectEnabledSource(inputSource, mode: modeToSelect)
  }

  private func selectEnabledSource(_ inputSource: TISInputSource, mode: InputMode) -> Bool {
    if getBool(for: inputSource, key: kTISPropertyInputSourceIsSelected) == true {
      print("Input source already selected: \(mode.identifier)")
      return true
    }
    if getBool(for: inputSource, key: kTISPropertyInputSourceIsSelectCapable) != true {
      print("Input source is not selectable: \(mode.identifier)")
      return false
    }
    let error = TISSelectInputSource(inputSource)
    print("Selection \(error == noErr ? "succeeds" : "fails") for input source: \(mode.identifier)")
    return error == noErr
  }

  func disable(modes: [InputMode] = []) -> Bool {
    let modesToDisable = modes.isEmpty ? InputMode.allCases : modes
    let sources = getInputSource(modes: modesToDisable)
    var succeeded = true
    for mode in modesToDisable {
      guard let inputSource = sources[mode] else {
        print("Input source already unavailable: \(mode.identifier)")
        continue
      }
      if getBool(for: inputSource, key: kTISPropertyInputSourceIsEnabled) != true {
        print("Input source already disabled: \(mode.identifier)")
        continue
      }
      let error = TISDisableInputSource(inputSource)
      print("Disable \(error == noErr ? "succeeds" : "fails") for input source: \(mode.identifier)")
      succeeded = succeeded && error == noErr
    }
    return succeeded
  }

  private func getInputSource(modes: [InputMode]) -> [InputMode: TISInputSource] {
    var matchingSources = [InputMode: TISInputSource]()
    let inputSources = inputSources()
    for mode in modes {
      if let inputSource = inputSources[mode.identifier] {
        matchingSources[mode] = inputSource
      }
    }
    return matchingSources
  }

  private func getBool(for inputSource: TISInputSource, key: CFString!) -> Bool? {
    let enabledRef = TISGetInputSourceProperty(inputSource, key)
    guard let enabled = unsafeBitCast(enabledRef, to: CFBoolean?.self) else { return nil }
    return CFBooleanGetValue(enabled)
  }
}
