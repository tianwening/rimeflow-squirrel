import AppKit

final class RimeFlowVoiceSettingsPage: NSObject, RimeFlowSettingsPage {
  let view: NSView

  private let root = RimeFlowSettingsFlippedView(frame: .zero)
  private let preferences = RimeFlowVoicePreferencesStore.shared
  private let packages = RimeFlowVoicePackageManager.shared

  private let heading = rimeFlowSettingsLabel("语音输入", size: 22, weight: .semibold)
  private let subtitle = rimeFlowSettingsLabel(
    "离线语音作为独立组件按需下载；默认关闭，不下载模型，也不启动语音进程。",
    size: 12.5,
    color: RimeFlowSettingsStyle.secondaryText
  )
  private let voiceCard = RimeFlowSettingsCardView(frame: .zero)
  private let modelCard = RimeFlowSettingsCardView(frame: .zero)
  private let shortcutCard = RimeFlowSettingsCardView(frame: .zero)
  private let pipelineCard = RimeFlowSettingsCardView(frame: .zero)

  private let voiceTitle = rimeFlowSettingsLabel("离线语音", size: 14, weight: .semibold)
  private let voiceToggle = NSButton(
    checkboxWithTitle: "启用语音输入",
    target: nil,
    action: nil
  )
  private let voiceDescription = rimeFlowSettingsLabel(
    "按住快捷键在输入法内说话，松开后在本机识别并上屏。",
    size: 12,
    color: RimeFlowSettingsStyle.secondaryText
  )
  private let voiceBadge = RimeFlowSettingsBadgeView(
    title: "未安装",
    tint: RimeFlowSettingsStyle.secondaryText
  )
  private let voiceStatus = rimeFlowSettingsLabel(
    "",
    size: 11.5,
    color: RimeFlowSettingsStyle.secondaryText
  )
  private let progress = NSProgressIndicator(frame: .zero)
  private let downloadButton = NSButton(title: "下载语音包", target: nil, action: nil)
  private let removeButton = NSButton(title: "卸载", target: nil, action: nil)

  private let modelTitle = rimeFlowSettingsLabel("识别模型", size: 14, weight: .semibold)
  private let modelPopup = NSPopUpButton(frame: .zero, pullsDown: false)
  private let modelDescription = rimeFlowSettingsLabel(
    "X-ASR：中英双语，480ms 流式出字，松手后离线整句精修，自带标点。",
    size: 12,
    color: RimeFlowSettingsStyle.secondaryText
  )
  private let modelNote = rimeFlowSettingsLabel(
    "模型约 266 MB，与运行时、标点模型和 AI 润色分别管理。",
    size: 11.5,
    color: RimeFlowSettingsStyle.secondaryText
  )

  private let shortcutTitle = rimeFlowSettingsLabel("快捷键", size: 14, weight: .semibold)
  private let shortcutValue = rimeFlowSettingsLabel(
    RimeFlowVoicePreferencesStore.shared.shortcut.displayName,
    size: 13,
    weight: .medium
  )
  private let shortcutDescription = rimeFlowSettingsLabel(
    "按住开始，松开结束。支持右 Option、右 Command、Fn 或带修饰键的组合。",
    size: 12,
    color: RimeFlowSettingsStyle.secondaryText
  )
  private let shortcutError = rimeFlowSettingsLabel(
    "",
    size: 11.5,
    color: RimeFlowSettingsStyle.destructive
  )
  private let captureButton = NSButton(title: "更改快捷键", target: nil, action: nil)
  private let resetShortcutButton = NSButton(title: "默认", target: nil, action: nil)

  private let pipelineTitle = rimeFlowSettingsLabel("处理边界", size: 14, weight: .semibold)
  private let pipelineDescription = rimeFlowSettingsWrappingLabel(
    "识别、标点与 AI 润色是独立阶段：当前标点由 X-ASR 自带，后续可接独立标点模型；"
      + "AI 润色作为后处理 provider 单独接入，不下载进语音包，也不会阻塞输入法按键路径。",
    size: 12
  )

  private var isInstalling = false
  private var isRecordingShortcut = false
  private var hadInstallationBeforeInstall = false
  private var shortcutMonitor: Any?
  private var statusOverride: String?

