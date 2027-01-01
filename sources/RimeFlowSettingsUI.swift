import AppKit

enum RimeFlowSettingsRoute: Equatable {
  case appearance
  case rules
  case voice
  case dictionaries
  case clipboardHistory
  case devices
}

enum RimeFlowSettingsStyle {
  static let windowSize = NSSize(width: 900, height: 640)
  static let minimumSize = NSSize(width: 860, height: 600)
  static let frameAutosaveName = "RimeFlowSettingsWindow.v2"
  static let sidebarWidth: CGFloat = 200
  static let pageMargin: CGFloat = 24
  static let scrollerGutter: CGFloat = 16

  static let accent = NSColor(
    name: nil,
    dynamicProvider: { appearance in
      isDark(appearance)
        ? NSColor(srgbRed: 0.573, green: 0.675, blue: 1.0, alpha: 1)
        : NSColor(srgbRed: 0.216, green: 0.369, blue: 0.886, alpha: 1)
    }
  )
  static let selectedFill = NSColor(
    name: nil,
    dynamicProvider: { appearance in
      isDark(appearance)
        ? NSColor(srgbRed: 0.16, green: 0.2, blue: 0.34, alpha: 1)
        : NSColor(srgbRed: 0.918, green: 0.941, blue: 1.0, alpha: 1)
    }
  )
  static let sidebarBackground = NSColor(
    name: nil,
    dynamicProvider: { appearance in
      isDark(appearance)
        ? NSColor(srgbRed: 0.078, green: 0.086, blue: 0.106, alpha: 1)
        : NSColor(srgbRed: 0.941, green: 0.949, blue: 0.965, alpha: 1)
    }
  )
  static let pageBackground = NSColor(
    name: nil,
    dynamicProvider: { appearance in
      isDark(appearance)
        ? NSColor(srgbRed: 0.105, green: 0.114, blue: 0.137, alpha: 1)
        : NSColor(srgbRed: 0.973, green: 0.976, blue: 0.984, alpha: 1)
    }
  )
  static let cardBackground = NSColor(
    name: nil,
    dynamicProvider: { appearance in
      isDark(appearance)
        ? NSColor(srgbRed: 0.133, green: 0.145, blue: 0.18, alpha: 1)
        : .white
    }
  )
  static let previewBackground = NSColor(
    name: nil,
    dynamicProvider: { appearance in
      isDark(appearance)
        ? NSColor(srgbRed: 0.14, green: 0.155, blue: 0.19, alpha: 1)
        : NSColor(srgbRed: 0.957, green: 0.969, blue: 0.992, alpha: 1)
    }
  )
  static let hairline = NSColor(
    name: nil,
    dynamicProvider: { appearance in
      isDark(appearance)
        ? NSColor.white.withAlphaComponent(0.09)
        : NSColor.black.withAlphaComponent(0.075)
    }
  )
  static let secondaryText = NSColor(
    name: nil,
    dynamicProvider: { appearance in
      isDark(appearance)
        ? NSColor.white.withAlphaComponent(0.56)
        : NSColor(srgbRed: 0.42, green: 0.45, blue: 0.52, alpha: 1)
    }
  )
  static let success = NSColor(
    name: nil,
    dynamicProvider: { appearance in
      isDark(appearance)
        ? NSColor(srgbRed: 0.44, green: 0.82, blue: 0.68, alpha: 1)
        : NSColor(srgbRed: 0.28, green: 0.68, blue: 0.55, alpha: 1)
    }
  )
  static let destructive = NSColor(
    name: nil,
    dynamicProvider: { appearance in
      isDark(appearance)
        ? NSColor(srgbRed: 0.95, green: 0.38, blue: 0.4, alpha: 1)
        : NSColor(srgbRed: 0.79, green: 0.18, blue: 0.21, alpha: 1)
    }
  )

  static func isDark(_ appearance: NSAppearance) -> Bool {
    appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
  }
}

