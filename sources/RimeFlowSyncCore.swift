import Darwin
import Foundation

enum RimeFlowSyncError: Error, LocalizedError {
  case libraryNotFound
  case symbolMissing(String)
  case invalidClientState
  case nullResponse
  case invalidUTF8
  case coreError(String)
  case invalidInviteURI
  case httpTransport(String)
  case httpStatus(Int, String)

  var errorDescription: String? {
    switch self {
    case .libraryNotFound:
      return "未找到 RimeFlow 同步核心库"
    case .symbolMissing(let name):
      return "同步核心缺少符号: \(name)"
    case .invalidClientState:
      return "无法初始化同步状态机"
    case .nullResponse:
      return "同步核心未返回数据"
    case .invalidUTF8:
      return "同步核心返回了无效编码"
    case .coreError(let code):
      if code == "owner_only" {
        return "只有创建设备组的群主设备可以添加新设备"
      }
      if code == "invalid_state" {
        return "当前同步状态不允许此操作（可能本机已加入其他设备组，或本机不是群主）"
      }
      if code == "invalid_invite" {
        return "配对链接无效或已经使用，请重新生成"
      }
      if code == "expired" {
        return "配对链接已过期，请重新生成"
      }
      if code == "not_configured" {
        return "尚未完成配对，或缺少必要的设备信息"
      }
      return "同步核心错误: \(code)"
    case .invalidInviteURI:
      return "配对链接格式无效"
    case .httpTransport(let message):
      return "网络请求失败: \(message)"
    case .httpStatus(let code, let reason):
      return "服务端返回 HTTP \(code) (\(reason))"
    }
  }
}

struct RimeFlowHTTPRequestSpec: Decodable {
  let method: String
  let url: String
  let path: String
  let headers: [[String]]
  let body: String?
}

struct RimeFlowOutboxRequest: Decodable {
  let messageID: String
  let request: RimeFlowHTTPRequestSpec

  enum CodingKeys: String, CodingKey {
    case messageID = "message_id"
    case request
  }
}

struct RimeFlowOutboxAckOutcome: Decodable {
  let removed: Bool
  let retryable: Bool
  let status: UInt16
  let error: String?
}

struct RimeFlowClientStatus: Codable, Equatable {
  let phase: String
  let serverURL: String
  let deviceID: String?
  let groupID: String
  let peerCount: Int
  let cursor: UInt64
  let groupEpoch: UInt64
  let fatalAuthError: Bool
  let reconnectAttempt: UInt32
  let syncClipboard: Bool
  let autoWrite: Bool
  let wsURL: String?
  let hasRoster: Bool
  let isOwner: Bool
  let rosterConflict: Bool

  enum CodingKeys: String, CodingKey {
    case phase
    case serverURL = "server_url"
    case deviceID = "device_id"
    case groupID = "group_id"
    case peerCount = "peer_count"
    case cursor
    case groupEpoch = "group_epoch"
    case fatalAuthError = "fatal_auth_error"
    case reconnectAttempt = "reconnect_attempt"
    case syncClipboard = "sync_clipboard"
    case autoWrite = "auto_write"
    case wsURL = "ws_url"
    case hasRoster = "has_roster"
    case isOwner = "is_owner"
    case rosterConflict = "roster_conflict"
  }
}

struct RimeFlowDirectStatus: Decodable, Equatable {
  let running: Bool
  let tcpPort: Int32
  let discoveryPort: Int32
  let connected: [String]

  enum CodingKeys: String, CodingKey {
    case running
    case tcpPort = "tcp_port"
    case discoveryPort = "discovery_port"
    case connected
  }
}

struct RimeFlowPeerDevice: Codable, Equatable {
  let deviceID: String
  let displayName: String
  let platform: String
  let ed25519PublicKey: String
  let x25519PublicKey: String
  let status: String
  let memberCert: String?

  enum CodingKeys: String, CodingKey {
    case deviceID = "device_id"
    case displayName = "display_name"
    case platform
    case ed25519PublicKey = "ed25519_public_key"
    case x25519PublicKey = "x25519_public_key"
    case status
    case memberCert = "member_cert"
  }
}

struct RimeFlowInviteBundle: Codable, Equatable {
  let inviteID: String
  let inviteSecret: String
  let inviteHash: String
  let invitePayload: String
  let expiresAtUnixMs: Int64

  enum CodingKeys: String, CodingKey {
    case inviteID = "invite_id"
    case inviteSecret = "invite_secret"
    case inviteHash = "invite_hash"
    case invitePayload = "invite_payload"
    case expiresAtUnixMs = "expires_at_unix_ms"
  }
}

struct RimeFlowPairingRequest: Codable, Equatable {
  let requestID: String
  let deviceID: String
  let displayName: String
  let platform: String
  let joinPayload: String
  let expiresAt: Int64

  enum CodingKeys: String, CodingKey {
    case requestID = "request_id"
    case deviceID = "device_id"
    case displayName = "display_name"
    case platform
    case joinPayload = "join_payload"
    case expiresAt = "expires_at"
  }

  var joinerPublicKey: String? {
    guard let data = joinPayload.data(using: .utf8),
          let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
      return nil
    }
    return object["joiner_ed25519_public_key"] as? String
  }
}

struct RimeFlowLanJoinInfo: Codable, Equatable {
  let inviteID: String
  let deviceID: String
  let displayName: String
  let platform: String
  let ed25519PublicKey: String

  enum CodingKeys: String, CodingKey {
    case inviteID = "invite_id"
    case deviceID = "device_id"
    case displayName = "display_name"
    case platform
    case ed25519PublicKey = "ed25519_public_key"
  }
}

struct RimeFlowJoinAttempt: Codable, Equatable {
  let inviteID: String
  let invitePayload: String
  let requestID: String
  let requestSecret: String
  let expiresAt: Int64

  enum CodingKeys: String, CodingKey {
    case inviteID = "invite_id"
    case invitePayload = "invite_payload"
    case requestID = "request_id"
    case requestSecret = "request_secret"
    case expiresAt = "expires_at"
  }
}

struct RimeFlowClipboardPayload: Codable, Equatable {
  let version: UInt16
  let contentType: String
  let text: String
  let digestSHA256: String
  let byteLen: UInt64
  let copiedAtUnixMs: Int64
  let sourceApp: String?

