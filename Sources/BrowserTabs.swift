import AppKit

extension Intent {
  static func onlyTabToKeep(_ raw: String) -> String? {
    let query = clean(raw)
    return group(query, #"^(?:keep|leave) (?:the |my )?(.+?) tab (?:open )?(?:and |then )?close (?:all )?(?:the )?other tabs$"#)?.first
      ?? group(query, #"^close (?:all )?(?:the )?tabs (?:except|apart from) (?:the |my )?(.+?)(?: tab)?$"#)?.first
  }

  // An explicit tab name is a reference to existing browser chrome. Keep it
  // separate from "new tab", "this tab", page text and search terms.
  static func requestedTab(_ raw: String) -> String? {
    let text = clean(raw)
    guard navigation(text).tab == .automatic,
      let parts = group(
        text,
        #"^(?:open|switch to|go to|select|click(?: on)?|activate|bring up|show me) (?:the |my )?(?:tab (?:named |called |for )?(.+)|(.+?) tab)$"#
      ),
      let name = parts.first(where: { !$0.isEmpty }),
      ![
        "a new", "another", "new", "current", "this", "previous", "last", "next", "same", "first",
        "second",
      ].contains(name.lowercased()),
      group(
        name,
        #"\b(and|then|in|on|to) (?:a |the |this )?(?:new|same|current|another|click|type|open)\b"#)
        == nil
    else { return nil }
    return name
  }

  // Only a service's home page can reuse an existing tab. Never drop an
  // explicit path, search query, port, fragment, or a new-tab instruction.
  static func service(_ url: URL) -> String? {
    guard url.scheme == "https", url.path.isEmpty || url.path == "/",
      url.query == nil, url.fragment == nil, url.port == nil
    else { return nil }
    return sites.first(where: { $0.value == url.host?.lowercased() })?.key
  }
}

struct BrowserTabs {
  var tabs = [AXUIElement]()
  var page: AXUIElement?
  var url: URL? { page.flatMap { Native.attr($0, kAXURLAttribute) as URL? } }

  static func pageURL(in window: AXUIElement, browser: String) async -> URL? {
    if browser == "Vivaldi" { return await read(window).url }
    let deadline = ContinuousClock.now + .milliseconds(300)
    var remaining = 180
    func find(_ node: AXUIElement, depth: Int) -> URL? {
      guard remaining > 0, depth < 20, !Task.isCancelled, ContinuousClock.now < deadline else {
        return nil
      }
      remaining -= 1
      if (Native.attr(node, kAXRoleAttribute) as String?) == "AXWebArea" {
        guard let url: URL = Native.attr(node, kAXURLAttribute),
          ["http", "https"].contains(url.scheme ?? "")
        else { return nil }
        return url
      }
      for child in (Native.attr(node, kAXChildrenAttribute) as [AXUIElement]?) ?? [] {
        if let url = find(child, depth: depth + 1) { return url }
      }
      return nil
    }
    return find(window, depth: 0)
  }

  // The Vivaldi UI is itself a web area. Stop at the embedded page boundary
  // so neither page buttons nor a fake tab strip can become browser targets.
  static func read(_ window: AXUIElement) async -> BrowserTabs {
    var result = BrowserTabs()
    let keys =
      [
        kAXRoleAttribute, kAXSubroleAttribute, "AXDOMIdentifier",
        kAXChildrenAttribute, kAXURLAttribute,
      ] as CFArray
    var remaining = 360
    let deadline = ContinuousClock.now + .milliseconds(320)
    func walk(_ node: AXUIElement, shell: Bool, browser: Bool, group: Bool, depth: Int) {
      guard remaining > 0, depth < 34, !Task.isCancelled, ContinuousClock.now < deadline else {
        return
      }
      remaining -= 1
      var reply: CFArray?
      guard AXUIElementCopyMultipleAttributeValues(node, keys, [], &reply) == .success,
        let f = reply as? [AnyObject], f.count == 5, let role = f[0] as? String
      else { return }
      if role == "AXWebArea" {
        if browser {
          if result.page == nil { result.page = node }
          return
        }
        guard !shell, (f[4] as? URL)?.scheme == "chrome-extension" else { return }
      }
      let dom = f[2] as? String
      if browser && group && role == "AXRadioButton" && f[1] as? String == "AXTabButton",
        dom?.hasPrefix("tab-") == true
      {
        result.tabs.append(node)
        return
      }
      guard let children = f[3] as? [AXUIElement] else { return }
      for child in children {
        walk(
          child, shell: shell || role == "AXWebArea",
          browser: browser || (shell && dom == "browser"),
          group: group || role == "AXTabGroup", depth: depth + 1)
      }
    }
    walk(window, shell: false, browser: false, group: false, depth: 0)
    return result
  }

  func isAt(_ host: String) -> Bool {
    guard let url else { return false }
    return url.scheme == "https" && url.host?.lowercased() == host
  }

  static func selected(_ node: AXUIElement) -> Bool {
    (Native.attr(node, kAXSelectedAttribute) as Bool?) == true
      || (Native.attr(node, kAXValueAttribute) as Bool?) == true
  }

  static func matches(_ title: String, name: String) -> Bool {
    let target = Intent.key(name)
    guard !target.isEmpty else { return false }
    return title.components(separatedBy: CharacterSet(charactersIn: "|–—"))
      .flatMap { $0.components(separatedBy: " - ") }.contains { Intent.key($0) == target }
  }

  @MainActor static func activate(
    _ node: AXUIElement, pid: pid_t, window: AXUIElement,
    title: String
  ) async throws {
    try Native.verify(pid)
    if selected(node) { return }
    try click(node, pid: pid, window: window, title: title, menu: false)
    for delay in [16, 24, 40, 60, 90, 140, 200] {
      try await Task.sleep(for: .milliseconds(delay))
      if selected(node) { return }
    }
    throw Problem("Vivaldi didn’t select that tab. I stopped before the next step.")
  }

  @MainActor static func click(
    _ node: AXUIElement, pid: pid_t, window: AXUIElement, title: String, menu: Bool
  ) throws {
    try Native.verify(pid)
    guard Native.window(pid) == window, Native.currentName(node) == title,
      (Native.attr(node, kAXSubroleAttribute) as String?) == "AXTabButton",
      (Native.attr(node, kAXEnabledAttribute) as Bool?) != false,
      let center = Native.center(node), Native.frame(window)?.contains(center) == true
    else { throw Problem("That tab moved or closed.") }
    // AXPress can set the focus ring without activating the tab. Deliver one
    // real click, only over the verified title or its noninteractive child.
    var hit: AXUIElement?
    _ = AXUIElementCopyElementAtPosition(
      AXUIElementCreateSystemWide(), Float(center.x), Float(center.y), &hit)
    for _ in 0..<6 {
      guard let child = hit, child != node,
        let role: String = Native.attr(child, kAXRoleAttribute),
        ["AXStaticText", "AXGroup", "AXImage"].contains(role)
      else { break }
      hit = Native.attr(child, kAXParentAttribute)
    }
    guard hit == node else { throw Problem("The tab is covered. I didn’t click it.") }
    // Vivaldi ignores mouse events posted directly to its PID in the tab
    // strip. Post the complete pair together, after a final foreground check.
    guard
      let down = CGEvent(
        mouseEventSource: nil, mouseType: menu ? .rightMouseDown : .leftMouseDown,
        mouseCursorPosition: center, mouseButton: menu ? .right : .left),
      let up = CGEvent(
        mouseEventSource: nil, mouseType: menu ? .rightMouseUp : .leftMouseUp,
        mouseCursorPosition: center, mouseButton: menu ? .right : .left)
    else { throw Problem("Pointer input unavailable.") }
    down.setIntegerValueField(.mouseEventClickState, value: 1)
    up.setIntegerValueField(.mouseEventClickState, value: 1)
    try Native.verify(pid, point: center)
    guard Native.window(pid) == window, Native.center(node) == center,
      Native.currentName(node) == title
    else { throw Problem("The tab changed before the click.") }
    down.post(tap: .cghidEventTap)
    up.post(tap: .cghidEventTap)
  }
}

extension Session {
  // Launch Services confirms delivery before the page is ready.
  func waitForSite(_ host: String) async throws {
    status = "Waiting for " + host
    for delay in [15, 30, 60, 100, 170, 260, 400, 550, 800] {
      try await Task.sleep(for: .milliseconds(delay))
      guard let front = NSWorkspace.shared.frontmostApplication,
        front.bundleIdentifier == "com.vivaldi.Vivaldi"
      else { break }
      let pid = front.processIdentifier
      guard let window = Native.window(pid) else { continue }
      let chrome = await BrowserTabs.read(window)
      try Native.verify(pid)
      if Native.window(pid) == window, chrome.isAt(host) { return }
    }
    throw Problem("I couldn’t verify " + host + " in Vivaldi. I stopped before the next step.")
  }

  @MainActor func selectTab(_ name: String, host: String? = nil) async throws -> Bool {
    guard !web.active, !strictReview, permissions.ready,
      let app = NSWorkspace.shared.frontmostApplication,
      app.bundleIdentifier == "com.vivaldi.Vivaldi",
      let window = Native.window(app.processIdentifier)
    else { return false }
    let pid = app.processIdentifier
    preview.cancel()
    var chrome = await BrowserTabs.read(window)
    if chrome.tabs.isEmpty {
      let root = AXUIElementCreateApplication(pid)
      _ = AXUIElementSetAttributeValue(root, "AXManualAccessibility" as CFString, kCFBooleanTrue)
      _ = AXUIElementSetAttributeValue(root, "AXEnhancedUserInterface" as CFString, kCFBooleanTrue)
      try await Task.sleep(for: .milliseconds(65))
      chrome = await BrowserTabs.read(window)
    }
    try Native.verify(pid)
    guard Native.window(pid) == window else { throw Problem("The browser window changed.") }
    if let host, chrome.isAt(host) { return true }
    let matches = chrome.tabs.filter { BrowserTabs.matches(Native.currentName($0), name: name) }
    guard matches.count == 1, let node = matches.first else { return false }
    let title = Native.currentName(node)
    if !BrowserTabs.selected(node) {
      status = "Switching tabs"
      marker(Native.center(node), status)
      defer { marker(nil, "done") }
      await arrive()
      try await BrowserTabs.activate(node, pid: pid, window: window, title: title)
    }
    guard let host else { return true }
    // A matching title is only a hint. Verify the actual origin before
    // allowing a following command to read or write anything on this page.
    for delay in [0, 35, 75] {
      if delay > 0 { try await Task.sleep(for: .milliseconds(delay)) }
      let current = await BrowserTabs.read(window)
      try Native.verify(pid)
      guard Native.window(pid) == window, BrowserTabs.selected(node) else {
        throw Problem("The selected tab changed. I stopped before the next step.")
      }
      if current.isAt(host) { return true }
    }
    return false
  }
}
