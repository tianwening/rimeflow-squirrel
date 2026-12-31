import AppKit

final class RimeFlowDictionaryWindowController: NSObject, NSWindowDelegate {
  static let shared = RimeFlowDictionaryWindowController()

  private static let panelSize = NSSize(width: 820, height: 780)
  private static let listWidth: CGFloat = 756
  private static let groupHeaderHeight: CGFloat = 88
  private static let sectionHeaderHeight: CGFloat = 34
  private static let rowHeight: CGFloat = 64

  private let panel: NSPanel
  private let summaryCountLabel = NSTextField(labelWithString: "")
  private let summaryDetailLabel = NSTextField(labelWithString: "")
  private let listScrollView = NSScrollView(frame: .zero)
  private let listDocumentView = RimeFlowDictionaryListDocumentView(frame: .zero)
  private let policyLabel = NSTextField(wrappingLabelWithString: "")
  private let statusLabel = NSTextField(labelWithString: "")
  private let openFolderButton = NSButton(title: "打开词库目录", target: nil, action: nil)
  private let closeButton = NSButton(title: "关闭", target: nil, action: nil)

  private var catalog: RimeFlowDictionaryCatalog?
  private var enabledIDs: Set<String> = []
  private var expandedGroupIDs: Set<String> = []
  private var unmanagedOverride = false
  private var hasPositionedPanel = false
  private var hasInitializedExpansion = false
  private var pendingDeployment: DispatchWorkItem?

  private override init() {
    let panel = NSPanel(
      contentRect: NSRect(origin: .zero, size: Self.panelSize),
      styleMask: [.titled, .closable],
      backing: .buffered,
      defer: false
    )
    panel.title = "RimeFlow · 词库管理"
    panel.isReleasedWhenClosed = false
    panel.backgroundColor = .windowBackgroundColor
    self.panel = panel
    super.init()
    panel.delegate = self
    setupViews()
  }

  func present() {
    refreshFromStore()
    positionPanelIfNeeded()
    NSApp.activate(ignoringOtherApps: true)
    panel.makeKeyAndOrderFront(nil)
  }