protocol RimeFlowSettingsPage: AnyObject {
  var view: NSView { get }
  func didBecomeVisible()
  func willCloseWindow()
}

class RimeFlowSettingsFlippedView: NSView {
  var onLayout: (() -> Void)?

  override var isFlipped: Bool {
    true
  }

  override func layout() {
    super.layout()
    onLayout?()
  }
}

final class RimeFlowSettingsCardView: NSView {
  var cornerRadius: CGFloat = 10 {
    didSet { needsDisplay = true }
  }
  var fillColor: NSColor = RimeFlowSettingsStyle.cardBackground {
    didSet { needsDisplay = true }
  }
  var borderColor: NSColor? = RimeFlowSettingsStyle.hairline {
    didSet { needsDisplay = true }
  }
  var borderWidth: CGFloat = 1 {
    didSet { needsDisplay = true }
  }

  override var isFlipped: Bool {
    true
  }

  override func viewDidChangeEffectiveAppearance() {
    super.viewDidChangeEffectiveAppearance()
    needsDisplay = true
  }

  override func draw(_ dirtyRect: NSRect) {
    let path = NSBezierPath(
      roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5),
      xRadius: cornerRadius,
      yRadius: cornerRadius
    )
    fillColor.setFill()
    path.fill()
    if let borderColor, borderWidth > 0 {
      borderColor.setStroke()
      path.lineWidth = borderWidth
      path.stroke()
    }
  }
}

final class RimeFlowSettingsBadgeView: NSView {
  private let label = NSTextField(labelWithString: "")
  private var tint = RimeFlowSettingsStyle.accent
  private var fillColor: NSColor?
  private var fontSize: CGFloat = 10.5

  override var isFlipped: Bool {
    true
  }

  init(
    title: String,
    tint: NSColor = RimeFlowSettingsStyle.accent,
    fillColor: NSColor? = nil,
    fontSize: CGFloat = 10.5
  ) {
    self.tint = tint
    self.fillColor = fillColor
    self.fontSize = fontSize
    super.init(frame: .zero)
    label.alignment = .center
    label.lineBreakMode = .byTruncatingTail
    addSubview(label)
    update(title: title, tint: tint, fillColor: fillColor)
  }

  required init?(coder: NSCoder) {
    fatalError("init(coder:) has not been implemented")
  }

  static func fittingWidth(for title: String, fontSize: CGFloat = 10.5) -> CGFloat {
    let font = NSFont.systemFont(ofSize: fontSize, weight: .semibold)
    let width = (title as NSString).size(withAttributes: [.font: font]).width
    return ceil(width) + 24
  }

  func update(title: String, tint: NSColor, fillColor: NSColor? = nil) {
    self.tint = tint
    self.fillColor = fillColor
    label.stringValue = title
    label.font = NSFont.systemFont(ofSize: fontSize, weight: .semibold)
    label.textColor = tint
    needsDisplay = true
  }

  override func layout() {
    super.layout()
    label.frame = NSRect(
      x: 8,
      y: max(0, (bounds.height - ceil(fontSize * 1.35)) / 2),
      width: max(0, bounds.width - 16),
      height: ceil(fontSize * 1.35)
    )
  }

  override func viewDidChangeEffectiveAppearance() {
    super.viewDidChangeEffectiveAppearance()
    needsDisplay = true
  }

  override func draw(_ dirtyRect: NSRect) {
    let radius = min(bounds.height / 2, 10)
    let path = NSBezierPath(roundedRect: bounds, xRadius: radius, yRadius: radius)
    (fillColor ?? tint.withAlphaComponent(0.12)).setFill()
    path.fill()
  }
}

final class RimeFlowSettingsIconView: NSView {
  private let imageView = NSImageView(frame: .zero)
  private let tint: NSColor

  override var isFlipped: Bool {
    true
  }

