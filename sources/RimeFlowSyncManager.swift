import Foundation

struct RimeFlowClipboardHistoryItem: Equatable {
  let messageID: String
  let senderDisplayName: String
  let text: String
  let receivedAt: Date
}

struct RimeFlowSyncSnapshot {
  let isCoreAvailable: Bool
  let status: RimeFlowClientStatus?
  let peers: [RimeFlowPeerDevice]
  let history: [RimeFlowClipboardHistoryItem]
  let lastError: String?
  let isWebSocketConnected: Bool

  var isConfigured: Bool {
    guard let status else { return false }
    return status.deviceID != nil && !status.serverURL.isEmpty && !status.groupID.isEmpty
  }

  var statusSummary: String {
    if !isCoreAvailable {
      return "同步核心未就绪"
    }
    guard let status else {
      return "未配对"
    }
    if status.fatalAuthError {
      return "认证已失效（设备可能已撤销）"
    }
    if !isConfigured {
      return "未配对"
    }
    if isWebSocketConnected || status.phase == "ready" {
      return "已连接（\(status.peerCount) 台设备）"
    }
    if status.phase == "connecting" {
      return "连接中…"
    }
    return "未连接"
  }
}

private final class RimeFlowNoRedirectDelegate: NSObject, URLSessionTaskDelegate {
  func urlSession(
    _ session: URLSession,
    task: URLSessionTask,
    willPerformHTTPRedirection response: HTTPURLResponse,
    newRequest request: URLRequest,
    completionHandler: @escaping (URLRequest?) -> Void
  ) {
    completionHandler(nil)
  }
}

final class RimeFlowSyncManager: NSObject {
  static let shared = RimeFlowSyncManager()
  static let stateDidChangeNotification = Notification.Name("RimeFlowSyncStateDidChangeNotification")

  private let workerQueue = DispatchQueue(label: "io.github.tianwening.rimeflow.sync.worker", qos: .utility)
  private let snapshotLock = NSLock()
  private let stateStore: RimeFlowStateStore
  private let clipboard: RimeFlowClipboardBridge
  private let libraryPath: String?
  private let pollIntervalSeconds: TimeInterval
  private let maxHistoryCount = 20

  private let redirectDelegate = RimeFlowNoRedirectDelegate()
  private lazy var httpSession: URLSession = {
    let config = URLSessionConfiguration.ephemeral
    config.timeoutIntervalForRequest = 15
    config.timeoutIntervalForResource = 30
    config.waitsForConnectivity = false
    return URLSession(configuration: config, delegate: redirectDelegate, delegateQueue: nil)
  }()

  private lazy var wsSession: URLSession = {
    let config = URLSessionConfiguration.ephemeral
    config.timeoutIntervalForRequest = 30
    return URLSession(configuration: config, delegate: nil, delegateQueue: nil)
  }()

  private var library: RimeFlowCoreLibrary?
  private var client: RimeFlowClientHandle?
  private var webSocketTask: URLSessionWebSocketTask?
  private var reconnectWorkItem: DispatchWorkItem?
  private var clipboardTimer: DispatchSourceTimer?
  private var pingTimer: DispatchSourceTimer?
  private var isStarted = false
  private var isWebSocketConnected = false
  private var lastObservedChangeCount: Int = -1
  private var suppressedChangeCounts: Set<Int> = []
  private var history: [RimeFlowClipboardHistoryItem] = []
  private var cachedPeers: [RimeFlowPeerDevice] = []
  private var lastError: String?
  private var cachedSnapshot = RimeFlowSyncSnapshot(
    isCoreAvailable: false,
    status: nil,
    peers: [],
    history: [],
    lastError: nil,
    isWebSocketConnected: false
  )

  var onIncomingClipboard: ((RimeFlowIncomingClipboard) -> Void)?

  init(
    stateStore: RimeFlowStateStore = RimeFlowKeychainStore(),
    clipboard: RimeFlowClipboardBridge = NSPasteboardClipboardBridge(),
    libraryPath: String? = nil,
    pollIntervalSeconds: TimeInterval = 0.75
  ) {
    self.stateStore = stateStore
    self.clipboard = clipboard
    self.libraryPath = libraryPath
    self.pollIntervalSeconds = pollIntervalSeconds
    super.init()
  }