  private func setupViews() {
    let contentView = RimeFlowDictionaryContentView(
      frame: NSRect(origin: .zero, size: Self.panelSize)
    )
    panel.contentView = contentView

    let headerIcon = RimeFlowHeaderIconView(
      symbolName: "books.vertical.fill",
      tint: .controlAccentColor
    )
    headerIcon.frame = NSRect(x: 24, y: 18, width: 38, height: 38)
    contentView.addSubview(headerIcon)

    let heading = NSTextField(labelWithString: "词库管理")
    heading.frame = NSRect(x: 74, y: 16, width: 220, height: 22)
    heading.font = NSFont.systemFont(ofSize: 17, weight: .semibold)
    contentView.addSubview(heading)

    let intro = NSTextField(
      labelWithString: "基础字词始终启用。按分组或分类选择扩展词典，总开关会全选该分组，不影响个人用户词库和同步快照。"
    )
    intro.frame = NSRect(x: 74, y: 39, width: 718, height: 18)
    intro.font = NSFont.systemFont(ofSize: 12)
    intro.textColor = .secondaryLabelColor
    contentView.addSubview(intro)

    let summaryCard = RimeFlowCardView(frame: NSRect(x: 24, y: 74, width: 772, height: 72))
    contentView.addSubview(summaryCard)

    let sourceTitle = NSTextField(labelWithString: "雾凇拼音")
    sourceTitle.frame = NSRect(x: 18, y: 13, width: 180, height: 20)
    sourceTitle.font = NSFont.systemFont(ofSize: 14, weight: .semibold)
    summaryCard.addSubview(sourceTitle)

    let sourceBadge = RimeFlowBadgeView(title: "随行云笺内置", tint: .controlAccentColor)
    sourceBadge.frame = NSRect(x: 96, y: 11, width: 98, height: 22)
    summaryCard.addSubview(sourceBadge)

    summaryCountLabel.frame = NSRect(x: 18, y: 38, width: 470, height: 18)
    summaryCountLabel.font = NSFont.systemFont(ofSize: 12, weight: .medium)
    summaryCard.addSubview(summaryCountLabel)

    summaryDetailLabel.frame = NSRect(x: 500, y: 38, width: 254, height: 18)
    summaryDetailLabel.font = NSFont.systemFont(ofSize: 11.5)
    summaryDetailLabel.textColor = .secondaryLabelColor
    summaryDetailLabel.alignment = .right
    summaryCard.addSubview(summaryDetailLabel)

    let sectionLabel = NSTextField(labelWithString: "扩展词库")
    sectionLabel.frame = NSRect(x: 28, y: 160, width: 120, height: 16)
    sectionLabel.font = NSFont.systemFont(ofSize: 11.5, weight: .semibold)
    sectionLabel.textColor = .secondaryLabelColor
    contentView.addSubview(sectionLabel)

    listScrollView.frame = NSRect(x: 24, y: 182, width: 772, height: 452)
    listScrollView.borderType = .noBorder
    listScrollView.hasVerticalScroller = true
    listScrollView.autohidesScrollers = true
    listScrollView.drawsBackground = false
    listScrollView.documentView = listDocumentView
    contentView.addSubview(listScrollView)

    let policyCard = RimeFlowCardView(frame: NSRect(x: 24, y: 648, width: 772, height: 58))
    contentView.addSubview(policyCard)

    let infoIcon = NSImageView(frame: NSRect(x: 16, y: 17, width: 20, height: 20))
    infoIcon.image = NSImage(
      systemSymbolName: "checkmark.shield",
      accessibilityDescription: nil
    )
    infoIcon.contentTintColor = .secondaryLabelColor
    policyCard.addSubview(infoIcon)

    policyLabel.frame = NSRect(x: 47, y: 10, width: 704, height: 38)
    policyLabel.font = NSFont.systemFont(ofSize: 11.5)
    policyLabel.textColor = .secondaryLabelColor
    policyLabel.maximumNumberOfLines = 2
    policyLabel.stringValue =
      "所有扩展来自固定提交并通过内容校验。开关只改写用户目录中的受管 rime_ice.dict.yaml，不改个人词库和 Rime 同步快照。"
    policyCard.addSubview(policyLabel)

    let footerSeparator = NSBox(frame: NSRect(x: 24, y: 720, width: 772, height: 1))
    footerSeparator.boxType = .separator
    contentView.addSubview(footerSeparator)

    openFolderButton.frame = NSRect(x: 24, y: 735, width: 132, height: 30)
    openFolderButton.bezelStyle = .rounded
    openFolderButton.image = NSImage(systemSymbolName: "folder", accessibilityDescription: nil)
    openFolderButton.imagePosition = .imageLeading
    openFolderButton.target = self
    openFolderButton.action = #selector(openDictionaryDirectory)
    contentView.addSubview(openFolderButton)

    statusLabel.frame = NSRect(x: 172, y: 742, width: 534, height: 16)
    statusLabel.font = NSFont.systemFont(ofSize: 11)
    statusLabel.textColor = .secondaryLabelColor
    statusLabel.lineBreakMode = .byTruncatingTail
    contentView.addSubview(statusLabel)

    closeButton.frame = NSRect(x: 714, y: 735, width: 82, height: 30)
    closeButton.bezelStyle = .rounded
    closeButton.keyEquivalent = "\u{1b}"
    closeButton.target = self
    closeButton.action = #selector(closePanel)
    contentView.addSubview(closeButton)
  }

  private func refreshFromStore() {
    do {
      let store = RimeFlowDictionaryRuntime.shared.store
      let loadedCatalog = try store.loadCatalog()
      catalog = loadedCatalog
      enabledIDs = try store.loadEnabledIDs()
      unmanagedOverride = store.hasUnmanagedOverride()
      if !hasInitializedExpansion {
        expandedGroupIDs = Set(
          loadedCatalog.groups.filter(\.defaultExpanded).map(\.id)
        )
        hasInitializedExpansion = true
      }
      rebuildList(preservingScroll: false)
      updateSummary()
      if unmanagedOverride {
        statusLabel.stringValue = "检测到个人词库覆盖文件，已暂停自动管理。"
        statusLabel.textColor = .systemOrange
      } else if pendingDeployment == nil {
        statusLabel.stringValue = "更改后会自动重新部署词库。"
        statusLabel.textColor = .secondaryLabelColor
      }
    } catch {
      catalog = nil
      enabledIDs = []
      expandedGroupIDs = []
      hasInitializedExpansion = false
      rebuildList(preservingScroll: false)
      summaryCountLabel.stringValue = "无法读取内置词库目录"
      summaryDetailLabel.stringValue = ""
      statusLabel.stringValue = error.localizedDescription
      statusLabel.textColor = .systemRed
    }
  }

