import AppKit
import Foundation
import Security

protocol RimeFlowStateStore: AnyObject {
  func loadStateJSON() -> String?
  func saveStateJSON(_ json: String) throws
  func clearState() throws
}

final class RimeFlowKeychainStore: RimeFlowStateStore {
  static let defaultService = "io.github.tianwening.rimeflow.sync"
  static let defaultAccount = "client-state-v1"

  private let service: String
  private let account: String

  init(service: String = defaultService, account: String = defaultAccount) {
    self.service = service
    self.account = account
  }

  func loadStateJSON() -> String? {
    let query: [CFString: Any] = [
      kSecClass: kSecClassGenericPassword,
      kSecAttrService: service,
      kSecAttrAccount: account,
      kSecReturnData: true,
      kSecMatchLimit: kSecMatchLimitOne
    ]
    var result: AnyObject?
    let status = SecItemCopyMatching(query as CFDictionary, &result)
    guard status == errSecSuccess, let data = result as? Data else {
      return nil
    }
    return String(data: data, encoding: .utf8)
  }

  func saveStateJSON(_ json: String) throws {
    guard let data = json.data(using: .utf8) else {
      throw RimeFlowSyncError.invalidUTF8
    }
    let query: [CFString: Any] = [
      kSecClass: kSecClassGenericPassword,
      kSecAttrService: service,
      kSecAttrAccount: account
    ]
    let attributes: [CFString: Any] = [
      kSecValueData: data,
      kSecAttrAccessible: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
    ]
    let updateStatus = SecItemUpdate(query as CFDictionary, attributes as CFDictionary)
    if updateStatus == errSecSuccess {
      return
    }
    if updateStatus == errSecItemNotFound {
      var addQuery = query
      addQuery[kSecValueData] = data
      addQuery[kSecAttrAccessible] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
      let addStatus = SecItemAdd(addQuery as CFDictionary, nil)
      if addStatus != errSecSuccess {
        throw RimeFlowSyncError.coreError("keychain_save_\(addStatus)")
      }
      return
    }
    throw RimeFlowSyncError.coreError("keychain_update_\(updateStatus)")
  }

  func clearState() throws {
    let query: [CFString: Any] = [
      kSecClass: kSecClassGenericPassword,
      kSecAttrService: service,
      kSecAttrAccount: account
    ]
    let status = SecItemDelete(query as CFDictionary)
    if status != errSecSuccess && status != errSecItemNotFound {
      throw RimeFlowSyncError.coreError("keychain_delete_\(status)")
    }
  }
}

final class RimeFlowMemoryStateStore: RimeFlowStateStore {
  private let lock = NSLock()
  private var storedJSON: String?

  init(initialStateJSON: String? = nil) {
    self.storedJSON = initialStateJSON
  }

  func loadStateJSON() -> String? {
    lock.lock()
    defer { lock.unlock() }
    return storedJSON
  }

  func saveStateJSON(_ json: String) throws {
    lock.lock()
    defer { lock.unlock() }
    storedJSON = json
  }

  func clearState() throws {
    lock.lock()
    defer { lock.unlock() }
    storedJSON = nil
  }
}

protocol RimeFlowClipboardBridge: AnyObject {
  func currentChangeCount() -> Int
  func readString() -> String?
  @discardableResult
  func writeString(_ text: String) -> Int
  func frontmostBundleIdentifier() -> String?
}

final class NSPasteboardClipboardBridge: RimeFlowClipboardBridge {
  func currentChangeCount() -> Int {
    NSPasteboard.general.changeCount
  }

  func readString() -> String? {
    NSPasteboard.general.string(forType: .string)
  }

  @discardableResult
  func writeString(_ text: String) -> Int {
    let pasteboard = NSPasteboard.general
    pasteboard.clearContents()
    pasteboard.setString(text, forType: .string)
    return pasteboard.changeCount
  }

  func frontmostBundleIdentifier() -> String? {
    NSWorkspace.shared.frontmostApplication?.bundleIdentifier
  }
}
