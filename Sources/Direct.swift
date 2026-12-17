import AppKit
import ApplicationServices

enum LocalRequest: Equatable {
  case type(String)
  case find(String)

  static func parse(_ raw: String) -> LocalRequest? {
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
    if Intent.group(
      Intent.clean(raw), #"^(?:search|look up) .+ (?:in|on) (?:this|the current|current) app$"#)
      != nil
    {
      return nil
    }
    if let term = Intent.group(
      Intent.clean(raw),
      #"^(?:find|search(?: for)?) (.+?) (?:in|on) (?:this|the current|current) (?:app|page|window|document|tab)$"#
    )?.first {
      return .find(term)
    }

    return nil
  }
}

extension Session {
  func direct(_ command: LocalRequest) async throws -> String {
    guard permissions.ready else { throw Problem(Native.access) }
    guard let front = destinationApp, front.processIdentifier != getpid()
    else {
      throw Problem("Focus a text field in the app you want to use.")
    }
    let pid = front.processIdentifier
    let target = destination
    let name = front.localizedName ?? "the active app"
    inspection.interpret("Use the focused field in " + name)
    let text: String
    let finding: Bool
    switch command {
    case .type(let value):
      text = value
      finding = false
    case .find(let value):
      text = value
      finding = true
    }
    guard text.utf8.count <= 10000, !text.isEmpty,
      text.rangeOfCharacter(from: .controlCharacters) == nil
    else {
      throw Problem("Use a single line up to 10,000 bytes.")
    }
    let action = inspection.start(finding ? "Find in " + name : "Type in " + name)
    let root = AXUIElementCreateApplication(pid)
    AXUIElementSetMessagingTimeout(root, 0.65)
    func focused() -> AXUIElement? { Native.attr(root, kAXFocusedUIElementAttribute) }
    let old = focused()
    if strictReview {
      let window: AXUIElement? = Native.attr(root, kAXFocusedWindowAttribute)
      status = "Review"
      review = (finding ? "Find in " : "Type in ") + name + "\n" + text
      let ok = await withCheckedContinuation { authorization = $0 }
      try Task.checkCancellation()
      guard ok else { return "Cancelled." }
      try await waitForDestination(target, foreground: true)
      guard window == nil || Native.window(pid) == window else {
        throw Problem("The target window changed after review.")
      }
    }
    func ensureFront() throws {
      try Task.checkCancellation()
      guard front.isActive, NSWorkspace.shared.frontmostApplication?.processIdentifier == pid else {
        throw Problem("The active app changed. No text was entered.")
      }
    }
    try await waitForDestination(target, foreground: true)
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
      for _ in 0..<40 {
        try await Task.sleep(for: .milliseconds(30))
        try await waitForDestination(target, foreground: true)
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
    status = finding ? "Finding in " + name : "Typing in " + name
    if let point = Native.center(field) { marker(point, status) }
    defer { marker(nil, "done") }
    await arrive()
    try await waitForDestination(target, foreground: true)
    try ensureFront()
    guard focused() == field else { throw Problem("The text field changed. Typing stopped.") }
    try await Native.insert(text, into: field, pid: pid)
    inspection.mark(action, Native.webEditor(field) ? .verified : .sent)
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
    let enabled: Bool = attr(field, kAXEnabledAttribute) ?? true
    return enabled
  }

  static func supportsInsertion(_ field: AXUIElement) -> Bool {
    var writable = DarwinBoolean(false)
    return AXUIElementIsAttributeSettable(field, kAXSelectedTextAttribute as CFString, &writable)
      == .success && writable.boolValue
  }
}