  enum CodingKeys: String, CodingKey {
    case version
    case contentType = "content_type"
    case text
    case digestSHA256 = "digest_sha256"
    case byteLen = "byte_len"
    case copiedAtUnixMs = "copied_at_unix_ms"
    case sourceApp = "source_app"
  }
}

struct RimeFlowIncomingClipboard: Codable, Equatable {
  let serverSequence: UInt64
  let messageID: String
  let senderDeviceID: String
  let senderDisplayName: String
  let payload: RimeFlowClipboardPayload
  let shouldAutoWrite: Bool

  enum CodingKeys: String, CodingKey {
    case serverSequence = "server_sequence"
    case messageID = "message_id"
    case senderDeviceID = "sender_device_id"
    case senderDisplayName = "sender_display_name"
    case payload
    case shouldAutoWrite = "should_auto_write"
  }
}

enum RimeFlowWSAction {
  case sendFrame(String)
  case fetchPending(after: UInt64, limit: UInt32)
  case refreshPeers
  case emitClipboard(RimeFlowIncomingClipboard)
  case ack(UInt64)
  case fatalAuth(String)
  case close(UInt16, String)
  case scheduleReconnect(UInt64)
  case serverError(String)
}

enum RimeFlowJoinPollOutcome: Equatable {
  case pending(expiresAt: Int64?)
  case rejected
  case expired
  case confirmed(deviceID: String, groupID: String)
}

struct RimeFlowPendingBatch {
  let clipboards: [RimeFlowIncomingClipboard]
  let ackSequence: UInt64?
  let needsPeerRefresh: Bool
}

struct RimeFlowParsedInviteURI {
  let serverURL: String
  let inviteID: String
  let inviteSecret: String
  let invitePayload: String

  static func parse(_ rawURI: String) throws -> RimeFlowParsedInviteURI {
    let trimmed = rawURI.trimmingCharacters(in: .whitespacesAndNewlines)
    guard let components = URLComponents(string: trimmed),
          components.scheme?.lowercased() == "rimeflow",
          components.host?.lowercased() == "pair",
          let queryItems = components.queryItems else {
      throw RimeFlowSyncError.invalidInviteURI
    }
    var values: [String: String] = [:]
    for item in queryItems {
      if let value = item.value, !value.isEmpty {
        values[item.name] = value
      }
    }
    guard let serverURL = values["server_url"],
          let inviteID = values["invite_id"],
          let inviteSecret = values["invite_secret"],
          let invitePayload = values["invite_payload"] else {
      throw RimeFlowSyncError.invalidInviteURI
    }
    return RimeFlowParsedInviteURI(
      serverURL: serverURL,
      inviteID: inviteID,
      inviteSecret: inviteSecret,
      invitePayload: invitePayload
    )
  }

  static func buildURI(serverURL: String, invite: RimeFlowInviteBundle) -> String {
    var components = URLComponents()
    components.scheme = "rimeflow"
    components.host = "pair"
    components.queryItems = [
      URLQueryItem(name: "invite_id", value: invite.inviteID),
      URLQueryItem(name: "invite_secret", value: invite.inviteSecret),
      URLQueryItem(name: "invite_payload", value: invite.invitePayload),
      URLQueryItem(name: "server_url", value: serverURL)
    ]
    return components.string ?? ""
  }
}

final class RimeFlowCoreLibrary {
  typealias AbiVersionFn = @convention(c) () -> UInt32
  typealias FreeStringFn = @convention(c) (UnsafeMutablePointer<CChar>?) -> Void
  typealias GenerateIdentityFn = @convention(c) (UnsafePointer<CChar>, UnsafePointer<CChar>) -> UnsafeMutablePointer<CChar>?
  typealias ClientNewFn = @convention(c) (UnsafePointer<CChar>) -> UnsafeMutableRawPointer?
  typealias ClientFreeFn = @convention(c) (UnsafeMutableRawPointer?) -> Void
  typealias ClientNoArgFn = @convention(c) (UnsafeMutableRawPointer?) -> UnsafeMutablePointer<CChar>?
  typealias ClientSetOptionsFn = @convention(c) (UnsafeMutableRawPointer?, Int32, Int32) -> UnsafeMutablePointer<CChar>?
  typealias ClientHandleWSFrameFn = @convention(c) (UnsafeMutableRawPointer?, UnsafePointer<CChar>, Int64) -> UnsafeMutablePointer<CChar>?
  typealias ClientWSAckFn = @convention(c) (UnsafeMutableRawPointer?, UInt64) -> UnsafeMutablePointer<CChar>?
  typealias ClientWSPendingFn = @convention(c) (UnsafeMutableRawPointer?, UInt64, UInt32) -> UnsafeMutablePointer<CChar>?
  typealias ClientHandleHTTPErrorFn = @convention(c) (UnsafeMutableRawPointer?, UInt16, UnsafePointer<CChar>?) -> UnsafeMutablePointer<CChar>?
  typealias ClientRecordRemoteWriteFn = @convention(c) (UnsafeMutableRawPointer?, UnsafePointer<CChar>, Int64) -> UnsafeMutablePointer<CChar>?
  typealias ClientPrepareClipboardSendFn = @convention(c) (UnsafeMutableRawPointer?, UnsafePointer<CChar>, Int64, UnsafePointer<CChar>?) -> UnsafeMutablePointer<CChar>?
  typealias ClientPrepareRegisterFn = @convention(c) (UnsafeMutableRawPointer?, UnsafePointer<CChar>, UnsafePointer<CChar>, UnsafePointer<CChar>) -> UnsafeMutablePointer<CChar>?
  typealias ClientApplyRegisterFn = @convention(c) (UnsafeMutableRawPointer?, UnsafePointer<CChar>, UInt16, UnsafePointer<CChar>) -> UnsafeMutablePointer<CChar>?
  typealias ClientPrepareCreateInviteFn = @convention(c) (UnsafeMutableRawPointer?, Int64, Int64) -> UnsafeMutablePointer<CChar>?
  typealias ClientOneStringFn = @convention(c) (UnsafeMutableRawPointer?, UnsafePointer<CChar>) -> UnsafeMutablePointer<CChar>?
  typealias ClientPrepareJoinInviteFn = @convention(c) (
    UnsafeMutableRawPointer?,
    UnsafePointer<CChar>,
    UnsafePointer<CChar>,
    UnsafePointer<CChar>,
    UnsafePointer<CChar>,
    UnsafePointer<CChar>,
    Int64
  ) -> UnsafeMutablePointer<CChar>?
  typealias ClientApplyJoinFn = @convention(c) (
    UnsafeMutableRawPointer?,
    UnsafePointer<CChar>,
    UnsafePointer<CChar>,
    UInt16,
    UnsafePointer<CChar>
  ) -> UnsafeMutablePointer<CChar>?
  typealias ClientApplyWithStringFn = @convention(c) (UnsafeMutableRawPointer?, UnsafePointer<CChar>, UInt16, UnsafePointer<CChar>) -> UnsafeMutablePointer<CChar>?
  typealias ClientApplyStatusBodyFn = @convention(c) (UnsafeMutableRawPointer?, UInt16, UnsafePointer<CChar>) -> UnsafeMutablePointer<CChar>?
  typealias ClientPrepareConfirmFn = @convention(c) (
    UnsafeMutableRawPointer?,
    UnsafePointer<CChar>,
    UnsafePointer<CChar>,
    UnsafePointer<CChar>,
    Int64
  ) -> UnsafeMutablePointer<CChar>?
  typealias ClientPreparePendingFn = @convention(c) (UnsafeMutableRawPointer?, UInt32) -> UnsafeMutablePointer<CChar>?
  typealias ClientProcessPendingFn = @convention(c) (UnsafeMutableRawPointer?, UInt16, UnsafePointer<CChar>, Int64) -> UnsafeMutablePointer<CChar>?
  typealias ClientInt64Fn = @convention(c) (UnsafeMutableRawPointer?, Int64) -> UnsafeMutablePointer<CChar>?
  typealias ClientStringInt64Fn = @convention(c) (UnsafeMutableRawPointer?, UnsafePointer<CChar>, Int64) -> UnsafeMutablePointer<CChar>?
  typealias ClientDirectStartFn = @convention(c) (UnsafeMutableRawPointer?, Int32, Int32) -> UnsafeMutablePointer<CChar>?
  typealias ClientDirectPollFn = @convention(c) (UnsafeMutableRawPointer?, UInt32) -> UnsafeMutablePointer<CChar>?
  typealias ClientDirectConnectFn = @convention(c) (UnsafeMutableRawPointer?, UnsafePointer<CChar>, UnsafePointer<CChar>, Int32) -> UnsafeMutablePointer<CChar>?
  typealias ClientInitLocalOwnerFn = @convention(c) (UnsafeMutableRawPointer?, UnsafePointer<CChar>, Int64) -> UnsafeMutablePointer<CChar>?
  typealias ClientCreateLanInviteFn = @convention(c) (UnsafeMutableRawPointer?, Int64, Int64) -> UnsafeMutablePointer<CChar>?
  typealias ClientAcceptLanInviteFn = @convention(c) (UnsafeMutableRawPointer?, UnsafePointer<CChar>, UnsafePointer<CChar>, Int64) -> UnsafeMutablePointer<CChar>?

