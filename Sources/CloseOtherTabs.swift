import AppKit

extension Session {
  func keepVivaldiTab(_ name: String, in target: TaskDestination) async throws -> String {
    guard permissions.ready else { throw Problem(Native.access) }
    guard let window = target.window else { throw Problem("No Vivaldi window was available.") }
    let pid = target.pid
    inspection.interpret("Keep \(name) open and close the other tabs in this Vivaldi window")
    inspection.expect(["Identify the tab to keep", "Close the other tabs using Vivaldi",
      "Check which tabs remain"])
    let identify = inspection.start("Identify the tab to keep")
    let chrome = await BrowserTabs.read(window)
    let service = Intent.key(name)
    let knownHost = Intent.sites[service]
    let selected = chrome.tabs.filter(BrowserTabs.selected)
    let matches = chrome.tabs.filter { BrowserTabs.matches(Native.currentName($0), name: name) }
    let keeper: AXUIElement
    if let knownHost, chrome.isAt(knownHost), selected.count == 1 {
      keeper = selected[0]
    } else if matches.count == 1 {
      keeper = matches[0]
    } else {
      throw Problem("I couldn’t identify one \(name) tab in this window. No tabs were closed.")
    }
    inspection.mark(identify, .verified)
    if chrome.tabs.count == 1 { return "Only \(name) is open in this window." }
    if strictReview {
      status = "Review"
      review = "Keep \(name) open and close the other tabs in this Vivaldi window"
      let allowed = await withCheckedContinuation { authorization = $0 }
      try Task.checkCancellation()
      guard allowed else { return "Cancelled." }
    }
    let title = Native.currentName(keeper)
    try await waitForDestination(target, foreground: true)
    try await BrowserTabs.activate(keeper, pid: pid, window: window, title: title)
    target.followOpenedWindow(window)
    await target.pinTab()
    if let knownHost, !(await BrowserTabs.read(window).isAt(knownHost)) {
      throw Problem("The selected tab didn’t match \(name). No tabs were closed.")
    }
    let close = inspection.start("Use Vivaldi’s Close Other Tabs")
    try await waitForDestination(target, foreground: true)
    guard BrowserTabs.selected(keeper) else { throw Problem("The tab to keep is no longer selected.") }
    try BrowserTabs.click(keeper, pid: pid, window: window, title: title, menu: true)
    let root = AXUIElementCreateApplication(pid)
    var command: AXUIElement?
    for delay in [30, 50, 80, 130, 210, 340] {
      try await Task.sleep(for: .milliseconds(delay))
      try await waitForDestination(target, foreground: true)
      if let item = closeOthersMenuItem(root, tab: keeper) {
        command = item
        break
      }
    }
    guard let command, BrowserTabs.selected(keeper),
      closeOthersMenuItem(root, tab: keeper) == command
    else { throw Problem("I couldn’t verify Vivaldi’s Close Other Tabs menu. No tabs were closed.") }
    try Native.verify(pid)
    guard AXUIElementPerformAction(command, kAXPressAction as CFString) == .success else {
      throw Problem("Vivaldi didn’t confirm the tab menu action. Check which tabs remain.")
    }
    inspection.mark(close, .sent)
    for delay in [40, 70, 110, 180, 300, 470, 650] {
      try await Task.sleep(for: .milliseconds(delay))
      try Task.checkCancellation()
      let remaining = await BrowserTabs.read(window).tabs
      if remaining.count == 1, remaining.first == keeper, BrowserTabs.selected(keeper) {
        inspection.mark(close, .verified)
        return "Kept \(name) open. It’s the only tab in this Vivaldi window."
      }
    }
    return "I requested Close Other Tabs and couldn’t verify the final tab list. Check Vivaldi for a confirmation."
  }

  private func closeOthersMenuItem(_ root: AXUIElement, tab: AXUIElement) -> AXUIElement? {
    var elements: [AXUIElement] = Native.attr(root, kAXChildrenAttribute) ?? []
    for owner in [root, tab] {
      if let shown: AXUIElement = Native.attr(owner, kAXShownMenuUIElementAttribute) {
        elements.append(shown)
      }
    }
    if let focus: AXUIElement = Native.attr(root, kAXFocusedUIElementAttribute) {
      var ancestor: AXUIElement? = focus
      for _ in 0..<8 {
        guard let node = ancestor else { break }
        if (Native.attr(node, kAXRoleAttribute) as String?) == "AXMenu" {
          elements.append(node)
          break
        }
        ancestor = Native.attr(node, kAXParentAttribute)
      }
    }
    var items: [AXUIElement] = []
    for menu in elements where (Native.attr(menu, kAXRoleAttribute) as String?) == "AXMenu" {
      let children: [AXUIElement] = Native.attr(menu, kAXChildrenAttribute) ?? []
      for item in children where (Native.attr(item, kAXRoleAttribute) as String?) == "AXMenuItem" {
        if ["closeothertabs", "closeallothertabs"].contains(Intent.key(Native.currentName(item))),
          (Native.attr(item, kAXEnabledAttribute) as Bool?) == true, !items.contains(item)
        {
          items.append(item)
        }
      }
    }
    return items.count == 1 ? items[0] : nil
  }
}
