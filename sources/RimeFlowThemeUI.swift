import AppKit

final class RimeFlowThemeRuntime {
  static let shared = RimeFlowThemeRuntime()

  let store: RimeFlowThemeStore

  private init() {
    let sharedSupport = URL(
      fileURLWithPath: Bundle.main.sharedSupportPath ?? "",
      isDirectory: true
    )
    store = RimeFlowThemeStore(
      userDirectory: SquirrelApp.userDir,
      sharedSupportDirectory: sharedSupport
    )
  }

  func loadCatalog() -> RimeFlowThemeCatalog {
    store.loadCatalog()
  }

  func loadAppearanceMode() -> RimeFlowAppearanceMode {
    store.loadAppearanceMode()
  }

  func applyApplicationAppearance() {
    NSApplication.shared.appearance = loadAppearanceMode().appearance
  }

  func migrateLegacyPreferencesIfNeeded(defaults: UserDefaults = .standard) {
    let migrationKey = "RimeFlowTheme.legacyMigrated.v1"
    guard !defaults.bool(forKey: migrationKey) else {
      return
    }
    let legacyAppearanceKey = "RimeFlowTheme.appearance.v1"
    let legacyFamilyKey = "RimeFlowTheme.family.v1"
    let legacyLayoutKey = "RimeFlowTheme.layout.v1"
    let fileManager = FileManager.default

    if !fileManager.fileExists(atPath: store.squirrelCustomURL.path) {
      let catalog = store.loadCatalog()
      if let family = defaults.string(forKey: legacyFamilyKey),
         let builtIn = catalog.themes.first(where: { $0.identifier == "builtin:\(family)" }) {
        try? store.selectTheme(builtIn, in: catalog)
      }
      if let rawLayout = defaults.string(forKey: legacyLayoutKey),
         let layout = RimeFlowCandidateLayout(rawValue: rawLayout) {
        try? store.saveCandidateLayout(layout)
      }
    }
    if !fileManager.fileExists(atPath: store.appearanceURL.path),
       let rawAppearance = defaults.string(forKey: legacyAppearanceKey),
       let appearance = RimeFlowAppearanceMode(rawValue: rawAppearance) {
      try? store.saveAppearanceMode(appearance)
    }
    defaults.removeObject(forKey: legacyAppearanceKey)
    defaults.removeObject(forKey: legacyFamilyKey)
    defaults.removeObject(forKey: legacyLayoutKey)
    defaults.set(true, forKey: migrationKey)
  }

  func activeTheme(
    in catalog: RimeFlowThemeCatalog,
    config: SquirrelConfig?
  ) -> RimeFlowThemeRecord? {
    guard let config else {
      return nil
    }
    let light = config.getString("style/color_scheme")
    let dark = config.getString("style/color_scheme_dark")
    return catalog.themes.first {
      $0.lightSchemeID == light && $0.darkSchemeID == dark
    } ?? catalog.themes.first {
      $0.lightSchemeID == light || $0.darkSchemeID == dark
    }
  }

  func currentLayout(config: SquirrelConfig?) -> RimeFlowCandidateLayout {
    RimeFlowCandidateLayout(
      configValue: config?.getString("style/candidate_list_layout")
    ) ?? .horizontal
  }

  func currentPageSize() -> Int {
    let config = SquirrelConfig()
    guard config.openConfig(named: "default"),
          let value = config.getDouble("menu/page_size") else {
      return 7
    }
    return min(9, max(3, Int(value.rounded())))
  }

  func currentStylePreferences(config: SquirrelConfig?) -> RimeFlowStylePreferences {
    let defaults = RimeFlowStylePreferences.defaults
    func clamped(_ value: CGFloat??, range: ClosedRange<Int>, fallback: Int) -> Int {
      guard let value = value ?? nil else {
        return fallback
      }
      return min(range.upperBound, max(range.lowerBound, Int(value.rounded())))
    }
    let fontFace = config?.getString("style/font_face")?.trimmingCharacters(in: .whitespacesAndNewlines)
    let format = config?.getString("style/candidate_format")
    let notificationRaw = config?.getString("show_notifications_when") ?? ""
    return RimeFlowStylePreferences(
      inlinePreedit: config?.getBool("style/inline_preedit") ?? defaults.inlinePreedit,
      inlineCandidate: config?.getBool("style/inline_candidate") ?? defaults.inlineCandidate,
      showPaging: config?.getBool("style/show_paging") ?? defaults.showPaging,
      fontFace: (fontFace?.isEmpty == false ? fontFace! : defaults.fontFace),
      fontPoint: clamped(config?.getDouble("style/font_point"), range: 12...28, fallback: defaults.fontPoint),
      labelFontPoint: clamped(config?.getDouble("style/label_font_point"), range: 9...22, fallback: defaults.labelFontPoint),
      commentFontPoint: clamped(config?.getDouble("style/comment_font_point"), range: 9...22, fallback: defaults.commentFontPoint),
      candidateFormat: (format?.isEmpty == false ? format! : defaults.candidateFormat),
      lineSpacing: clamped(config?.getDouble("style/line_spacing"), range: 0...24, fallback: defaults.lineSpacing),
      preeditSpacing: clamped(config?.getDouble("style/spacing"), range: 0...24, fallback: defaults.preeditSpacing),
      cornerRadius: clamped(config?.getDouble("style/corner_radius"), range: 0...24, fallback: defaults.cornerRadius),
      hilitedCornerRadius: clamped(config?.getDouble("style/hilited_corner_radius"), range: 0...20, fallback: defaults.hilitedCornerRadius),
      borderWidth: clamped(config?.getDouble("style/border_width"), range: 0...8, fallback: defaults.borderWidth),
      borderHeight: clamped(config?.getDouble("style/border_height"), range: 0...8, fallback: defaults.borderHeight),
      alphaPercent: clamped(config?.getDouble("style/alpha").map { $0 * 100.0 }, range: 50...100, fallback: defaults.alphaPercent),
      translucency: config?.getBool("style/translucency") ?? defaults.translucency,
      shadowSize: clamped(config?.getDouble("style/shadow_size"), range: 0...12, fallback: defaults.shadowSize),
      memorizeSize: config?.getBool("style/memorize_size") ?? defaults.memorizeSize,
      notificationMode: RimeFlowNotificationMode(rawValue: notificationRaw) ?? defaults.notificationMode
    )
  }

  @discardableResult
  func reloadAfterThemeChange(
    reloadDefault: Bool = true,
    reloadSquirrel: Bool = true
  ) -> Bool {
    let ok = NSApp.squirrelAppDelegate.reloadThemeConfiguration(
      reloadDefault: reloadDefault,
      reloadSquirrel: reloadSquirrel
    )
    applyApplicationAppearance()
    return ok
  }

  @discardableResult
  func sanitizeManagedConfiguration() -> Bool {
    do {
      try store.sanitizeManagedConfiguration()
      return true
    } catch {
      NSLog("RimeFlow theme config sanitization failed: %@", error.localizedDescription)
      return false
    }
  }
}

final class RimeFlowThemeWindowController: NSObject, NSWindowDelegate {
  static let shared = RimeFlowThemeWindowController()

  private static let panelSize = NSSize(width: 1040, height: 748)
  private static let leftColumnX: CGFloat = 24
  private static let leftColumnWidth: CGFloat = 408
  private static let rightColumnX: CGFloat = 452
  private static let rightColumnWidth: CGFloat = 564

  private let panel: NSPanel
  private let sectionControl = NSSegmentedControl(
    labels: ["常用", "高级"],
    trackingMode: .selectOne,
    target: nil,
    action: nil
  )
  private let basicControlsView = RimeFlowThemeContentView(frame: .zero)
  private let advancedControlsView = RimeFlowThemeContentView(frame: .zero)
  private let appearanceControl = NSSegmentedControl(
    labels: RimeFlowAppearanceMode.allCases.map(\.title),
    trackingMode: .selectOne,
    target: nil,
    action: nil
  )
  private let layoutControl = NSSegmentedControl(
    labels: RimeFlowCandidateLayout.allCases.map(\.title),
    trackingMode: .selectOne,
    target: nil,
    action: nil
  )
  private let inlinePreeditControl = NSSegmentedControl(
    labels: ["输入框内", "候选窗顶部"],
    trackingMode: .selectOne,
    target: nil,
    action: nil
  )
  private let pageSizePopUp = NSPopUpButton(frame: .zero, pullsDown: false)
  private let fontFacePopUp = NSPopUpButton(frame: .zero, pullsDown: false)
  private let fontPointField = NSTextField(labelWithString: "16")
  private let fontPointStepper = NSStepper(frame: .zero)
  private let labelFontPointField = NSTextField(labelWithString: "11")
  private let labelFontPointStepper = NSStepper(frame: .zero)
  private let commentFontPointField = NSTextField(labelWithString: "13")
  private let commentFontPointStepper = NSStepper(frame: .zero)
  private let showPagingCheckbox = NSButton(checkboxWithTitle: "显示翻页箭头", target: nil, action: nil)
  private let inlineCandidateCheckbox = NSButton(checkboxWithTitle: "输入框预览候选词", target: nil, action: nil)
  private let formatPresetControl = NSSegmentedControl(
    labels: ["1 词", "1. 词", "1 词 注", "自定义"],
    trackingMode: .selectOne,
    target: nil,
    action: nil
  )
  private let candidateFormatField = NSTextField(frame: .zero)
  private let lineSpacingField = NSTextField(labelWithString: "5")
  private let lineSpacingStepper = NSStepper(frame: .zero)
  private let preeditSpacingField = NSTextField(labelWithString: "8")
  private let preeditSpacingStepper = NSStepper(frame: .zero)
  private let cornerRadiusField = NSTextField(labelWithString: "13")
  private let cornerRadiusStepper = NSStepper(frame: .zero)
  private let hilitedCornerRadiusField = NSTextField(labelWithString: "9")
  private let hilitedCornerRadiusStepper = NSStepper(frame: .zero)
  private let borderWidthField = NSTextField(labelWithString: "1")
  private let borderWidthStepper = NSStepper(frame: .zero)
  private let borderHeightField = NSTextField(labelWithString: "1")
  private let borderHeightStepper = NSStepper(frame: .zero)
  private let alphaSlider = NSSlider(value: 100, minValue: 50, maxValue: 100, target: nil, action: nil)
  private let alphaValueLabel = NSTextField(labelWithString: "100%")
  private let shadowSizeField = NSTextField(labelWithString: "0")
  private let shadowSizeStepper = NSStepper(frame: .zero)
  private let translucencyCheckbox = NSButton(checkboxWithTitle: "启用半透明毛玻璃（透明背景时可见）", target: nil, action: nil)
  private let memorizeSizeCheckbox = NSButton(checkboxWithTitle: "记忆候选窗尺寸（减少输入时左右跳动）", target: nil, action: nil)
  private let notificationControl = NSSegmentedControl(
    labels: RimeFlowNotificationMode.allCases.map(\.title),
    trackingMode: .selectOne,
    target: nil,
    action: nil
  )
  private let scrollView = NSScrollView(frame: .zero)
  private let tableView = NSTableView(frame: .zero)
  private let previewView = RimeFlowThemePreviewView(frame: .zero)
  private let previewCaptionLabel = NSTextField(labelWithString: "")
  private let dirtyBadge = RimeFlowBadgeView(title: "未应用", tint: .systemOrange)
  private let statusLabel = NSTextField(labelWithString: "皮肤和排版配置只写入用户目录。")
  private let issueLabel = NSTextField(labelWithString: "")
  private let copyButton = NSButton(title: "复制为新主题", target: nil, action: nil)
  private let editButton = NSButton(title: "编辑", target: nil, action: nil)
  private let deleteButton = NSButton(title: "删除", target: nil, action: nil)
  private let resetButton = NSButton(title: "恢复默认", target: nil, action: nil)
  private let openDirectoryButton = NSButton(title: "打开主题目录", target: nil, action: nil)
  private let cancelButton = NSButton(title: "取消", target: nil, action: nil)
  private let applyButton = NSButton(title: "应用", target: nil, action: nil)
  private var catalog = RimeFlowThemeCatalog(themes: [], issues: [])
  private var selectedRecord: RimeFlowThemeRecord?
  private var activeRecord: RimeFlowThemeRecord?
  private var savedAppearance: RimeFlowAppearanceMode = .system
  private var savedThemeID: String?
  private var savedLayout: RimeFlowCandidateLayout = .horizontal
  private var savedPageSize = 7
  private var savedStyle = RimeFlowStylePreferences.defaults
  private var draftAppearance: RimeFlowAppearanceMode = .system
  private var draftLayout: RimeFlowCandidateLayout = .horizontal
  private var draftPageSize = 7
  private var draftStyle = RimeFlowStylePreferences.defaults
  private var isRefreshing = false
  private var isApplyingChange = false
  private var hasPositionedPanel = false
  private var editorController: RimeFlowThemeEditorController?

  private override init() {
    let panel = NSPanel(
      contentRect: NSRect(origin: .zero, size: Self.panelSize),
      styleMask: [.titled, .closable],
      backing: .buffered,
      defer: false
    )
    panel.title = "RimeFlow · 外观与皮肤"
    panel.isReleasedWhenClosed = false
    panel.backgroundColor = .windowBackgroundColor
    panel.setFrameAutosaveName("RimeFlowThemeWindow")
    self.panel = panel
    super.init()
    panel.delegate = self
    setupContent()
  }

