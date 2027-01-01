import AppKit
import Carbon
import Foundation

final class RimeFlowVoiceController {
  static let shared = RimeFlowVoiceController()

  private let queue = DispatchQueue(label: "io.github.tianwening.rimeflow.voice.controller")
  private let audio = RimeFlowVoiceAudioCapture()
  private let preferences = RimeFlowVoicePreferencesStore.shared
  private let packages = RimeFlowVoicePackageManager.shared
  private let stateLock = NSLock()

  private var activeToken: UUID?
  private var activeOwner: ObjectIdentifier?
  private var activePipeline: RimeFlowVoicePipeline?
  private var latestPartial = ""
  private var finalCallback: ((String) -> Void)?
  private var ending = false
  private var publicActive = false
  private var publicToken: UUID?

  private init() {}

  var isActive: Bool {
    stateLock.lock()
    defer { stateLock.unlock() }
    return publicActive
  }

  /// Synchronous shortcut check for the input-method event path. Work is
  /// always dispatched to the voice queue before touching audio or helper IO.
  func handle(
    event: NSEvent,
    owner: AnyObject,
    anchor: @escaping () -> NSRect,
    onFinal: @escaping (String) -> Void
  ) -> Bool {
    guard !SquirrelApp.isUpstreamIdentity, preferences.isEnabled else {
      return false
    }
    let shortcut = preferences.shortcut
    if shortcut.matchesPress(event) {
      if IsSecureEventInputEnabled() {
        DispatchQueue.main.async {
          RimeFlowVoiceHUDController.shared.showError(
            RimeFlowVoiceError.secureInput.errorDescription ?? "安全输入中"
          )
        }
        return true
      }
      let ownerID = ObjectIdentifier(owner)
      let inputRect = anchor()
      queue.async {
        self.begin(owner: ownerID, anchor: inputRect, onFinal: onFinal)
      }
      return true
    }
    if shortcut.matchesRelease(event) {
      end(owner: owner)
      return true
    }
    if isActive, event.type == .keyDown {
      if event.keyCode == 53 {
        cancel(owner: owner)
        return true
      }
      cancel(owner: owner)
      return false
    }
    return false
  }

  func end(owner: AnyObject) {
    let ownerID = ObjectIdentifier(owner)
    queue.async { [self] in
      guard self.activeOwner == ownerID, let token = self.activeToken else {
        return
      }
      guard let pipeline = self.activePipeline else {
        self.abortOnQueue(showError: nil)
        return
      }
      self.ending = true
      let partial = self.latestPartial
      DispatchQueue.main.async { [weak self] in
        guard self?.isCurrent(token) == true else {
          return
        }
        RimeFlowVoiceHUDController.shared.setProcessing(text: partial)
      }
      self.audio.stop()
      pipeline.finish()
    }
  }

  func cancel(owner: AnyObject) {
    let ownerID = ObjectIdentifier(owner)
    queue.async {
      guard self.activeOwner == ownerID else {
        return
      }
      self.abortOnQueue(showError: nil)
    }
  }

  func cancelAll() {
    queue.async {
      self.abortOnQueue(showError: nil)
    }
  }

  func shutdownForSettingsChange() {
    queue.async {
      self.abortOnQueue(showError: nil)
      RimeFlowVoiceHelperConnection.shared.shutdown()
    }
  }

  func prewarmIfReady() {
    guard !SquirrelApp.isUpstreamIdentity,
          preferences.isEnabled,
          let installation = packages.currentInstallation() else {
      return
    }
    RimeFlowVoiceHelperConnection.shared.prewarm(
      helperURL: installation.helperURL,
      modelDirectory: installation.modelDirectory
    ) { _ in }
  }

