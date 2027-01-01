import AppKit
import QuartzCore

private final class RimeFlowVoicePanel: NSPanel {
  override var canBecomeKey: Bool { false }
  override var canBecomeMain: Bool { false }
}

private final class RimeFlowVoiceBar: NSView {
  var barHeight: CGFloat = 4 {
    didSet { needsLayout = true }
  }

  override func layout() {
    super.layout()
    wantsLayer = true
    layer?.backgroundColor = NSColor.labelColor.withAlphaComponent(0.75).cgColor
    layer?.cornerRadius = min(1.5, bounds.width / 2)
  }

  override func viewDidChangeEffectiveAppearance() {
    super.viewDidChangeEffectiveAppearance()
    layer?.backgroundColor = NSColor.labelColor.withAlphaComponent(0.75).cgColor
  }
}

private final class RimeFlowVoiceHUDBackground: NSVisualEffectView {
  override func viewDidChangeEffectiveAppearance() {
    super.viewDidChangeEffectiveAppearance()
    needsDisplay = true
  }

  override func draw(_ dirtyRect: NSRect) {
    let path = NSBezierPath(
      roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5),
      xRadius: 16,
      yRadius: 16
    )
    NSColor.windowBackgroundColor.withAlphaComponent(0.96).setFill()
    path.fill()
    let border = NSColor.labelColor.withAlphaComponent(0.12)
    border.setStroke()
    path.lineWidth = 1
    path.stroke()
  }
}

final class RimeFlowVoiceHUDController: NSObject {
  static let shared = RimeFlowVoiceHUDController()

  private enum Mode {
    case hidden
    case listening
    case processing
    case error
  }

  private let panel = RimeFlowVoicePanel(
    contentRect: NSRect(x: 0, y: 0, width: 440, height: 132),
    styleMask: [.borderless, .nonactivatingPanel],
    backing: .buffered,
    defer: false
  )
  private let content = RimeFlowVoiceHUDBackground(frame: .zero)
  private let titleLabel = NSTextField(labelWithString: "语音输入")
  private let timeLabel = NSTextField(labelWithString: "00:00")
  private let textLabel = NSTextField(wrappingLabelWithString: "")
  private let placeholderLabel = NSTextField(labelWithString: "按住说话，松开识别")
  private let barsStack = NSStackView()
  private var bars: [RimeFlowVoiceBar] = []
  private var mode: Mode = .hidden
  private var animationTimer: Timer?
  private var startedAt = Date()
  private var amplitude: Float = 0.25
  private var currentAnchor = NSRect.zero

  private override init() {
    super.init()
    configurePanel()
    configureContent()
  }

  func showPreparing(anchor: NSRect) {
    dispatchPrecondition(condition: .onQueue(.main))
    mode = .processing
    currentAnchor = anchor
    titleLabel.stringValue = "正在准备语音输入…"
    timeLabel.stringValue = ""
    textLabel.stringValue = ""
    textLabel.isHidden = true
    placeholderLabel.stringValue = "正在加载离线语音组件"
    placeholderLabel.isHidden = false
    panel.alphaValue = 1
    positionPanel(anchor: anchor)
    panel.orderFrontRegardless()
    stopAnimation()
  }

  func showListening(anchor: NSRect) {
    dispatchPrecondition(condition: .onQueue(.main))
    mode = .listening
    startedAt = Date()
    amplitude = 0.25
    currentAnchor = anchor
    titleLabel.stringValue = "语音输入"
    timeLabel.stringValue = "00:00"
    textLabel.stringValue = ""
    textLabel.isHidden = true
    placeholderLabel.stringValue = "按住说话，松开识别"
    placeholderLabel.isHidden = false
    panel.alphaValue = 1
    positionPanel(anchor: anchor)
    panel.orderFrontRegardless()
    startAnimation()
  }

  func updatePartial(_ text: String) {
    dispatchPrecondition(condition: .onQueue(.main))
    guard mode == .listening else {
      return
    }
    textLabel.stringValue = text
    textLabel.isHidden = text.isEmpty
    placeholderLabel.isHidden = text.isEmpty
  }

  func updateAmplitude(_ value: Float) {
    dispatchPrecondition(condition: .onQueue(.main))
    amplitude = min(1, max(0.08, value))
  }

  func setProcessing(text: String) {
    dispatchPrecondition(condition: .onQueue(.main))
    mode = .processing
    titleLabel.stringValue = "正在整理文字…"
    placeholderLabel.stringValue = "正在完成离线精修"
    placeholderLabel.isHidden = !text.isEmpty
    if !text.isEmpty {
      textLabel.stringValue = text
      textLabel.isHidden = false
    }
    stopAnimation()
  }

  func showError(_ message: String) {
    dispatchPrecondition(condition: .onQueue(.main))
    mode = .error
    titleLabel.stringValue = "语音输入不可用"
    timeLabel.stringValue = ""
    textLabel.stringValue = message
    textLabel.isHidden = false
    placeholderLabel.isHidden = true
    stopAnimation()
    if panel.isVisible == false {
      currentAnchor = .zero
      positionPanel(anchor: currentAnchor)
      panel.orderFrontRegardless()
    }
    DispatchQueue.main.asyncAfter(deadline: .now() + 2.8) { [weak self] in
      if self?.mode == .error {
        self?.hide()
      }
    }
  }