  func snapshot() -> RimeFlowSyncSnapshot {
    snapshotLock.lock()
    defer { snapshotLock.unlock() }
    return cachedSnapshot
  }

  func startIfConfigured() {
    workerQueue.async { [weak self] in
      guard let self else { return }
      self.ensureClientLoaded()
      self.isStarted = true
      self.lastObservedChangeCount = self.clipboard.currentChangeCount()
      self.startClipboardPollingLocked()
      guard let client = self.client,
            let status = try? client.status(),
            status.deviceID != nil,
            !status.serverURL.isEmpty,
            !status.groupID.isEmpty,
            !status.fatalAuthError else {
        self.publishSnapshotLocked()
        return
      }
      self.connectWebSocketLocked()
      self.publishSnapshotLocked()
    }
  }

  func refreshAfterDeploy() {
    workerQueue.async { [weak self] in
      guard let self else { return }
      self.ensureClientLoaded()
      if self.isStarted && self.webSocketTask == nil {
        if let status = try? self.client?.status(),
           status.deviceID != nil,
           !status.serverURL.isEmpty,
           !status.groupID.isEmpty,
           !status.fatalAuthError {
          self.connectWebSocketLocked()
        }
      }
      self.publishSnapshotLocked()
    }
  }

  func stop() {
    workerQueue.async { [weak self] in
      guard let self else { return }
      self.isStarted = false
      self.stopClipboardPollingLocked()
      self.stopPingTimerLocked()
      self.reconnectWorkItem?.cancel()
      self.reconnectWorkItem = nil
      self.closeWebSocketLocked(code: .goingAway)
      _ = try? self.client?.stop()
      self.isWebSocketConnected = false
      self.publishSnapshotLocked()
    }
  }

  func reconnectNow() {
    workerQueue.async { [weak self] in
      guard let self else { return }
      self.ensureClientLoaded()
      self.reconnectWorkItem?.cancel()
      self.reconnectWorkItem = nil
      self.closeWebSocketLocked(code: .goingAway)
      self.isStarted = true
      self.startClipboardPollingLocked()
      self.connectWebSocketLocked()
      self.publishSnapshotLocked()
    }
  }

  func setOptions(syncClipboard: Bool? = nil, autoWrite: Bool? = nil, completion: ((Result<RimeFlowClientStatus, Error>) -> Void)? = nil) {
    workerQueue.async { [weak self] in
      guard let self else { return }
      do {
        let client = try self.requireClientLocked()
        let updated = try client.setOptions(syncClipboard: syncClipboard, autoWrite: autoWrite)
        try self.persistStateLocked(client)
        self.publishSnapshotLocked()
        self.deliver(completion, .success(updated))
      } catch {
        self.lastError = error.localizedDescription
        self.publishSnapshotLocked()
        self.deliver(completion, .failure(error))
      }
    }
  }

  func copyHistoryItem(_ item: RimeFlowClipboardHistoryItem) {
    workerQueue.async { [weak self] in
      guard let self else { return }
      if let client = self.client {
        _ = try? client.recordRemoteWrite(text: item.text, nowUnixMs: Self.nowUnixMs())
      }
      let newCount = self.clipboard.writeString(item.text)
      self.lastObservedChangeCount = newCount
    }
  }

  func copySensitiveLocalString(_ text: String) {
    let newCount = clipboard.writeString(text)
    snapshotLock.lock()
    suppressedChangeCounts.insert(newCount)
    snapshotLock.unlock()
  }

  func pollClipboardOnceForTesting(completion: (() -> Void)? = nil) {
    workerQueue.async { [weak self] in
      self?.checkClipboardChangeLocked()
      if let completion {
        DispatchQueue.main.async(execute: completion)
      }
    }
  }

