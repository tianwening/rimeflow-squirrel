import AppKit

final class RimeFlowDictionarySettingsPage: NSObject, RimeFlowSettingsPage, NSSearchFieldDelegate {
  let view: NSView

  private let root = RimeFlowSettingsFlippedView(frame: .zero)
  private let searchField = NSSearchField(frame: .zero)
  private let scrollView = NSScrollView(frame: .zero)
  private let document = RimeFlowSettingsFlippedView(frame: .zero)
  private let summaryLabel = rimeFlowSettingsLabel(
    "",
    size: 12.5,
    weight: .medium
  )
  private let summaryDetail = rimeFlowSettingsLabel(
    "",
    size: 11.5,
    color: RimeFlowSettingsStyle.secondaryText
  )
  private let policyLabel: NSTextField = {
    let label = NSTextField(wrappingLabelWithString: "")
    label.font = NSFont.systemFont(ofSize: 11.5)
    label.textColor = RimeFlowSettingsStyle.secondaryText
    label.maximumNumberOfLines = 2
    return label
  }()
  private let statusLabel = rimeFlowSettingsLabel(
    "更改后会自动重新部署词库。",
    size: 11.5,
    color: RimeFlowSettingsStyle.secondaryText
  )
  private let openFolderButton = NSButton(title: "打开词库目录", target: nil, action: nil)
  private let clearSearchButton = NSButton(title: "清除搜索", target: nil, action: nil)
  private let summaryCard = RimeFlowSettingsCardView(frame: .zero)
  private let policyCard = RimeFlowSettingsCardView(frame: .zero)
  private var catalog: RimeFlowDictionaryCatalog?
  private var enabledIDs: Set<String> = []
  private var expandedGroups: Set<String> = []
  private var unmanagedOverride = false
  private var searchText = ""
  private var hasInitializedExpansion = false
  private var pendingDeployment: DispatchWorkItem?
  private var lastWidth: CGFloat = 0
  private var lastHeight: CGFloat = 0

  override init() {
    view = root
    super.init()
    build()
  }

  func didBecomeVisible() {
    refreshFromStore()
  }

  func willCloseWindow() {
    searchField.stringValue = ""
    searchText = ""
  }