  private let handle: UnsafeMutableRawPointer

  let abiVersion: AbiVersionFn
  let freeString: FreeStringFn
  let generateIdentity: GenerateIdentityFn
  let clientNew: ClientNewFn
  let clientFree: ClientFreeFn
  let clientExportState: ClientNoArgFn
  let clientStatus: ClientNoArgFn
  let clientSetOptions: ClientSetOptionsFn
  let clientStart: ClientNoArgFn
  let clientStop: ClientNoArgFn
  let clientWSDisconnected: ClientNoArgFn
  let clientHandleWSFrame: ClientHandleWSFrameFn
  let clientWSAckFrame: ClientWSAckFn
  let clientWSPendingFrame: ClientWSPendingFn
  let clientWSPingFrame: ClientNoArgFn
  let clientHandleHTTPError: ClientHandleHTTPErrorFn
  let clientRecordRemoteWrite: ClientRecordRemoteWriteFn
  let clientPrepareClipboardSend: ClientPrepareClipboardSendFn
  let clientQueueClipboardSend: ClientPrepareClipboardSendFn
  let clientPrepareOutboxFlush: ClientNoArgFn
  let clientApplyOutboxResponse: ClientApplyWithStringFn
  let clientPrepareRegister: ClientPrepareRegisterFn
  let clientApplyRegister: ClientApplyRegisterFn
  let clientPrepareCreateInvite: ClientPrepareCreateInviteFn
  let clientPrepareJoinInvite: ClientPrepareJoinInviteFn
  let clientApplyJoin: ClientApplyJoinFn
  let clientPreparePollJoinStatus: ClientOneStringFn
  let clientApplyJoinStatus: ClientApplyWithStringFn
  let clientPrepareListPairingRequests: ClientOneStringFn
  let clientParsePairingRequests: ClientApplyStatusBodyFn
  let clientPrepareConfirmRequest: ClientPrepareConfirmFn
  let clientPrepareListDevices: ClientNoArgFn
  let clientApplyDevices: ClientApplyStatusBodyFn
  let clientPrepareRevokeDevice: ClientOneStringFn
  let clientApplyRevoke: ClientApplyWithStringFn
  let clientPreparePending: ClientPreparePendingFn
  let clientProcessPending: ClientProcessPendingFn
  let clientPrepareAck: ClientWSAckFn
  let clientApplyAck: ClientApplyStatusBodyFn
  let clientPrepareSyncStatus: ClientNoArgFn
  let clientApplySyncStatus: ClientApplyStatusBodyFn
  let clientIssueGroupRoster: ClientInt64Fn
  let clientApplyGroupRoster: ClientOneStringFn
  let clientPrepareGroupRosterSend: ClientStringInt64Fn
  let clientDirectStart: ClientDirectStartFn
  let clientDirectStop: ClientNoArgFn
  let clientDirectStatus: ClientNoArgFn
  let clientDirectPollEvents: ClientDirectPollFn
  let clientDirectConnect: ClientDirectConnectFn
  let clientDirectDispatchClipboard: ClientPrepareClipboardSendFn
  let clientInitLocalOwner: ClientInitLocalOwnerFn
  let clientCreateLanInvite: ClientCreateLanInviteFn
  let clientAcceptLanInvite: ClientAcceptLanInviteFn
  let clientInspectLanJoin: ClientOneStringFn
  let clientConfirmLanJoin: ClientStringInt64Fn
  let clientFinishLanJoin: ClientStringInt64Fn

