import AppKit

final class RimeFlowNumberControl: NSView, NSTextFieldDelegate {
  private let field = NSTextField(frame: .zero)
  private let stepper = NSStepper(frame: .zero)
  private let unitLabel = NSTextField(labelWithString: "")
  private let range: ClosedRange<Int>

  var onChange: ((Int) -> Void)?
  var value: Int {
    get { stepper.integerValue }
    set {
      let clamped = min(range.upperBound, max(range.lowerBound, newValue))
      stepper.integerValue = clamped
      field.stringValue = String(clamped)
    }
  }

  init(range: ClosedRange<Int>, unit: String = "px") {
    self.range = range
    super.init(frame: .zero)

    field.isBezeled = true
    field.bezelStyle = .roundedBezel
    field.drawsBackground = true
    field.backgroundColor = .textBackgroundColor
    field.alignment = .right
    field.font = NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .regular)
    field.controlSize = .small
    field.delegate = self
    field.target = self
    field.action = #selector(commitField)
    addSubview(field)

    stepper.minValue = Double(range.lowerBound)
    stepper.maxValue = Double(range.upperBound)
    stepper.increment = 1
    stepper.controlSize = .small
    stepper.valueWraps = false
    stepper.target = self
    stepper.action = #selector(stepperChanged)
    addSubview(stepper)

    unitLabel.stringValue = unit
    unitLabel.font = NSFont.systemFont(ofSize: 10.5)
    unitLabel.textColor = RimeFlowSettingsStyle.secondaryText
    unitLabel.alignment = .left
    addSubview(unitLabel)
  }

  required init?(coder: NSCoder) {
    fatalError("init(coder:) has not been implemented")
  }

  override var isFlipped: Bool {
    true
  }

  override func layout() {
    super.layout()
    let unitWidth: CGFloat = unitLabel.stringValue.isEmpty ? 0 : 18
    let fieldWidth = max(30, bounds.width - 42 - unitWidth)
    field.frame = NSRect(x: 0, y: 1, width: fieldWidth, height: 24)
    stepper.frame = NSRect(x: fieldWidth + 2, y: 2, width: 16, height: 24)
    unitLabel.frame = NSRect(x: fieldWidth + 21, y: 5, width: unitWidth, height: 16)
  }

  @objc private func stepperChanged() {
    field.stringValue = String(stepper.integerValue)
    onChange?(stepper.integerValue)
  }

  @objc private func commitField() {
    let parsed = Int(field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines))
      ?? stepper.integerValue
    let clamped = min(range.upperBound, max(range.lowerBound, parsed))
    stepper.integerValue = clamped
    field.stringValue = String(clamped)
    onChange?(clamped)
  }

  func controlTextDidEndEditing(_ obj: Notification) {
    commitField()
  }

  override func accessibilityRole() -> NSAccessibility.Role? {
    .incrementor
  }

  override func accessibilityValue() -> Any? {
    NSNumber(value: stepper.integerValue)
  }
}

final class RimeFlowUnderlineTabButton: NSButton {
  var isChosen = false {
    didSet { needsDisplay = true }
  }

  override init(frame frameRect: NSRect) {
    super.init(frame: frameRect)
    isBordered = false
    setButtonType(.momentaryPushIn)
    focusRingType = .exterior
    wantsLayer = false
  }

  required init?(coder: NSCoder) {
    fatalError("init(coder:) has not been implemented")
  }

  override func draw(_ dirtyRect: NSRect) {
    let color = isChosen
      ? RimeFlowSettingsStyle.accent
      : RimeFlowSettingsStyle.secondaryText
    let paragraph = NSMutableParagraphStyle()
    paragraph.alignment = .left
    let text = NSAttributedString(
      string: title,
      attributes: [
        .font: NSFont.systemFont(ofSize: 12.5, weight: isChosen ? .semibold : .regular),
        .foregroundColor: color,
        .paragraphStyle: paragraph,
      ]
    )
    text.draw(
      in: NSRect(x: 2, y: bounds.midY - 9, width: bounds.width - 4, height: 18)
    )
    if isChosen {
      let underlineWidth = min(bounds.width - 2, ceil(text.size().width) + 6)
      let underline = NSBezierPath()
      underline.move(to: NSPoint(x: 2, y: bounds.maxY - 1.5))
      underline.line(to: NSPoint(x: underlineWidth, y: bounds.maxY - 1.5))
      underline.lineWidth = 2
      RimeFlowSettingsStyle.accent.setStroke()
      underline.stroke()
    }
  }
}

final class RimeFlowSkinSwatchView: NSView {
  var theme: RimeFlowThemeRecord? {
    didSet { needsDisplay = true }
  }
  var compact = false {
    didSet { needsDisplay = true }
  }

