import AppKit

// Apple revises the entire current recognition segment. Keep a watermark for
// words already acted on, even when punctuation or word spacing changes.
struct LiveSpeech {
  private var carried = ""
  private var consumed = ""
  private var full = ""
  private(set) var pending = ""

  private static func key(_ text: String) -> String {
    text.lowercased().filter { $0.isLetter || $0.isNumber }
  }
  private static func remainder(_ text: String, after prefix: String) -> String? {
    guard !prefix.isEmpty else { return text }
    var matched = prefix.startIndex
    for i in text.indices {
      let character = text[i]
      guard character.isLetter || character.isNumber else { continue }
      guard character.lowercased() == String(prefix[matched]) else { return nil }
      matched = prefix.index(after: matched)
      if matched == prefix.endIndex {
        let tail = String(text[text.index(after: i)...])
        // A revision within the last word isn't a new command.
        if let next = tail.first, next.isLetter || next.isNumber { return nil }
        return Intent.strip(tail, #"^[\s,.;:!?]+(?:(?:and then|and|then)\s+)?"#)
      }
    }
    return nil
  }

  static func complete(_ command: String) -> Bool {
    let text = Intent.clean(command).lowercased()
    guard !QuickCommand.incomplete(command), !key(text).isEmpty else { return false }
    if [
      "and", "then", "and then", "please", "hey", "um", "uh", "okay", "ok", "can you",
      "could you", "i want", "i need", "open up", "switch to", "search for", "stop listening to",
      "show me", "take me", "please open", "please click", "go to", "go ahead", "let me",
    ].contains(text) {
      return false
    }
    return command.filter { "\"“”".contains($0) }.count.isMultiple(of: 2)
  }

  // Only split at an explicit action boundary. Leave searches, literal text
  // and open-ended questions together for the normal intent router.
  private static func boundary(in text: String) -> Range<String.Index>? {
    guard
      let range = text.range(
        of:
          #"(?i),?\s+(?:and then|then|and)\s+(?=(?:open|launch|switch|click|tap|scroll|select|press|type|play|search|find|show|draw|annotate)\b)"#,
        options: .regularExpression)
    else { return nil }
    let first = String(text[..<range.lowerBound])
    let clean = Intent.clean(first).lowercased()
    guard complete(first),
      clean.range(
        of: #"^(?:open|launch|switch|click|tap|scroll|press|select|go|play)\b"#,
        options: .regularExpression) != nil,
      !clean.contains("search "), !clean.contains("type ")
    else { return nil }
    return range
  }

  mutating func update(_ fragment: String, final: Bool) -> [String] {
    let text = fragment.trimmingCharacters(in: .whitespacesAndNewlines)
    full = [carried, text].filter { !$0.isEmpty }.joined(separator: " ")
    var commands: [String] = []
    // If an already executed prefix is revised, never resend it as a new action.
    pending = Self.remainder(full, after: consumed) ?? ""
    while let boundary = Self.boundary(in: pending) {
      commands.append(String(pending[..<boundary.lowerBound]))
      pending = String(pending[boundary.upperBound...])
      consumed = Self.key(String(full.dropLast(pending.count)))
    }
    if final {
      if let command = commit() { commands.append(command) }
      carried = pending
      consumed = ""
      full = carried
    }
    return commands
  }

  mutating func discard() {
    if !carried.isEmpty {
      carried = ""
      full = ""
    }
    consumed = Self.key(full)
    pending = ""
  }

  mutating func commit() -> String? {
    guard Self.complete(pending) else { return nil }
    let command = pending
    consumed = Self.key(full)
    carried = ""
    pending = ""
    return command
  }
}

extension Session {
  func hear(_ fragment: String, final: Bool) {
    guard listening else { return }
    let before = liveSpeech.pending
    let ready = liveSpeech.update(fragment, final: final)
    transcript = liveSpeech.pending
    for command in ready {
      guard listening else { return }
      acceptSpeech(command)
    }
    guard listening, final || before != transcript else { return }
    settleSpeech?.cancel()
    guard LiveSpeech.complete(transcript) else { return }
    let id = recordingID
    let text = Intent.clean(transcript).lowercased()
    let delay =
      text.hasPrefix("type ") || text.hasPrefix("search ") || text.hasPrefix("write ") ? 1150 : 720
    settleSpeech = Task { [weak self] in
      // Prepare a local observation during the stability window, without
      // displacing another task's observation or contacting a provider.
      try? await Task.sleep(for: .milliseconds(delay - 280))
      guard let self, !Task.isCancelled, id == self.recordingID, self.listening else { return }
      if !self.busy, self.work == nil, self.attachment == nil, self.permissions.read,
        !self.web.active,
        let pid = NSWorkspace.shared.frontmostApplication?.processIdentifier, pid != getpid()
      {
        self.preview.prepare(pid)
      }
      try? await Task.sleep(for: .milliseconds(280))
      guard !Task.isCancelled, id == self.recordingID, self.listening,
        let command = self.liveSpeech.commit()
      else { return }
      self.transcript = ""
      self.acceptSpeech(command)
    }
  }

  private func acceptSpeech(_ command: String) {
    let normalized = Intent.clean(command).lowercased()
    if ["stop listening", "turn off the microphone", "mute microphone"].contains(normalized) {
      endListening()
      return
    }
    if ["stop", "stop now", "stop task", "cancel", "cancel task", "stop skydive"].contains(
      normalized)
    {
      cancelActions()
      return
    }
    // Never replace an in-flight click, or let two tasks operate the desktop at once.
    speechQueue.append(command)
    advanceSpeech()
  }

  func advanceSpeech() {
    guard work == nil, !busy, !speechQueue.isEmpty else { return }
    let command = speechQueue.removeFirst()
    submit(command, dictated: true)
  }

  func discardPendingActions() {
    speechQueue.removeAll()
    settleSpeech?.cancel()
    liveSpeech.discard()
    transcript = ""
  }

  func cancelActions() {
    discardPendingActions()
    inFlight = []
    interrupt()
    cards.clear()
    answer = "Stopped."
  }
}