  func present() {
    previewView.config = nil
    NSApp.squirrelAppDelegate.loadSettings()
    refresh()
    rimeFlowPositionPanelIfNeeded(
      panel,
      autosaveName: "RimeFlowThemeWindow",
      hasPositioned: &hasPositionedPanel
    )
    NSApp.activate(ignoringOtherApps: true)
    panel.makeKeyAndOrderFront(nil)
  }

  private func setupContent() {
    let content = RimeFlowThemeContentView(frame: NSRect(origin: .zero, size: Self.panelSize))
    panel.contentView = content

    let headerIcon = RimeFlowHeaderIconView(symbolName: "paintpalette.fill", tint: .controlAccentColor)
    headerIcon.frame = NSRect(x: 24, y: 18, width: 38, height: 38)
    content.addSubview(headerIcon)

    let heading = NSTextField(labelWithString: "外观与皮肤")
    heading.frame = NSRect(x: 74, y: 16, width: 320, height: 22)
    heading.font = NSFont.systemFont(ofSize: 17, weight: .semibold)
    heading.textColor = .labelColor
    content.addSubview(heading)

    let intro = NSTextField(
      labelWithString: "左侧修改仅更新右侧预览；点击「应用」后写入用户目录并生效。"
    )
    intro.frame = NSRect(x: 74, y: 39, width: 640, height: 18)
    intro.font = NSFont.systemFont(ofSize: 12)
    intro.textColor = .secondaryLabelColor
    content.addSubview(intro)

    sectionControl.frame = NSRect(x: Self.panelSize.width - 24 - 168, y: 23, width: 168, height: 28)
    sectionControl.selectedSegment = 0
    sectionControl.target = self
    sectionControl.action = #selector(sectionChanged)
    content.addSubview(sectionControl)

    let columnFrame = NSRect(x: Self.leftColumnX, y: 72, width: Self.leftColumnWidth, height: 572)
    basicControlsView.frame = columnFrame
    advancedControlsView.frame = columnFrame
    advancedControlsView.isHidden = true
    content.addSubview(basicControlsView)
    content.addSubview(advancedControlsView)

    setupBasicControls(in: basicControlsView)
    setupAdvancedControls(in: advancedControlsView)

    let previewCard = RimeFlowCardView(frame: NSRect(
      x: Self.rightColumnX,
      y: 72,
      width: Self.rightColumnWidth,
      height: 572
    ))
    content.addSubview(previewCard)

    let previewTitle = makeSectionLabel("实时预览")
    previewTitle.frame = NSRect(x: 18, y: 14, width: 90, height: 18)
    previewCard.addSubview(previewTitle)

    dirtyBadge.frame = NSRect(x: 92, y: 13, width: 58, height: 20)
    dirtyBadge.isHidden = true
    previewCard.addSubview(dirtyBadge)

    previewCaptionLabel.frame = NSRect(x: 160, y: 14, width: Self.rightColumnWidth - 178, height: 18)
    previewCaptionLabel.font = NSFont.systemFont(ofSize: 11.5)
    previewCaptionLabel.textColor = .secondaryLabelColor
    previewCaptionLabel.alignment = .right
    previewCaptionLabel.lineBreakMode = .byTruncatingTail
    previewCard.addSubview(previewCaptionLabel)

    previewView.frame = NSRect(
      x: 16,
      y: 42,
      width: Self.rightColumnWidth - 32,
      height: 492
    )
    previewCard.addSubview(previewView)

    let directoryHint = NSTextField(
      labelWithString: "用户主题目录：~/Library/RimeFlow/themes/*.yaml"
    )
    directoryHint.frame = NSRect(x: 18, y: 544, width: Self.rightColumnWidth - 36, height: 16)
    directoryHint.font = NSFont.monospacedSystemFont(ofSize: 10.5, weight: .regular)
    directoryHint.textColor = .tertiaryLabelColor
    previewCard.addSubview(directoryHint)

    let footerSeparator = NSBox(frame: NSRect(x: 24, y: 660, width: Self.panelSize.width - 48, height: 1))
    footerSeparator.boxType = .separator
    content.addSubview(footerSeparator)

    openDirectoryButton.frame = NSRect(x: 24, y: 676, width: 132, height: 30)
    openDirectoryButton.bezelStyle = .rounded
    openDirectoryButton.image = NSImage(systemSymbolName: "folder", accessibilityDescription: nil)
    openDirectoryButton.imagePosition = .imageLeading
    openDirectoryButton.target = self
    openDirectoryButton.action = #selector(openThemeDirectory)
    content.addSubview(openDirectoryButton)

    resetButton.frame = NSRect(x: 166, y: 676, width: 104, height: 30)
    resetButton.bezelStyle = .rounded
    resetButton.image = NSImage(systemSymbolName: "arrow.counterclockwise", accessibilityDescription: nil)
    resetButton.imagePosition = .imageLeading
    resetButton.target = self
    resetButton.action = #selector(resetDefaults)
    content.addSubview(resetButton)

    statusLabel.frame = NSRect(x: 288, y: 682, width: 492, height: 18)
    statusLabel.font = NSFont.systemFont(ofSize: 11)
    statusLabel.textColor = .secondaryLabelColor
    statusLabel.lineBreakMode = .byTruncatingTail
    content.addSubview(statusLabel)

    issueLabel.frame = NSRect(x: 24, y: 712, width: 760, height: 22)
    issueLabel.font = NSFont.systemFont(ofSize: 10.5)
    issueLabel.textColor = .systemOrange
    issueLabel.lineBreakMode = .byTruncatingTail
    content.addSubview(issueLabel)

    cancelButton.frame = NSRect(x: 822, y: 675, width: 90, height: 32)
    cancelButton.bezelStyle = .rounded
    cancelButton.keyEquivalent = "\u{1b}"
    cancelButton.target = self
    cancelButton.action = #selector(cancelChanges)
    content.addSubview(cancelButton)

    applyButton.frame = NSRect(x: 924, y: 675, width: 92, height: 32)
    applyButton.bezelStyle = .rounded
    applyButton.keyEquivalent = "\r"
    applyButton.target = self
    applyButton.action = #selector(applyChanges)
    content.addSubview(applyButton)
  }

  private func setupBasicControls(in content: NSView) {
    let themeCard = RimeFlowCardView(frame: NSRect(x: 0, y: 0, width: Self.leftColumnWidth, height: 306))
    content.addSubview(themeCard)

    let appearanceTitle = makeSectionLabel("外观模式")
    appearanceTitle.frame = NSRect(x: 16, y: 18, width: 68, height: 18)
    themeCard.addSubview(appearanceTitle)

    appearanceControl.frame = NSRect(x: 90, y: 13, width: 302, height: 28)
    appearanceControl.target = self
    appearanceControl.action = #selector(appearanceChanged)
    themeCard.addSubview(appearanceControl)

    let cardDivider = NSBox(frame: NSRect(x: 16, y: 52, width: Self.leftColumnWidth - 32, height: 1))
    cardDivider.boxType = .separator
    themeCard.addSubview(cardDivider)

    let themeTitle = makeSectionLabel("皮肤")
    themeTitle.frame = NSRect(x: 16, y: 64, width: 42, height: 18)
    themeCard.addSubview(themeTitle)

    let themeHint = NSTextField(
      labelWithString: "内置皮肤只读；复制为我的主题后可编辑配色。"
    )
    themeHint.frame = NSRect(x: 56, y: 66, width: 336, height: 16)
    themeHint.font = NSFont.systemFont(ofSize: 10.5)
    themeHint.textColor = .secondaryLabelColor
    themeHint.lineBreakMode = .byTruncatingTail
    themeCard.addSubview(themeHint)

    let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("theme"))
    column.width = Self.leftColumnWidth - 24
    column.minWidth = 240
    column.resizingMask = .autoresizingMask
    tableView.addTableColumn(column)
    tableView.headerView = nil
    tableView.rowHeight = 58
    tableView.intercellSpacing = NSSize(width: 0, height: 3)
    tableView.selectionHighlightStyle = .none
    tableView.allowsMultipleSelection = false
    tableView.allowsEmptySelection = false
    tableView.columnAutoresizingStyle = .uniformColumnAutoresizingStyle
    tableView.backgroundColor = .clear
    tableView.delegate = self
    tableView.dataSource = self

    scrollView.frame = NSRect(
      x: 12,
      y: 88,
      width: Self.leftColumnWidth - 24,
      height: 170
    )
    scrollView.borderType = .noBorder
    scrollView.hasVerticalScroller = true
    scrollView.autohidesScrollers = true
    scrollView.drawsBackground = false
    scrollView.documentView = tableView
    themeCard.addSubview(scrollView)

    copyButton.frame = NSRect(x: 16, y: 266, width: 138, height: 28)
    copyButton.bezelStyle = .rounded
    copyButton.image = NSImage(systemSymbolName: "doc.on.doc", accessibilityDescription: nil)
    copyButton.imagePosition = .imageLeading
    copyButton.target = self
    copyButton.action = #selector(copyTheme)
    themeCard.addSubview(copyButton)

    editButton.frame = NSRect(x: 164, y: 266, width: 82, height: 28)
    editButton.bezelStyle = .rounded
    editButton.image = NSImage(systemSymbolName: "slider.horizontal.3", accessibilityDescription: nil)
    editButton.imagePosition = .imageLeading
    editButton.target = self
    editButton.action = #selector(editTheme)
    themeCard.addSubview(editButton)

    deleteButton.frame = NSRect(x: 256, y: 266, width: 82, height: 28)
    deleteButton.bezelStyle = .rounded
    deleteButton.image = NSImage(systemSymbolName: "trash", accessibilityDescription: nil)
    deleteButton.imagePosition = .imageLeading
    deleteButton.target = self
    deleteButton.action = #selector(deleteTheme)
    themeCard.addSubview(deleteButton)

    let layoutCard = RimeFlowCardView(frame: NSRect(x: 0, y: 318, width: Self.leftColumnWidth, height: 254))
    content.addSubview(layoutCard)

    let layoutTitle = makeSectionLabel("候选排列")
    layoutTitle.frame = NSRect(x: 16, y: 19, width: 68, height: 18)
    layoutCard.addSubview(layoutTitle)

    layoutControl.frame = NSRect(x: 90, y: 14, width: 142, height: 28)
    layoutControl.target = self
    layoutControl.action = #selector(layoutChanged)
    layoutCard.addSubview(layoutControl)

    let pageSizeTitle = makeSectionLabel("数量")
    pageSizeTitle.frame = NSRect(x: 244, y: 19, width: 34, height: 18)
    layoutCard.addSubview(pageSizeTitle)

    pageSizePopUp.frame = NSRect(x: 280, y: 14, width: 66, height: 28)
    pageSizePopUp.removeAllItems()
    pageSizePopUp.addItems(withTitles: (3...9).map(String.init))
    pageSizePopUp.target = self
    pageSizePopUp.action = #selector(pageSizeChanged)
    layoutCard.addSubview(pageSizePopUp)

    let pageSizeHint = NSTextField(labelWithString: "默认7")
    pageSizeHint.frame = NSRect(x: 350, y: 20, width: 44, height: 16)
    pageSizeHint.font = NSFont.systemFont(ofSize: 10.5)
    pageSizeHint.textColor = .secondaryLabelColor
    layoutCard.addSubview(pageSizeHint)

    let preeditTitle = makeSectionLabel("编码显示")
    preeditTitle.frame = NSRect(x: 16, y: 59, width: 68, height: 18)
    layoutCard.addSubview(preeditTitle)

    inlinePreeditControl.frame = NSRect(x: 90, y: 54, width: 228, height: 28)
    inlinePreeditControl.target = self
    inlinePreeditControl.action = #selector(styleControlChanged)
    layoutCard.addSubview(inlinePreeditControl)

    let preeditHint = NSTextField(labelWithString: "Chrome、Edge 等应用规则可能单独覆盖此项。")
    preeditHint.frame = NSRect(x: 16, y: 86, width: Self.leftColumnWidth - 32, height: 15)
    preeditHint.font = NSFont.systemFont(ofSize: 10.5)
    preeditHint.textColor = .secondaryLabelColor
    layoutCard.addSubview(preeditHint)

    let fontSizeTitle = makeSectionLabel("字号")
    fontSizeTitle.frame = NSRect(x: 16, y: 118, width: 68, height: 18)
    layoutCard.addSubview(fontSizeTitle)

    addStepperControl(
      to: layoutCard,
      label: "候选",
      x: 90,
      y: 112,
      valueField: fontPointField,
      stepper: fontPointStepper,
      range: 12...28,
      pillWidth: 96
    )
    addStepperControl(
      to: layoutCard,
      label: "序号",
      x: 193,
      y: 112,
      valueField: labelFontPointField,
      stepper: labelFontPointStepper,
      range: 9...22,
      pillWidth: 96
    )
    addStepperControl(
      to: layoutCard,
      label: "注解",
      x: 296,
      y: 112,
      valueField: commentFontPointField,
      stepper: commentFontPointStepper,
      range: 9...22,
      pillWidth: 96
    )

    let fontFaceTitle = makeSectionLabel("字体")
    fontFaceTitle.frame = NSRect(x: 16, y: 161, width: 68, height: 18)
    layoutCard.addSubview(fontFaceTitle)