  override var isFlipped: Bool {
    true
  }

  override func draw(_ dirtyRect: NSRect) {
    guard let theme else {
      return
    }
    let size = compact ? min(24, bounds.height - 4) : min(34, bounds.height - 2)
    let centerY = bounds.midY
    let leftCenter = NSPoint(x: bounds.midX - size * 0.18, y: centerY)
    let rightCenter = NSPoint(x: bounds.midX + size * 0.22, y: centerY)

    let darkCircle = NSRect(
      x: rightCenter.x - size * 0.43,
      y: rightCenter.y - size * 0.43,
      width: size * 0.86,
      height: size * 0.86
    )
    theme.darkPalette.accent.setFill()
    NSBezierPath(ovalIn: darkCircle).fill()

    let lightCircle = NSRect(
      x: leftCenter.x - size * 0.5,
      y: leftCenter.y - size * 0.5,
      width: size,
      height: size
    )
    theme.lightPalette.accent.setFill()
    NSBezierPath(ovalIn: lightCircle).fill()
  }
}

final class RimeFlowSkinCardView: NSControl {
  let theme: RimeFlowThemeRecord
  var isChosen = false {
    didSet { needsDisplay = true }
  }
  var isApplied = false {
    didSet { needsDisplay = true }
  }
  var onChoose: ((RimeFlowThemeRecord) -> Void)?
  private let swatch = RimeFlowSkinSwatchView(frame: .zero)

  init(theme: RimeFlowThemeRecord) {
    self.theme = theme
    super.init(frame: .zero)
    swatch.theme = theme
    swatch.isHidden = false
    addSubview(swatch)
    setAccessibilityElement(true)
    setAccessibilityRole(.radioButton)
    setAccessibilityLabel(theme.title)
    setAccessibilityHelp(theme.isBuiltIn ? "内置皮肤，只读" : "我的自定义皮肤")
  }

  required init?(coder: NSCoder) {
    fatalError("init(coder:) has not been implemented")
  }

  override var isFlipped: Bool {
    true
  }

  override func layout() {
    super.layout()
    swatch.frame = NSRect(x: 12, y: 12, width: bounds.width - 24, height: 32)
  }

  override func draw(_ dirtyRect: NSRect) {
    let rect = bounds.insetBy(dx: 1, dy: 1)
    let path = NSBezierPath(roundedRect: rect, xRadius: 10, yRadius: 10)
    (isChosen ? RimeFlowSettingsStyle.selectedFill : RimeFlowSettingsStyle.cardBackground).setFill()
    path.fill()
    (isChosen ? RimeFlowSettingsStyle.accent : RimeFlowSettingsStyle.hairline).setStroke()
    path.lineWidth = isChosen ? 1.6 : 1
    path.stroke()

    let paragraph = NSMutableParagraphStyle()
    paragraph.alignment = .center
    paragraph.lineBreakMode = .byTruncatingTail
    let text = NSAttributedString(
      string: theme.title,
      attributes: [
        .font: NSFont.systemFont(ofSize: 11.5, weight: isChosen ? .semibold : .regular),
        .foregroundColor: isChosen ? RimeFlowSettingsStyle.accent : NSColor.labelColor,
        .paragraphStyle: paragraph,
      ]
    )
    text.draw(in: NSRect(x: 6, y: bounds.height - 27, width: bounds.width - 12, height: 18))

    if isChosen {
      let badgeRect = NSRect(x: bounds.width - 26, y: 8, width: 18, height: 18)
      RimeFlowSettingsStyle.accent.setFill()
      NSBezierPath(ovalIn: badgeRect).fill()
      let check = NSAttributedString(
        string: "✓",
        attributes: [
          .font: NSFont.systemFont(ofSize: 11, weight: .bold),
          .foregroundColor: NSColor.white,
        ]
      )
      check.draw(at: NSPoint(x: badgeRect.minX + 3.5, y: badgeRect.minY + 1))
    } else if isApplied {
      RimeFlowSettingsStyle.success.setFill()
      NSBezierPath(ovalIn: NSRect(x: bounds.width - 18, y: 11, width: 6, height: 6)).fill()
    }
    setAccessibilityValue(isChosen ? "已选择" : (isApplied ? "当前已应用" : "未选择"))
  }

  override func mouseDown(with event: NSEvent) {
    onChoose?(theme)
  }

  override func accessibilityPerformPress() -> Bool {
    onChoose?(theme)
    return true
  }
}

