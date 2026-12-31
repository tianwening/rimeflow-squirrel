import AppKit
import CoreImage
import Foundation

final class RimeFlowSyncMenuController: NSObject {
  static let shared = RimeFlowSyncMenuController()

  private var pairingWindowController: RimeFlowPairingWindowController?

  func presentAddDeviceWindow() {
    openAddDeviceWindow()
  }

  func presentJoinWithURIDialog() {
    openJoinWithURIDialog()
  }

  func buildSyncMenuItem() -> NSMenuItem {
    let snapshot = RimeFlowSyncManager.shared.snapshot()
    let submenu = NSMenu(title: "RimeFlow 同步")
    submenu.autoenablesItems = false

    let statusItem = NSMenuItem(title: "状态：\(snapshot.statusSummary)", action: nil, keyEquivalent: "")
    statusItem.isEnabled = false
    submenu.addItem(statusItem)

    if let errorText = snapshot.lastError, !errorText.isEmpty {
      let errorItem = NSMenuItem(title: "最近提示：\(Self.truncate(errorText, limit: 48))", action: nil, keyEquivalent: "")
      errorItem.isEnabled = false
      submenu.addItem(errorItem)
    }

    submenu.addItem(NSMenuItem.separator())

    let addDeviceItem = NSMenuItem(title: "添加设备（二维码 / 核对公钥）…", action: #selector(openAddDeviceWindow), keyEquivalent: "")
    addDeviceItem.target = self
    addDeviceItem.isEnabled = snapshot.isCoreAvailable
    submenu.addItem(addDeviceItem)

    let joinDeviceItem = NSMenuItem(title: "通过配对链接加入…", action: #selector(openJoinWithURIDialog), keyEquivalent: "")
    joinDeviceItem.target = self
    joinDeviceItem.isEnabled = snapshot.isCoreAvailable
    submenu.addItem(joinDeviceItem)

    submenu.addItem(NSMenuItem.separator())

    let devicesMenuItem = NSMenuItem(title: "设备列表与撤销", action: nil, keyEquivalent: "")
    devicesMenuItem.submenu = buildDevicesSubmenu(snapshot: snapshot)
    submenu.addItem(devicesMenuItem)

    let historyMenuItem = NSMenuItem(title: "剪贴板历史", action: nil, keyEquivalent: "")
    historyMenuItem.submenu = buildHistorySubmenu(snapshot: snapshot)
    submenu.addItem(historyMenuItem)

    submenu.addItem(NSMenuItem.separator())

    let autoWriteItem = NSMenuItem(title: "自动写入剪贴板", action: #selector(toggleAutoWrite), keyEquivalent: "")
    autoWriteItem.target = self
    autoWriteItem.state = (snapshot.status?.autoWrite == true) ? .on : .off
    autoWriteItem.isEnabled = snapshot.isCoreAvailable
    submenu.addItem(autoWriteItem)

    let syncClipboardItem = NSMenuItem(title: "启用剪贴板同步", action: #selector(toggleSyncClipboard), keyEquivalent: "")
    syncClipboardItem.target = self
    syncClipboardItem.state = (snapshot.status?.syncClipboard ?? true) ? .on : .off
    syncClipboardItem.isEnabled = snapshot.isCoreAvailable
    submenu.addItem(syncClipboardItem)

    let reconnectItem = NSMenuItem(title: "立即重连同步", action: #selector(reconnectSync), keyEquivalent: "")
    reconnectItem.target = self
    reconnectItem.isEnabled = snapshot.isCoreAvailable && snapshot.isConfigured
    submenu.addItem(reconnectItem)

    let resetItem = NSMenuItem(title: "重置本地配对状态…", action: #selector(confirmResetPairing), keyEquivalent: "")
    resetItem.target = self
    resetItem.isEnabled = snapshot.isCoreAvailable && snapshot.isConfigured
    submenu.addItem(resetItem)

    let rootItem = NSMenuItem(title: "RimeFlow 同步", action: nil, keyEquivalent: "")
    rootItem.submenu = submenu
    return rootItem
  }

  private func buildDevicesSubmenu(snapshot: RimeFlowSyncSnapshot) -> NSMenu {
    let menu = NSMenu(title: "设备列表与撤销")
    menu.autoenablesItems = false

    if !snapshot.isConfigured {
      let emptyItem = NSMenuItem(title: "尚未加入设备组", action: nil, keyEquivalent: "")
      emptyItem.isEnabled = false
      menu.addItem(emptyItem)
      return menu
    }

    let selfDeviceID = snapshot.status?.deviceID
    if snapshot.peers.isEmpty {
      let noneItem = NSMenuItem(title: "暂无设备记录", action: nil, keyEquivalent: "")
      noneItem.isEnabled = false
      menu.addItem(noneItem)
    } else {
      for peer in snapshot.peers {
        let isSelf = (peer.deviceID == selfDeviceID)
        let name = peer.displayName.isEmpty ? peer.deviceID : peer.displayName
        let suffix = isSelf ? "（本机）" : (peer.status == "active" ? "（点击撤销）" : "（已撤销）")
        let title = "\(name) [\(peer.platform)] \(suffix)"
        let item = NSMenuItem(title: title, action: isSelf || peer.status != "active" ? nil : #selector(revokePeerAction(_:)), keyEquivalent: "")
        item.target = self
        item.representedObject = peer
        item.isEnabled = !isSelf && peer.status == "active"
        menu.addItem(item)
      }
    }

    menu.addItem(NSMenuItem.separator())
    let refreshItem = NSMenuItem(title: "刷新设备列表", action: #selector(refreshDevicesAction), keyEquivalent: "")
    refreshItem.target = self
    refreshItem.isEnabled = snapshot.isCoreAvailable
    menu.addItem(refreshItem)
    return menu
  }

  private func buildHistorySubmenu(snapshot: RimeFlowSyncSnapshot) -> NSMenu {
    let menu = NSMenu(title: "剪贴板历史")
    menu.autoenablesItems = false

    if snapshot.history.isEmpty {
      let emptyItem = NSMenuItem(title: "暂无远端剪贴板记录", action: nil, keyEquivalent: "")
      emptyItem.isEnabled = false
      menu.addItem(emptyItem)
      return menu
    }

    for entry in snapshot.history.prefix(15) {
      let preview = Self.truncate(entry.text.replacingOccurrences(of: "\n", with: " "), limit: 40)
      let title = "[\(entry.senderDisplayName)] \(preview)"
      let item = NSMenuItem(title: title, action: #selector(copyHistoryAction(_:)), keyEquivalent: "")
      item.target = self
      item.representedObject = entry
      menu.addItem(item)
    }
    return menu
  }

  @objc private func openAddDeviceWindow() {
    let controller = pairingWindowController ?? RimeFlowPairingWindowController()
    pairingWindowController = controller
    controller.presentOnBuiltInScreen()
  }

  @objc private func openJoinWithURIDialog() {
    NSApp.activate(ignoringOtherApps: true)
    let alert = NSAlert()
    alert.messageText = "通过配对链接加入设备组"
    alert.informativeText = "请粘贴群主设备生成的 rimeflow://pair?... 配对链接。"
    alert.addButton(withTitle: "提交加入")
    alert.addButton(withTitle: "取消")

    let inputField = NSTextField(frame: NSRect(x: 0, y: 0, width: 380, height: 24))
    inputField.placeholderString = "rimeflow://pair?..."
    alert.accessoryView = inputField

    guard alert.runModal() == .alertFirstButtonReturn else { return }
    let rawURI = inputField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !rawURI.isEmpty else { return }

    RimeFlowSyncManager.shared.submitJoinInvite(inviteURI: rawURI) { [weak self] result in
      switch result {
      case .success(let payload):
        self?.showJoinPendingAlert(attempt: payload.attempt, ownPublicKey: payload.ownPublicKey)
      case .failure(let error):
        self?.showInfoAlert(title: "加入请求失败", message: error.localizedDescription)
      }
    }
  }

  private func showJoinPendingAlert(attempt: RimeFlowJoinAttempt, ownPublicKey: String) {
    let alert = NSAlert()
    alert.messageText = "请在群主设备核对公钥并批准"
    alert.informativeText = "本机 Ed25519 公钥：\n\(ownPublicKey)\n\n在群主设备确认批准后，点击「检查结果」。"
    alert.addButton(withTitle: "检查结果")
    alert.addButton(withTitle: "稍后")

    guard alert.runModal() == .alertFirstButtonReturn else { return }
    RimeFlowSyncManager.shared.pollJoinStatus(attempt: attempt) { [weak self] result in
      switch result {
      case .success(let outcome):
        switch outcome {
        case .confirmed:
          self?.showInfoAlert(title: "配对成功", message: "已加入设备组并开始同步。")
        case .pending:
          self?.showJoinPendingAlert(attempt: attempt, ownPublicKey: ownPublicKey)
        case .rejected:
          self?.showInfoAlert(title: "配对已拒绝", message: "群主拒绝了本次加入请求。")
        case .expired:
          self?.showInfoAlert(title: "配对已过期", message: "邀请或请求已过期，请重新配对。")
        }
      case .failure(let error):
        self?.showInfoAlert(title: "查询配对状态失败", message: error.localizedDescription)
      }
    }
  }

  @objc private func revokePeerAction(_ sender: NSMenuItem) {
    guard let peer = sender.representedObject as? RimeFlowPeerDevice else { return }
    NSApp.activate(ignoringOtherApps: true)
    let alert = NSAlert()
    alert.messageText = "撤销设备「\(peer.displayName.isEmpty ? peer.deviceID : peer.displayName)」？"
    alert.informativeText = "撤销后该设备将立即断开连接，无法再接收剪贴板同步消息。"
    alert.alertStyle = .warning
    alert.addButton(withTitle: "撤销设备")
    alert.addButton(withTitle: "取消")
    guard alert.runModal() == .alertFirstButtonReturn else { return }

    RimeFlowSyncManager.shared.revokeDevice(deviceID: peer.deviceID) { [weak self] result in
      if case .failure(let error) = result {
        self?.showInfoAlert(title: "撤销设备失败", message: error.localizedDescription)
      }
    }
  }

  @objc private func refreshDevicesAction() {
    RimeFlowSyncManager.shared.refreshDevices()
  }

  @objc private func copyHistoryAction(_ sender: NSMenuItem) {
    guard let entry = sender.representedObject as? RimeFlowClipboardHistoryItem else { return }
    RimeFlowSyncManager.shared.copyHistoryItem(entry)
  }

  @objc private func toggleAutoWrite() {
    let current = RimeFlowSyncManager.shared.snapshot().status?.autoWrite ?? false
    RimeFlowSyncManager.shared.setOptions(autoWrite: !current)
  }

  @objc private func toggleSyncClipboard() {
    let current = RimeFlowSyncManager.shared.snapshot().status?.syncClipboard ?? true
    RimeFlowSyncManager.shared.setOptions(syncClipboard: !current)
  }

  @objc private func reconnectSync() {
    RimeFlowSyncManager.shared.reconnectNow()
  }

  @objc private func confirmResetPairing() {
    NSApp.activate(ignoringOtherApps: true)
    let alert = NSAlert()
    alert.messageText = "重置本地 RimeFlow 配对状态？"
    alert.informativeText = "将清除钥匙串中保存的本机同步身份与令牌，不会修改您的 Rime 词库和配置。"
    alert.alertStyle = .warning
    alert.addButton(withTitle: "重置")
    alert.addButton(withTitle: "取消")
    guard alert.runModal() == .alertFirstButtonReturn else { return }
    RimeFlowSyncManager.shared.resetLocalPairingState()
  }

  private func showInfoAlert(title: String, message: String) {
    NSApp.activate(ignoringOtherApps: true)
    let alert = NSAlert()
    alert.messageText = title
    alert.informativeText = message
    alert.addButton(withTitle: "好")
    alert.runModal()
  }

  private static func truncate(_ text: String, limit: Int) -> String {
    if text.count <= limit {
      return text
    }
    return String(text.prefix(limit)) + "…"
  }
}

final class RimeFlowPairingWindowController: NSWindowController, NSWindowDelegate {
  private let serverField = NSTextField(frame: .zero)
  private let createButton = NSButton(title: "生成配对二维码", target: nil, action: nil)
  private let copyURIButton = NSButton(title: "复制配对链接", target: nil, action: nil)
  private let statusLabel = NSTextField(wrappingLabelWithString: "请输入同步服务器地址并生成一次性配对二维码。")
  private let qrImageView = NSImageView(frame: .zero)

  private var pollTimer: Timer?
  private var activeInvite: RimeFlowInviteBundle?
  private var activeURI: String = ""
  private var declinedRequestIDs: Set<String> = []
  private var isReviewingRequest = false

  init() {
    let panel = NSPanel(
      contentRect: NSRect(x: 0, y: 0, width: 420, height: 470),
      styleMask: [.titled, .closable, .utilityWindow],
      backing: .buffered,
      defer: false
    )
    panel.title = "RimeFlow · 添加设备"
    panel.isReleasedWhenClosed = false
    super.init(window: panel)
    panel.delegate = self
    setupViews(in: panel)
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) {
    fatalError("init(coder:) has not been implemented")
  }

  func presentOnBuiltInScreen() {
    let snapshot = RimeFlowSyncManager.shared.snapshot()
    if serverField.stringValue.isEmpty, let existingServer = snapshot.status?.serverURL, !existingServer.isEmpty {
      serverField.stringValue = existingServer
    }
    if let window, let targetScreen = Self.preferredBuiltInScreen() {
      let frame = targetScreen.visibleFrame
      let originX = frame.midX - window.frame.width / 2
      let originY = frame.midY - window.frame.height / 2
      window.setFrameOrigin(NSPoint(x: originX, y: originY))
    }
    NSApp.activate(ignoringOtherApps: true)
    showWindow(nil)
    window?.makeKeyAndOrderFront(nil)
  }

  func windowWillClose(_ notification: Notification) {
    stopPolling()
  }

  private func setupViews(in panel: NSPanel) {
    let content = NSView(frame: panel.contentRect(forFrameRect: panel.frame))
    panel.contentView = content

    let titleLabel = NSTextField(labelWithString: "同步服务器地址（HTTPS）：")
    titleLabel.frame = NSRect(x: 20, y: 430, width: 380, height: 20)
    content.addSubview(titleLabel)

    serverField.frame = NSRect(x: 20, y: 398, width: 380, height: 24)
    serverField.placeholderString = "https://sync.example.com"
    content.addSubview(serverField)

    createButton.frame = NSRect(x: 20, y: 356, width: 170, height: 30)
    createButton.bezelStyle = .rounded
    createButton.target = self
    createButton.action = #selector(createInviteClicked)
    content.addSubview(createButton)

    copyURIButton.frame = NSRect(x: 205, y: 356, width: 140, height: 30)
    copyURIButton.bezelStyle = .rounded
    copyURIButton.target = self
    copyURIButton.action = #selector(copyURIClicked)
    copyURIButton.isEnabled = false
    content.addSubview(copyURIButton)

    statusLabel.frame = NSRect(x: 20, y: 302, width: 380, height: 46)
    content.addSubview(statusLabel)

    qrImageView.frame = NSRect(x: 85, y: 24, width: 250, height: 250)
    qrImageView.imageScaling = .scaleProportionallyUpOrDown
    content.addSubview(qrImageView)
  }

  @objc private func createInviteClicked() {
    let serverURL = serverField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !serverURL.isEmpty else {
      statusLabel.stringValue = "请先输入同步服务器地址。"
      return
    }
    stopPolling()
    createButton.isEnabled = false
    copyURIButton.isEnabled = false
    statusLabel.stringValue = "正在创建一次性配对邀请…"

    RimeFlowSyncManager.shared.registerIfNeededAndCreateInvite(serverURL: serverURL) { [weak self] result in
      guard let self else { return }
      self.createButton.isEnabled = true
      switch result {
      case .success(let bundle):
        self.activeInvite = bundle.invite
        self.activeURI = bundle.uri
        self.declinedRequestIDs.removeAll()
        self.qrImageView.image = Self.renderQRCode(from: bundle.uri, size: 250)
        self.copyURIButton.isEnabled = true
        self.statusLabel.stringValue = "请用新设备扫描二维码或粘贴配对链接，随后在此核对公钥批准（有效期 10 分钟）。"
        self.startPolling(invite: bundle.invite)
      case .failure(let error):
        self.qrImageView.image = nil
        self.statusLabel.stringValue = error.localizedDescription
      }
    }
  }

  @objc private func copyURIClicked() {
    guard !activeURI.isEmpty else { return }
    RimeFlowSyncManager.shared.copySensitiveLocalString(activeURI)
    statusLabel.stringValue = "已复制一次性配对链接到剪贴板，请勿公开分享。"
  }

  private func startPolling(invite: RimeFlowInviteBundle) {
    stopPolling()
    pollTimer = Timer.scheduledTimer(withTimeInterval: 1.5, repeats: true) { [weak self] _ in
      self?.pollOnce(invite: invite)
    }
  }

  private func stopPolling() {
    pollTimer?.invalidate()
    pollTimer = nil
  }

  private func pollOnce(invite: RimeFlowInviteBundle) {
    guard !isReviewingRequest else { return }
    let nowMs = Int64(Date().timeIntervalSince1970 * 1000.0)
    if nowMs >= invite.expiresAtUnixMs {
      stopPolling()
      statusLabel.stringValue = "当前邀请已过期，请重新生成配对二维码。"
      qrImageView.image = nil
      copyURIButton.isEnabled = false
      return
    }

    RimeFlowSyncManager.shared.listPairingRequests(inviteID: invite.inviteID) { [weak self] result in
      guard let self, !self.isReviewingRequest else { return }
      guard case .success(let rows) = result else { return }
      let currentMs = Int64(Date().timeIntervalSince1970 * 1000.0)
      guard let pending = rows.first(where: { !self.declinedRequestIDs.contains($0.requestID) && $0.expiresAt > currentMs }) else {
        return
      }
      self.reviewPairingRequest(invite: invite, request: pending)
    }
  }

  private func reviewPairingRequest(invite: RimeFlowInviteBundle, request: RimeFlowPairingRequest) {
    isReviewingRequest = true
    NSApp.activate(ignoringOtherApps: true)
    let alert = NSAlert()
    alert.messageText = "允许新设备加入设备组？"
    let publicKey = request.joinerPublicKey ?? "（无法解析公钥）"
    alert.informativeText = "设备名称：\(request.displayName)\n平台：\(request.platform)\n\n请核对新设备上显示的完整 Ed25519 公钥：\n\(publicKey)\n\n确认两端完全一致后再批准。"
    alert.addButton(withTitle: "批准加入")
    alert.addButton(withTitle: "拒绝")

    let response = alert.runModal()
    isReviewingRequest = false
    guard response == .alertFirstButtonReturn else {
      declinedRequestIDs.insert(request.requestID)
      return
    }

    stopPolling()
    statusLabel.stringValue = "正在签发成员证书并批准加入…"
    RimeFlowSyncManager.shared.confirmPairingRequest(inviteID: invite.inviteID, request: request) { [weak self] result in
      guard let self else { return }
      switch result {
      case .success(let peers):
        self.qrImageView.image = nil
        self.copyURIButton.isEnabled = false
        self.statusLabel.stringValue = "已批准设备加入（当前共 \(peers.count) 台设备）。"
      case .failure(let error):
        self.statusLabel.stringValue = "批准失败：\(error.localizedDescription)"
      }
    }
  }

  private static func renderQRCode(from text: String, size: CGFloat) -> NSImage? {
    guard let data = text.data(using: .utf8),
          let filter = CIFilter(name: "CIQRCodeGenerator") else {
      return nil
    }
    filter.setValue(data, forKey: "inputMessage")
    filter.setValue("M", forKey: "inputCorrectionLevel")
    guard let outputImage = filter.outputImage else { return nil }
    let extent = outputImage.extent.integral
    guard extent.width > 0, extent.height > 0 else { return nil }
    let scale = max(1, floor(size / max(extent.width, extent.height)))
    let scaled = outputImage.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
    let rep = NSCIImageRep(ciImage: scaled)
    let nsImage = NSImage(size: rep.size)
    nsImage.addRepresentation(rep)
    return nsImage
  }

  private static func preferredBuiltInScreen() -> NSScreen? {
    for screen in NSScreen.screens {
      if let screenNumber = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID,
         CGDisplayIsBuiltin(screenNumber) != 0 {
        return screen
      }
    }
    return NSScreen.main
  }
}
