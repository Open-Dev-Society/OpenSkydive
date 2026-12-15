import AppKit

// A request-scoped view of the Mac. Never persist titles or collect the contents
// of background apps. Full window names stay local for selection and listing.
struct WorkspaceContext {
  struct Window {
    let pid: pid_t
    let app: String
    let title: String
    let visible: Bool
  }
  let active: String?
  let running: [String]
  let windows: [Window]
  let focus: String?

  @MainActor static func live() -> WorkspaceContext {
    let workspace = NSWorkspace.shared
    let front = workspace.frontmostApplication
    let apps = workspace.runningApplications.filter {
      $0.activationPolicy == .regular && !$0.isTerminated && $0.processIdentifier != getpid()
    }
    let names = Dictionary(
      uniqueKeysWithValues: apps.compactMap { app in
        app.localizedName.map { (app.processIdentifier, $0) }
      })
    let rows =
      CGWindowListCopyWindowInfo([.optionAll, .excludeDesktopElements], kCGNullWindowID)
      as? [Object] ?? []
    let windows = rows.compactMap { row -> Window? in
      guard let pid = row[kCGWindowOwnerPID as String] as? pid_t, let app = names[pid],
        row[kCGWindowLayer as String] as? Int == 0,
        let bounds = row[kCGWindowBounds as String] as? [String: Double],
        (bounds["Width"] ?? 0) > 100, (bounds["Height"] ?? 0) > 50
      else { return nil }
      return Window(
        pid: pid, app: app, title: row[kCGWindowName as String] as? String ?? "",
        visible: row[kCGWindowIsOnscreen as String] as? Bool == true)
    }
    var focus: String?
    if let front, AXIsProcessTrusted(), front.processIdentifier != getpid() {
      let root = AXUIElementCreateApplication(front.processIdentifier)
      AXUIElementSetMessagingTimeout(root, 0.15)
      if let field: AXUIElement = Native.attr(root, kAXFocusedUIElementAttribute) {
        let sub: String = Native.attr(field, kAXSubroleAttribute) ?? ""
        let role: String = Native.attr(field, kAXRoleAttribute) ?? ""
        focus = sub.isEmpty ? role : sub
      }
    }
    return WorkspaceContext(
      active: front?.localizedName, running: Array(Set(names.values)).sorted(),
      windows: windows, focus: focus)
  }

  // Give the planner fresh system context, but only disclose background app
  // names to an external provider if they were mentioned in the request.
  func summary(for request: String, local: Bool) -> String {
    let names = running.filter { name in
      local || name == active || request.localizedCaseInsensitiveContains(name)
    }
    let info = names.prefix(36).map { name in
      let group = windows.filter { $0.app == name }
      return "\(name) (\(group.filter(\.visible).count) visible of \(group.count) windows)"
    }
    return "Foreground \(active ?? "unknown"). Focused role \(focus ?? "unknown"). Running apps: "
      + info.joined(separator: ", ")
  }

  enum Request: Equatable {
    case apps, windows, front
    case switchWindow(String)
    static func parse(_ request: String) -> Request? {
      let q = Intent.clean(request).lowercased()
      if let parts = Intent.group(
        q,
        #"^(?:switch to|focus|show|bring up) (?:the )?(?:window (?:called |named |containing )?(.+)|(.+?) window)$"#
      ) {
        let title = parts.first(where: { !$0.isEmpty }) ?? ""
        if !["connected vivaldi", "connected", "new", "current", "this"].contains(title) {
          return .switchWindow(title)
        }
      }
      if q.range(
        of:
          #"^(?:(?:what|which) (?:apps|applications|windows) (?:are|do i have) (?:currently )?(?:open|running|visible)|(?:list|show)(?: me)? (?:all |my |the )?(?:currently )?(?:open |running |visible )?(?:apps|applications|windows)|what(?:'s| is) open)(?: on (?:my|this) (?:mac|screen|computer))?(?: right now)?$"#,
        options: .regularExpression) != nil
      {
        return q.contains("app") ? .apps : .windows
      }
      if q.range(
        of:
          #"^(?:what|which) (?:app|window) (?:am i (?:using|in)|is (?:active|focused|in front|open))(?: right now)?$"#,
        options: .regularExpression) != nil
      {
        return .front
      }
      return nil
    }
  }

