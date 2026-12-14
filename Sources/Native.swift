import AppKit
import ApplicationServices

enum Native {
  static let access =
    "macOS hasn’t granted OpenSkydive control of other apps. Enable OpenSkydive in Device Control and Data Access, then retry."
  static func attr<T>(_ node: AXUIElement, _ key: String) -> T? {
    var value: CFTypeRef?
    guard AXUIElementCopyAttributeValue(node, key as CFString, &value) == .success else {
      return nil
    }
    return value as? T
  }
  static func tree(_ pid: pid_t) async throws -> [Control] {
    guard AXIsProcessTrusted() else { throw Problem(access) }
    let root = AXUIElementCreateApplication(pid)
    AXUIElementSetMessagingTimeout(root, 0.45)
    guard
      let window: AXUIElement = attr(root, kAXFocusedWindowAttribute)
        ?? attr(root, kAXMainWindowAttribute)
    else { return [] }
    var list = [Control]()
    var count = 0
    let until = Date().addingTimeInterval(3)
    func walk(_ node: AXUIElement, depth: Int) {
      if Task.isCancelled || depth > 56 || count > 1800 || list.count > 480 || Date() > until {
        return
      }
      count += 1
      let role: String = attr(node, kAXRoleAttribute) ?? ""
      let sub: String = attr(node, kAXSubroleAttribute) ?? ""
      guard !sub.lowercased().contains("secure") else { return }
      if !["AXGroup", "AXSplitGroup", "AXLayoutArea", "AXUnknown"].contains(role) {
        let name =
          [kAXTitleAttribute, kAXDescriptionAttribute, kAXValueAttribute].compactMap {
            key -> String? in attr(node, key)
          }.first(where: { !$0.isEmpty }) ?? ""
        if !name.isEmpty || ["AXTextField", "AXTextArea", "AXScrollArea"].contains(role) {
          var point: CGPoint?
          if let pos: AXValue = attr(node, kAXPositionAttribute),
            let size: AXValue = attr(node, kAXSizeAttribute)
          {
            var p = CGPoint.zero
            var s = CGSize.zero
            if AXValueGetValue(pos, .cgPoint, &p), AXValueGetValue(size, .cgSize, &s),
              s.width > 0 && s.height > 0
            {
              point = CGPoint(x: p.x + s.width / 2, y: p.y + s.height / 2)
            }
          }
          list.append(
            Control(
              ref: "@native:\(count)", label: "\(role.dropFirst(2)) \(name.prefix(200))",
              point: point, native: node))
        }
      }
      if let children: [AXUIElement] = attr(node, kAXChildrenAttribute) {
        for child in children { walk(child, depth: depth + 1) }
      }
    }
    walk(window, depth: 0)
    try Task.checkCancellation()
    return list
  }

  static func act(_ step: Step, element: AXUIElement, pid: pid_t) throws {
    try Task.checkCancellation()
    var owner: pid_t = 0
    guard AXIsProcessTrusted(), AXUIElementGetPid(element, &owner) == .success, owner == pid else {
      throw Problem("The target changed. Try again.")
    }
    switch step.kind {
    case .click:
      guard AXUIElementPerformAction(element, kAXPressAction as CFString) == .success else {
        throw Problem("That control didn’t accept a press.")
      }
    case .type:
      let alreadyFocused: Bool = attr(element, kAXFocusedAttribute) ?? false
      guard isEditable(element),
        alreadyFocused
          || AXUIElementSetAttributeValue(element, kAXFocusedAttribute as CFString, kCFBooleanTrue)
            == .success,
        AXUIElementSetAttributeValue(
          element, kAXSelectedTextAttribute as CFString, step.value as CFString) == .success
      else { throw Problem("The selected field didn’t accept text.") }
    case .rightClick:
      guard AXUIElementPerformAction(element, kAXShowMenuAction as CFString) == .success else {
        throw Problem("No menu available.")
      }
    default: throw Problem("This action needs a Vercel desktop reference. Try clicking by name.")
    }
  }
}

