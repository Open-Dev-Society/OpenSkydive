import AppKit

// Send native input only to the foreground process observed for this step.
// A changed window or an overlay under a pointer is a reason to re-observe.
extension Native {
  static let shortcuts: [String: CGKeyCode] = [
    "a": 0, "s": 1, "d": 2, "f": 3, "h": 4, "g": 5, "z": 6, "x": 7, "c": 8, "v": 9, "b": 11,
    "q": 12, "w": 13, "e": 14, "r": 15, "y": 16, "t": 17, "1": 18, "2": 19, "3": 20, "4": 21,
    "6": 22, "5": 23, "9": 25, "7": 26, "8": 28, "0": 29, "o": 31, "u": 32, "i": 34, "p": 35,
    "return": 36, "l": 37, "j": 38, "k": 40, "n": 45, "m": 46, "tab": 48, "space": 49,
    "[": 33, "]": 30,
    "delete": 51, "escape": 53, "left": 123, "right": 124, "down": 125, "up": 126,
  ]
  static func key(_ combo: String) throws -> (CGKeyCode, CGEventFlags) {
    var parts = combo.lowercased().components(separatedBy: "+")
    guard let last = parts.popLast(), let code = shortcuts[last] else {
      throw Problem("Unknown key.")
    }
    var flags: CGEventFlags = []
    for part in parts {
      switch part {
      case "cmd": flags.insert(.maskCommand)
      case "ctrl": flags.insert(.maskControl)
      case "alt": flags.insert(.maskAlternate)
      case "shift": flags.insert(.maskShift)
      default: throw Problem("Unknown keyboard modifier.")
      }
    }
    return (code, flags)
  }
  @MainActor static func verify(_ pid: pid_t, point: CGPoint? = nil) throws {
    try Task.checkCancellation()
    guard AXIsProcessTrusted(), CGPreflightPostEventAccess() else { throw Problem(access) }
    guard pid != getpid(), NSWorkspace.shared.frontmostApplication?.processIdentifier == pid else {
      throw Problem("The active app changed. Please retry.")
    }
    if let p = point {
      var element: AXUIElement?
      var owner: pid_t = 0
      guard
        AXUIElementCopyElementAtPosition(
          AXUIElementCreateSystemWide(), Float(p.x), Float(p.y), &element) == .success,
        let element, AXUIElementGetPid(element, &owner) == .success, owner == pid
      else {
        throw Problem("The point is covered or belongs to a different app. Please retry.")
      }
    }
  }
  @MainActor static func press(_ combo: String, pid: pid_t) throws {
    let (code, flags) = try key(combo)
    try verify(pid)
    guard let down = CGEvent(keyboardEventSource: nil, virtualKey: code, keyDown: true),
      let up = CGEvent(keyboardEventSource: nil, virtualKey: code, keyDown: false)
    else { throw Problem("Keyboard input unavailable.") }
    down.flags = flags
    up.flags = flags
    down.postToPid(pid)
    up.postToPid(pid)
  }
  // Chromium can advertise writable AXSelectedText yet acknowledge an edit without
  // changing the page. Pick one route before writing. Never retry an ambiguous edit.
  static func webEditor(_ field: AXUIElement) -> Bool {
    var node = field
    for _ in 0..<56 {
      guard let parent: AXUIElement = attr(node, kAXParentAttribute) else { break }
      let role: String = attr(parent, kAXRoleAttribute) ?? ""
      if role == "AXWebArea" { return true }
      if role == "AXWindow" || role == "AXApplication" { break }
      node = parent
    }
    return false
  }

  static func afterInsertion(_ text: String, in value: String, range: CFRange?) -> String? {
    if value.isEmpty { return text }
    guard let range, range.location >= 0, range.length >= 0,
      range.location <= value.utf16.count, range.length <= value.utf16.count - range.location,
      let selection = Range(NSRange(location: range.location, length: range.length), in: value),
      selection.lowerBound.samePosition(in: value.unicodeScalars) != nil,
      selection.upperBound.samePosition(in: value.unicodeScalars) != nil
    else { return nil }
    return value.replacingCharacters(in: selection, with: text)
  }

  @MainActor static func insert(_ text: String, into field: AXUIElement, pid: pid_t) async throws {
    try verify(pid)
    var owner: pid_t = 0
    guard AXUIElementGetPid(field, &owner) == .success, owner == pid, isEditable(field)
    else { throw Problem("The target field changed before typing.") }
    let root = AXUIElementCreateApplication(pid)
    func focused() -> Bool {
      let current: AXUIElement? = attr(root, kAXFocusedUIElementAttribute)
      return current == field
    }
    if !focused() {
      guard
        AXUIElementSetAttributeValue(field, kAXFocusedAttribute as CFString, kCFBooleanTrue)
          == .success
      else { throw Problem("The selected field didn’t accept focus.") }
      for _ in 0..<12 {
        if focused() { break }
        try await Task.sleep(for: .milliseconds(20))
        try verify(pid)
      }
    }
    let web = webEditor(field)
    try verify(pid)
    guard focused(), isEditable(field) else { throw Problem("The text field lost focus.") }
    if !web && supportsInsertion(field) {
      guard
        AXUIElementSetAttributeValue(field, kAXSelectedTextAttribute as CFString, text as CFString)
          == .success
      else { throw Problem("The selected field didn’t accept text.") }
      return
    }
    let before: String? = attr(field, kAXValueAttribute)
    var range = CFRange()
    var hasRange = false
    if let selected: AnyObject = attr(field, kAXSelectedTextRangeAttribute),
      CFGetTypeID(selected) == AXValueGetTypeID()
    {
      hasRange = AXValueGetValue(selected as! AXValue, .cfRange, &range)
    }
    let expected = before.flatMap { afterInsertion(text, in: $0, range: hasRange ? range : nil) }
    try sendText(text, to: field, pid: pid)
    // Wait for the page to commit the change, including controlled-input rerenders.
    var confirmed = false
    for _ in 0..<12 {
      try await Task.sleep(for: .milliseconds(40))
      try verify(pid)
      guard focused() else { break }
      guard let current: String = attr(field, kAXValueAttribute) else {
        confirmed = false
        continue
      }
      let matches: Bool
      if let expected {
        matches = current == expected
      } else if let before {
        // Some web editors omit the selection. Prove a single insertion by
        // removing exactly the new text and comparing the surrounding content.
        let prefix = current.commonPrefix(with: before)
        let suffix = current.dropFirst(prefix.count)
        matches =
          suffix.hasPrefix(text) && suffix.dropFirst(text.count) == before.dropFirst(prefix.count)
      } else {
        matches = false
      }
      if matches && confirmed { return }
      confirmed = matches
    }
    throw Problem("I sent the text once but couldn’t verify it. Check the field before continuing.")
  }

