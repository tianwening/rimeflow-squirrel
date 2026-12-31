import AppKit
import UniformTypeIdentifiers

final class RimeFlowRulesSettingsPage: NSObject, RimeFlowSettingsPage, NSSearchFieldDelegate {
  let view: NSView

  private let root = RimeFlowSettingsFlippedView(frame: .zero)
  private let scrollView = NSScrollView(frame: .zero)
  private let listDocument = RimeFlowSettingsFlippedView(frame: .zero)
  private let enabledSwitch = NSSwitch(frame: .zero)
  private let defaultPopup = NSPopUpButton(frame: .zero, pullsDown: false)
  private let searchField = NSSearchField(frame: .zero)
  private let addCurrentButton = NSButton(title: "添加当前应用", target: nil, action: nil)
  private let chooseApplicationButton = NSButton(title: "选择应用…", target: nil, action: nil)
  private let clearSearchButton = NSButton(title: "清除搜索", target: nil, action: nil)
  private let statusLabel = rimeFlowSettingsLabel(
    "规则自动保存并即时生效。",
    size: 11.5,
    color: RimeFlowSettingsStyle.secondaryText
  )
  private let enabledCard = RimeFlowSettingsCardView(frame: .zero)
  private let listCard = RimeFlowSettingsCardView(frame: .zero)
  private var entries: [RimeFlowAppRuleEntry] = []
  private var filteredEntries: [RimeFlowAppRuleEntry] = []
  private var currentCandidate: (id: String, name: String)?
  private var suggestedBundleIdentifier: String?
  private var searchText = ""
  private var lastWidth: CGFloat = 0
  private var lastHeight: CGFloat = 0