  override init() {
    view = root
    super.init()
    build()
  }

  func didBecomeVisible() {
    statusOverride = nil
    updateUI()
  }

  func willCloseWindow() {
    endShortcutCapture(updateButton: false)
  }

  private func build() {
    root.onLayout = { [weak self] in
      self?.layoutPage()
    }
    root.addSubview(heading)
    root.addSubview(subtitle)
    root.addSubview(voiceCard)
    root.addSubview(modelCard)
    root.addSubview(shortcutCard)
    root.addSubview(pipelineCard)

    voiceCard.cornerRadius = 12
    voiceCard.addSubview(voiceTitle)
    voiceToggle.target = self
    voiceToggle.action = #selector(toggleVoice(_:))
    voiceCard.addSubview(voiceToggle)
    voiceCard.addSubview(voiceDescription)
    voiceCard.addSubview(voiceBadge)
    voiceCard.addSubview(voiceStatus)
    progress.style = .bar
    progress.isIndeterminate = false
    progress.minValue = 0
    progress.maxValue = 1
    progress.isHidden = true
    voiceCard.addSubview(progress)
    configureButton(downloadButton, action: #selector(downloadClicked))
    configureButton(removeButton, action: #selector(removeClicked))
    removeButton.contentTintColor = RimeFlowSettingsStyle.destructive
    voiceCard.addSubview(downloadButton)
    voiceCard.addSubview(removeButton)

    modelCard.cornerRadius = 12
    modelCard.addSubview(modelTitle)
    modelPopup.addItem(withTitle: "X-ASR（推荐）")
    modelPopup.isEnabled = false
    modelCard.addSubview(modelPopup)
    modelCard.addSubview(modelDescription)
    modelCard.addSubview(modelNote)

    shortcutCard.cornerRadius = 12
    shortcutCard.addSubview(shortcutTitle)
    shortcutCard.addSubview(shortcutValue)
    shortcutCard.addSubview(shortcutDescription)
    shortcutCard.addSubview(shortcutError)
    configureButton(captureButton, action: #selector(captureShortcutClicked))
    configureButton(resetShortcutButton, action: #selector(resetShortcutClicked))
    shortcutCard.addSubview(captureButton)
    shortcutCard.addSubview(resetShortcutButton)

    pipelineCard.cornerRadius = 12
    pipelineCard.addSubview(pipelineTitle)
    pipelineCard.addSubview(pipelineDescription)
  }

  private func configureButton(_ button: NSButton, action: Selector) {
    button.bezelStyle = .rounded
    button.target = self
    button.action = action
  }

  private func layoutPage() {
    let width = max(320, root.bounds.width)
    let margin = RimeFlowSettingsStyle.pageMargin
    let contentWidth = max(280, width - margin * 2)
    heading.frame = NSRect(x: margin, y: 20, width: 220, height: 30)
    subtitle.frame = NSRect(x: margin, y: 50, width: contentWidth, height: 18)

    voiceCard.frame = NSRect(x: margin, y: 80, width: contentWidth, height: 132)
    layoutVoiceCard(width: contentWidth)

    modelCard.frame = NSRect(x: margin, y: 224, width: contentWidth, height: 112)
    modelTitle.frame = NSRect(x: 16, y: 14, width: 100, height: 20)
    modelPopup.frame = NSRect(x: 118, y: 10, width: 220, height: 26)
    modelDescription.frame = NSRect(x: 16, y: 44, width: contentWidth - 32, height: 18)
    modelNote.frame = NSRect(x: 16, y: 72, width: contentWidth - 32, height: 18)

    shortcutCard.frame = NSRect(x: margin, y: 348, width: contentWidth, height: 112)
    shortcutTitle.frame = NSRect(x: 16, y: 14, width: 100, height: 20)
    shortcutValue.frame = NSRect(x: 118, y: 13, width: max(120, contentWidth - 344), height: 22)
    resetShortcutButton.frame = NSRect(x: contentWidth - 72, y: 9, width: 56, height: 28)
    captureButton.frame = NSRect(x: contentWidth - 180, y: 9, width: 100, height: 28)
    shortcutDescription.frame = NSRect(x: 16, y: 44, width: contentWidth - 32, height: 18)
    shortcutError.frame = NSRect(x: 16, y: 72, width: contentWidth - 32, height: 18)

    pipelineCard.frame = NSRect(x: margin, y: 472, width: contentWidth, height: 96)
    pipelineTitle.frame = NSRect(x: 16, y: 14, width: 120, height: 20)
    pipelineDescription.frame = NSRect(x: 16, y: 40, width: contentWidth - 32, height: 44)
  }

  private func layoutVoiceCard(width: CGFloat) {
    voiceTitle.frame = NSRect(x: 16, y: 14, width: 120, height: 20)
    voiceToggle.frame = NSRect(x: width - 176, y: 10, width: 160, height: 26)
    voiceDescription.frame = NSRect(x: 16, y: 42, width: width - 32, height: 18)
    voiceBadge.frame = NSRect(x: 16, y: 68, width: 68, height: 22)
    voiceStatus.frame = NSRect(x: 94, y: 70, width: width - 110, height: 18)
    downloadButton.frame = NSRect(x: 16, y: 94, width: 112, height: 30)
    removeButton.frame = NSRect(x: 136, y: 94, width: 68, height: 30)
    progress.frame = NSRect(x: 220, y: 105, width: max(80, width - 236), height: 8)
  }

  private func updateUI() {
    let enabled = preferences.isEnabled
    voiceToggle.state = enabled ? .on : .off
    let installation = packages.currentInstallation()
    progress.isHidden = !isInstalling
    downloadButton.isEnabled = true
    removeButton.isEnabled = !isInstalling && installation?.isDevelopmentOverride != true
    if let statusOverride {
      voiceStatus.stringValue = statusOverride
    } else if isInstalling {
      voiceStatus.stringValue = "正在下载语音包…"
    } else if let installation {
      if installation.isDevelopmentOverride {
        voiceStatus.stringValue = "开发组件：\(installation.modelID)（不可卸载）"
      } else {
        voiceStatus.stringValue =
          "运行时 \(installation.runtimeVersion) · 模型 v\(installation.modelVersion)"
      }
    } else {
      voiceStatus.stringValue = "运行时和 X-ASR 模型不会进入主安装包"
    }
    if isInstalling {
      voiceBadge.update(
        title: "下载中",
        tint: RimeFlowSettingsStyle.accent
      )
      downloadButton.title = "取消下载"
      removeButton.isHidden = true
    } else if installation != nil {
      voiceBadge.update(
        title: "已安装",
        tint: RimeFlowSettingsStyle.success
      )
      downloadButton.title = "检查更新"
      removeButton.isHidden = false
    } else {
      voiceBadge.update(
        title: "未安装",
        tint: RimeFlowSettingsStyle.secondaryText
      )
      downloadButton.title = "下载语音包"
      removeButton.isHidden = true
    }
    shortcutValue.stringValue = preferences.shortcut.displayName
    captureButton.isEnabled = enabled && !isInstalling
    resetShortcutButton.isEnabled = enabled && !isInstalling
    captureButton.title = isRecordingShortcut ? "取消录制" : "更改快捷键"
    shortcutValue.textColor = enabled ? .labelColor : RimeFlowSettingsStyle.secondaryText
  }

  @objc private func toggleVoice(_ sender: NSButton) {
    let enabled = sender.state == .on
    preferences.isEnabled = enabled
    statusOverride = nil
    if !enabled {
      if isInstalling {
        packages.cancelInstall()
        isInstalling = false
        statusOverride = "已取消下载"
      }
      RimeFlowVoiceController.shared.shutdownForSettingsChange()
      updateUI()
      return
    }
    if packages.currentInstallation() == nil, !isInstalling {
      startInstall()
    } else if packages.currentInstallation() != nil {
      RimeFlowVoiceController.shared.prewarmIfReady()
      updateUI()
    } else {
      updateUI()
    }
  }

  @objc private func downloadClicked() {
    if isInstalling {
      packages.cancelInstall()
      isInstalling = false
      if !hadInstallationBeforeInstall {
        preferences.isEnabled = false
        statusOverride = "已取消下载"
      } else {
        statusOverride = "已取消更新"
      }
      updateUI()
      return
    }
    startInstall()
  }

  private func startInstall() {
    guard !isInstalling else {
      return
    }
    RimeFlowVoiceController.shared.shutdownForSettingsChange()
    isInstalling = true
    hadInstallationBeforeInstall = packages.currentInstallation() != nil
    statusOverride = nil
    progress.doubleValue = 0
    progress.isHidden = false
    updateUI()
    packages.install(
      progress: { [weak self] value, message in
        guard let self, self.isInstalling else {
          return
        }
        self.progress.doubleValue = value
        self.statusOverride = message
        self.voiceStatus.stringValue = message
      },
      completion: { [weak self] result in
        guard let self else {
          return
        }
        self.isInstalling = false
        self.statusOverride = nil
        switch result {
        case let .success(installation):
          self.progress.doubleValue = 1
          self.statusOverride =
            "已安装：运行时 \(installation.runtimeVersion) · 模型 v\(installation.modelVersion)"
          if self.preferences.isEnabled {
            RimeFlowVoiceController.shared.prewarmIfReady()
          }
        case let .failure(error):
          if error is CancellationError {
            self.statusOverride = self.hadInstallationBeforeInstall
              ? "已取消更新"
              : "已取消下载"
            if !self.hadInstallationBeforeInstall,
               self.packages.currentInstallation() == nil {
              self.preferences.isEnabled = false
            }
          } else {
            self.statusOverride =
              (error as? LocalizedError)?.errorDescription ?? "下载失败，请重试"
            if self.preferences.isEnabled,
               self.packages.currentInstallation() == nil {
              self.preferences.isEnabled = false
            }
          }
        }
        self.hadInstallationBeforeInstall = false
        self.updateUI()
      }
    )
  }

  @objc private func removeClicked() {
    let alert = NSAlert()
    alert.alertStyle = .warning
    alert.messageText = "卸载离线语音包？"
    alert.informativeText = "将删除下载的运行时和本地模型，并关闭语音输入。"
    alert.addButton(withTitle: "卸载")
    alert.addButton(withTitle: "取消")
    guard alert.runModal() == .alertFirstButtonReturn else {
      return
    }
    preferences.isEnabled = false
    RimeFlowVoiceController.shared.shutdownForSettingsChange()
    packages.uninstall { [weak self] result in
      guard let self else {
        return
      }
      switch result {
      case .success:
        self.statusOverride = "已卸载离线语音包"
      case let .failure(error):
        self.statusOverride =
          (error as? LocalizedError)?.errorDescription ?? "卸载失败"
      }
      self.updateUI()
    }
  }

  @objc private func captureShortcutClicked() {
    if isRecordingShortcut {
      endShortcutCapture(updateButton: true)
    } else {
      beginShortcutCapture()
    }
  }

  @objc private func resetShortcutClicked() {
    endShortcutCapture(updateButton: true)
    preferences.resetShortcut()
    shortcutError.stringValue = ""
    updateUI()
  }

  private func beginShortcutCapture() {
    guard !isRecordingShortcut else {
      return
    }
    isRecordingShortcut = true
    shortcutError.stringValue = ""
    shortcutValue.stringValue = "请按下新的快捷键…"
    captureButton.title = "取消录制"
    shortcutMonitor = NSEvent.addLocalMonitorForEvents(
      matching: [.keyDown, .flagsChanged]
    ) { [weak self] event in
      guard let self, self.isRecordingShortcut else {
        return event
      }
      if event.type == .keyDown, event.keyCode == 53 {
        self.endShortcutCapture(updateButton: true)
        return nil
      }
      switch RimeFlowVoiceShortcut.capture(from: event) {
      case let .success(shortcut):
        self.preferences.shortcut = shortcut
        self.endShortcutCapture(updateButton: true)
      case let .failure(error):
        if event.type == .keyDown {
          self.shortcutError.stringValue =
            error.errorDescription ?? "快捷键不可用"
        }
      }
      return nil
    }
  }

  private func endShortcutCapture(updateButton: Bool) {
    if let monitor = shortcutMonitor {
      NSEvent.removeMonitor(monitor)
      shortcutMonitor = nil
    }
    isRecordingShortcut = false
    if updateButton {
      shortcutError.stringValue = ""
      updateUI()
    }
  }
}
