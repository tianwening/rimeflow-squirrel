import AppKit

enum RimeFlowClipboardSettingsTab {
  case history
  case devices
}

final class RimeFlowClipboardSettingsPage: NSObject, RimeFlowSettingsPage, NSSearchFieldDelegate {
  let view: NSView

  private let root = RimeFlowSettingsFlippedView(frame: .zero)
  private let heading = rimeFlowSettingsLabel("剪贴板与设备", size: 22, weight: .semibold)
  private let subtitle = rimeFlowSettingsLabel(
    "管理剪贴板同步、自动写入和历史记录，并查看或撤销已配对设备。",
    size: 12.5,
    color: RimeFlowSettingsStyle.secondaryText
  )
  private let tabControl = NSSegmentedControl(
    labels: ["剪贴板历史", "设备管理"],
    trackingMode: .selectOne,
    target: nil,
    action: nil
  )
  private let controlsCard = RimeFlowSettingsCardView(frame: .zero)
  private let controlsDivider = NSView(frame: .zero)
  private let syncSwitch = NSSwitch(frame: .zero)
  private let autoWriteSwitch = NSSwitch(frame: .zero)
  private let syncTitle = rimeFlowSettingsLabel("启用剪贴板同步", size: 13, weight: .medium)
  private let syncDetail = rimeFlowSettingsLabel(
    "默认关闭；开启后才会在已配对设备间同步纯文本剪贴板。",
    size: 11.5,
    color: RimeFlowSettingsStyle.secondaryText
  )
  private let autoWriteTitle = rimeFlowSettingsLabel("自动写入剪贴板", size: 13, weight: .medium)
  private let autoWriteDetail = rimeFlowSettingsLabel(
    "关闭同步时不可用；默认关闭，开启后远端内容可能直接覆盖本机剪贴板。",
    size: 11.5,
    color: RimeFlowSettingsStyle.secondaryText
  )
  private let searchField = NSSearchField(frame: .zero)
  private let historyScroll = NSScrollView(frame: .zero)
  private let historyDocument = RimeFlowSettingsFlippedView(frame: .zero)
  private let devicesScroll = NSScrollView(frame: .zero)
  private let devicesDocument = RimeFlowSettingsFlippedView(frame: .zero)
  private let devicesActionCard = RimeFlowSettingsCardView(frame: .zero)
  private let deviceStatusLabel = rimeFlowSettingsLabel(
    "",
    size: 12.5,
    weight: .medium
  )
  private let deviceDetailLabel = rimeFlowSettingsLabel(
    "",
    size: 11.5,
    color: RimeFlowSettingsStyle.secondaryText
  )
  private let addDeviceButton = NSButton(title: "添加设备", target: nil, action: nil)
  private let joinDeviceButton = NSButton(title: "通过链接加入", target: nil, action: nil)
  private let refreshDevicesButton = NSButton(title: "刷新", target: nil, action: nil)
  private let resetButton = NSButton(title: "重置本地配对状态…", target: nil, action: nil)
  private let connectionCard = RimeFlowSettingsCardView(frame: .zero)
  private let connectionLabel = rimeFlowSettingsLabel(
    "正在读取同步状态…",
    size: 12,
    weight: .medium
  )
  private let errorLabel = rimeFlowSettingsLabel(
    "",
    size: 11,
    color: RimeFlowSettingsStyle.destructive
  )
  private let reconnectButton = NSButton(title: "立即重连", target: nil, action: nil)
  private let emptyDevicesLabel = rimeFlowSettingsLabel(
    "",
    size: 12.5,
    color: RimeFlowSettingsStyle.secondaryText
  )

  private let onOpenInvite: () -> Void
  private let onOpenJoin: () -> Void
  private var tab: RimeFlowClipboardSettingsTab = .history
  private var snapshot = RimeFlowSyncManager.shared.snapshot()
  private var historyItems: [RimeFlowClipboardHistoryItem] = []
  private var searchText = ""
  private var observer: NSObjectProtocol?
  private var lastWidth: CGFloat = 0
  private var lastHeight: CGFloat = 0