  private func rebuildList(preservingScroll: Bool) {
    let previousOrigin = listScrollView.contentView.bounds.origin
    listDocumentView.subviews.forEach { $0.removeFromSuperview() }

    guard let catalog, !catalog.groups.isEmpty else {
      listDocumentView.frame = NSRect(
        x: 0,
        y: 0,
        width: Self.listWidth,
        height: listScrollView.contentSize.height
      )
      let empty = NSTextField(labelWithString: "当前版本没有可选扩展词库。")
      empty.frame = NSRect(x: 20, y: 180, width: Self.listWidth - 40, height: 20)
      empty.alignment = .center
      empty.textColor = .secondaryLabelColor
      listDocumentView.addSubview(empty)
      return
    }

    let itemsByID = catalog.optionalItemsByID
    var y: CGFloat = 0
    for group in catalog.groups {
      let groupView = RimeFlowDictionaryGroupHeaderView(
        group: group,
        enabledIDs: enabledIDs,
        expanded: expandedGroupIDs.contains(group.id),
        disabled: unmanagedOverride
      )
      groupView.frame = NSRect(
        x: 0,
        y: y,
        width: Self.listWidth,
        height: Self.groupHeaderHeight
      )
      groupView.onToggle = { [weak self] groupID, enabled in
        self?.setScope(groupID: groupID, enabled: enabled)
      }
      groupView.onDisclosure = { [weak self] groupID in
        self?.toggleExpansion(groupID: groupID)
      }
      listDocumentView.addSubview(groupView)
      y += Self.groupHeaderHeight

      guard expandedGroupIDs.contains(group.id) else {
        addDivider(at: y)
        y += 1
        continue
      }

      for section in group.sections {
        let sectionView = RimeFlowDictionarySectionHeaderView(
          groupID: group.id,
          section: section,
          enabledIDs: enabledIDs,
          disabled: unmanagedOverride
        )
        sectionView.frame = NSRect(
          x: 0,
          y: y,
          width: Self.listWidth,
          height: Self.sectionHeaderHeight
        )
        sectionView.onToggle = { [weak self] groupID, sectionID, enabled in
          self?.setScope(groupID: groupID, sectionID: sectionID, enabled: enabled)
        }
        listDocumentView.addSubview(sectionView)
        y += Self.sectionHeaderHeight

        for itemID in section.itemIDs {
          guard let item = itemsByID[itemID] else {
            continue
          }
          let row = RimeFlowDictionaryRowView(
            item: item,
            enabled: enabledIDs.contains(item.id),
            disabled: unmanagedOverride
          )
          row.frame = NSRect(
            x: 0,
            y: y,
            width: Self.listWidth,
            height: Self.rowHeight
          )
          row.onToggle = { [weak self] identifier, enabled in
            self?.setDictionary(identifier, enabled: enabled)
          }
          listDocumentView.addSubview(row)
          y += Self.rowHeight
          addDivider(at: y, leadingInset: 44)
          y += 1
        }
      }
      addDivider(at: y)
      y += 1
    }

    let documentHeight = max(y, listScrollView.contentSize.height)
    listDocumentView.frame = NSRect(
      x: 0,
      y: 0,
      width: Self.listWidth,
      height: documentHeight
    )
    listDocumentView.needsDisplay = true
    if preservingScroll {
      let maximumY = max(0, documentHeight - listScrollView.contentSize.height)
      let clampedOrigin = NSPoint(
        x: 0,
        y: min(previousOrigin.y, maximumY)
      )
      listScrollView.contentView.scroll(to: clampedOrigin)
      listScrollView.reflectScrolledClipView(listScrollView.contentView)
    } else {
      listScrollView.contentView.scroll(to: .zero)
      listScrollView.reflectScrolledClipView(listScrollView.contentView)
    }
  }

  private func addDivider(at y: CGFloat, leadingInset: CGFloat = 0) {
    let divider = NSBox(
      frame: NSRect(
        x: leadingInset,
        y: y,
        width: Self.listWidth - leadingInset,
        height: 1
      )
    )
    divider.boxType = .separator
    listDocumentView.addSubview(divider)
  }

  private func updateSummary() {
    guard let catalog else {
      return
    }
    let activeItems = catalog.optionalItems.filter { enabledIDs.contains($0.id) }
    let activeBytes = catalog.fixedImports.reduce(0) { $0 + ($1.sizeBytes ?? 0) }
      + activeItems.reduce(0) { $0 + ($1.sizeBytes ?? 0) }
    let formatter = ByteCountFormatter()
    formatter.countStyle = .file
    formatter.allowedUnits = [.useKB, .useMB]
    summaryCountLabel.stringValue =
      "已启用 \(activeItems.count) / \(catalog.optionalItems.count) 项 · 当前词库约 \(formatter.string(fromByteCount: Int64(activeBytes)))"
    summaryDetailLabel.stringValue = unmanagedOverride
      ? "自动管理已暂停"
      : "总开关即全选本组分类"
  }

