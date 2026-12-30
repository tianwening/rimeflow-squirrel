import AppKit
import UniformTypeIdentifiers

final class RimeFlowAppRulesWindowController: NSObject {
  static let shared = RimeFlowAppRulesWindowController()

  private static let panelSize = NSSize(width: 720, height: 576)
  private static let rowHeight: CGFloat = 62
  private static let listWidth: CGFloat = 672
  private static let listHeight: CGFloat = 290

  private let panel: NSPanel
  private let enabledSwitch = NSSwitch(frame: .zero)
  private let defaultPopup = NSPopUpButton(frame: .zero, pullsDown: false)
  private let scrollView = NSScrollView(frame: .zero)
  private let documentView = FlippedView(frame: .zero)
  private let addCurrentButton = NSButton(title: "添加当前应用", target: nil, action: nil)
  private let chooseApplicationButton = NSButton(title: "选择应用…", target: nil, action: nil)
  private let closeButton = NSButton(title: "关闭", target: nil, action: nil)
  private let statusLabel = NSTextField(labelWithString: "规则自动保存并即时生效。")

  private var entries: [RimeFlowAppRuleEntry] = []
  private var currentCandidate: (id: String, name: String)?
  private var hasPositionedPanel = false

  private override init() {
    let panel = NSPanel(
      contentRect: NSRect(origin: .zero, size: Self.panelSize),
      styleMask: [.titled, .closable],
      backing: .buffered,
      defer: false
    )
    panel.title = "RimeFlow · 按应用输入规则"
    panel.isReleasedWhenClosed = false
    panel.backgroundColor = .windowBackgroundColor
    panel.setFrameAutosaveName("RimeFlowAppRulesWindow")
    self.panel = panel
    super.init()
    setupViews()
    NSWorkspace.shared.notificationCenter.addObserver(
      self,
      selector: #selector(applicationDidActivate(_:)),
      name: NSWorkspace.didActivateApplicationNotification,
      object: nil
    )
  }

  deinit {
    NSWorkspace.shared.notificationCenter.removeObserver(self)
  }

  func present(suggestedBundleIdentifier: String?) {
    if let candidate = resolveCandidate(suggestedBundleIdentifier) {
      currentCandidate = candidate
    }
    refresh()
    let isVisible = NSScreen.screens.contains { $0.visibleFrame.intersects(panel.frame) }
    if !hasPositionedPanel {
      hasPositionedPanel = true
      let restored = panel.setFrameUsingName("RimeFlowAppRulesWindow")
      let restoredVisible = NSScreen.screens.contains { $0.visibleFrame.intersects(panel.frame) }
      if !restored || !restoredVisible {
        if let screen = Self.preferredBuiltInScreen() {
          let visibleFrame = screen.visibleFrame
          panel.setFrameOrigin(
            NSPoint(
              x: visibleFrame.midX - panel.frame.width / 2,
              y: visibleFrame.midY - panel.frame.height / 2
            )
          )
        }
      }
    } else if !isVisible, let screen = Self.preferredBuiltInScreen() {
      let visibleFrame = screen.visibleFrame
      panel.setFrameOrigin(
        NSPoint(
          x: visibleFrame.midX - panel.frame.width / 2,
          y: visibleFrame.midY - panel.frame.height / 2
        )
      )
    }
    NSApp.activate(ignoringOtherApps: true)
    panel.makeKeyAndOrderFront(nil)
  }