  init(
    onOpenInvite: @escaping () -> Void,
    onOpenJoin: @escaping () -> Void
  ) {
    self.onOpenInvite = onOpenInvite
    self.onOpenJoin = onOpenJoin
    view = root
    super.init()
    build()
    observer = NotificationCenter.default.addObserver(
      forName: RimeFlowSyncManager.stateDidChangeNotification,
      object: nil,
      queue: .main
    ) { [weak self] _ in
      self?.refreshSnapshot()
    }
  }

  deinit {
    if let observer {
      NotificationCenter.default.removeObserver(observer)
    }
  }

  func didBecomeVisible() {
    refreshSnapshot()
  }

  func willCloseWindow() {}

  func showTab(_ tab: RimeFlowClipboardSettingsTab) {
    self.tab = tab
    tabControl.selectedSegment = tab == .history ? 0 : 1
    refreshSnapshot()
  }

  func presentInviteDialog() {
    RimeFlowSyncMenuController.shared.presentAddDeviceWindow()
  }

  func presentJoinDialog() {
    RimeFlowSyncMenuController.shared.presentJoinWithURIDialog()
  }

  private func build() {
    root.onLayout = { [weak self] in
      self?.layoutPage()
    }
    root.addSubview(heading)
    root.addSubview(subtitle)
    tabControl.selectedSegment = 0
    tabControl.target = self
    tabControl.action = #selector(tabChanged)
    root.addSubview(tabControl)

    root.addSubview(controlsCard)
    controlsCard.addSubview(syncTitle)
    controlsCard.addSubview(syncDetail)
    syncSwitch.target = self
    syncSwitch.action = #selector(syncClipboardChanged)
    controlsCard.addSubview(syncSwitch)
    controlsCard.addSubview(autoWriteTitle)
    controlsCard.addSubview(autoWriteDetail)
    autoWriteSwitch.target = self
    autoWriteSwitch.action = #selector(autoWriteChanged)
    controlsCard.addSubview(autoWriteSwitch)
    controlsDivider.wantsLayer = true
    controlsDivider.layer?.backgroundColor = RimeFlowSettingsStyle.hairline.cgColor
    controlsDivider.autoresizingMask = [.width]
    controlsCard.addSubview(controlsDivider)

    searchField.placeholderString = "搜索剪贴板内容或来源设备"
    searchField.delegate = self
    searchField.sendsSearchStringImmediately = true
    searchField.target = self
    searchField.action = #selector(searchChanged)
    root.addSubview(searchField)

    configureScroll(historyScroll, document: historyDocument)
    configureScroll(devicesScroll, document: devicesDocument)
    root.addSubview(historyScroll)
    root.addSubview(devicesScroll)

    root.addSubview(connectionCard)
    connectionCard.addSubview(connectionLabel)
    connectionCard.addSubview(errorLabel)
    reconnectButton.bezelStyle = .rounded
    reconnectButton.target = self
    reconnectButton.action = #selector(reconnect)
    connectionCard.addSubview(reconnectButton)

    root.addSubview(devicesActionCard)
    devicesActionCard.addSubview(deviceStatusLabel)
    devicesActionCard.addSubview(deviceDetailLabel)
    for button in [addDeviceButton, joinDeviceButton, refreshDevicesButton] {
      button.bezelStyle = .rounded
      button.target = self
    }
    addDeviceButton.action = #selector(addDevice)
    joinDeviceButton.action = #selector(joinDevice)
    refreshDevicesButton.action = #selector(refreshDevices)
    addDeviceButton.image = NSImage(
      systemSymbolName: "qrcode",
      accessibilityDescription: nil
    )
    addDeviceButton.imagePosition = .imageLeading
    joinDeviceButton.image = NSImage(
      systemSymbolName: "link",
      accessibilityDescription: nil
    )
    joinDeviceButton.imagePosition = .imageLeading
    refreshDevicesButton.image = NSImage(
      systemSymbolName: "arrow.clockwise",
      accessibilityDescription: nil
    )
    refreshDevicesButton.imagePosition = .imageLeading
    devicesActionCard.addSubview(addDeviceButton)
    devicesActionCard.addSubview(joinDeviceButton)
    devicesActionCard.addSubview(refreshDevicesButton)

    resetButton.bezelStyle = .rounded
    resetButton.image = NSImage(
      systemSymbolName: "arrow.counterclockwise.circle",
      accessibilityDescription: nil
    )
    resetButton.imagePosition = .imageLeading
    resetButton.target = self
    resetButton.action = #selector(resetPairing)
    root.addSubview(resetButton)

    emptyDevicesLabel.alignment = .center
    devicesDocument.addSubview(emptyDevicesLabel)
  }