  init(libraryPath: String? = nil) throws {
    let candidates = Self.candidateLibraryPaths(explicitPath: libraryPath)
    var opened: UnsafeMutableRawPointer?
    for path in candidates {
      if let ptr = dlopen(path, RTLD_NOW | RTLD_LOCAL) {
        opened = ptr
        break
      }
    }
    guard let libraryHandle = opened else {
      throw RimeFlowSyncError.libraryNotFound
    }
    self.handle = libraryHandle

    func load<T>(_ name: String) throws -> T {
      guard let sym = dlsym(libraryHandle, name) else {
        throw RimeFlowSyncError.symbolMissing(name)
      }
      return unsafeBitCast(sym, to: T.self)
    }

    self.abiVersion = try load("rimeflow_core_abi_version")
    self.freeString = try load("rimeflow_core_free_string")
    self.generateIdentity = try load("rimeflow_core_generate_identity")
    self.clientNew = try load("rimeflow_client_new")
    self.clientFree = try load("rimeflow_client_free")
    self.clientExportState = try load("rimeflow_client_export_state")
    self.clientStatus = try load("rimeflow_client_status")
    self.clientSetOptions = try load("rimeflow_client_set_options")
    self.clientStart = try load("rimeflow_client_start")
    self.clientStop = try load("rimeflow_client_stop")
    self.clientWSDisconnected = try load("rimeflow_client_ws_disconnected")
    self.clientHandleWSFrame = try load("rimeflow_client_handle_ws_frame")
    self.clientWSAckFrame = try load("rimeflow_client_ws_ack_frame")
    self.clientWSPendingFrame = try load("rimeflow_client_ws_pending_frame")
    self.clientWSPingFrame = try load("rimeflow_client_ws_ping_frame")
    self.clientHandleHTTPError = try load("rimeflow_client_handle_http_error")
    self.clientRecordRemoteWrite = try load("rimeflow_client_record_remote_write")
    self.clientPrepareClipboardSend = try load("rimeflow_client_prepare_clipboard_send")
    self.clientQueueClipboardSend = try load("rimeflow_client_queue_clipboard_send")
    self.clientPrepareOutboxFlush = try load("rimeflow_client_prepare_outbox_flush")
    self.clientApplyOutboxResponse = try load("rimeflow_client_apply_outbox_response")
    self.clientPrepareRegister = try load("rimeflow_client_prepare_register")
    self.clientApplyRegister = try load("rimeflow_client_apply_register")
    self.clientPrepareCreateInvite = try load("rimeflow_client_prepare_create_invite")
    self.clientPrepareJoinInvite = try load("rimeflow_client_prepare_join_invite")
    self.clientApplyJoin = try load("rimeflow_client_apply_join")
    self.clientPreparePollJoinStatus = try load("rimeflow_client_prepare_poll_join_status")
    self.clientApplyJoinStatus = try load("rimeflow_client_apply_join_status")
    self.clientPrepareListPairingRequests = try load("rimeflow_client_prepare_list_pairing_requests")
    self.clientParsePairingRequests = try load("rimeflow_client_parse_pairing_requests")
    self.clientPrepareConfirmRequest = try load("rimeflow_client_prepare_confirm_request")
    self.clientPrepareListDevices = try load("rimeflow_client_prepare_list_devices")
    self.clientApplyDevices = try load("rimeflow_client_apply_devices")
    self.clientPrepareRevokeDevice = try load("rimeflow_client_prepare_revoke_device")
    self.clientApplyRevoke = try load("rimeflow_client_apply_revoke")
    self.clientPreparePending = try load("rimeflow_client_prepare_pending")
    self.clientProcessPending = try load("rimeflow_client_process_pending")
    self.clientPrepareAck = try load("rimeflow_client_prepare_ack")
    self.clientApplyAck = try load("rimeflow_client_apply_ack")
    self.clientPrepareSyncStatus = try load("rimeflow_client_prepare_sync_status")
    self.clientApplySyncStatus = try load("rimeflow_client_apply_sync_status")
    self.clientIssueGroupRoster = try load("rimeflow_client_issue_group_roster")
    self.clientApplyGroupRoster = try load("rimeflow_client_apply_group_roster")
    self.clientPrepareGroupRosterSend = try load("rimeflow_client_prepare_group_roster_send")
    self.clientDirectStart = try load("rimeflow_client_direct_start")
    self.clientDirectStop = try load("rimeflow_client_direct_stop")
    self.clientDirectStatus = try load("rimeflow_client_direct_status")
    self.clientDirectPollEvents = try load("rimeflow_client_direct_poll_events")
    self.clientDirectConnect = try load("rimeflow_client_direct_connect")
    self.clientDirectDispatchClipboard = try load("rimeflow_client_direct_dispatch_clipboard")
    self.clientInitLocalOwner = try load("rimeflow_client_init_local_owner")
    self.clientCreateLanInvite = try load("rimeflow_client_create_lan_invite")
    self.clientAcceptLanInvite = try load("rimeflow_client_accept_lan_invite")
    self.clientInspectLanJoin = try load("rimeflow_client_inspect_lan_join")
    self.clientConfirmLanJoin = try load("rimeflow_client_confirm_lan_join")
    self.clientFinishLanJoin = try load("rimeflow_client_finish_lan_join")
  }

  deinit {
    dlclose(handle)
  }

  private static func candidateLibraryPaths(explicitPath: String?) -> [String] {
    var paths: [String] = []
    if let explicitPath, !explicitPath.isEmpty {
      paths.append(explicitPath)
    }
    if let envPath = ProcessInfo.processInfo.environment["RIMEFLOW_SYNC_CORE_LIB"], !envPath.isEmpty {
      paths.append(envPath)
    }
    if let frameworkURL = Bundle.main.privateFrameworksURL?.appendingPathComponent("librimeflow_sync_core.dylib") {
      paths.append(frameworkURL.path)
    }
    paths.append("@rpath/librimeflow_sync_core.dylib")
    return paths
  }