  private func build() {
    root.onLayout = { [weak self] in
      self?.layoutPage()
    }

    let heading = rimeFlowSettingsLabel("词库管理", size: 22, weight: .semibold)
    heading.tag = 2001
    root.addSubview(heading)
    let subtitle = rimeFlowSettingsLabel(
      "雾凇基础字词常开。扩展词库按来源、分类和单项选择，总开关作用于整组。",
      size: 12.5,
      color: RimeFlowSettingsStyle.secondaryText
    )
    subtitle.tag = 2002
    root.addSubview(subtitle)

    root.addSubview(summaryCard)
    let source = rimeFlowSettingsLabel("雾凇拼音", size: 13.5, weight: .semibold)
    source.frame = NSRect(x: 16, y: 13, width: 90, height: 20)
    summaryCard.addSubview(source)
    let badge = rimeFlowSettingsLabel(
      "随行云笺内置",
      size: 10.5,
      color: RimeFlowSettingsStyle.accent
    )
    badge.frame = NSRect(x: 104, y: 15, width: 110, height: 18)
    summaryCard.addSubview(badge)
    summaryCard.addSubview(summaryLabel)
    summaryDetail.alignment = .right
    summaryCard.addSubview(summaryDetail)

    searchField.placeholderString = "搜索词库名称、说明、来源、版本或许可证"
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

    scrollView.borderType = .noBorder
    scrollView.drawsBackground = false
    scrollView.hasVerticalScroller = true
    scrollView.autohidesScrollers = true
    scrollView.documentView = document
    root.addSubview(scrollView)

    root.addSubview(policyCard)
    let shield = NSImageView(frame: NSRect(x: 14, y: 12, width: 20, height: 20))
    shield.image = NSImage(systemSymbolName: "checkmark.shield", accessibilityDescription: nil)
    shield.contentTintColor = RimeFlowSettingsStyle.secondaryText
    policyCard.addSubview(shield)
    policyLabel.maximumNumberOfLines = 2
    policyCard.addSubview(policyLabel)

    openFolderButton.bezelStyle = .rounded
    openFolderButton.image = NSImage(systemSymbolName: "folder", accessibilityDescription: nil)
    openFolderButton.imagePosition = .imageLeading
    openFolderButton.target = self
    openFolderButton.action = #selector(openDictionaryDirectory)
    root.addSubview(openFolderButton)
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

    if let heading = root.viewWithTag(2001) {
      heading.frame = NSRect(x: margin, y: 24, width: 240, height: 28)
    }
    if let subtitle = root.viewWithTag(2002) {
      subtitle.frame = NSRect(x: margin, y: 52, width: contentWidth, height: 18)
    }
    summaryCard.frame = NSRect(x: margin, y: 82, width: contentWidth, height: 66)
    summaryLabel.frame = NSRect(x: 16, y: 39, width: contentWidth - 250, height: 18)
    summaryDetail.frame = NSRect(
      x: max(180, contentWidth - 240),
      y: 39,
      width: 224,
      height: 18
    )

    searchField.frame = NSRect(x: margin, y: 162, width: contentWidth - 88, height: 28)
    clearSearchButton.frame = NSRect(x: width - margin - 78, y: 161, width: 78, height: 30)

    let footerHeight: CGFloat = 78
    let policyY = height - footerHeight - 66
    scrollView.frame = NSRect(
      x: margin,
      y: 202,
      width: contentWidth,
      height: max(100, policyY - 212)
    )
    policyCard.frame = NSRect(x: margin, y: policyY, width: contentWidth, height: 58)
    policyLabel.frame = NSRect(
      x: 42,
      y: 8,
      width: max(120, contentWidth - 56),
      height: 40
    )
    openFolderButton.frame = NSRect(x: margin, y: height - 50, width: 124, height: 30)
    statusLabel.frame = NSRect(
      x: margin + 138,
      y: height - 44,
      width: max(80, contentWidth - 138),
      height: 18
    )
    rebuildList(preservingScroll: false)
  }

  private func refreshFromStore() {
    do {
      let store = RimeFlowDictionaryRuntime.shared.store
      let loaded = try store.loadCatalog()
      catalog = loaded
      enabledIDs = try store.loadEnabledIDs()
      unmanagedOverride = store.hasUnmanagedOverride()
      if !hasInitializedExpansion {
        expandedGroups = Set(loaded.groups.filter(\.defaultExpanded).map(\.id))
        hasInitializedExpansion = true
      }
      rebuildList(preservingScroll: false)
      updateSummary()
      if unmanagedOverride {
        statusLabel.stringValue = "检测到个人词库覆盖文件，已暂停自动管理。"
        statusLabel.textColor = .systemOrange
      } else if pendingDeployment == nil {
        statusLabel.stringValue = "更改后会自动重新部署词库。"
        statusLabel.textColor = RimeFlowSettingsStyle.secondaryText
      }
    } catch {
      catalog = nil
      enabledIDs = []
      expandedGroups = []
      hasInitializedExpansion = false
      rebuildList(preservingScroll: false)
      summaryLabel.stringValue = "无法读取内置词库目录"
      summaryDetail.stringValue = ""
      statusLabel.stringValue = error.localizedDescription
      statusLabel.textColor = RimeFlowSettingsStyle.destructive
    }
  }

  private var normalizedQuery: String {
    searchText.trimmingCharacters(in: .whitespacesAndNewlines)
  }

  private func groupMatches(_ group: RimeFlowDictionaryGroup, query: String) -> Bool {
    guard !query.isEmpty else {
      return true
    }
    return group.title.localizedCaseInsensitiveContains(query)
      || group.description.localizedCaseInsensitiveContains(query)
      || group.source.localizedCaseInsensitiveContains(query)
      || group.version.localizedCaseInsensitiveContains(query)
      || group.license.localizedCaseInsensitiveContains(query)
  }