  func registerIfNeededAndCreateInvite(
    serverURL: String,
    displayName: String = Host.current().localizedName ?? ProcessInfo.processInfo.hostName,
    completion: @escaping (Result<(invite: RimeFlowInviteBundle, uri: String, serverURL: String), Error>) -> Void
  ) {
    workerQueue.async { [weak self] in
      guard let self else { return }
      do {
        let normalizedServer = serverURL.trimmingCharacters(in: .whitespacesAndNewlines).trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        let client = try self.requireClientLocked()
        let currentStatus = try client.status()
        let needsRegister = currentStatus.deviceID == nil
          || currentStatus.groupID.isEmpty
          || currentStatus.fatalAuthError
          || (!normalizedServer.isEmpty && currentStatus.serverURL != normalizedServer)

        if needsRegister {
          let (identityJSON, registerReq) = try client.prepareRegister(
            serverURL: normalizedServer,
            displayName: displayName,
            platform: "macos"
          )
          let (statusCode, body) = try self.executeHTTPSync(registerReq)
          _ = try client.applyRegister(identityJSON: identityJSON, status: statusCode, body: body)
          try self.persistStateLocked(client)
        }

        let effectiveServer = try client.status().serverURL
        let (invite, inviteReq) = try client.prepareCreateInvite(nowUnixMs: Self.nowUnixMs(), ttlMs: 0)
        let (inviteStatus, inviteBody) = try self.executeHTTPSync(inviteReq)
        guard (200..<300).contains(inviteStatus) else {
          self.recordHTTPStatusIfFatalLocked(status: inviteStatus, body: inviteBody)
          throw RimeFlowSyncError.httpStatus(Int(inviteStatus), Self.extractErrorCode(from: inviteBody))
        }

        try self.persistStateLocked(client)
        let uri = RimeFlowParsedInviteURI.buildURI(serverURL: effectiveServer, invite: invite)
        self.lastError = nil
        if self.isStarted && self.webSocketTask == nil {
          self.connectWebSocketLocked()
        }
        self.publishSnapshotLocked()
        self.deliver(completion, .success((invite, uri, effectiveServer)))
      } catch {
        self.lastError = error.localizedDescription
        self.publishSnapshotLocked()
        self.deliver(completion, .failure(error))
      }
    }
  }

  func listPairingRequests(inviteID: String, completion: @escaping (Result<[RimeFlowPairingRequest], Error>) -> Void) {
    workerQueue.async { [weak self] in
      guard let self else { return }
      do {
        let client = try self.requireClientLocked()
        let request = try client.prepareListPairingRequests(inviteID: inviteID)
        let (status, body) = try self.executeHTTPSync(request)
        let rows = try client.parsePairingRequests(status: status, body: body)
        self.deliver(completion, .success(rows))
      } catch {
        self.deliver(completion, .failure(error))
      }
    }
  }

  func confirmPairingRequest(
    inviteID: String,
    request: RimeFlowPairingRequest,
    completion: @escaping (Result<[RimeFlowPeerDevice], Error>) -> Void
  ) {
    workerQueue.async { [weak self] in
      guard let self else { return }
      do {
        let client = try self.requireClientLocked()
        let confirmReq = try client.prepareConfirmRequest(
          inviteID: inviteID,
          requestID: request.requestID,
          joinPayload: request.joinPayload,
          nowUnixMs: Self.nowUnixMs()
        )
        let (status, body) = try self.executeHTTPSync(confirmReq)
        guard (200..<300).contains(status) else {
          self.recordHTTPStatusIfFatalLocked(status: status, body: body)
          throw RimeFlowSyncError.httpStatus(Int(status), Self.extractErrorCode(from: body))
        }
        let peers = try self.refreshPeersLocked(client)
        try self.persistStateLocked(client)
        if self.isStarted && self.webSocketTask == nil {
          self.connectWebSocketLocked()
        }
        self.lastError = nil
        self.publishSnapshotLocked()
        self.deliver(completion, .success(peers))
      } catch {
        self.lastError = error.localizedDescription
        self.publishSnapshotLocked()
        self.deliver(completion, .failure(error))
      }
    }
  }

  func submitJoinInvite(
    inviteURI: String,
    displayName: String = Host.current().localizedName ?? ProcessInfo.processInfo.hostName,
    completion: @escaping (Result<(attempt: RimeFlowJoinAttempt, ownPublicKey: String), Error>) -> Void
  ) {
    workerQueue.async { [weak self] in
      guard let self else { return }
      do {
        let parsed = try RimeFlowParsedInviteURI.parse(inviteURI)
        let client = try self.requireClientLocked()
        let (identityJSON, publicKey) = try client.library.generateIdentityJSON(displayName: displayName, platform: "macos")
        let joinReq = try client.prepareJoinInvite(
          serverURL: parsed.serverURL,
          identityJSON: identityJSON,
          inviteID: parsed.inviteID,
          inviteSecret: parsed.inviteSecret,
          invitePayload: parsed.invitePayload,
          nowUnixMs: Self.nowUnixMs()
        )
        let (status, body) = try self.executeHTTPSync(joinReq)
        let attempt = try client.applyJoin(
          inviteID: parsed.inviteID,
          invitePayload: parsed.invitePayload,
          status: status,
          body: body
        )
        self.deliver(completion, .success((attempt, publicKey)))
      } catch {
        self.lastError = error.localizedDescription
        self.publishSnapshotLocked()
        self.deliver(completion, .failure(error))
      }
    }
  }