  func takeJSONObject(_ pointer: UnsafeMutablePointer<CChar>?) throws -> [String: Any] {
    guard let pointer else {
      throw RimeFlowSyncError.nullResponse
    }
    defer { freeString(pointer) }
    guard let text = String(validatingUTF8: pointer) else {
      throw RimeFlowSyncError.invalidUTF8
    }
    guard let data = text.data(using: .utf8),
          let object = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
      throw RimeFlowSyncError.invalidUTF8
    }
    guard (object["ok"] as? Bool) == true else {
      let code = (object["error"] as? String) ?? "unknown_error"
      throw RimeFlowSyncError.coreError(code)
    }
    return object
  }

  func generateIdentityJSON(displayName: String, platform: String = "macos") throws -> (identityJSON: String, publicKey: String) {
    let raw = displayName.withCString { namePtr in
      platform.withCString { platformPtr in
        generateIdentity(namePtr, platformPtr)
      }
    }
    let response = try takeJSONObject(raw)
    guard let identityObj = response["identity"] as? [String: Any],
          let publicKey = identityObj["ed25519_public_key"] as? String else {
      throw RimeFlowSyncError.invalidUTF8
    }
    let identityData = try JSONSerialization.data(withJSONObject: identityObj)
    guard let identityJSON = String(data: identityData, encoding: .utf8) else {
      throw RimeFlowSyncError.invalidUTF8
    }
    return (identityJSON, publicKey)
  }
}

final class RimeFlowClientHandle {
  let library: RimeFlowCoreLibrary
  private let pointer: UnsafeMutableRawPointer

  init(library: RimeFlowCoreLibrary, stateJSON: String) throws {
    self.library = library
    let created = stateJSON.withCString { statePtr in
      library.clientNew(statePtr)
    }
    guard let created else {
      throw RimeFlowSyncError.invalidClientState
    }
    self.pointer = created
  }

  deinit {
    library.clientFree(pointer)
  }

  func exportStateJSON() throws -> String {
    let response = try library.takeJSONObject(library.clientExportState(pointer))
    guard let stateObject = response["state"] else {
      throw RimeFlowSyncError.invalidUTF8
    }
    let data = try JSONSerialization.data(withJSONObject: stateObject)
    guard let json = String(data: data, encoding: .utf8) else {
      throw RimeFlowSyncError.invalidUTF8
    }
    return json
  }

  func exportPeers() throws -> [RimeFlowPeerDevice] {
    let response = try library.takeJSONObject(library.clientExportState(pointer))
    guard let stateObject = response["state"] as? [String: Any],
          let peersObject = stateObject["peers"] else {
      return []
    }
    return try decodeField(peersObject, as: [RimeFlowPeerDevice].self)
  }

  func exportOwnPublicKey() throws -> String? {
    let response = try library.takeJSONObject(library.clientExportState(pointer))
    guard let stateObject = response["state"] as? [String: Any],
          let identity = stateObject["identity"] as? [String: Any] else {
      return nil
    }
    return identity["ed25519_public_key"] as? String
  }

  func status() throws -> RimeFlowClientStatus {
    let response = try library.takeJSONObject(library.clientStatus(pointer))
    return try decodeField(response["status"], as: RimeFlowClientStatus.self)
  }

  func setOptions(syncClipboard: Bool? = nil, autoWrite: Bool? = nil) throws -> RimeFlowClientStatus {
    let syncArg: Int32 = syncClipboard.map { $0 ? 1 : 0 } ?? -1
    let autoArg: Int32 = autoWrite.map { $0 ? 1 : 0 } ?? -1
    let response = try library.takeJSONObject(library.clientSetOptions(pointer, syncArg, autoArg))
    return try decodeField(response["status"], as: RimeFlowClientStatus.self)
  }

  func start() throws -> (wsURL: String, helloFrame: String) {
    let response = try library.takeJSONObject(library.clientStart(pointer))
    guard let wsURL = response["ws_url"] as? String,
          let helloFrame = response["hello_frame"] as? String else {
      throw RimeFlowSyncError.invalidUTF8
    }
    return (wsURL, helloFrame)
  }

  func stop() throws {
    _ = try library.takeJSONObject(library.clientStop(pointer))
  }

  func wsDisconnectedDelayMs() throws -> UInt64? {
    let response = try library.takeJSONObject(library.clientWSDisconnected(pointer))
    if let number = response["delay_ms"] as? NSNumber {
      return number.uint64Value
    }
    return nil
  }

  func handleWSFrame(_ frameJSON: String, nowUnixMs: Int64) throws -> [RimeFlowWSAction] {
    let raw = frameJSON.withCString { framePtr in
      library.clientHandleWSFrame(pointer, framePtr, nowUnixMs)
    }
    let response = try library.takeJSONObject(raw)
    guard let rawActions = response["actions"] as? [[String: Any]] else {
      return []
    }
    return try rawActions.map { try parseWSAction($0) }
  }

  func wsAckFrame(serverSequence: UInt64) throws -> String {
    let response = try library.takeJSONObject(library.clientWSAckFrame(pointer, serverSequence))
    guard let frame = response["frame"] as? String else {
      throw RimeFlowSyncError.invalidUTF8
    }
    return frame
  }

  func wsPendingFrame(after: UInt64, limit: UInt32) throws -> String {
    let response = try library.takeJSONObject(library.clientWSPendingFrame(pointer, after, limit))
    guard let frame = response["frame"] as? String else {
      throw RimeFlowSyncError.invalidUTF8
    }
    return frame
  }

  func wsPingFrame() throws -> String {
    let response = try library.takeJSONObject(library.clientWSPingFrame(pointer))
    guard let frame = response["frame"] as? String else {
      throw RimeFlowSyncError.invalidUTF8
    }
    return frame
  }

  func handleHTTPError(status: UInt16, errorCode: String) throws -> Bool {
    let raw = errorCode.withCString { codePtr in
      library.clientHandleHTTPError(pointer, status, codePtr)
    }
    let response = try library.takeJSONObject(raw)
    return (response["fatal_auth_error"] as? Bool) ?? false
  }

  func recordRemoteWrite(text: String, nowUnixMs: Int64) throws {
    let raw = text.withCString { textPtr in
      library.clientRecordRemoteWrite(pointer, textPtr, nowUnixMs)
    }
    _ = try library.takeJSONObject(raw)
  }

  func prepareClipboardSend(text: String, nowUnixMs: Int64, sourceApp: String?) throws -> [RimeFlowHTTPRequestSpec] {
    let raw: UnsafeMutablePointer<CChar>? = text.withCString { textPtr in
      if let sourceApp, !sourceApp.isEmpty {
        return sourceApp.withCString { appPtr in
          library.clientPrepareClipboardSend(pointer, textPtr, nowUnixMs, appPtr)
        }
      }
      return library.clientPrepareClipboardSend(pointer, textPtr, nowUnixMs, nil)
    }
    let response = try library.takeJSONObject(raw)
    return try decodeField(response["requests"], as: [RimeFlowHTTPRequestSpec].self)
  }