  func hide() {
    dispatchPrecondition(condition: .onQueue(.main))
    mode = .hidden
    stopAnimation()
    panel.orderOut(nil)
  }

  private func configurePanel() {
    panel.isOpaque = false
    panel.backgroundColor = .clear
    panel.hasShadow = true
    panel.ignoresMouseEvents = true
    panel.hidesOnDeactivate = false
    panel.isReleasedWhenClosed = false
    panel.level = .statusBar
    panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
    content.frame = NSRect(x: 0, y: 0, width: 440, height: 132)
    content.autoresizingMask = [.width, .height]
    panel.contentView = content
  }

  private func configureContent() {
    titleLabel.font = NSFont.systemFont(ofSize: 13.5, weight: .semibold)
    titleLabel.textColor = .labelColor
    titleLabel.frame = NSRect(x: 52, y: 86, width: 220, height: 20)
    content.addSubview(titleLabel)

    timeLabel.font = NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .regular)
    timeLabel.textColor = .secondaryLabelColor
    timeLabel.alignment = .right
    timeLabel.frame = NSRect(x: 352, y: 86, width: 56, height: 18)
    content.addSubview(timeLabel)

    let iconBackground = NSView(frame: NSRect(x: 16, y: 82, width: 26, height: 26))
    iconBackground.wantsLayer = true
    iconBackground.layer?.cornerRadius = 8
    iconBackground.layer?.backgroundColor = NSColor.controlAccentColor
      .withAlphaComponent(0.16).cgColor
    content.addSubview(iconBackground)

    barsStack.orientation = .horizontal
    barsStack.alignment = .centerY
    barsStack.spacing = 3
    barsStack.frame = NSRect(x: 4, y: 5, width: 18, height: 16)
    let heights: [CGFloat] = [5, 11, 16, 11, 5]
    for height in heights {
      let bar = RimeFlowVoiceBar(frame: .zero)
      bar.translatesAutoresizingMaskIntoConstraints = false
      bar.widthAnchor.constraint(equalToConstant: 2.5).isActive = true
      bar.heightAnchor.constraint(equalToConstant: height).isActive = true
      barsStack.addArrangedSubview(bar)
      bars.append(bar)
    }
    iconBackground.addSubview(barsStack)

    textLabel.font = NSFont.systemFont(ofSize: 13.5, weight: .regular)
    textLabel.textColor = .labelColor
    textLabel.maximumNumberOfLines = 3
    textLabel.lineBreakMode = .byWordWrapping
    textLabel.frame = NSRect(x: 16, y: 18, width: 408, height: 60)
    content.addSubview(textLabel)

    placeholderLabel.font = NSFont.systemFont(ofSize: 13, weight: .regular)
    placeholderLabel.textColor = .tertiaryLabelColor
    placeholderLabel.frame = NSRect(x: 16, y: 54, width: 408, height: 20)
    content.addSubview(placeholderLabel)
  }

  private func positionPanel(anchor: NSRect) {
    guard let screen = rimeFlowSettingsBuiltInScreen() else {
      return
    }
    let visible = screen.visibleFrame
    let size = panel.frame.size
    var origin = NSPoint(
      x: visible.midX - size.width / 2,
      y: visible.minY + 88
    )
    let usableAnchor = anchor.width > 1
      && anchor.height > 1
      && visible.intersects(anchor)
    if usableAnchor {
      origin.x = anchor.midX - size.width / 2
      let above = anchor.maxY + 10
      let below = anchor.minY - size.height - 10
      origin.y = above + size.height <= visible.maxY ? above : below
    }
    origin.x = min(max(visible.minX + 12, origin.x), visible.maxX - size.width - 12)
    origin.y = min(max(visible.minY + 12, origin.y), visible.maxY - size.height - 12)
    panel.setFrameOrigin(origin)
  }

  private func startAnimation() {
    stopAnimation()
    animationTimer = Timer.scheduledTimer(
      withTimeInterval: 0.08,
      repeats: true
    ) { [weak self] _ in
      self?.tick()
    }
  }

  private func stopAnimation() {
    animationTimer?.invalidate()
    animationTimer = nil
  }

  private func tick() {
    guard mode == .listening else {
      return
    }
    let elapsed = max(0, Date().timeIntervalSince(startedAt))
    let seconds = Int(elapsed)
    timeLabel.stringValue = String(format: "%02d:%02d", seconds / 60, seconds % 60)
    let phase = elapsed * 7.5
    let base: [CGFloat] = [6, 14, 21, 14, 6]
    for (index, bar) in bars.enumerated() {
      let wave = 0.5 + 0.5 * sin(Float(phase) + Float(index) * 0.85)
      let level = CGFloat(max(0.12, amplitude)) * (0.55 + 0.45 * CGFloat(wave))
      bar.barHeight = 3 + base[index] * level
      let heightConstraint = bar.constraints.first {
        $0.firstAttribute == .height
      }
      heightConstraint?.constant = bar.barHeight
    }
  }
}