  func pollJoinStatus(
    attempt: RimeFlowJoinAttempt,
    completion: @escaping (Result<RimeFlowJoinPollOutcome, Error>) -> Void
  ) {
    workerQueue.async { [weak self] in
      guard let self else { return }
      do {
        let client = try self.requireClientLocked()
        let req = try client.preparePollJoinStatus(attempt: attempt)
        let (status, body) = try self.executeHTTPSync(req)
        let outcome = try client.applyJoinStatus(attempt: attempt, status: status, body: body)
        if case .confirmed = outcome {
          _ = try? self.refreshPeersLocked(client)
          try self.persistStateLocked(client)
          self.isStarted = true
          self.lastObservedChangeCount = self.clipboard.currentChangeCount()
          self.startClipboardPollingLocked()
          self.connectWebSocketLocked()
          self.lastError = nil
          self.publishSnapshotLocked()
        }
        self.deliver(completion, .success(outcome))
      } catch {
        self.deliver(completion, .failure(error))
      }
    }
  }

  func refreshDevices(completion: ((Result<[RimeFlowPeerDevice], Error>) -> Void)? = nil) {
    workerQueue.async { [weak self] in
      guard let self else { return }
      do {
        let client = try self.requireClientLocked()
        let peers = try self.refreshPeersLocked(client)
        try self.persistStateLocked(client)
        self.publishSnapshotLocked()
        self.deliver(completion, .success(peers))
      } catch {
        self.lastError = error.localizedDescription
        self.publishSnapshotLocked()
        self.deliver(completion, .failure(error))
      }
    }
  }

  func revokeDevice(deviceID: String, completion: ((Result<UInt64, Error>) -> Void)? = nil) {
    workerQueue.async { [weak self] in
      guard let self else { return }
      do {
        let client = try self.requireClientLocked()
        let req = try client.prepareRevokeDevice(targetDeviceID: deviceID)
        let (status, body) = try self.executeHTTPSync(req)
        if status == 401 || status == 403 {
          self.recordHTTPStatusIfFatalLocked(status: status, body: body)
        }
        let epoch = try client.applyRevoke(targetDeviceID: deviceID, status: status, body: body)
        _ = try? self.refreshPeersLocked(client)
        try self.persistStateLocked(client)
        self.publishSnapshotLocked()
        self.deliver(completion, .success(epoch))
      } catch {
        self.lastError = error.localizedDescription
        self.publishSnapshotLocked()
        self.deliver(completion, .failure(error))
      }
    }
  }

  func resetLocalPairingState(completion: ((Result<Void, Error>) -> Void)? = nil) {
    workerQueue.async { [weak self] in
      guard let self else { return }
      do {
        self.closeWebSocketLocked(code: .goingAway)
        self.reconnectWorkItem?.cancel()
        self.reconnectWorkItem = nil
        try self.stateStore.clearState()
        if let library = self.library {
          self.client = try RimeFlowClientHandle(library: library, stateJSON: "")
        } else {
          self.client = nil
        }
        self.cachedPeers = []
        self.history = []
        self.lastError = nil
        self.isWebSocketConnected = false
        self.publishSnapshotLocked()
        self.deliver(completion, .success(()))
      } catch {
        self.deliver(completion, .failure(error))
      }
    }
  }

  func fetchPendingHTTP(completion: ((Result<[RimeFlowIncomingClipboard], Error>) -> Void)? = nil) {
    workerQueue.async { [weak self] in
      guard let self else { return }
      do {
        let client = try self.requireClientLocked()
        let items = try self.fetchPendingHTTPLocked(client: client, limit: 50)
        self.publishSnapshotLocked()
        self.deliver(completion, .success(items))
      } catch {
        self.deliver(completion, .failure(error))
      }
    }
  }

  // MARK: - Internal workerQueue helpers