  private func itemMatches(_ item: RimeFlowDictionaryItem, query: String) -> Bool {
    guard !query.isEmpty else {
      return true
    }
    return item.title.localizedCaseInsensitiveContains(query)
      || item.summary.localizedCaseInsensitiveContains(query)
      || item.id.localizedCaseInsensitiveContains(query)
      || item.path.localizedCaseInsensitiveContains(query)
  }

  private func rebuildList(preservingScroll: Bool) {
    let previousOrigin = scrollView.contentView.bounds.origin
    document.subviews.forEach { $0.removeFromSuperview() }
    let width = max(260, scrollView.contentSize.width)
    guard let catalog else {
      document.frame = NSRect(
        x: 0,
        y: 0,
        width: width,
        height: max(200, scrollView.contentSize.height)
      )
      let label = rimeFlowSettingsLabel(
        "当前无法加载词库目录，请检查随包资源。",
        size: 12.5,
        color: RimeFlowSettingsStyle.secondaryText
      )
      label.alignment = .center
      label.frame = NSRect(x: 20, y: 100, width: width - 40, height: 20)
      document.addSubview(label)
      return
    }

    let query = normalizedQuery
    let itemsByID = catalog.optionalItemsByID
    var y: CGFloat = 0

    let fixed = RimeFlowSettingsCardView(frame: NSRect(x: 0, y: y, width: width, height: 58))
    fixed.cornerRadius = 10
    let fixedTitle = rimeFlowSettingsLabel("基础字词（始终启用）", size: 12.5, weight: .semibold)
    fixedTitle.frame = NSRect(x: 16, y: 10, width: 230, height: 18)
    fixedTitle.tag = 2201
    fixed.addSubview(fixedTitle)
    let fixedDetail = rimeFlowSettingsLabel(
      "\(catalog.fixedImports.count) 项固定导入 · 不会被扩展词库开关移除",
      size: 11.5,
      color: RimeFlowSettingsStyle.secondaryText
    )
    fixedDetail.frame = NSRect(x: 16, y: 31, width: width - 32, height: 16)
    fixed.addSubview(fixedDetail)
    document.addSubview(fixed)
    y += 70

    var visibleGroupCount = 0
    for group in catalog.groups {
      let groupTextMatch = groupMatches(group, query: query)
      let visibleSections: [(RimeFlowDictionarySection, [RimeFlowDictionaryItem])] =
        group.sections.compactMap { section in
          let items = section.itemIDs.compactMap { itemsByID[$0] }.filter {
            groupTextMatch || itemMatches($0, query: query)
          }
          if items.isEmpty {
            return nil
          }
          return (section, items)
        }
      guard !visibleSections.isEmpty else {
        continue
      }
      visibleGroupCount += 1
      let isExpanded = expandedGroups.contains(group.id) || !query.isEmpty
      let groupRow = makeGroupRow(
        group: group,
        width: width,
        height: 92,
        expanded: isExpanded
      )
      groupRow.frame = NSRect(x: 0, y: y, width: width, height: 92)
      document.addSubview(groupRow)
      y += 92
      guard isExpanded else {
        y += 2
        continue
      }
      for (section, items) in visibleSections {
        let sectionRow = makeSectionRow(
          group: group,
          section: section,
          width: width
        )
        sectionRow.frame = NSRect(x: 0, y: y, width: width, height: 38)
        document.addSubview(sectionRow)
        y += 38
        for item in items {
          let row = makeItemRow(
            item: item,
            group: group,
            width: width
          )
          row.frame = NSRect(x: 0, y: y, width: width, height: 64)
          document.addSubview(row)
          y += 64
          addDivider(to: document, y: y, width: width, leading: 48)
          y += 1
        }
        y += 4
      }
      addDivider(to: document, y: y, width: width, leading: 0)
      y += 10
    }

    if visibleGroupCount == 0 {
      let label = rimeFlowSettingsLabel(
        "没有匹配的词库或分类。",
        size: 13,
        weight: .medium,
        color: RimeFlowSettingsStyle.secondaryText
      )
      label.alignment = .center
      label.frame = NSRect(x: 20, y: y + 70, width: width - 40, height: 20)
      document.addSubview(label)
      y += 130
    }

    let height = max(y, scrollView.contentSize.height)
    document.frame = NSRect(x: 0, y: 0, width: width, height: height)
    document.needsDisplay = true
    if preservingScroll {
      let maxY = max(0, height - scrollView.contentSize.height)
      scrollView.contentView.scroll(
        to: NSPoint(x: 0, y: min(previousOrigin.y, maxY))
      )
    } else {
      scrollView.contentView.scroll(to: .zero)
    }
    scrollView.reflectScrolledClipView(scrollView.contentView)
  }

