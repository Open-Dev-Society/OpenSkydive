import AppKit
import OSLog

private let micLog = Logger(subsystem: "org.opendevsociety.openskydive", category: "microphone")

extension Session {
  var rightControlName: String {
    if listening { return busy ? "Working · Stop listening" : "Stop listening" }
    if active { return "Stop task" }
    return expanded ? "Collapse notch" : "Show microphone"
  }
  func useRightControl() {
    if listening {
      endListening()
    } else if active {
      stop()
    } else if expanded {
      hide()
    } else {
      showVoice()
    }
  }
  func toggleMicrophone() {
    if listening { endListening() } else { beginListening() }
  }

  func beginListening(reconnecting: Bool = false) {
    guard !listening, review.isEmpty else { return }
    silence()
    if !busy {
      failed = false
      answer = ""
    }
    listening = true
    if !reconnecting { micRecoveryUsed = false }
    micReconnecting = reconnecting
    voice.onReplyInterruption = { [weak self] in self?.silence() }
    expanded = false
    let id = recordingID
    listeningTask = Task { [weak self] in
      guard let self, self.recordingID == id, self.listening else { return }
      do {
        self.voice.decoding = { [weak self] decoding in
          guard let self, self.listening, self.recordingID == id else { return }
          self.transcribing = decoding
          guard decoding, !self.busy, self.work == nil,
            self.permissions.read, self.attachment == nil, !self.web.active,
            let pid = NSWorkspace.shared.frontmostApplication?.processIdentifier, pid != getpid()
          else { return }
          self.preview.prepare(pid)
        }
        try await self.voice.begin(
          receive: { [weak self] text, final in
            guard let self, self.recordingID == id, !self.isReplyEcho(text) else { return }
            if text == "[unclear]" {
              if !self.busy { self.present(.error, "I couldn’t make out that command. Still listening.") }
              return
            }
            self.hear(text, final: final)
          },
          level: { [weak self] volume in
            guard let self, self.recordingID == id, self.listening else { return }
            if volume >= 0.055 && self.utteranceDestination == nil {
              self.utteranceDestination = TaskDestination.capture()
            }
            self.lastAudio = ProcessInfo.processInfo.systemUptime
            if !self.microphoneReady {
              let route = self.voice.replyOutput == nil ? "direct input" : "echo cancellation"
              micLog.info("Receiving microphone audio through \(route, privacy: .public)")
              self.microphoneReady = true
            }
            if self.micReconnecting { self.micReconnecting = false }
            self.level = volume
          },
          preview: { [weak self] phrase in
            guard let self, self.recordingID == id, self.listening, !self.isReplyEcho(phrase) else { return }
            self.lastHeard = phrase
          },
          rolling: { [weak self] phrase in
            guard let self, self.recordingID == id, self.listening, !self.isReplyEcho(phrase) else { return }
            self.hear(phrase, final: false, rolling: true)
          },
          enableDuplex: self.speechMode != .off,
          failed: { [weak self] message in
            guard let self, self.recordingID == id else { return }
            self.recoverListening(message)
          })
        guard self.recordingID == id, self.listening else { return }
        // Engine startup can succeed before input is delivered. Silent buffers
        // count as live audio. Losing the device must never leave a stale mic.
        let start = ProcessInfo.processInfo.systemUptime
        self.audioWatch = Task { [weak self] in
          while !Task.isCancelled {
            try? await Task.sleep(for: .milliseconds(300))
            guard !Task.isCancelled, let self, self.recordingID == id, self.listening else {
              return
            }
            let elapsed = ProcessInfo.processInfo.systemUptime - (self.lastAudio ?? start)
            if elapsed >= 1.5, self.microphoneReady {
              self.microphoneReady = false
              self.level = 0
            }
            let timeout = self.voice.replyOutput == nil ? 5.0 : 2.5
            if elapsed >= timeout || (elapsed >= 0.6 && !self.voice.captureRunning) {
              self.recoverListening(
                "No audio from the microphone. Check Sound → Input in System Settings.",
                inputStalled: true)
              return
            }
          }
        }
      } catch {
        if !Task.isCancelled && id == self.recordingID && self.listening {
          self.speechError(error.localizedDescription)
        }
      }
    }
  }

  private func recoverListening(_ error: String, inputStalled: Bool = false) {
    let useDirectInput = inputStalled && voice.replyOutput != nil
    guard listening, (useDirectInput || !micRecoveryUsed), review.isEmpty else {
      if listening { speechError(error) }
      return
    }
    if useDirectInput {
      micLog.notice("Echo-cancelling input stalled. Reopening the microphone with direct input.")
      voice.fallBackToDirectInput()
    } else {
      micRecoveryUsed = true
    }
    let previousTranscript = lastHeard
    silence()
    endListening()
    beginListening(reconnecting: true)
    lastHeard = previousTranscript
  }
}