    fontFacePopUp.frame = NSRect(x: 90, y: 156, width: 302, height: 28)
    fontFacePopUp.target = self
    fontFacePopUp.action = #selector(styleControlChanged)
    layoutCard.addSubview(fontFacePopUp)

    showPagingCheckbox.frame = NSRect(x: 16, y: 198, width: 150, height: 22)
    showPagingCheckbox.target = self
    showPagingCheckbox.action = #selector(styleControlChanged)
    layoutCard.addSubview(showPagingCheckbox)

    inlineCandidateCheckbox.frame = NSRect(x: 178, y: 198, width: 214, height: 22)
    inlineCandidateCheckbox.target = self
    inlineCandidateCheckbox.action = #selector(styleControlChanged)
    layoutCard.addSubview(inlineCandidateCheckbox)

    let syncNote = NSTextField(labelWithString: "三个字号独立生效，与 Windows 端配置项语义对齐。")
    syncNote.frame = NSRect(x: 16, y: 226, width: Self.leftColumnWidth - 32, height: 16)
    syncNote.font = NSFont.systemFont(ofSize: 10.5)
    syncNote.textColor = .tertiaryLabelColor
    layoutCard.addSubview(syncNote)
  }

  private func setupAdvancedControls(in content: NSView) {
    let formatCard = RimeFlowCardView(frame: NSRect(x: 0, y: 0, width: Self.leftColumnWidth, height: 112))
    content.addSubview(formatCard)

    let formatTitle = makeSectionLabel("候选格式")
    formatTitle.frame = NSRect(x: 16, y: 18, width: 68, height: 18)
    formatCard.addSubview(formatTitle)

    formatPresetControl.frame = NSRect(x: 90, y: 13, width: 302, height: 28)
    formatPresetControl.target = self
    formatPresetControl.action = #selector(formatPresetChanged)
    formatCard.addSubview(formatPresetControl)

    candidateFormatField.frame = NSRect(x: 90, y: 50, width: 302, height: 25)
    candidateFormatField.font = NSFont.monospacedSystemFont(ofSize: 11.5, weight: .regular)
    candidateFormatField.delegate = self
    formatCard.addSubview(candidateFormatField)

    let formatHint = NSTextField(labelWithString: "可用占位符：[label]  [candidate]  [comment]")
    formatHint.frame = NSRect(x: 90, y: 82, width: 302, height: 16)
    formatHint.font = NSFont.systemFont(ofSize: 10.5)
    formatHint.textColor = .tertiaryLabelColor
    formatCard.addSubview(formatHint)

    let metricsCard = RimeFlowCardView(frame: NSRect(x: 0, y: 124, width: Self.leftColumnWidth, height: 146))
    content.addSubview(metricsCard)

    addLabeledStepperRow(
      to: metricsCard,
      leftLabel: "候选行距",
      leftValueField: lineSpacingField,
      leftStepper: lineSpacingStepper,
      leftRange: 0...24,
      rightLabel: "编码间距",
      rightValueField: preeditSpacingField,
      rightStepper: preeditSpacingStepper,
      rightRange: 0...24,
      y: 16
    )
    addLabeledStepperRow(
      to: metricsCard,
      leftLabel: "面板圆角",
      leftValueField: cornerRadiusField,
      leftStepper: cornerRadiusStepper,
      leftRange: 0...24,
      rightLabel: "选中圆角",
      rightValueField: hilitedCornerRadiusField,
      rightStepper: hilitedCornerRadiusStepper,
      rightRange: 0...20,
      y: 59
    )
    addLabeledStepperRow(
      to: metricsCard,
      leftLabel: "边框宽度",
      leftValueField: borderWidthField,
      leftStepper: borderWidthStepper,
      leftRange: 0...8,
      rightLabel: "边框高度",
      rightValueField: borderHeightField,
      rightStepper: borderHeightStepper,
      rightRange: 0...8,
      y: 102
    )

    let behaviorCard = RimeFlowCardView(frame: NSRect(x: 0, y: 282, width: Self.leftColumnWidth, height: 210))
    content.addSubview(behaviorCard)

    let alphaTitle = makeSectionLabel("透明度")
    alphaTitle.frame = NSRect(x: 16, y: 19, width: 68, height: 18)
    behaviorCard.addSubview(alphaTitle)

    alphaSlider.frame = NSRect(x: 90, y: 17, width: 244, height: 22)
    alphaSlider.isContinuous = true
    alphaSlider.target = self
    alphaSlider.action = #selector(styleControlChanged)
    behaviorCard.addSubview(alphaSlider)

    alphaValueLabel.frame = NSRect(x: 340, y: 19, width: 52, height: 18)
    alphaValueLabel.font = NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .regular)
    alphaValueLabel.alignment = .right
    behaviorCard.addSubview(alphaValueLabel)

    let shadowTitle = makeSectionLabel("高亮阴影")
    shadowTitle.frame = NSRect(x: 16, y: 58, width: 68, height: 18)
    behaviorCard.addSubview(shadowTitle)
    addStepperControl(
      to: behaviorCard,
      label: nil,
      x: 90,
      y: 52,
      valueField: shadowSizeField,
      stepper: shadowSizeStepper,
      range: 0...12,
      pillWidth: 74
    )

    translucencyCheckbox.frame = NSRect(x: 16, y: 94, width: Self.leftColumnWidth - 32, height: 22)
    translucencyCheckbox.target = self
    translucencyCheckbox.action = #selector(styleControlChanged)
    behaviorCard.addSubview(translucencyCheckbox)

    memorizeSizeCheckbox.frame = NSRect(x: 16, y: 122, width: Self.leftColumnWidth - 32, height: 22)
    memorizeSizeCheckbox.target = self
    memorizeSizeCheckbox.action = #selector(styleControlChanged)
    behaviorCard.addSubview(memorizeSizeCheckbox)

    let notificationTitle = makeSectionLabel("状态提示")
    notificationTitle.frame = NSRect(x: 16, y: 165, width: 68, height: 18)
    behaviorCard.addSubview(notificationTitle)

    notificationControl.frame = NSRect(x: 90, y: 160, width: 224, height: 28)
    notificationControl.target = self
    notificationControl.action = #selector(styleControlChanged)
    behaviorCard.addSubview(notificationControl)

    let platformNote = NSTextField(
      wrappingLabelWithString: "双端对齐项：外观、皮肤、排列、候选数、编码位置、字体/字号、间距、圆角、边框宽度与阴影。\nmacOS 专属项：边框高度、透明度、毛玻璃、记忆尺寸与状态提示。"
    )
    platformNote.frame = NSRect(x: 6, y: 506, width: Self.leftColumnWidth - 12, height: 56)
    platformNote.font = NSFont.systemFont(ofSize: 10.5)
    platformNote.textColor = .secondaryLabelColor
    content.addSubview(platformNote)
  }

  private func addStepperControl(
    to view: NSView,
    label: String?,
    x: CGFloat,
    y: CGFloat,
    valueField: NSTextField,
    stepper: NSStepper,
    range: ClosedRange<Int>,
    pillWidth: CGFloat? = nil
  ) {
    let container: NSView
    var cursorX: CGFloat
    var baseY: CGFloat
    if let pillWidth {
      let pill = RimeFlowMicroPillView(frame: NSRect(x: x, y: y, width: pillWidth, height: 30))
      view.addSubview(pill)
      container = pill
      cursorX = 8
      baseY = 3
    } else {
      container = view
      cursorX = x
      baseY = y
    }
    if let label {
      let labelField = NSTextField(labelWithString: label)
      labelField.frame = NSRect(x: cursorX, y: baseY + 4, width: 28, height: 16)
      labelField.font = NSFont.systemFont(ofSize: 11)
      labelField.textColor = .secondaryLabelColor
      container.addSubview(labelField)
      cursorX += 29
    }
    valueField.frame = NSRect(x: cursorX, y: baseY + 4, width: 28, height: 16)
    valueField.font = NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .medium)
    valueField.alignment = .right
    container.addSubview(valueField)

    stepper.frame = NSRect(x: cursorX + 31, y: baseY, width: 19, height: 24)
    stepper.minValue = Double(range.lowerBound)
    stepper.maxValue = Double(range.upperBound)
    stepper.increment = 1
    stepper.valueWraps = false
    stepper.target = self
    stepper.action = #selector(styleControlChanged)
    container.addSubview(stepper)
  }

  private func addLabeledStepperRow(
    to view: NSView,
    leftLabel: String,
    leftValueField: NSTextField,
    leftStepper: NSStepper,
    leftRange: ClosedRange<Int>,
    rightLabel: String,
    rightValueField: NSTextField,
    rightStepper: NSStepper,
    rightRange: ClosedRange<Int>,
    y: CGFloat
  ) {
    let leftTitle = makeSectionLabel(leftLabel)
    leftTitle.frame = NSRect(x: 16, y: y + 6, width: 68, height: 18)
    view.addSubview(leftTitle)
    addStepperControl(
      to: view,
      label: nil,
      x: 90,
      y: y,
      valueField: leftValueField,
      stepper: leftStepper,
      range: leftRange,
      pillWidth: 74
    )

    let rightTitle = makeSectionLabel(rightLabel)
    rightTitle.frame = NSRect(x: 214, y: y + 6, width: 68, height: 18)
    view.addSubview(rightTitle)
    addStepperControl(
      to: view,
      label: nil,
      x: 288,
      y: y,
      valueField: rightValueField,
      stepper: rightStepper,
      range: rightRange,
      pillWidth: 74
    )
  }

  private func makeSectionLabel(_ text: String) -> NSTextField {
    let label = NSTextField(labelWithString: text)
    label.font = NSFont.systemFont(ofSize: 12, weight: .semibold)
    return label
  }

  private func refresh() {
    isRefreshing = true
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

    if let appearanceIndex = RimeFlowAppearanceMode.allCases.firstIndex(of: draftAppearance) {
      appearanceControl.selectedSegment = appearanceIndex
    }
    if let layoutIndex = RimeFlowCandidateLayout.allCases.firstIndex(of: draftLayout) {
      layoutControl.selectedSegment = layoutIndex
    }
    pageSizePopUp.selectItem(at: max(0, min(6, draftPageSize - 3)))
    populateFontFacePopUp(selectedFont: draftStyle.fontFace)
    syncStyleControlsFromDraft()

    tableView.reloadData()
    if let selectedRecord,
       let row = catalog.themes.firstIndex(where: { $0.identifier == selectedRecord.identifier }) {
      tableView.selectRowIndexes(IndexSet(integer: row), byExtendingSelection: false)
      tableView.scrollRowToVisible(row)
    } else {
      tableView.deselectAll(nil)
    }

    previewView.config = config
    updatePreviewAndDraftStatus()

    if catalog.issues.isEmpty {
      issueLabel.stringValue = ""
    } else {
      let summary = catalog.issues.prefix(2).map { issue in
        "\(issue.fileName)：\(issue.message)"
      }.joined(separator: "；")
      issueLabel.stringValue = catalog.issues.count > 2
        ? "仍有 \(catalog.issues.count) 个主题文件不可用：\(summary)…"
        : "不可用的主题文件：\(summary)"
    }

    updateSelectionDependentControls()
    updateCellSelectionIndicators()
    tableView.sizeLastColumnToFit()
    isRefreshing = false
  }

  private var hasThemeDraftChange: Bool {
    guard let selectedRecord else {
      return false
    }
    return selectedRecord.identifier != savedThemeID
  }

  private var hasDraftChanges: Bool {
    draftAppearance != savedAppearance
      || draftLayout != savedLayout
      || draftPageSize != savedPageSize
      || draftStyle != savedStyle
      || hasThemeDraftChange
  }

  private func populateFontFacePopUp(selectedFont: String) {
    fontFacePopUp.removeAllItems()
    var matched = false
    for item in RimeFlowStylePreferences.commonFonts {
      fontFacePopUp.addItem(withTitle: item.title)
      fontFacePopUp.lastItem?.representedObject = item.value
      if item.value == selectedFont {
        fontFacePopUp.select(fontFacePopUp.lastItem)
        matched = true
      }
    }
    if !matched {
      fontFacePopUp.addItem(withTitle: "自定义：\(selectedFont)")
      fontFacePopUp.lastItem?.representedObject = selectedFont
      fontFacePopUp.select(fontFacePopUp.lastItem)
    }
  }

  private func syncStyleControlsFromDraft() {
    inlinePreeditControl.selectedSegment = draftStyle.inlinePreedit ? 0 : 1
    fontPointStepper.integerValue = draftStyle.fontPoint
    fontPointField.stringValue = "\(draftStyle.fontPoint)"
    labelFontPointStepper.integerValue = draftStyle.labelFontPoint
    labelFontPointField.stringValue = "\(draftStyle.labelFontPoint)"
    commentFontPointStepper.integerValue = draftStyle.commentFontPoint
    commentFontPointField.stringValue = "\(draftStyle.commentFontPoint)"
    populateFontFacePopUp(selectedFont: draftStyle.fontFace)
    showPagingCheckbox.state = draftStyle.showPaging ? .on : .off
    inlineCandidateCheckbox.state = draftStyle.inlineCandidate ? .on : .off

    if let presetIndex = RimeFlowStylePreferences.formatPresets.firstIndex(where: { $0.value == draftStyle.candidateFormat }) {
      formatPresetControl.selectedSegment = presetIndex
    } else {
      formatPresetControl.selectedSegment = 3
    }
    candidateFormatField.stringValue = draftStyle.candidateFormat
    lineSpacingStepper.integerValue = draftStyle.lineSpacing
    lineSpacingField.stringValue = "\(draftStyle.lineSpacing)"
    preeditSpacingStepper.integerValue = draftStyle.preeditSpacing
    preeditSpacingField.stringValue = "\(draftStyle.preeditSpacing)"
    cornerRadiusStepper.integerValue = draftStyle.cornerRadius
    cornerRadiusField.stringValue = "\(draftStyle.cornerRadius)"
    hilitedCornerRadiusStepper.integerValue = draftStyle.hilitedCornerRadius
    hilitedCornerRadiusField.stringValue = "\(draftStyle.hilitedCornerRadius)"
    borderWidthStepper.integerValue = draftStyle.borderWidth
    borderWidthField.stringValue = "\(draftStyle.borderWidth)"
    borderHeightStepper.integerValue = draftStyle.borderHeight
    borderHeightField.stringValue = "\(draftStyle.borderHeight)"
    alphaSlider.doubleValue = Double(draftStyle.alphaPercent)
    alphaValueLabel.stringValue = "\(draftStyle.alphaPercent)%"
    shadowSizeStepper.integerValue = draftStyle.shadowSize
    shadowSizeField.stringValue = "\(draftStyle.shadowSize)"
    translucencyCheckbox.state = draftStyle.translucency ? .on : .off
    memorizeSizeCheckbox.state = draftStyle.memorizeSize ? .on : .off
    if let index = RimeFlowNotificationMode.allCases.firstIndex(of: draftStyle.notificationMode) {
      notificationControl.selectedSegment = index
    }
  }

  private func readStyleDraftFromControls() {
    draftStyle.inlinePreedit = inlinePreeditControl.selectedSegment == 0
    draftStyle.fontPoint = fontPointStepper.integerValue
    draftStyle.labelFontPoint = labelFontPointStepper.integerValue
    draftStyle.commentFontPoint = commentFontPointStepper.integerValue
    if let fontFace = fontFacePopUp.selectedItem?.representedObject as? String {
      draftStyle.fontFace = fontFace
    }
    draftStyle.showPaging = showPagingCheckbox.state == .on
    draftStyle.inlineCandidate = inlineCandidateCheckbox.state == .on
    let customFormat = candidateFormatField.stringValue
    if !customFormat.isEmpty {
      draftStyle.candidateFormat = customFormat
    }
    draftStyle.lineSpacing = lineSpacingStepper.integerValue
    draftStyle.preeditSpacing = preeditSpacingStepper.integerValue
    draftStyle.cornerRadius = cornerRadiusStepper.integerValue
    draftStyle.hilitedCornerRadius = hilitedCornerRadiusStepper.integerValue
    draftStyle.borderWidth = borderWidthStepper.integerValue
    draftStyle.borderHeight = borderHeightStepper.integerValue
    draftStyle.alphaPercent = Int(alphaSlider.doubleValue.rounded())
    draftStyle.shadowSize = shadowSizeStepper.integerValue
    draftStyle.translucency = translucencyCheckbox.state == .on
    draftStyle.memorizeSize = memorizeSizeCheckbox.state == .on
    let modes = RimeFlowNotificationMode.allCases
    if modes.indices.contains(notificationControl.selectedSegment) {
      draftStyle.notificationMode = modes[notificationControl.selectedSegment]
    }
    fontPointField.stringValue = "\(draftStyle.fontPoint)"
    labelFontPointField.stringValue = "\(draftStyle.labelFontPoint)"
    commentFontPointField.stringValue = "\(draftStyle.commentFontPoint)"
    lineSpacingField.stringValue = "\(draftStyle.lineSpacing)"
    preeditSpacingField.stringValue = "\(draftStyle.preeditSpacing)"
    cornerRadiusField.stringValue = "\(draftStyle.cornerRadius)"
    hilitedCornerRadiusField.stringValue = "\(draftStyle.hilitedCornerRadius)"
    borderWidthField.stringValue = "\(draftStyle.borderWidth)"
    borderHeightField.stringValue = "\(draftStyle.borderHeight)"
    alphaValueLabel.stringValue = "\(draftStyle.alphaPercent)%"
    shadowSizeField.stringValue = "\(draftStyle.shadowSize)"
    if let presetIndex = RimeFlowStylePreferences.formatPresets.firstIndex(where: { $0.value == draftStyle.candidateFormat }) {
      formatPresetControl.selectedSegment = presetIndex
    } else {
      formatPresetControl.selectedSegment = 3
    }
  }

  private func updatePreviewAndDraftStatus() {
    previewView.lightSchemeID = selectedRecord?.lightSchemeID
    previewView.darkSchemeID = selectedRecord?.darkSchemeID
    previewView.layout = draftLayout
    previewView.appearanceMode = draftAppearance
    previewView.pageSize = draftPageSize
    previewView.stylePreferences = draftStyle
    previewView.needsDisplay = true

    if let selectedRecord {
      previewCaptionLabel.stringValue = "\(selectedRecord.title) · \(draftLayout.title) · \(draftPageSize) 个候选"
    } else if previewView.config == nil {
      previewCaptionLabel.stringValue = "正在加载 Rime 配置…"
    } else {
      previewCaptionLabel.stringValue = "配置文件自定义皮肤 · \(draftLayout.title) · \(draftPageSize) 个候选"
    }

    let dirty = hasDraftChanges
    applyButton.isEnabled = dirty
    dirtyBadge.isHidden = !dirty
    if dirty {
      statusLabel.stringValue = "预览尚未应用；点击「应用」后写入配置并生效。"
    } else {
      statusLabel.stringValue = "当前预览与已生效配置一致。"
    }
  }

  private func updateSelectionDependentControls() {
    let hasSelection = selectedRecord != nil
    copyButton.isEnabled = hasSelection
    let canEdit = selectedRecord?.isUserTheme == true
    editButton.isEnabled = canEdit
    deleteButton.isEnabled = canEdit
  }

  private func updateCellSelectionIndicators() {
    let selectedRow = tableView.selectedRow
    for row in 0..<tableView.numberOfRows {
      if let cell = tableView.view(atColumn: 0, row: row, makeIfNecessary: false) as? RimeFlowThemeCellView {
        cell.isSelected = row == selectedRow
      }
    }
  }

  @objc private func appearanceChanged() {
    guard !isRefreshing, !isApplyingChange else {
      return
    }
    let modes = RimeFlowAppearanceMode.allCases
    let index = appearanceControl.selectedSegment
    guard modes.indices.contains(index) else {
      return
    }
    draftAppearance = modes[index]
    updatePreviewAndDraftStatus()
  }

  private func reloadTheme(
    reloadDefault: Bool,
    reloadSquirrel: Bool
  ) -> Bool {
    previewView.config = nil
    return RimeFlowThemeRuntime.shared.reloadAfterThemeChange(
      reloadDefault: reloadDefault,
      reloadSquirrel: reloadSquirrel
    )
  }

  @objc private func layoutChanged() {
    guard !isRefreshing, !isApplyingChange else {
      return
    }
    let layouts = RimeFlowCandidateLayout.allCases
    let index = layoutControl.selectedSegment
    guard layouts.indices.contains(index) else {
      return
    }
    draftLayout = layouts[index]
    updatePreviewAndDraftStatus()
  }

  @objc private func pageSizeChanged() {
    guard !isRefreshing, !isApplyingChange else {
      return
    }
    draftPageSize = pageSizePopUp.indexOfSelectedItem + 3
    updatePreviewAndDraftStatus()
  }

  @objc private func sectionChanged() {
    let showAdvanced = sectionControl.selectedSegment == 1
    basicControlsView.isHidden = showAdvanced
    advancedControlsView.isHidden = !showAdvanced
  }

  @objc private func formatPresetChanged() {
    guard !isRefreshing, !isApplyingChange else {
      return
    }
    let presets = RimeFlowStylePreferences.formatPresets
    let index = formatPresetControl.selectedSegment
    if presets.indices.contains(index) {
      candidateFormatField.stringValue = presets[index].value
      draftStyle.candidateFormat = presets[index].value
      updatePreviewAndDraftStatus()
    } else {
      panel.makeFirstResponder(candidateFormatField)
    }
  }

  @objc private func styleControlChanged() {
    guard !isRefreshing, !isApplyingChange else {
      return
    }
    readStyleDraftFromControls()
    updatePreviewAndDraftStatus()
  }

  @objc private func copyTheme() {
    guard let selectedRecord else {
      return
    }
    guard let title = promptForThemeTitle(
      message: "复制为新主题",
      detail: "会复制当前皮肤的全部字段到用户主题目录；内置主题本身保持不变。",
      defaultTitle: "\(selectedRecord.title) 副本"
    ) else {
      return
    }
    do {
      let store = RimeFlowThemeRuntime.shared.store
      let catalog = store.loadCatalog()
      guard let source = catalog.themes.first(where: {
        $0.identifier == selectedRecord.identifier
      }) else {
        throw RimeFlowThemeError.missingTheme(selectedRecord.title)
      }
      let created = try store.createTheme(copying: source, title: title)
      let updatedCatalog = store.loadCatalog()
      try store.selectTheme(created, in: updatedCatalog)
      self.selectedRecord = created
      guard reloadTheme(reloadDefault: false, reloadSquirrel: true) else {
        throw RimeFlowThemeError.unsupportedConfig("squirrel.yaml 重新部署失败")
      }
      statusLabel.stringValue = "已复制到主题目录；现在可以编辑。"
      refresh()
    } catch {
      rimeFlowPresentError(error, title: "复制主题失败")
      refresh()
    }
  }

  @objc private func editTheme() {
    guard let selectedRecord, selectedRecord.isUserTheme else {
      return
    }
    let catalog = RimeFlowThemeRuntime.shared.loadCatalog()
    guard let current = catalog.themes.first(where: {
      $0.identifier == selectedRecord.identifier
    }) else {
      rimeFlowPresentError(RimeFlowThemeError.missingTheme(selectedRecord.title), title: "编辑主题失败")
      refresh()
      return
    }
    let editor = RimeFlowThemeEditorController(
      theme: current,
      onSave: { [weak self] edits in
        let store = RimeFlowThemeRuntime.shared.store
        let latestCatalog = store.loadCatalog()
        guard let latest = latestCatalog.themes.first(where: {
          $0.fileURL?.standardizedFileURL == current.fileURL?.standardizedFileURL
        }) else {
          throw RimeFlowThemeError.missingTheme(current.title)
        }
        let saved = try store.saveUserTheme(latest, edits: edits)
        self?.selectedRecord = saved
        guard self?.reloadTheme(reloadDefault: false, reloadSquirrel: true) == true else {
          throw RimeFlowThemeError.unsupportedConfig("主题已保存，但重新部署失败，请检查用户 YAML")
        }
        self?.statusLabel.stringValue = "主题已保存：\(saved.title)。"
        self?.refresh()
      },
      onClose: { [weak self] in
        self?.editorController = nil
      }
    )
    editorController = editor
    editor.present()
  }

  @objc private func deleteTheme() {
    guard let selectedRecord, selectedRecord.isUserTheme else {
      return
    }
    let alert = NSAlert()
    alert.alertStyle = .warning
    alert.messageText = "删除用户主题“\(selectedRecord.title)”？"
    alert.informativeText = "只会删除用户主题目录中的这一个文件，不会修改任何内置主题。"
    alert.addButton(withTitle: "删除")
    alert.addButton(withTitle: "取消")
    guard alert.runModal() == .alertFirstButtonReturn else {
      return
    }
    do {
      let store = RimeFlowThemeRuntime.shared.store
      let catalog = store.loadCatalog()
      guard let target = catalog.themes.first(where: {
        $0.identifier == selectedRecord.identifier
      }) else {
        throw RimeFlowThemeError.missingTheme(selectedRecord.title)
      }
      let wasActive = activeRecord?.identifier == target.identifier
      try store.deleteUserTheme(target)
      let updatedCatalog = store.loadCatalog()
      if wasActive, let fallback = store.openBuiltInDefault(in: updatedCatalog) {
        try store.selectTheme(fallback, in: updatedCatalog)
        self.selectedRecord = fallback
      } else {
        try store.registerUserThemes(updatedCatalog.userThemes)
        self.selectedRecord = nil
      }
      guard reloadTheme(reloadDefault: false, reloadSquirrel: true) else {
        throw RimeFlowThemeError.unsupportedConfig("squirrel.yaml 重新部署失败")
      }
      statusLabel.stringValue = "已删除用户主题：\(target.title)。"
      refresh()
    } catch {
      rimeFlowPresentError(error, title: "删除主题失败")
      refresh()
    }
  }

  @objc private func resetDefaults() {
    guard !isApplyingChange else {
      return
    }
    guard let fallback = RimeFlowThemeRuntime.shared.store.openBuiltInDefault(in: catalog) else {
      rimeFlowPresentError(RimeFlowThemeError.missingTheme("默认内置主题"), title: "恢复默认失败")
      return
    }
    isRefreshing = true
    draftAppearance = .system
    draftLayout = .horizontal
    draftPageSize = 7
    draftStyle = .defaults
    selectedRecord = fallback
    if let appearanceIndex = RimeFlowAppearanceMode.allCases.firstIndex(of: draftAppearance) {
      appearanceControl.selectedSegment = appearanceIndex
    }
    if let layoutIndex = RimeFlowCandidateLayout.allCases.firstIndex(of: draftLayout) {
      layoutControl.selectedSegment = layoutIndex
    }
    pageSizePopUp.selectItem(at: max(0, min(6, draftPageSize - 3)))
    syncStyleControlsFromDraft()
    if let row = catalog.themes.firstIndex(where: { $0.identifier == fallback.identifier }) {
      tableView.selectRowIndexes(IndexSet(integer: row), byExtendingSelection: false)
      tableView.scrollRowToVisible(row)
    }
    updateSelectionDependentControls()
    updateCellSelectionIndicators()
    updatePreviewAndDraftStatus()
    isRefreshing = false
  }

  @objc private func cancelChanges() {
    editorController?.close()
    panel.close()
  }

  @objc private func applyChanges() {
    guard !isApplyingChange else {
      return
    }
    guard hasDraftChanges else {
      editorController?.close()
      panel.close()
      return
    }
    isApplyingChange = true
    defer { isApplyingChange = false }
    let store = RimeFlowThemeRuntime.shared.store
    do {
      let needsAppearanceSave = draftAppearance != savedAppearance
      let needsThemeSave = hasThemeDraftChange
      let needsLayoutSave = draftLayout != savedLayout
      let needsPageSizeSave = draftPageSize != savedPageSize
      let needsStyleSave = draftStyle != savedStyle
      let latestCatalog = store.loadCatalog()

      if needsAppearanceSave {
        try store.saveAppearanceMode(draftAppearance)
      }
      if needsThemeSave, let selectedRecord {
        guard let current = latestCatalog.themes.first(where: {
          $0.identifier == selectedRecord.identifier
        }) else {
          throw RimeFlowThemeError.missingTheme(selectedRecord.title)
        }
        try store.selectTheme(current, in: latestCatalog)
      }
      if needsLayoutSave {
        try store.saveCandidateLayout(draftLayout)
      }
      if needsStyleSave {
        _ = try store.saveStylePreferences(draftStyle, previous: savedStyle)
      }
      if needsPageSizeSave {
        try store.savePageSize(draftPageSize)
      }

      let needsSquirrelReload = needsThemeSave || needsLayoutSave || needsStyleSave
      let needsDefaultReload = needsPageSizeSave
      if needsSquirrelReload || needsDefaultReload {
        guard reloadTheme(
          reloadDefault: needsDefaultReload,
          reloadSquirrel: needsSquirrelReload
        ) else {
          throw RimeFlowThemeError.unsupportedConfig("外观配置重新部署失败")
        }
      } else if needsAppearanceSave {
        RimeFlowThemeRuntime.shared.applyApplicationAppearance()
        NSApp.squirrelAppDelegate.applyThemePresentation()
      }

      refresh()
      editorController?.close()
      panel.close()
    } catch {
      rimeFlowPresentError(error, title: "应用外观设置失败")
      previewView.config = NSApp.squirrelAppDelegate.config
      updatePreviewAndDraftStatus()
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

  func windowWillClose(_ notification: Notification) {
    editorController?.close()
    editorController = nil
  }
}

extension RimeFlowThemeWindowController: NSTableViewDataSource, NSTableViewDelegate, NSTextFieldDelegate {
  func controlTextDidChange(_ obj: Notification) {
    guard !isRefreshing, !isApplyingChange,
          obj.object as? NSTextField === candidateFormatField else {
      return
    }
    draftStyle.candidateFormat = candidateFormatField.stringValue
    if let presetIndex = RimeFlowStylePreferences.formatPresets.firstIndex(where: { $0.value == draftStyle.candidateFormat }) {
      formatPresetControl.selectedSegment = presetIndex
    } else {
      formatPresetControl.selectedSegment = 3
    }
    updatePreviewAndDraftStatus()
  }
  func numberOfRows(in tableView: NSTableView) -> Int {
    catalog.themes.count
  }

  func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
    guard catalog.themes.indices.contains(row) else {
      return nil
    }
    let cell = RimeFlowThemeCellView(frame: .zero)
    cell.configure(theme: catalog.themes[row])
    cell.isSelected = row == tableView.selectedRow
    return cell
  }

  func tableViewSelectionDidChange(_ notification: Notification) {
    guard !isRefreshing, !isApplyingChange else {
      return
    }
    let row = tableView.selectedRow
    guard catalog.themes.indices.contains(row) else {
      selectedRecord = nil
      updateSelectionDependentControls()
      updatePreviewAndDraftStatus()
      return
    }
    let record = catalog.themes[row]
    selectedRecord = record
    updateSelectionDependentControls()
    updateCellSelectionIndicators()
    updatePreviewAndDraftStatus()
  }
}