  private func makeGroupRow(
    group: RimeFlowDictionaryGroup,
    width: CGFloat,
    height: CGFloat,
    expanded: Bool
  ) -> NSView {
    let row = RimeFlowSettingsFlippedView(frame: .zero)
    let disclosure = NSButton(frame: NSRect(x: 10, y: 31, width: 24, height: 28))
    disclosure.isBordered = false
    disclosure.image = NSImage(
      systemSymbolName: expanded ? "chevron.down" : "chevron.right",
      accessibilityDescription: expanded ? "折叠分组" : "展开分组"
    )
    disclosure.target = self
    disclosure.action = #selector(toggleGroupExpansion(_:))
    disclosure.identifier = NSUserInterfaceItemIdentifier(group.id)
    row.addSubview(disclosure)

    let checkbox = NSButton(
      checkboxWithTitle: group.title,
      target: self,
      action: #selector(groupCheckboxChanged(_:))
    )
    checkbox.allowsMixedState = true
    checkbox.state = selectionState(
      itemIDs: group.itemIDs,
      enabledIDs: enabledIDs
    )
    checkbox.isEnabled = !unmanagedOverride
    checkbox.identifier = NSUserInterfaceItemIdentifier(group.id)
    checkbox.font = NSFont.systemFont(ofSize: 13, weight: .semibold)
    checkbox.frame = NSRect(x: 36, y: 8, width: min(360, width - 180), height: 24)
    checkbox.toolTip = "\(group.title) 总开关会作用于该组全部分类"
    row.addSubview(checkbox)

    let metadata = rimeFlowSettingsLabel(
      "\(group.version) · \(group.source) · \(group.license)",
      size: 11,
      color: RimeFlowSettingsStyle.secondaryText
    )
    metadata.alignment = .right
    metadata.frame = NSRect(x: max(150, width - 310), y: 12, width: 294, height: 16)
    row.addSubview(metadata)

    let description = rimeFlowSettingsLabel(
      group.description,
      size: 11.5,
      color: RimeFlowSettingsStyle.secondaryText
    )
    description.frame = NSRect(x: 36, y: 37, width: width - 56, height: 18)
    row.addSubview(description)

    let count = group.itemIDs.count
    let selected = group.itemIDs.intersection(enabledIDs).count
    let countLabel = rimeFlowSettingsLabel(
      "已选 \(selected) / \(count) 项",
      size: 11,
      color: RimeFlowSettingsStyle.secondaryText
    )
    countLabel.alignment = .right
    countLabel.frame = NSRect(x: max(16, width - 160), y: 37, width: 144, height: 18)
    row.addSubview(countLabel)

    let size = group.itemIDs.compactMap { id in
      catalog?.optionalItemsByID[id]?.sizeBytes
    }.reduce(0, +)
    let sizeLabel = rimeFlowSettingsLabel(
      "\(group.sections.count) 个分类 · \(formatBytes(size))",
      size: 11,
      color: RimeFlowSettingsStyle.secondaryText
    )
    sizeLabel.frame = NSRect(x: 36, y: 61, width: width - 56, height: 16)
    row.addSubview(sizeLabel)
    return row
  }