  private func setupViews() {
    let contentView = FlippedView(frame: NSRect(origin: .zero, size: Self.panelSize))
    panel.contentView = contentView

    let headerIcon = RimeFlowHeaderIconView(symbolName: "character.cursor.ibeam", tint: .controlAccentColor)
    headerIcon.frame = NSRect(x: 24, y: 18, width: 38, height: 38)
    contentView.addSubview(headerIcon)

    let heading = NSTextField(labelWithString: "按应用输入规则")
    heading.frame = NSRect(x: 74, y: 16, width: 320, height: 22)
    heading.font = NSFont.systemFont(ofSize: 17, weight: .semibold)
    contentView.addSubview(heading)

    let introLabel = NSTextField(labelWithString: "进入指定应用时自动切换中英文模式；手动切换后以最后一次选择为准。")
    introLabel.frame = NSRect(x: 74, y: 39, width: 616, height: 18)
    introLabel.font = NSFont.systemFont(ofSize: 12)
    introLabel.textColor = .secondaryLabelColor
    contentView.addSubview(introLabel)

    let settingsCard = RimeFlowCardView(frame: NSRect(x: 24, y: 74, width: Self.listWidth, height: 98))
    contentView.addSubview(settingsCard)

    let enabledTitle = NSTextField(labelWithString: "启用按应用输入规则")
    enabledTitle.frame = NSRect(x: 18, y: 15, width: 280, height: 18)
    enabledTitle.font = NSFont.systemFont(ofSize: 13, weight: .medium)
    settingsCard.addSubview(enabledTitle)

    enabledSwitch.frame = NSRect(x: Self.listWidth - 58, y: 12, width: 40, height: 24)
    enabledSwitch.target = self
    enabledSwitch.action = #selector(toggleEnabled)
    settingsCard.addSubview(enabledSwitch)

    let cardDivider = NSBox(frame: NSRect(x: 18, y: 49, width: Self.listWidth - 36, height: 1))
    cardDivider.boxType = .separator
    settingsCard.addSubview(cardDivider)

    let defaultLabel = NSTextField(labelWithString: "未配置应用时默认")
    defaultLabel.frame = NSRect(x: 18, y: 65, width: 240, height: 18)
    defaultLabel.font = NSFont.systemFont(ofSize: 13, weight: .medium)
    settingsCard.addSubview(defaultLabel)

    defaultPopup.frame = NSRect(x: Self.listWidth - 238, y: 60, width: 220, height: 28)
    defaultPopup.addItems(withTitles: RimeFlowAppDefaultMode.allCases.map(\.title))
    defaultPopup.target = self
    defaultPopup.action = #selector(defaultModeChanged)
    settingsCard.addSubview(defaultPopup)

    let listTitle = NSTextField(labelWithString: "已配置应用")
    listTitle.frame = NSRect(x: 28, y: 188, width: 120, height: 16)
    listTitle.font = NSFont.systemFont(ofSize: 11.5, weight: .semibold)
    listTitle.textColor = .secondaryLabelColor
    contentView.addSubview(listTitle)

    let listCard = RimeFlowCardView(frame: NSRect(x: 24, y: 210, width: Self.listWidth, height: Self.listHeight))
    contentView.addSubview(listCard)

    scrollView.frame = NSRect(x: 0, y: 0, width: Self.listWidth, height: Self.listHeight)
    scrollView.borderType = .noBorder
    scrollView.hasVerticalScroller = true
    scrollView.autohidesScrollers = true
    scrollView.drawsBackground = false
    scrollView.documentView = documentView
    listCard.addSubview(scrollView)

    let footerSeparator = NSBox(frame: NSRect(x: 24, y: 514, width: Self.listWidth, height: 1))
    footerSeparator.boxType = .separator
    contentView.addSubview(footerSeparator)

    addCurrentButton.frame = NSRect(x: 24, y: 528, width: 148, height: 30)
    addCurrentButton.bezelStyle = .rounded
    addCurrentButton.image = NSImage(systemSymbolName: "plus.app", accessibilityDescription: nil)
    addCurrentButton.imagePosition = .imageLeading
    addCurrentButton.target = self
    addCurrentButton.action = #selector(addCurrentApplication)
    contentView.addSubview(addCurrentButton)

    chooseApplicationButton.frame = NSRect(x: 182, y: 528, width: 122, height: 30)
    chooseApplicationButton.bezelStyle = .rounded
    chooseApplicationButton.image = NSImage(systemSymbolName: "folder", accessibilityDescription: nil)
    chooseApplicationButton.imagePosition = .imageLeading
    chooseApplicationButton.target = self
    chooseApplicationButton.action = #selector(chooseApplication)
    contentView.addSubview(chooseApplicationButton)

    statusLabel.frame = NSRect(x: 320, y: 535, width: 274, height: 16)
    statusLabel.font = NSFont.systemFont(ofSize: 11)
    statusLabel.textColor = .secondaryLabelColor
    statusLabel.lineBreakMode = .byTruncatingTail
    contentView.addSubview(statusLabel)

    closeButton.frame = NSRect(x: 606, y: 527, width: 90, height: 32)
    closeButton.bezelStyle = .rounded
    closeButton.keyEquivalent = "\u{1b}"
    closeButton.target = self
    closeButton.action = #selector(closePanel)
    contentView.addSubview(closeButton)
  }