  func queueClipboardSend(text: String, nowUnixMs: Int64, sourceApp: String?) throws -> [RimeFlowOutboxRequest] {
    let raw: UnsafeMutablePointer<CChar>? = text.withCString { textPtr in
      if let sourceApp, !sourceApp.isEmpty {
        return sourceApp.withCString { appPtr in
          library.clientQueueClipboardSend(pointer, textPtr, nowUnixMs, appPtr)
        }
      }
      return library.clientQueueClipboardSend(pointer, textPtr, nowUnixMs, nil)
    }
    let response = try library.takeJSONObject(raw)
    return try decodeField(response["items"], as: [RimeFlowOutboxRequest].self)
  }

  func prepareOutboxFlush() throws -> [RimeFlowOutboxRequest] {
    let response = try library.takeJSONObject(library.clientPrepareOutboxFlush(pointer))
    return try decodeField(response["items"], as: [RimeFlowOutboxRequest].self)
  }

  func applyOutboxResponse(messageID: String, status: UInt16, body: String) throws -> RimeFlowOutboxAckOutcome {
    let raw = messageID.withCString { idPtr in
      body.withCString { bodyPtr in
        library.clientApplyOutboxResponse(pointer, idPtr, status, bodyPtr)
      }
    }
    let response = try library.takeJSONObject(raw)
    return try decodeField(response["outcome"], as: RimeFlowOutboxAckOutcome.self)
  }

  func prepareRegister(serverURL: String, displayName: String, platform: String = "macos") throws -> (identityJSON: String, request: RimeFlowHTTPRequestSpec) {
    let raw = serverURL.withCString { urlPtr in
      displayName.withCString { namePtr in
        platform.withCString { platPtr in
          library.clientPrepareRegister(pointer, urlPtr, namePtr, platPtr)
        }
      }
    }
    let response = try library.takeJSONObject(raw)
    guard let identityObj = response["identity"] else {
      throw RimeFlowSyncError.invalidUTF8
    }
    let identityData = try JSONSerialization.data(withJSONObject: identityObj)
    guard let identityJSON = String(data: identityData, encoding: .utf8) else {
      throw RimeFlowSyncError.invalidUTF8
    }
    let request = try decodeField(response["request"], as: RimeFlowHTTPRequestSpec.self)
    return (identityJSON, request)
  }

  func applyRegister(identityJSON: String, status: UInt16, body: String) throws -> RimeFlowClientStatus {
    let raw = identityJSON.withCString { idPtr in
      body.withCString { bodyPtr in
        library.clientApplyRegister(pointer, idPtr, status, bodyPtr)
      }
    }
    let response = try library.takeJSONObject(raw)
    return try decodeField(response["status"], as: RimeFlowClientStatus.self)
  }

  func initLocalOwner(identityJSON: String, nowUnixMs: Int64) throws -> RimeFlowClientStatus {
    let raw = identityJSON.withCString { idPtr in
      library.clientInitLocalOwner(pointer, idPtr, nowUnixMs)
    }
    let response = try library.takeJSONObject(raw)
    return try decodeField(response["status"], as: RimeFlowClientStatus.self)
  }

  func createLanInvite(nowUnixMs: Int64, ttlMs: Int64 = 0) throws -> (invite: RimeFlowInviteBundle, uri: String) {
    let response = try library.takeJSONObject(library.clientCreateLanInvite(pointer, nowUnixMs, ttlMs))
    let invite = try decodeField(response["invite"], as: RimeFlowInviteBundle.self)
    guard let uri = response["uri"] as? String else {
      throw RimeFlowSyncError.invalidUTF8
    }
    return (invite, uri)
  }

  func acceptLanInvite(identityJSON: String, inviteURI: String, nowUnixMs: Int64) throws -> (joinPayload: String, uri: String, publicKey: String) {
    let raw = identityJSON.withCString { idPtr in
      inviteURI.withCString { uriPtr in
        library.clientAcceptLanInvite(pointer, idPtr, uriPtr, nowUnixMs)
      }
    }
    let response = try library.takeJSONObject(raw)
    guard let joinPayload = response["join_payload"] as? String,
          let uri = response["uri"] as? String,
          let publicKey = response["public_key"] as? String else {
      throw RimeFlowSyncError.invalidUTF8
    }
    return (joinPayload, uri, publicKey)
  }

  func inspectLanJoin(joinURI: String) throws -> RimeFlowLanJoinInfo {
    let raw = joinURI.withCString { uriPtr in
      library.clientInspectLanJoin(pointer, uriPtr)
    }
    let response = try library.takeJSONObject(raw)
    return try decodeField(response["info"], as: RimeFlowLanJoinInfo.self)
  }

  func confirmLanJoin(joinURI: String, nowUnixMs: Int64) throws -> (uri: String, peers: [RimeFlowPeerDevice]) {
    let raw = joinURI.withCString { uriPtr in
      library.clientConfirmLanJoin(pointer, uriPtr, nowUnixMs)
    }
    let response = try library.takeJSONObject(raw)
    guard let uri = response["uri"] as? String else {
      throw RimeFlowSyncError.invalidUTF8
    }
    let peers = try decodeField(response["peers"], as: [RimeFlowPeerDevice].self)
    return (uri, peers)
  }

  func finishLanJoin(confirmURI: String, nowUnixMs: Int64) throws -> [RimeFlowPeerDevice] {
    let raw = confirmURI.withCString { uriPtr in
      library.clientFinishLanJoin(pointer, uriPtr, nowUnixMs)
    }
    let response = try library.takeJSONObject(raw)
    return try decodeField(response["peers"], as: [RimeFlowPeerDevice].self)
  }

  func prepareCreateInvite(nowUnixMs: Int64, ttlMs: Int64 = 0) throws -> (invite: RimeFlowInviteBundle, request: RimeFlowHTTPRequestSpec) {
    let response = try library.takeJSONObject(library.clientPrepareCreateInvite(pointer, nowUnixMs, ttlMs))
    let invite = try decodeField(response["invite"], as: RimeFlowInviteBundle.self)
    let request = try decodeField(response["request"], as: RimeFlowHTTPRequestSpec.self)
    return (invite, request)
  }

