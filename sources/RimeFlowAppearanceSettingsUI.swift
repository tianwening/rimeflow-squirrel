import AppKit
import QuartzCore

private enum RimeFlowAppearanceAdvancedTab: Int, CaseIterable {
  case text
  case layout
  case effects
  case behavior

  var title: String {
    switch self {
    case .text:
      return "文字与格式"
    case .layout:
      return "排列与间距"
    case .effects:
      return "边框与效果"
    case .behavior:
      return "显示与行为"
    }
  }
}

final class RimeFlowAppearanceSettingsPage: NSObject, RimeFlowSettingsPage, NSTextFieldDelegate {
  let view: NSView
  var onExitAdvanced: (() -> Void)?

  private let root = RimeFlowSettingsFlippedView(frame: .zero)
  private let scrollView = NSScrollView(frame: .zero)
  private let document = RimeFlowSettingsFlippedView(frame: .zero)
  private let heading = rimeFlowSettingsLabel("外观与皮肤", size: 22, weight: .semibold)
  private let backButton = NSButton(title: "‹ 常用设置", target: nil, action: nil)
  private let modeControl = NSSegmentedControl(
    labels: RimeFlowAppearanceMode.allCases.map(\.title),
    trackingMode: .selectOne,
    target: nil,
    action: nil
  )
  private let statusLabel = rimeFlowSettingsLabel(
    "当前预览与已生效配置一致。",
    size: 11.5,
    color: RimeFlowSettingsStyle.secondaryText
  )
  private let resetButton = NSButton(title: "恢复默认", target: nil, action: nil)
  private let cancelButton = NSButton(title: "取消", target: nil, action: nil)
  private let applyButton = NSButton(title: "应用", target: nil, action: nil)
  private let openDirectoryButton = NSButton(title: "打开主题目录", target: nil, action: nil)

  private let onOpenDevices: () -> Void
  private var catalog = RimeFlowThemeCatalog(themes: [], issues: [])
  private var activeRecord: RimeFlowThemeRecord?
  private var selectedRecord: RimeFlowThemeRecord?
  private var savedAppearance: RimeFlowAppearanceMode = .system
  private var savedThemeID: String?
  private var savedLayout: RimeFlowCandidateLayout = .horizontal
  private var savedPageSize = 7
  private var savedStyle = RimeFlowStylePreferences.defaults
  private var draftAppearance: RimeFlowAppearanceMode = .system
  private var draftLayout: RimeFlowCandidateLayout = .horizontal
  private var draftPageSize = 7
  private var draftStyle = RimeFlowStylePreferences.defaults
  private var showsAdvanced = false
  private var advancedTab: RimeFlowAppearanceAdvancedTab = .text
  private var hasLoaded = false
  private var isRendering = false
  private var isApplying = false
  private var lastDocumentWidth: CGFloat = 0
  private var editorController: RimeFlowThemeEditorController?
  private var expandedPreviewController: RimeFlowExpandedPreviewWindowController?
  private var batchController: RimeFlowThemeBatchWindowController?
  private var draftCandidateFormat = ""
  private var draftCandidateFont = ""
  private var previewView: RimeFlowThemePreviewView?

  init(onOpenDevices: @escaping () -> Void) {
    self.onOpenDevices = onOpenDevices
    view = root
    super.init()
    buildShell()
  }

  func didBecomeVisible() {
    if !hasLoaded || !hasDraftChanges {
      loadFromStore()
    } else {
      updateStatus()
    }
  }

  func showAdvanced() {
    showsAdvanced = true
    loadFromStore()
    scrollView.contentView.scroll(to: .zero)
  }

  func willCloseWindow() {
    editorController?.close()
    editorController = nil
    batchController?.close()
    batchController = nil
    expandedPreviewController?.close()
    expandedPreviewController = nil
    if hasDraftChanges {
      hasLoaded = false
    }
  }

  private func buildShell() {
    root.onLayout = { [weak self] in
      self?.layoutPage()
    }

    root.addSubview(heading)

    configureLinkButton(backButton, alignment: .left)
    backButton.target = self
    backButton.action = #selector(toggleAdvanced)
    root.addSubview(backButton)

    modeControl.target = self
    modeControl.action = #selector(appearanceChanged(_:))
    root.addSubview(modeControl)

    scrollView.borderType = .noBorder
    scrollView.drawsBackground = false
    scrollView.hasVerticalScroller = true
    scrollView.autohidesScrollers = true
    scrollView.documentView = document
    root.addSubview(scrollView)

    openDirectoryButton.bezelStyle = .rounded
    openDirectoryButton.image = NSImage(systemSymbolName: "folder", accessibilityDescription: nil)
    openDirectoryButton.imagePosition = .imageLeading
    openDirectoryButton.target = self
    openDirectoryButton.action = #selector(openThemeDirectory)
    root.addSubview(openDirectoryButton)

    resetButton.bezelStyle = .rounded
    resetButton.image = NSImage(
      systemSymbolName: "arrow.counterclockwise",
      accessibilityDescription: nil
    )
    resetButton.imagePosition = .imageLeading
    resetButton.target = self
    resetButton.action = #selector(resetDefaults)
    root.addSubview(resetButton)

    root.addSubview(statusLabel)

    cancelButton.bezelStyle = .rounded
    cancelButton.keyEquivalent = "\u{1b}"
    cancelButton.target = self
    cancelButton.action = #selector(cancelChanges)
    root.addSubview(cancelButton)

    applyButton.bezelStyle = .rounded
    applyButton.keyEquivalent = "\r"
    applyButton.target = self
    applyButton.action = #selector(applyChanges)
    root.addSubview(applyButton)
  }

  private func layoutPage() {
    let width = root.bounds.width
    let height = root.bounds.height
    let margin = RimeFlowSettingsStyle.pageMargin
    let scrollerGutter: CGFloat = 16
    let contentWidth = max(320, width - margin * 2 - scrollerGutter)

    updateHeader(width: width, margin: margin)

    let footerHeight: CGFloat = 64
    let footerY = max(0, height - footerHeight)
    scrollView.frame = NSRect(
      x: margin,
      y: 62,
      width: contentWidth + scrollerGutter,
      height: max(0, footerY - 70)
    )

    openDirectoryButton.frame = NSRect(x: margin, y: footerY + 16, width: 128, height: 30)
    resetButton.frame = NSRect(x: margin + 138, y: footerY + 16, width: 104, height: 30)
    statusLabel.frame = NSRect(
      x: margin + 252,
      y: footerY + 22,
      width: max(120, contentWidth - 252 - 190),
      height: 18
    )
    cancelButton.frame = NSRect(
      x: max(margin, width - margin - 178),
      y: footerY + 15,
      width: 82,
      height: 32
    )
    applyButton.frame = NSRect(
      x: max(margin, width - margin - 88),
      y: footerY + 15,
      width: 88,
      height: 32
    )

    let documentWidth = max(300, contentWidth)
    if abs(documentWidth - lastDocumentWidth) > 0.5 {
      lastDocumentWidth = documentWidth
      renderDocument()
    }
  }