  private func setScope(groupID: String, enabled: Bool) {
    guard let catalog,
          let updated = catalog.toggling(
            groupID: groupID,
            enabled: enabled,
            in: enabledIDs
          )
    else {
      return
    }
    let title = catalog.groups.first(where: { $0.id == groupID })?.title ?? groupID
    applySelection(updated, status: "已\(enabled ? "启用" : "停用")「\(title)」全部分类，正在重新部署词库…")
  }

  private func setScope(groupID: String, sectionID: String, enabled: Bool) {
    guard let catalog,
          let updated = catalog.toggling(
            groupID: groupID,
            sectionID: sectionID,
            enabled: enabled,
            in: enabledIDs
          )
    else {
      return
    }
    let title = catalog.groups
      .first(where: { $0.id == groupID })?
      .sections.first(where: { $0.id == sectionID })?
      .title ?? sectionID
    applySelection(updated, status: "已\(enabled ? "启用" : "停用")「\(title)」分类，正在重新部署词库…")
  }

  private func setDictionary(_ identifier: String, enabled: Bool) {
    guard let catalog else {
      return
    }
    var updated = enabledIDs
    if enabled {
      updated.insert(identifier)
    } else {
      updated.remove(identifier)
    }
    let title = catalog.optionalItems.first(where: { $0.id == identifier })?.title
      ?? identifier
    applySelection(updated, status: "已\(enabled ? "启用" : "停用")「\(title)」，正在重新部署词库…")
  }

  private func applySelection(_ updated: Set<String>, status: String) {
    guard !unmanagedOverride else {
      return
    }
    do {
      try RimeFlowDictionaryRuntime.shared.store.apply(enabledIDs: updated)
      enabledIDs = updated
      rebuildList(preservingScroll: true)
      updateSummary()
      statusLabel.stringValue = status
      statusLabel.textColor = .secondaryLabelColor
      scheduleDeployment()
    } catch {
      refreshFromStore()
      presentError(error, title: "更新词库设置失败")
    }
  }

  private func toggleExpansion(groupID: String) {
    if expandedGroupIDs.contains(groupID) {
      expandedGroupIDs.remove(groupID)
    } else {
      expandedGroupIDs.insert(groupID)
    }
    rebuildList(preservingScroll: true)
  }

  private func scheduleDeployment() {
    pendingDeployment?.cancel()
    let work = DispatchWorkItem { [weak self] in
      guard let self else {
        return
      }
      pendingDeployment = nil
      NSApp.squirrelAppDelegate.deploy()
      statusLabel.stringValue = "词库设置已保存并触发重新部署。"
    }
    pendingDeployment = work
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.25, execute: work)
  }

  @objc private func openDictionaryDirectory() {
    let directory = RimeFlowDictionaryRuntime.shared.store.userDirectory
    try? FileManager.default.createDirectory(
      at: directory,
      withIntermediateDirectories: true
    )
    NSWorkspace.shared.open(directory)
  }

  @objc private func closePanel() {
    panel.close()
  }

  private func positionPanelIfNeeded() {
    if hasPositionedPanel {
      if !Self.isFrameVisible(panel.frame),
         let screen = Self.preferredBuiltInScreen() {
        center(panel, on: screen)
      }
      return
    }
    hasPositionedPanel = true
    if panel.setFrameUsingName("RimeFlowDictionaryWindow"),
       Self.isFrameVisible(panel.frame) {
      return
    }
    if let screen = Self.preferredBuiltInScreen() {
      center(panel, on: screen)
    }
  }

  private func center(_ panel: NSPanel, on screen: NSScreen) {
    let visibleFrame = screen.visibleFrame
    panel.setFrameOrigin(
      NSPoint(
        x: visibleFrame.midX - panel.frame.width / 2,
        y: visibleFrame.midY - panel.frame.height / 2
      )
    )
  }

  private static func isFrameVisible(_ frame: NSRect) -> Bool {
    NSScreen.screens.contains { $0.visibleFrame.intersects(frame) }
  }

  private static func preferredBuiltInScreen() -> NSScreen? {
    for screen in NSScreen.screens {
      if let screenNumber = screen.deviceDescription[
        NSDeviceDescriptionKey("NSScreenNumber")
      ] as? CGDirectDisplayID,
         CGDisplayIsBuiltin(screenNumber) != 0 {
        return screen
      }
    }
    return NSScreen.main
  }

  private func presentError(_ error: Error, title: String) {
    let alert = NSAlert()
    alert.alertStyle = .warning
    alert.messageText = title
    alert.informativeText = error.localizedDescription
    alert.addButton(withTitle: "好")
    alert.runModal()
  }
}