  private func ensureClientLoaded() {
    if client != nil {
      return
    }
    do {
      let loadedLibrary = try library ?? RimeFlowCoreLibrary(libraryPath: libraryPath)
      self.library = loadedLibrary
      let persistedJSON = stateStore.loadStateJSON() ?? ""
      let handle = try RimeFlowClientHandle(library: loadedLibrary, stateJSON: persistedJSON)
      self.client = handle
      self.cachedPeers = (try? handle.exportPeers()) ?? []
      self.lastError = nil
    } catch {
      self.lastError = error.localizedDescription
    }
  }

  private func requireClientLocked() throws -> RimeFlowClientHandle {
    ensureClientLoaded()
    guard let client else {
      throw RimeFlowSyncError.libraryNotFound
    }
    return client
  }

  private func persistStateLocked(_ client: RimeFlowClientHandle) throws {
    let stateJSON = try client.exportStateJSON()
    try stateStore.saveStateJSON(stateJSON)
    cachedPeers = (try? client.exportPeers()) ?? cachedPeers
  }

  private func refreshPeersLocked(_ client: RimeFlowClientHandle) throws -> [RimeFlowPeerDevice] {
    let req = try client.prepareListDevices()
    let (status, body) = try executeHTTPSync(req)
    if status == 401 || status == 403 {
      recordHTTPStatusIfFatalLocked(status: status, body: body)
    }
    let peers = try client.applyDevices(status: status, body: body)
    cachedPeers = peers
    return peers
  }

  private func connectWebSocketLocked() {
    guard isStarted, let client else { return }
    reconnectWorkItem?.cancel()
    reconnectWorkItem = nil
    closeWebSocketLocked(code: .goingAway)

    do {
      let (wsURLString, helloFrame) = try client.start()
      guard let url = URL(string: wsURLString) else {
        throw RimeFlowSyncError.coreError("invalid_ws_url")
      }
      let task = wsSession.webSocketTask(with: url)
      self.webSocketTask = task
      task.resume()
      sendWSFrameLocked(helloFrame, on: task)
      receiveNextWSMessageLocked(on: task)
      startPingTimerLocked()
      publishSnapshotLocked()
    } catch {
      lastError = error.localizedDescription
      scheduleReconnectFromClientLocked()
      publishSnapshotLocked()
    }
  }

  private func closeWebSocketLocked(code: URLSessionWebSocketTask.CloseCode) {
    stopPingTimerLocked()
    if let task = webSocketTask {
      webSocketTask = nil
      task.cancel(with: code, reason: nil)
    }
    isWebSocketConnected = false
  }

  private func sendWSFrameLocked(_ frame: String, on task: URLSessionWebSocketTask) {
    task.send(.string(frame)) { [weak self] error in
      guard let self, error != nil else { return }
      self.workerQueue.async {
        guard self.webSocketTask === task else { return }
        self.handleWSDisconnectLocked()
      }
    }
  }

  private func receiveNextWSMessageLocked(on task: URLSessionWebSocketTask) {
    task.receive { [weak self] result in
      guard let self else { return }
      self.workerQueue.async {
        guard self.webSocketTask === task else { return }
        switch result {
        case .success(let message):
          switch message {
          case .string(let text):
            self.handleInboundWSFrameLocked(text, on: task)
          case .data(let data):
            if let text = String(data: data, encoding: .utf8) {
              self.handleInboundWSFrameLocked(text, on: task)
            }
          @unknown default:
            break
          }
          if self.webSocketTask === task {
            self.receiveNextWSMessageLocked(on: task)
          }
        case .failure:
          self.handleWSDisconnectLocked()
        }
      }
    }
  }