  private func loadFromStore() {
    isRendering = true
    catalog = RimeFlowThemeRuntime.shared.loadCatalog()
    let config = NSApp.squirrelAppDelegate.config
    activeRecord = RimeFlowThemeRuntime.shared.activeTheme(in: catalog, config: config)
    savedThemeID = activeRecord?.identifier
    selectedRecord = activeRecord

    savedAppearance = RimeFlowThemeRuntime.shared.loadAppearanceMode()
    savedLayout = RimeFlowThemeRuntime.shared.currentLayout(config: config)
    savedPageSize = RimeFlowThemeRuntime.shared.currentPageSize()
    savedStyle = RimeFlowThemeRuntime.shared.currentStylePreferences(config: config)

    draftAppearance = savedAppearance
    draftLayout = savedLayout
    draftPageSize = savedPageSize
    draftStyle = savedStyle
    draftCandidateFormat = draftStyle.candidateFormat
    draftCandidateFont = draftStyle.fontFace
    hasLoaded = true
    isRendering = false
    renderDocument()
  }

  private var hasThemeDraftChange: Bool {
    selectedRecord?.identifier != savedThemeID
  }

  private var hasDraftChanges: Bool {
    draftAppearance != savedAppearance
      || draftLayout != savedLayout
      || draftPageSize != savedPageSize
      || draftStyle != savedStyle
      || hasThemeDraftChange
  }

  private func renderDocument() {
    guard !isRendering else {
      return
    }
    isRendering = true
    let width = max(300, lastDocumentWidth > 0 ? lastDocumentWidth : 700)
    document.subviews.forEach { $0.removeFromSuperview() }
    previewView = nil

    let height: CGFloat
    if showsAdvanced {
      height = renderAdvanced(width: width)
    } else {
      height = renderCommon(width: width)
    }
    document.frame = NSRect(
      x: 0,
      y: 0,
      width: width,
      height: max(height, scrollView.contentSize.height)
    )
    updateHeader(
      width: root.bounds.width,
      margin: RimeFlowSettingsStyle.pageMargin
    )
    updateStatus()
    isRendering = false
  }

  private func updateHeader(width: CGFloat, margin: CGFloat) {
    if showsAdvanced {
      backButton.isHidden = false
      backButton.frame = NSRect(x: margin - 4, y: 28, width: 94, height: 22)
      heading.stringValue = "高级设置"
      heading.frame = NSRect(x: margin + 94, y: 22, width: 300, height: 32)
    } else {
      backButton.isHidden = true
      heading.stringValue = "外观与皮肤"
      heading.frame = NSRect(x: margin, y: 22, width: 300, height: 32)
    }
    modeControl.frame = NSRect(
      x: max(margin, width - margin - 240),
      y: 24,
      width: 240,
      height: 28
    )
    modeControl.selectedSegment =
      RimeFlowAppearanceMode.allCases.firstIndex(of: draftAppearance) ?? 0
  }