final class RimeFlowSkinGridView: RimeFlowSettingsFlippedView {
  private static let gap: CGFloat = 10
  private static let cardHeight: CGFloat = 80
  private let previous = NSButton()
  private let next = NSButton()
  private let counter = rimeFlowSettingsLabel("", size: 11.5, color: RimeFlowSettingsStyle.secondaryText)
  private var themes: [RimeFlowThemeRecord] = []
  private var selectedID: String?
  private var appliedID: String?
  private var page = 0
  private var columns = 3
  private var capacity: Int { 2 * columns }
  private var pageCount: Int { max(1, (themes.count + capacity - 1) / capacity) }
  let pager = NSView(frame: NSRect(x: 34, y: 2, width: 72, height: 26))
  var onSelect: ((RimeFlowThemeRecord) -> Void)?
  var onSelectionVisibilityChange: ((Bool) -> Void)?

  func configure(
    themes: [RimeFlowThemeRecord],
    selectedID: String?,
    appliedID: String?,
    columns: Int
  ) {
    self.themes = themes
    self.selectedID = selectedID
    self.appliedID = appliedID
    self.columns = columns
    let selectedIndex = themes.firstIndex { $0.identifier == selectedID } ?? 0
    page = selectedIndex / capacity
    let rows: CGFloat = themes.count <= columns ? 1 : 2
    frame.size.height = rows * Self.cardHeight + (rows - 1) * Self.gap
    for button in [previous, next] {
      let isPrevious = button === previous
      button.frame = NSRect(x: isPrevious ? 0 : 50, y: 1, width: 22, height: 24)
      button.isBordered = false
      button.title = ""
      button.image = NSImage(
        systemSymbolName: isPrevious ? "chevron.left" : "chevron.right",
        accessibilityDescription: isPrevious ? "上一页皮肤" : "下一页皮肤"
      )?.withSymbolConfiguration(NSImage.SymbolConfiguration(pointSize: 10, weight: .medium))
      button.target = self
      button.action = #selector(turnPage(_:))
      pager.addSubview(button)
    }
    counter.frame = NSRect(x: 22, y: 5, width: 28, height: 16)
    counter.alignment = .center
    pager.addSubview(counter)
    pager.isHidden = pageCount == 1
    showPage()
  }

  @objc private func turnPage(_ sender: NSButton) {
    page = min(pageCount - 1, max(0, page + (sender === previous ? -1 : 1)))
    showPage()
  }

  private func showPage() {
    previous.isEnabled = page > 0
    next.isEnabled = page + 1 < pageCount
    counter.stringValue = "\(page + 1) / \(pageCount)"
    let cardWidth = (bounds.width - CGFloat(columns - 1) * Self.gap) / CGFloat(columns)
    func cardFrame(_ index: Int) -> NSRect {
      let left = CGFloat(index % columns) * (cardWidth + Self.gap)
      return NSRect(
        x: left.rounded(),
        y: CGFloat(index / columns) * (Self.cardHeight + Self.gap),
        width: (left + cardWidth).rounded() - left.rounded(),
        height: Self.cardHeight
      )
    }
    subviews.forEach { $0.removeFromSuperview() }
    let visible = themes.dropFirst(page * capacity).prefix(capacity)
    for (index, theme) in visible.enumerated() {
      let card = RimeFlowSkinCardView(theme: theme)
      card.frame = cardFrame(index)
      card.isChosen = theme.identifier == selectedID
      card.isApplied = theme.identifier == appliedID
      card.onChoose = { [weak self] record in self?.onSelect?(record) }
      addSubview(card)
    }
    onSelectionVisibilityChange?(visible.contains { $0.identifier == selectedID })
  }
}

final class RimeFlowExpandedPreviewWindowController: NSWindowController {
  private let preview = RimeFlowThemePreviewView(frame: .zero)

  init() {
    let panel = NSPanel(
      contentRect: NSRect(x: 0, y: 0, width: 760, height: 480),
      styleMask: [.titled, .closable, .resizable],
      backing: .buffered,
      defer: false
    )
    panel.title = "候选窗预览"
    panel.isReleasedWhenClosed = false
    super.init(window: panel)
    let content = RimeFlowSettingsFlippedView(frame: NSRect(x: 0, y: 0, width: 760, height: 480))
    content.onLayout = { [weak self] in
      guard let self, let view = self.window?.contentView else { return }
      self.preview.frame = view.bounds.insetBy(dx: 20, dy: 20)
    }
    panel.contentView = content
    content.addSubview(preview)
  }

  required init?(coder: NSCoder) {
    fatalError("init(coder:) has not been implemented")
  }

  func show(
    config: SquirrelConfig?,
    theme: RimeFlowThemeRecord?,
    appearance: RimeFlowAppearanceMode,
    layout: RimeFlowCandidateLayout,
    pageSize: Int,
    style: RimeFlowStylePreferences
  ) {
    update(
      config: config,
      theme: theme,
      appearance: appearance,
      layout: layout,
      pageSize: pageSize,
      style: style
    )
    window?.center()
    showWindow(nil)
    window?.makeKeyAndOrderFront(nil)
  }