  init(
    symbolName: String,
    tint: NSColor,
    pointSize: CGFloat = 16,
    weight: NSFont.Weight = .semibold
  ) {
    self.tint = tint
    super.init(frame: .zero)
    let configuration = NSImage.SymbolConfiguration(pointSize: pointSize, weight: weight)
    imageView.image = NSImage(systemSymbolName: symbolName, accessibilityDescription: nil)?
      .withSymbolConfiguration(configuration)
    imageView.contentTintColor = tint
    imageView.imageAlignment = .alignCenter
    imageView.imageScaling = .scaleNone
    addSubview(imageView)
  }

  required init?(coder: NSCoder) {
    fatalError("init(coder:) has not been implemented")
  }

  override func layout() {
    super.layout()
    imageView.frame = bounds
  }

  override func viewDidChangeEffectiveAppearance() {
    super.viewDidChangeEffectiveAppearance()
    needsDisplay = true
  }

  override func draw(_ dirtyRect: NSRect) {
    let path = NSBezierPath(
      roundedRect: bounds,
      xRadius: min(10, bounds.width * 0.28),
      yRadius: min(10, bounds.width * 0.28)
    )
    tint.withAlphaComponent(0.13).setFill()
    path.fill()
  }
}

final class RimeFlowSettingsPillButton: NSButton {
  var fillColor: NSColor = .clear {
    didSet { updateAppearance() }
  }
  var titleColor: NSColor = .labelColor {
    didSet { updateAppearance() }
  }
  var cornerRadius: CGFloat = 8 {
    didSet { updateAppearance() }
  }

  override init(frame frameRect: NSRect) {
    super.init(frame: frameRect)
    isBordered = false
    wantsLayer = true
    setButtonType(.momentaryPushIn)
    focusRingType = .exterior
    updateAppearance()
  }

  required init?(coder: NSCoder) {
    fatalError("init(coder:) has not been implemented")
  }

  override func layout() {
    super.layout()
    layer?.cornerRadius = cornerRadius
  }

  override func viewDidChangeEffectiveAppearance() {
    super.viewDidChangeEffectiveAppearance()
    updateAppearance()
  }

  private func updateAppearance() {
    wantsLayer = true
    layer?.backgroundColor = fillColor.cgColor
    layer?.cornerRadius = cornerRadius
    let paragraph = NSMutableParagraphStyle()
    paragraph.alignment = .center
    attributedTitle = NSAttributedString(
      string: title,
      attributes: [
        .font: NSFont.systemFont(ofSize: 12.5, weight: .medium),
        .foregroundColor: titleColor,
        .paragraphStyle: paragraph,
      ]
    )
  }
}

final class RimeFlowSettingsSidebarButton: NSButton {
  var isSelected = false {
    didSet { updateAppearance() }
  }

  init(title: String, symbolName: String) {
    super.init(frame: .zero)
    self.title = title
    image = NSImage(systemSymbolName: symbolName, accessibilityDescription: title)
    imagePosition = .imageLeading
    imageHugsTitle = true
    alignment = .left
    isBordered = false
    wantsLayer = true
    layer?.cornerRadius = 10
    focusRingType = .exterior
    font = NSFont.systemFont(ofSize: 13.5, weight: .medium)
    contentTintColor = .labelColor
    updateAppearance()
  }

  required init?(coder: NSCoder) {
    fatalError("init(coder:) has not been implemented")
  }

  override func viewDidChangeEffectiveAppearance() {
    super.viewDidChangeEffectiveAppearance()
    updateAppearance()
  }

  private func updateAppearance() {
    layer?.backgroundColor = isSelected
      ? RimeFlowSettingsStyle.selectedFill.cgColor
      : NSColor.clear.cgColor
    contentTintColor = isSelected
      ? RimeFlowSettingsStyle.accent
      : .labelColor
    attributedTitle = NSAttributedString(
      string: title,
      attributes: [
        .font: NSFont.systemFont(ofSize: 13.5, weight: .medium),
        .foregroundColor: isSelected
          ? RimeFlowSettingsStyle.accent
          : NSColor.labelColor,
      ]
    )
  }
}

