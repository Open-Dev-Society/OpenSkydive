import AppKit

extension Native {
  // A nonactivating review panel can briefly own focus as it closes. Only
  // restore the observed app if our own panel was responsible for the change.
  @MainActor static func returnFromReview(to app: NSRunningApplication, window: AXUIElement?)
    async throws
  {
    let pid = app.processIdentifier
    for attempt in 0..<20 {
      try Task.checkCancellation()
      let current = NSWorkspace.shared.frontmostApplication?.processIdentifier
      if current == pid {
        if let window {
          let active: AXUIElement? = attr(
            AXUIElementCreateApplication(pid), kAXFocusedWindowAttribute)
          guard active == window else { throw Problem("The target window changed. Input stopped.") }
        }
        return
      }
      if current == getpid() {
        if attempt == 1 { app.activate() }
      } else if current != nil {
        break
      }
      try await Task.sleep(for: .milliseconds(20))
    }
    throw Problem("Another app took focus. I stopped before sending input.")
  }

  // Identify Vivaldi's browser chrome separately from a web page that could
  // have a text input with the same title. Never use an arbitrary focused field.
  static func addressField(_ root: AXUIElement) -> AXUIElement? {
    guard let field: AXUIElement = attr(root, kAXFocusedUIElementAttribute),
      let id: String = attr(field, "AXDOMIdentifier"), id == "urlFieldInput",
      isEditable(field)
    else { return nil }
    var node = field
    var toolbar = false
    for _ in 0..<16 {
      guard let parent: AXUIElement = attr(node, kAXParentAttribute) else { return nil }
      let role: String = attr(parent, kAXRoleAttribute) ?? ""
      if role == "AXToolbar" { toolbar = true }
      if role == "AXWebArea" { return nil }
      let dom: String = attr(parent, "AXDOMIdentifier") ?? ""
      if toolbar && dom == "browser" {
        guard let window: AXUIElement = attr(root, kAXFocusedWindowAttribute),
          let fieldWindow: AXUIElement = attr(field, kAXWindowAttribute), window == fieldWindow,
          let fieldCenter = center(field), let windowCenter = center(window),
          fieldCenter.y < windowCenter.y
        else { return nil }
        return field
      }
      node = parent
    }
    return nil
  }

  // False means no URL was submitted. The caller may still open the address
  // with Launch Services without typing or pressing Return.
  @MainActor static func openInVivaldiTab(_ url: URL, app: NSRunningApplication) async throws
    -> Bool
  {
    guard app.bundleIdentifier == "com.vivaldi.Vivaldi",
      ["http", "https"].contains(url.scheme?.lowercased() ?? ""),
      url.host != nil, url.user == nil, url.password == nil,
      url.absoluteString.utf8.count <= 2048
    else { return false }
    let pid = app.processIdentifier
    try verify(pid)
    let root = AXUIElementCreateApplication(pid)
    AXUIElementSetMessagingTimeout(root, 0.35)
    if addressField(root) == nil {
      _ = AXUIElementSetAttributeValue(root, "AXManualAccessibility" as CFString, kCFBooleanTrue)
    }
    guard let window: AXUIElement = attr(root, kAXFocusedWindowAttribute) else { return false }
    func sameWindow() throws {
      try verify(pid)
      guard let active: AXUIElement = attr(root, kAXFocusedWindowAttribute), active == window else {
        throw Problem("Vivaldi changed windows. I stopped before navigating.")
      }
    }
    try press("cmd+l", pid: pid)
    var field: AXUIElement?
    for _ in 0..<24 {
      try await Task.sleep(for: .milliseconds(25))
      try sameWindow()
      if let focused = addressField(root) {
        field = focused
        break
      }
    }
    guard let field else { return false }
    let address = url.absoluteString
    if let value: String = attr(field, kAXValueAttribute), !value.isEmpty {
      guard let selected: String = attr(field, kAXSelectedTextAttribute), selected == value else {
        return false
      }
    }
    try sendText(address, to: field, pid: pid)
    for _ in 0..<20 {
      try await Task.sleep(for: .milliseconds(20))
      try sameWindow()
      guard let focused: AXUIElement = attr(root, kAXFocusedUIElementAttribute), focused == field
      else {
        throw Problem("The address bar lost focus. I stopped before pressing Return.")
      }
      if let typed: String = attr(field, kAXValueAttribute), typed == address,
        addressField(root) == field
      {
        try press("return", pid: pid)
        return true
      }
    }
    return false
  }
}
