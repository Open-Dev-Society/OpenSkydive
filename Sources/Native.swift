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
  static func center(_ element: AXUIElement) -> CGPoint? {
    guard let pos: AnyObject = attr(element, kAXPositionAttribute),
      let size: AnyObject = attr(element, kAXSizeAttribute)
    else { return nil }
    return center(pos, size)
  }
  static func center(_ pos: AnyObject, _ size: AnyObject) -> CGPoint? {
    rect(pos, size).map { CGPoint(x: $0.midX, y: $0.midY) }
  }

  static func rect(_ pos: AnyObject, _ size: AnyObject) -> CGRect? {
    var p = CGPoint.zero
    var s = CGSize.zero
    guard CFGetTypeID(pos) == AXValueGetTypeID(), CFGetTypeID(size) == AXValueGetTypeID(),
      AXValueGetValue(pos as! AXValue, .cgPoint, &p),
      AXValueGetValue(size as! AXValue, .cgSize, &s),
      s.width > 0, s.height > 0
    else { return nil }
    return CGRect(origin: p, size: s)
  }

  static func frame(_ window: AXUIElement) -> CGRect? {
    guard let middle = center(window), let bounds: AXValue = attr(window, kAXSizeAttribute) else {
      return nil
    }
    var size = CGSize.zero
    guard AXValueGetValue(bounds, .cgSize, &size) else { return nil }
    return CGRect(
      x: middle.x - size.width / 2, y: middle.y - size.height / 2, width: size.width,
      height: size.height)
  }

  static func tree(_ pid: pid_t, window target: AXUIElement? = nil, posts: Bool = false) async throws -> [Control] {
    guard AXIsProcessTrusted() else { throw Problem(access) }
    let root = AXUIElementCreateApplication(pid)
    AXUIElementSetMessagingTimeout(root, 0.45)
    guard
      let window: AXUIElement = target ?? attr(root, kAXFocusedWindowAttribute)
        ?? attr(root, kAXMainWindowAttribute)
    else { return [] }
    // Chromium can initially expose only the native title bar. Request its content tree.
    let bundle = NSRunningApplication(processIdentifier: pid)?.bundleIdentifier
    let vivaldi = bundle?.hasPrefix("com.vivaldi.Vivaldi") == true
    if let bundle, !bundle.hasPrefix("com.apple.") {
      _ = AXUIElementSetAttributeValue(root, "AXEnhancedUserInterface" as CFString, kCFBooleanTrue)
      _ = AXUIElementSetAttributeValue(root, "AXManualAccessibility" as CFString, kCFBooleanTrue)
    }
    let attributes =
      [
        kAXRoleAttribute, kAXSubroleAttribute, kAXTitleAttribute, kAXDescriptionAttribute,
        kAXValueAttribute, kAXPositionAttribute, kAXSizeAttribute, kAXChildrenAttribute,
        kAXURLAttribute, kAXSelectedAttribute, kAXPlaceholderValueAttribute,
        kAXRoleDescriptionAttribute, kAXEnabledAttribute, kAXFocusedAttribute,
      ] as CFArray
    let frame = Native.frame(window)
    var list = [Control]()
    var count = 0
    let until = Date().addingTimeInterval(3)
    func walk(
      _ node: AXUIElement, depth: Int, page: URL? = nil, section: String = "", clip: CGRect?,
      inBrowserPage: Bool = false, hasWebAreaAncestor: Bool = false
    ) {
      if Task.isCancelled || depth > 56 || count > 1800 || list.count > 480 || Date() > until {
        return
      }
      count += 1
      // One AX round trip per node, including bounds and children.
      var values: CFArray?
      guard AXUIElementCopyMultipleAttributeValues(node, attributes, [], &values) == .success,
        let fields = values as? [AnyObject], fields.count == 14
      else { return }
      let role = fields[0] as? String ?? ""
      let sub = fields[1] as? String ?? ""
      guard !sub.lowercased().contains("secure"), !sub.lowercased().contains("password") else {
        return
      }
      let document = posts && role == "AXWebArea" ? fields[8] as? URL : page
      let start = list.count
      // Tables also expose all cells a second time under their column children.
      if role == "AXColumn" { return }
      let bounds = rect(fields[5], fields[6])
      let name =
        [fields[2], fields[3], fields[10], fields[4]].compactMap { $0 as? String }.first(where: {
          !$0.isEmpty
        }) ?? ""
      if !["AXGroup", "AXSplitGroup", "AXLayoutArea", "AXUnknown"].contains(role) {
        if !name.isEmpty
          || ["AXTextField", "AXTextArea", "AXComboBox", "AXScrollArea"].contains(role)
        {
          let point = bounds.map { CGPoint(x: $0.midX, y: $0.midY) }
          list.append(
            Control(
              ref: "@native:\(count)", label: "\(role.dropFirst(2)) \(name.prefix(200))",
              point: point, native: node, visible: point.flatMap { clip?.contains($0) },
              selected: (fields[9] as? Bool == true || (fields[4] as? NSNumber)?.boolValue == true),
              video: (fields[8] as? URL).map { FeedAction.videoLink($0.absoluteString) } ?? false,
              pageURL: document,
              searchField: sub == "AXSearchField"
                || [fields[2], fields[3], fields[10]].contains { value in
                  guard let hint = value as? String else { return false }
                  return hint.range(
                    of: #"^(?:search|find|filter)\b"#,
                    options: [.regularExpression, .caseInsensitive]) != nil
                }, bounds: bounds, enabled: fields[12] as? Bool != false, section: section,
              focused: fields[13] as? Bool == true, inBrowserPage: inBrowserPage))
        }
      }
      if let children = fields[7] as? [AXUIElement] {
        let context = InterfaceMap.section(role: role, name: name, parent: section, subrole: sub)
        var viewport = clip
        if ["AXScrollArea", "AXWebArea"].contains(role), let bounds {
          viewport = clip?.intersection(bounds) ?? bounds
        }
        let isWebArea = WindowInput.isBrowserPageRole(role)
        let url = fields[8] as? URL
        let isVivaldiShell =
          vivaldi && !hasWebAreaAncestor && (url == nil || url?.scheme == "chrome-extension")
        let childrenInPage = inBrowserPage || (isWebArea && !isVivaldiShell)
        for child in children {
          walk(
            child, depth: depth + 1, page: document, section: context, clip: viewport,
            inBrowserPage: childrenInPage, hasWebAreaAncestor: hasWebAreaAncestor || isWebArea)
        }
      }
      if InterfaceMap.isRow(role) || InterfaceMap.isRow(sub) {
        InterfaceMap.group(&list, from: start, title: name, element: node)
      }
      if posts
        && [role, sub, fields[11] as? String ?? ""].contains(where: {
          ["article", "axarticle", "axdocumentarticle"].contains($0.lowercased())
        })
      {
        Control.attachPost(to: &list, from: start)
      }
    }
    walk(window, depth: 0, clip: frame)
    try Task.checkCancellation()
    return list
  }

  // Only use the pointer for an explicitly unsupported action. A timeout
  // might mean the press was delivered, so it must never trigger a retry.
  @MainActor private static func perform(
    _ action: String, step: Step, element: AXUIElement, pid: pid_t, failure: String,
    allowPointer: Bool = true
  ) throws {
    let result = AXUIElementPerformAction(element, action as CFString)
    if result == .success { return }
    if !allowPointer && (result == .actionUnsupported || result == .notImplemented) {
      throw ForegroundInputNeeded()
    }
    guard allowPointer, result == .actionUnsupported || result == .notImplemented,
      (attr(element, kAXEnabledAttribute) as Bool?) != false,
      let role: String = attr(element, kAXRoleAttribute),
      !["AXWindow", "AXWebArea", "AXScrollArea", "AXApplication", "AXToolbar"].contains(role),
      let window: AXUIElement = attr(element, kAXWindowAttribute), Native.window(pid) == window,
      let point = center(element), let area = frame(window), area.contains(point)
    else { throw Problem(failure) }
    guard hits(element, at: point) else { throw Problem(failure) }
    try pointer(step, at: point, pid: pid)
  }

  struct ForegroundInputNeeded: Error {}

  @MainActor static func act(
    _ step: Step, element: AXUIElement, pid: pid_t, allowPointer: Bool = true
  ) throws {
    try Task.checkCancellation()
    var owner: pid_t = 0
    guard AXIsProcessTrusted(), AXUIElementGetPid(element, &owner) == .success, owner == pid else {
      throw Problem("The target changed. Try again.")
    }
    switch step.kind {
    case .click:
      if isEditable(element),
        AXUIElementSetAttributeValue(element, kAXFocusedAttribute as CFString, kCFBooleanTrue)
          == .success
      {
        return
      }
      try perform(
        kAXPressAction, step: step, element: element, pid: pid,
        failure: "That control didn’t accept a press.", allowPointer: allowPointer)
    case .rightClick:
      try perform(
        kAXShowMenuAction, step: step, element: element, pid: pid,
        failure: "No menu available.")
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
    try await Task.sleep(for: .milliseconds(80))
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
      try await Task.sleep(for: .milliseconds(28))
    }
    try await Task.sleep(for: .milliseconds(90))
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
