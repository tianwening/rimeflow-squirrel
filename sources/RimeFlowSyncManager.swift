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
  let directPeerCount: Int

  var isConfigured: Bool {
    guard let status else { return false }
    return status.deviceID != nil && !status.groupID.isEmpty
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
    if !status.syncClipboard {
      return "同步已关闭"
    }
    if directPeerCount > 0 {
      return "局域网直连（\(directPeerCount) 台设备）"
    }
    let hasRelay = !status.serverURL.isEmpty
    if hasRelay && (isWebSocketConnected || status.phase == "ready") {
      return "已通过自建中继（\(status.peerCount) 台设备）"
    }
    if hasRelay && status.phase == "connecting" {
      return "正在连接自建中继…"
    }
    if !hasRelay {
      return "等待同一 Wi-Fi 下的设备"
    }
    return "等待局域网直连或自建中继"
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
  private var directPollTimer: DispatchSourceTimer?
  private var isStarted = false
  private var isWebSocketConnected = false
  private var isDirectRunning = false
  private var directPeerIDs: Set<String> = []
  private var lastSentRosterJSON: String?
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
    isWebSocketConnected: false,
    directPeerCount: 0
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
            !status.groupID.isEmpty,
            !status.fatalAuthError else {
        self.publishSnapshotLocked()
        return
      }
      if status.syncClipboard {
        if !status.serverURL.isEmpty {
          self.syncGroupRosterIfOwnerLocked(client)
          self.connectWebSocketLocked()
        }
        self.ensureDirectStartedLocked(client)
      }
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
           !status.groupID.isEmpty,
           !status.fatalAuthError,
           status.syncClipboard {
          if let client = self.client {
            self.syncGroupRosterIfOwnerLocked(client)
            self.ensureDirectStartedLocked(client)
            if !status.serverURL.isEmpty {
              self.connectWebSocketLocked()
            }
          }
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
      self.stopDirectLocked(self.client)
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
      guard let client = self.client,
            let status = try? client.status(),
            status.syncClipboard,
            status.deviceID != nil,
            !status.groupID.isEmpty,
            !status.fatalAuthError else {
        self.publishSnapshotLocked()
        return
      }
      if !status.serverURL.isEmpty {
        self.syncGroupRosterIfOwnerLocked(client)
        self.connectWebSocketLocked()
      }
      self.ensureDirectStartedLocked(client)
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
        if syncClipboard == false {
          self.reconnectWorkItem?.cancel()
          self.reconnectWorkItem = nil
          self.closeWebSocketLocked(code: .goingAway)
          self.stopDirectLocked(client)
          _ = try? client.stop()
          self.isWebSocketConnected = false
        } else if syncClipboard == true,
                  self.isStarted,
                  self.webSocketTask == nil,
                  updated.deviceID != nil,
                  !updated.groupID.isEmpty,
                  !updated.fatalAuthError,
                  updated.syncClipboard {
          if !updated.serverURL.isEmpty {
            self.syncGroupRosterIfOwnerLocked(client)
            self.connectWebSocketLocked()
          }
          self.ensureDirectStartedLocked(client)
        }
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
        if self.isStarted && self.webSocketTask == nil,
           (try? client.status().syncClipboard) == true {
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
        if self.isStarted && self.webSocketTask == nil,
           (try? client.status().syncClipboard) == true {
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
          let status = try? client.status()
          if status?.syncClipboard == true, status?.serverURL.isEmpty == false {
            self.connectWebSocketLocked()
          }
          self.ensureDirectStartedLocked(client)
          self.lastError = nil
          self.publishSnapshotLocked()
        }
        self.deliver(completion, .success(outcome))
      } catch {
        self.deliver(completion, .failure(error))
      }
    }
  }

  func createLanInvite(
    displayName: String = Host.current().localizedName ?? ProcessInfo.processInfo.hostName,
    completion: @escaping (Result<(uri: String, publicKey: String), Error>) -> Void
  ) {
    workerQueue.async { [weak self] in
      guard let self else { return }
      do {
        let client = try self.requireClientLocked()
        let now = Self.nowUnixMs()
        let status = try client.status()
        var publicKey = ""
        if status.deviceID == nil || status.groupID.isEmpty || status.fatalAuthError {
          let (identityJSON, generatedPublicKey) = try client.library.generateIdentityJSON(
            displayName: displayName,
            platform: "macos"
          )
          _ = try client.initLocalOwner(identityJSON: identityJSON, nowUnixMs: now)
          publicKey = generatedPublicKey
        } else if !status.isOwner {
          throw RimeFlowSyncError.coreError("owner_only")
        } else {
          publicKey = (try? client.exportPeers())?
            .first(where: { $0.deviceID == status.deviceID })?
            .ed25519PublicKey ?? ""
        }
        let (_, uri) = try client.createLanInvite(nowUnixMs: now, ttlMs: 0)
        try self.persistStateLocked(client)
        self.ensureStartedForPairingLocked()
        if (try? client.status().syncClipboard) == true {
          self.ensureDirectStartedLocked(client)
        }
        self.lastError = nil
        self.publishSnapshotLocked()
        self.deliver(completion, .success((uri, publicKey)))
      } catch {
        self.lastError = error.localizedDescription
        self.publishSnapshotLocked()
        self.deliver(completion, .failure(error))
      }
    }
  }

  func acceptLanInvite(
    inviteURI: String,
    displayName: String = Host.current().localizedName ?? ProcessInfo.processInfo.hostName,
    completion: @escaping (Result<(joinURI: String, publicKey: String), Error>) -> Void
  ) {
    workerQueue.async { [weak self] in
      guard let self else { return }
      do {
        let client = try self.requireClientLocked()
        let status = try client.status()
        if status.deviceID != nil && !status.groupID.isEmpty {
          throw RimeFlowSyncError.coreError("invalid_state")
        }
        let (identityJSON, generatedPublicKey) = try client.library.generateIdentityJSON(
          displayName: displayName,
          platform: "macos"
        )
        let (_, joinURI, publicKey) = try client.acceptLanInvite(
          identityJSON: identityJSON,
          inviteURI: inviteURI,
          nowUnixMs: Self.nowUnixMs()
        )
        try self.persistStateLocked(client)
        self.ensureStartedForPairingLocked()
        self.lastError = nil
        self.publishSnapshotLocked()
        self.deliver(
          completion,
          .success((joinURI, publicKey.isEmpty ? generatedPublicKey : publicKey))
        )
      } catch {
        self.lastError = error.localizedDescription
        self.publishSnapshotLocked()
        self.deliver(completion, .failure(error))
      }
    }
  }

  func inspectLanJoin(
    joinURI: String,
    completion: @escaping (Result<RimeFlowLanJoinInfo, Error>) -> Void
  ) {
    workerQueue.async { [weak self] in
      guard let self else { return }
      do {
        let client = try self.requireClientLocked()
        let info = try client.inspectLanJoin(joinURI: joinURI)
        self.deliver(completion, .success(info))
      } catch {
        self.deliver(completion, .failure(error))
      }
    }
  }

  func confirmLanJoin(
    joinURI: String,
    completion: @escaping (Result<(uri: String, peers: [RimeFlowPeerDevice]), Error>) -> Void
  ) {
    workerQueue.async { [weak self] in
      guard let self else { return }
      do {
        let client = try self.requireClientLocked()
        let (uri, peers) = try client.confirmLanJoin(
          joinURI: joinURI,
          nowUnixMs: Self.nowUnixMs()
        )
        try self.persistStateLocked(client)
        self.ensureStartedForPairingLocked()
        let syncEnabled = (try? client.status().syncClipboard) == true
        if self.isDirectRunning {
          self.stopDirectLocked(client)
        }
        if syncEnabled {
          self.ensureDirectStartedLocked(client)
        }
        self.lastError = nil
        self.publishSnapshotLocked()
        self.deliver(completion, .success((uri, peers)))
      } catch {
        self.lastError = error.localizedDescription
        self.publishSnapshotLocked()
        self.deliver(completion, .failure(error))
      }
    }
  }

  func finishLanJoin(
    confirmURI: String,
    completion: @escaping (Result<[RimeFlowPeerDevice], Error>) -> Void
  ) {
    workerQueue.async { [weak self] in
      guard let self else { return }
      do {
        let client = try self.requireClientLocked()
        let peers = try client.finishLanJoin(
          confirmURI: confirmURI,
          nowUnixMs: Self.nowUnixMs()
        )
        try self.persistStateLocked(client)
        self.ensureStartedForPairingLocked()
        if (try? client.status().syncClipboard) == true {
          self.ensureDirectStartedLocked(client)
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

  func refreshDevices(completion: ((Result<[RimeFlowPeerDevice], Error>) -> Void)? = nil) {
    workerQueue.async { [weak self] in
      guard let self else { return }
      do {
        let client = try self.requireClientLocked()
        let status = try client.status()
        let peers: [RimeFlowPeerDevice]
        if status.serverURL.isEmpty {
          peers = (try? client.exportPeers()) ?? []
          cachedPeers = peers
        } else {
          peers = try self.refreshPeersLocked(client)
        }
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
        self.stopDirectLocked(self.client)
        self.lastSentRosterJSON = nil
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

  private func ensureStartedForPairingLocked() {
    guard !isStarted else { return }
    isStarted = true
    lastObservedChangeCount = clipboard.currentChangeCount()
    startClipboardPollingLocked()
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
    syncGroupRosterIfOwnerLocked(client)
    return peers
  }

  private func connectWebSocketLocked() {
    guard isStarted, let client else { return }
    guard let status = try? client.status(), !status.serverURL.isEmpty else {
      return
    }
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
         currentStatus.cursor != previousStatus.cursor
           || currentStatus.groupEpoch != previousStatus.groupEpoch
           || currentStatus.hasRoster != previousStatus.hasRoster
           || currentStatus.rosterConflict != previousStatus.rosterConflict {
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
      if becameReady {
        syncGroupRosterIfOwnerLocked(client)
      }
      ensureDirectStartedLocked(client)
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
      let direct = try client.directDispatchClipboard(
        text: text,
        nowUnixMs: Self.nowUnixMs(),
        sourceApp: sourceApp
      )
      if direct.handled {
        try? persistStateLocked(client)
        if status.serverURL.isEmpty == false {
          flushOutboxLocked(client)
        }
        publishSnapshotLocked()
        return
      }
      let queued = try client.queueClipboardSend(
        text: text,
        nowUnixMs: Self.nowUnixMs(),
        sourceApp: sourceApp
      )
      guard !queued.isEmpty else {
        return
      }
      try? persistStateLocked(client)
      if status.serverURL.isEmpty == false {
        flushOutboxLocked(client)
      }
    } catch RimeFlowSyncError.coreError("no_active_peers") {
      return
    } catch RimeFlowSyncError.coreError("sync_disabled") {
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
    ensureDirectStartedLocked(client)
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

  private func syncGroupRosterIfOwnerLocked(_ client: RimeFlowClientHandle) {
    guard let status = try? client.status(),
          status.isOwner,
          !status.rosterConflict,
          status.deviceID != nil,
          !status.groupID.isEmpty,
          !status.serverURL.isEmpty else {
      return
    }
    let now = Self.nowUnixMs()
    let rosterJSON: String
    do {
      guard let issued = try client.issueGroupRoster(nowUnixMs: now) else {
        return
      }
      rosterJSON = issued
    } catch {
      return
    }
    try? persistStateLocked(client)
    guard rosterJSON != lastSentRosterJSON else {
      return
    }
    do {
      let requests = try client.prepareGroupRosterSend(rosterJSON: rosterJSON, nowUnixMs: now)
      var sentAll = true
      for request in requests {
        do {
          let (statusCode, body) = try executeHTTPSync(request)
          if !(200..<300).contains(statusCode) {
            sentAll = false
            recordHTTPStatusIfFatalLocked(status: statusCode, body: body)
          }
        } catch {
          sentAll = false
        }
      }
      if sentAll {
        lastSentRosterJSON = rosterJSON
      }
    } catch {
      // 名单会在下次刷新设备后重试。
    }
  }

  private func ensureDirectStartedLocked(_ client: RimeFlowClientHandle) {
    guard isStarted, !isDirectRunning else {
      return
    }
    guard let status = try? client.status(),
          status.syncClipboard,
          !status.fatalAuthError,
          status.deviceID != nil,
          !status.groupID.isEmpty,
          status.hasRoster,
          !status.rosterConflict else {
      return
    }
    do {
      let direct = try client.directStart()
      isDirectRunning = true
      directPeerIDs = Set(direct.connected)
      startDirectPollTimerLocked()
    } catch {
      let message = error.localizedDescription
      if !message.contains("roster_missing")
        && !message.contains("sync_disabled")
        && !message.contains("missing_") {
        lastError = message
      }
    }
  }

  private func stopDirectLocked(_ client: RimeFlowClientHandle?) {
    stopDirectPollTimerLocked()
    if isDirectRunning {
      _ = try? client?.directStop()
      isDirectRunning = false
    }
    directPeerIDs = []
  }

  private func startDirectPollTimerLocked() {
    stopDirectPollTimerLocked()
    let timer = DispatchSource.makeTimerSource(queue: workerQueue)
    timer.schedule(deadline: .now() + 0.12, repeating: 0.12)
    timer.setEventHandler { [weak self] in
      self?.pollDirectEventsLocked()
    }
    timer.resume()
    directPollTimer = timer
  }

  private func stopDirectPollTimerLocked() {
    directPollTimer?.cancel()
    directPollTimer = nil
  }

  private func pollDirectEventsLocked() {
    guard let client else { return }
    guard let events = try? client.directPollEvents() else { return }
    var changed = false
    for event in events {
      switch event["type"] as? String {
      case "clipboard":
        guard let itemObject = event["item"],
              let data = try? JSONSerialization.data(withJSONObject: itemObject),
              let item = try? JSONDecoder().decode(RimeFlowIncomingClipboard.self, from: data) else {
          continue
        }
        handleIncomingClipboardLocked(item, client: client)
        changed = true
      case "peer_connected":
        if let deviceID = event["device_id"] as? String {
          directPeerIDs.insert(deviceID)
          changed = true
        }
      case "peer_disconnected":
        if let deviceID = event["device_id"] as? String {
          directPeerIDs.remove(deviceID)
          changed = true
        }
      case "roster_updated":
        changed = true
      case "direct_error":
        if let code = event["code"] as? String,
           code != "io_error", code != "tls_error" {
          lastError = "直连错误: \(code)"
          changed = true
        }
      default:
        break
      }
    }
    if changed {
      try? persistStateLocked(client)
      publishSnapshotLocked()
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
      isWebSocketConnected: isWebSocketConnected,
      directPeerCount: directPeerIDs.count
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
