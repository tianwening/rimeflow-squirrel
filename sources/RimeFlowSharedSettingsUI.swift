import AppKit
import CryptoKit
import WebKit

private struct RimeFlowSharedSettingsResource {
  let html: String
}

private final class RimeFlowWeakScriptMessageHandler: NSObject, WKScriptMessageHandler {
  weak var target: WKScriptMessageHandler?

  func userContentController(
    _ userContentController: WKUserContentController,
    didReceive message: WKScriptMessage
  ) {
    target?.userContentController(userContentController, didReceive: message)
  }
}

final class RimeFlowSharedSettingsPage: NSObject, RimeFlowSettingsPage, WKScriptMessageHandler {
  private static let messageName = "rimeflow"
  private static let resourceSubdirectory = "settings-ui/v1"

  private static let resource: RimeFlowSharedSettingsResource? = loadResource()

  static var isAvailable: Bool {
    resource != nil
  }

  let view: NSView

  private let root = RimeFlowSettingsFlippedView(frame: .zero)
  private let webView: WKWebView
  private let messageProxy: RimeFlowWeakScriptMessageHandler
  private var advancedPage: RimeFlowAppearanceSettingsPage?
  private var batchController: RimeFlowThemeBatchWindowController?
  private var showingAdvanced = false
  private var isPageLoaded = false

  override init() {
    let configuration = WKWebViewConfiguration()
    configuration.websiteDataStore = .nonPersistent()
    configuration.preferences.javaScriptCanOpenWindowsAutomatically = false
    configuration.defaultWebpagePreferences.allowsContentJavaScript = true
    let proxy = RimeFlowWeakScriptMessageHandler()
    configuration.userContentController.add(proxy, name: Self.messageName)

    messageProxy = proxy
    webView = WKWebView(frame: .zero, configuration: configuration)
    view = root
    super.init()
    proxy.target = self

    webView.navigationDelegate = self
    webView.allowsBackForwardNavigationGestures = false
    webView.autoresizingMask = [.width, .height]
    root.addSubview(webView)
    root.onLayout = { [weak self] in
      self?.layoutContent()
    }
    loadPageIfNeeded()
  }

  func didBecomeVisible() {
    if showingAdvanced {
      advancedPage?.didBecomeVisible()
      return
    }
    if isPageLoaded {
      notifyRefresh()
    } else {
      loadPageIfNeeded()
    }
    focusWebView()
  }

  func willCloseWindow() {
    advancedPage?.willCloseWindow()
    batchController?.close()
    batchController = nil
  }

  private func layoutContent() {
    webView.frame = root.bounds
    advancedPage?.view.frame = root.bounds
  }

  private func loadPageIfNeeded() {
    guard let resource = Self.resource else {
      return
    }
    webView.loadHTMLString(resource.html, baseURL: nil)
  }

  private func focusWebView() {
    guard !showingAdvanced else {
      return
    }
    DispatchQueue.main.async { [weak self] in
      guard let self, let window = self.view.window else {
        return
      }
      window.makeFirstResponder(self.webView)
    }
  }

  private static func loadResource() -> RimeFlowSharedSettingsResource? {
    guard let htmlURL = Bundle.main.url(
      forResource: "index",
      withExtension: "html",
      subdirectory: resourceSubdirectory
    ),
    let manifestURL = Bundle.main.url(
      forResource: "manifest",
      withExtension: "json",
      subdirectory: resourceSubdirectory
    ) else {
      return nil
    }
    do {
      let htmlData = try Data(contentsOf: htmlURL)
      let manifestData = try Data(contentsOf: manifestURL)
      guard let manifest = try JSONSerialization.jsonObject(with: manifestData) as? [String: Any],
            let schemaVersion = manifest["schemaVersion"] as? Int,
            schemaVersion == 1,
            let artifact = manifest["artifact"] as? String,
            artifact == "index.html",
            let expectedHash = manifest["sha256"] as? String,
            let expectedBytes = manifest["bytes"] as? Int,
            expectedBytes == htmlData.count else {
        NSLog("RimeFlow shared settings manifest is invalid; using native settings UI.")
        return nil
      }
      let digest = SHA256.hash(data: htmlData)
        .map { String(format: "%02x", $0) }
        .joined()
      guard digest == expectedHash.lowercased(),
            let html = String(data: htmlData, encoding: .utf8) else {
        NSLog("RimeFlow shared settings checksum mismatch; using native settings UI.")
        return nil
      }
      return RimeFlowSharedSettingsResource(html: html)
    } catch {
      NSLog(
        "RimeFlow shared settings resource failed to load: %@",
        error.localizedDescription
      )
      return nil
    }
  }