  func prepareJoinInvite(
    serverURL: String,
    identityJSON: String,
    inviteID: String,
    inviteSecret: String,
    invitePayload: String,
    nowUnixMs: Int64
  ) throws -> RimeFlowHTTPRequestSpec {
    let raw = serverURL.withCString { urlPtr in
      identityJSON.withCString { idPtr in
        inviteID.withCString { inviteIDPtr in
          inviteSecret.withCString { secretPtr in
            invitePayload.withCString { payloadPtr in
              library.clientPrepareJoinInvite(pointer, urlPtr, idPtr, inviteIDPtr, secretPtr, payloadPtr, nowUnixMs)
            }
          }
        }
      }
    }
    let response = try library.takeJSONObject(raw)
    return try decodeField(response["request"], as: RimeFlowHTTPRequestSpec.self)
  }

  func applyJoin(inviteID: String, invitePayload: String, status: UInt16, body: String) throws -> RimeFlowJoinAttempt {
    let raw = inviteID.withCString { inviteIDPtr in
      invitePayload.withCString { payloadPtr in
        body.withCString { bodyPtr in
          library.clientApplyJoin(pointer, inviteIDPtr, payloadPtr, status, bodyPtr)
        }
      }
    }
    let response = try library.takeJSONObject(raw)
    return try decodeField(response["attempt"], as: RimeFlowJoinAttempt.self)
  }

  func preparePollJoinStatus(attempt: RimeFlowJoinAttempt) throws -> RimeFlowHTTPRequestSpec {
    let attemptData = try JSONEncoder().encode(attempt)
    guard let attemptJSON = String(data: attemptData, encoding: .utf8) else {
      throw RimeFlowSyncError.invalidUTF8
    }
    let raw = attemptJSON.withCString { attemptPtr in
      library.clientPreparePollJoinStatus(pointer, attemptPtr)
    }
    let response = try library.takeJSONObject(raw)
    return try decodeField(response["request"], as: RimeFlowHTTPRequestSpec.self)
  }

  func applyJoinStatus(attempt: RimeFlowJoinAttempt, status: UInt16, body: String) throws -> RimeFlowJoinPollOutcome {
    let attemptData = try JSONEncoder().encode(attempt)
    guard let attemptJSON = String(data: attemptData, encoding: .utf8) else {
      throw RimeFlowSyncError.invalidUTF8
    }
    let raw = attemptJSON.withCString { attemptPtr in
      body.withCString { bodyPtr in
        library.clientApplyJoinStatus(pointer, attemptPtr, status, bodyPtr)
      }
    }
    let response = try library.takeJSONObject(raw)
    guard let outcome = response["outcome"] as? [String: Any],
          let kind = outcome["status"] as? String else {
      throw RimeFlowSyncError.invalidUTF8
    }
    switch kind {
    case "pending":
      return .pending(expiresAt: (outcome["expires_at"] as? NSNumber)?.int64Value)
    case "rejected":
      return .rejected
    case "expired":
      return .expired
    case "confirmed":
      let deviceID = (outcome["device_id"] as? String) ?? ""
      let groupID = (outcome["group_id"] as? String) ?? ""
      return .confirmed(deviceID: deviceID, groupID: groupID)
    default:
      throw RimeFlowSyncError.invalidUTF8
    }
  }

  func prepareListPairingRequests(inviteID: String) throws -> RimeFlowHTTPRequestSpec {
    let raw = inviteID.withCString { inviteIDPtr in
      library.clientPrepareListPairingRequests(pointer, inviteIDPtr)
    }
    let response = try library.takeJSONObject(raw)
    return try decodeField(response["request"], as: RimeFlowHTTPRequestSpec.self)
  }

  func parsePairingRequests(status: UInt16, body: String) throws -> [RimeFlowPairingRequest] {
    let raw = body.withCString { bodyPtr in
      library.clientParsePairingRequests(pointer, status, bodyPtr)
    }
    let response = try library.takeJSONObject(raw)
    return try decodeField(response["requests"], as: [RimeFlowPairingRequest].self)
  }

  func prepareConfirmRequest(inviteID: String, requestID: String, joinPayload: String, nowUnixMs: Int64) throws -> RimeFlowHTTPRequestSpec {
    let raw = inviteID.withCString { inviteIDPtr in
      requestID.withCString { requestIDPtr in
        joinPayload.withCString { payloadPtr in
          library.clientPrepareConfirmRequest(pointer, inviteIDPtr, requestIDPtr, payloadPtr, nowUnixMs)
        }
      }
    }
    let response = try library.takeJSONObject(raw)
    return try decodeField(response["request"], as: RimeFlowHTTPRequestSpec.self)
  }

  func prepareListDevices() throws -> RimeFlowHTTPRequestSpec {
    let response = try library.takeJSONObject(library.clientPrepareListDevices(pointer))
    return try decodeField(response["request"], as: RimeFlowHTTPRequestSpec.self)
  }

  func applyDevices(status: UInt16, body: String) throws -> [RimeFlowPeerDevice] {
    let raw = body.withCString { bodyPtr in
      library.clientApplyDevices(pointer, status, bodyPtr)
    }
    let response = try library.takeJSONObject(raw)
    return try decodeField(response["devices"], as: [RimeFlowPeerDevice].self)
  }

  func prepareRevokeDevice(targetDeviceID: String) throws -> RimeFlowHTTPRequestSpec {
    let raw = targetDeviceID.withCString { targetPtr in
      library.clientPrepareRevokeDevice(pointer, targetPtr)
    }
    let response = try library.takeJSONObject(raw)
    return try decodeField(response["request"], as: RimeFlowHTTPRequestSpec.self)
  }

  func applyRevoke(targetDeviceID: String, status: UInt16, body: String) throws -> UInt64 {
    let raw = targetDeviceID.withCString { targetPtr in
      body.withCString { bodyPtr in
        library.clientApplyRevoke(pointer, targetPtr, status, bodyPtr)
      }
    }
    let response = try library.takeJSONObject(raw)
    return (response["group_epoch"] as? NSNumber)?.uint64Value ?? 1
  }

  func preparePending(limit: UInt32 = 50) throws -> RimeFlowHTTPRequestSpec {
    let response = try library.takeJSONObject(library.clientPreparePending(pointer, limit))
    return try decodeField(response["request"], as: RimeFlowHTTPRequestSpec.self)
  }