  // Some browser editors report an editable role but do not support AXSelectedText.
  // Preserve the clipboard and recheck the specific field before every event pair.
  @MainActor static func sendText(_ text: String, to field: AXUIElement, pid: pid_t) throws {
    let root = AXUIElementCreateApplication(pid)
    guard text.rangeOfCharacter(from: .controlCharacters) == nil, text.utf8.count <= 10000 else {
      throw Problem("Use a single line for keyboard input.")
    }
    var chunk = [UniChar]()
    func send() throws {
      try verify(pid)
      guard let focused: AXUIElement = attr(root, kAXFocusedUIElementAttribute),
        focused == field, isEditable(focused),
        let down = CGEvent(keyboardEventSource: nil, virtualKey: 0, keyDown: true),
        let up = CGEvent(keyboardEventSource: nil, virtualKey: 0, keyDown: false)
      else { throw Problem("The text field lost focus. Typing stopped.") }
      down.flags = []
      up.flags = []
      down.keyboardSetUnicodeString(stringLength: chunk.count, unicodeString: chunk)
      // Key release carries no second copy of the text.
      down.postToPid(pid)
      up.postToPid(pid)
      chunk.removeAll(keepingCapacity: true)
    }
    for scalar in text.unicodeScalars {
      if chunk.count + scalar.utf16.count > 20 { try send() }
      chunk.append(contentsOf: scalar.utf16)
    }
    if !chunk.isEmpty { try send() }
  }

  @MainActor static func scroll(
    _ direction: String, pixels: Int, at point: CGPoint, pid: pid_t,
    ready: (() async throws -> CGPoint)? = nil
  ) async throws
  {
    let count = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? 1 : 14
    var sent = 0
    for index in 1...count {
      var pointForEvent = point
      for attempt in 0...3 {
        if let ready { pointForEvent = try await ready() }
        do {
          try verify(pid, point: pointForEvent)
          break
        } catch {
          try verify(pid)
          guard attempt < 3 else { throw error }
          try await Task.sleep(for: .milliseconds(22))
        }
      }
      let t = Double(index) / Double(count)
      let next = Int((Double(pixels) * t * t * (3 - 2 * t)).rounded())
      let delta = Int32(next - sent)
      sent = next
      let dy: Int32 = direction == "down" ? -delta : direction == "up" ? delta : 0
      let dx: Int32 = direction == "right" ? -delta : direction == "left" ? delta : 0
      guard dy != 0 || dx != 0,
        let event = CGEvent(
          scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 2,
          wheel1: dy, wheel2: dx, wheel3: 0)
      else { throw Problem("Invalid scroll.") }
      event.location = pointForEvent
      // Chromium drops scroll wheel events sent directly to its process.
      // Hit-test each frame before the WindowServer routes the event.
      event.post(tap: .cghidEventTap)
      if index < count { try await Task.sleep(for: .milliseconds(12)) }
    }
  }

  @MainActor static func pointer(
    _ step: Step, at p: CGPoint, pid: pid_t, destination: CGPoint? = nil,
    throughWindowServer: Bool = false
  ) throws {
    try verify(pid, point: p)
    guard [.click, .rightClick, .doubleClick, .drag].contains(step.kind) else {
      throw Problem("Unsupported pointer action.")
    }
    let right = step.kind == .rightClick
    func event(_ kind: CGEventType, _ location: CGPoint, _ count: Int64) throws -> CGEvent {
      guard
        let e = CGEvent(
          mouseEventSource: nil, mouseType: kind, mouseCursorPosition: location,
          mouseButton: right ? .right : .left)
      else { throw Problem("Pointer input unavailable.") }
      e.setIntegerValueField(.mouseEventClickState, value: count)
      return e
    }
    var sequence = [CGEvent]()
    if step.kind == .drag {
      guard let end = destination else { throw Problem("The drop location is missing.") }
      try verify(pid, point: end)
      sequence.append(try event(.leftMouseDown, p, 1))
      for i in 1...12 {
        let t = CGFloat(i) / 12
        sequence.append(
          try event(
            .leftMouseDragged, CGPoint(x: p.x + (end.x - p.x) * t, y: p.y + (end.y - p.y) * t), 1))
      }
      sequence.append(try event(.leftMouseUp, end, 1))
    } else {
      for i: Int64 in 1...(step.kind == .doubleClick ? 2 : 1) {
        sequence.append(try event(right ? .rightMouseDown : .leftMouseDown, p, i))
        sequence.append(try event(right ? .rightMouseUp : .leftMouseUp, p, i))
      }
    }
    for e in sequence {
      if throughWindowServer { e.post(tap: .cghidEventTap) } else { e.postToPid(pid) }
    }
  }
}
