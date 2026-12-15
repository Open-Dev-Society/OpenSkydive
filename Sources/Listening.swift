import AppKit

extension Session {
  var rightControlName: String {
    if voiceRow { return "Cancel listening" }
    if active { return "Stop task" }
    return expanded ? "Collapse notch" : "Show microphone"
  }
  func useRightControl() {
    if active { stop() } else if expanded { hide() } else { showVoice() }
  }
  func toggleMicrophone() {
    guard !finishingSpeech, review.isEmpty else { return }
    if listening { endListening() } else { beginListening() }
  }

  func beginListening() {
    guard !listening, !finishingSpeech, review.isEmpty else { return }
    if busy { interrupt() }
    mute()
    failed = false
    answer = ""
    listening = true
    expanded = false
    let id = recordingID
    listeningTask = Task { [weak self] in
      guard let self, self.recordingID == id, self.listening else { return }
      do {
        try await self.voice.begin(
          receive: { [weak self] text, final in
            guard let self, self.recordingID == id else { return }
            self.hear(text, final: final)
          },
          level: { [weak self] volume in
            guard let self, self.recordingID == id, self.listening else { return }
            self.level = volume
          },
          failed: { [weak self] message in
            guard let self, self.recordingID == id else { return }
            self.speechError(message)
          })
        guard self.recordingID == id, self.listening else { return }
        // Recognition can finish multiple utterances during one open microphone session.
        // Only toggleMicrophone requests submission.
        self.microphoneReady = true
      } catch {
        if !Task.isCancelled && id == self.recordingID && self.listening {
          self.speechError(error.localizedDescription)
        }
      }
    }
  }
}
