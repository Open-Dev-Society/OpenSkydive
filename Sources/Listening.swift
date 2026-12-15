import AppKit

// Monotonic times keep idle detection independent of wall-clock adjustments.
struct ListeningPause {
  let started: TimeInterval
  var changed: TimeInterval?
  var audible: TimeInterval?
  private var previous = ""
  init(now: TimeInterval) { started = now }

  mutating func words(_ fragment: String, now: TimeInterval) {
    let normalized = fragment.lowercased().filter { $0.isLetter || $0.isNumber }
    guard !normalized.isEmpty, normalized != previous else { return }
    previous = normalized
    changed = now
  }
  mutating func sound(_ level: Double, now: TimeInterval) {
    if level > 0.16 { audible = now }
  }
  func shouldFinish(now: TimeInterval, unfinished: Bool) -> Bool {
    guard let changed else { return now - started >= 8 }
    let gap = now - changed
    guard gap >= (unfinished ? 3.5 : 1.6) else { return false }
    // Wait for the recognizer if the next word is already being spoken.
    // A fan or music must not keep the microphone open indefinitely.
    return gap >= 4 || now - (audible ?? started) >= 0.55
  }
}

extension Session {
  var rightControlName: String {
    listening ? "Finish speaking" : active ? "Stop task" : "Start listening"
  }
  func useRightControl() {
    if active && !listening { stop() } else { toggleMicrophone() }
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
    expanded = false
    resign()
    listening = true
    present(.listening, "Starting microphone…")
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
            self.pause?.sound(volume, now: ProcessInfo.processInfo.systemUptime)
          },
          failed: { [weak self] message in
            guard let self, self.recordingID == id else { return }
            self.speechError(message)
          })
        guard self.recordingID == id, self.listening else { return }
        self.pause = ListeningPause(now: ProcessInfo.processInfo.systemUptime)
        self.present(.listening, "Listening…")
        var preparedAt: TimeInterval?
        while self.listening && id == self.recordingID {
          try await Task.sleep(for: .milliseconds(100))
          let now = ProcessInfo.processInfo.systemUptime
          if let changed = self.pause?.changed, now - changed > 1.15,
            preparedAt != changed, self.attachment == nil, self.permissions.read, !self.web.active,
            let pid = NSWorkspace.shared.frontmostApplication?.processIdentifier, pid != getpid()
          {
            self.preview.prepare(pid)
            preparedAt = changed
          }
          if self.pause?.shouldFinish(
            now: ProcessInfo.processInfo.systemUptime,
            unfinished: QuickCommand.incomplete(self.transcript)) == true
          {
            self.endListening()
            return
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