  func update(
    config: SquirrelConfig?,
    theme: RimeFlowThemeRecord?,
    appearance: RimeFlowAppearanceMode,
    layout: RimeFlowCandidateLayout,
    pageSize: Int,
    style: RimeFlowStylePreferences
  ) {
    preview.config = config
    preview.lightSchemeID = theme?.lightSchemeID
    preview.darkSchemeID = theme?.darkSchemeID
    preview.appearanceMode = appearance
    preview.layout = layout
    preview.pageSize = pageSize
    preview.stylePreferences = style
    preview.needsDisplay = true
  }
}

struct RimeFlowThemeDeleteConfirmationItem {
  let title: String
  let detail: String
  let theme: RimeFlowThemeRecord
}

final class RimeFlowThemeDeleteConfirmationController: NSWindowController {
  private let items: [RimeFlowThemeDeleteConfirmationItem]
  private var accepted = false
  private let panel: NSPanel

  init(
    items: [RimeFlowThemeDeleteConfirmationItem],
    summary: String,
    warning: String
  ) {
    self.items = items
    let itemHeight: CGFloat = 38
    let listHeight = min(CGFloat(items.count) * itemHeight + 16, 174)
    let panelHeight = 204 + listHeight
    panel = NSPanel(
      contentRect: NSRect(x: 0, y: 0, width: 430, height: panelHeight),
      styleMask: [.titled, .closable],
      backing: .buffered,
      defer: false
    )
    panel.titleVisibility = .hidden
    panel.titlebarAppearsTransparent = true
    panel.isMovableByWindowBackground = true
    super.init(window: panel)
    build(items: items, listHeight: listHeight, summary: summary, warning: warning)
  }

  required init?(coder: NSCoder) {
    fatalError("init(coder:) has not been implemented")
  }

  func runModal() -> Bool {
    guard let parent = NSApp.keyWindow ?? NSApp.mainWindow else {
      NSApp.runModal(for: panel)
      return accepted
    }
    panel.setFrameOrigin(NSPoint(
      x: parent.frame.midX - panel.frame.width / 2,
      y: parent.frame.midY - panel.frame.height / 2
    ))
    NSApp.runModal(for: panel)
    return accepted
  }

  private func build(
    items: [RimeFlowThemeDeleteConfirmationItem],
    listHeight: CGFloat,
    summary: String,
    warning: String
  ) {
    let content = RimeFlowSettingsFlippedView(
      frame: NSRect(x: 0, y: 0, width: 430, height: panel.frame.height)
    )
    panel.contentView = content

    let titleLabel = rimeFlowSettingsLabel(
      "删除 \(items.count) 个自定义皮肤？",
      size: 16,
      weight: .semibold
    )
    titleLabel.frame = NSRect(x: 24, y: 24, width: 350, height: 24)
    content.addSubview(titleLabel)

    let listCard = RimeFlowSettingsCardView(
      frame: NSRect(x: 24, y: 60, width: 382, height: listHeight)
    )
    content.addSubview(listCard)

    let scroll = NSScrollView(
      frame: NSRect(x: 1, y: 1, width: 380, height: listHeight - 2)
    )
    scroll.drawsBackground = false
    scroll.hasVerticalScroller = items.count > 4
    scroll.autohidesScrollers = true
    let document = RimeFlowSettingsFlippedView(
      frame: NSRect(x: 0, y: 0, width: 360, height: max(listHeight - 2, CGFloat(items.count) * 38 + 8))
    )
    scroll.documentView = document
    listCard.addSubview(scroll)

    for (index, item) in items.enumerated() {
      let y = 6 + CGFloat(index) * 38
      let swatch = RimeFlowSkinSwatchView(frame: NSRect(x: 10, y: y + 7, width: 34, height: 24))
      swatch.theme = item.theme
      swatch.compact = true
      document.addSubview(swatch)
      let title = rimeFlowSettingsLabel(item.title, size: 12.5, weight: .medium)
      title.frame = NSRect(x: 52, y: y + 3, width: 230, height: 17)
      document.addSubview(title)
      if !item.detail.isEmpty {
        let detail = rimeFlowSettingsLabel(
          item.detail,
          size: 10.5,
          color: RimeFlowSettingsStyle.secondaryText
        )
        detail.frame = NSRect(x: 52, y: y + 20, width: 230, height: 14)
        document.addSubview(detail)
      }
      if index < items.count - 1 {
        let divider = NSView(frame: NSRect(x: 10, y: y + 37, width: 340, height: 1))
        divider.wantsLayer = true
        divider.layer?.backgroundColor = RimeFlowSettingsStyle.hairline.cgColor
        document.addSubview(divider)
      }
    }

    let summaryLabel = rimeFlowSettingsWrappingLabel(summary, size: 12.5, color: .labelColor)
    summaryLabel.frame = NSRect(x: 24, y: 72 + listHeight, width: 382, height: 42)
    content.addSubview(summaryLabel)

    let warningLabel = rimeFlowSettingsWrappingLabel(warning, size: 11.5)
    warningLabel.frame = NSRect(x: 24, y: 116 + listHeight, width: 382, height: 36)
    content.addSubview(warningLabel)

    let cancel = NSButton(title: "取消", target: self, action: #selector(cancelClicked))
    cancel.bezelStyle = .rounded
    cancel.frame = NSRect(x: 224, y: 164 + listHeight, width: 78, height: 30)
    cancel.keyEquivalent = "\u{1b}"
    content.addSubview(cancel)

    let confirm = RimeFlowSettingsPillButton(frame: NSRect(
      x: 310,
      y: 164 + listHeight,
      width: 96,
      height: 30
    ))
    confirm.title = "确认删除"
    confirm.fillColor = RimeFlowSettingsStyle.destructive
    confirm.titleColor = .white
    confirm.target = self
    confirm.action = #selector(confirmClicked)
    content.addSubview(confirm)
    panel.initialFirstResponder = cancel
  }

  @objc private func cancelClicked() {
    accepted = false
    NSApp.stopModal(withCode: .cancel)
    panel.orderOut(nil)
  }

  @objc private func confirmClicked() {
    accepted = true
    NSApp.stopModal(withCode: .OK)
    panel.orderOut(nil)
  }
}

final class RimeFlowBatchSkinRowView: NSControl {
  let record: RimeFlowThemeRecord
  var isChecked = false {
    didSet {
      needsDisplay = true
      setAccessibilityValue(isChecked ? "已选择" : "未选择")
    }
  }
  var badges: [String] = []
  var onToggle: ((RimeFlowThemeRecord) -> Void)?
  private let swatch = RimeFlowSkinSwatchView(frame: .zero)