  func processPending(status: UInt16, body: String, nowUnixMs: Int64) throws -> RimeFlowPendingBatch {
    let raw = body.withCString { bodyPtr in
      library.clientProcessPending(pointer, status, bodyPtr, nowUnixMs)
    }
    let response = try library.takeJSONObject(raw)
    let clipboards = try decodeField(response["clipboards"], as: [RimeFlowIncomingClipboard].self)
    let ackSequence = (response["ack_sequence"] as? NSNumber)?.uint64Value
    let needsPeerRefresh = (response["needs_peer_refresh"] as? Bool) ?? false
    return RimeFlowPendingBatch(
      clipboards: clipboards,
      ackSequence: ackSequence,
      needsPeerRefresh: needsPeerRefresh
    )
  }

  func prepareAck(serverSequence: UInt64) throws -> RimeFlowHTTPRequestSpec {
    let response = try library.takeJSONObject(library.clientPrepareAck(pointer, serverSequence))
    return try decodeField(response["request"], as: RimeFlowHTTPRequestSpec.self)
  }

  func applyAck(status: UInt16, body: String) throws -> UInt64 {
    let raw = body.withCString { bodyPtr in
      library.clientApplyAck(pointer, status, bodyPtr)
    }
    let response = try library.takeJSONObject(raw)
    return (response["cursor"] as? NSNumber)?.uint64Value ?? 0
  }

  func issueGroupRoster(nowUnixMs: Int64) throws -> String? {
    let response = try library.takeJSONObject(library.clientIssueGroupRoster(pointer, nowUnixMs))
    guard let roster = response["roster"] else {
      return nil
    }
    let data = try JSONSerialization.data(withJSONObject: roster)
    guard let json = String(data: data, encoding: .utf8) else {
      throw RimeFlowSyncError.invalidUTF8
    }
    return json
  }

  func prepareGroupRosterSend(rosterJSON: String, nowUnixMs: Int64) throws -> [RimeFlowHTTPRequestSpec] {
    let raw = rosterJSON.withCString { rosterPtr in
      library.clientPrepareGroupRosterSend(pointer, rosterPtr, nowUnixMs)
    }
    let response = try library.takeJSONObject(raw)
    return try decodeField(response["requests"], as: [RimeFlowHTTPRequestSpec].self)
  }

  func directStart(tcpPort: Int32 = 0, discoveryPort: Int32 = 0) throws -> RimeFlowDirectStatus {
    let response = try library.takeJSONObject(library.clientDirectStart(pointer, tcpPort, discoveryPort))
    return try decodeField(response, as: RimeFlowDirectStatus.self)
  }

  func directStop() throws {
    _ = try library.takeJSONObject(library.clientDirectStop(pointer))
  }

  func directStatus() throws -> RimeFlowDirectStatus {
    let response = try library.takeJSONObject(library.clientDirectStatus(pointer))
    return try decodeField(response, as: RimeFlowDirectStatus.self)
  }

  func directPollEvents(maxEvents: UInt32 = 32) throws -> [[String: Any]] {
    let response = try library.takeJSONObject(library.clientDirectPollEvents(pointer, maxEvents))
    return (response["events"] as? [[String: Any]]) ?? []
  }

  func directConnect(deviceID: String, host: String, port: Int32) throws {
    let raw = deviceID.withCString { devicePtr in
      host.withCString { hostPtr in
        library.clientDirectConnect(pointer, devicePtr, hostPtr, port)
      }
    }
    _ = try library.takeJSONObject(raw)
  }

  func directDispatchClipboard(
    text: String,
    nowUnixMs: Int64,
    sourceApp: String?
  ) throws -> (handled: Bool, delivered: [String], requests: [RimeFlowHTTPRequestSpec]) {
    let raw: UnsafeMutablePointer<CChar>? = text.withCString { textPtr in
      if let sourceApp, !sourceApp.isEmpty {
        return sourceApp.withCString { appPtr in
          library.clientDirectDispatchClipboard(pointer, textPtr, nowUnixMs, appPtr)
        }
      }
      return library.clientDirectDispatchClipboard(pointer, textPtr, nowUnixMs, nil)
    }
    let response = try library.takeJSONObject(raw)
    let handled = (response["handled"] as? Bool) ?? false
    let delivered = (response["delivered"] as? [String]) ?? []
    let requests = try decodeField(response["requests"], as: [RimeFlowHTTPRequestSpec].self)
    return (handled, delivered, requests)
  }

  private func decodeField<T: Decodable>(_ rawValue: Any?, as type: T.Type) throws -> T {
    guard let rawValue else {
      throw RimeFlowSyncError.invalidUTF8
    }
    let data = try JSONSerialization.data(withJSONObject: rawValue)
    return try JSONDecoder().decode(type, from: data)
  }

  private func parseWSAction(_ object: [String: Any]) throws -> RimeFlowWSAction {
    guard let action = object["action"] as? String else {
      throw RimeFlowSyncError.invalidUTF8
    }
    switch action {
    case "send_frame":
      return .sendFrame((object["json"] as? String) ?? "")
    case "fetch_pending":
      let after = (object["after"] as? NSNumber)?.uint64Value ?? 0
      let limit = (object["limit"] as? NSNumber)?.uint32Value ?? 50
      return .fetchPending(after: after, limit: limit)
    case "refresh_peers":
      return .refreshPeers
    case "emit_clipboard":
      let item = try decodeField(object, as: RimeFlowIncomingClipboard.self)
      return .emitClipboard(item)
    case "ack":
      let sequence = (object["server_sequence"] as? NSNumber)?.uint64Value ?? 0
      return .ack(sequence)
    case "fatal_auth":
      return .fatalAuth((object["code"] as? String) ?? "auth_revoked")
    case "close":
      let code = (object["code"] as? NSNumber)?.uint16Value ?? 1000
      let reason = (object["reason"] as? String) ?? ""
      return .close(code, reason)
    case "schedule_reconnect":
      let delayMs = (object["delay_ms"] as? NSNumber)?.uint64Value ?? 1000
      return .scheduleReconnect(delayMs)
    case "server_error":
      return .serverError((object["code"] as? String) ?? "server_error")
    default:
      throw RimeFlowSyncError.invalidUTF8
    }
  }
}