  private func notifyRefresh() {
    guard isPageLoaded else {
      return
    }
    webView.evaluateJavaScript(
      "window.RimeFlowNative && window.RimeFlowNative.refresh()",
      completionHandler: nil
    )
  }

  func userContentController(
    _ userContentController: WKUserContentController,
    didReceive message: WKScriptMessage
  ) {
    guard message.name == Self.messageName,
          let body = message.body as? [String: Any],
          let id = (body["id"] as? NSNumber)?.intValue,
          let method = body["method"] as? String else {
      return
    }
    let params = body["params"] as? [String: Any] ?? [:]
    do {
      let result = try handle(method: method, params: params)
      sendResponse(id: id, ok: true, result: result, error: nil)
      if method == "openAdvanced" {
        showAdvanced()
      }
    } catch {
      sendResponse(
        id: id,
        ok: false,
        result: nil,
        error: error.localizedDescription
      )
    }
  }

  private func sendResponse(
    id: Int,
    ok: Bool,
    result: Any?,
    error: String?
  ) {
    let resultJSON = jsonLiteral(result ?? NSNull())
    let errorJSON = jsonLiteral(error ?? NSNull())
    let script = """
    window.RimeFlowNative && window.RimeFlowNative.respond(\
    \(id), \(ok ? "true" : "false"), \(resultJSON), \(errorJSON));
    """
    webView.evaluateJavaScript(script, completionHandler: nil)
  }

  private func jsonLiteral(_ value: Any) -> String {
    guard let data = try? JSONSerialization.data(
      withJSONObject: value,
      options: [.fragmentsAllowed]
    ), let text = String(data: data, encoding: .utf8) else {
      return "null"
    }
    return text
  }

  private func handle(method: String, params: [String: Any]) throws -> Any {
    switch method {
    case "getState":
      return buildSnapshot()
    case "getDefaults":
      return defaults()
    case "apply":
      return try applyDraft(params)
    case "createTheme":
      return try createTheme(params)
    case "updateTheme":
      return try updateTheme(params)
    case "deleteTheme":
      return try deleteTheme(params)
    case "manageThemes":
      return openThemeManager()
    case "openFolder":
      return try openThemeFolder()
    case "openAdvanced":
      return ["ok": true]
    default:
      throw sharedUIError("不支持的操作：\(method)")
    }
  }

  private func buildSnapshot() -> [String: Any] {
    let runtime = RimeFlowThemeRuntime.shared
    let store = runtime.store
    let catalog = store.loadCatalog()
    let config = NSApp.squirrelAppDelegate.config
    let active = runtime.activeTheme(in: catalog, config: config)
      ?? store.openBuiltInDefault(in: catalog)
    let style = runtime.currentStylePreferences(config: config)
    let fontOptions = makeFontOptions(current: style.fontFace)
    return [
      "platform": "macos",
      "capabilities": [
        "createTheme": true,
        "editTheme": true,
        "deleteTheme": true,
        "batchManage": true,
        "openFolder": true,
        "advanced": true,
        "trialPreview": true,
      ],
      "appearanceMode": store.loadAppearanceMode().rawValue,
      "layout": runtime.currentLayout(config: config).rawValue,
      "pageSize": runtime.currentPageSize(),
      "selectedThemeId": active?.identifier ?? "",
      "appliedThemeId": active?.identifier ?? "",
      "style": [
        "fontFace": style.fontFace,
        "fontPoint": style.fontPoint,
        "labelFontPoint": style.labelFontPoint,
        "commentFontPoint": style.commentFontPoint,
        "candidateFormat": style.candidateFormat,
        "fontOptions": fontOptions,
      ],
      "themes": catalog.themes.map { themeSnapshot($0, style: style) },
      "issues": catalog.issues.map {
        ["file": $0.fileName, "message": $0.message]
      },
    ]
  }