private final class RimeFlowThemeContentView: NSView {
  override var isFlipped: Bool {
    true
  }
}

private final class RimeFlowThemeCellView: NSTableCellView {
  var isSelected = false {
    didSet {
      needsDisplay = true
    }
  }

  private let swatchView = RimeFlowThemeSwatchView(frame: .zero)
  private let titleLabel = NSTextField(labelWithString: "")
  private let detailLabel = NSTextField(labelWithString: "")
  private let badgeView = RimeFlowBadgeView(title: "内置", tint: .secondaryLabelColor)

  override init(frame frameRect: NSRect) {
    super.init(frame: frameRect)
    addSubview(swatchView)
    titleLabel.font = NSFont.systemFont(ofSize: 13, weight: .semibold)
    titleLabel.textColor = .labelColor
    titleLabel.lineBreakMode = .byTruncatingTail
    addSubview(titleLabel)
    detailLabel.font = NSFont.systemFont(ofSize: 11)
    detailLabel.textColor = .secondaryLabelColor
    detailLabel.lineBreakMode = .byTruncatingTail
    addSubview(detailLabel)
    addSubview(badgeView)
  }

  required init?(coder: NSCoder) {
    fatalError("init(coder:) has not been implemented")
  }

  override var isFlipped: Bool {
    true
  }