  private func configureScroll(_ scroll: NSScrollView, document: NSView) {
    rimeFlowConfigureSettingsScrollView(scroll, document: document)
  }

  private func layoutPage() {
    let width = max(320, root.bounds.width)
    let height = max(320, root.bounds.height)
    if abs(width - lastWidth) < 0.5, abs(height - lastHeight) < 0.5 {
      return
    }
    lastWidth = width
    lastHeight = height
    let margin = RimeFlowSettingsStyle.pageMargin
    let contentWidth = max(280, width - margin * 2)

    heading.frame = NSRect(x: margin, y: 24, width: 280, height: 28)
    subtitle.frame = NSRect(x: margin, y: 52, width: contentWidth, height: 18)
    tabControl.frame = NSRect(x: margin, y: 84, width: 230, height: 30)

    let historyMode = tab == .history
    controlsCard.isHidden = !historyMode
    searchField.isHidden = !historyMode
    historyScroll.isHidden = !historyMode
    connectionCard.isHidden = !historyMode
    devicesActionCard.isHidden = historyMode
    devicesScroll.isHidden = historyMode
    resetButton.isHidden = historyMode
    emptyDevicesLabel.isHidden = !snapshot.peers.isEmpty

    if historyMode {
      controlsCard.frame = NSRect(x: margin, y: 126, width: contentWidth, height: 124)
      syncTitle.frame = NSRect(x: 16, y: 16, width: 200, height: 18)
      syncDetail.frame = NSRect(x: 16, y: 37, width: max(120, contentWidth - 86), height: 16)
      syncSwitch.frame = NSRect(x: contentWidth - 58, y: 13, width: 42, height: 24)
      autoWriteTitle.frame = NSRect(x: 16, y: 75, width: 200, height: 18)
      autoWriteDetail.frame = NSRect(x: 16, y: 95, width: max(120, contentWidth - 86), height: 16)
      autoWriteSwitch.frame = NSRect(x: contentWidth - 58, y: 72, width: 42, height: 24)
      controlsDivider.frame = NSRect(
        x: 16,
        y: 63,
        width: contentWidth - 32,
        height: 1
      )

      searchField.frame = NSRect(x: margin, y: 264, width: contentWidth, height: 30)
      connectionCard.frame = NSRect(x: margin, y: height - 72, width: contentWidth, height: 54)
      historyScroll.frame = NSRect(
        x: margin,
        y: 304,
        width: contentWidth + RimeFlowSettingsStyle.scrollerGutter,
        height: max(80, height - 304 - 84)
      )
      connectionLabel.frame = NSRect(x: 16, y: 9, width: contentWidth - 130, height: 18)
      errorLabel.frame = NSRect(x: 16, y: 29, width: contentWidth - 130, height: 16)
      reconnectButton.frame = NSRect(x: contentWidth - 102, y: 12, width: 86, height: 30)
      rebuildHistory(width: documentWidth(for: historyScroll))
    } else {
      devicesActionCard.frame = NSRect(x: margin, y: 126, width: contentWidth, height: 116)
      deviceStatusLabel.frame = NSRect(x: 16, y: 14, width: contentWidth - 32, height: 18)
      deviceDetailLabel.frame = NSRect(x: 16, y: 35, width: contentWidth - 32, height: 16)
      let buttonWidth = max(102, min(132, (contentWidth - 48) / 3))
      addDeviceButton.frame = NSRect(x: 16, y: 70, width: buttonWidth, height: 30)
      joinDeviceButton.frame = NSRect(x: 26 + buttonWidth, y: 70, width: buttonWidth, height: 30)
      refreshDevicesButton.frame = NSRect(
        x: 36 + buttonWidth * 2,
        y: 70,
        width: min(buttonWidth, max(80, contentWidth - 52 - buttonWidth * 2)),
        height: 30
      )
      devicesScroll.frame = NSRect(
        x: margin,
        y: 254,
        width: contentWidth + RimeFlowSettingsStyle.scrollerGutter,
        height: max(80, height - 254 - 72)
      )
      resetButton.frame = NSRect(x: margin, y: height - 50, width: 164, height: 30)
      rebuildDevices(width: documentWidth(for: devicesScroll))
    }
  }