  private func refresh() {
    let store = RimeFlowAppRulesStore.shared
    enabledSwitch.state = store.enabled ? .on : .off
    if let index = RimeFlowAppDefaultMode.allCases.firstIndex(of: store.defaultMode) {
      defaultPopup.selectItem(at: index)
    }
    addCurrentButton.isEnabled = currentCandidate != nil
    if let currentCandidate {
      addCurrentButton.title = "添加当前应用"
      addCurrentButton.toolTip = "添加「\(currentCandidate.name)」（\(currentCandidate.id)）"
    } else {
      addCurrentButton.title = "添加当前应用"
      addCurrentButton.toolTip = "当前没有可添加的前台应用"
    }
    entries = store.entries()
    rebuildRows()
  }

  private func rebuildRows() {
    documentView.subviews.forEach { $0.removeFromSuperview() }

    let contentSize = scrollView.contentSize
    let documentWidth = max(Self.listWidth - 2, contentSize.width)
    let documentHeight = max(contentSize.height, CGFloat(max(entries.count, 1)) * Self.rowHeight)
    documentView.frame = NSRect(x: 0, y: 0, width: documentWidth, height: documentHeight)

    guard !entries.isEmpty else {
      let emptyIcon = NSImageView(frame: NSRect(x: (documentWidth - 36) / 2, y: 92, width: 36, height: 36))
      let symbolConfig = NSImage.SymbolConfiguration(pointSize: 30, weight: .light)
      emptyIcon.image = NSImage(systemSymbolName: "macwindow.badge.plus", accessibilityDescription: nil)?
        .withSymbolConfiguration(symbolConfig)
      emptyIcon.contentTintColor = .tertiaryLabelColor
      documentView.addSubview(emptyIcon)

      let emptyTitle = NSTextField(labelWithString: "尚未配置应用规则")
      emptyTitle.frame = NSRect(x: 40, y: 138, width: documentWidth - 80, height: 20)
      emptyTitle.font = NSFont.systemFont(ofSize: 13.5, weight: .semibold)
      emptyTitle.textColor = .secondaryLabelColor
      emptyTitle.alignment = .center
      documentView.addSubview(emptyTitle)

      let emptyLabel = NSTextField(wrappingLabelWithString: "点击左下角添加当前应用或选择应用；进入应用后手动切换中英文，也会自动记录该应用的偏好。")
      emptyLabel.frame = NSRect(x: 116, y: 164, width: documentWidth - 232, height: 38)
      emptyLabel.font = NSFont.systemFont(ofSize: 11.5)
      emptyLabel.textColor = .tertiaryLabelColor
      emptyLabel.alignment = .center
      documentView.addSubview(emptyLabel)
      return
    }

    for (index, entry) in entries.enumerated() {
      let row = FlippedView(frame: NSRect(x: 0, y: CGFloat(index) * Self.rowHeight, width: documentWidth, height: Self.rowHeight))
      row.autoresizingMask = [.width]

      let iconView = NSImageView(frame: NSRect(x: 16, y: 15, width: 32, height: 32))
      if let appURL = NSWorkspace.shared.urlForApplication(withBundleIdentifier: entry.appID) {
        iconView.image = NSWorkspace.shared.icon(forFile: appURL.path)
      } else {
        iconView.image = NSImage(systemSymbolName: "app.dashed", accessibilityDescription: nil)
        iconView.contentTintColor = .secondaryLabelColor
      }
      row.addSubview(iconView)

      let nameLabel = NSTextField(labelWithString: entry.displayName)
      nameLabel.frame = NSRect(x: 58, y: 12, width: 210, height: 18)
      nameLabel.font = NSFont.systemFont(ofSize: 13, weight: .medium)
      nameLabel.lineBreakMode = .byTruncatingTail
      row.addSubview(nameLabel)

      let idLabel = NSTextField(labelWithString: entry.appID)
      idLabel.frame = NSRect(x: 58, y: 33, width: 210, height: 15)
      idLabel.font = NSFont.monospacedSystemFont(ofSize: 10.5, weight: .regular)
      idLabel.textColor = .secondaryLabelColor
      idLabel.lineBreakMode = .byTruncatingMiddle
      row.addSubview(idLabel)

      if let overrideMode = entry.overrideMode {
        let badge = RimeFlowBadgeView(title: "手动·\(overrideMode.title)", tint: .systemOrange)
        badge.frame = NSRect(x: 276, y: 21, width: 70, height: 20)
        row.addSubview(badge)
      }

      let modeControl = NSSegmentedControl(
        labels: ["默认", "中文", "英文"],
        trackingMode: .selectOne,
        target: self,
        action: #selector(ruleModeChanged(_:))
      )
      modeControl.frame = NSRect(x: 360, y: 17, width: 162, height: 28)
      if let ruleMode = entry.ruleMode {
        modeControl.selectedSegment = ruleMode == .chinese ? 1 : 2
      } else {
        modeControl.selectedSegment = 0
      }
      modeControl.tag = index
      row.addSubview(modeControl)

      if entry.overrideMode != nil {
        let clearButton = NSButton(title: "清除", target: self, action: #selector(clearManualOverride(_:)))
        clearButton.frame = NSRect(x: 536, y: 19, width: 52, height: 24)
        clearButton.bezelStyle = .rounded
        clearButton.controlSize = .small
        clearButton.toolTip = "清除手动选择记录"
        clearButton.tag = index
        row.addSubview(clearButton)
      }

      let removeButton = NSButton(
        image: NSImage(systemSymbolName: "trash", accessibilityDescription: "删除规则") ?? NSImage(),
        target: self,
        action: #selector(removeApplicationRule(_:))
      )
      removeButton.frame = NSRect(x: 604, y: 18, width: 32, height: 26)
      removeButton.bezelStyle = .rounded
      removeButton.controlSize = .small
      removeButton.toolTip = "删除规则与手动记录"
      removeButton.tag = index
      row.addSubview(removeButton)

      if index < entries.count - 1 {
        let separator = NSBox(frame: NSRect(x: 58, y: Self.rowHeight - 1, width: documentWidth - 74, height: 1))
        separator.boxType = .separator
        row.addSubview(separator)
      }

      documentView.addSubview(row)
    }

    scrollView.contentView.scroll(to: NSPoint(x: 0, y: 0))
    scrollView.reflectScrolledClipView(scrollView.contentView)
  }

  @objc private func applicationDidActivate(_ notification: Notification) {
    guard let application = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
          let appID = application.bundleIdentifier,
          appID != Bundle.main.bundleIdentifier else {
      return
    }
    currentCandidate = (appID, application.localizedName ?? RimeFlowAppRulesStore.applicationDisplayName(appID) ?? appID)
    if panel.isVisible {
      refresh()
    }
  }

  @objc private func toggleEnabled() {
    RimeFlowAppRulesStore.shared.setEnabled(enabledSwitch.state == .on)
    statusLabel.stringValue = enabledSwitch.state == .on
      ? "已启用按应用输入规则。"
      : "已停用按应用输入规则；已保存的规则仍会保留。"
    refresh()
  }

  @objc private func defaultModeChanged() {
    let index = defaultPopup.indexOfSelectedItem
    guard RimeFlowAppDefaultMode.allCases.indices.contains(index) else {
      return
    }
    let mode = RimeFlowAppDefaultMode.allCases[index]
    RimeFlowAppRulesStore.shared.setDefaultMode(mode)
    statusLabel.stringValue = "未配置应用时已设为：\(mode.title)。"
    refresh()
  }

  @objc private func addCurrentApplication() {
    guard let candidate = currentCandidate else {
      statusLabel.stringValue = "当前没有可添加的前台应用。请先切换到目标应用，再打开此设置。"
      return
    }
    promptForMode(appName: candidate.name, title: "添加应用输入规则") { [weak self] mode in
      guard let self, let mode else {
        return
      }
      RimeFlowAppRulesStore.shared.setRule(mode, for: candidate.id, displayName: candidate.name)
      self.statusLabel.stringValue = "已为「\(candidate.name)」设置：\(mode.title)。"
      self.refresh()
    }
    refresh()
  }

  @objc private func chooseApplication() {
    let openPanel = NSOpenPanel()
    openPanel.title = "选择要配置的应用"
    openPanel.prompt = "选择"
    openPanel.allowedContentTypes = [.applicationBundle]
    openPanel.canChooseFiles = true
    openPanel.canChooseDirectories = false
    openPanel.allowsMultipleSelection = false
    guard openPanel.runModal() == .OK, let url = openPanel.url else {
      return
    }
    guard let bundle = Bundle(url: url),
          let appID = bundle.bundleIdentifier,
          !appID.isEmpty else {
      showAlert(title: "无法读取应用标识", message: "所选项目不是包含有效 Bundle ID 的应用。")
      return
    }
    let name = Self.applicationName(bundle: bundle, url: url)
    promptForMode(appName: name, title: "添加应用输入规则") { [weak self] mode in
      guard let self, let mode else {
        return
      }
      RimeFlowAppRulesStore.shared.setRule(mode, for: appID, displayName: name)
      self.statusLabel.stringValue = "已为「\(name)」设置：\(mode.title)。"
      self.refresh()
    }
    refresh()
  }

  @objc private func ruleModeChanged(_ sender: NSSegmentedControl) {
    guard entries.indices.contains(sender.tag) else {
      return
    }
    let entry = entries[sender.tag]
    let mode: RimeFlowAppInputMode?
    switch sender.selectedSegment {
    case 1:
      mode = .chinese
    case 2:
      mode = .english
    default:
      mode = nil
    }
    RimeFlowAppRulesStore.shared.setRule(mode, for: entry.appID, displayName: entry.displayName)
    if let mode {
      statusLabel.stringValue = "「\(entry.displayName)」的规则已设为：\(mode.title)。"
    } else {
      statusLabel.stringValue = "「\(entry.displayName)」已改为跟随全局默认。"
    }
    refresh()
  }

  @objc private func clearManualOverride(_ sender: NSButton) {
    guard entries.indices.contains(sender.tag) else {
      return
    }
    let entry = entries[sender.tag]
    RimeFlowAppRulesStore.shared.clearOverride(for: entry.appID)
    statusLabel.stringValue = "已清除「\(entry.displayName)」的手动选择记录。"
    refresh()
  }

  @objc private func removeApplicationRule(_ sender: NSButton) {
    guard entries.indices.contains(sender.tag) else {
      return
    }
    let entry = entries[sender.tag]
    RimeFlowAppRulesStore.shared.removeAppRule(for: entry.appID)
    statusLabel.stringValue = "已删除「\(entry.displayName)」的规则和手动记录。"
    refresh()
  }

  @objc private func closePanel() {
    panel.close()
  }

  private func promptForMode(
    appName: String,
    title: String,
    completion: @escaping (RimeFlowAppInputMode?) -> Void
  ) {
    let alert = NSAlert()
    alert.messageText = title
    alert.informativeText = "为「\(appName)」选择进入时使用的输入模式："
    alert.addButton(withTitle: "确定")
    alert.addButton(withTitle: "取消")

    let accessory = NSView(frame: NSRect(x: 0, y: 0, width: 280, height: 30))
    let popup = NSPopUpButton(frame: NSRect(x: 100, y: 1, width: 180, height: 28), pullsDown: false)
    popup.addItems(withTitles: RimeFlowAppInputMode.allCases.map(\.title))
    accessory.addSubview(popup)
    alert.accessoryView = accessory

    guard alert.runModal() == .alertFirstButtonReturn else {
      completion(nil)
      return
    }
    let modes = RimeFlowAppInputMode.allCases
    let index = popup.indexOfSelectedItem
    completion(modes.indices.contains(index) ? modes[index] : .chinese)
  }

  private func showAlert(title: String, message: String) {
    let alert = NSAlert()
    alert.messageText = title
    alert.informativeText = message
    alert.addButton(withTitle: "好")
    alert.runModal()
  }

  private func resolveCandidate(_ suggestedBundleIdentifier: String?) -> (id: String, name: String)? {
    let ownBundleID = Bundle.main.bundleIdentifier
    if let appID = suggestedBundleIdentifier, !appID.isEmpty, appID != ownBundleID {
      let running = NSWorkspace.shared.runningApplications.first(where: { $0.bundleIdentifier == appID })
      let name = running?.localizedName ?? RimeFlowAppRulesStore.applicationDisplayName(appID) ?? appID
      return (appID, name)
    }
    if let app = NSWorkspace.shared.frontmostApplication,
       let appID = app.bundleIdentifier,
       appID != ownBundleID {
      return (appID, app.localizedName ?? RimeFlowAppRulesStore.applicationDisplayName(appID) ?? appID)
    }
    return nil
  }

  private static func applicationName(bundle: Bundle, url: URL) -> String {
    if let name = bundle.localizedInfoDictionary?["CFBundleDisplayName"] as? String, !name.isEmpty {
      return name
    }
    if let name = bundle.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String, !name.isEmpty {
      return name
    }
    if let name = bundle.object(forInfoDictionaryKey: "CFBundleName") as? String, !name.isEmpty {
      return name
    }
    return url.deletingPathExtension().lastPathComponent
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

private final class FlippedView: NSView {
  override var isFlipped: Bool {
    true
  }
}
