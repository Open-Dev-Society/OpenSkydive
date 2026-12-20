import AppKit

// Skip only clauses already acted on within the same recognition segment.
// Never require a new utterance to start with the text of an earlier request.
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
    if text.hasPrefix("remember "),
      ["is", "at", "prefer"].contains(text.components(separatedBy: " ").last ?? "")
    {
      return false
    }
    if let parts = Intent.group(text, #"^(.+?)(?: (?:on |at )?port| colon|:)$"#),
      Intent.localURL(Intent.strip(parts[0], Intent.opening)) != nil
    {
      return false
    }
    if [
      "i prefer", "i use", "my browser is", "my preference is", "remember", "remember that",
      "forget", "and", "then", "and then", "please", "hey", "um", "uh",
      "okay", "ok", "can you",
      "could you", "you", "i", "it", "me", "ok you", "thank", "i want", "i need",
      "actually", "instead", "no",
      "open up", "switch to", "search for", "stop listening to",
      "show me", "take me", "please open", "please click", "go to", "go ahead", "let me",
    ].contains(text) {
      return false
    }
    return command.filter { "\"“”".contains($0) }.count.isMultiple(of: 2)
  }

  // A known destination or direction needs little settling time. Keep
  // open-ended text together, especially if a search destination comes last.
  static func timing(_ text: String) -> (delay: Int, observe: Bool) {
    if ["cancel", "cancel task", "stop listening", "stop task"].contains(text)
      || Intent.asksForDefaultBrowser(text) || Intent.appCommand(text) != nil
    {
      return (240, false)
    }
    if text != "scroll", QuickCommand.scroll(text) != nil { return (240, true) }
    if Intent.sites[Intent.key(Intent.strip(text, Intent.opening))] != nil {
      return (240, false)
    }
    if let url = Intent.localURL(Intent.strip(text, Intent.opening)), url.port == nil {
      // The speaker may still be about to supply the port.
      return (950, false)
    }
    if [
      "remember ", "forget ", "i prefer ", "i use ", "my preference is ", "my browser is ",
      "i usually use ", "i always use ",
    ].contains(where: { text.hasPrefix($0) }) {
      return (1150, false)
    }
    if ["type ", "insert text ", "write ", "search ", "find ", "look up "].contains(where: {
      text.hasPrefix($0)
    }) {
      return (950, true)
    }
    return (520, true)
  }

  // Only split at an explicit action boundary. Leave searches, literal text
  // and open-ended questions together for the normal intent router.
  private static func boundary(in text: String) -> Range<String.Index>? {
    guard
      let range = text.range(
        of:
          #"(?i)(?:,?\s+(?:and then|then|and)\s+|[.!?]\s+)(?=(?:open|launch|switch|click|tap|scroll|select|press|type|play|search|find|show|draw|annotate)\b)"#,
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

  mutating func commit() -> String? {
    guard Self.complete(pending) else { return nil }
    let command = pending
    self = LiveSpeech()
    return command
  }
}

struct SpokenStep {
  let command: String
  let startsTurn: Bool
  let independent: Bool
  let destination: TaskDestination?

  init(_ command: String, startsTurn: Bool, destination: TaskDestination? = nil) {
    self.command = command
    self.destination = destination
    self.startsTurn = startsTurn && Intent.group(command, #"^(?:and|then|next)\b"#) == nil
    guard self.startsTurn, ForegroundIntent.label(command) == nil,
      Intent.navigation(command).tab == .automatic,
      Intent.strip(Intent.clean(command), Intent.opening) != Intent.clean(command)
    else {
      independent = false
      return
    }
    switch Intent.resolve(command) {
    case .app, .web, .folder: independent = true
    default: independent = false
    }
  }

  var canStartAfterFailure: Bool {
    independent || (startsTurn && (QuickCommand.scroll(command) != nil
      || ForegroundIntent.label(command) != nil))
  }

  static func correction(_ command: String) -> String? {
    guard let text = Intent.group(
      command, #"^\s*(?:actually[, ]+|instead[, ]+|no,\s*(?:instead[, ]+)?)(.+)$"#
    )?.first, LiveSpeech.complete(text)
    else { return nil }
    return text
  }
}

struct DirectionChanged: Error {}

extension Session {
  func hear(_ fragment: String, final: Bool, rolling: Bool = false) {
    guard listening else { return }
    let before = liveSpeech.pending
    // A fresh, complete navigation command supersedes an abandoned
    // fragment such as “open the …”. Never splice it onto literal dictation.
    let corrected = memory.correctSpeech(fragment)
    if !corrected.isEmpty { lastHeard = corrected }
    if rolling {
      let old = priorRollingTranscript
      priorRollingTranscript = corrected
      // Only expose clause boundaries that survived two observations. The
      // final transcript owns the unfinished tail.
      let prefix = corrected.commonPrefix(with: old)
      let next = corrected.dropFirst(prefix.count).first
      let stable = next?.isWhitespace == true
        ? prefix
        : String(prefix.prefix(upTo: prefix.lastIndex(where: \.isWhitespace) ?? prefix.startIndex))
      guard !stable.isEmpty else { return }
      dispatchSpeech(liveSpeech.update(stable, final: false), final: false)
      return
    }
    if final && !continuingSpeech && !before.isEmpty && !LiveSpeech.complete(before),
      !Intent.clean(before).lowercased().hasPrefix("type "),
      SpokenStep(corrected, startsTurn: true).independent
    {
      liveSpeech = LiveSpeech()
      continuingSpeech = false
    }
    let ready = liveSpeech.update(corrected, final: final)
    transcript = liveSpeech.pending
    if final { priorRollingTranscript = "" }
    dispatchSpeech(ready, final: final)
    guard listening, final || before != transcript else { return }
    settleSpeech?.cancel()
    guard LiveSpeech.complete(transcript) else { return }
    let id = recordingID
    let text = Intent.clean(transcript).lowercased()
    let (delay, observe) = LiveSpeech.timing(text)
    let observationLead = min(280, delay)
    settleSpeech = Task { [weak self] in
      // Prepare a local observation during the stability window, without
      // displacing another task's observation or contacting a provider.
      try? await Task.sleep(for: .milliseconds(delay - observationLead))
      guard let self, !Task.isCancelled, id == self.recordingID, self.listening else { return }
      if observe, !self.busy, self.work == nil, self.attachment == nil,
        self.permissions.read,
        !self.web.active,
        let pid = NSWorkspace.shared.frontmostApplication?.processIdentifier, pid != getpid()
      {
        self.preview.prepare(pid)
      }
      try? await Task.sleep(for: .milliseconds(observationLead))
      while !Task.isCancelled && self.voice.hearingSpeech {
        try? await Task.sleep(for: .milliseconds(80))
      }
      guard !Task.isCancelled, id == self.recordingID, self.listening,
        let command = self.liveSpeech.commit()
      else { return }
      // Rotate before dispatch, independently of how long the desktop task takes.
      self.voice.startSegment()
      self.transcript = ""
      self.acceptSpeech(command, startsTurn: !self.continuingSpeech)
      self.continuingSpeech = false
      self.utteranceDestination = nil
    }
  }

  private func dispatchSpeech(_ commands: [String], final: Bool) {
    for (index, command) in commands.enumerated() {
      guard listening else { return }
      acceptSpeech(command, startsTurn: index == 0 && !continuingSpeech)
      continuingSpeech = true
    }
    if final && transcript.isEmpty {
      continuingSpeech = false
      utteranceDestination = nil
    }
  }

  private func acceptSpeech(_ command: String, startsTurn: Bool) {
    let normalized = Intent.clean(command).lowercased()
    if ["stop listening", "turn off the microphone", "mute microphone"].contains(normalized) {
      endListening()
      return
    }
    if ["stop sharing", "stop sharing the window", "stop sharing all displays", "stop screen sharing"].contains(normalized) {
      stopSharing()
      return
    }
    if ["stop", "stop now", "stop task", "cancel", "cancel task", "stop skydive"].contains(
      normalized)
    {
      cancelActions()
      return
    }
    let target = startsTurn ? utteranceDestination ?? TaskDestination.capture() : nil
    if startsTurn, let correction = SpokenStep.correction(command) {
      // Supersede queued instructions from the old direction. When input is
      // already being delivered, change direction at the next safe checkpoint.
      let continuation = SpokenStep(correction, startsTurn: true, destination: destination ?? target)
      if busy {
        speechQueue = [continuation]
        directionChangePending = true
        if awaitingPlan {
          interrupt()
        } else if authorization != nil {
          approve(false)
        }
      } else {
        speechQueue.append(SpokenStep(correction, startsTurn: true, destination: target))
      }
    } else {
      speechQueue.append(SpokenStep(command, startsTurn: startsTurn, destination: target))
    }
    advanceSpeech()
  }

  func checkForDirectionChange() throws {
    try Task.checkCancellation()
    if directionChangePending { throw DirectionChanged() }
  }

  func advanceSpeech() {
    guard work == nil, !busy, !speechQueue.isEmpty else { return }
    directionChangePending = false
    let command = speechQueue.removeFirst()
    submit(command.command, dictated: true,
      target: command.startsTurn ? command.destination : destination, continuingTask: !command.startsTurn)
  }

  func discardPendingActions() {
    speechQueue.removeAll()
    settleSpeech?.cancel()
    if listening && !liveSpeech.pending.isEmpty { voice.startSegment() }
    liveSpeech = LiveSpeech()
    utteranceDestination = nil
    continuingSpeech = false
    transcript = ""
  }

  func cancelActions() {
    discardPendingActions()
    visualQuestionToShare = nil
    inFlight = []
    interrupt()
    cards.clear()
    answer = "Stopped."
  }
}