  private func handleInboundWSFrameLocked(_ frame: String, on task: URLSessionWebSocketTask) {
    guard let client else { return }
    do {
      let previousStatus = try? client.status()
      let actions = try client.handleWSFrame(frame, nowUnixMs: Self.nowUnixMs())
      let currentStatus = try? client.status()
      let becameReady = previousStatus?.phase != "ready" && currentStatus?.phase == "ready"
      if let currentStatus, currentStatus.phase == "ready" {
        isWebSocketConnected = true
        lastError = nil
      }
      var shouldPersist = false
      if let previousStatus, let currentStatus,
         currentStatus.cursor != previousStatus.cursor || currentStatus.groupEpoch != previousStatus.groupEpoch {
        shouldPersist = true
      }
      for action in actions {
        switch action {
        case .sendFrame(let outbound):
          sendWSFrameLocked(outbound, on: task)
        case .fetchPending(let after, let limit):
          if let pendingFrame = try? client.wsPendingFrame(after: after, limit: limit) {
            sendWSFrameLocked(pendingFrame, on: task)
          }
        case .refreshPeers:
          let previousFingerprints = Set(cachedPeers.map { "\($0.deviceID):\($0.status):\($0.ed25519PublicKey)" })
          if let updatedPeers = try? refreshPeersLocked(client) {
            let updatedFingerprints = Set(updatedPeers.map { "\($0.deviceID):\($0.status):\($0.ed25519PublicKey)" })
            if updatedFingerprints != previousFingerprints {
              let cursor = (try? client.status().cursor) ?? 0
              if let pendingFrame = try? client.wsPendingFrame(after: cursor, limit: 100) {
                sendWSFrameLocked(pendingFrame, on: task)
              }
            }
          }
          shouldPersist = true
        case .emitClipboard(let incoming):
          handleIncomingClipboardLocked(incoming, client: client)
          shouldPersist = true
        case .ack(let sequence):
          if let ackFrame = try? client.wsAckFrame(serverSequence: sequence) {
            sendWSFrameLocked(ackFrame, on: task)
          }
          shouldPersist = true
        case .fatalAuth(let code):
          lastError = "认证已失效: \(code)"
          closeWebSocketLocked(code: .policyViolation)
          shouldPersist = true
        case .close(let code, _):
          let closeCode = URLSessionWebSocketTask.CloseCode(rawValue: Int(code)) ?? .normalClosure
          closeWebSocketLocked(code: closeCode)
        case .scheduleReconnect(let delayMs):
          scheduleReconnectLocked(delayMs: delayMs)
        case .serverError(let code):
          lastError = "服务端错误: \(code)"
        }
      }
      if shouldPersist {
        try? persistStateLocked(client)
      }
      publishSnapshotLocked()
      if becameReady {
        flushOutboxLocked(client)
      }
    } catch {
      lastError = error.localizedDescription
      publishSnapshotLocked()
    }
  }

  private func handleWSDisconnectLocked() {
    closeWebSocketLocked(code: .goingAway)
    scheduleReconnectFromClientLocked()
    publishSnapshotLocked()
  }

  private func scheduleReconnectFromClientLocked() {
    guard isStarted, let client else { return }
    if let delayMs = try? client.wsDisconnectedDelayMs() {
      scheduleReconnectLocked(delayMs: delayMs)
    }
  }

  private func scheduleReconnectLocked(delayMs: UInt64) {
    guard isStarted else { return }
    reconnectWorkItem?.cancel()
    let workItem = DispatchWorkItem { [weak self] in
      self?.connectWebSocketLocked()
    }
    reconnectWorkItem = workItem
    let interval = Double(delayMs) / 1000.0
    workerQueue.asyncAfter(deadline: .now() + interval, execute: workItem)
  }

  private func startPingTimerLocked() {
    stopPingTimerLocked()
    let timer = DispatchSource.makeTimerSource(queue: workerQueue)
    timer.schedule(deadline: .now() + 25, repeating: 25)
    timer.setEventHandler { [weak self] in
      guard let self, let task = self.webSocketTask, let client = self.client else { return }
      if let pingFrame = try? client.wsPingFrame() {
        self.sendWSFrameLocked(pingFrame, on: task)
      }
    }
    timer.resume()
    pingTimer = timer
  }

  private func stopPingTimerLocked() {
    pingTimer?.cancel()
    pingTimer = nil
  }

  private func startClipboardPollingLocked() {
    stopClipboardPollingLocked()
    let timer = DispatchSource.makeTimerSource(queue: workerQueue)
    timer.schedule(deadline: .now() + pollIntervalSeconds, repeating: pollIntervalSeconds)
    timer.setEventHandler { [weak self] in
      self?.checkClipboardChangeLocked()
    }
    timer.resume()
    clipboardTimer = timer
  }

  private func stopClipboardPollingLocked() {
    clipboardTimer?.cancel()
    clipboardTimer = nil
  }