private final class RimeFlowDictionaryContentView: NSView {
  override var isFlipped: Bool {
    true
  }
}

private final class RimeFlowDictionaryListDocumentView: NSView {
  override var isFlipped: Bool {
    true
  }

  override func draw(_ dirtyRect: NSRect) {
    super.draw(dirtyRect)
    let path = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: 10, yRadius: 10)
    NSColor.controlBackgroundColor.setFill()
    path.fill()
    NSColor.separatorColor.setStroke()
    path.lineWidth = 1
    path.stroke()
  }
}

private final class RimeFlowDictionaryGroupHeaderView: NSView {
  var onToggle: ((String, Bool) -> Void)?
  var onDisclosure: ((String) -> Void)?

  private let groupID: String
  private let disclosureButton: NSButton
  private let switchControl = NSSwitch(frame: .zero)

  override var isFlipped: Bool {
    true
  }

  init(
    group: RimeFlowDictionaryGroup,
    enabledIDs: Set<String>,
    expanded: Bool,
    disabled: Bool
  ) {
    groupID = group.id
    disclosureButton = NSButton(
      image: NSImage(
        systemSymbolName: expanded ? "chevron.down" : "chevron.right",
        accessibilityDescription: expanded ? "收起分组" : "展开分组"
      ) ?? NSImage(),
      target: nil,
      action: nil
    )
    super.init(frame: .zero)

    disclosureButton.frame = NSRect(x: 10, y: 14, width: 24, height: 24)
    disclosureButton.isBordered = false
    disclosureButton.imagePosition = .imageOnly
    disclosureButton.contentTintColor = .secondaryLabelColor
    disclosureButton.target = self
    disclosureButton.action = #selector(toggleDisclosure)
    addSubview(disclosureButton)

    let title = NSTextField(labelWithString: group.title)
    title.frame = NSRect(x: 42, y: 9, width: 470, height: 20)
    title.font = NSFont.systemFont(ofSize: 14, weight: .semibold)
    addSubview(title)

    let metadata = NSTextField(
      labelWithString: "\(group.source) · \(group.version) · \(group.license) · \(group.itemIDs.count) 项"
    )
    metadata.frame = NSRect(x: 42, y: 30, width: 520, height: 16)
    metadata.font = NSFont.systemFont(ofSize: 11)
    metadata.textColor = .secondaryLabelColor
    metadata.toolTip = group.sourceURL
    addSubview(metadata)

    let description = NSTextField(wrappingLabelWithString: group.description)
    description.frame = NSRect(x: 42, y: 49, width: 580, height: 32)
    description.font = NSFont.systemFont(ofSize: 11)
    description.textColor = .secondaryLabelColor
    description.maximumNumberOfLines = 2
    description.lineBreakMode = .byWordWrapping
    addSubview(description)

    let enabledCount = group.itemIDs.intersection(enabledIDs).count
    let totalCount = group.itemIDs.count
    let stateLabel = NSTextField(
      labelWithString: enabledCount == 0
        ? "未启用"
        : (enabledCount == totalCount ? "全部启用" : "已选 \(enabledCount)/\(totalCount)")
    )
    stateLabel.frame = NSRect(x: 608, y: 22, width: 100, height: 18)
    stateLabel.font = NSFont.systemFont(ofSize: 11)
    stateLabel.textColor = .secondaryLabelColor
    stateLabel.alignment = .right
    addSubview(stateLabel)

    switchControl.frame = NSRect(x: 716, y: 15, width: 40, height: 28)
    switchControl.state = enabledCount == totalCount ? .on : .off
    switchControl.isEnabled = !disabled
    switchControl.toolTip = disabled
      ? "请先移除个人维护的 rime_ice.dict.yaml"
      : "全选或取消本组的全部分类"
    switchControl.target = self
    switchControl.action = #selector(toggleGroup)
    addSubview(switchControl)
  }

  required init?(coder: NSCoder) {
    fatalError("init(coder:) has not been implemented")
  }