  private func defaults() -> [String: Any] {
    let store = RimeFlowThemeRuntime.shared.store
    let catalog = store.loadCatalog()
    return [
      "appearanceMode": "system",
      "layout": "horizontal",
      "pageSize": 7,
      "themeId": store.openBuiltInDefault(in: catalog)?.identifier ?? "",
      "style": [
        "fontFace": RimeFlowStylePreferences.defaultFontFace,
        "fontPoint": RimeFlowStylePreferences.defaults.fontPoint,
      ],
    ]
  }

  private func themeSnapshot(
    _ theme: RimeFlowThemeRecord,
    style: RimeFlowStylePreferences
  ) -> [String: Any] {
    [
      "id": theme.identifier,
      "title": theme.title,
      "detail": theme.detail,
      "origin": theme.isUserTheme ? "user" : "builtIn",
      "isUser": theme.isUserTheme,
      "light": schemeSnapshot(theme.light, style: style, dark: false),
      "dark": schemeSnapshot(theme.dark, style: style, dark: true),
    ]
  }

  private func schemeSnapshot(
    _ scheme: RimeFlowThemeScheme,
    style: RimeFlowStylePreferences,
    dark: Bool
  ) -> [String: Any] {
    let values = scheme.values
    let text = cssHex(values["candidate_text_color"] ?? values["text_color"])
      ?? (dark ? "#f2f2f5" : "#20232c")
    let accent = cssHex(
      values["hilited_candidate_back_color"] ?? values["hilited_back_color"]
    ) ?? (dark ? "#6f9cff" : "#347ff0")
    return [
      "back": cssHex(values["back_color"]) ?? (dark ? "#202124" : "#ffffff"),
      "accent": accent,
      "candidateText": text,
      "selectedText": cssHex(values["hilited_candidate_text_color"])
        ?? contrastText(for: accent),
      "border": cssHex(values["border_color"]) ?? (dark ? "#3a3a3c" : "#d0d5dd"),
      "label": cssHex(values["label_color"])
        ?? (dark ? "#b8b8bd" : "#6b7280"),
      "comment": cssHex(values["comment_text_color"])
        ?? cssHex(values["label_color"])
        ?? (dark ? "#b8b8bd" : "#8a94a6"),
      "radius": clamp(scheme.integer("corner_radius", default: style.cornerRadius), 0, 24),
      "borderHeight": clamp(
        scheme.integer("border_height", default: style.borderHeight),
        0,
        8
      ),
      "borderWidth": clamp(
        scheme.integer("border_width", default: style.borderWidth),
        0,
        8
      ),
      "fontPoint": clamp(
        scheme.integer("font_point", default: style.fontPoint),
        12,
        28
      ),
    ]
  }

  private func makeFontOptions(current: String) -> [[String: Any]] {
    var options = RimeFlowStylePreferences.commonFonts.map { option -> [String: Any] in
      [
        "title": option.title,
        "value": option.value,
        "previewFamily": previewFamily(for: option.value),
      ]
    }
    if !options.contains(where: { ($0["value"] as? String) == current }) {
      options.append([
        "title": "\(current)（当前）",
        "value": current,
        "previewFamily": previewFamily(for: current),
      ])
    }
    return options
  }

  private func previewFamily(for value: String) -> String {
    switch value {
    case "PingFangSC-Medium", "PingFangSC-Regular":
      return "\"PingFang SC\", \"Hiragino Sans GB\", sans-serif"
    case ".AppleSystemUIFont":
      return "-apple-system, BlinkMacSystemFont, \"PingFang SC\", sans-serif"
    case "Hiragino Sans GB":
      return "\"Hiragino Sans GB\", \"PingFang SC\", sans-serif"
    case "STHeitiSC-Light":
      return "\"Heiti SC\", \"PingFang SC\", sans-serif"
    case "Avenir":
      return "Avenir, \"PingFang SC\", sans-serif"
    case "Menlo":
      return "Menlo, Consolas, monospace"
    default:
      let cleaned = value.replacingOccurrences(of: "\"", with: "")
        .replacingOccurrences(of: "\\", with: "")
      return "\"\(cleaned)\", sans-serif"
    }
  }