  private func documentWidth(for scroll: NSScrollView) -> CGFloat {
    let margin = RimeFlowSettingsStyle.pageMargin
    let fallbackWidth = max(220, root.bounds.width - margin * 2)
    guard scroll.frame.width > 0 else {
      return fallbackWidth
    }
    return max(220, scroll.frame.width - RimeFlowSettingsStyle.scrollerGutter)
  }

  private var normalizedQuery: String {
    searchText.trimmingCharacters(in: .whitespacesAndNewlines)
  }

  private func refreshSnapshot() {
    snapshot = RimeFlowSyncManager.shared.snapshot()
    let status = snapshot.status
    let coreAvailable = snapshot.isCoreAvailable
    syncSwitch.state = (status?.syncClipboard ?? false) ? .on : .off
    syncSwitch.isEnabled = coreAvailable && status != nil && snapshot.isConfigured
    autoWriteSwitch.state = (status?.autoWrite ?? false) ? .on : .off
    autoWriteSwitch.isEnabled = coreAvailable && status != nil && (status?.syncClipboard == true)
    autoWriteDetail.stringValue = status?.syncClipboard == true
      ? "默认关闭；开启后远端内容可能直接覆盖本机剪贴板。"
      : "剪贴板同步已停用，因此自动写入当前不可操作。"

    connectionLabel.stringValue = snapshot.statusSummary
    if let error = snapshot.lastError, !error.isEmpty {
      errorLabel.stringValue = error
      errorLabel.isHidden = false
    } else if status?.fatalAuthError == true {
      errorLabel.stringValue = "本机认证已失效，设备可能已在其他端被撤销。"
      errorLabel.isHidden = false
    } else {
      errorLabel.stringValue = ""
      errorLabel.isHidden = true
    }
    reconnectButton.isEnabled = coreAvailable && snapshot.isConfigured && status?.syncClipboard == true

    addDeviceButton.isEnabled = coreAvailable
    joinDeviceButton.isEnabled = coreAvailable
    refreshDevicesButton.isEnabled = coreAvailable && snapshot.isConfigured
    resetButton.isEnabled = coreAvailable && snapshot.isConfigured
    if snapshot.isConfigured {
      deviceStatusLabel.stringValue = snapshot.statusSummary
      let server = status?.serverURL ?? ""
      deviceDetailLabel.stringValue = server.isEmpty
        ? "局域网直连模式（未配置中继服务器）：设备通过同一 Wi-Fi 直连同步；撤销设备需先配置自建中继。"
        : "同步服务器：\(server)"
    } else {
      deviceStatusLabel.stringValue = coreAvailable ? "尚未加入设备组" : "同步核心未就绪"
      deviceDetailLabel.stringValue = coreAvailable
        ? "添加第一台设备或通过配对链接加入后，即可在此管理成员。"
        : "请确认随包同步核心存在，然后重新打开设置。"
    }

    filterHistory()
    rebuildDevices(width: documentWidth(for: devicesScroll))
    if tab == .history {
      rebuildHistory(width: documentWidth(for: historyScroll))
    }
    lastWidth = 0
    lastHeight = 0
    layoutPage()
  }