  init(record: RimeFlowThemeRecord) {
    self.record = record
    super.init(frame: .zero)
    swatch.theme = record
    swatch.compact = true
    addSubview(swatch)
    setAccessibilityElement(true)
    setAccessibilityRole(.checkBox)
    setAccessibilityLabel(record.title)
  }

  required init?(coder: NSCoder) {
    fatalError("init(coder:) has not been implemented")
  }

  override var isFlipped: Bool {
    true
  }

  override func layout() {
    super.layout()
    swatch.frame = NSRect(x: 34, y: 13, width: 48, height: 30)
  }

  override func draw(_ dirtyRect: NSRect) {
    let path = NSBezierPath(
      roundedRect: bounds.insetBy(dx: 1, dy: 1),
      xRadius: 9,
      yRadius: 9
    )
    (isChecked ? RimeFlowSettingsStyle.selectedFill : RimeFlowSettingsStyle.cardBackground).setFill()
    path.fill()
    (isChecked ? RimeFlowSettingsStyle.accent : RimeFlowSettingsStyle.hairline).setStroke()
    path.lineWidth = isChecked ? 1.5 : 1
    path.stroke()

    let boxRect = NSRect(x: 12, y: bounds.midY - 7, width: 14, height: 14)
    let box = NSBezierPath(roundedRect: boxRect, xRadius: 3, yRadius: 3)
    if isChecked {
      RimeFlowSettingsStyle.accent.setFill()
      box.fill()
      let check = NSAttributedString(
        string: "✓",
        attributes: [
          .font: NSFont.systemFont(ofSize: 10, weight: .bold),
          .foregroundColor: NSColor.white,
        ]
      )
      check.draw(at: NSPoint(x: boxRect.minX + 2.5, y: boxRect.minY))
    } else {
      RimeFlowSettingsStyle.cardBackground.setFill()
      box.fill()
      RimeFlowSettingsStyle.hairline.setStroke()
      box.lineWidth = 1.2
      box.stroke()
    }

    let title = NSAttributedString(
      string: record.title,
      attributes: [
        .font: NSFont.systemFont(ofSize: 12.5, weight: .medium),
        .foregroundColor: NSColor.labelColor,
      ]
    )
    title.draw(in: NSRect(x: 90, y: 8, width: bounds.width - 100, height: 18))
    if !badges.isEmpty {
      let badgeText = NSAttributedString(
        string: badges.joined(separator: " · "),
        attributes: [
          .font: NSFont.systemFont(ofSize: 10.5, weight: .medium),
          .foregroundColor: RimeFlowSettingsStyle.accent,
        ]
      )
      badgeText.draw(in: NSRect(x: 90, y: 28, width: bounds.width - 100, height: 15))
    } else {
      let file = NSAttributedString(
        string: record.fileDisplayName,
        attributes: [
          .font: NSFont.systemFont(ofSize: 10.5),
          .foregroundColor: RimeFlowSettingsStyle.secondaryText,
        ]
      )
      file.draw(in: NSRect(x: 90, y: 28, width: bounds.width - 100, height: 15))
    }
  }