final class RimeFlowSettingsStatusButton: NSControl {
  private var summary = "正在读取同步状态…"
  private var tint = RimeFlowSettingsStyle.secondaryText

  override var isFlipped: Bool {
    true
  }

  override func draw(_ dirtyRect: NSRect) {
    let path = NSBezierPath(
      roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5),
      xRadius: 9,
      yRadius: 9
    )
    RimeFlowSettingsStyle.cardBackground.setFill()
    path.fill()
    RimeFlowSettingsStyle.hairline.setStroke()
    path.lineWidth = 1
    path.stroke()

    let dot = NSBezierPath(ovalIn: NSRect(x: 13, y: bounds.midY - 3.5, width: 7, height: 7))
    tint.setFill()
    dot.fill()

    let paragraph = NSMutableParagraphStyle()
    paragraph.lineBreakMode = .byTruncatingTail
    let text = NSAttributedString(
      string: summary,
      attributes: [
        .font: NSFont.systemFont(ofSize: 11.5, weight: .medium),
        .foregroundColor: RimeFlowSettingsStyle.secondaryText,
        .paragraphStyle: paragraph,
      ]
    )
    text.draw(
      in: NSRect(x: 28, y: bounds.midY - 9, width: bounds.width - 52, height: 18)
    )
    let chevron = NSAttributedString(
      string: "›",
      attributes: [
        .font: NSFont.systemFont(ofSize: 17, weight: .medium),
        .foregroundColor: RimeFlowSettingsStyle.secondaryText,
      ]
    )
    chevron.draw(at: NSPoint(x: bounds.width - 23, y: bounds.midY - 12))
  }

  func update(snapshot: RimeFlowSyncSnapshot) {
    summary = snapshot.statusSummary
    if !snapshot.isCoreAvailable {
      tint = RimeFlowSettingsStyle.destructive
    } else if snapshot.isConfigured && (snapshot.isWebSocketConnected || snapshot.status?.phase == "ready") {
      tint = RimeFlowSettingsStyle.success
    } else if snapshot.status?.fatalAuthError == true {
      tint = RimeFlowSettingsStyle.destructive
    } else if snapshot.status?.phase == "connecting" {
      tint = .systemOrange
    } else {
      tint = RimeFlowSettingsStyle.secondaryText
    }
    needsDisplay = true
    setAccessibilityLabel("设备同步状态：\(summary)")
  }

  override func mouseDown(with event: NSEvent) {
    sendAction(action, to: target)
  }
}

final class RimeFlowSettingsWindowController: NSObject, NSWindowDelegate {
  static let shared = RimeFlowSettingsWindowController()

  private let window: NSWindow
  private let root = RimeFlowSettingsFlippedView(frame: .zero)
  private let sidebar = RimeFlowSettingsFlippedView(frame: .zero)
  private let pageContainer = RimeFlowSettingsFlippedView(frame: .zero)
  private let appearanceButton = RimeFlowSettingsSidebarButton(
    title: "外观与皮肤",
    symbolName: "paintpalette"
  )
  private let rulesButton = RimeFlowSettingsSidebarButton(
    title: "输入规则",
    symbolName: "keyboard"
  )
  private let voiceButton = RimeFlowSettingsSidebarButton(
    title: "语音输入",
    symbolName: "mic"
  )
  private let dictionariesButton = RimeFlowSettingsSidebarButton(
    title: "词库管理",
    symbolName: "books.vertical"
  )
  private let clipboardButton = RimeFlowSettingsSidebarButton(
    title: "剪贴板",
    symbolName: "doc.on.clipboard"
  )
  private let statusButton = RimeFlowSettingsStatusButton(frame: .zero)
  private var statusObserver: NSObjectProtocol?
  private var hasPositionedWindow = false
  private var currentRoute: RimeFlowSettingsRoute = .appearance

