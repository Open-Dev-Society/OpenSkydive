import AppKit

// A task owns a destination until an explicit step opens another app or window.
@MainActor final class TaskDestination {
  let app: NSRunningApplication
  private(set) var window: AXUIElement?
  private var tab: AXUIElement?
  var pid: pid_t { app.processIdentifier }
  var name: String { app.localizedName ?? "the target app" }

  init(_ app: NSRunningApplication, window: AXUIElement? = nil) {
    self.app = app
    self.window = window
    if window == nil && AXIsProcessTrusted() { self.window = Native.window(app.processIdentifier) }
  }

  static func capture() -> TaskDestination? {
    guard let app = NSWorkspace.shared.frontmostApplication, app.processIdentifier != getpid()
    else { return nil }
    return TaskDestination(app)
  }

  func followOpenedWindow(_ next: AXUIElement? = nil) {
    window = next ?? Native.window(pid)
    tab = nil
  }

  func pinTab() async {
    guard AXIsProcessTrusted(), app.bundleIdentifier == "com.vivaldi.Vivaldi", tab == nil,
      let window
    else { return }
    let chrome = await BrowserTabs.read(window)
    if !Task.isCancelled {
      tab = chrome.tabs.first(where: BrowserTabs.selected)
    }
  }

  func checkAlive() throws {
    try Task.checkCancellation()
    guard !app.isTerminated else { throw Problem(name + " closed during the task.") }
    if AXIsProcessTrusted() {
      if let window, Self.gone(window) { throw Problem("The task’s window in " + name + " closed.") }
      if let tab, Self.gone(tab) { throw Problem("The task’s tab in " + name + " closed.") }
      if window == nil { window = Native.window(pid) }
    }
  }

  var selectedTab: Bool { tab.map(BrowserTabs.selected) ?? true }
  var acceptsForegroundInput: Bool {
    NSWorkspace.shared.frontmostApplication?.processIdentifier == pid
      && (window == nil || Native.window(pid) == window) && selectedTab
  }

  private static func gone(_ element: AXUIElement) -> Bool {
    var value: CFTypeRef?
    return AXUIElementCopyAttributeValue(element, kAXRoleAttribute as CFString, &value)
      == .invalidUIElement
  }
}

extension Session {
  var destinationApp: NSRunningApplication? {
    destination?.app ?? NSWorkspace.shared.frontmostApplication
  }

  var targetsConnectedBrowser: Bool {
    web.connected && (connectedRunID != nil
      || web.pid != nil && web.pid == destinationApp?.processIdentifier)
  }

  func followLaunchedApp(_ pid: pid_t) throws {
    try Task.checkCancellation()
    guard let app = NSRunningApplication(processIdentifier: pid), !app.isTerminated else {
      throw Problem("The requested app closed.")
    }
    destination = TaskDestination(app)
  }

  // AX actions on a specific control can work in the background. Coordinate or
  // keyboard input stays pending until the same window and tab can receive it.
  func waitForDestination(_ target: TaskDestination?, foreground: Bool = false) async throws {
    try checkForDirectionChange()
    guard let target else { return }
    try target.checkAlive()
    let ready = { foreground ? target.acceptsForegroundInput : target.selectedTab }
    guard !ready() else { return }
    let previous = status
    status = foreground
      ? "Waiting for its window in " + target.name + " to come forward"
      : "Waiting for the task’s tab in " + target.name
    defer { if !Task.isCancelled { status = previous } }
    repeat {
      try await Task.sleep(for: .milliseconds(170))
      try checkForDirectionChange()
      try target.checkAlive()
    } while !ready()
  }
}