  override func mouseDown(with event: NSEvent) {
    onToggle?(record)
  }

  override func accessibilityPerformPress() -> Bool {
    onToggle?(record)
    return true
  }
}

final class RimeFlowThemeBatchWindowController: NSWindowController {
  struct Context {
    let appliedThemeID: String?
    let previewThemeID: String?
    let appliedLightSchemeID: String?
    let appliedDarkSchemeID: String?
    let defaultThemeID: String?
  }

  private let store: RimeFlowThemeStore
  private let contextProvider: () -> Context
  private let onCompleted: (RimeFlowThemeBatchDeleteResult) -> Void
  private let panel: NSPanel
  private let scroll = NSScrollView(frame: .zero)
  private let documentView = RimeFlowSettingsFlippedView(frame: .zero)
  private let selectAll = NSButton(checkboxWithTitle: "全选", target: nil, action: nil)
  private let countLabel = rimeFlowSettingsLabel("", size: 11.5, color: RimeFlowSettingsStyle.secondaryText)
  private let deleteButton = RimeFlowSettingsPillButton(frame: .zero)
  private let finishButton = NSButton(title: "完成", target: nil, action: nil)
  private let statusLabel = rimeFlowSettingsLabel(
    "内置皮肤不参与选择",
    size: 10.5,
    color: RimeFlowSettingsStyle.secondaryText
  )
  private var rows: [RimeFlowBatchSkinRowView] = []
  private var records: [RimeFlowThemeRecord] = []
  private var identities: [String: RimeFlowThemeFileIdentity] = [:]
  private var selection: Set<String> = []

  init(
    store: RimeFlowThemeStore,
    contextProvider: @escaping () -> Context,
    onCompleted: @escaping (RimeFlowThemeBatchDeleteResult) -> Void
  ) {
    self.store = store
    self.contextProvider = contextProvider
    self.onCompleted = onCompleted
    panel = NSPanel(
      contentRect: NSRect(x: 0, y: 0, width: 560, height: 488),
      styleMask: [.titled, .closable],
      backing: .buffered,
      defer: false
    )
    panel.title = "管理自定义皮肤"
    panel.isReleasedWhenClosed = false
    super.init(window: panel)
    build()
    reloadSelection(preserve: [])
  }

  required init?(coder: NSCoder) {
    fatalError("init(coder:) has not been implemented")
  }

  func beginSheet(on parent: NSWindow) {
    parent.beginSheet(panel)
  }

  private func build() {
    let content = RimeFlowSettingsFlippedView(
      frame: NSRect(x: 0, y: 0, width: 560, height: 488)
    )
    panel.contentView = content

    let title = rimeFlowSettingsLabel("管理自定义皮肤", size: 17, weight: .semibold)
    title.frame = NSRect(x: 24, y: 24, width: 380, height: 24)
    content.addSubview(title)

    selectAll.target = self
    selectAll.action = #selector(selectAllClicked)
    selectAll.allowsMixedState = true
    selectAll.frame = NSRect(x: 22, y: 61, width: 86, height: 20)
    content.addSubview(selectAll)

    countLabel.alignment = .right
    countLabel.frame = NSRect(x: 350, y: 63, width: 186, height: 18)
    content.addSubview(countLabel)

    scroll.frame = NSRect(x: 24, y: 92, width: 512, height: 304)
    scroll.drawsBackground = false
    scroll.borderType = .noBorder
    scroll.hasVerticalScroller = true
    scroll.autohidesScrollers = true
    scroll.documentView = documentView
    content.addSubview(scroll)

    let divider = NSView(frame: NSRect(x: 24, y: 408, width: 512, height: 1))
    divider.wantsLayer = true
    divider.layer?.backgroundColor = RimeFlowSettingsStyle.hairline.cgColor
    content.addSubview(divider)

    statusLabel.frame = NSRect(x: 24, y: 440, width: 240, height: 18)
    content.addSubview(statusLabel)

    finishButton.bezelStyle = .rounded
    finishButton.target = self
    finishButton.action = #selector(finishClicked)
    finishButton.keyEquivalent = "\u{1b}"
    finishButton.frame = NSRect(x: 344, y: 432, width: 74, height: 30)
    content.addSubview(finishButton)

    deleteButton.title = "删除所选"
    deleteButton.fillColor = RimeFlowSettingsStyle.destructive
    deleteButton.titleColor = .white
    deleteButton.target = self
    deleteButton.action = #selector(deleteClicked)
    deleteButton.frame = NSRect(x: 428, y: 432, width: 108, height: 30)
    content.addSubview(deleteButton)

    documentView.frame = NSRect(x: 0, y: 0, width: 494, height: 304)
  }