  private func filterHistory() {
    let query = normalizedQuery
    if query.isEmpty {
      historyItems = snapshot.history
    } else {
      historyItems = snapshot.history.filter {
        $0.text.localizedCaseInsensitiveContains(query)
          || $0.senderDisplayName.localizedCaseInsensitiveContains(query)
      }
    }
  }

  private func rebuildHistory(width: CGFloat) {
    historyDocument.subviews.forEach { $0.removeFromSuperview() }
    let rowHeight: CGFloat = 78
    let height = max(
      historyScroll.contentSize.height,
      max(1, CGFloat(max(historyItems.count, 1))) * rowHeight
    )
    historyDocument.frame = NSRect(x: 0, y: 0, width: width, height: height)

    if historyItems.isEmpty {
      let empty = rimeFlowSettingsLabel(
        snapshot.history.isEmpty ? "暂无远端剪贴板记录" : "没有匹配的剪贴板记录",
        size: 13,
        weight: .medium,
        color: RimeFlowSettingsStyle.secondaryText
      )
      empty.alignment = .center
      empty.frame = NSRect(x: 20, y: 84, width: width - 40, height: 20)
      historyDocument.addSubview(empty)
      let detail = rimeFlowSettingsLabel(
        snapshot.isConfigured
          ? "已同步的内容会显示在这里；本页不会写入日志。"
          : "加入设备组并启用剪贴板同步后，远端记录会显示在这里。",
        size: 11.5,
        color: RimeFlowSettingsStyle.secondaryText
      )
      detail.alignment = .center
      detail.frame = NSRect(x: 20, y: 108, width: width - 40, height: 18)
      historyDocument.addSubview(detail)
      return
    }

    for (index, item) in historyItems.enumerated() {
      let row = RimeFlowSettingsCardView(frame: NSRect(
        x: 0,
        y: CGFloat(index) * rowHeight + 4,
        width: width,
        height: rowHeight - 8
      ))
      row.cornerRadius = 9
      let source = rimeFlowSettingsLabel(item.senderDisplayName, size: 12, weight: .semibold)
      source.frame = NSRect(x: 14, y: 10, width: max(80, width - 190), height: 18)
      row.addSubview(source)
      let time = rimeFlowSettingsLabel(
        Self.formatDate(item.receivedAt),
        size: 10.5,
        color: RimeFlowSettingsStyle.secondaryText
      )
      time.alignment = .right
      time.frame = NSRect(x: max(140, width - 170), y: 11, width: 102, height: 16)
      row.addSubview(time)
      let preview = item.text
        .replacingOccurrences(of: "\n", with: " ↵ ")
        .replacingOccurrences(of: "\t", with: " ⇥ ")
      let text = rimeFlowSettingsLabel(
        preview,
        size: 11.5,
        color: RimeFlowSettingsStyle.secondaryText
      )
      text.maximumNumberOfLines = 2
      text.lineBreakMode = .byTruncatingTail
      text.frame = NSRect(x: 14, y: 31, width: max(80, width - 108), height: 32)
      row.addSubview(text)
      let copy = NSButton(
        title: "复制",
        target: self,
        action: #selector(copyHistoryItem(_:))
      )
      copy.bezelStyle = .rounded
      copy.controlSize = .small
      copy.tag = index
      copy.frame = NSRect(x: width - 82, y: 24, width: 66, height: 28)
      row.addSubview(copy)
      historyDocument.addSubview(row)
    }
  }