  func describe(_ request: Request) -> String {
    switch request {
    case .apps: return "Running apps: " + running.joined(separator: ", ") + "."
    case .front:
      let title = windows.first { $0.app == active && $0.visible }?.title ?? ""
      return (active ?? "Unknown app") + (title.isEmpty ? "" : " — " + title)
    case .windows:
      guard !windows.isEmpty else {
        return "I can identify running apps but couldn’t read individual windows. "
          + describe(.apps)
      }
      return windows.sorted { $0.visible && !$1.visible }.map {
        $0.app + ($0.title.isEmpty ? "" : " — " + $0.title) + ($0.visible ? "" : " (off screen)")
      }.joined(separator: "\n")
    case .switchWindow: return ""
    }
  }

  @MainActor func focusWindow(_ text: String) async throws -> String {
    let exact = windows.filter { $0.title.caseInsensitiveCompare(text) == .orderedSame }
    let matches =
      exact.isEmpty
      ? windows.filter {
        $0.title.localizedCaseInsensitiveContains(text)
          || $0.app.caseInsensitiveCompare(text) == .orderedSame
      } : exact
    guard matches.count == 1, let match = matches.first else {
      throw Problem(
        matches.isEmpty
          ? "I couldn’t find that window. Try “list open windows”."
          : "More than one window matches. Include more of its title.")
    }
    guard AXIsProcessTrusted(), let app = NSRunningApplication(processIdentifier: match.pid) else {
      throw Problem(Native.access)
    }
    let root = AXUIElementCreateApplication(match.pid)
    let list: [AXUIElement] = Native.attr(root, kAXWindowsAttribute) ?? []
    let targets = list.filter { window in
      let title: String = Native.attr(window, kAXTitleAttribute) ?? ""
      return match.title.isEmpty ? list.count == 1 : title == match.title
    }
    guard targets.count == 1, let target = targets.first else {
      throw Problem("That window changed. Ask for its current title.")
    }
    try Task.checkCancellation()
    app.activate()
    if Native.attr(target, kAXMinimizedAttribute) as Bool? == true {
      AXUIElementSetAttributeValue(target, kAXMinimizedAttribute as CFString, kCFBooleanFalse)
    }
    AXUIElementPerformAction(target, kAXRaiseAction as CFString)
    for _ in 0..<20 {
      if app.isActive, let current: AXUIElement = Native.attr(root, kAXFocusedWindowAttribute),
        current == target
      {
        return "Focused " + match.app + "."
      }
      try await Task.sleep(for: .milliseconds(35))
    }
    throw Problem("I couldn’t verify that window came forward.")
  }
}

extension Intent {
  // A named app owns the whole action. Bring it forward before taking a
  // snapshot or asking a planner for coordinates.
  static func scopedAction(_ raw: String) -> (app: String, command: String)? {
    let text = clean(raw)
    let action =
      #"(?:click|tap|press|select|scroll|point to|show me|read|describe|play|pause|resume|what|which|where|summarize|tell me)\b"#
    if let parts = group(
      text,
      #"^(?:in|inside|on|using) (.{1,44}?)[, ]+((?:"# + action + #"|type\b|insert text\b).*)$"#),
      let app = application(parts[0])
    {
      return (app, parts[1])
    }
    if let parts = group(text, "^(" + action + #".+?) (?:in|inside|on) (.{1,44})$"#),
      let app = application(parts[1])
    {
      return (app, parts[0])
    }
    return nil
  }
}