  private func reloadSelection(preserve: Set<String>) {
    let catalog = store.loadCatalog()
    records = catalog.userThemes
    rows.forEach { $0.removeFromSuperview() }
    rows = []
    identities = [:]
    for record in records {
      if let identity = try? store.captureUserThemeIdentity(record) {
        identities[record.identifier] = identity
      }
    }
    selection = preserve.intersection(Set(records.map(\.identifier)))

    let context = contextProvider()
    let columns = 2
    let gap: CGFloat = 8
    let width = max(460, scroll.contentSize.width)
    let rowWidth = floor((width - CGFloat(columns - 1) * gap) / CGFloat(columns))
    let rowHeight: CGFloat = 64
    for (index, record) in records.enumerated() {
      let row = RimeFlowBatchSkinRowView(record: record)
      var badges: [String] = []
      if record.identifier == context.appliedThemeID {
        badges.append("使用中")
      } else if record.identifier == context.previewThemeID {
        badges.append("预览中")
      }
      if record.darkSchemeID == context.appliedDarkSchemeID,
         record.lightSchemeID != context.appliedLightSchemeID {
        badges.append("独立深色引用")
      }
      row.badges = badges
      row.isChecked = selection.contains(record.identifier)
      row.onToggle = { [weak self] theme in
        self?.toggle(theme.identifier)
      }
      let column = index % columns
      let rowIndex = index / columns
      row.frame = NSRect(
        x: CGFloat(column) * (rowWidth + gap),
        y: CGFloat(rowIndex) * (rowHeight + gap),
        width: rowWidth,
        height: rowHeight
      )
      documentView.addSubview(row)
      rows.append(row)
    }
    let rowCount = (records.count + columns - 1) / columns
    let documentHeight = max(
      scroll.contentSize.height,
      CGFloat(rowCount) * rowHeight + CGFloat(max(0, rowCount - 1)) * gap
    )
    documentView.frame = NSRect(x: 0, y: 0, width: width, height: documentHeight)
    updateSelectionUI()
  }

  private func toggle(_ identifier: String) {
    if selection.contains(identifier) {
      selection.remove(identifier)
    } else {
      selection.insert(identifier)
    }
    updateSelectionUI()
  }

  @objc private func selectAllClicked() {
    let allIDs = Set(records.map(\.identifier))
    if selection == allIDs && !allIDs.isEmpty {
      selection.removeAll()
    } else {
      selection = allIDs
    }
    updateSelectionUI()
  }

  private func updateSelectionUI() {
    for row in rows {
      row.isChecked = selection.contains(row.record.identifier)
    }
    let total = records.count
    let selectedCount = selection.count
    if total > 0, selectedCount == total {
      selectAll.state = .on
    } else if selectedCount > 0 {
      selectAll.state = .mixed
    } else {
      selectAll.state = .off
    }
    countLabel.stringValue = "已选 \(selectedCount) / \(total)"
    deleteButton.isEnabled = selectedCount > 0
    finishButton.title = total == 0 ? "关闭" : "完成"
    if total == 0 {
      countLabel.stringValue = "没有可管理的自定义皮肤"
    }
  }

  @objc private func finishClicked() {
    panel.sheetParent?.endSheet(panel)
    panel.orderOut(nil)
  }