  @objc private func toggleDisclosure() {
    onDisclosure?(groupID)
  }

  @objc private func toggleGroup() {
    onToggle?(groupID, switchControl.state == .on)
  }
}

private final class RimeFlowDictionarySectionHeaderView: NSView {
  var onToggle: ((String, String, Bool) -> Void)?

  private let groupID: String
  private let sectionID: String
  private let switchControl = NSSwitch(frame: .zero)

  override var isFlipped: Bool {
    true
  }

  init(
    groupID: String,
    section: RimeFlowDictionarySection,
    enabledIDs: Set<String>,
    disabled: Bool
  ) {
    self.groupID = groupID
    sectionID = section.id
    super.init(frame: .zero)

    let title = NSTextField(labelWithString: section.title)
    title.frame = NSRect(x: 44, y: 8, width: 360, height: 17)
    title.font = NSFont.systemFont(ofSize: 11.5, weight: .semibold)
    title.textColor = .secondaryLabelColor
    addSubview(title)

    let totalCount = section.itemIDs.count
    let enabledCount = Set(section.itemIDs).intersection(enabledIDs).count
    let stateLabel = NSTextField(
      labelWithString: enabledCount == 0
        ? "未启用"
        : (enabledCount == totalCount ? "全部启用" : "已选 \(enabledCount)/\(totalCount)")
    )
    stateLabel.frame = NSRect(x: 588, y: 8, width: 120, height: 17)
    stateLabel.font = NSFont.systemFont(ofSize: 10.5)
    stateLabel.textColor = .tertiaryLabelColor
    stateLabel.alignment = .right
    addSubview(stateLabel)

    switchControl.frame = NSRect(x: 720, y: 3, width: 36, height: 24)
    switchControl.controlSize = .small
    switchControl.state = enabledCount == totalCount ? .on : .off
    switchControl.isEnabled = !disabled
    switchControl.toolTip = disabled
      ? "请先移除个人维护的 rime_ice.dict.yaml"
      : "全选或取消这个二级分类"
    switchControl.target = self
    switchControl.action = #selector(toggleSection)
    addSubview(switchControl)
  }

  required init?(coder: NSCoder) {
    fatalError("init(coder:) has not been implemented")
  }

  @objc private func toggleSection() {
    onToggle?(groupID, sectionID, switchControl.state == .on)
  }
}

private final class RimeFlowDictionaryRowView: NSView {
  var onToggle: ((String, Bool) -> Void)?

  private let item: RimeFlowDictionaryItem
  private let switchControl = NSSwitch(frame: .zero)

  override var isFlipped: Bool {
    true
  }

  init(item: RimeFlowDictionaryItem, enabled: Bool, disabled: Bool) {
    self.item = item
    super.init(frame: .zero)

    let indentLine = NSBox(frame: NSRect(x: 32, y: 0, width: 1, height: 64))
    indentLine.boxType = .separator
    addSubview(indentLine)

    let title = NSTextField(labelWithString: item.title)
    title.frame = NSRect(x: 58, y: 8, width: 260, height: 18)
    title.font = NSFont.systemFont(ofSize: 12.5, weight: .medium)
    addSubview(title)

    if let size = item.formattedSize {
      let sizeLabel = NSTextField(labelWithString: size)
      sizeLabel.frame = NSRect(x: 316, y: 9, width: 110, height: 16)
      sizeLabel.font = NSFont.systemFont(ofSize: 11)
      sizeLabel.textColor = .secondaryLabelColor
      addSubview(sizeLabel)
    }

    let description = NSTextField(wrappingLabelWithString: item.summary)
    description.frame = NSRect(x: 58, y: 28, width: 640, height: 30)
    description.font = NSFont.systemFont(ofSize: 11)
    description.textColor = .secondaryLabelColor
    description.maximumNumberOfLines = 2
    description.lineBreakMode = .byWordWrapping
    addSubview(description)

    switchControl.frame = NSRect(x: 712, y: 18, width: 40, height: 28)
    switchControl.state = enabled ? .on : .off
    switchControl.isEnabled = !disabled
    switchControl.toolTip = disabled
      ? "请先移除个人维护的 rime_ice.dict.yaml"
      : "\(enabled ? "停用" : "启用")\(item.title)"
    switchControl.target = self
    switchControl.action = #selector(toggle)
    addSubview(switchControl)
  }

  required init?(coder: NSCoder) {
    fatalError("init(coder:) has not been implemented")
  }

  @objc private func toggle() {
    onToggle?(item.id, switchControl.state == .on)
  }
}