  private func applyDraft(_ params: [String: Any]) throws -> [String: Any] {
    guard let draft = params["draft"] as? [String: Any] else {
      throw sharedUIError("缺少外观草稿。")
    }
    let runtime = RimeFlowThemeRuntime.shared
    let store = runtime.store
    let catalog = store.loadCatalog()
    guard let appearanceRaw = draft["appearanceMode"] as? String,
          let appearance = RimeFlowAppearanceMode(rawValue: appearanceRaw) else {
      throw sharedUIError("外观模式无效。")
    }
    guard let layoutRaw = draft["layout"] as? String,
          let layout = RimeFlowCandidateLayout(rawValue: layoutRaw) else {
      throw sharedUIError("候选排列无效。")
    }
    guard let themeID = draft["themeId"] as? String else {
      throw RimeFlowThemeError.missingTheme("所选皮肤")
    }
    guard let theme = catalog.themes.first(where: { $0.identifier == themeID }) else {
      throw RimeFlowThemeError.missingTheme(themeID)
    }
    let pageSize = clamp((draft["pageSize"] as? NSNumber)?.intValue ?? 7, 3, 9)
    guard let style = draft["style"] as? [String: Any],
          let fontFace = style["fontFace"] as? String,
          !fontFace.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
      throw sharedUIError("候选字体无效。")
    }
    let fontPoint = clamp((style["fontPoint"] as? NSNumber)?.intValue ?? 16, 12, 28)
    let config = NSApp.squirrelAppDelegate.config
    let previousStyle = runtime.currentStylePreferences(config: config)
    var updatedStyle = previousStyle
    updatedStyle.fontFace = fontFace
    updatedStyle.fontPoint = fontPoint