struct Calculation {
  let expression: String
  let result: String
  let requestedApp: Bool
  var display: String {
    expression.replacingOccurrences(of: "/", with: " ÷ ").replacingOccurrences(of: "*", with: " × ")
      + " = " + result
  }
  init?(_ text: String, active: Bool) {
    var input = Intent.clean(text).lowercased()
    let explicit = input.contains("calculator") || input.contains("calc app")
    guard !input.contains("http") else { return nil }
    for (phrase, symbol) in [
      ("divided by", "/"), ("divide by", "/"), ("multiplied by", "*"), ("times", "*"),
      ("plus", "+"), ("minus", "-"), ("÷", "/"), ("×", "*"),
    ] {
      input = input.replacingOccurrences(of: phrase, with: symbol)
    }
    input = Intent.strip(
      input,
      #"^(?:(?:open|launch|use|using|in|the|calculator|calc app|app|and|then|enter|type|do|calculate|compute|work out|what is|what's|show me|solve|please|can you|divide|multiply|on|of|for|evaluate|put|into|find|answer|to|give me|,|:)\s*)+"#
    )
    input = Intent.strip(
      input, #"\s*(?:=|in|on|into|using|with)?\s*(?:the )?(?:calculator|calc app)(?: app)?$"#)
    input = input.replacingOccurrences(
      of: " by ", with: text.lowercased().contains("multiply") ? "*" : "/")
    guard
      let parts = Intent.group(
        input, #"^(\d{1,14}(?:\.\d{1,8})?)\s*([*/+x-])\s*(\d{1,14}(?:\.\d{1,8})?)\s*=?$"#),
      let lhs = Decimal(string: parts[0]), let rhs = Decimal(string: parts[2])
    else { return nil }
    let op = parts[1] == "x" ? "*" : parts[1]
    let number: Decimal
    switch op {
    case "+": number = lhs + rhs
    case "-": number = lhs - rhs
    case "*": number = lhs * rhs
    case "/" where rhs != 0: number = lhs / rhs
    default: return nil
    }
    result = NSDecimalNumber(decimal: number).stringValue
    expression = parts[0] + op + parts[2]
    requestedApp = explicit || active
  }

  @MainActor func perform() async throws -> String {
    guard requestedApp else { return display }
    try await Desktop.launch("Calculator")
    guard AXIsProcessTrusted(), CGPreflightPostEventAccess() else {
      throw Problem(display + ". " + Native.access)
    }
    let keys: [Character: CGKeyCode] = [
      "0": 82, "1": 83, "2": 84, "3": 85, "4": 86, "5": 87, "6": 88, "7": 89, "8": 91, "9": 92,
      ".": 65, "/": 75, "*": 67, "+": 69, "-": 78, "=": 76, "C": 71,
    ]
    try await Task.sleep(for: .milliseconds(400))
    guard let app = NSWorkspace.shared.frontmostApplication,
      app.bundleIdentifier == "com.apple.calculator"
    else { throw Problem(display + ". Calculator didn’t come forward.") }
    let pid = app.processIdentifier
    for char in "C" + expression + "=" {
      try Task.checkCancellation()
      guard NSWorkspace.shared.frontmostApplication?.processIdentifier == pid,
        let code = keys[char],
        let down = CGEvent(keyboardEventSource: nil, virtualKey: code, keyDown: true),
        let up = CGEvent(keyboardEventSource: nil, virtualKey: code, keyDown: false)
      else { throw Problem("Stopped because Calculator lost focus.") }
      down.flags = .maskNumericPad
      up.flags = .maskNumericPad
      down.postToPid(pid)
      up.postToPid(pid)
      try await Task.sleep(for: .milliseconds(60))
    }
    try await Task.sleep(for: .milliseconds(220))
    let controls = try await Native.tree(pid)
    let verified = controls.contains { item in
      let label = item.label.lowercased()
      return !label.contains("button")
        && label.split(separator: " ").last.map { String($0) == result } == true
    }
    return display
      + (verified
        ? " · Verified in Calculator" : ". Sent to Calculator. I couldn’t verify its display.")
  }
}
