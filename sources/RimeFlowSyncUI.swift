import AppKit
import CoreImage
import Foundation

final class RimeFlowSyncMenuController: NSObject {
  static let shared = RimeFlowSyncMenuController()

  private var pairingWindowController: RimeFlowPairingWindowController?
  private var lanJoinWindowController: RimeFlowLanJoinWindowController?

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

    if snapshot.isConfigured {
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
      autoWriteItem.isEnabled = snapshot.isCoreAvailable && snapshot.status?.syncClipboard == true
      submenu.addItem(autoWriteItem)

      let syncClipboardItem = NSMenuItem(title: "启用剪贴板同步", action: #selector(toggleSyncClipboard), keyEquivalent: "")
      syncClipboardItem.target = self
      syncClipboardItem.state = (snapshot.status?.syncClipboard ?? false) ? .on : .off
      syncClipboardItem.isEnabled = snapshot.isCoreAvailable
      submenu.addItem(syncClipboardItem)

      let reconnectItem = NSMenuItem(title: "立即重连同步", action: #selector(reconnectSync), keyEquivalent: "")
      reconnectItem.target = self
      reconnectItem.isEnabled = snapshot.isCoreAvailable && snapshot.status?.syncClipboard == true
      submenu.addItem(reconnectItem)

      let resetItem = NSMenuItem(title: "重置本地配对状态…", action: #selector(confirmResetPairing), keyEquivalent: "")
      resetItem.target = self
      resetItem.isEnabled = snapshot.isCoreAvailable
      submenu.addItem(resetItem)
    }

    submenu.addItem(NSMenuItem.separator())
    let settingsItem = NSMenuItem(title: "同步设置…", action: #selector(openSyncSettings), keyEquivalent: "")
    settingsItem.target = self
    submenu.addItem(settingsItem)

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
    let relayConfigured = !(snapshot.status?.serverURL.isEmpty ?? true)
    if snapshot.peers.isEmpty {
      let noneItem = NSMenuItem(title: "暂无设备记录", action: nil, keyEquivalent: "")
      noneItem.isEnabled = false
      menu.addItem(noneItem)
    } else {
      for peer in snapshot.peers {
        let isSelf = (peer.deviceID == selfDeviceID)
        let name = peer.displayName.isEmpty ? peer.deviceID : peer.displayName
        let suffix: String
        if isSelf {
          suffix = "（本机）"
        } else if peer.status != "active" {
          suffix = "（已撤销）"
        } else if relayConfigured {
          suffix = "（点击撤销）"
        } else {
          suffix = "（仅局域网）"
        }
        let canRevoke = !isSelf && peer.status == "active" && relayConfigured
        let title = "\(name) [\(peer.platform)] \(suffix)"
        let item = NSMenuItem(title: title, action: canRevoke ? #selector(revokePeerAction(_:)) : nil, keyEquivalent: "")
        item.target = self
        item.representedObject = peer
        item.isEnabled = canRevoke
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
    alert.informativeText = "请粘贴群主设备生成的配对链接：同一 Wi-Fi 下为 rimeflow://lan-pair?data=...；自建中继为 rimeflow://pair?...。若已拿到确认链接（rimeflow://lan-pair-confirm?data=...），也可直接粘贴。"
    alert.addButton(withTitle: "提交加入")
    alert.addButton(withTitle: "取消")

    let inputField = NSTextField(frame: NSRect(x: 0, y: 0, width: 420, height: 24))
    inputField.placeholderString = "rimeflow://lan-pair?data=..."
    alert.accessoryView = inputField

    guard alert.runModal() == .alertFirstButtonReturn else { return }
    let rawURI = inputField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !rawURI.isEmpty else { return }

    if rawURI.hasPrefix("rimeflow://lan-pair?data=") {
      RimeFlowSyncManager.shared.acceptLanInvite(inviteURI: rawURI) { [weak self] result in
        switch result {
        case .success(let payload):
          let controller = RimeFlowLanJoinWindowController(
            joinURI: payload.joinURI,
            publicKey: payload.publicKey
          )
          self?.lanJoinWindowController = controller
          controller.presentOnBuiltInScreen()
        case .failure(let error):
          self?.showInfoAlert(title: "生成加入请求失败", message: error.localizedDescription)
        }
      }
      return
    }

    if rawURI.hasPrefix("rimeflow://lan-pair-confirm?data=") {
      RimeFlowSyncManager.shared.finishLanJoin(confirmURI: rawURI) { [weak self] result in
        switch result {
        case .success(let peers):
          self?.showInfoAlert(
            title: "配对成功",
            message: "已完成局域网配对（当前共 \(peers.count) 台设备）。剪贴板同步默认关闭，请在「剪贴板与设备」中手动开启。"
          )
        case .failure(let error):
          self?.showInfoAlert(
            title: "完成配对失败",
            message: "\(error.localizedDescription)\n\n请确认已先在本机粘贴 rimeflow://lan-pair?data=... 邀请链接生成加入请求。"
          )
        }
      }
      return
    }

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
        self?.showInfoAlert(title: "配对成功", message: "已加入设备组。剪贴板同步默认关闭，请在「剪贴板与设备」中手动开启。")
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
    let current = RimeFlowSyncManager.shared.snapshot().status?.syncClipboard ?? false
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

  @objc private func openSyncSettings() {
    RimeFlowSettingsWindowController.shared.present(route: .devices)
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

enum RimeFlowQRCodeRenderer {
  static func render(from text: String, size: CGFloat) -> NSImage? {
    guard let data = text.data(using: .utf8), !data.isEmpty,
          let filter = CIFilter(name: "CIQRCodeGenerator") else {
      return nil
    }
    filter.setValue(data, forKey: "inputMessage")
    filter.setValue(data.count > 2000 ? "L" : "M", forKey: "inputCorrectionLevel")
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
}

private func rimeFlowPreferredBuiltInScreen() -> NSScreen? {
  for screen in NSScreen.screens {
    if let screenNumber = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID,
       CGDisplayIsBuiltin(screenNumber) != 0 {
      return screen
    }
  }
  return NSScreen.main
}

final class RimeFlowPairingWindowController: NSWindowController, NSWindowDelegate {
  private let modeControl = NSSegmentedControl(
    labels: ["同一 Wi-Fi（无需服务器）", "自建中继"],
    trackingMode: .selectOne,
    target: nil,
    action: nil
  )
  private let relayContainer = NSView(frame: .zero)
  private let lanContainer = NSView(frame: .zero)

  private let serverField = NSTextField(frame: .zero)
  private let createButton = NSButton(title: "生成配对二维码", target: nil, action: nil)
  private let copyURIButton = NSButton(title: "复制配对链接", target: nil, action: nil)
  private let statusLabel = NSTextField(wrappingLabelWithString: "请输入同步服务器地址并生成一次性配对二维码。")
  private let qrImageView = NSImageView(frame: .zero)

  private let generateLanButton = NSButton(title: "生成邀请二维码", target: nil, action: nil)
  private let pasteJoinButton = NSButton(title: "粘贴加入链接并确认…", target: nil, action: nil)
  private let lanStatusLabel = NSTextField(wrappingLabelWithString: "")
  private let lanQRImageView = NSImageView(frame: .zero)
  private let lanCopyButton = NSButton(title: "复制当前配对链接", target: nil, action: nil)

  private var pollTimer: Timer?
  private var activeInvite: RimeFlowInviteBundle?
  private var activeURI: String = ""
  private var activeLANURI: String = ""
  private var declinedRequestIDs: Set<String> = []
  private var isReviewingRequest = false
  private var lanBusy = false

  init() {
    let panel = NSPanel(
      contentRect: NSRect(x: 0, y: 0, width: 420, height: 600),
      styleMask: [.titled, .closable, .utilityWindow],
      backing: .buffered,
      defer: false
    )
    panel.title = "RimeFlow · 添加设备"
    panel.isReleasedWhenClosed = false
    panel.hidesOnDeactivate = false
    panel.isFloatingPanel = true
    panel.becomesKeyOnlyIfNeeded = false
    panel.level = .floating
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
    if activeInvite == nil, qrImageView.image == nil {
      statusLabel.stringValue = serverField.stringValue.isEmpty
        ? "请输入同步服务器地址（例如 https://sync.example.com），再点击「生成配对二维码」。"
        : "点击「生成配对二维码」创建一次性配对邀请。"
    }
    if activeLANURI.isEmpty {
      lanStatusLabel.stringValue = snapshot.isConfigured && snapshot.status?.isOwner == true
        ? "正在准备局域网邀请…"
        : "同一 Wi-Fi 配对不需要服务器：先点击「生成邀请二维码」，让对方扫描或复制链接，再回来确认对方发回的加入链接。"
    }
    showMode(lan: modeControl.selectedSegment == 0)
    if let window, let targetScreen = rimeFlowPreferredBuiltInScreen() {
      let frame = targetScreen.visibleFrame
      let originX = frame.midX - window.frame.width / 2
      let originY = frame.midY - window.frame.height / 2
      window.setFrameOrigin(NSPoint(x: originX, y: originY))
    }
    NSApp.activate(ignoringOtherApps: true)
    showWindow(nil)
    window?.makeKeyAndOrderFront(nil)
    window?.orderFrontRegardless()
    if modeControl.selectedSegment == 0 {
      if snapshot.isConfigured, snapshot.status?.isOwner == true, activeLANURI.isEmpty, !lanBusy {
        startLanInvite()
      }
      window?.makeFirstResponder(generateLanButton)
    } else {
      window?.makeFirstResponder(serverField)
    }
  }

  func windowWillClose(_ notification: Notification) {
    stopPolling()
    activeInvite = nil
    activeURI = ""
    activeLANURI = ""
    declinedRequestIDs.removeAll()
    copyURIButton.isEnabled = false
    qrImageView.image = nil
    statusLabel.stringValue = "请输入同步服务器地址并生成一次性配对二维码。"
    lanQRImageView.image = nil
    lanCopyButton.isEnabled = false
    pasteJoinButton.isEnabled = false
    generateLanButton.isEnabled = true
    lanBusy = false
  }

  private func setupViews(in panel: NSPanel) {
    let content = NSView(frame: panel.contentRect(forFrameRect: panel.frame))
    panel.contentView = content

    modeControl.frame = NSRect(x: 20, y: 560, width: 380, height: 24)
    modeControl.selectedSegment = 0
    modeControl.target = self
    modeControl.action = #selector(modeChanged)
    content.addSubview(modeControl)

    relayContainer.frame = NSRect(x: 0, y: 0, width: 420, height: 550)
    content.addSubview(relayContainer)
    lanContainer.frame = NSRect(x: 0, y: 0, width: 420, height: 550)
    content.addSubview(lanContainer)

    let titleLabel = NSTextField(labelWithString: "同步服务器地址（HTTPS）：")
    titleLabel.frame = NSRect(x: 20, y: 430, width: 380, height: 20)
    relayContainer.addSubview(titleLabel)

    serverField.frame = NSRect(x: 20, y: 398, width: 380, height: 24)
    serverField.placeholderString = "https://sync.example.com"
    relayContainer.addSubview(serverField)

    createButton.frame = NSRect(x: 20, y: 356, width: 170, height: 30)
    createButton.bezelStyle = .rounded
    createButton.target = self
    createButton.action = #selector(createInviteClicked)
    relayContainer.addSubview(createButton)

    copyURIButton.frame = NSRect(x: 205, y: 356, width: 140, height: 30)
    copyURIButton.bezelStyle = .rounded
    copyURIButton.target = self
    copyURIButton.action = #selector(copyURIClicked)
    copyURIButton.isEnabled = false
    relayContainer.addSubview(copyURIButton)

    statusLabel.frame = NSRect(x: 20, y: 302, width: 380, height: 46)
    relayContainer.addSubview(statusLabel)

    qrImageView.frame = NSRect(x: 85, y: 24, width: 250, height: 250)
    qrImageView.imageScaling = .scaleProportionallyUpOrDown
    relayContainer.addSubview(qrImageView)

    let lanTitle = NSTextField(labelWithString: "同一 Wi-Fi 局域网配对（无需服务器）")
    lanTitle.frame = NSRect(x: 20, y: 510, width: 380, height: 20)
    lanContainer.addSubview(lanTitle)

    generateLanButton.frame = NSRect(x: 20, y: 470, width: 170, height: 30)
    generateLanButton.bezelStyle = .rounded
    generateLanButton.target = self
    generateLanButton.action = #selector(generateLanInviteClicked)
    lanContainer.addSubview(generateLanButton)

    pasteJoinButton.frame = NSRect(x: 200, y: 470, width: 200, height: 30)
    pasteJoinButton.bezelStyle = .rounded
    pasteJoinButton.target = self
    pasteJoinButton.action = #selector(pasteJoinClicked)
    pasteJoinButton.isEnabled = false
    lanContainer.addSubview(pasteJoinButton)

    lanStatusLabel.frame = NSRect(x: 20, y: 400, width: 380, height: 60)
    lanContainer.addSubview(lanStatusLabel)

    lanQRImageView.frame = NSRect(x: 95, y: 150, width: 230, height: 230)
    lanQRImageView.imageScaling = .scaleProportionallyUpOrDown
    lanContainer.addSubview(lanQRImageView)

    lanCopyButton.frame = NSRect(x: 110, y: 106, width: 200, height: 30)
    lanCopyButton.bezelStyle = .rounded
    lanCopyButton.target = self
    lanCopyButton.action = #selector(copyLanLinkClicked)
    lanCopyButton.isEnabled = false
    lanContainer.addSubview(lanCopyButton)

    let hint = NSTextField(wrappingLabelWithString:
      "流程：1. 发起方生成邀请二维码/链接；2. 加入方在「通过链接加入」粘贴邀请链接，再把生成的加入链接发回；3. 发起方点击「粘贴加入链接并确认…」核对公钥；4. 把确认链接发回加入方完成配对。配对后剪贴板同步默认关闭，请在设置中手动开启。")
    hint.font = NSFont.systemFont(ofSize: 10.5)
    hint.textColor = .secondaryLabelColor
    hint.frame = NSRect(x: 20, y: 12, width: 380, height: 82)
    lanContainer.addSubview(hint)

    showMode(lan: true)
  }

  @objc private func modeChanged() {
    let lan = modeControl.selectedSegment == 0
    if lan {
      stopPolling()
    } else if let invite = activeInvite, pollTimer == nil {
      startPolling(invite: invite)
    }
    showMode(lan: lan)
    if !lan {
      window?.makeFirstResponder(serverField)
    }
  }

  private func showMode(lan: Bool) {
    lanContainer.isHidden = !lan
    relayContainer.isHidden = lan
    if lan {
      window?.title = "RimeFlow · 添加设备（局域网直连）"
    } else {
      window?.title = "RimeFlow · 添加设备（自建中继）"
    }
  }

  @objc private func generateLanInviteClicked() {
    startLanInvite()
  }

  private func startLanInvite() {
    guard !lanBusy else { return }
    lanBusy = true
    generateLanButton.isEnabled = false
    pasteJoinButton.isEnabled = false
    lanCopyButton.isEnabled = false
    lanQRImageView.image = nil
    lanStatusLabel.stringValue = "正在生成局域网邀请…"
    RimeFlowSyncManager.shared.createLanInvite { [weak self] result in
      guard let self else { return }
      self.lanBusy = false
      self.generateLanButton.isEnabled = true
      switch result {
      case .success(let payload):
        self.activeLANURI = payload.uri
        self.lanQRImageView.image = RimeFlowQRCodeRenderer.render(from: payload.uri, size: 230)
        self.lanCopyButton.isEnabled = true
        self.pasteJoinButton.isEnabled = true
        let qrHint = self.lanQRImageView.image == nil ? "（链接较长，请直接复制链接发送）" : ""
        self.lanStatusLabel.stringValue = "邀请已生成。请让对方扫描二维码或复制配对链接，在本机「通过链接加入」中粘贴；随后把对方生成的加入链接发回给您并点击「粘贴加入链接并确认…」。\(qrHint)"
      case .failure(let error):
        self.activeLANURI = ""
        self.lanStatusLabel.stringValue = "生成邀请失败：\(error.localizedDescription)"
      }
    }
  }

  @objc private func copyLanLinkClicked() {
    guard !activeLANURI.isEmpty else { return }
    RimeFlowSyncManager.shared.copySensitiveLocalString(activeLANURI)
    lanStatusLabel.stringValue = "已复制配对链接到剪贴板（不会通过同步发送）。"
  }

  @objc private func pasteJoinClicked() {
    guard !lanBusy, !activeLANURI.isEmpty else { return }
    NSApp.activate(ignoringOtherApps: true)
    let alert = NSAlert()
    alert.messageText = "粘贴对方返回的加入链接"
    alert.informativeText = "请粘贴加入设备上生成的 rimeflow://lan-pair-join?data=... 链接。"
    alert.addButton(withTitle: "下一步")
    alert.addButton(withTitle: "取消")
    let inputField = NSTextField(frame: NSRect(x: 0, y: 0, width: 400, height: 24))
    inputField.placeholderString = "rimeflow://lan-pair-join?data=..."
    alert.accessoryView = inputField
    guard alert.runModal() == .alertFirstButtonReturn else { return }
    let joinURI = inputField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !joinURI.isEmpty else { return }

    lanBusy = true
    generateLanButton.isEnabled = false
    pasteJoinButton.isEnabled = false
    lanStatusLabel.stringValue = "正在核对加入请求…"
    RimeFlowSyncManager.shared.inspectLanJoin(joinURI: joinURI) { [weak self] result in
      guard let self else { return }
      switch result {
      case .failure(let error):
        self.lanBusy = false
        self.generateLanButton.isEnabled = true
        self.pasteJoinButton.isEnabled = true
        self.lanStatusLabel.stringValue = "加入链接无效：\(error.localizedDescription)"
      case .success(let info):
        self.confirmLanJoin(joinURI: joinURI, info: info)
      }
    }
  }

  private func confirmLanJoin(joinURI: String, info: RimeFlowLanJoinInfo) {
    NSApp.activate(ignoringOtherApps: true)
    let confirm = NSAlert()
    let deviceName = info.displayName.isEmpty ? info.deviceID : info.displayName
    confirm.messageText = "允许「\(deviceName)」加入设备组？"
    confirm.informativeText = "平台：\(info.platform)\n设备 ID：\(info.deviceID)\n\n请核对对方设备上显示的完整 Ed25519 公钥：\n\(info.ed25519PublicKey)\n\n确认两端完全一致后再批准。"
    confirm.addButton(withTitle: "确认加入")
    confirm.addButton(withTitle: "取消")
    guard confirm.runModal() == .alertFirstButtonReturn else {
      lanBusy = false
      generateLanButton.isEnabled = true
      pasteJoinButton.isEnabled = true
      lanStatusLabel.stringValue = "已取消本次加入确认，可重新粘贴加入链接。"
      return
    }

    lanStatusLabel.stringValue = "正在签发成员证书并确认加入…"
    RimeFlowSyncManager.shared.confirmLanJoin(joinURI: joinURI) { [weak self] result in
      guard let self else { return }
      self.lanBusy = false
      self.generateLanButton.isEnabled = true
      switch result {
      case .success(let payload):
        self.activeLANURI = payload.uri
        self.pasteJoinButton.isEnabled = false
        self.lanQRImageView.image = RimeFlowQRCodeRenderer.render(from: payload.uri, size: 230)
        self.lanCopyButton.isEnabled = true
        if self.lanQRImageView.image == nil {
          self.lanStatusLabel.stringValue = "已添加设备（当前共 \(payload.peers.count) 台设备）。确认链接较长，无法完整生成二维码，请点击「复制当前配对链接」发送给对方，对方粘贴后完成配对。"
        } else {
          self.lanStatusLabel.stringValue = "已添加设备（当前共 \(payload.peers.count) 台设备）。请让对方扫描二维码，或复制确认链接发送给对方，对方在「完成配对」中粘贴即可。"
        }
      case .failure(let error):
        self.pasteJoinButton.isEnabled = true
        self.lanStatusLabel.stringValue = "确认失败：\(error.localizedDescription)"
      }
    }
  }

  @objc private func createInviteClicked() {
    let serverURL = serverField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !serverURL.isEmpty else {
      statusLabel.stringValue = "请先填写同步服务器地址，例如 https://sync.example.com，再点击「生成配对二维码」。"
      window?.makeFirstResponder(serverField)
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
        self.qrImageView.image = RimeFlowQRCodeRenderer.render(from: bundle.uri, size: 250)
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

}

final class RimeFlowLanJoinWindowController: NSWindowController, NSWindowDelegate {
  private let statusLabel = NSTextField(wrappingLabelWithString:
    "已生成加入链接。请把下方链接发给群主设备核对公钥；群主确认后，把群主返回的确认链接粘贴到下方并点击「完成配对」。")
  private let qrImageView = NSImageView(frame: .zero)
  private let copyButton = NSButton(title: "复制加入链接", target: nil, action: nil)
  private let keyField = NSTextField(wrappingLabelWithString: "")
  private let confirmField = NSTextField(frame: .zero)
  private let finishButton = NSButton(title: "完成配对", target: nil, action: nil)
  private let joinURI: String
  private let publicKey: String
  private var isBusy = false

  init(joinURI: String, publicKey: String) {
    self.joinURI = joinURI
    self.publicKey = publicKey
    let panel = NSPanel(
      contentRect: NSRect(x: 0, y: 0, width: 440, height: 580),
      styleMask: [.titled, .closable, .utilityWindow],
      backing: .buffered,
      defer: false
    )
    panel.title = "RimeFlow · 局域网配对（加入方）"
    panel.isReleasedWhenClosed = false
    panel.hidesOnDeactivate = false
    panel.isFloatingPanel = true
    panel.becomesKeyOnlyIfNeeded = false
    panel.level = .floating
    super.init(window: panel)
    panel.delegate = self
    setupViews(in: panel)
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) {
    fatalError("init(coder:) has not been implemented")
  }

  func presentOnBuiltInScreen() {
    if let window, let targetScreen = rimeFlowPreferredBuiltInScreen() {
      let frame = targetScreen.visibleFrame
      let originX = frame.midX - window.frame.width / 2
      let originY = frame.midY - window.frame.height / 2
      window.setFrameOrigin(NSPoint(x: originX, y: originY))
    }
    NSApp.activate(ignoringOtherApps: true)
    showWindow(nil)
    window?.makeKeyAndOrderFront(nil)
    window?.orderFrontRegardless()
    window?.makeFirstResponder(confirmField)
  }

  private func setupViews(in panel: NSPanel) {
    let content = NSView(frame: panel.contentRect(forFrameRect: panel.frame))
    panel.contentView = content

    let titleLabel = NSTextField(labelWithString: "同一 Wi-Fi 配对 · 加入方")
    titleLabel.font = NSFont.systemFont(ofSize: 13, weight: .semibold)
    titleLabel.frame = NSRect(x: 20, y: 544, width: 400, height: 20)
    content.addSubview(titleLabel)

    statusLabel.frame = NSRect(x: 20, y: 476, width: 400, height: 58)
    content.addSubview(statusLabel)

    qrImageView.frame = NSRect(x: 110, y: 246, width: 220, height: 220)
    qrImageView.imageScaling = .scaleProportionallyUpOrDown
    qrImageView.image = RimeFlowQRCodeRenderer.render(from: joinURI, size: 220)
    content.addSubview(qrImageView)

    copyButton.frame = NSRect(x: 20, y: 202, width: 170, height: 30)
    copyButton.bezelStyle = .rounded
    copyButton.target = self
    copyButton.action = #selector(copyClicked)
    content.addSubview(copyButton)

    let keyCaption = NSTextField(labelWithString: "本机 Ed25519 公钥（供群主核对）")
    keyCaption.font = NSFont.systemFont(ofSize: 10.5)
    keyCaption.textColor = .secondaryLabelColor
    keyCaption.frame = NSRect(x: 200, y: 214, width: 220, height: 16)
    content.addSubview(keyCaption)

    keyField.stringValue = publicKey
    keyField.isSelectable = true
    keyField.font = NSFont.monospacedSystemFont(ofSize: 10, weight: .regular)
    keyField.frame = NSRect(x: 200, y: 150, width: 220, height: 58)
    content.addSubview(keyField)

    let confirmCaption = NSTextField(labelWithString: "粘贴群主返回的确认链接（rimeflow://lan-pair-confirm?data=...）：")
    confirmCaption.font = NSFont.systemFont(ofSize: 11)
    confirmCaption.frame = NSRect(x: 20, y: 120, width: 400, height: 16)
    content.addSubview(confirmCaption)

    confirmField.frame = NSRect(x: 20, y: 86, width: 290, height: 24)
    confirmField.placeholderString = "rimeflow://lan-pair-confirm?data=..."
    content.addSubview(confirmField)

    finishButton.frame = NSRect(x: 318, y: 83, width: 102, height: 30)
    finishButton.bezelStyle = .rounded
    finishButton.target = self
    finishButton.action = #selector(finishClicked)
    content.addSubview(finishButton)

    let hint = NSTextField(wrappingLabelWithString:
      "配对完成后剪贴板同步默认关闭；请在「剪贴板与设备」中手动开启。若无法直连，可稍后在设置中配置自建中继。")
    hint.font = NSFont.systemFont(ofSize: 10.5)
    hint.textColor = .secondaryLabelColor
    hint.frame = NSRect(x: 20, y: 16, width: 400, height: 48)
    content.addSubview(hint)
  }

  @objc private func copyClicked() {
    RimeFlowSyncManager.shared.copySensitiveLocalString(joinURI)
    statusLabel.stringValue = "已复制加入链接。请发给群主设备核对公钥；收到确认链接后粘贴到下方完成配对。"
  }

  @objc private func finishClicked() {
    guard !isBusy else { return }
    let raw = confirmField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !raw.isEmpty else {
      statusLabel.stringValue = "请先粘贴群主返回的确认链接。"
      window?.makeFirstResponder(confirmField)
      return
    }
    guard raw.hasPrefix("rimeflow://lan-pair-confirm?data=") else {
      statusLabel.stringValue = "确认链接格式不对，应以 rimeflow://lan-pair-confirm?data= 开头。"
      window?.makeFirstResponder(confirmField)
      return
    }
    isBusy = true
    finishButton.isEnabled = false
    statusLabel.stringValue = "正在完成配对…"
    RimeFlowSyncManager.shared.finishLanJoin(confirmURI: raw) { [weak self] result in
      guard let self else { return }
      self.isBusy = false
      self.finishButton.isEnabled = true
      switch result {
      case .success(let peers):
        self.statusLabel.stringValue = "配对成功（当前共 \(peers.count) 台设备）。"
        let alert = NSAlert()
        alert.messageText = "配对成功"
        alert.informativeText = "已完成局域网配对（当前共 \(peers.count) 台设备）。剪贴板同步默认关闭，请在「剪贴板与设备」中手动开启。"
        alert.addButton(withTitle: "好")
        _ = alert.runModal()
        self.close()
      case .failure(let error):
        self.statusLabel.stringValue = "完成配对失败：\(error.localizedDescription)"
      }
    }
  }
}
