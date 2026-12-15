import AppKit

// Send native input only to the foreground process observed for this step.
// A changed window or an overlay under a pointer is a reason to re-observe.
extension Native {
  static let shortcuts: [String: CGKeyCode] = [
    "a": 0, "s": 1, "d": 2, "f": 3, "h": 4, "g": 5, "z": 6, "x": 7, "c": 8, "v": 9, "b": 11,
    "q": 12, "w": 13, "e": 14, "r": 15, "y": 16, "t": 17, "1": 18, "2": 19, "3": 20, "4": 21,
    "6": 22, "5": 23, "9": 25, "7": 26, "8": 28, "0": 29, "o": 31, "u": 32, "i": 34, "p": 35,
    "return": 36, "l": 37, "j": 38, "k": 40, "n": 45, "m": 46, "tab": 48, "space": 49,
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
      up.keyboardSetUnicodeString(stringLength: chunk.count, unicodeString: chunk)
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

  @MainActor static func scroll(_ direction: String, pixels: Int, at point: CGPoint, pid: pid_t)
    async throws
  {
    let count = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? 1 : 14
    var sent = 0
    for index in 1...count {
      for attempt in 0...3 {
        do {
          try verify(pid, point: point)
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
      event.location = point
      // Chromium drops scroll wheel events sent directly to its process.
      // Hit-test each frame before the WindowServer routes the event.
      event.post(tap: .cghidEventTap)
      if index < count { try await Task.sleep(for: .milliseconds(12)) }
    }
  }

  @MainActor static func pointer(
    _ step: Step, at p: CGPoint, pid: pid_t, destination: CGPoint? = nil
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
    for e in sequence { e.postToPid(pid) }
  }
}