  private lazy var appearancePage: RimeFlowSettingsPage = {
    if RimeFlowSharedSettingsPage.isAvailable {
      return RimeFlowSharedSettingsPage()
    }
    return RimeFlowAppearanceSettingsPage(
      onOpenDevices: { [weak self] in self?.present(route: .devices) }
    )
  }()
  private lazy var rulesPage = RimeFlowRulesSettingsPage()
  private lazy var voicePage = RimeFlowVoiceSettingsPage()
  private lazy var dictionariesPage = RimeFlowDictionarySettingsPage()
  private lazy var clipboardPage = RimeFlowClipboardSettingsPage(
    onOpenInvite: { [weak self] in self?.openInviteFromPage() },
    onOpenJoin: { [weak self] in self?.openJoinFromPage() }
  )

  private override init() {
    window = NSWindow(
      contentRect: NSRect(origin: .zero, size: RimeFlowSettingsStyle.windowSize),
      styleMask: [
        .titled,
        .closable,
        .miniaturizable,
        .resizable,
        .fullSizeContentView,
      ],
      backing: .buffered,
      defer: false
    )
    super.init()
    configureWindow()
    buildShell()
    statusObserver = NotificationCenter.default.addObserver(
      forName: RimeFlowSyncManager.stateDidChangeNotification,
      object: nil,
      queue: .main
    ) { [weak self] _ in
      self?.refreshStatus()
    }
  }

  deinit {
    if let statusObserver {
      NotificationCenter.default.removeObserver(statusObserver)
    }
  }

  func present(
    route: RimeFlowSettingsRoute = .appearance,
    suggestedBundleIdentifier: String? = nil
  ) {
    if route == .rules {
      rulesPage.setSuggestedBundleIdentifier(suggestedBundleIdentifier)
    }
    positionWindowIfNeeded()
    NSApp.activate(ignoringOtherApps: true)
    window.makeKeyAndOrderFront(nil)
    select(route)
  }

  func openDevices() {
    present(route: .devices)
  }

  private func configureWindow() {
    window.title = "行云笺设置"
    window.titleVisibility = .hidden
    window.titlebarAppearsTransparent = true
    window.isMovableByWindowBackground = true
    window.isReleasedWhenClosed = false
    window.contentMinSize = RimeFlowSettingsStyle.minimumSize
    window.backgroundColor = RimeFlowSettingsStyle.pageBackground
    window.tabbingMode = .disallowed
    window.collectionBehavior = [.managed, .fullScreenPrimary]
    window.delegate = self
    window.setFrameAutosaveName(RimeFlowSettingsStyle.frameAutosaveName)
  }

  private func buildShell() {
    root.frame = NSRect(origin: .zero, size: RimeFlowSettingsStyle.windowSize)
    window.contentView = root

    sidebar.wantsLayer = true
    sidebar.layer?.backgroundColor = RimeFlowSettingsStyle.sidebarBackground.cgColor
    root.addSubview(sidebar)

    pageContainer.wantsLayer = true
    pageContainer.layer?.backgroundColor = RimeFlowSettingsStyle.pageBackground.cgColor
    root.addSubview(pageContainer)

    let iconView = NSImageView(frame: NSRect(x: 20, y: 66, width: 46, height: 46))
    iconView.image = NSApp.applicationIconImage
    iconView.imageScaling = .scaleProportionallyUpOrDown
    sidebar.addSubview(iconView)

    let titleLabel = NSTextField(labelWithString: "行云笺")
    titleLabel.frame = NSRect(x: 76, y: 66, width: 108, height: 25)
    titleLabel.font = NSFont.systemFont(ofSize: 20, weight: .semibold)
    sidebar.addSubview(titleLabel)

    let subtitleLabel = NSTextField(labelWithString: "RimeFlow")
    subtitleLabel.frame = NSRect(x: 76, y: 92, width: 108, height: 16)
    subtitleLabel.font = NSFont.systemFont(ofSize: 11.5, weight: .medium)
    subtitleLabel.textColor = RimeFlowSettingsStyle.secondaryText
    sidebar.addSubview(subtitleLabel)

    let entries: [(RimeFlowSettingsSidebarButton, RimeFlowSettingsRoute)] = [
      (appearanceButton, .appearance),
      (rulesButton, .rules),
      (voiceButton, .voice),
      (dictionariesButton, .dictionaries),
      (clipboardButton, .clipboardHistory),
    ]
    for (index, entry) in entries.enumerated() {
      let button = entry.0
      button.frame = NSRect(x: 14, y: 146 + CGFloat(index) * 46, width: 172, height: 36)
      button.target = self
      button.action = #selector(navigationClicked(_:))
      button.tag = index
      sidebar.addSubview(button)
    }

    statusButton.frame = .zero
    statusButton.target = self
    statusButton.action = #selector(statusClicked)
    statusButton.toolTip = "查看剪贴板与设备管理"
    sidebar.addSubview(statusButton)

    root.onLayout = { [weak self] in
      self?.layoutShell()
    }
  }