  func configure(theme: RimeFlowThemeRecord) {
    swatchView.lightPalette = theme.lightPalette
    swatchView.darkPalette = theme.darkPalette
    titleLabel.stringValue = theme.title
    detailLabel.stringValue = theme.detail
    if theme.isBuiltIn {
      badgeView.configure(title: "内置", tint: .secondaryLabelColor)
    } else {
      badgeView.configure(title: "我的", tint: .controlAccentColor)
    }
    toolTip = theme.isBuiltIn
      ? "内置皮肤不会写入用户目录，也不能删除或修改。"
      : theme.fileURL?.path
    needsLayout = true
  }

  override func layout() {
    super.layout()
    let height = bounds.height
    swatchView.frame = NSRect(x: 10, y: (height - 32) / 2, width: 50, height: 32)
    let badgeWidth: CGFloat = 46
    let badgeX = max(210, bounds.width - badgeWidth - 12)
    badgeView.frame = NSRect(x: badgeX, y: 12, width: badgeWidth, height: 19)
    let titleX: CGFloat = 72
    let textWidth = max(80, badgeX - titleX - 8)
    titleLabel.frame = NSRect(x: titleX, y: 10, width: textWidth, height: 18)
    detailLabel.frame = NSRect(x: titleX, y: 30, width: textWidth, height: 16)
  }

  override func draw(_ dirtyRect: NSRect) {
    guard isSelected else {
      return
    }
    let rect = bounds.insetBy(dx: 2, dy: 1)
    let path = NSBezierPath(roundedRect: rect, xRadius: 10, yRadius: 10)
    NSColor.controlAccentColor.withAlphaComponent(0.13).setFill()
    path.fill()
    NSColor.controlAccentColor.withAlphaComponent(0.32).setStroke()
    path.lineWidth = 1
    path.stroke()
  }
}

private final class RimeFlowThemeSwatchView: NSView {
  var lightPalette = RimeFlowThemePalette(
    name: "",
    backgroundHex: "0xFFFFFFFF",
    accentHex: "0xFF808080",
    borderHex: nil
  )
  var darkPalette = RimeFlowThemePalette(
    name: "",
    backgroundHex: "0xFF202020",
    accentHex: "0xFF808080",
    borderHex: nil
  )

  override var isFlipped: Bool {
    true
  }

  override func draw(_ dirtyRect: NSRect) {
    let gap: CGFloat = 4
    let width = (bounds.width - gap) / 2
    let leftRect = NSRect(x: 0, y: 0, width: width, height: bounds.height)
    let rightRect = NSRect(x: width + gap, y: 0, width: width, height: bounds.height)
    drawMiniPanel(rect: leftRect, palette: lightPalette)
    drawMiniPanel(rect: rightRect, palette: darkPalette)
  }

  private func drawMiniPanel(rect: NSRect, palette: RimeFlowThemePalette) {
    let panel = NSBezierPath(roundedRect: rect, xRadius: 6, yRadius: 6)
    palette.background.setFill()
    panel.fill()
    if let borderHex = palette.borderHex,
       let border = RimeFlowColor.color(borderHex) {
      border.setStroke()
      panel.lineWidth = 0.75
      panel.stroke()
    } else {
      NSColor.labelColor.withAlphaComponent(0.18).setStroke()
      panel.lineWidth = 0.75
      panel.stroke()
    }

    palette.accent.setFill()
    let accentRect = NSRect(
      x: rect.minX + 4,
      y: rect.minY + 5,
      width: rect.width * 0.58,
      height: 6
    )
    NSBezierPath(roundedRect: accentRect, xRadius: 2, yRadius: 2).fill()

    contrastColor(for: palette.background).setFill()
    let firstLine = NSRect(x: rect.minX + 4, y: rect.minY + 16, width: rect.width - 8, height: 2)
    let secondLine = NSRect(x: rect.minX + 4, y: rect.minY + 22, width: rect.width * 0.68, height: 2)
    NSBezierPath(roundedRect: firstLine, xRadius: 1, yRadius: 1).fill()
    NSBezierPath(roundedRect: secondLine, xRadius: 1, yRadius: 1).fill()
  }

  private func contrastColor(for color: NSColor) -> NSColor {
    guard let converted = color.usingColorSpace(.sRGB) else {
      return NSColor.labelColor.withAlphaComponent(0.3)
    }
    let luminance = 0.2126 * converted.redComponent
      + 0.7152 * converted.greenComponent
      + 0.0722 * converted.blueComponent
    return luminance > 0.55
      ? NSColor.black.withAlphaComponent(0.32)
      : NSColor.white.withAlphaComponent(0.36)
  }
}

private final class RimeFlowThemePreviewView: NSView {
  private static let sampleCandidates = [
    "时间", "事件", "实践", "世界", "试件", "世间", "视界", "视线", "失眠",
  ]
  private static let sampleComments = [
    "shi'jian", "shi", "", "", "", "", "", "", "",
  ]

  var config: SquirrelConfig?
  var lightSchemeID: String?
  var darkSchemeID: String?
  var layout: RimeFlowCandidateLayout = .horizontal
  var appearanceMode: RimeFlowAppearanceMode = .system
  var pageSize = 7
  var stylePreferences = RimeFlowStylePreferences.defaults

  override var isFlipped: Bool {
    true
  }

  override func draw(_ dirtyRect: NSRect) {
    let isDark = appearanceMode.previewIsDark
    let surfaceRect = bounds.insetBy(dx: 1, dy: 1)
    let surfacePath = NSBezierPath(roundedRect: surfaceRect, xRadius: 14, yRadius: 14)
    let gradient = isDark
      ? NSGradient(starting: NSColor(srgbRed: 0.13, green: 0.145, blue: 0.175, alpha: 1),
                   ending: NSColor(srgbRed: 0.095, green: 0.10, blue: 0.118, alpha: 1))
      : NSGradient(starting: NSColor(srgbRed: 0.945, green: 0.955, blue: 0.975, alpha: 1),
                   ending: NSColor(srgbRed: 0.895, green: 0.908, blue: 0.932, alpha: 1))
    gradient?.draw(in: surfacePath, angle: -90)
    NSColor.labelColor.withAlphaComponent(isDark ? 0.14 : 0.08).setStroke()
    surfacePath.lineWidth = 1
    surfacePath.stroke()

    guard let config else {
      let attributes: [NSAttributedString.Key: Any] = [
        .font: NSFont.systemFont(ofSize: 13),
        .foregroundColor: isDark ? NSColor.white.withAlphaComponent(0.55) : NSColor.black.withAlphaComponent(0.45),
      ]
      let message = NSAttributedString(string: "正在加载 Rime 配置…", attributes: attributes)
      let size = message.size()
      message.draw(at: NSPoint(x: surfaceRect.midX - size.width / 2, y: surfaceRect.midY - size.height / 2))
      return
    }

    let theme = SquirrelTheme()
    let scheme = isDark ? darkSchemeID : lightSchemeID
    let schemeOverride = scheme.flatMap { candidate -> String? in
      config.has(section: "preset_color_schemes/\(candidate)") ? candidate : nil
    }
    let overrides = SquirrelTheme.PreviewOverrides(
      inlinePreedit: stylePreferences.inlinePreedit,
      inlineCandidate: stylePreferences.inlineCandidate,
      showPaging: stylePreferences.showPaging,
      translucency: stylePreferences.translucency,
      memorizeSize: stylePreferences.memorizeSize,
      candidateFormat: stylePreferences.candidateFormat,
      fontFace: stylePreferences.fontFace,
      fontPoint: CGFloat(stylePreferences.fontPoint),
      labelFontPoint: CGFloat(stylePreferences.labelFontPoint),
      commentFontPoint: CGFloat(stylePreferences.commentFontPoint),
      cornerRadius: CGFloat(stylePreferences.cornerRadius),
      hilitedCornerRadius: CGFloat(stylePreferences.hilitedCornerRadius),
      borderWidth: CGFloat(stylePreferences.borderWidth),
      borderHeight: CGFloat(stylePreferences.borderHeight),
      lineSpacing: CGFloat(stylePreferences.lineSpacing),
      preeditSpacing: CGFloat(stylePreferences.preeditSpacing),
      alpha: CGFloat(stylePreferences.alphaPercent) / 100.0,
      shadowSize: CGFloat(stylePreferences.shadowSize)
    )
    theme.load(
      config: config,
      dark: isDark,
      schemeOverride: schemeOverride,
      linearOverride: layout.isHorizontal,
      previewOverrides: overrides
    )
    guard theme.available else {
      return
    }

    drawInputSample(in: surfaceRect, theme: theme, isDark: isDark)
    drawCandidateBar(in: surfaceRect, theme: theme, isDark: isDark)
  }