  private func makeSectionRow(
    group: RimeFlowDictionaryGroup,
    section: RimeFlowDictionarySection,
    width: CGFloat
  ) -> NSView {
    let row = RimeFlowSettingsFlippedView(frame: .zero)
    let checkbox = NSButton(
      checkboxWithTitle: section.title,
      target: self,
      action: #selector(sectionCheckboxChanged(_:))
    )
    checkbox.allowsMixedState = true
    checkbox.state = selectionState(
      itemIDs: Set(section.itemIDs),
      enabledIDs: enabledIDs
    )
    checkbox.isEnabled = !unmanagedOverride
    checkbox.identifier = NSUserInterfaceItemIdentifier("\(group.id)/\(section.id)")
    checkbox.font = NSFont.systemFont(ofSize: 12.5, weight: .medium)
    checkbox.frame = NSRect(x: 48, y: 8, width: 310, height: 22)
    checkbox.toolTip = "切换「\(section.title)」分类的全部分类项"
    row.addSubview(checkbox)

    let selected = section.itemIDs.filter(enabledIDs.contains).count
    let count = rimeFlowSettingsLabel(
      "已选 \(selected) / \(section.itemIDs.count)",
      size: 10.5,
      color: RimeFlowSettingsStyle.secondaryText
    )
    count.alignment = .right
    count.frame = NSRect(x: max(120, width - 150), y: 11, width: 134, height: 16)
    row.addSubview(count)
    return row
  }

  private func makeItemRow(
    item: RimeFlowDictionaryItem,
    group: RimeFlowDictionaryGroup,
    width: CGFloat
  ) -> NSView {
    let row = RimeFlowSettingsFlippedView(frame: .zero)
    let checkbox = NSButton(
      checkboxWithTitle: "",
      target: self,
      action: #selector(itemCheckboxChanged(_:))
    )
    checkbox.state = enabledIDs.contains(item.id) ? .on : .off
    checkbox.isEnabled = !unmanagedOverride
    checkbox.identifier = NSUserInterfaceItemIdentifier(item.id)
    checkbox.frame = NSRect(x: 54, y: 21, width: 22, height: 22)
    checkbox.setAccessibilityLabel(item.title)
    row.addSubview(checkbox)

    let title = rimeFlowSettingsLabel(item.title, size: 12.5, weight: .medium)
    title.frame = NSRect(x: 82, y: 11, width: width - 310, height: 18)
    row.addSubview(title)
    let detail = rimeFlowSettingsLabel(
      item.summary,
      size: 11,
      color: RimeFlowSettingsStyle.secondaryText
    )
    detail.frame = NSRect(x: 82, y: 33, width: width - 310, height: 16)
    row.addSubview(detail)
    let trailing = rimeFlowSettingsLabel(
      "\(item.formattedSize ?? "大小未知") · \(group.version)",
      size: 10.5,
      color: RimeFlowSettingsStyle.secondaryText
    )
    trailing.alignment = .right
    trailing.frame = NSRect(x: max(160, width - 214), y: 23, width: 198, height: 16)
    row.addSubview(trailing)
    return row
  }

  private func selectionState(
    itemIDs: Set<String>,
    enabledIDs: Set<String>
  ) -> NSControl.StateValue {
    let selected = itemIDs.intersection(enabledIDs)
    if selected.isEmpty {
      return .off
    }
    if selected.count == itemIDs.count {
      return .on
    }
    return .mixed
  }

  private func addDivider(
    to view: NSView,
    y: CGFloat,
    width: CGFloat,
    leading: CGFloat
  ) {
    let divider = NSView(frame: NSRect(
      x: leading,
      y: y,
      width: max(0, width - leading - 12),
      height: 1
    ))
    divider.wantsLayer = true
    divider.layer?.backgroundColor = RimeFlowSettingsStyle.hairline.cgColor
    view.addSubview(divider)
  }

  private func updateSummary() {
    guard let catalog else {
      return
    }
    let active = catalog.optionalItems.filter { enabledIDs.contains($0.id) }
    let bytes = catalog.fixedImports.reduce(0) { $0 + ($1.sizeBytes ?? 0) }
      + active.reduce(0) { $0 + ($1.sizeBytes ?? 0) }
    summaryLabel.stringValue =
      "已启用 \(active.count) / \(catalog.optionalItems.count) 项 · 当前约 \(formatBytes(bytes))"
    summaryDetail.stringValue = unmanagedOverride
      ? "自动管理已暂停"
      : "分组开关不会改动个人词库"
    policyLabel.stringValue = unmanagedOverride
      ? "检测到手工维护的 rime_ice.dict.yaml，已暂停自动管理。原始文件、个人词库、用户词库同步快照和第三方方案均不会被修改。"
      : "所有扩展来自随包固定资源并通过内容校验。开关只改写用户目录中的受管 rime_ice.dict.yaml，不改个人词库、用户词库同步快照和第三方方案。"
  }