  private func checkClipboardChangeLocked() {
    guard isStarted, let client else { return }
    let currentCount = clipboard.currentChangeCount()
    if lastObservedChangeCount < 0 {
      lastObservedChangeCount = currentCount
      return
    }
    guard currentCount != lastObservedChangeCount else {
      return
    }
    lastObservedChangeCount = currentCount

    snapshotLock.lock()
    let isSuppressed = suppressedChangeCounts.contains(currentCount)
    suppressedChangeCounts = suppressedChangeCounts.filter { $0 > currentCount }
    snapshotLock.unlock()
    if isSuppressed {
      return
    }

    guard let status = try? client.status(),
          status.deviceID != nil,
          !status.groupID.isEmpty,
          !status.fatalAuthError,
          status.syncClipboard else {
      return
    }

    guard let text = clipboard.readString(), !text.isEmpty else {
      return
    }
    let sourceApp = clipboard.frontmostBundleIdentifier()
    do {
      let queued = try client.queueClipboardSend(
        text: text,
        nowUnixMs: Self.nowUnixMs(),
        sourceApp: sourceApp
      )
      guard !queued.isEmpty else {
        return
      }
      try? persistStateLocked(client)
      flushOutboxLocked(client)
    } catch RimeFlowSyncError.coreError("no_active_peers") {
      return
    } catch RimeFlowSyncError.coreError("not_configured") {
      return
    } catch {
      lastError = error.localizedDescription
      publishSnapshotLocked()
    }
  }

  private func flushOutboxLocked(_ client: RimeFlowClientHandle) {
    guard (try? client.status().fatalAuthError) != true else {
      return
    }
    let items: [RimeFlowOutboxRequest]
    do {
      items = try client.prepareOutboxFlush()
    } catch RimeFlowSyncError.coreError("auth_revoked") {
      lastError = "认证已失效，请重新配对"
      closeWebSocketLocked(code: .policyViolation)
      try? persistStateLocked(client)
      publishSnapshotLocked()
      return
    } catch {
      return
    }
    guard !items.isEmpty else {
      return
    }
    var changedState = false
    var sentAny = false
    var encounteredFailure = false
    for item in items {
      do {
        let (status, body) = try executeHTTPSync(item.request)
        let outcome = try client.applyOutboxResponse(messageID: item.messageID, status: status, body: body)
        if outcome.removed {
          changedState = true
        }
        if (200..<300).contains(status) {
          sentAny = true
        } else if outcome.retryable {
          encounteredFailure = true
          lastError = RimeFlowSyncError.httpStatus(Int(status), outcome.error ?? "request_failed").localizedDescription
          break
        } else if let errorCode = outcome.error {
          lastError = RimeFlowSyncError.httpStatus(Int(status), errorCode).localizedDescription
        }
      } catch RimeFlowSyncError.coreError("auth_revoked") {
        lastError = "认证已失效，请重新配对"
        closeWebSocketLocked(code: .policyViolation)
        changedState = true
        encounteredFailure = true
        break
      } catch {
        encounteredFailure = true
        lastError = error.localizedDescription
        break
      }
    }
    if changedState {
      try? persistStateLocked(client)
    }
    if sentAny, !encounteredFailure, (try? client.status().fatalAuthError) != true {
      lastError = nil
    }
    publishSnapshotLocked()
  }

  private func handleIncomingClipboardLocked(_ incoming: RimeFlowIncomingClipboard, client: RimeFlowClientHandle) {
    let item = RimeFlowClipboardHistoryItem(
      messageID: incoming.messageID,
      senderDisplayName: incoming.senderDisplayName.isEmpty ? incoming.senderDeviceID : incoming.senderDisplayName,
      text: incoming.payload.text,
      receivedAt: Date()
    )
    history.removeAll { $0.messageID == item.messageID }
    history.insert(item, at: 0)
    if history.count > maxHistoryCount {
      history.removeLast(history.count - maxHistoryCount)
    }

    if incoming.shouldAutoWrite {
      _ = try? client.recordRemoteWrite(text: incoming.payload.text, nowUnixMs: Self.nowUnixMs())
      let newCount = clipboard.writeString(incoming.payload.text)
      lastObservedChangeCount = newCount
    }

    if let callback = onIncomingClipboard {
      DispatchQueue.main.async {
        callback(incoming)
      }
    }
  }