  private func drawInputSample(in surfaceRect: NSRect, theme: SquirrelTheme, isDark: Bool) {
    let textColor = isDark
      ? NSColor(srgbRed: 0.9, green: 0.91, blue: 0.93, alpha: 1)
      : NSColor(srgbRed: 0.2, green: 0.21, blue: 0.23, alpha: 1)
    let font = theme.font.withSize(min(theme.font.pointSize, 15))
    let accent = theme.highlightedBackColor ?? .controlAccentColor

    let prefix = NSAttributedString(
      string: "我们约好 ",
      attributes: [.font: font, .foregroundColor: textColor]
    )
    let line = NSMutableAttributedString(attributedString: prefix)
    if theme.inlinePreedit {
      let inlineText = theme.inlineCandidate ? "时间" : "shijian"
      let preedit = NSAttributedString(
        string: inlineText,
        attributes: [
          .font: font,
          .foregroundColor: textColor,
          .underlineStyle: NSUnderlineStyle.single.rawValue,
          .underlineColor: accent.withAlphaComponent(0.8),
        ]
      )
      line.append(preedit)
    } else {
      let caret = NSAttributedString(
        string: "|",
        attributes: [.font: font, .foregroundColor: accent]
      )
      line.append(caret)
    }
    line.draw(at: NSPoint(x: surfaceRect.minX + 26, y: surfaceRect.minY + 34))
  }

  private func formatCandidate(
    label: String,
    candidate: String,
    comment: String,
    highlighted: Bool,
    theme: SquirrelTheme
  ) -> NSAttributedString {
    let template = theme.candidateFormat
    let result = NSMutableAttributedString()
    let labelAttrs = highlighted ? theme.labelHighlightedAttrs : theme.labelAttrs
    let candidateAttrs = highlighted ? theme.highlightedAttrs : theme.attrs
    let commentAttrs = highlighted ? theme.commentHighlightedAttrs : theme.commentAttrs
    var cursor = template.startIndex
    let tokens: [(token: String, value: String, attrs: [NSAttributedString.Key: Any])] = [
      ("[label]", label, labelAttrs),
      ("[candidate]", candidate, candidateAttrs),
      ("[comment]", comment, commentAttrs),
    ]
    while cursor < template.endIndex {
      var nextMatch: (range: Range<String.Index>, token: (token: String, value: String, attrs: [NSAttributedString.Key: Any]))?
      for entry in tokens {
        if let found = template.range(of: entry.token, range: cursor..<template.endIndex) {
          if nextMatch == nil || found.lowerBound < nextMatch!.range.lowerBound {
            nextMatch = (found, entry)
          }
        }
      }
      guard let match = nextMatch else {
        let tail = String(template[cursor...])
        result.append(NSAttributedString(string: tail, attributes: candidateAttrs))
        break
      }
      if match.range.lowerBound > cursor {
        let literal = String(template[cursor..<match.range.lowerBound])
        result.append(NSAttributedString(string: literal, attributes: labelAttrs))
      }
      if !match.token.value.isEmpty {
        result.append(NSAttributedString(string: match.token.value, attributes: match.token.attrs))
      }
      cursor = match.range.upperBound
    }
    return result
  }

  private func drawCandidateBar(in surfaceRect: NSRect, theme: SquirrelTheme, isDark: Bool) {
    let visibleCount = min(Self.sampleCandidates.count, max(1, pageSize))
    let items = Self.sampleCandidates.prefix(visibleCount).enumerated().map { index, word in
      let comment = Self.sampleComments.indices.contains(index) ? Self.sampleComments[index] : ""
      return formatCandidate(
        label: "\(index + 1)",
        candidate: word,
        comment: comment,
        highlighted: index == 0,
        theme: theme
      )
    }

    let itemWidths = items.map { $0.size().width }
    let textHeight = ceil(max(
      theme.font.ascender - theme.font.descender,
      max(
        theme.labelFont.ascender - theme.labelFont.descender,
        theme.commentFont.ascender - theme.commentFont.descender
      )
    ))
    let itemHeight = textHeight + 8
    let preeditLine: NSAttributedString? = theme.inlinePreedit ? nil : {
      let str = NSMutableAttributedString(string: "shi jian", attributes: theme.preeditAttrs)
      str.append(NSAttributedString(string: " ‸", attributes: theme.preeditHighlightedAttrs))
      return str
    }()
    let preeditHeight = preeditLine.map { ceil($0.size().height) + max(4, theme.preeditLinespace) } ?? 0

    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current?.cgContext.setAlpha(theme.alpha)
    if theme.linear {
      drawLinearCandidateBar(
        in: surfaceRect,
        theme: theme,
        items: items,
        itemWidths: itemWidths,
        textHeight: textHeight,
        itemHeight: itemHeight,
        preeditLine: preeditLine,
        preeditHeight: preeditHeight
      )
    } else {
      drawVerticalCandidateBar(
        in: surfaceRect,
        theme: theme,
        items: items,
        itemWidths: itemWidths,
        textHeight: textHeight,
        itemHeight: itemHeight,
        preeditLine: preeditLine,
        preeditHeight: preeditHeight
      )
    }
    NSGraphicsContext.restoreGraphicsState()
  }

  private func drawLinearCandidateBar(
    in surfaceRect: NSRect,
    theme: SquirrelTheme,
    items: [NSAttributedString],
    itemWidths: [CGFloat],
    textHeight: CGFloat,
    itemHeight: CGFloat,
    preeditLine: NSAttributedString?,
    preeditHeight: CGFloat
  ) {
    let totalItemWidth = itemWidths.reduce(0, +)
    let count = max(items.count, 1)
    let pagingWidth: CGFloat = theme.showPaging ? 26 : 0
    let extraX = max(0, min(8, theme.borderWidth - 1))
    let extraY = max(0, min(8, theme.borderHeight - 1))
    let available = surfaceRect.width - 36 - pagingWidth - extraX * 2
    let itemGap = max(4, min(12, (available - totalItemWidth) / CGFloat(max(count - 1, 1))))
    let paddingX: CGFloat = (itemGap < 7 ? 9 : 13) + extraX
    let paddingY: CGFloat = 9 + extraY
    let contentWidth = max(
      totalItemWidth + itemGap * CGFloat(max(count - 1, 0)) + pagingWidth,
      preeditLine?.size().width ?? 0
    )
    let panelWidth = min(surfaceRect.width - 16, contentWidth + paddingX * 2)
    let panelHeight = preeditHeight + itemHeight + paddingY * 2
    let panelRect = NSRect(
      x: surfaceRect.midX - panelWidth / 2,
      y: surfaceRect.minY + 78,
      width: panelWidth,
      height: panelHeight
    )
    drawPanel(rect: panelRect, theme: theme)

    let contentStartX = panelRect.minX + paddingX
    if let preeditLine {
      preeditLine.draw(at: NSPoint(x: contentStartX, y: panelRect.minY + paddingY))
    }
    let itemY = panelRect.minY + paddingY + preeditHeight
    let textY = itemY + (itemHeight - textHeight) / 2
    var itemX = contentStartX

    for index in items.indices {
      if itemX + itemWidths[index] > panelRect.maxX - paddingX - pagingWidth + 4, index > 0 {
        break
      }
      if index == 0, let backgroundColor = theme.highlightedBackColor {
        let highlightRect = NSRect(
          x: itemX - 4,
          y: itemY + 1,
          width: itemWidths[index] + 8,
          height: itemHeight - 2
        )
        drawHighlight(rect: highlightRect, color: backgroundColor, theme: theme)
      }
      items[index].draw(at: NSPoint(x: itemX, y: textY))
      itemX += itemWidths[index] + itemGap
    }
    if theme.showPaging {
      let paging = NSAttributedString(string: "‹ ›", attributes: theme.labelAttrs)
      let size = paging.size()
      paging.draw(at: NSPoint(
        x: panelRect.maxX - paddingX - size.width,
        y: itemY + (itemHeight - size.height) / 2
      ))
    }
  }

  private func drawVerticalCandidateBar(
    in surfaceRect: NSRect,
    theme: SquirrelTheme,
    items: [NSAttributedString],
    itemWidths: [CGFloat],
    textHeight: CGFloat,
    itemHeight: CGFloat,
    preeditLine: NSAttributedString?,
    preeditHeight: CGFloat
  ) {
    let rowGap: CGFloat = max(0, theme.linespace)
    let extraX = max(0, min(8, theme.borderWidth - 1))
    let extraY = max(0, min(8, theme.borderHeight - 1))
    let paddingX: CGFloat = 14 + extraX
    let paddingY: CGFloat = 10 + extraY
    let pagingHeight: CGFloat = theme.showPaging ? 18 : 0
    let contentWidth = max(itemWidths.max() ?? 0, preeditLine?.size().width ?? 0)
    let panelWidth = min(surfaceRect.width - 28, max(contentWidth + paddingX * 2, 160))
    let naturalHeight = preeditHeight
      + itemHeight * CGFloat(items.count)
      + rowGap * CGFloat(max(items.count - 1, 0))
      + paddingY * 2
      + pagingHeight
    let panelHeight = min(surfaceRect.height - 96, naturalHeight)
    let panelRect = NSRect(
      x: surfaceRect.midX - panelWidth / 2,
      y: surfaceRect.minY + 78,
      width: panelWidth,
      height: panelHeight
    )
    drawPanel(rect: panelRect, theme: theme)

    let textX = panelRect.minX + paddingX
    if let preeditLine {
      preeditLine.draw(at: NSPoint(x: textX, y: panelRect.minY + paddingY))
    }
    var rowY = panelRect.minY + paddingY + preeditHeight
    let maxRowBottom = panelRect.maxY - paddingY - pagingHeight
    for index in items.indices {
      if rowY + itemHeight > maxRowBottom + 1, index > 0 {
        break
      }
      let rowRect = NSRect(
        x: panelRect.minX + 4,
        y: rowY,
        width: panelRect.width - 8,
        height: itemHeight
      )
      if index == 0, let backgroundColor = theme.highlightedBackColor {
        drawHighlight(rect: rowRect, color: backgroundColor, theme: theme)
      }
      let textY = rowY + (itemHeight - textHeight) / 2
      items[index].draw(at: NSPoint(x: textX, y: textY))
      rowY += itemHeight + rowGap
    }
    if theme.showPaging {
      let paging = NSAttributedString(string: "▲  ▼", attributes: theme.labelAttrs)
      let size = paging.size()
      paging.draw(at: NSPoint(
        x: panelRect.midX - size.width / 2,
        y: panelRect.maxY - paddingY - size.height + 2
      ))
    }
  }

  private func drawHighlight(rect: NSRect, color: NSColor, theme: SquirrelTheme) {
    NSGraphicsContext.saveGraphicsState()
    if theme.shadowSize > 0 {
      let shadow = NSShadow()
      shadow.shadowColor = NSColor.black.withAlphaComponent(0.28)
      shadow.shadowBlurRadius = theme.shadowSize
      shadow.shadowOffset = NSSize(width: 0, height: -theme.shadowSize / 3)
      shadow.set()
    }
    color.setFill()
    let radius = min(theme.hilitedCornerRadius, rect.height / 2)
    NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius).fill()
    NSGraphicsContext.restoreGraphicsState()
  }

  private func drawPanel(rect: NSRect, theme: SquirrelTheme) {
    let panel = NSBezierPath(roundedRect: rect, xRadius: theme.cornerRadius, yRadius: theme.cornerRadius)
    theme.backgroundColor.setFill()
    panel.fill()
    if let borderColor = theme.borderColor, theme.borderLineWidth > 0 {
      borderColor.setStroke()
      panel.lineWidth = min(3, max(1, theme.borderLineWidth * 0.5))
      panel.stroke()
    }
  }

  override func viewDidChangeEffectiveAppearance() {
    super.viewDidChangeEffectiveAppearance()
    needsDisplay = true
  }
}

private extension RimeFlowCandidateLayout {
  var isHorizontal: Bool {
    self == .horizontal
  }
}