  private func layoutShell() {
    let bounds = root.bounds
    sidebar.frame = NSRect(
      x: 0,
      y: 0,
      width: RimeFlowSettingsStyle.sidebarWidth,
      height: bounds.height
    )
    pageContainer.frame = NSRect(
      x: RimeFlowSettingsStyle.sidebarWidth,
      y: 0,
      width: max(0, bounds.width - RimeFlowSettingsStyle.sidebarWidth),
      height: bounds.height
    )
    statusButton.frame = NSRect(
      x: 14,
      y: max(112, bounds.height - 58),
      width: 172,
      height: 40
    )
    for page in pages {
      page.view.frame = pageContainer.bounds
    }
  }

  private var pages: [RimeFlowSettingsPage] {
    [appearancePage, rulesPage, voicePage, dictionariesPage, clipboardPage]
  }

  @objc private func navigationClicked(_ sender: NSButton) {
    let routes: [RimeFlowSettingsRoute] = [
      .appearance,
      .rules,
      .voice,
      .dictionaries,
      .clipboardHistory,
    ]
    guard routes.indices.contains(sender.tag) else {
      return
    }
    select(routes[sender.tag])
  }

  @objc private func statusClicked() {
    select(.devices)
  }

  private func select(_ route: RimeFlowSettingsRoute) {
    currentRoute = route
    let page: RimeFlowSettingsPage
    switch route {
    case .appearance:
      page = appearancePage
      appearanceButton.isSelected = true
      rulesButton.isSelected = false
      voiceButton.isSelected = false
      dictionariesButton.isSelected = false
      clipboardButton.isSelected = false
    case .rules:
      page = rulesPage
      appearanceButton.isSelected = false
      rulesButton.isSelected = true
      voiceButton.isSelected = false
      dictionariesButton.isSelected = false
      clipboardButton.isSelected = false
    case .voice:
      page = voicePage
      appearanceButton.isSelected = false
      rulesButton.isSelected = false
      voiceButton.isSelected = true
      dictionariesButton.isSelected = false
      clipboardButton.isSelected = false
    case .dictionaries:
      page = dictionariesPage
      appearanceButton.isSelected = false
      rulesButton.isSelected = false
      voiceButton.isSelected = false
      dictionariesButton.isSelected = true
      clipboardButton.isSelected = false
    case .clipboardHistory, .devices:
      page = clipboardPage
      appearanceButton.isSelected = false
      rulesButton.isSelected = false
      voiceButton.isSelected = false
      dictionariesButton.isSelected = false
      clipboardButton.isSelected = true
      clipboardPage.showTab(route == .devices ? .devices : .history)
    }
    for existing in pages {
      existing.view.removeFromSuperview()
    }
    pageContainer.addSubview(page.view)
    page.view.frame = pageContainer.bounds
    page.didBecomeVisible()
    refreshStatus()
  }