  private func formatBytes(_ bytes: Int) -> String {
    let formatter = ByteCountFormatter()
    formatter.countStyle = .file
    formatter.allowedUnits = [.useKB, .useMB]
    return formatter.string(fromByteCount: Int64(bytes))
  }

  @objc private func searchChanged() {
    searchText = searchField.stringValue
    clearSearchButton.isHidden = normalizedQuery.isEmpty
    rebuildList(preservingScroll: false)
  }

  @objc private func clearSearch() {
    searchField.stringValue = ""
    searchText = ""
    clearSearchButton.isHidden = true
    rebuildList(preservingScroll: false)
  }

  @objc private func toggleGroupExpansion(_ sender: NSButton) {
    guard let groupID = sender.identifier?.rawValue else {
      return
    }
    if expandedGroups.contains(groupID) {
      expandedGroups.remove(groupID)
    } else {
      expandedGroups.insert(groupID)
    }
    rebuildList(preservingScroll: true)
  }

  @objc private func groupCheckboxChanged(_ sender: NSButton) {
    guard let groupID = sender.identifier?.rawValue,
          let catalog,
          let updated = catalog.toggling(
            groupID: groupID,
            enabled: sender.state == .on,
            in: enabledIDs
          ) else {
      return
    }
    let title = catalog.groups.first(where: { $0.id == groupID })?.title ?? groupID
    applySelection(
      updated,
      status: "已\(sender.state == .on ? "启用" : "停用")「\(title)」全部分类，正在重新部署词库…"
    )
  }

  @objc private func sectionCheckboxChanged(_ sender: NSButton) {
    guard let raw = sender.identifier?.rawValue,
          let separator = raw.firstIndex(of: "/"),
          let catalog else {
      return
    }
    let groupID = String(raw[..<separator])
    let sectionID = String(raw[raw.index(after: separator)...])
    guard let updated = catalog.toggling(
      groupID: groupID,
      sectionID: sectionID,
      enabled: sender.state == .on,
      in: enabledIDs
    ) else {
      return
    }
    let title = catalog.groups
      .first(where: { $0.id == groupID })?
      .sections.first(where: { $0.id == sectionID })?
      .title ?? sectionID
    applySelection(
      updated,
      status: "已\(sender.state == .on ? "启用" : "停用")「\(title)」分类，正在重新部署词库…"
    )
  }

  @objc private func itemCheckboxChanged(_ sender: NSButton) {
    guard let itemID = sender.identifier?.rawValue,
          let catalog else {
      return
    }
    var updated = enabledIDs
    let enabled = sender.state == .on
    if enabled {
      updated.insert(itemID)
    } else {
      updated.remove(itemID)
    }
    let title = catalog.optionalItems.first(where: { $0.id == itemID })?.title ?? itemID
    applySelection(
      updated,
      status: "已\(enabled ? "启用" : "停用")「\(title)」，正在重新部署词库…"
    )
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
      statusLabel.textColor = RimeFlowSettingsStyle.secondaryText
      scheduleDeployment()
    } catch {
      refreshFromStore()
      rimeFlowPresentError(error, title: "更新词库设置失败")
    }
  }

  private func scheduleDeployment() {
    pendingDeployment?.cancel()
    let work = DispatchWorkItem { [weak self] in
      guard let self else {
        return
      }
      self.pendingDeployment = nil
      NSApp.squirrelAppDelegate.deploy()
      self.statusLabel.stringValue = "词库设置已保存并触发重新部署。"
    }
    pendingDeployment = work
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.25, execute: work)
  }

  @objc private func openDictionaryDirectory() {
    let directory = RimeFlowDictionaryRuntime.shared.store.userDirectory
    do {
      try FileManager.default.createDirectory(
        at: directory,
        withIntermediateDirectories: true
      )
      NSWorkspace.shared.open(directory)
    } catch {
      rimeFlowPresentError(error, title: "无法打开词库目录")
    }
  }
}