  private func begin(
    owner: ObjectIdentifier,
    anchor: NSRect,
    onFinal: @escaping (String) -> Void
  ) {
    abortOnQueue(showError: nil)
    let token = UUID()
    activeToken = token
    activeOwner = owner
    latestPartial = ""
    finalCallback = onFinal
    ending = false
    setPublicState(active: true, token: token)

    guard preferences.isEnabled,
          let installation = packages.currentInstallation() else {
      failOnQueue(token: token, error: RimeFlowVoiceError.notInstalled)
      return
    }
    DispatchQueue.main.async { [weak self] in
      guard self?.isCurrent(token) == true else {
        return
      }
      RimeFlowVoiceHUDController.shared.showPreparing(anchor: anchor)
    }
    RimeFlowVoiceAudioCapture.requestMicrophoneAccess { [weak self] result in
      guard let self else {
        return
      }
      self.queue.async {
        guard self.activeToken == token else {
          return
        }
        switch result {
        case let .failure(error):
          self.failOnQueue(token: token, error: error)
        case .success:
          self.startSessionOnQueue(
            token: token,
            installation: installation,
            anchor: anchor
          )
        }
      }
    }
  }

  private func startSessionOnQueue(
    token: UUID,
    installation: RimeFlowVoiceInstallation,
    anchor: NSRect
  ) {
    let pipeline = RimeFlowVoicePipeline(
      helperURL: installation.helperURL,
      modelDirectory: installation.modelDirectory,
      onPartial: { [weak self] text in
        guard let self else {
          return
        }
        self.queue.async {
          guard self.activeToken == token else {
            return
          }
          self.latestPartial = text
          DispatchQueue.main.async {
            guard self.isCurrent(token) else {
              return
            }
            RimeFlowVoiceHUDController.shared.updatePartial(text)
          }
        }
      },
      onAmplitude: { [weak self] amplitude in
        DispatchQueue.main.async {
          guard self?.isCurrent(token) == true else {
            return
          }
          RimeFlowVoiceHUDController.shared.updateAmplitude(amplitude)
        }
      },
      onFinal: { [weak self] text in
        guard let self else {
          return
        }
        self.queue.async {
          guard self.activeToken == token else {
            return
          }
          let callback = self.finalCallback
          self.completeOnQueue()
          DispatchQueue.main.async {
            RimeFlowVoiceHUDController.shared.hide()
            if !text.isEmpty {
              callback?(text)
            }
          }
        }
      },
      onError: { [weak self] message in
        guard let self else {
          return
        }
        self.queue.async {
          guard self.activeToken == token else {
            return
          }
          self.completeOnQueue()
          DispatchQueue.main.async {
            RimeFlowVoiceHUDController.shared.showError(message)
          }
        }
      }
    )
    activePipeline = pipeline
    pipeline.start()
    audio.start(
      onSamples: { [weak pipeline] samples in
        pipeline?.append(samples: samples)
      },
      completion: { [weak self] result in
        guard let self else {
          return
        }
        self.queue.async {
          guard self.activeToken == token else {
            self.audio.stop()
            return
          }
          switch result {
          case let .failure(error):
            self.failOnQueue(token: token, error: error)
          case .success:
            guard !self.ending else {
              return
            }
            DispatchQueue.main.async {
              guard self.isCurrent(token) else {
                return
              }
              RimeFlowVoiceHUDController.shared.showListening(anchor: anchor)
            }
          }
        }
      }
    )
  }

  private func failOnQueue(token: UUID, error: Error) {
    guard activeToken == token else {
      return
    }
    let message = (error as? LocalizedError)?.errorDescription ?? "语音输入不可用"
    abortOnQueue(showError: message)
  }

  private func abortOnQueue(showError: String?) {
    activePipeline?.cancel()
    activePipeline = nil
    audio.stop()
    clearOnQueue()
    DispatchQueue.main.async {
      if let showError {
        RimeFlowVoiceHUDController.shared.showError(showError)
      } else {
        RimeFlowVoiceHUDController.shared.hide()
      }
    }
  }

  private func completeOnQueue() {
    activePipeline = nil
    audio.stop()
    clearOnQueue()
  }

  private func clearOnQueue() {
    activeToken = nil
    activeOwner = nil
    latestPartial = ""
    finalCallback = nil
    ending = false
    setPublicState(active: false, token: nil)
  }

  private func setPublicState(active: Bool, token: UUID?) {
    stateLock.lock()
    publicActive = active
    publicToken = token
    stateLock.unlock()
  }

  private func isCurrent(_ token: UUID) -> Bool {
    stateLock.lock()
    defer { stateLock.unlock() }
    return publicToken == token
  }
}