  private func renderCommon(width: CGFloat) -> CGFloat {
    let split = width >= Self.splitMinWidth
    let previewBottom = addPreviewPanel(
      y: 0,
      width: width,
      height: split ? RimeFlowThemePreviewView.splitHeight : RimeFlowThemePreviewView.compactHeight
    )
    let columnsTop = previewBottom + (split ? 12 : 16)
    let leftWidth = split ? floor(width * 0.55) : width
    let gridBottom = addSkins(y: columnsTop, width: leftWidth, split: split)
    let rightX = split ? leftWidth + Self.splitColumnGap : 0
    let rightWidth = width - rightX
    let cardTop = split ? columnsTop : gridBottom + 16
    let windowHeader = NSView(frame: NSRect(x: rightX, y: cardTop, width: rightWidth, height: 30))
    let windowTitle = rimeFlowSettingsLabel("候选窗", size: 13, weight: .semibold)
    windowTitle.frame = NSRect(x: 2, y: 6, width: 60, height: 18)
    windowHeader.addSubview(windowTitle)
    let advancedLink = makeLinkButton(title: "高级设置 ›", action: #selector(toggleAdvanced))
    advancedLink.frame = NSRect(x: rightWidth - 86, y: 4, width: 86, height: 22)
    windowHeader.addSubview(advancedLink)
    document.addSubview(windowHeader)

    let cardY = cardTop + 34
    let quickCard = makeCard(x: rightX, y: cardY, width: rightWidth, height: Self.rowHeight * 4)
    var rowY: CGFloat = 0

    let layoutControl = NSSegmentedControl(
      labels: RimeFlowCandidateLayout.allCases.map(\.title),
      trackingMode: .selectOne,
      target: self,
      action: #selector(layoutChanged(_:))
    )
    layoutControl.selectedSegment =
      RimeFlowCandidateLayout.allCases.firstIndex(of: draftLayout) ?? 0
    addRow(to: quickCard, y: rowY, title: "候选排列", control: layoutControl, controlWidth: 148)
    rowY += Self.rowHeight

    let pageSizePopUp = NSPopUpButton(frame: .zero, pullsDown: false)
    pageSizePopUp.addItems(withTitles: (3...9).map(String.init))
    pageSizePopUp.selectItem(at: max(0, min(6, draftPageSize - 3)))
    pageSizePopUp.target = self
    pageSizePopUp.action = #selector(pageSizeChanged(_:))
    addRow(to: quickCard, y: rowY, title: "每页候选数", control: pageSizePopUp, controlWidth: 72)
    rowY += Self.rowHeight

    let fontPopupWidth = max(150, min(220, rightWidth - 96))
    addRow(to: quickCard, y: rowY, title: "候选字体", control: makeFontPopup(), controlWidth: fontPopupWidth)
    rowY += Self.rowHeight

    let fontControl = makeNumberControl(range: 12...28, value: draftStyle.fontPoint) {
      [weak self] value in
      self?.draftStyle.fontPoint = value
      self?.draftDidChange()
    }
    addRow(
      to: quickCard,
      y: rowY,
      title: "字号",
      control: fontControl,
      controlWidth: 88,
      separator: false
    )

    return max(gridBottom, quickCard.frame.maxY)
  }

  private func addSkins(y: CGFloat, width: CGFloat, split: Bool) -> CGFloat {
    let header = NSView(frame: NSRect(x: 0, y: y, width: width, height: 30))
    let title = rimeFlowSettingsLabel("皮肤", size: 13, weight: .semibold)
    title.frame = NSRect(x: 2, y: 6, width: 34, height: 18)
    header.addSubview(title)
    let grid = RimeFlowSkinGridView(frame: NSRect(x: 0, y: y + 34, width: width, height: 0))
    let columns = split ? 3 : max(3, min(6, Int((width + 10) / 112)))
    let capacity = columns * 2
    let paged = catalog.themes.count > capacity
    let addButton = makeAddSkinButton()
    let editButton = makeHeaderButton(title: "编辑", action: #selector(editTheme))
    let deleteButton = makeHeaderButton(title: "删除", action: #selector(deleteSelectedTheme))
    var actions = [editButton, deleteButton]
    if !catalog.userThemes.isEmpty {
      let batch = makeHeaderButton(title: split ? "管理" : "批量管理", action: #selector(openBatchManagement))
      batch.toolTip = "批量管理自定义皮肤"
      actions.insert(batch, at: 0)
    }
    var actionX = width
    for button in actions.reversed() {
      let buttonWidth = ceil(button.attributedTitle.size().width) + 22
      actionX -= buttonWidth
      button.frame = NSRect(x: actionX, y: 2, width: buttonWidth, height: 26)
      header.addSubview(button)
      actionX -= 8
    }
    let addWidth = ceil(addButton.attributedTitle.size().width) + 30
    addButton.frame = NSRect(x: 44, y: 2, width: addWidth, height: 26)
    header.addSubview(addButton)
    if paged {
      grid.pager.frame = NSRect(x: addButton.frame.maxX + 8, y: 2, width: 72, height: 26)
      header.addSubview(grid.pager)
    } else if actionX - addButton.frame.maxX >= 70 {
      let hint = rimeFlowSettingsLabel("内置只读", size: 11.5, color: RimeFlowSettingsStyle.secondaryText)
      hint.frame = NSRect(
        x: addButton.frame.maxX + 10,
        y: 7,
        width: actionX - addButton.frame.maxX - 18,
        height: 16
      )
      header.addSubview(hint)
    }
    let editable = selectedRecord?.isUserTheme == true
    grid.onSelectionVisibilityChange = { visible in
      editButton.isEnabled = editable && visible
      deleteButton.isEnabled = editable && visible
    }
    grid.onSelect = { [weak self] theme in
      guard let self, self.selectedRecord?.identifier != theme.identifier else { return }
      self.selectedRecord = theme
      self.renderDocument()
      self.draftDidChange()
    }
    grid.configure(
      themes: catalog.themes,
      selectedID: selectedRecord?.identifier,
      appliedID: activeRecord?.identifier,
      columns: columns
    )
    document.addSubview(header)
    document.addSubview(grid)
    return grid.frame.maxY
  }

  private func renderAdvanced(width: CGFloat) -> CGFloat {
    var y: CGFloat = 0
    y = addPreviewPanel(y: y, width: width) + 6

    let tabBar = NSView(frame: NSRect(x: 0, y: y, width: width, height: 42))
    let buttonWidth: CGFloat = 96
    for tab in RimeFlowAppearanceAdvancedTab.allCases {
      let button = RimeFlowUnderlineTabButton(
        frame: NSRect(
          x: CGFloat(tab.rawValue) * buttonWidth,
          y: 4,
          width: buttonWidth,
          height: 30
        )
      )
      button.title = tab.title
      button.tag = tab.rawValue
      button.isChosen = tab == advancedTab
      button.target = self
      button.action = #selector(advancedTabClicked(_:))
      tabBar.addSubview(button)
    }
    let divider = NSView(frame: NSRect(x: 0, y: 41, width: width, height: 1))
    divider.wantsLayer = true
    divider.layer?.backgroundColor = RimeFlowSettingsStyle.hairline.cgColor
    tabBar.addSubview(divider)
    document.addSubview(tabBar)
    y += 52

    switch advancedTab {
    case .text:
      y = renderTextTab(y: y, width: width)
    case .layout:
      y = renderLayoutTab(y: y, width: width)
    case .effects:
      y = renderEffectsTab(y: y, width: width)
    case .behavior:
      y = renderBehaviorTab(y: y, width: width)
    }
    return y
  }

  private func renderTextTab(y startY: CGFloat, width: CGFloat) -> CGFloat {
    var y = startY
    let fonts = makeCard(x: 0, y: y, width: width, height: Self.rowHeight * 3)
    var rowY: CGFloat = 0

    let popup = makeFontPopup()
    let candidateSize = makeNumberControl(
      range: 12...28,
      value: draftStyle.fontPoint
    ) { [weak self] value in
      self?.draftStyle.fontPoint = value
      self?.draftDidChange()
    }
    addFontRow(
      to: fonts,
      y: rowY,
      title: "候选字体",
      popup: popup,
      sizeTitle: "字号",
      sizeControl: candidateSize,
      sizeWidth: 88
    )
    rowY += Self.rowHeight

    let labelSize = makeNumberControl(
      range: 9...22,
      value: draftStyle.labelFontPoint
    ) { [weak self] value in
      self?.draftStyle.labelFontPoint = value
      self?.draftDidChange()
    }
    addRow(to: fonts, y: rowY, title: "序号字号", control: labelSize, controlWidth: 88)
    rowY += Self.rowHeight

    let commentSize = makeNumberControl(
      range: 9...22,
      value: draftStyle.commentFontPoint
    ) { [weak self] value in
      self?.draftStyle.commentFontPoint = value
      self?.draftDidChange()
    }
    addRow(
      to: fonts,
      y: rowY,
      title: "注解字号",
      control: commentSize,
      controlWidth: 88,
      separator: false
    )
    y += Self.rowHeight * 3 + 12

    let note = "可用占位符：[label]、[candidate]、[comment] 与空格。候选字号 12–28，序号与注解 9–22。"
    let noteHeight = footnoteHeight(note, width: width - 32)
    let format = makeCard(
      x: 0,
      y: y,
      width: width,
      height: Self.rowHeight * 2 + 4 + noteHeight + 14
    )
    rowY = 0

    let preset = NSSegmentedControl(
      labels: ["1 词", "1. 词", "1 词 注", "自定义"],
      trackingMode: .selectOne,
      target: self,
      action: #selector(formatPresetChanged(_:))
    )
    if let index = RimeFlowStylePreferences.formatPresets.firstIndex(
      where: { $0.value == draftStyle.candidateFormat }
    ) {
      preset.selectedSegment = index
    } else {
      preset.selectedSegment = 3
    }
    addRow(to: format, y: rowY, title: "格式预设", control: preset, controlWidth: 288)
    rowY += Self.rowHeight

    let field = NSTextField(frame: .zero)
    field.stringValue = draftStyle.candidateFormat
    field.font = NSFont.monospacedSystemFont(ofSize: 11.5, weight: .regular)
    field.identifier = NSUserInterfaceItemIdentifier("candidateFormat")
    field.delegate = self
    addRow(
      to: format,
      y: rowY,
      title: "格式模板",
      control: field,
      controlWidth: min(360, max(160, width - 130)),
      separator: false
    )
    rowY += Self.rowHeight
    _ = addFootnote(note, to: format, y: rowY + 4)
    return y + format.frame.height
  }

  private func renderLayoutTab(y startY: CGFloat, width: CGFloat) -> CGFloat {
    var y = startY
    let note = "以上设置对当前客户端生效。Windows 的竖排、对齐、边距等平台专属项由 Windows 设置中心保存，macOS 不会覆盖它们。"
    let noteHeight = footnoteHeight(note, width: width - 32)
    let card = makeCard(
      x: 0,
      y: y,
      width: width,
      height: Self.rowHeight * 4 + 4 + noteHeight + 14
    )
    var rowY: CGFloat = 0

    let control = NSSegmentedControl(
      labels: RimeFlowCandidateLayout.allCases.map(\.title),
      trackingMode: .selectOne,
      target: self,
      action: #selector(layoutChanged(_:))
    )
    control.selectedSegment = RimeFlowCandidateLayout.allCases.firstIndex(of: draftLayout) ?? 0
    addRow(to: card, y: rowY, title: "候选排列", control: control, controlWidth: 148)
    rowY += Self.rowHeight

    let popup = NSPopUpButton(frame: .zero, pullsDown: false)
    popup.addItems(withTitles: (3...9).map(String.init))
    popup.selectItem(at: max(0, min(6, draftPageSize - 3)))
    popup.target = self
    popup.action = #selector(pageSizeChanged(_:))
    addRow(to: card, y: rowY, title: "每页候选数", control: popup, controlWidth: 72)
    rowY += Self.rowHeight

    let line = makeNumberControl(
      range: 0...24,
      value: draftStyle.lineSpacing
    ) { [weak self] value in
      self?.draftStyle.lineSpacing = value
      self?.draftDidChange()
    }
    addRow(to: card, y: rowY, title: "候选行距", control: line, controlWidth: 92)
    rowY += Self.rowHeight

    let preedit = makeNumberControl(
      range: 0...24,
      value: draftStyle.preeditSpacing
    ) { [weak self] value in
      self?.draftStyle.preeditSpacing = value
      self?.draftDidChange()
    }
    addRow(
      to: card,
      y: rowY,
      title: "编码间距",
      control: preedit,
      controlWidth: 92,
      separator: false
    )
    rowY += Self.rowHeight
    _ = addFootnote(note, to: card, y: rowY + 4)
    return y + card.frame.height
  }

  private func renderEffectsTab(y startY: CGFloat, width: CGFloat) -> CGFloat {
    var y = startY
    let geometry = makeCard(x: 0, y: y, width: width, height: Self.rowHeight * 4)
    var rowY: CGFloat = 0

    let panelRadius = makeNumberControl(range: 0...24, value: draftStyle.cornerRadius) {
      [weak self] value in
      self?.draftStyle.cornerRadius = value
      self?.draftDidChange()
    }
    addRow(to: geometry, y: rowY, title: "面板圆角", control: panelRadius, controlWidth: 92)
    rowY += Self.rowHeight

    let highlightRadius = makeNumberControl(
      range: 0...20,
      value: draftStyle.hilitedCornerRadius
    ) { [weak self] value in
      self?.draftStyle.hilitedCornerRadius = value
      self?.draftDidChange()
    }
    addRow(to: geometry, y: rowY, title: "选中圆角", control: highlightRadius, controlWidth: 92)
    rowY += Self.rowHeight

    let widthControl = makeNumberControl(range: 0...8, value: draftStyle.borderWidth) {
      [weak self] value in
      self?.draftStyle.borderWidth = value
      self?.draftDidChange()
    }
    addRow(to: geometry, y: rowY, title: "边框宽度", control: widthControl, controlWidth: 92)
    rowY += Self.rowHeight

    let heightControl = makeNumberControl(range: 0...8, value: draftStyle.borderHeight) {
      [weak self] value in
      self?.draftStyle.borderHeight = value
      self?.draftDidChange()
    }
    addRow(
      to: geometry,
      y: rowY,
      title: "边框高度",
      control: heightControl,
      controlWidth: 92,
      separator: false
    )
    y += Self.rowHeight * 4 + 12

    let surface = makeCard(x: 0, y: y, width: width, height: Self.rowHeight * 3)
    rowY = 0

    let slider = NSSlider(
      value: Double(draftStyle.alphaPercent),
      minValue: 50,
      maxValue: 100,
      target: self,
      action: #selector(alphaChanged(_:))
    )
    slider.isContinuous = true
    let alphaLabel = rimeFlowSettingsLabel(
      "\(draftStyle.alphaPercent)%",
      size: 12,
      color: RimeFlowSettingsStyle.secondaryText
    )
    alphaLabel.tag = 2401
    addSliderRow(
      to: surface,
      y: rowY,
      title: "面板不透明度",
      slider: slider,
      valueLabel: alphaLabel
    )
    rowY += Self.rowHeight

    let shadow = makeNumberControl(range: 0...12, value: draftStyle.shadowSize) {
      [weak self] value in
      self?.draftStyle.shadowSize = value
      self?.draftDidChange()
    }
    addRow(to: surface, y: rowY, title: "高亮阴影", control: shadow, controlWidth: 92)
    rowY += Self.rowHeight

    let glass = NSSwitch()
    glass.target = self
    glass.action = #selector(translucencyChanged(_:))
    glass.state = draftStyle.translucency ? .on : .off
    glass.setAccessibilityLabel("半透明毛玻璃")
    glass.toolTip = "启用半透明毛玻璃（透明背景时可见）"
    addRow(
      to: surface,
      y: rowY,
      title: "半透明毛玻璃",
      control: glass,
      controlWidth: 40,
      controlHeight: 22,
      separator: false
    )
    return y + Self.rowHeight * 3
  }

  private func renderBehaviorTab(y startY: CGFloat, width: CGFloat) -> CGFloat {
    var y = startY
    let positionNote = "自定义 app_options 规则可能单独覆盖此项。"
    let positionNoteHeight = footnoteHeight(positionNote, width: width - 32)
    let input = makeCard(
      x: 0,
      y: y,
      width: width,
      height: Self.rowHeight + 4 + positionNoteHeight + 14
    )
    let inline = NSSegmentedControl(
      labels: ["输入框内", "候选窗顶部"],
      trackingMode: .selectOne,
      target: self,
      action: #selector(inlinePreeditChanged(_:))
    )
    inline.selectedSegment = draftStyle.inlinePreedit ? 0 : 1
    addRow(
      to: input,
      y: 0,
      title: "编码显示位置",
      control: inline,
      controlWidth: 224,
      separator: false
    )
    _ = addFootnote(positionNote, to: input, y: Self.rowHeight + 4)
    y += input.frame.height + 12

    let toggles = makeCard(x: 0, y: y, width: width, height: Self.rowHeight * 3)
    let toggleRows: [(String, Selector, Bool)] = [
      ("在输入框中预览候选词", #selector(inlineCandidateChanged(_:)), draftStyle.inlineCandidate),
      ("显示翻页箭头", #selector(showPagingChanged(_:)), draftStyle.showPaging),
      (
        "记忆候选窗尺寸（减少输入时左右跳动）",
        #selector(memorizeSizeChanged(_:)),
        draftStyle.memorizeSize
      ),
    ]
    for (index, entry) in toggleRows.enumerated() {
      let toggle = NSSwitch()
      toggle.target = self
      toggle.action = entry.1
      toggle.state = entry.2 ? .on : .off
      toggle.setAccessibilityLabel(entry.0)
      addRow(
        to: toggles,
        y: CGFloat(index) * Self.rowHeight,
        title: entry.0,
        control: toggle,
        controlWidth: 40,
        controlHeight: 22,
        separator: index < toggleRows.count - 1
      )
    }
    y += Self.rowHeight * 3 + 12

    let notification = makeCard(x: 0, y: y, width: width, height: Self.rowHeight)
    let control = NSSegmentedControl(
      labels: RimeFlowNotificationMode.allCases.map(\.title),
      trackingMode: .selectOne,
      target: self,
      action: #selector(notificationModeChanged(_:))
    )
    control.selectedSegment =
      RimeFlowNotificationMode.allCases.firstIndex(of: draftStyle.notificationMode) ?? 0
    addRow(
      to: notification,
      y: 0,
      title: "状态提示",
      control: control,
      controlWidth: 250,
      separator: false
    )
    y += Self.rowHeight + 12

    let platformNote = "以上均为 macOS 原生能力。Windows 的悬停、滚轮翻页、点击截屏、托盘显示、增强定位与独立暗色主题保留在 Windows 设置页中。"
    let platformNoteHeight = footnoteHeight(platformNote, width: width - 32)
    let platform = makeCard(x: 0, y: y, width: width, height: platformNoteHeight + 26)
    _ = addFootnote(platformNote, to: platform, y: 13)
    return y + platform.frame.height
  }

  private static let rowHeight: CGFloat = 42
  private static let splitMinWidth: CGFloat = 640
  private static let splitColumnGap: CGFloat = 16

  private func addPreviewPanel(
    y: CGFloat,
    width: CGFloat,
    height: CGFloat = RimeFlowThemePreviewView.compactHeight
  ) -> CGFloat {
    let preview = RimeFlowThemePreviewView(frame: NSRect(x: 0, y: y, width: width, height: height))
    preview.showsLandscape = height == RimeFlowThemePreviewView.splitHeight
    preview.contentTopInset = preview.showsLandscape ? 51 : 36
    preview.wantsLayer = true
    previewView = preview
    applyPreview(to: preview)
    document.addSubview(preview)

    let eye = NSImageView(frame: NSRect(x: 18, y: 14, width: 14, height: 14))
    eye.image = NSImage(systemSymbolName: "eye", accessibilityDescription: nil)?
      .withSymbolConfiguration(NSImage.SymbolConfiguration(pointSize: 10.5, weight: .regular))
    eye.contentTintColor = RimeFlowSettingsStyle.secondaryText
    preview.addSubview(eye)
    let caption = rimeFlowSettingsLabel(
      "实时预览",
      size: 11.5,
      weight: .medium,
      color: RimeFlowSettingsStyle.secondaryText
    )
    caption.frame = NSRect(x: 36, y: 12, width: width - 136, height: 16)
    if let selectedRecord {
      caption.stringValue = "实时预览  ·  \(selectedRecord.title)"
    }
    preview.addSubview(caption)
    let expandButton = makeLinkButton(title: "完整预览", action: #selector(expandPreview))
    expandButton.frame = NSRect(x: width - 82, y: 10, width: 66, height: 20)
    preview.addSubview(expandButton)
    return y + height
  }

  private func fadePreviewTransition() {
    guard let layer = previewView?.layer else {
      return
    }
    let transition = CATransition()
    transition.type = .fade
    transition.duration = 0.16
    transition.timingFunction = CAMediaTimingFunction(name: .easeOut)
    layer.add(transition, forKey: "rimeflow.previewTransition")
  }

  private func configureLinkButton(_ button: NSButton, alignment: NSTextAlignment) {
    button.isBordered = false
    button.setButtonType(.momentaryChange)
    button.focusRingType = .none
    let paragraph = NSMutableParagraphStyle()
    paragraph.alignment = alignment
    button.attributedTitle = NSAttributedString(
      string: button.title,
      attributes: [
        .font: NSFont.systemFont(ofSize: 12.5, weight: .medium),
        .foregroundColor: RimeFlowSettingsStyle.accent,
        .paragraphStyle: paragraph,
      ]
    )
  }

  private func makeLinkButton(title: String, action: Selector) -> NSButton {
    let button = NSButton(title: title, target: self, action: action)
    configureLinkButton(button, alignment: .right)
    return button
  }

  private func makeHeaderButton(title: String, action: Selector) -> NSButton {
    let button = NSButton(title: title, target: self, action: action)
    button.bezelStyle = .rounded
    button.controlSize = .small
    button.font = NSFont.systemFont(ofSize: 12)
    return button
  }
  private func makeAddSkinButton() -> NSButton {
    let button = NSButton(title: "自定义", target: self, action: #selector(copyTheme))
    button.isBordered = false
    button.setButtonType(.momentaryChange)
    button.focusRingType = .none
    button.image = NSImage(systemSymbolName: "plus", accessibilityDescription: nil)?
      .withSymbolConfiguration(NSImage.SymbolConfiguration(pointSize: 10.5, weight: .medium))
    button.imagePosition = .imageLeading
    button.imageScaling = .scaleNone
    button.contentTintColor = RimeFlowSettingsStyle.accent
    button.attributedTitle = NSAttributedString(
      string: "自定义",
      attributes: [
        .font: NSFont.systemFont(ofSize: 12, weight: .medium),
        .foregroundColor: RimeFlowSettingsStyle.accent,
      ]
    )
    button.toolTip = "新建自定义皮肤"
    button.setAccessibilityLabel("新建自定义皮肤")
    return button
  }


  private func addRow(
    to card: RimeFlowSettingsCardView,
    y: CGFloat,
    title: String,
    control: NSView,
    controlWidth: CGFloat,
    controlHeight: CGFloat = 28,
    separator: Bool = true
  ) {
    let label = rimeFlowSettingsLabel(title, size: 12.5)
    label.frame = NSRect(x: 16, y: y + (Self.rowHeight - 18) / 2, width: 220, height: 18)
    card.addSubview(label)
    control.frame = NSRect(
      x: card.bounds.width - 16 - controlWidth,
      y: y + (Self.rowHeight - controlHeight) / 2,
      width: controlWidth,
      height: controlHeight
    )
    card.addSubview(control)
    if separator {
      card.addHairline(atY: y + Self.rowHeight - 1)
    }
  }

  private func addFontRow(
    to card: RimeFlowSettingsCardView,
    y: CGFloat,
    title: String,
    popup: NSPopUpButton,
    sizeTitle: String,
    sizeControl: NSView,
    sizeWidth: CGFloat
  ) {
    let label = rimeFlowSettingsLabel(title, size: 12.5)
    label.frame = NSRect(x: 16, y: y + (Self.rowHeight - 18) / 2, width: 120, height: 18)
    card.addSubview(label)
    let sizeX = card.bounds.width - 16 - sizeWidth
    sizeControl.frame = NSRect(x: sizeX, y: y + 10, width: sizeWidth, height: 28)
    card.addSubview(sizeControl)
    let sizeLabel = rimeFlowSettingsLabel(sizeTitle, size: 12)
    sizeLabel.textColor = RimeFlowSettingsStyle.secondaryText
    sizeLabel.alignment = .right
    sizeLabel.frame = NSRect(x: sizeX - 46, y: y + 16, width: 38, height: 16)
    card.addSubview(sizeLabel)
    popup.frame = NSRect(x: sizeX - 46 - 12 - 210, y: y + 10, width: 210, height: 28)
    card.addSubview(popup)
    card.addHairline(atY: y + Self.rowHeight - 1)
  }

  private func addSliderRow(
    to card: RimeFlowSettingsCardView,
    y: CGFloat,
    title: String,
    slider: NSSlider,
    valueLabel: NSTextField
  ) {
    let label = rimeFlowSettingsLabel(title, size: 12.5)
    label.frame = NSRect(x: 16, y: y + (Self.rowHeight - 18) / 2, width: 140, height: 18)
    card.addSubview(label)
    let trailing = card.bounds.width - 16
    valueLabel.alignment = .right
    valueLabel.frame = NSRect(x: trailing - 52, y: y + (Self.rowHeight - 18) / 2, width: 52, height: 18)
    card.addSubview(valueLabel)
    let sliderWidth: CGFloat = 210
    slider.frame = NSRect(
      x: trailing - 52 - 14 - sliderWidth,
      y: y + (Self.rowHeight - 22) / 2,
      width: sliderWidth,
      height: 22
    )
    card.addSubview(slider)
    card.addHairline(atY: y + Self.rowHeight - 1)
  }

  @discardableResult
  private func addFootnote(_ text: String, to card: RimeFlowSettingsCardView, y: CGFloat) -> CGFloat {
    let width = card.bounds.width - 32
    let height = footnoteHeight(text, width: width)
    let label = NSTextField(wrappingLabelWithString: text)
    label.font = NSFont.systemFont(ofSize: 11.5)
    label.textColor = RimeFlowSettingsStyle.secondaryText
    label.frame = NSRect(x: 16, y: y, width: width, height: height)
    card.addSubview(label)
    return height
  }

  private func footnoteHeight(_ text: String, width: CGFloat) -> CGFloat {
    let rect = (text as NSString).boundingRect(
      with: NSSize(width: max(60, width), height: .greatestFiniteMagnitude),
      options: [.usesLineFragmentOrigin, .usesFontLeading],
      attributes: [.font: NSFont.systemFont(ofSize: 11.5)]
    )
    return ceil(rect.height)
  }

  private func applyPreview(to preview: RimeFlowThemePreviewView) {
    preview.appearance = draftAppearance.appearance
    preview.config = NSApp.squirrelAppDelegate.config
    preview.lightSchemeID = selectedRecord?.lightSchemeID
    preview.darkSchemeID = selectedRecord?.darkSchemeID
    preview.appearanceMode = draftAppearance
    preview.layout = draftLayout
    preview.pageSize = draftPageSize
    preview.stylePreferences = draftStyle
    preview.needsDisplay = true
  }

  private func makeCard(x: CGFloat, y: CGFloat, width: CGFloat, height: CGFloat) -> RimeFlowSettingsCardView {
    let card = RimeFlowSettingsCardView(frame: NSRect(x: x, y: y, width: width, height: height))
    document.addSubview(card)
    return card
  }

  private func makeFontPopup() -> NSPopUpButton {
    let popup = NSPopUpButton(frame: .zero, pullsDown: false)
    var matched = false
    for item in RimeFlowStylePreferences.commonFonts {
      popup.addItem(withTitle: item.title)
      popup.lastItem?.representedObject = item.value
      if item.value == draftStyle.fontFace {
        popup.select(popup.lastItem)
        matched = true
      }
    }
    if !matched {
      popup.addItem(withTitle: "自定义：\(draftStyle.fontFace)")
      popup.lastItem?.representedObject = draftStyle.fontFace
      popup.select(popup.lastItem)
    }
    popup.target = self
    popup.action = #selector(fontChanged(_:))
    return popup
  }

  private func makeNumberControl(
    range: ClosedRange<Int>,
    value: Int,
    onChange: @escaping (Int) -> Void
  ) -> RimeFlowNumberControl {
    let control = RimeFlowNumberControl(range: range)
    control.value = value
    control.onChange = onChange
    return control
  }


  private func draftDidChange() {
    guard !isRendering else {
      return
    }
    modeControl.selectedSegment =
      RimeFlowAppearanceMode.allCases.firstIndex(of: draftAppearance) ?? 0
    if let previewView {
      applyPreview(to: previewView)
    }
    if let expandedPreviewController {
      expandedPreviewController.update(
        config: NSApp.squirrelAppDelegate.config,
        theme: selectedRecord,
        appearance: draftAppearance,
        layout: draftLayout,
        pageSize: draftPageSize,
        style: draftStyle
      )
    }
    updateStatus()
  }

  private func updateStatus() {
    let dirty = hasDraftChanges
    applyButton.isEnabled = dirty && !isApplying
    cancelButton.isEnabled = dirty && !isApplying
    if isApplying {
      statusLabel.stringValue = "正在保存外观设置…"
    } else if dirty {
      statusLabel.stringValue = "预览尚未应用；点击「应用」后写入配置并生效。"
    } else {
      statusLabel.stringValue = "当前预览与已生效配置一致。"
    }
  }

  @objc private func toggleAdvanced() {
    if showsAdvanced, let onExitAdvanced {
      onExitAdvanced()
      return
    }
    showsAdvanced.toggle()
    scrollView.contentView.scroll(to: .zero)
    renderDocument()
  }

  @objc private func advancedTabClicked(_ sender: NSButton) {
    guard let tab = RimeFlowAppearanceAdvancedTab(rawValue: sender.tag) else {
      return
    }
    advancedTab = tab
    renderDocument()
  }

  @objc private func appearanceChanged(_ sender: NSSegmentedControl) {
    let modes = RimeFlowAppearanceMode.allCases
    guard modes.indices.contains(sender.selectedSegment) else {
      return
    }
    draftAppearance = modes[sender.selectedSegment]
    draftDidChange()
    fadePreviewTransition()
  }

  @objc private func layoutChanged(_ sender: NSSegmentedControl) {
    let layouts = RimeFlowCandidateLayout.allCases
    guard layouts.indices.contains(sender.selectedSegment) else {
      return
    }
    draftLayout = layouts[sender.selectedSegment]
    draftDidChange()
    fadePreviewTransition()
  }

  @objc private func pageSizeChanged(_ sender: NSPopUpButton) {
    draftPageSize = sender.indexOfSelectedItem + 3
    draftDidChange()
    fadePreviewTransition()
  }

  @objc private func fontChanged(_ sender: NSPopUpButton) {
    guard let value = sender.selectedItem?.representedObject as? String else {
      return
    }
    draftStyle.fontFace = value
    draftDidChange()
  }

  @objc private func inlinePreeditChanged(_ sender: NSSegmentedControl) {
    draftStyle.inlinePreedit = sender.selectedSegment == 0
    draftDidChange()
    fadePreviewTransition()
  }

  @objc private func inlineCandidateChanged(_ sender: NSControl) {
    draftStyle.inlineCandidate = toggleIsOn(sender)
    draftDidChange()
    fadePreviewTransition()
  }

  @objc private func showPagingChanged(_ sender: NSControl) {
    draftStyle.showPaging = toggleIsOn(sender)
    draftDidChange()
    fadePreviewTransition()
  }

  @objc private func memorizeSizeChanged(_ sender: NSControl) {
    draftStyle.memorizeSize = toggleIsOn(sender)
    draftDidChange()
  }

  @objc private func translucencyChanged(_ sender: NSControl) {
    draftStyle.translucency = toggleIsOn(sender)
    draftDidChange()
  }

  private func toggleIsOn(_ sender: NSControl) -> Bool {
    (sender as? NSButton)?.state == .on || (sender as? NSSwitch)?.state == .on
  }

  @objc private func notificationModeChanged(_ sender: NSSegmentedControl) {
    let modes = RimeFlowNotificationMode.allCases
    guard modes.indices.contains(sender.selectedSegment) else {
      return
    }
    draftStyle.notificationMode = modes[sender.selectedSegment]
    draftDidChange()
  }

  @objc private func alphaChanged(_ sender: NSSlider) {
    draftStyle.alphaPercent = Int(sender.doubleValue.rounded())
    if let label = document.viewWithTag(2401) as? NSTextField {
      label.stringValue = "\(draftStyle.alphaPercent)%"
    }
    draftDidChange()
  }

  @objc private func formatPresetChanged(_ sender: NSSegmentedControl) {
    let presets = RimeFlowStylePreferences.formatPresets
    guard presets.indices.contains(sender.selectedSegment) else {
      return
    }
    draftStyle.candidateFormat = presets[sender.selectedSegment].value
    draftDidChange()
    renderDocument()
  }

  func controlTextDidChange(_ obj: Notification) {
    guard let field = obj.object as? NSTextField,
          field.identifier?.rawValue == "candidateFormat" else {
      return
    }
    let value = field.stringValue
    guard !value.isEmpty else {
      return
    }
    draftStyle.candidateFormat = value
    draftDidChange()
  }

  @objc private func expandPreview() {
    let controller = expandedPreviewController ?? RimeFlowExpandedPreviewWindowController()
    expandedPreviewController = controller
    controller.show(
      config: NSApp.squirrelAppDelegate.config,
      theme: selectedRecord,
      appearance: draftAppearance,
      layout: draftLayout,
      pageSize: draftPageSize,
      style: draftStyle
    )
    if let window = controller.window, let screen = rimeFlowSettingsBuiltInScreen() {
      let visible = screen.visibleFrame
      window.setFrameOrigin(
        NSPoint(
          x: visible.midX - window.frame.width / 2,
          y: visible.midY - window.frame.height / 2
        )
      )
    }
  }

  @objc private func copyTheme() {
    createCustomTheme()
  }

  private func uniqueCustomThemeTitle(in catalog: RimeFlowThemeCatalog) -> String {
    let existing = Set(catalog.themes.map(\.title))
    var index = max(1, catalog.userThemes.count + 1)
    var candidate = "我的皮肤 \(index)"
    while existing.contains(candidate) {
      index += 1
      candidate = "我的皮肤 \(index)"
    }
    return candidate
  }

  private var preferredEditorSchemeIsDark: Bool? {
    switch draftAppearance {
    case .light:
      return false
    case .dark:
      return true
    case .system:
      return nil
    }
  }

  private func createCustomTheme() {
    guard let sourceRecord = selectedRecord else {
      return
    }
    let store = RimeFlowThemeRuntime.shared.store
    let latest = store.loadCatalog()
    guard let source = latest.themes.first(where: {
      $0.identifier == sourceRecord.identifier
    }) else {
      rimeFlowPresentError(
        RimeFlowThemeError.missingTheme(sourceRecord.title),
        title: "新建自定义皮肤失败"
      )
      loadFromStore()
      return
    }
    let editor = RimeFlowThemeEditorController(
      theme: source,
      isNew: true,
      defaultTitle: uniqueCustomThemeTitle(in: latest),
      initialSchemeIsDark: preferredEditorSchemeIsDark,
      onSave: { [weak self] edits in
        let store = RimeFlowThemeRuntime.shared.store
        let latestCatalog = store.loadCatalog()
        guard let latestSource = latestCatalog.themes.first(where: {
          $0.identifier == source.identifier
        }) else {
          throw RimeFlowThemeError.missingTheme(source.title)
        }
        let created = try store.createTheme(copying: latestSource, edits: edits)
        guard let self else {
          return
        }
        self.catalog = store.loadCatalog()
        self.selectedRecord = self.catalog.themes.first(where: {
          $0.identifier == created.identifier
        }) ?? created
        self.statusLabel.stringValue = "已添加「\(created.title)」；点击「应用」后生效。"
        self.renderDocument()
        self.draftDidChange()
      },
      onClose: { [weak self] in
        self?.editorController = nil
      }
    )
    editorController = editor
    editor.present()
  }

  @objc private func editTheme() {
    guard let selectedRecord, selectedRecord.isUserTheme else {
      return
    }
    let latest = RimeFlowThemeRuntime.shared.store.loadCatalog()
    guard let current = latest.themes.first(where: {
      $0.identifier == selectedRecord.identifier
    }) else {
      rimeFlowPresentError(
        RimeFlowThemeError.missingTheme(selectedRecord.title),
        title: "编辑主题失败"
      )
      loadFromStore()
      return
    }
    let editor = RimeFlowThemeEditorController(
      theme: current,
      initialSchemeIsDark: preferredEditorSchemeIsDark,
      onSave: { [weak self] edits in
        let store = RimeFlowThemeRuntime.shared.store
        let latest = store.loadCatalog()
        guard let latestTheme = latest.themes.first(where: {
          $0.fileURL?.standardizedFileURL == current.fileURL?.standardizedFileURL
        }) else {
          throw RimeFlowThemeError.missingTheme(current.title)
        }
        let saved = try store.saveUserTheme(latestTheme, edits: edits)
        guard let self else {
          return
        }
        self.catalog = store.loadCatalog()
        self.selectedRecord = self.catalog.themes.first(where: {
          $0.identifier == saved.identifier
        }) ?? saved
        guard RimeFlowThemeRuntime.shared.reloadAfterThemeChange(
          reloadDefault: false,
          reloadSquirrel: true
        ) else {
          throw RimeFlowThemeError.unsupportedConfig(
            "主题已保存，但重新部署失败，请检查用户 YAML"
          )
        }
        self.statusLabel.stringValue = "主题已保存：\(saved.title)。"
        self.renderDocument()
      },
      onClose: { [weak self] in
        self?.editorController = nil
      }
    )
    editorController = editor
    editor.present()
  }

  @objc private func deleteSelectedTheme() {
    guard let target = selectedRecord, target.isUserTheme else {
      return
    }
    confirmAndDelete([target])
  }

  @objc private func openBatchManagement() {
    let controller = RimeFlowThemeBatchWindowController(
      store: RimeFlowThemeRuntime.shared.store,
      contextProvider: { [weak self] in
        guard let self else {
          return RimeFlowThemeBatchWindowController.Context(
            appliedThemeID: nil,
            previewThemeID: nil,
            appliedLightSchemeID: nil,
            appliedDarkSchemeID: nil,
            defaultThemeID: nil
          )
        }
        return RimeFlowThemeBatchWindowController.Context(
          appliedThemeID: self.activeRecord?.identifier,
          previewThemeID: self.selectedRecord?.identifier,
          appliedLightSchemeID: self.activeRecord?.lightSchemeID,
          appliedDarkSchemeID: self.activeRecord?.darkSchemeID,
          defaultThemeID: RimeFlowThemeRuntime.shared.store.openBuiltInDefault(
            in: RimeFlowThemeRuntime.shared.store.loadCatalog()
          )?.identifier
        )
      },
      onCompleted: { [weak self] result in
        guard let self else {
          return
        }
        if let fallback = result.fallbackTheme {
          self.selectedRecord = fallback
          self.activeRecord = fallback
          self.savedThemeID = fallback.identifier
        } else if let selected = self.selectedRecord,
                  result.deleted.contains(where: { $0.identifier == selected.identifier }) {
          self.selectedRecord = self.activeRecord
        }
        self.reloadCatalogAfterBatchDeletion()
      }
    )
    batchController = controller
    if let parent = root.window {
      controller.beginSheet(on: parent)
    } else {
      controller.showWindow(nil)
    }
  }

  private func reloadCatalogAfterBatchDeletion() {
    let store = RimeFlowThemeRuntime.shared.store
    let latest = store.loadCatalog()
    catalog = latest
    activeRecord = RimeFlowThemeRuntime.shared.activeTheme(
      in: latest,
      config: NSApp.squirrelAppDelegate.config
    )
    if let selectedRecord,
       let refreshed = latest.themes.first(where: {
         $0.identifier == selectedRecord.identifier
       }) {
      self.selectedRecord = refreshed
    } else {
      selectedRecord = activeRecord ?? store.openBuiltInDefault(in: latest)
    }
    savedThemeID = selectedRecord?.identifier
    renderDocument()
  }

  private func confirmAndDelete(_ records: [RimeFlowThemeRecord]) {
    let store = RimeFlowThemeRuntime.shared.store
    let context = RimeFlowThemeBatchWindowController.Context(
      appliedThemeID: activeRecord?.identifier,
      previewThemeID: selectedRecord?.identifier,
      appliedLightSchemeID: activeRecord?.lightSchemeID,
      appliedDarkSchemeID: activeRecord?.darkSchemeID,
      defaultThemeID: store.openBuiltInDefault(in: store.loadCatalog())?.identifier
    )
    let items = records.map { record in
      var detail: [String] = []
      if record.identifier == context.appliedThemeID {
        detail.append("使用中")
      } else if record.identifier == context.previewThemeID {
        detail.append("预览中")
      }
      return RimeFlowThemeDeleteConfirmationItem(
        title: record.title,
        detail: detail.joined(separator: " · "),
        theme: record
      )
    }
    var summary = "所选文件将从用户主题目录移除。"
    if records.contains(where: {
      $0.identifier == context.appliedThemeID
        || $0.lightSchemeID == context.appliedLightSchemeID
    }) {
      let fallback = store.openBuiltInDefault(in: store.loadCatalog())?.title ?? "内置默认皮肤"
      summary = "正在使用的皮肤将回退到「\(fallback)」。"
    } else if records.contains(where: {
      $0.darkSchemeID == context.appliedDarkSchemeID
        && $0.lightSchemeID != context.appliedLightSchemeID
    }) {
      summary = "独立深色引用将改为跟随当前皮肤。"
    } else if records.contains(where: { $0.identifier == context.previewThemeID }) {
      summary = "正在预览的皮肤将回到已应用皮肤。"
    }
    let confirmation = RimeFlowThemeDeleteConfirmationController(
      items: items,
      summary: summary,
      warning: "确认后立即生效，无法通过外观页的「取消」恢复。"
    )
    guard confirmation.runModal() else {
      return
    }
    do {
      let latest = store.loadCatalog()
      let targets = try records.map { record -> (RimeFlowThemeRecord, RimeFlowThemeFileIdentity) in
        guard let current = latest.themes.first(where: {
          $0.identifier == record.identifier
        }) else {
          throw RimeFlowThemeBatchDeleteError.staleSelection(record.title)
        }
        return (current, try store.captureUserThemeIdentity(current))
      }
      let result = try RimeFlowThemeBatchDeletionCoordinator(store: store).execute(
        targets: targets,
        appliedThemeID: context.appliedThemeID,
        appliedLightSchemeID: context.appliedLightSchemeID,
        appliedDarkSchemeID: context.appliedDarkSchemeID,
        defaultThemeID: context.defaultThemeID,
        reload: {
          RimeFlowThemeRuntime.shared.reloadAfterThemeChange(
            reloadDefault: false,
            reloadSquirrel: true
          )
        }
      )
      if let fallback = result.fallbackTheme {
        selectedRecord = fallback
        activeRecord = fallback
        savedThemeID = fallback.identifier
      } else if records.contains(where: { $0.identifier == selectedRecord?.identifier }) {
        selectedRecord = activeRecord
      }
      reloadCatalogAfterBatchDeletion()
      presentBatchWarnings(result)
      if result.failures.isEmpty {
        statusLabel.stringValue = "已删除 \(result.deleted.count) 个自定义皮肤。"
      }
    } catch {
      rimeFlowPresentError(error, title: "无法删除自定义皮肤")
      loadFromStore()
    }
  }

  private func presentBatchWarnings(_ result: RimeFlowThemeBatchDeleteResult) {
    guard !result.failures.isEmpty
      || result.configurationError != nil
      || result.reloadFailed else {
      return
    }
    var lines: [String] = []
    if !result.failures.isEmpty {
      lines.append(
        result.failures.prefix(5).map { "\($0.title)：\($0.reason)" }.joined(separator: "\n")
      )
    }
    if let configurationError = result.configurationError {
      lines.append("外观配置更新失败：\(configurationError)")
    }
    if result.reloadFailed {
      lines.append("皮肤配置已写入，但重新加载失败；请重新部署或重新打开客户端。")
    }
    let alert = NSAlert()
    alert.alertStyle = .warning
    alert.messageText = result.deleted.isEmpty ? "皮肤删除失败" : "部分皮肤未删除"
    alert.informativeText = lines.joined(separator: "\n\n")
    alert.addButton(withTitle: "好")
    alert.runModal()
  }

  @objc private func resetDefaults() {
    let store = RimeFlowThemeRuntime.shared.store
    guard let fallback = store.openBuiltInDefault(in: catalog) else {
      rimeFlowPresentError(
        RimeFlowThemeError.missingTheme("默认内置主题"),
        title: "恢复默认失败"
      )
      return
    }
    draftAppearance = .system
    draftLayout = .horizontal
    draftPageSize = 7
    draftStyle = .defaults
    selectedRecord = fallback
    renderDocument()
  }

  @objc private func cancelChanges() {
    loadFromStore()
  }

  @objc private func applyChanges() {
    guard !isApplying else {
      return
    }
    isApplying = true
    updateStatus()
    defer {
      isApplying = false
      updateStatus()
    }
    let store = RimeFlowThemeRuntime.shared.store
    do {
      let latest = store.loadCatalog()
      let needsAppearance = draftAppearance != savedAppearance
      let needsTheme = hasThemeDraftChange
      let needsLayout = draftLayout != savedLayout
      let needsPageSize = draftPageSize != savedPageSize
      let needsStyle = draftStyle != savedStyle

      if needsAppearance {
        try store.saveAppearanceMode(draftAppearance)
      }
      if needsTheme, let selectedRecord {
        guard let current = latest.themes.first(where: {
          $0.identifier == selectedRecord.identifier
        }) else {
          throw RimeFlowThemeError.missingTheme(selectedRecord.title)
        }
        try store.selectTheme(current, in: latest)
      }
      if needsLayout {
        try store.saveCandidateLayout(draftLayout)
      }
      if needsStyle {
        _ = try store.saveStylePreferences(draftStyle, previous: savedStyle)
      }
      if needsPageSize {
        try store.savePageSize(draftPageSize)
      }
      let needsSquirrelReload = needsTheme || needsLayout || needsStyle
      let needsDefaultReload = needsPageSize
      if needsSquirrelReload || needsDefaultReload {
        guard RimeFlowThemeRuntime.shared.reloadAfterThemeChange(
          reloadDefault: needsDefaultReload,
          reloadSquirrel: needsSquirrelReload
        ) else {
          throw RimeFlowThemeError.unsupportedConfig("外观配置重新部署失败")
        }
      } else if needsAppearance {
        RimeFlowThemeRuntime.shared.applyApplicationAppearance()
        NSApp.squirrelAppDelegate.applyThemePresentation()
      }
      loadFromStore()
      statusLabel.stringValue = "外观设置已应用。"
    } catch {
      rimeFlowPresentError(error, title: "应用外观设置失败")
      if let previewView {
        applyPreview(to: previewView)
      }
    }
  }

  @objc private func openThemeDirectory() {
    do {
      let directory = try RimeFlowThemeRuntime.shared.store.prepareThemesDirectory()
      NSWorkspace.shared.open(directory)
    } catch {
      rimeFlowPresentError(error, title: "无法打开主题目录")
    }
  }
}