  private func fetchPendingHTTPLocked(client: RimeFlowClientHandle, limit: UInt32, allowRefreshRetry: Bool = true) throws -> [RimeFlowIncomingClipboard] {
    let req = try client.preparePending(limit: limit)
    let (status, body) = try executeHTTPSync(req)
    let batch = try client.processPending(status: status, body: body, nowUnixMs: Self.nowUnixMs())
    for item in batch.clipboards {
      handleIncomingClipboardLocked(item, client: client)
    }
    if batch.needsPeerRefresh {
      let previousFingerprints = Set(cachedPeers.map { "\($0.deviceID):\($0.status):\($0.ed25519PublicKey)" })
      if let updatedPeers = try? refreshPeersLocked(client), allowRefreshRetry {
        let updatedFingerprints = Set(updatedPeers.map { "\($0.deviceID):\($0.status):\($0.ed25519PublicKey)" })
        if updatedFingerprints != previousFingerprints {
          let retried = try fetchPendingHTTPLocked(client: client, limit: limit, allowRefreshRetry: false)
          return batch.clipboards + retried
        }
      }
    }
    if let ackSeq = batch.ackSequence {
      let ackReq = try client.prepareAck(serverSequence: ackSeq)
      let (ackStatus, ackBody) = try executeHTTPSync(ackReq)
      _ = try client.applyAck(status: ackStatus, body: ackBody)
    }
    try persistStateLocked(client)
    return batch.clipboards
  }

  private func executeHTTPSync(_ spec: RimeFlowHTTPRequestSpec) throws -> (UInt16, String) {
    guard let url = URL(string: spec.url) else {
      throw RimeFlowSyncError.httpTransport("invalid_url")
    }
    var request = URLRequest(url: url)
    request.httpMethod = spec.method
    for pair in spec.headers where pair.count == 2 {
      request.setValue(pair[1], forHTTPHeaderField: pair[0])
    }
    if let body = spec.body {
      request.httpBody = body.data(using: .utf8)
    }

    let semaphore = DispatchSemaphore(value: 0)
    var resultTuple: Result<(UInt16, String), Error> = .failure(RimeFlowSyncError.httpTransport("timeout"))
    let task = httpSession.dataTask(with: request) { data, response, error in
      defer { semaphore.signal() }
      if let error {
        resultTuple = .failure(RimeFlowSyncError.httpTransport(error.localizedDescription))
        return
      }
      guard let httpResponse = response as? HTTPURLResponse else {
        resultTuple = .failure(RimeFlowSyncError.httpTransport("non_http_response"))
        return
      }
      let bodyText = data.flatMap { String(data: $0, encoding: .utf8) } ?? ""
      resultTuple = .success((UInt16(httpResponse.statusCode), bodyText))
    }
    task.resume()
    if semaphore.wait(timeout: .now() + 20) == .timedOut {
      task.cancel()
      throw RimeFlowSyncError.httpTransport("timeout")
    }
    return try resultTuple.get()
  }

  private func recordHTTPStatusIfFatalLocked(status: UInt16, body: String) {
    guard let client else { return }
    let code = Self.extractErrorCode(from: body)
    if let fatal = try? client.handleHTTPError(status: status, errorCode: code), fatal {
      closeWebSocketLocked(code: .policyViolation)
      try? persistStateLocked(client)
      lastError = "认证已失效: \(code)"
    }
  }

  private func publishSnapshotLocked() {
    let currentStatus = try? client?.status()
    let snap = RimeFlowSyncSnapshot(
      isCoreAvailable: library != nil && client != nil,
      status: currentStatus,
      peers: cachedPeers,
      history: history,
      lastError: lastError,
      isWebSocketConnected: isWebSocketConnected
    )
    snapshotLock.lock()
    cachedSnapshot = snap
    snapshotLock.unlock()
    DispatchQueue.main.async {
      NotificationCenter.default.post(name: Self.stateDidChangeNotification, object: self)
    }
  }

  private func deliver<T>(_ completion: ((Result<T, Error>) -> Void)?, _ result: Result<T, Error>) {
    guard let completion else { return }
    DispatchQueue.main.async {
      completion(result)
    }
  }

  private static func nowUnixMs() -> Int64 {
    Int64(Date().timeIntervalSince1970 * 1000.0)
  }

  private static func extractErrorCode(from body: String) -> String {
    guard let data = body.data(using: .utf8),
          let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
          let code = object["error"] as? String else {
      return "request_failed"
    }
    return code
  }
}