private final class RimeFlowThemeEditorController: NSObject, NSWindowDelegate {
  private let panel: NSPanel
  private let theme: RimeFlowThemeRecord
  private var onSave: ((RimeFlowThemeEdits) throws -> Void)?
  private var onClose: (() -> Void)?
  private let titleField = NSTextField(frame: .zero)
  private let lightFields = RimeFlowThemeSchemeFields(isDark: false)
  private let darkFields = RimeFlowThemeSchemeFields(isDark: true)

  init(
    theme: RimeFlowThemeRecord,
    onSave: @escaping (RimeFlowThemeEdits) throws -> Void,
    onClose: @escaping () -> Void
  ) {
    self.theme = theme
    self.onSave = onSave
    self.onClose = onClose
    let panel = NSPanel(
      contentRect: NSRect(x: 0, y: 0, width: 896, height: 642),
      styleMask: [.titled, .closable],
      backing: .buffered,
      defer: false
    )
    panel.title = "编辑我的主题"
    panel.isReleasedWhenClosed = false
    panel.backgroundColor = .windowBackgroundColor
    panel.setFrameAutosaveName("RimeFlowThemeEditorWindow")
    self.panel = panel
    super.init()
    panel.delegate = self
    setupContent()
  }

  private var hasPositionedPanel = false

  func present() {
    titleField.stringValue = theme.title
    lightFields.configure(scheme: theme.light)
    darkFields.configure(scheme: theme.dark)
    rimeFlowPositionPanelIfNeeded(
      panel,
      autosaveName: "RimeFlowThemeEditorWindow",
      hasPositioned: &hasPositionedPanel
    )
    panel.makeKeyAndOrderFront(nil)
    panel.makeFirstResponder(titleField)
  }

  func close() {
    panel.close()
  }

  func windowWillClose(_ notification: Notification) {
    onSave = nil
    let callback = onClose
    onClose = nil
    callback?()
  }

  private func setupContent() {
    let content = RimeFlowThemeContentView(
      frame: NSRect(x: 0, y: 0, width: 896, height: 642)
    )
    panel.contentView = content

    let icon = RimeFlowHeaderIconView(symbolName: "eyedropper.halffull", tint: .controlAccentColor)
    icon.frame = NSRect(x: 24, y: 18, width: 38, height: 38)
    content.addSubview(icon)

    let heading = NSTextField(labelWithString: "编辑我的主题")
    heading.frame = NSRect(x: 74, y: 16, width: 220, height: 22)
    heading.font = NSFont.systemFont(ofSize: 16.5, weight: .semibold)
    content.addSubview(heading)

    let fileLabel = NSTextField(labelWithString: "仅写入用户文件：\(theme.fileDisplayName)")
    fileLabel.frame = NSRect(x: 74, y: 39, width: 420, height: 18)
    fileLabel.font = NSFont.monospacedSystemFont(ofSize: 10.5, weight: .regular)
    fileLabel.textColor = .secondaryLabelColor
    fileLabel.lineBreakMode = .byTruncatingMiddle
    content.addSubview(fileLabel)

    let nameLabel = NSTextField(labelWithString: "主题名称")
    nameLabel.frame = NSRect(x: 500, y: 27, width: 64, height: 18)
    nameLabel.font = NSFont.systemFont(ofSize: 12, weight: .semibold)
    nameLabel.alignment = .right
    content.addSubview(nameLabel)

    titleField.frame = NSRect(x: 572, y: 23, width: 300, height: 26)
    content.addSubview(titleField)

    let lightCard = RimeFlowCardView(frame: NSRect(x: 24, y: 74, width: 416, height: 486))
    content.addSubview(lightCard)
    let darkCard = RimeFlowCardView(frame: NSRect(x: 456, y: 74, width: 416, height: 486))
    content.addSubview(darkCard)

    lightFields.add(to: lightCard, title: "浅色配色", symbolName: "sun.max.fill", symbolTint: .systemOrange)
    darkFields.add(to: darkCard, title: "深色配色", symbolName: "moon.fill", symbolTint: .systemIndigo)

    let footerSeparator = NSBox(frame: NSRect(x: 24, y: 576, width: 848, height: 1))
    footerSeparator.boxType = .separator
    content.addSubview(footerSeparator)

    let tip = NSTextField(labelWithString: "点击色块快速选色，右侧按钮可展开系统取色轮与吸管；支持直接输入 #RRGGBB 色值。")
    tip.frame = NSRect(x: 24, y: 599, width: 620, height: 18)
    tip.font = NSFont.systemFont(ofSize: 11)
    tip.textColor = .secondaryLabelColor
    content.addSubview(tip)

    let cancelButton = NSButton(title: "取消", target: self, action: #selector(cancel))
    cancelButton.frame = NSRect(x: 682, y: 591, width: 88, height: 32)
    cancelButton.bezelStyle = .rounded
    cancelButton.keyEquivalent = "\u{1b}"
    content.addSubview(cancelButton)

    let saveButton = NSButton(title: "保存", target: self, action: #selector(save))
    saveButton.frame = NSRect(x: 780, y: 591, width: 92, height: 32)
    saveButton.bezelStyle = .rounded
    saveButton.keyEquivalent = "\r"
    content.addSubview(saveButton)
  }

  @objc private func save() {
    do {
      let edits = RimeFlowThemeEdits(
        title: titleField.stringValue,
        light: try lightFields.makeEdits(mode: "浅色"),
        dark: try darkFields.makeEdits(mode: "深色")
      )
      try edits.light.validate(mode: "light")
      try edits.dark.validate(mode: "dark")
      try onSave?(edits)
      panel.close()
    } catch {
      rimeFlowPresentError(error, title: "保存主题失败")
    }
  }

  @objc private func cancel() {
    panel.close()
  }
}

private final class RimeFlowThemeSchemeFields: NSObject, NSTextFieldDelegate {
  private let isDark: Bool
  private let previewView: RimeFlowMiniThemePreview
  private let backgroundRow = RimeFlowColorPickerRow(label: "背景色")
  private let highlightedBackgroundRow = RimeFlowColorPickerRow(label: "选中背景")
  private let candidateTextRow = RimeFlowColorPickerRow(label: "候选文字")
  private let highlightedCandidateTextRow = RimeFlowColorPickerRow(label: "选中文字")
  private let borderRow = RimeFlowColorPickerRow(label: "边框颜色")
  private let cornerRadiusField = NSTextField(frame: .zero)
  private let borderHeightField = NSTextField(frame: .zero)
  private let borderWidthField = NSTextField(frame: .zero)
  private let fontPointField = NSTextField(frame: .zero)

  init(isDark: Bool) {
    self.isDark = isDark
    self.previewView = RimeFlowMiniThemePreview(isDark: isDark)
    super.init()
    for row in [backgroundRow, highlightedBackgroundRow, candidateTextRow, highlightedCandidateTextRow, borderRow] {
      row.onChange = { [weak self] in
        self?.updatePreview()
      }
    }
  }

  func add(to card: NSView, title: String, symbolName: String, symbolTint: NSColor) {
    let headerSymbol = NSImageView(frame: NSRect(x: 16, y: 15, width: 18, height: 18))
    headerSymbol.image = NSImage(systemSymbolName: symbolName, accessibilityDescription: nil)
    headerSymbol.contentTintColor = symbolTint
    card.addSubview(headerSymbol)

    let headerLabel = NSTextField(labelWithString: title)
    headerLabel.frame = NSRect(x: 40, y: 15, width: 160, height: 20)
    headerLabel.font = NSFont.systemFont(ofSize: 13.5, weight: .semibold)
    card.addSubview(headerLabel)

    previewView.frame = NSRect(x: 16, y: 46, width: 384, height: 84)
    card.addSubview(previewView)

    let colorRows = [
      backgroundRow,
      highlightedBackgroundRow,
      candidateTextRow,
      highlightedCandidateTextRow,
      borderRow,
    ]
    for (index, row) in colorRows.enumerated() {
      row.frame = NSRect(x: 16, y: 146 + CGFloat(index) * 48, width: 384, height: 36)
      card.addSubview(row)
    }

    let divider = NSBox(frame: NSRect(x: 16, y: 396, width: 384, height: 1))
    divider.boxType = .separator
    card.addSubview(divider)

    let numericSpecs: [(String, NSTextField)] = [
      ("圆角", cornerRadiusField),
      ("边框高", borderHeightField),
      ("边框宽", borderWidthField),
      ("字号", fontPointField),
    ]
    for (index, item) in numericSpecs.enumerated() {
      let x = 16 + CGFloat(index) * 98
      let label = NSTextField(labelWithString: item.0)
      label.frame = NSRect(x: x, y: 412, width: 86, height: 16)
      label.font = NSFont.systemFont(ofSize: 11)
      label.textColor = .secondaryLabelColor
      card.addSubview(label)

      item.1.frame = NSRect(x: x, y: 432, width: 86, height: 26)
      item.1.font = NSFont.monospacedDigitSystemFont(ofSize: 12.5, weight: .regular)
      item.1.alignment = .center
      item.1.delegate = self
      card.addSubview(item.1)
    }
  }

  func controlTextDidChange(_ obj: Notification) {
    updatePreview()
  }

  func configure(scheme: RimeFlowThemeScheme) {
    backgroundRow.color = color(scheme, keys: ["back_color"], fallback: "0xFFFFFFFF")
    highlightedBackgroundRow.color = color(
      scheme,
      keys: ["hilited_candidate_back_color", "hilited_back_color"],
      fallback: "0xFF007AFF"
    )
    candidateTextRow.color = color(
      scheme,
      keys: ["candidate_text_color", "text_color"],
      fallback: "0xFF000000"
    )
    highlightedCandidateTextRow.color = color(
      scheme,
      keys: ["hilited_candidate_text_color", "candidate_text_color", "text_color"],
      fallback: "0xFFFFFFFF"
    )
    borderRow.color = color(scheme, keys: ["border_color"], fallback: "0xFFCCCCCC")
    cornerRadiusField.stringValue = String(scheme.integer("corner_radius", default: 13))
    borderHeightField.stringValue = String(scheme.integer("border_height", default: 1))
    borderWidthField.stringValue = String(scheme.integer("border_width", default: 1))
    fontPointField.stringValue = String(scheme.integer("font_point", default: 16))
    updatePreview()
  }

  private func updatePreview() {
    previewView.backgroundColor = backgroundRow.color
    previewView.highlightedBackgroundColor = highlightedBackgroundRow.color
    previewView.candidateTextColor = candidateTextRow.color
    previewView.highlightedCandidateTextColor = highlightedCandidateTextRow.color
    previewView.borderColor = borderRow.color
    previewView.cornerRadius = CGFloat(max(0, min(24, Int(cornerRadiusField.stringValue) ?? 13)))
    previewView.borderWidth = CGFloat(max(0, min(4, Int(borderWidthField.stringValue) ?? 1)))
    previewView.fontPoint = CGFloat(max(12, min(22, Int(fontPointField.stringValue) ?? 16)))
    previewView.needsDisplay = true
  }

  func makeEdits(mode: String) throws -> RimeFlowThemeSchemeEdits {
    guard let background = RimeFlowColor.hex(backgroundRow.color) else {
      throw RimeFlowThemeError.invalidColor("\(mode).背景色")
    }
    guard let highlightedBackground = RimeFlowColor.hex(highlightedBackgroundRow.color) else {
      throw RimeFlowThemeError.invalidColor("\(mode).选中背景")
    }
    guard let candidateText = RimeFlowColor.hex(candidateTextRow.color) else {
      throw RimeFlowThemeError.invalidColor("\(mode).候选文字")
    }
    guard let highlightedCandidateText = RimeFlowColor.hex(highlightedCandidateTextRow.color) else {
      throw RimeFlowThemeError.invalidColor("\(mode).选中文字")
    }
    guard let border = RimeFlowColor.hex(borderRow.color) else {
      throw RimeFlowThemeError.invalidColor("\(mode).边框颜色")
    }
    return RimeFlowThemeSchemeEdits(
      background: background,
      highlightedBackground: highlightedBackground,
      candidateText: candidateText,
      highlightedCandidateText: highlightedCandidateText,
      border: border,
      cornerRadius: try integer(from: cornerRadiusField, label: "\(mode).圆角半径"),
      borderHeight: try integer(from: borderHeightField, label: "\(mode).边框高度"),
      borderWidth: try integer(from: borderWidthField, label: "\(mode).边框宽度"),
      fontPoint: try integer(from: fontPointField, label: "\(mode).字号")
    )
  }

  private func color(
    _ scheme: RimeFlowThemeScheme,
    keys: [String],
    fallback: String
  ) -> NSColor {
    for key in keys {
      if let value = scheme.values[key], let color = RimeFlowColor.color(value) {
        return color
      }
    }
    return RimeFlowColor.color(fallback) ?? .black
  }

  private func integer(from field: NSTextField, label: String) throws -> Int {
    let raw = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
    guard let value = Int(raw) else {
      throw RimeFlowThemeError.invalidNumber(label)
    }
    return value
  }
}

private final class RimeFlowColorPickerRow: NSView, NSTextFieldDelegate {
  var onChange: (() -> Void)?
  private let labelField = NSTextField(labelWithString: "")
  private let colorWell = NSColorWell(frame: .zero)
  private let hexField = NSTextField(frame: .zero)
  private var isUpdating = false

  var color: NSColor {
    get { colorWell.color }
    set {
      isUpdating = true
      colorWell.color = newValue
      hexField.stringValue = Self.displayHex(from: newValue)
      isUpdating = false
    }
  }

  init(label: String) {
    super.init(frame: .zero)
    labelField.stringValue = label
    labelField.font = NSFont.systemFont(ofSize: 12, weight: .medium)
    labelField.textColor = .labelColor
    addSubview(labelField)

    if #available(macOS 13.0, *) {
      colorWell.colorWellStyle = .expanded
    }
    colorWell.target = self
    colorWell.action = #selector(wellChanged)
    addSubview(colorWell)

    hexField.font = NSFont.monospacedSystemFont(ofSize: 12, weight: .regular)
    hexField.placeholderString = "#RRGGBB"
    hexField.alignment = .center
    hexField.delegate = self
    addSubview(hexField)
  }

  required init?(coder: NSCoder) {
    fatalError("init(coder:) has not been implemented")
  }

  override var isFlipped: Bool {
    true
  }

  override func layout() {
    super.layout()
    labelField.frame = NSRect(x: 0, y: 9, width: 78, height: 18)
    colorWell.frame = NSRect(x: 84, y: 4, width: 176, height: 28)
    hexField.frame = NSRect(x: 270, y: 5, width: 112, height: 26)
  }

  @objc private func wellChanged() {
    guard !isUpdating else { return }
    isUpdating = true
    hexField.stringValue = Self.displayHex(from: colorWell.color)
    isUpdating = false
    onChange?()
  }

  func controlTextDidChange(_ obj: Notification) {
    guard !isUpdating, let parsed = Self.parseDisplayHex(hexField.stringValue) else {
      return
    }
    isUpdating = true
    colorWell.color = parsed
    isUpdating = false
    onChange?()
  }

  private static func displayHex(from color: NSColor) -> String {
    guard let rgb = color.usingColorSpace(.sRGB) else {
      return "#000000"
    }
    let r = Int((rgb.redComponent * 255).rounded())
    let g = Int((rgb.greenComponent * 255).rounded())
    let b = Int((rgb.blueComponent * 255).rounded())
    let a = Int((rgb.alphaComponent * 255).rounded())
    if a < 255 {
      return String(format: "#%02X%02X%02X%02X", r, g, b, a)
    }
    return String(format: "#%02X%02X%02X", r, g, b)
  }

  private static func parseDisplayHex(_ raw: String) -> NSColor? {
    var cleaned = raw.trimmingCharacters(in: .whitespacesAndNewlines)
    if cleaned.hasPrefix("#") {
      cleaned.removeFirst()
    }
    guard cleaned.count == 6 || cleaned.count == 8,
          let value = UInt32(cleaned, radix: 16) else {
      return nil
    }
    if cleaned.count == 6 {
      let r = CGFloat((value >> 16) & 0xFF) / 255.0
      let g = CGFloat((value >> 8) & 0xFF) / 255.0
      let b = CGFloat(value & 0xFF) / 255.0
      return NSColor(srgbRed: r, green: g, blue: b, alpha: 1.0)
    } else {
      let r = CGFloat((value >> 24) & 0xFF) / 255.0
      let g = CGFloat((value >> 16) & 0xFF) / 255.0
      let b = CGFloat((value >> 8) & 0xFF) / 255.0
      let a = CGFloat(value & 0xFF) / 255.0
      return NSColor(srgbRed: r, green: g, blue: b, alpha: a)
    }
  }
}

private final class RimeFlowMiniThemePreview: NSView {
  private let isDark: Bool
  var backgroundColor: NSColor = .white
  var highlightedBackgroundColor: NSColor = .controlAccentColor
  var candidateTextColor: NSColor = .labelColor
  var highlightedCandidateTextColor: NSColor = .white
  var borderColor: NSColor = .separatorColor
  var cornerRadius: CGFloat = 13
  var borderWidth: CGFloat = 1
  var fontPoint: CGFloat = 16

