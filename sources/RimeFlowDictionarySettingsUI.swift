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
  private let fixedSummary = rimeFlowSettingsLabel(
    "",
    size: 11.5,
    weight: .medium,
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
  private let summaryCard = RimeFlowSettingsCardView(frame: .zero)
  private let summaryIcon = RimeFlowSettingsIconView(
    symbolName: "books.vertical.fill",
    tint: RimeFlowSettingsStyle.accent
  )
  private let sourceTitle = rimeFlowSettingsLabel(
    "雾凇拼音",
    size: 14,
    weight: .semibold
  )
  private let sourcesHeading = rimeFlowSettingsLabel(
    "扩展词库",
    size: 12,
    weight: .semibold,
    color: RimeFlowSettingsStyle.secondaryText
  )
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
      "展开来源查看分类和子词库。勾选来源或分类可一次启用整组。",
      size: 12.5,
      color: RimeFlowSettingsStyle.secondaryText
    )
    subtitle.tag = 2002
    root.addSubview(subtitle)

    root.addSubview(summaryCard)
    summaryCard.cornerRadius = 12
    summaryCard.addSubview(summaryIcon)
    summaryCard.addSubview(sourceTitle)
    summaryCard.addSubview(summaryLabel)
    fixedSummary.alignment = .right
    summaryCard.addSubview(fixedSummary)

    searchField.placeholderString = "搜索词库名称、说明、来源、版本或许可证"
    searchField.delegate = self
    searchField.sendsSearchStringImmediately = true
    searchField.target = self
    searchField.action = #selector(searchChanged)
    root.addSubview(searchField)

    root.addSubview(sourcesHeading)
    rimeFlowConfigureSettingsScrollView(scrollView, document: document)
    root.addSubview(scrollView)
    root.addSubview(policyLabel)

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
      heading.frame = NSRect(x: margin, y: 22, width: 240, height: 30)
    }
    if let subtitle = root.viewWithTag(2002) {
      subtitle.frame = NSRect(x: margin, y: 52, width: contentWidth, height: 18)
    }

    summaryCard.frame = NSRect(x: margin, y: 80, width: contentWidth, height: 62)
    summaryIcon.frame = NSRect(x: 14, y: 14, width: 34, height: 34)
    sourceTitle.frame = NSRect(x: 60, y: 11, width: 132, height: 20)
    summaryLabel.frame = NSRect(x: 60, y: 32, width: contentWidth - 224, height: 18)
    fixedSummary.frame = NSRect(x: contentWidth - 158, y: 22, width: 144, height: 18)

    searchField.frame = NSRect(x: margin, y: summaryCard.frame.maxY + 12, width: contentWidth, height: 30)
    sourcesHeading.frame = NSRect(x: margin, y: searchField.frame.maxY + 10, width: 140, height: 18)

    let footerRowY = height - 46
    let policyY = footerRowY - 38
    let listY = sourcesHeading.frame.maxY + 5
    scrollView.frame = NSRect(
      x: margin,
      y: listY,
      width: contentWidth + RimeFlowSettingsStyle.scrollerGutter,
      height: max(100, policyY - 12 - listY)
    )
    policyLabel.frame = NSRect(x: margin, y: policyY, width: contentWidth, height: 34)
    openFolderButton.frame = NSRect(x: margin, y: footerRowY, width: 124, height: 30)
    statusLabel.frame = NSRect(
      x: margin + 138,
      y: footerRowY + 6,
      width: max(80, contentWidth - 138),
      height: 18
    )
    rebuildList(preservingScroll: true)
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
      fixedSummary.stringValue = ""
      policyLabel.stringValue = ""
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

  private var documentWidth: CGFloat {
    max(260, root.bounds.width - RimeFlowSettingsStyle.pageMargin * 2)
  }

  private func rebuildList(preservingScroll: Bool) {
    let previousOrigin = scrollView.contentView.bounds.origin
    document.subviews.forEach { $0.removeFromSuperview() }
    let width = documentWidth
    guard let catalog else {
      document.frame = NSRect(
        x: 0,
        y: 0,
        width: width,
        height: max(240, scrollView.contentSize.height)
      )
      let label = rimeFlowSettingsLabel(
        "当前无法加载词库目录，请检查随包资源。",
        size: 12.5,
        color: RimeFlowSettingsStyle.secondaryText
      )
      label.alignment = .center
      label.frame = NSRect(
        x: 20,
        y: max(100, document.bounds.height / 2 - 10),
        width: width - 40,
        height: 20
      )
      document.addSubview(label)
      return
    }

    let query = normalizedQuery
    let itemsByID = catalog.optionalItemsByID
    var y: CGFloat = 0

    var visibleGroupCount = 0
    for group in catalog.groups {
      let groupTextMatch = groupMatches(group, query: query)
      let visibleSections: [(RimeFlowDictionarySection, [RimeFlowDictionaryItem])] =
        group.sections.compactMap { section in
          let sectionMatches = groupTextMatch || section.title.localizedCaseInsensitiveContains(query)
          let items = section.itemIDs.compactMap { itemsByID[$0] }.filter {
            sectionMatches || itemMatches($0, query: query)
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
      let card = makeGroupCard(
        group: group,
        sections: visibleSections,
        itemsByID: itemsByID,
        width: width,
        expanded: isExpanded,
        searching: !query.isEmpty
      )
      card.frame = NSRect(x: 0, y: y, width: width, height: card.frame.height)
      document.addSubview(card)
      y += card.frame.height + 12
    }

    if visibleGroupCount == 0 {
      let label = rimeFlowSettingsLabel(
        "没有匹配的词库或分类。",
        size: 13,
        weight: .medium,
        color: RimeFlowSettingsStyle.secondaryText
      )
      label.alignment = .center
      label.frame = NSRect(x: 20, y: y + 58, width: width - 40, height: 20)
      document.addSubview(label)
      y += 132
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

  private func makeGroupCard(
    group: RimeFlowDictionaryGroup,
    sections: [(RimeFlowDictionarySection, [RimeFlowDictionaryItem])],
    itemsByID: [String: RimeFlowDictionaryItem],
    width: CGFloat,
    expanded: Bool,
    searching: Bool
  ) -> RimeFlowSettingsCardView {
    let card = RimeFlowSettingsCardView(frame: NSRect(x: 0, y: 0, width: width, height: 0))
    card.cornerRadius = 10
    let checkboxX = width - 36
    let leading: CGFloat = 34
    let countWidth: CGFloat = 78
    let countX = checkboxX - countWidth - 8

    let disclosure = NSButton(
      title: group.title,
      image: NSImage(
        systemSymbolName: expanded ? "chevron.down" : "chevron.right",
        accessibilityDescription: nil
      ) ?? NSImage(),
      target: self,
      action: #selector(toggleGroupExpansion(_:))
    )
    disclosure.isBordered = false
    disclosure.imagePosition = .imageLeading
    disclosure.alignment = .left
    disclosure.font = NSFont.systemFont(ofSize: 13, weight: .semibold)
    disclosure.lineBreakMode = .byTruncatingTail
    disclosure.identifier = NSUserInterfaceItemIdentifier(group.id)
    disclosure.isEnabled = !searching
    disclosure.toolTip = group.description
    disclosure.setAccessibilityLabel("\(expanded ? "折叠" : "展开")\(group.title)")
    disclosure.frame = NSRect(x: 12, y: 8, width: countX - 20, height: 24)
    card.addSubview(disclosure)

    let selected = group.itemIDs.intersection(enabledIDs).count
    let count = trailingLabel("已启用 \(selected)/\(group.itemIDs.count)")
    count.frame = NSRect(x: countX, y: 12, width: countWidth, height: 16)
    card.addSubview(count)
    let groupCheckbox = selectionCheckbox(
      title: "\(group.title)全部词库",
      identifier: group.id,
      state: selectionState(itemIDs: group.itemIDs, enabledIDs: enabledIDs),
      bulk: true,
      action: #selector(groupCheckboxChanged(_:))
    )
    groupCheckbox.frame = NSRect(x: checkboxX, y: 9, width: 22, height: 22)
    card.addSubview(groupCheckbox)

    let metadata = rimeFlowSettingsLabel(
      "\(group.source) · \(group.version) · \(group.license)",
      size: 11,
      color: RimeFlowSettingsStyle.secondaryText
    )
    metadata.frame = NSRect(x: leading, y: 34, width: countX - leading - 8, height: 16)
    metadata.toolTip = "\(group.sourceURL)\n\(group.source) · \(group.version) · \(group.license)"
    card.addSubview(metadata)

    let size = group.itemIDs.compactMap { itemsByID[$0]?.sizeBytes }.reduce(0, +)
    let groupSize = trailingLabel(formatBytes(size))
    groupSize.frame = NSRect(x: countX, y: 34, width: countWidth, height: 16)
    card.addSubview(groupSize)

    var y: CGFloat = 60
    if expanded {
      if !group.description.isEmpty {
        let description = rimeFlowSettingsWrappingLabel(group.description, size: 11.5)
        description.maximumNumberOfLines = 2
        description.toolTip = group.description
        let descriptionWidth = width - leading - 16
        let descriptionHeight = min(34, max(16, rimeFlowSettingsWrappedHeight(
          group.description,
          width: descriptionWidth,
          font: description.font ?? NSFont.systemFont(ofSize: 11.5)
        )))
        description.frame = NSRect(x: leading, y: 53, width: descriptionWidth, height: descriptionHeight)
        card.addSubview(description)
        y = description.frame.maxY + 8
      }

      for (section, items) in sections {
        let band = RimeFlowSettingsCardView(frame: NSRect(x: 8, y: y, width: width - 16, height: 30))
        band.cornerRadius = 5
        band.fillColor = RimeFlowSettingsStyle.previewBackground
        band.borderColor = nil
        card.addSubview(band)
        let title = rimeFlowSettingsLabel(section.title, size: 12, weight: .semibold)
        title.frame = NSRect(x: leading - 8, y: y + 6, width: countX - leading, height: 18)
        card.addSubview(title)

        let sectionSelected = section.itemIDs.filter(enabledIDs.contains).count
        let sectionCount = trailingLabel("\(sectionSelected)/\(section.itemIDs.count)")
        sectionCount.frame = NSRect(x: countX, y: y + 7, width: countWidth, height: 16)
        card.addSubview(sectionCount)
        let sectionCheckbox = selectionCheckbox(
          title: "\(section.title)全部词库",
          identifier: "\(group.id)/\(section.id)",
          state: selectionState(itemIDs: Set(section.itemIDs), enabledIDs: enabledIDs),
          bulk: true,
          action: #selector(sectionCheckboxChanged(_:))
        )
        sectionCheckbox.frame = NSRect(x: checkboxX, y: y + 4, width: 22, height: 22)
        card.addSubview(sectionCheckbox)
        y += band.frame.height

        for (index, item) in items.enumerated() {
          if index > 0 {
            card.addHairline(atY: y, leading: leading + 8)
          }
          y += addItemRow(
            item,
            to: card,
            y: y,
            leading: leading + 8,
            countX: countX,
            countWidth: countWidth,
            checkboxX: checkboxX
          )
        }
        y += 6
      }
    }
    card.setFrameSize(NSSize(width: width, height: y))
    return card
  }

  private func addItemRow(
    _ item: RimeFlowDictionaryItem,
    to card: RimeFlowSettingsCardView,
    y: CGFloat,
    leading: CGFloat,
    countX: CGFloat,
    countWidth: CGFloat,
    checkboxX: CGFloat
  ) -> CGFloat {
    let textWidth = countX - leading - 8
    let title = rimeFlowSettingsLabel(item.title, size: 12.5, weight: .medium)
    title.frame = NSRect(x: leading, y: y + 5, width: textWidth, height: 18)
    title.toolTip = item.title
    card.addSubview(title)

    let detail = rimeFlowSettingsWrappingLabel(item.summary, size: 11)
    detail.maximumNumberOfLines = 2
    detail.toolTip = item.summary
    let detailHeight = min(32, max(15, rimeFlowSettingsWrappedHeight(
      item.summary,
      width: textWidth,
      font: detail.font ?? NSFont.systemFont(ofSize: 11)
    )))
    detail.frame = NSRect(x: leading, y: y + 24, width: textWidth, height: detailHeight)
    card.addSubview(detail)

    let rowHeight = detail.frame.maxY - y + 6
    let size = trailingLabel(item.formattedSize ?? "大小未知")
    size.frame = NSRect(x: countX, y: y + (rowHeight - 16) / 2, width: countWidth, height: 16)
    card.addSubview(size)

    let isEnabled = enabledIDs.contains(item.id)
    let checkbox = selectionCheckbox(
      title: item.title,
      identifier: item.id,
      state: isEnabled ? .on : .off,
      bulk: false,
      action: #selector(itemCheckboxChanged(_:))
    )
    checkbox.frame = NSRect(x: checkboxX, y: y + (rowHeight - 22) / 2, width: 22, height: 22)
    card.addSubview(checkbox)
    return rowHeight
  }

  private func trailingLabel(_ text: String) -> NSTextField {
    let label = rimeFlowSettingsLabel(text, size: 11, color: RimeFlowSettingsStyle.secondaryText)
    label.font = NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .regular)
    label.alignment = .right
    return label
  }

  private func selectionCheckbox(
    title: String,
    identifier: String,
    state: NSControl.StateValue,
    bulk: Bool,
    action: Selector
  ) -> NSButton {
    let checkbox = NSButton(checkboxWithTitle: "", target: self, action: action)
    checkbox.allowsMixedState = bulk
    checkbox.state = state
    checkbox.isEnabled = !unmanagedOverride
    checkbox.identifier = NSUserInterfaceItemIdentifier(identifier)
    checkbox.toolTip = bulk ? "切换\(title)" : "\(state == .on ? "停用" : "启用")\(title)"
    checkbox.setAccessibilityLabel(title)
    return checkbox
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

  private func updateSummary() {
    guard let catalog else {
      return
    }
    let active = catalog.optionalItems.filter { enabledIDs.contains($0.id) }
    let bytes = catalog.fixedImports.reduce(0) { $0 + ($1.sizeBytes ?? 0) }
      + active.reduce(0) { $0 + ($1.sizeBytes ?? 0) }
    summaryLabel.stringValue =
      "已启用 \(active.count)/\(catalog.optionalItems.count) 项扩展 · 共约 \(formatBytes(bytes))"
    fixedSummary.stringValue = "基础字词 · \(catalog.fixedImports.count) 项常开"
    policyLabel.stringValue = unmanagedOverride
      ? "检测到手工维护的 rime_ice.dict.yaml，已暂停自动管理。"
      : "扩展词库均随应用提供并经过校验。启停操作只更新受管的雾凇词库配置。"
  }

  private func formatBytes(_ bytes: Int) -> String {
    let formatter = ByteCountFormatter()
    formatter.countStyle = .file
    formatter.allowedUnits = [.useKB, .useMB]
    return formatter.string(fromByteCount: Int64(bytes))
  }

  @objc private func searchChanged() {
    searchText = searchField.stringValue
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