  private func rebuildDevices(width: CGFloat) {
    let existingRows = devicesDocument.subviews.filter { $0 !== emptyDevicesLabel }
    existingRows.forEach { $0.removeFromSuperview() }
    let selfDeviceID = snapshot.status?.deviceID
    let rowHeight: CGFloat = 88
    let height = max(
      devicesScroll.contentSize.height,
      max(1, CGFloat(max(snapshot.peers.count, 1))) * (rowHeight + 8)
    )
    devicesDocument.frame = NSRect(x: 0, y: 0, width: width, height: height)
    emptyDevicesLabel.frame = NSRect(x: 20, y: 92, width: width - 40, height: 20)

    guard !snapshot.peers.isEmpty else {
      return
    }
    let relayConfigured = !(snapshot.status?.serverURL.isEmpty ?? true)
    for (index, peer) in snapshot.peers.enumerated() {
      let isSelf = !(selfDeviceID ?? "").isEmpty && peer.deviceID == selfDeviceID
      let row = RimeFlowSettingsCardView(frame: NSRect(
        x: 0,
        y: CGFloat(index) * (rowHeight + 8),
        width: width,
        height: rowHeight
      ))
      row.cornerRadius = 9
      let name = rimeFlowSettingsLabel(
        peer.displayName.isEmpty ? peer.deviceID : peer.displayName,
        size: 13,
        weight: .semibold
      )
      name.frame = NSRect(x: 16, y: 13, width: max(100, width - 250), height: 18)
      row.addSubview(name)

      let badges = [
        isSelf ? "本机" : nil,
        peer.platform,
        peer.status == "active" ? nil : "已撤销",
      ].compactMap { $0 }.joined(separator: " · ")
      let badge = rimeFlowSettingsLabel(
        badges,
        size: 10.5,
        color: isSelf ? RimeFlowSettingsStyle.accent : RimeFlowSettingsStyle.secondaryText
      )
      badge.frame = NSRect(x: 16, y: 34, width: width - 32, height: 16)
      row.addSubview(badge)

      let identifier = rimeFlowSettingsLabel(
        "设备 ID：\(peer.deviceID)",
        size: 10.5,
        color: RimeFlowSettingsStyle.secondaryText
      )
      identifier.font = NSFont.monospacedSystemFont(ofSize: 10.5, weight: .regular)
      identifier.lineBreakMode = .byTruncatingMiddle
      identifier.frame = NSRect(x: 16, y: 54, width: max(100, width - 160), height: 16)
      row.addSubview(identifier)

      let keyPrefix = peer.ed25519PublicKey.isEmpty
        ? "无法读取公钥"
        : "Ed25519 \(peer.ed25519PublicKey.prefix(18))…"
      let key = rimeFlowSettingsLabel(
        keyPrefix,
        size: 10,
        color: RimeFlowSettingsStyle.secondaryText
      )
      key.font = NSFont.monospacedSystemFont(ofSize: 10, weight: .regular)
      key.frame = NSRect(x: 16, y: 70, width: max(100, width - 160), height: 14)
      row.addSubview(key)

      if isSelf {
        let protected = rimeFlowSettingsLabel(
          "受保护",
          size: 10.5,
          color: RimeFlowSettingsStyle.secondaryText
        )
        protected.alignment = .right
        protected.frame = NSRect(x: width - 104, y: 30, width: 86, height: 16)
        row.addSubview(protected)
      } else if peer.status == "active", relayConfigured {
        let revoke = NSButton(
          title: "撤销",
          target: self,
          action: #selector(revokeDevice(_:))
        )
        revoke.bezelStyle = .rounded
        revoke.controlSize = .small
        revoke.tag = index
        revoke.frame = NSRect(x: width - 90, y: 27, width: 72, height: 28)
        row.addSubview(revoke)
      } else if peer.status == "active" {
        let lanOnly = rimeFlowSettingsLabel(
          "仅局域网",
          size: 10.5,
          color: RimeFlowSettingsStyle.secondaryText
        )
        lanOnly.alignment = .right
        lanOnly.frame = NSRect(x: width - 104, y: 32, width: 86, height: 16)
        row.addSubview(lanOnly)
      }
      devicesDocument.addSubview(row)
    }
  }

  private static func formatDate(_ date: Date) -> String {
    let formatter = DateFormatter()
    formatter.locale = .autoupdatingCurrent
    formatter.dateStyle = .short
    formatter.timeStyle = .short
    return formatter.string(from: date)
  }

  @objc private func tabChanged() {
    tab = tabControl.selectedSegment == 1 ? .devices : .history
    lastWidth = 0
    lastHeight = 0
    layoutPage()
  }