  init(isDark: Bool) {
    self.isDark = isDark
    super.init(frame: .zero)
  }

  required init?(coder: NSCoder) {
    fatalError("init(coder:) has not been implemented")
  }

  override var isFlipped: Bool {
    true
  }

  override func draw(_ dirtyRect: NSRect) {
    let stagePath = NSBezierPath(roundedRect: bounds, xRadius: 10, yRadius: 10)
    let backdrop = isDark
      ? NSColor(srgbRed: 0.11, green: 0.12, blue: 0.15, alpha: 1)
      : NSColor(srgbRed: 0.91, green: 0.93, blue: 0.96, alpha: 1)
    backdrop.setFill()
    stagePath.fill()

    let font = NSFont.systemFont(ofSize: fontPoint, weight: .medium)
    let labelFont = NSFont.systemFont(ofSize: max(10, fontPoint - 4), weight: .regular)
    let samples = [("1", "时间"), ("2", "事件"), ("3", "实践")]
    let widths = samples.map { pair -> CGFloat in
      let l = NSAttributedString(string: pair.0, attributes: [.font: labelFont]).size().width
      let c = NSAttributedString(string: pair.1, attributes: [.font: font]).size().width
      return l + 5 + c
    }
    let itemGap: CGFloat = 18
    let paddingX: CGFloat = 14
    let paddingY: CGFloat = 8
    let contentWidth = widths.reduce(0, +) + itemGap * CGFloat(samples.count - 1)
    let barHeight = ceil(font.ascender - font.descender) + 8 + paddingY * 2
    let barWidth = min(bounds.width - 24, contentWidth + paddingX * 2)
    let barRect = NSRect(
      x: (bounds.width - barWidth) / 2,
      y: (bounds.height - barHeight) / 2,
      width: barWidth,
      height: barHeight
    )
    let barPath = NSBezierPath(roundedRect: barRect, xRadius: min(cornerRadius, barHeight / 2), yRadius: min(cornerRadius, barHeight / 2))
    backgroundColor.setFill()
    barPath.fill()
    if borderWidth > 0 {
      borderColor.setStroke()
      barPath.lineWidth = min(2.5, borderWidth)
      barPath.stroke()
    }

    var cursorX = barRect.minX + paddingX
    let itemHeight = barHeight - paddingY * 2
    let textY = barRect.minY + paddingY + (itemHeight - ceil(font.ascender - font.descender)) / 2
    let labelY = textY + (font.pointSize - labelFont.pointSize) / 2.2
    for (index, sample) in samples.enumerated() {
      if index == 0 {
        let pill = NSRect(x: cursorX - 6, y: barRect.minY + paddingY, width: widths[index] + 12, height: itemHeight)
        highlightedBackgroundColor.setFill()
        NSBezierPath(roundedRect: pill, xRadius: min(9, itemHeight / 2), yRadius: min(9, itemHeight / 2)).fill()
      }
      let lColor = (index == 0 ? highlightedCandidateTextColor : candidateTextColor).withAlphaComponent(0.75)
      let cColor = index == 0 ? highlightedCandidateTextColor : candidateTextColor
      let labelAttr = NSAttributedString(string: sample.0, attributes: [.font: labelFont, .foregroundColor: lColor])
      let textAttr = NSAttributedString(string: sample.1, attributes: [.font: font, .foregroundColor: cColor])
      labelAttr.draw(at: NSPoint(x: cursorX, y: labelY))
      textAttr.draw(at: NSPoint(x: cursorX + labelAttr.size().width + 5, y: textY))
      cursorX += widths[index] + itemGap
    }
  }
}

final class RimeFlowCardView: NSView {
  override init(frame frameRect: NSRect) {
    super.init(frame: frameRect)
    wantsLayer = true
    layer?.cornerRadius = 12
    layer?.borderWidth = 0.75
    updateColors()
  }

  required init?(coder: NSCoder) {
    fatalError("init(coder:) has not been implemented")
  }

  override var isFlipped: Bool {
    true
  }

  override var wantsUpdateLayer: Bool {
    true
  }

  override func updateLayer() {
    updateColors()
  }

  override func viewDidChangeEffectiveAppearance() {
    super.viewDidChangeEffectiveAppearance()
    updateColors()
  }

  private func updateColors() {
    layer?.backgroundColor = NSColor.controlBackgroundColor.cgColor
    layer?.borderColor = NSColor.separatorColor.withAlphaComponent(0.55).cgColor
  }
}

final class RimeFlowMicroPillView: NSView {
  override init(frame frameRect: NSRect) {
    super.init(frame: frameRect)
    wantsLayer = true
    layer?.cornerRadius = 7
    layer?.borderWidth = 0.5
    updateColors()
  }

  required init?(coder: NSCoder) {
    fatalError("init(coder:) has not been implemented")
  }

  override var isFlipped: Bool {
    true
  }

  override func viewDidChangeEffectiveAppearance() {
    super.viewDidChangeEffectiveAppearance()
    updateColors()
  }

  private func updateColors() {
    layer?.backgroundColor = NSColor.controlColor.withAlphaComponent(0.55).cgColor
    layer?.borderColor = NSColor.separatorColor.withAlphaComponent(0.5).cgColor
  }
}

final class RimeFlowHeaderIconView: NSView {
  private let imageView = NSImageView(frame: .zero)
  private let tint: NSColor

  init(symbolName: String, tint: NSColor) {
    self.tint = tint
    super.init(frame: .zero)
    wantsLayer = true
    layer?.cornerRadius = 10
    let config = NSImage.SymbolConfiguration(pointSize: 18, weight: .semibold)
    imageView.image = NSImage(systemSymbolName: symbolName, accessibilityDescription: nil)?
      .withSymbolConfiguration(config)
    imageView.contentTintColor = tint
    imageView.imageAlignment = .alignCenter
    addSubview(imageView)
    updateColors()
  }

  required init?(coder: NSCoder) {
    fatalError("init(coder:) has not been implemented")
  }

  override func layout() {
    super.layout()
    imageView.frame = bounds.insetBy(dx: 7, dy: 7)
  }

  override func viewDidChangeEffectiveAppearance() {
    super.viewDidChangeEffectiveAppearance()
    updateColors()
  }

  private func updateColors() {
    layer?.backgroundColor = tint.withAlphaComponent(0.14).cgColor
  }
}

final class RimeFlowBadgeView: NSView {
  private let label = NSTextField(labelWithString: "")
  private var tint: NSColor

  init(title: String, tint: NSColor) {
    self.tint = tint
    super.init(frame: .zero)
    wantsLayer = true
    label.font = NSFont.systemFont(ofSize: 10, weight: .semibold)
    label.alignment = .center
    label.stringValue = title
    addSubview(label)
    updateColors()
  }

  required init?(coder: NSCoder) {
    fatalError("init(coder:) has not been implemented")
  }

  func configure(title: String, tint: NSColor) {
    self.tint = tint
    label.stringValue = title
    updateColors()
  }

  override func layout() {
    super.layout()
    layer?.cornerRadius = bounds.height / 2
    label.frame = NSRect(x: 4, y: (bounds.height - 14) / 2, width: bounds.width - 8, height: 14)
  }

  override func viewDidChangeEffectiveAppearance() {
    super.viewDidChangeEffectiveAppearance()
    updateColors()
  }

  private func updateColors() {
    layer?.backgroundColor = tint.withAlphaComponent(0.13).cgColor
    label.textColor = tint
  }
}

private func rimeFlowPositionPanelIfNeeded(
  _ panel: NSPanel,
  autosaveName: String,
  hasPositioned: inout Bool
) {
  if hasPositioned {
    if !rimeFlowIsFrameVisibleOnAnyScreen(panel.frame),
       let screen = rimeFlowPreferredBuiltInScreen() {
      let visibleFrame = screen.visibleFrame
      panel.setFrameOrigin(
        NSPoint(
          x: visibleFrame.midX - panel.frame.width / 2,
          y: visibleFrame.midY - panel.frame.height / 2
        )
      )
    }
    return
  }
  hasPositioned = true
  if panel.setFrameUsingName(autosaveName),
     rimeFlowIsFrameVisibleOnAnyScreen(panel.frame) {
    return
  }
  if let screen = rimeFlowPreferredBuiltInScreen() {
    let visibleFrame = screen.visibleFrame
    panel.setFrameOrigin(
      NSPoint(
        x: visibleFrame.midX - panel.frame.width / 2,
        y: visibleFrame.midY - panel.frame.height / 2
      )
    )
  }
}

private func rimeFlowIsFrameVisibleOnAnyScreen(_ frame: NSRect) -> Bool {
  NSScreen.screens.contains { screen in
    screen.visibleFrame.intersects(frame)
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

private func rimeFlowPresentError(_ error: Error, title: String) {
  let alert = NSAlert()
  alert.alertStyle = .warning
  alert.messageText = title
  alert.informativeText = error.localizedDescription
  alert.addButton(withTitle: "好")
  alert.runModal()
}

private func promptForThemeTitle(
  message: String,
  detail: String,
  defaultTitle: String
) -> String? {
  let alert = NSAlert()
  alert.messageText = message
  alert.informativeText = detail
  let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 320, height: 24))
  field.stringValue = defaultTitle
  alert.accessoryView = field
  alert.addButton(withTitle: "继续")
  alert.addButton(withTitle: "取消")
  alert.window.initialFirstResponder = field
  guard alert.runModal() == .alertFirstButtonReturn else {
    return nil
  }
  let title = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
  return title.isEmpty ? nil : title
}