  override init() {
    view = root
    super.init()
    build()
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

  func setSuggestedBundleIdentifier(_ identifier: String?) {
    suggestedBundleIdentifier = identifier
    if let candidate = resolveCandidate(identifier) {
      currentCandidate = candidate
    }
  }

  func didBecomeVisible() {
    if suggestedBundleIdentifier == nil, currentCandidate == nil {
      currentCandidate = resolveCandidate(nil)
    }
    refresh()
  }

  func willCloseWindow() {}

  private func build() {
    root.onLayout = { [weak self] in
      self?.layoutPage()
    }

    let heading = rimeFlowSettingsLabel("输入规则", size: 22, weight: .semibold)
    heading.tag = 1001
    root.addSubview(heading)
    let subtitle = rimeFlowSettingsLabel(
      "进入指定应用时自动切换中英文模式；手动切换后，以最后一次选择为准。",
      size: 12.5,
      color: RimeFlowSettingsStyle.secondaryText
    )
    subtitle.tag = 1002
    root.addSubview(subtitle)

    root.addSubview(enabledCard)
    let enabledTitle = rimeFlowSettingsLabel("启用按应用输入规则", size: 13, weight: .semibold)
    enabledTitle.frame = NSRect(x: 16, y: 20, width: 240, height: 20)
    enabledCard.addSubview(enabledTitle)
    let enabledHint = rimeFlowSettingsLabel(
      "关闭后保留全部规则，但不再自动切换；手动切换也不会记录。",
      size: 11.5,
      color: RimeFlowSettingsStyle.secondaryText
    )
    enabledHint.frame = NSRect(x: 16, y: 45, width: 500, height: 18)
    enabledCard.addSubview(enabledHint)
    enabledSwitch.target = self
    enabledSwitch.action = #selector(enabledChanged)
    enabledCard.addSubview(enabledSwitch)

    defaultPopup.addItems(withTitles: RimeFlowAppDefaultMode.allCases.map(\.title))
    defaultPopup.target = self
    defaultPopup.action = #selector(defaultModeChanged)
    enabledCard.addSubview(defaultPopup)
    let defaultLabel = rimeFlowSettingsLabel("其他应用", size: 12.5)
    defaultLabel.tag = 1003
    enabledCard.addSubview(defaultLabel)

    searchField.placeholderString = "搜索应用名称、Bundle ID 或规则"
    searchField.delegate = self
    searchField.sendsSearchStringImmediately = true
    searchField.target = self
    searchField.action = #selector(searchChanged)
    root.addSubview(searchField)

    clearSearchButton.bezelStyle = .rounded
    clearSearchButton.target = self
    clearSearchButton.action = #selector(clearSearch)
    clearSearchButton.isHidden = true
    root.addSubview(clearSearchButton)

    root.addSubview(listCard)
    let listTitle = rimeFlowSettingsLabel("已配置应用", size: 12, weight: .semibold)
    listTitle.textColor = RimeFlowSettingsStyle.secondaryText
    listTitle.frame = NSRect(x: 14, y: 12, width: 160, height: 18)
    listTitle.tag = 1004
    listCard.addSubview(listTitle)
    scrollView.borderType = .noBorder
    scrollView.drawsBackground = false
    scrollView.hasVerticalScroller = true
    scrollView.autohidesScrollers = true
    scrollView.documentView = listDocument
    listCard.addSubview(scrollView)

    addCurrentButton.bezelStyle = .rounded
    addCurrentButton.image = NSImage(systemSymbolName: "plus.app", accessibilityDescription: nil)
    addCurrentButton.imagePosition = .imageLeading
    addCurrentButton.target = self
    addCurrentButton.action = #selector(addCurrentApplication)
    root.addSubview(addCurrentButton)

    chooseApplicationButton.bezelStyle = .rounded
    chooseApplicationButton.image = NSImage(systemSymbolName: "folder", accessibilityDescription: nil)
    chooseApplicationButton.imagePosition = .imageLeading
    chooseApplicationButton.target = self
    chooseApplicationButton.action = #selector(chooseApplication)
    root.addSubview(chooseApplicationButton)

    root.addSubview(statusLabel)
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
    if let heading = root.viewWithTag(1001) {
      heading.frame = NSRect(x: margin, y: 24, width: 280, height: 28)
    }
    if let subtitle = root.viewWithTag(1002) {
      subtitle.frame = NSRect(x: margin, y: 52, width: contentWidth, height: 18)
    }

    enabledCard.frame = NSRect(x: margin, y: 82, width: contentWidth, height: 86)
    let switchWidth: CGFloat = 42
    enabledSwitch.frame = NSRect(
      x: enabledCard.bounds.width - switchWidth - 18,
      y: 16,
      width: switchWidth,
      height: 24
    )
    defaultPopup.frame = NSRect(
      x: enabledCard.bounds.width - 210,
      y: 49,
      width: 190,
      height: 28
    )
    if let defaultLabel = enabledCard.viewWithTag(1003) {
      defaultLabel.frame = NSRect(
        x: max(16, enabledCard.bounds.width - 292),
        y: 55,
        width: 76,
        height: 18
      )
    }

    searchField.frame = NSRect(x: margin, y: 180, width: contentWidth - 88, height: 28)
    clearSearchButton.frame = NSRect(x: width - margin - 78, y: 179, width: 78, height: 30)
    listCard.frame = NSRect(x: margin, y: 220, width: contentWidth, height: max(120, height - 220 - 86))
    let listWidth = max(220, listCard.bounds.width - 16)
    scrollView.frame = NSRect(x: 8, y: 36, width: listCard.bounds.width - 16, height: max(60, listCard.bounds.height - 44))
    rebuildRows(width: listWidth)

    addCurrentButton.frame = NSRect(x: margin, y: height - 54, width: 136, height: 30)
    chooseApplicationButton.frame = NSRect(x: margin + 146, y: height - 54, width: 110, height: 30)
    statusLabel.frame = NSRect(
      x: margin + 270,
      y: height - 48,
      width: max(80, width - margin - 270),
      height: 18
    )
  }

  private func refresh() {
    let store = RimeFlowAppRulesStore.shared
    enabledSwitch.state = store.enabled ? .on : .off
    if let index = RimeFlowAppDefaultMode.allCases.firstIndex(of: store.defaultMode) {
      defaultPopup.selectItem(at: index)
    }
    defaultPopup.isEnabled = store.enabled
    addCurrentButton.isEnabled = currentCandidate != nil
    if let currentCandidate {
      addCurrentButton.toolTip = "添加「\(currentCandidate.name)」（\(currentCandidate.id)）"
    } else {
      addCurrentButton.toolTip = "当前没有可添加的前台应用"
    }
    entries = store.entries()
    applyFilter()
  }

  private func applyFilter() {
    let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
    if query.isEmpty {
      filteredEntries = entries
    } else {
      filteredEntries = entries.filter { entry in
        entry.displayName.localizedCaseInsensitiveContains(query)
          || entry.appID.localizedCaseInsensitiveContains(query)
          || (entry.ruleMode?.title.localizedCaseInsensitiveContains(query) ?? false)
          || (entry.overrideMode?.title.localizedCaseInsensitiveContains(query) ?? false)
      }
    }
    clearSearchButton.isHidden = query.isEmpty
    let width = max(220, listCard.bounds.width - 16)
    rebuildRows(width: width)
  }

  private func rebuildRows(width: CGFloat) {
    listDocument.subviews.forEach { $0.removeFromSuperview() }
    let rowHeight: CGFloat = 66
    let empty = filteredEntries.isEmpty
    let documentHeight = max(
      scrollView.contentSize.height,
      max(1, CGFloat(max(filteredEntries.count, 1))) * rowHeight
    )
    listDocument.frame = NSRect(x: 0, y: 0, width: width, height: documentHeight)

    if empty {
      let emptyTitle: String
      let emptyDetail: String
      if entries.isEmpty {
        emptyTitle = "尚未配置应用规则"
        emptyDetail = "点击下方「添加当前应用」或「选择应用…」创建规则。"
      } else {
        emptyTitle = "没有匹配的应用"
        emptyDetail = "请尝试其他名称、Bundle ID 或模式。"
      }
      let title = rimeFlowSettingsLabel(
        emptyTitle,
        size: 13.5,
        weight: .semibold,
        color: RimeFlowSettingsStyle.secondaryText
      )
      title.alignment = .center
      title.frame = NSRect(x: 24, y: 74, width: width - 48, height: 20)
      listDocument.addSubview(title)
      let detail = rimeFlowSettingsLabel(
        emptyDetail,
        size: 11.5,
        color: RimeFlowSettingsStyle.secondaryText
      )
      detail.alignment = .center
      detail.frame = NSRect(x: 24, y: 98, width: width - 48, height: 18)
      listDocument.addSubview(detail)
      return
    }

    for (index, entry) in filteredEntries.enumerated() {
      let row = RimeFlowRuleRowView(
        frame: NSRect(x: 0, y: CGFloat(index) * rowHeight, width: width, height: rowHeight),
        entry: entry,
        index: index,
        target: self
      )
      listDocument.addSubview(row)
      if index < filteredEntries.count - 1 {
        let divider = NSView(frame: NSRect(
          x: 58,
          y: rowHeight - 1,
          width: width - 72,
          height: 1
        ))
        divider.wantsLayer = true
        divider.layer?.backgroundColor = RimeFlowSettingsStyle.hairline.cgColor
        divider.autoresizingMask = [.width]
        listDocument.addSubview(divider)
      }
    }
    scrollView.contentView.scroll(to: .zero)
    scrollView.reflectScrolledClipView(scrollView.contentView)
  }

  private func showStatus(_ text: String, error: Bool = false) {
    statusLabel.stringValue = text
    statusLabel.textColor = error
      ? RimeFlowSettingsStyle.destructive
      : RimeFlowSettingsStyle.secondaryText
  }

  private func reportPersistence(_ success: Bool, successText: String, failureText: String) {
    if success {
      showStatus(successText)
      refresh()
    } else {
      refresh()
      showStatus(failureText, error: true)
      let alert = NSAlert()
      alert.alertStyle = .warning
      alert.messageText = "保存输入规则失败"
      alert.informativeText = "系统未能写入应用规则偏好。请检查磁盘空间后重试；当前页面已恢复到上次保存的状态。"
      alert.addButton(withTitle: "好")
      if let window = root.window {
        alert.beginSheetModal(for: window)
      } else {
        alert.runModal()
      }
    }
  }

  @objc private func enabledChanged() {
    let enabled = enabledSwitch.state == .on
    let success = RimeFlowAppRulesStore.shared.setEnabled(enabled)
    reportPersistence(
      success,
      successText: enabled ? "已启用按应用输入规则。" : "已停用按应用输入规则；已保存的规则仍会保留。",
      failureText: "保存开关失败，规则未改变。"
    )
  }

  @objc private func defaultModeChanged() {
    let modes = RimeFlowAppDefaultMode.allCases
    let index = defaultPopup.indexOfSelectedItem
    guard modes.indices.contains(index) else {
      return
    }
    let mode = modes[index]
    let success = RimeFlowAppRulesStore.shared.setDefaultMode(mode)
    reportPersistence(
      success,
      successText: "未配置应用时已设为：\(mode.title)。",
      failureText: "保存默认模式失败，设置未改变。"
    )
  }

  @objc private func searchChanged() {
    searchText = searchField.stringValue
    applyFilter()
  }

  @objc private func clearSearch() {
    searchField.stringValue = ""
    searchText = ""
    applyFilter()
  }

  @objc private func applicationDidActivate(_ notification: Notification) {
    guard let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
          let bundleID = app.bundleIdentifier,
          bundleID != Bundle.main.bundleIdentifier else {
      return
    }
    currentCandidate = (
      bundleID,
      app.localizedName ?? RimeFlowAppRulesStore.applicationDisplayName(bundleID) ?? bundleID
    )
    suggestedBundleIdentifier = nil
    if view.window?.isVisible == true {
      refresh()
    }
  }

  @objc private func addCurrentApplication() {
    guard let candidate = currentCandidate else {
      showStatus("当前没有可添加的前台应用。", error: true)
      return
    }
    promptForMode(appName: candidate.name, title: "添加应用输入规则") { [weak self] mode in
      guard let self, let mode else {
        return
      }
      let success = RimeFlowAppRulesStore.shared.setRule(
        mode,
        for: candidate.id,
        displayName: candidate.name
      )
      self.reportPersistence(
        success,
        successText: "已为「\(candidate.name)」设置：\(mode.title)。",
        failureText: "添加规则失败，未保存任何更改。"
      )
    }
  }

  @objc private func chooseApplication() {
    let panel = NSOpenPanel()
    panel.title = "选择要配置的应用"
    panel.prompt = "选择"
    panel.allowedContentTypes = [.applicationBundle]
    panel.canChooseFiles = true
    panel.canChooseDirectories = false
    panel.allowsMultipleSelection = false
    guard panel.runModal() == .OK, let url = panel.url else {
      return
    }
    guard let bundle = Bundle(url: url),
          let appID = bundle.bundleIdentifier,
          !appID.isEmpty else {
      let alert = NSAlert()
      alert.messageText = "无法读取应用标识"
      alert.informativeText = "所选项目不是包含有效 Bundle ID 的应用。"
      alert.addButton(withTitle: "好")
      alert.runModal()
      return
    }
    let name = Self.applicationName(bundle: bundle, url: url)
    promptForMode(appName: name, title: "添加应用输入规则") { [weak self] mode in
      guard let self, let mode else {
        return
      }
      let success = RimeFlowAppRulesStore.shared.setRule(
        mode,
        for: appID,
        displayName: name
      )
      self.reportPersistence(
        success,
        successText: "已为「\(name)」设置：\(mode.title)。",
        failureText: "添加规则失败，未保存任何更改。"
      )
    }
  }

  @objc fileprivate func ruleModeChanged(_ sender: NSSegmentedControl) {
    guard filteredEntries.indices.contains(sender.tag) else {
      return
    }
    let entry = filteredEntries[sender.tag]
    let mode: RimeFlowAppInputMode?
    switch sender.selectedSegment {
    case 1:
      mode = .chinese
    case 2:
      mode = .english
    default:
      mode = nil
    }
    let success = RimeFlowAppRulesStore.shared.setRule(
      mode,
      for: entry.appID,
      displayName: entry.displayName
    )
    reportPersistence(
      success,
      successText: mode.map { "「\(entry.displayName)」的规则已设为：\($0.title)。" }
        ?? "「\(entry.displayName)」已改为跟随全局默认。",
      failureText: "保存规则失败，设置未改变。"
    )
  }

  @objc fileprivate func clearManualOverride(_ sender: NSButton) {
    guard filteredEntries.indices.contains(sender.tag) else {
      return
    }
    let entry = filteredEntries[sender.tag]
    let success = RimeFlowAppRulesStore.shared.clearOverride(for: entry.appID)
    reportPersistence(
      success,
      successText: "已清除「\(entry.displayName)」的手动选择记录。",
      failureText: "清除手动记录失败。"
    )
  }

  @objc fileprivate func removeApplicationRule(_ sender: NSButton) {
    guard filteredEntries.indices.contains(sender.tag) else {
      return
    }
    let entry = filteredEntries[sender.tag]
    let alert = NSAlert()
    alert.alertStyle = .warning
    alert.messageText = "移除「\(entry.displayName)」的输入规则？"
    alert.informativeText = "将同时删除该应用的规则与手动选择记录；应用本身不会受到影响。"
    alert.addButton(withTitle: "移除")
    alert.addButton(withTitle: "取消")
    guard alert.runModal() == .alertFirstButtonReturn else {
      return
    }
    let success = RimeFlowAppRulesStore.shared.removeAppRule(for: entry.appID)
    reportPersistence(
      success,
      successText: "已移除「\(entry.displayName)」的规则和手动记录。",
      failureText: "移除规则失败，规则仍然保留。"
    )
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

  private func resolveCandidate(_ suggested: String?) -> (id: String, name: String)? {
    let own = Bundle.main.bundleIdentifier
    if let suggested, !suggested.isEmpty, suggested != own {
      let running = NSWorkspace.shared.runningApplications.first(where: {
        $0.bundleIdentifier == suggested
      })
      return (
        suggested,
        running?.localizedName
          ?? RimeFlowAppRulesStore.applicationDisplayName(suggested)
          ?? suggested
      )
    }
    if let app = NSWorkspace.shared.frontmostApplication,
       let bundleID = app.bundleIdentifier,
       bundleID != own {
      return (
        bundleID,
        app.localizedName
          ?? RimeFlowAppRulesStore.applicationDisplayName(bundleID)
          ?? bundleID
      )
    }
    return nil
  }

  private static func applicationName(bundle: Bundle, url: URL) -> String {
    for key in ["CFBundleDisplayName", "CFBundleName"] {
      if let value = bundle.localizedInfoDictionary?[key] as? String, !value.isEmpty {
        return value
      }
      if let value = bundle.object(forInfoDictionaryKey: key) as? String, !value.isEmpty {
        return value
      }
    }
    return url.deletingPathExtension().lastPathComponent
  }
}

private final class RimeFlowRuleRowView: RimeFlowSettingsFlippedView {
  init(
    frame: NSRect,
    entry: RimeFlowAppRuleEntry,
    index: Int,
    target: RimeFlowRulesSettingsPage
  ) {
    super.init(frame: frame)
    let icon = NSImageView(frame: NSRect(x: 14, y: 16, width: 32, height: 32))
    if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: entry.appID) {
      icon.image = NSWorkspace.shared.icon(forFile: url.path)
    } else {
      icon.image = NSImage(systemSymbolName: "app.dashed", accessibilityDescription: nil)
      icon.contentTintColor = RimeFlowSettingsStyle.secondaryText
    }
    addSubview(icon)

    let name = rimeFlowSettingsLabel(entry.displayName, size: 13, weight: .medium)
    name.frame = NSRect(x: 56, y: 13, width: max(120, bounds.width - 490), height: 18)
    addSubview(name)
    let identifier = rimeFlowSettingsLabel(
      entry.appID,
      size: 10.5,
      color: RimeFlowSettingsStyle.secondaryText
    )
    identifier.font = NSFont.monospacedSystemFont(ofSize: 10.5, weight: .regular)
    identifier.frame = NSRect(x: 56, y: 34, width: max(120, bounds.width - 490), height: 16)
    addSubview(identifier)

    if let overrideMode = entry.overrideMode {
      let badge = rimeFlowSettingsLabel(
        "手动·\(overrideMode.title)",
        size: 10.5,
        color: .systemOrange
      )
      badge.alignment = .right
      badge.frame = NSRect(x: max(230, bounds.width - 470), y: 24, width: 74, height: 16)
      addSubview(badge)
      let clear = NSButton(
        title: "清除",
        target: target,
        action: #selector(RimeFlowRulesSettingsPage.clearManualOverride(_:))
      )
      clear.bezelStyle = .rounded
      clear.controlSize = .small
      clear.tag = index
      clear.frame = NSRect(x: bounds.width - 310, y: 19, width: 52, height: 26)
      clear.toolTip = "清除手动选择记录"
      addSubview(clear)
    }

    let mode = NSSegmentedControl(
      labels: ["默认", "中文", "英文"],
      trackingMode: .selectOne,
      target: target,
      action: #selector(RimeFlowRulesSettingsPage.ruleModeChanged(_:))
    )
    mode.tag = index
    mode.frame = NSRect(x: max(210, bounds.width - 252), y: 18, width: 158, height: 28)
    if let ruleMode = entry.ruleMode {
      mode.selectedSegment = ruleMode == .chinese ? 1 : 2
    } else {
      mode.selectedSegment = 0
    }
    addSubview(mode)

    let remove = NSButton(
      image: NSImage(systemSymbolName: "trash", accessibilityDescription: "移除规则") ?? NSImage(),
      target: target,
      action: #selector(RimeFlowRulesSettingsPage.removeApplicationRule(_:))
    )
    remove.bezelStyle = .rounded
    remove.controlSize = .small
    remove.tag = index
    remove.frame = NSRect(x: bounds.width - 82, y: 19, width: 66, height: 26)
    remove.toolTip = "移除规则与手动记录"
    addSubview(remove)
  }

  required init?(coder: NSCoder) {
    fatalError("init(coder:) has not been implemented")
  }
}