  private func refreshStatus() {
    statusButton.update(snapshot: RimeFlowSyncManager.shared.snapshot())
  }

  private func positionWindowIfNeeded() {
    guard let screen = rimeFlowSettingsBuiltInScreen() else {
      return
    }
    if hasPositionedWindow {
      if !screen.visibleFrame.contains(window.frame) {
        center(window, on: screen)
      }
      return
    }
    hasPositionedWindow = true
    if window.setFrameUsingName(RimeFlowSettingsStyle.frameAutosaveName),
       screen.visibleFrame.contains(window.frame) {
      return
    }
    center(window, on: screen)
  }

  private func center(_ window: NSWindow, on screen: NSScreen) {
    let visible = screen.visibleFrame
    window.setFrameOrigin(
      NSPoint(
        x: visible.midX - window.frame.width / 2,
        y: visible.midY - window.frame.height / 2
      )
    )
  }

  private func openInviteFromPage() {
    clipboardPage.presentInviteDialog()
  }

  private func openJoinFromPage() {
    clipboardPage.presentJoinDialog()
  }

  func windowWillClose(_ notification: Notification) {
    for page in pages {
      page.willCloseWindow()
    }
  }
}

func rimeFlowSettingsBuiltInScreen() -> NSScreen? {
  for screen in NSScreen.screens {
    if let number = screen.deviceDescription[
      NSDeviceDescriptionKey("NSScreenNumber")
    ] as? CGDirectDisplayID,
       CGDisplayIsBuiltin(number) != 0 {
      return screen
    }
  }
  return NSScreen.main
}

func rimeFlowSettingsLabel(
  _ text: String,
  size: CGFloat = 13,
  weight: NSFont.Weight = .regular,
  color: NSColor = .labelColor
) -> NSTextField {
  let label = NSTextField(labelWithString: text)
  label.font = NSFont.systemFont(ofSize: size, weight: weight)
  label.textColor = color
  label.lineBreakMode = .byTruncatingTail
  return label
}

func rimeFlowSettingsWrappingLabel(
  _ text: String,
  size: CGFloat = 12,
  color: NSColor = RimeFlowSettingsStyle.secondaryText
) -> NSTextField {
  let label = NSTextField(wrappingLabelWithString: text)
  label.font = NSFont.systemFont(ofSize: size)
  label.textColor = color
  return label
}

func rimeFlowSettingsWrappedHeight(
  _ text: String,
  width: CGFloat,
  font: NSFont,
  lineSpacing: CGFloat = 2
) -> CGFloat {
  guard width > 0, !text.isEmpty else {
    return 0
  }
  let paragraph = NSMutableParagraphStyle()
  paragraph.lineBreakMode = .byWordWrapping
  paragraph.lineSpacing = lineSpacing
  let bounds = (text as NSString).boundingRect(
    with: NSSize(width: width, height: .greatestFiniteMagnitude),
    options: [.usesLineFragmentOrigin, .usesFontLeading],
    attributes: [
      .font: font,
      .paragraphStyle: paragraph,
    ],
    context: nil
  )
  return ceil(bounds.height)
}

func rimeFlowConfigureSettingsScrollView(
  _ scrollView: NSScrollView,
  document: NSView
) {
  scrollView.borderType = .noBorder
  scrollView.drawsBackground = false
  scrollView.hasVerticalScroller = true
  scrollView.hasHorizontalScroller = false
  scrollView.autohidesScrollers = true
  scrollView.documentView = document
}

extension RimeFlowSettingsCardView {
  func addHairline(atY y: CGFloat, leading: CGFloat = 16, trailing: CGFloat = 16) {
    let line = NSView(frame: NSRect(
      x: leading,
      y: y,
      width: max(0, bounds.width - leading - trailing),
      height: 1
    ))
    line.wantsLayer = true
    line.layer?.backgroundColor = RimeFlowSettingsStyle.hairline.cgColor
    line.autoresizingMask = [.width]
    addSubview(line)
  }
}
