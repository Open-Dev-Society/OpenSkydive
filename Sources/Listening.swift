import AppKit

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

  func beginListening() {
    guard !listening, review.isEmpty else { return }
    silence()
    if !busy {
      failed = false
      answer = ""
    }
    listening = true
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
            guard let self, self.recordingID == id else { return }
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
            if !self.microphoneReady { self.microphoneReady = true }
            self.level = volume
          },
          failed: { [weak self] message in
            guard let self, self.recordingID == id else { return }
            self.speechError(message)
          })
        guard self.recordingID == id, self.listening else { return }
        // Engine startup can succeed before input is delivered. Silent buffers
        // count as live audio. Losing the device must never leave a stale mic.
        let start = ProcessInfo.processInfo.systemUptime
        self.audioWatch = Task { [weak self] in
          while !Task.isCancelled {
            try? await Task.sleep(for: .seconds(1))
            guard !Task.isCancelled, let self, self.recordingID == id, self.listening else {
              return
            }
            let elapsed = ProcessInfo.processInfo.systemUptime - (self.lastAudio ?? start)
            if elapsed >= 1.5, self.microphoneReady {
              self.microphoneReady = false
              self.level = 0
            }
            if elapsed >= 6 {
              self.speechError(
                "No audio from the microphone. Check your input device and start voice again.")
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
}