  @objc private func deleteClicked() {
    let selectedRecords = records.filter { selection.contains($0.identifier) }
    guard !selectedRecords.isEmpty else {
      return
    }
    let context = contextProvider()
    var unverified = Set<String>()
    for record in selectedRecords where identities[record.identifier] == nil {
      unverified.insert(record.identifier)
    }
    if !unverified.isEmpty {
      statusLabel.stringValue = "部分皮肤文件不可读取，已刷新列表。"
      reloadSelection(preserve: selection.subtracting(unverified))
      return
    }

    let includesApplied = selectedRecords.contains {
      $0.identifier == context.appliedThemeID
        || $0.lightSchemeID == context.appliedLightSchemeID
    }
    let includesPreviewOnly = selectedRecords.contains {
      $0.identifier == context.previewThemeID
        && $0.identifier != context.appliedThemeID
    }
    let includesDarkOnly = selectedRecords.contains {
      $0.darkSchemeID == context.appliedDarkSchemeID
        && $0.lightSchemeID != context.appliedLightSchemeID
    }
    let fallback = store.openBuiltInDefault(in: store.loadCatalog())
    if includesApplied, fallback == nil {
      let error = RimeFlowThemeBatchDeleteError.defaultUnavailable
      rimeFlowPresentError(error, title: "无法删除正在使用的皮肤")
      return
    }

    let confirmationItems = selectedRecords.map { record in
      var detail: [String] = []
      if record.identifier == context.appliedThemeID {
        detail.append("使用中")
      } else if record.identifier == context.previewThemeID {
        detail.append("预览中")
      }
      if record.darkSchemeID == context.appliedDarkSchemeID,
         record.lightSchemeID != context.appliedLightSchemeID {
        detail.append("独立深色引用")
      }
      return RimeFlowThemeDeleteConfirmationItem(
        title: record.title,
        detail: detail.joined(separator: " · "),
        theme: record
      )
    }
    var summaries: [String] = []
    if includesApplied, let fallback {
      summaries.append("正在使用的皮肤将切换为默认皮肤「\(fallback.title)」。")
    }
    if includesPreviewOnly && !includesApplied {
      summaries.append("正在预览的皮肤将回到已应用皮肤。")
    }
    if includesDarkOnly && !includesApplied {
      summaries.append("独立的深色引用将改为跟随当前皮肤。")
    }
    if summaries.isEmpty {
      summaries.append("所选文件将从用户主题目录移除。")
    }
    let confirmation = RimeFlowThemeDeleteConfirmationController(
      items: confirmationItems,
      summary: summaries.joined(separator: "\n"),
      warning: "确认后立即生效，无法通过外观页的「取消」恢复。"
    )
    guard confirmation.runModal() else {
      return
    }
    performDelete(selectedRecords)
  }

  private func performDelete(_ selectedRecords: [RimeFlowThemeRecord]) {
    let targets = selectedRecords.compactMap { record -> (RimeFlowThemeRecord, RimeFlowThemeFileIdentity)? in
      guard let identity = identities[record.identifier] else { return nil }
      return (record, identity)
    }
    let context = contextProvider()
    let coordinator = RimeFlowThemeBatchDeletionCoordinator(store: store)
    do {
      let result = try coordinator.execute(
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
      onCompleted(result)
      presentResult(result)
      let failedIDs = Set(result.failures.map(\.identifier))
      reloadSelection(preserve: failedIDs)
      if result.deleted.isEmpty {
        statusLabel.stringValue = "没有皮肤被删除，请检查原因后重试。"
      } else if result.failures.isEmpty {
        statusLabel.stringValue = "已删除 \(result.deleted.count) 个自定义皮肤。"
      } else {
        statusLabel.stringValue = "已删除 \(result.deleted.count) 个，仍有 \(result.failures.count) 个失败。"
      }
    } catch {
      reloadSelection(preserve: selection)
      rimeFlowPresentError(error, title: "无法删除自定义皮肤")
    }
  }

  private func presentResult(_ result: RimeFlowThemeBatchDeleteResult) {
    var lines: [String] = []
    if !result.deleted.isEmpty {
      lines.append("已删除 \(result.deleted.count) 个自定义皮肤。")
    }
    if let fallback = result.fallbackTheme {
      lines.append("当前皮肤已回退到内置默认皮肤「\(fallback.title)」。")
    } else if result.darkReferenceFollowedCurrent {
      lines.append("独立深色引用已改为跟随当前皮肤。")
    }
    if !result.failures.isEmpty {
      let failed = result.failures.prefix(5).map {
        "\($0.title)：\($0.reason)"
      }.joined(separator: "\n")
      lines.append("以下皮肤未删除，可重试：\n\(failed)")
      if result.failures.count > 5 {
        lines.append("另有 \(result.failures.count - 5) 项失败。")
      }
    }
    if let configurationError = result.configurationError {
      lines.append(
        "外观配置更新失败：\(configurationError)\n请重新打开本页并再次应用默认皮肤或恢复配置文件，然后重新部署。"
      )
    }
    if result.reloadFailed {
      lines.append("皮肤配置已写入，但重新加载失败。请重新打开行云笺或执行「重新部署」。")
    }
    guard result.failures.isEmpty == false
      || result.configurationError != nil
      || result.reloadFailed else {
      return
    }
    let alert = NSAlert()
    alert.alertStyle = result.configurationError != nil || result.reloadFailed
      ? .warning : .informational
    alert.messageText = result.deleted.isEmpty ? "皮肤删除失败" : "部分皮肤未删除"
    alert.informativeText = lines.joined(separator: "\n\n")
    alert.addButton(withTitle: "好")
    if let window = panel.sheetParent {
      alert.beginSheetModal(for: window)
    } else {
      alert.runModal()
    }
  }
}