  @objc private func searchChanged() {
    searchText = searchField.stringValue
    filterHistory()
    rebuildHistory(width: documentWidth(for: historyScroll))
  }

  @objc private func syncClipboardChanged() {
    let enabled = syncSwitch.state == .on
    RimeFlowSyncManager.shared.setOptions(syncClipboard: enabled) { [weak self] result in
      if case .failure(let error) = result {
        self?.showOperationError(title: "更新剪贴板同步失败", error: error)
      }
      self?.refreshSnapshot()
    }
  }

  @objc private func autoWriteChanged() {
    guard snapshot.status?.syncClipboard == true else {
      refreshSnapshot()
      return
    }
    let enabled = autoWriteSwitch.state == .on
    RimeFlowSyncManager.shared.setOptions(autoWrite: enabled) { [weak self] result in
      if case .failure(let error) = result {
        self?.showOperationError(title: "更新自动写入失败", error: error)
      }
      self?.refreshSnapshot()
    }
  }

  @objc private func reconnect() {
    RimeFlowSyncManager.shared.reconnectNow()
    refreshSnapshot()
  }

  @objc private func copyHistoryItem(_ sender: NSButton) {
    guard historyItems.indices.contains(sender.tag) else {
      return
    }
    RimeFlowSyncManager.shared.copyHistoryItem(historyItems[sender.tag])
  }

  @objc private func addDevice() {
    onOpenInvite()
  }

  @objc private func joinDevice() {
    onOpenJoin()
  }

  @objc private func refreshDevices() {
    refreshDevicesButton.isEnabled = false
    RimeFlowSyncManager.shared.refreshDevices { [weak self] result in
      if case .failure(let error) = result {
        self?.showOperationError(title: "刷新设备列表失败", error: error)
      }
      self?.refreshSnapshot()
    }
  }

  @objc private func revokeDevice(_ sender: NSButton) {
    let index = sender.tag
    guard snapshot.peers.indices.contains(index) else {
      return
    }
    let peer = snapshot.peers[index]
    guard peer.deviceID != snapshot.status?.deviceID else {
      return
    }
    let displayName = peer.displayName.isEmpty ? peer.deviceID : peer.displayName
    let alert = NSAlert()
    alert.alertStyle = .warning
    alert.messageText = "撤销设备「\(displayName)」？"
    alert.informativeText = "撤销后该设备将立即断开连接，无法再接收或发送剪贴板同步内容。本机设备不能在此撤销。"
    alert.addButton(withTitle: "撤销设备")
    alert.addButton(withTitle: "取消")
    guard alert.runModal() == .alertFirstButtonReturn else {
      return
    }
    RimeFlowSyncManager.shared.revokeDevice(deviceID: peer.deviceID) { [weak self] result in
      if case .failure(let error) = result {
        self?.showOperationError(title: "撤销设备失败", error: error)
      }
      self?.refreshSnapshot()
    }
  }

  @objc private func resetPairing() {
    let alert = NSAlert()
    alert.alertStyle = .warning
    alert.messageText = "重置本地配对状态？"
    alert.informativeText = "将清除钥匙串中保存的本机同步身份与令牌，不会修改 Rime 配置、个人词库、用户词库同步或坚果云合并数据。"
    alert.addButton(withTitle: "重置")
    alert.addButton(withTitle: "取消")
    guard alert.runModal() == .alertFirstButtonReturn else {
      return
    }
    RimeFlowSyncManager.shared.resetLocalPairingState { [weak self] result in
      if case .failure(let error) = result {
        self?.showOperationError(title: "重置配对状态失败", error: error)
      }
      self?.refreshSnapshot()
    }
  }

  private func showOperationError(title: String, error: Error) {
    let alert = NSAlert()
    alert.alertStyle = .warning
    alert.messageText = title
    alert.informativeText = error.localizedDescription
    alert.addButton(withTitle: "好")
    if let window = root.window {
      alert.beginSheetModal(for: window)
    } else {
      alert.runModal()
    }
  }
}
