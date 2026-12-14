import AppKit
import ApplicationServices

enum LocalRequest: Equatable {
  case practice
  case type(String)
  case find(String)

  static func parse(_ raw: String, insidePractice: Bool = false) -> LocalRequest? {
    let lower = Intent.clean(raw).lowercased()
    if let words = Intent.group(
      raw, #"^\s*(?:(?:please|can you|could you)\s+)?(?:type|insert text)\s+(.+?)\s*$"#)?.first
    {
      let quoted =
        (words.first == "\"" && words.last == "\"") || (words.first == "“" && words.last == "”")
      if quoted && words.count > 2 { return .type(String(words.dropFirst().dropLast())) }
      if words.range(
        of:
          #"(?i)\s+(?:into|inside|in the|in my|then|and (?:send|press|hit|click|open|submit))\s+"#,
        options: .regularExpression) == nil,
        !["here", "this", "it", "there"].contains(words.lowercased())
      {
        return .type(words)
      }
      return nil
    }
    if let term = Intent.group(
      Intent.clean(raw),
      #"^(?:find|search(?: for)?) (.+?) (?:in|on) (?:this|the current|current) (?:app|page|window|document|tab)$"#
    )?.first {
      return .find(term)
    }
    if lower == "play with me" || lower == "play against me"
      || (lower.contains("chess") && !lower.contains("chess.com")
        && lower.range(
          of:
            #"\b(practice|practise|teach|train|training|offline|unrated|bot|opponent|computer|with me|against me)\b|^(?:let.s |let us )?play (?:a game of )?chess$"#,
          options: .regularExpression) != nil)
      || (lower.contains("chess")
        && lower.range(
          of:
            #"\b(not (?:a )?(?:live|rated)|no matchmaking|no live|offline|against me|with me|practice|unrated)\b"#,
          options: .regularExpression) != nil)
      || (insidePractice && lower == "play chess")
    {
      return .practice
    }
    return nil
  }
}

extension Session {
  func practice() async throws -> String {
    let url = Bundle.main.bundleURL.deletingLastPathComponent().appendingPathComponent(
      "Chess Practice.app")
    guard Bundle(url: url)?.bundleIdentifier == "org.opendevsociety.openskydive.chess" else {
      throw Problem("The Chess Practice app is missing from the OpenSkydive build folder.")
    }
    let instance = try await NSWorkspace.shared.openApplication(at: url, configuration: .init())
    instance.activate()
    return
      "Opened unrated Chess Practice. Move a piece or enter e4. Use the opponent menu to choose your AI or teach both sides."
  }
  func direct(_ command: LocalRequest) async throws -> String {
    if command == .practice { return try await practice() }
    guard permissions.ready else { throw Problem(Native.access) }
    guard let front = NSWorkspace.shared.frontmostApplication, front.processIdentifier != getpid()
    else {
      throw Problem("Focus a text field in the app you want to use.")
    }
    let pid = front.processIdentifier
    let name = front.localizedName ?? "the active app"
    let text: String
    let finding: Bool
    switch command {
    case .type(let value):
      text = value
      finding = false
    case .find(let value):
      text = value
      finding = true
    case .practice: return try await practice()
    }
    guard text.utf8.count <= 10000, !text.isEmpty,
      text.rangeOfCharacter(from: .controlCharacters) == nil
    else {
      throw Problem("Use a single line up to 10,000 bytes.")
    }
    let root = AXUIElementCreateApplication(pid)
    AXUIElementSetMessagingTimeout(root, 0.65)
    func focused() -> AXUIElement? { Native.attr(root, kAXFocusedUIElementAttribute) }
    let old = focused()
    if strictReview
      || [
        "com.apple.Terminal", "com.googlecode.iterm2", "com.apple.systempreferences",
        "com.apple.Passwords", "com.apple.dt.Xcode",
      ].contains(front.bundleIdentifier ?? "")
    {
      status = "Review"
      review = (finding ? "Find in " : "Type in ") + name + "\n" + text
      let ok = await withCheckedContinuation { authorization = $0 }
      try Task.checkCancellation()
      guard ok else { return "Cancelled." }
    }
    func ensureFront() throws {
      try Task.checkCancellation()
      guard front.isActive, NSWorkspace.shared.frontmostApplication?.processIdentifier == pid else {
        throw Problem("The active app changed. No text was entered.")
      }
    }
    try ensureFront()
    if finding {
      status = "Finding in " + name
      guard let down = CGEvent(keyboardEventSource: nil, virtualKey: 3, keyDown: true),
        let up = CGEvent(keyboardEventSource: nil, virtualKey: 3, keyDown: false)
      else { throw Problem("Couldn’t open Find.") }
      down.flags = .maskCommand
      up.flags = .maskCommand
      down.postToPid(pid)
      up.postToPid(pid)
      for _ in 0..<14 {
        try await Task.sleep(for: .milliseconds(85))
        try ensureFront()
        if let field = focused(), field != old, Native.isEditable(field) { break }
      }
    }
    guard let field = focused(), Native.isEditable(field) else {
      throw Problem("Choose an editable, non-password text field in " + name + " and retry.")
    }
    if finding {
      let sub: String = Native.attr(field, kAXSubroleAttribute) ?? ""
      guard field != old || sub == "AXSearchField" else {
        throw Problem("I couldn’t confirm the Find field. No text was entered.")
      }
    } else if field != old {
      throw Problem("The text field changed. Try again.")
    }
    try ensureFront()
    try Native.act(Step(kind: .type, target: 1, value: text), element: field, pid: pid)
    return finding ? "Entered the search in " + name + "." : "Typed in " + name + "."
  }
}

extension Native {
  static func isEditable(_ field: AXUIElement) -> Bool {
    let role: String = attr(field, kAXRoleAttribute) ?? ""
    let sub: String = attr(field, kAXSubroleAttribute) ?? ""
    guard ["AXTextField", "AXTextArea", "AXComboBox", "AXSearchField"].contains(role),
      !sub.lowercased().contains("secure"), !sub.lowercased().contains("password")
    else { return false }
    var writable = DarwinBoolean(false)
    return AXUIElementIsAttributeSettable(field, kAXSelectedTextAttribute as CFString, &writable)
      == .success && writable.boolValue
  }
}