    try store.saveAppearanceMode(appearance)
    try store.selectTheme(theme, in: catalog)
    try store.saveCandidateLayout(layout)
    _ = try store.saveStylePreferences(updatedStyle, previous: previousStyle)
    try store.savePageSize(pageSize)
    guard runtime.reloadAfterThemeChange(
      reloadDefault: true,
      reloadSquirrel: true
    ) else {
      throw RimeFlowThemeError.unsupportedConfig("外观配置重新部署失败")
    }
    return ["state": buildSnapshot()]
  }

  private func createTheme(_ params: [String: Any]) throws -> [String: Any] {
    let store = RimeFlowThemeRuntime.shared.store
    let catalog = store.loadCatalog()
    guard let sourceID = params["sourceThemeId"] as? String,
          let source = catalog.themes.first(where: { $0.identifier == sourceID }) else {
      throw RimeFlowThemeError.missingTheme("复制来源")
    }
    let edits = try parseThemeEdits(params)
    let created = try store.createTheme(copying: source, edits: edits)
    return ["createdThemeId": created.identifier]
  }

  private func updateTheme(_ params: [String: Any]) throws -> [String: Any] {
    let store = RimeFlowThemeRuntime.shared.store
    let catalog = store.loadCatalog()
    guard let themeID = params["themeId"] as? String,
          let theme = catalog.themes.first(where: { $0.identifier == themeID }) else {
      throw RimeFlowThemeError.missingTheme("自定义皮肤")
    }
    let edits = try parseThemeEdits(params)
    let updated = try store.saveUserTheme(theme, edits: edits)
    return ["updatedThemeId": updated.identifier]
  }

  private func deleteTheme(_ params: [String: Any]) throws -> [String: Any] {
    guard let themeID = params["themeId"] as? String else {
      throw sharedUIError("缺少要删除的皮肤。")
    }
    let runtime = RimeFlowThemeRuntime.shared
    let store = runtime.store
    let catalog = store.loadCatalog()
    guard let theme = catalog.themes.first(where: { $0.identifier == themeID }) else {
      throw RimeFlowThemeError.missingTheme(themeID)
    }
    guard theme.isUserTheme else {
      throw RimeFlowThemeError.builtInThemeIsReadOnly
    }
    let config = NSApp.squirrelAppDelegate.config
    let active = runtime.activeTheme(in: catalog, config: config)
      ?? store.openBuiltInDefault(in: catalog)
    let context = RimeFlowThemeBatchWindowController.Context(
      appliedThemeID: active?.identifier,
      previewThemeID: active?.identifier,
      appliedLightSchemeID: active?.lightSchemeID,
      appliedDarkSchemeID: active?.darkSchemeID,
      defaultThemeID: store.openBuiltInDefault(in: catalog)?.identifier
    )
    var detail: [String] = []
    if theme.identifier == context.appliedThemeID {
      detail.append("使用中")
    }
    let confirmation = RimeFlowThemeDeleteConfirmationController(
      items: [
        RimeFlowThemeDeleteConfirmationItem(
          title: theme.title,
          detail: detail.joined(separator: " · "),
          theme: theme
        ),
      ],
      summary: theme.identifier == context.appliedThemeID
        ? "正在使用的皮肤将回退到内置默认皮肤。"
        : "所选文件将从用户主题目录移除。",
      warning: "确认后立即生效，无法通过外观页的「取消」恢复。"
    )
    guard confirmation.runModal() else {
      return ["cancelled": true]
    }
    let latest = store.loadCatalog()
    guard let current = latest.themes.first(where: { $0.identifier == themeID }) else {
      throw RimeFlowThemeError.missingTheme(theme.title)
    }
    let identity = try store.captureUserThemeIdentity(current)
    let result = try RimeFlowThemeBatchDeletionCoordinator(store: store).execute(
      targets: [(current, identity)],
      appliedThemeID: context.appliedThemeID,
      appliedLightSchemeID: context.appliedLightSchemeID,
      appliedDarkSchemeID: context.appliedDarkSchemeID,
      defaultThemeID: context.defaultThemeID,
      reload: {
        runtime.reloadAfterThemeChange(reloadDefault: false, reloadSquirrel: true)
      }
    )
    if result.deleted.isEmpty, let failure = result.failures.first {
      throw sharedUIError(failure.reason)
    }
    if let warning = deletionWarning(result) {
      presentWarning(warning)
    }
    return ["cancelled": false, "state": buildSnapshot()]
  }

  private func parseThemeEdits(_ params: [String: Any]) throws -> RimeFlowThemeEdits {
    guard let title = params["title"] as? String else {
      throw RimeFlowThemeError.invalidTitle
    }
    return RimeFlowThemeEdits(
      title: title,
      light: try parseSchemeEdits(params["light"], mode: "light"),
      dark: try parseSchemeEdits(params["dark"], mode: "dark")
    )
  }

  private func parseSchemeEdits(_ value: Any?, mode: String) throws -> RimeFlowThemeSchemeEdits {
    guard let dict = value as? [String: Any] else {
      throw RimeFlowThemeError.invalidThemeFile("\(mode) 配色数据无效")
    }
    func color(_ key: String, label: String) throws -> String {
      guard let raw = dict[key] as? String,
            let rimeColor = rimeColor(fromCSSHex: raw) else {
        throw RimeFlowThemeError.invalidColor("\(mode).\(label)")
      }
      return rimeColor
    }
    func metric(_ key: String, fallback: Int) -> Int {
      (dict[key] as? NSNumber)?.intValue ?? fallback
    }
    let edits = RimeFlowThemeSchemeEdits(
      background: try color("back", label: "back_color"),
      highlightedBackground: try color("accent", label: "hilited_candidate_back_color"),
      candidateText: try color("candidateText", label: "candidate_text_color"),
      highlightedCandidateText: try color(
        "selectedText",
        label: "hilited_candidate_text_color"
      ),
      border: try color("border", label: "border_color"),
      cornerRadius: clamp(metric("radius", fallback: 13), 0, 30),
      borderHeight: clamp(metric("borderHeight", fallback: 1), -20, 20),
      borderWidth: clamp(metric("borderWidth", fallback: 1), -20, 20),
      fontPoint: clamp(metric("fontPoint", fallback: 16), 8, 32)
    )
    try edits.validate(mode: mode)
    return edits
  }

  private func openThemeManager() -> [String: Any] {
    batchController?.close()
    let store = RimeFlowThemeRuntime.shared.store
    let controller = RimeFlowThemeBatchWindowController(
      store: store,
      contextProvider: {
        let catalog = store.loadCatalog()
        let active = RimeFlowThemeRuntime.shared.activeTheme(
          in: catalog,
          config: NSApp.squirrelAppDelegate.config
        )
        return RimeFlowThemeBatchWindowController.Context(
          appliedThemeID: active?.identifier,
          previewThemeID: active?.identifier,
          appliedLightSchemeID: active?.lightSchemeID,
          appliedDarkSchemeID: active?.darkSchemeID,
          defaultThemeID: store.openBuiltInDefault(in: catalog)?.identifier
        )
      },
      onCompleted: { [weak self] _ in
        self?.notifyRefresh()
      }
    )
    batchController = controller
    if let parent = view.window {
      controller.beginSheet(on: parent)
    } else {
      controller.showWindow(nil)
    }
    return ["opened": true]
  }

  private func openThemeFolder() throws -> [String: Any] {
    let directory = try RimeFlowThemeRuntime.shared.store.prepareThemesDirectory()
    NSWorkspace.shared.open(directory)
    return ["ok": true]
  }

  private func showAdvanced() {
    showingAdvanced = true
    webView.isHidden = true
    let page: RimeFlowAppearanceSettingsPage
    if let existing = advancedPage {
      page = existing
    } else {
      let created = RimeFlowAppearanceSettingsPage(onOpenDevices: {})
      created.onExitAdvanced = { [weak self] in
        self?.showSharedPage()
      }
      advancedPage = created
      root.addSubview(created.view)
      page = created
    }
    page.view.frame = root.bounds
    page.view.isHidden = false
    page.showAdvanced()
  }

  private func showSharedPage() {
    showingAdvanced = false
    advancedPage?.view.isHidden = true
    webView.isHidden = false
    focusWebView()
    notifyRefresh()
  }

  private func deletionWarning(_ result: RimeFlowThemeBatchDeleteResult) -> String? {
    var lines: [String] = []
    if !result.failures.isEmpty {
      lines.append(
        result.failures.prefix(3).map { "\($0.title)：\($0.reason)" }
          .joined(separator: "\n")
      )
    }
    if let configurationError = result.configurationError {
      lines.append("外观配置更新失败：\(configurationError)")
    }
    if result.reloadFailed {
      lines.append("皮肤配置已写入，但重新加载失败；请重新部署或重新打开客户端。")
    }
    return lines.isEmpty ? nil : lines.joined(separator: "\n\n")
  }

  private func presentWarning(_ message: String) {
    let alert = NSAlert()
    alert.alertStyle = .warning
    alert.messageText = "部分皮肤操作未完成"
    alert.informativeText = message
    alert.addButton(withTitle: "好")
    alert.runModal()
  }

  private func cssHex(_ value: String?) -> String? {
    guard let value, let components = RimeFlowColor.components(value) else {
      return nil
    }
    return String(
      format: "#%02x%02x%02x",
      components.red,
      components.green,
      components.blue
    )
  }

  private func rimeColor(fromCSSHex value: String) -> String? {
    var hex = value.trimmingCharacters(in: .whitespacesAndNewlines)
    if hex.hasPrefix("#") {
      hex.removeFirst()
    }
    guard hex.count == 6,
          let packed = UInt32(hex, radix: 16) else {
      return nil
    }
    let red = (packed >> 16) & 0xFF
    let green = (packed >> 8) & 0xFF
    let blue = packed & 0xFF
    return String(format: "0xFF%02X%02X%02X", blue, green, red)
  }

  private func contrastText(for hex: String) -> String {
    var value = hex
    if value.hasPrefix("#") {
      value.removeFirst()
    }
    guard value.count == 6, let packed = UInt32(value, radix: 16) else {
      return "#ffffff"
    }
    let red = Int((packed >> 16) & 0xFF)
    let green = Int((packed >> 8) & 0xFF)
    let blue = Int(packed & 0xFF)
    return Double(red) * 0.3 + Double(green) * 0.59 + Double(blue) * 0.11 > 151
      ? "#151721"
      : "#ffffff"
  }

  private func clamp(_ value: Int, _ lower: Int, _ upper: Int) -> Int {
    min(upper, max(lower, value))
  }

  private func sharedUIError(_ message: String) -> NSError {
    NSError(
      domain: "io.github.tianwening.inputmethod.RimeFlow.settings-ui",
      code: 1,
      userInfo: [NSLocalizedDescriptionKey: message]
    )
  }
}

extension RimeFlowSharedSettingsPage: WKNavigationDelegate {
  func webView(
    _ webView: WKWebView,
    decidePolicyFor navigationAction: WKNavigationAction,
    decisionHandler: @escaping (WKNavigationActionPolicy) -> Void
  ) {
    let scheme = navigationAction.request.url?.scheme?.lowercased()
    decisionHandler(scheme == nil || scheme == "about" ? .allow : .cancel)
  }

  func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
    isPageLoaded = true
  }

  func webView(
    _ webView: WKWebView,
    didFailProvisionalNavigation navigation: WKNavigation!,
    withError error: Error
  ) {
    NSLog("RimeFlow shared settings page failed: %@", error.localizedDescription)
  }
}
