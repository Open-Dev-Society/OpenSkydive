import AppKit

@main enum LoopCheck {
  @MainActor static func main() async {
    do { try await run() } catch {
      print("Check stopped", error.localizedDescription)
      exit(1)
    }
  }
  @MainActor static func run() async throws {
    _ = NSApplication.shared
    if CommandLine.arguments.contains("--notch-only") {
      try await checkListening()
      return
    }
    let url = URL(fileURLWithPath: CommandLine.arguments[1])
    guard Bundle(url: url)?.bundleIdentifier == "org.opendevsociety.interaction-test" else {
      throw Problem("Missing fixture")
    }
    try await check(url, direct: false)
    try await check(url, direct: true)
  }
  // Exercise the actual utility windows without recording audio or typing into another app.
  @MainActor static func checkListening() async throws {
    let session = Session()
    let feedback = Feedback()
    let panel = NSPanel(
      contentRect: CGRect(x: 0, y: 800, width: 280, height: 100),
      styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
    let screen = NSScreen.screens[0]
    session.stage = { [weak session] in
      if let session { feedback.update(session, panel: panel, screen: screen) }
    }
    session.listening = true
    session.hear("Switch my", final: false)
    try await Task.sleep(for: .milliseconds(650))
    guard session.work == nil && session.lastRequest.isEmpty else {
      throw Problem("Premature submission")
    }
    for status in ["", "Thinking", "Typing", ""] {
      session.status = status
      if status.isEmpty { session.answer = "Synthetic reply" }
      try await Task.sleep(for: .milliseconds(100))
      guard panel.alphaValue == 0 && panel.ignoresMouseEvents,
        feedback.islandFrame == NotchGeometry(screen: screen).frame
      else {
        throw Problem("Listening panel left the notch")
      }
    }
    session.stop()
    try await Task.sleep(for: .milliseconds(80))
    guard feedback.islandFrame == nil && panel.alphaValue == 1 && !panel.ignoresMouseEvents else {
      throw Problem("Voice stop failed")
    }
    print("Voice state, incomplete speech, processing, reply and stop verified on live panels")
  }
  @MainActor static func check(_ url: URL, direct: Bool) async throws {
    let c = NSWorkspace.OpenConfiguration()
    c.createsNewApplicationInstance = true
    let p = try await NSWorkspace.shared.openApplication(at: url, configuration: c)
    defer { _ = p.terminate() }
    for _ in 0..<20 {
      try await Task.sleep(for: .milliseconds(145))
      if p.isActive { break }
    }
    guard NSWorkspace.shared.frontmostApplication?.processIdentifier == p.processIdentifier else {
      throw Problem("The temporary form did not become active.")
    }
    let session = Session()
    session.readWindowText = false
    var profile = Profile(.api)
    profile.model = "loop"
    profile.endpoint = CommandLine.arguments[2]
    let feedback = Feedback()
    let panel = NSPanel(
      contentRect: CGRect(x: 0, y: 400, width: 280, height: 100),
      styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
    let screen = NSScreen.main!
    var markers = [CGPoint]()
    session.stage = { [weak session] in
      if let session { feedback.update(session, panel: panel, screen: screen) }
    }
    session.arrive = { await feedback.arrive() }
    session.marker = { point, label in
      if let point { markers.append(point) }
      feedback.mark(point, label)
    }
    guard p.isActive else { throw Problem("Test interrupted before input.") }
    if direct {
      _ = try await session.run("Label the Play button with Start here", profile: profile)
      guard session.cards.displayed == 2, p.isActive else {
        throw Problem("Card or highlight missing, or focus stolen")
      }
      _ = try await session.run("Clear cards", profile: profile)
      guard session.cards.displayed == 0 else { throw Problem("Cards still visible") }
      _ = try await session.run("Summarize this window in cards", profile: profile)
      guard session.cards.displayed == 4, p.isActive else {
        throw Problem("Missing model annotation")
      }
      print(
        "Verified nonactivating card, highlight, dismissal and two model cards in live application")
    }
    let start = ProcessInfo.processInfo.systemUptime
    let result = try await session.run(
      direct
        ? "Type Input check 25 then click on the Play button"
        : "Enter Input check 25 in Search and click Play", profile: profile)
    let elapsed = Int((ProcessInfo.processInfo.systemUptime - start) * 1000)
    guard let actual = feedback.islandFrame, actual == NotchGeometry(screen: screen).frame else {
      throw Problem("macOS moved the activity indicator outside the notch strip.")
    }
    print("Verified live indicator frame", actual)
    session.status = ""
    guard direct ? result.contains("Clicked") : result == "Verified",
      markers.count == 2, markers[0] != markers[1], !session.accessNeeded && !session.screenSetup
    else {
      throw Problem("Unexpected result")
    }
    var ui = try await Native.tree(p.processIdentifier)
    for _ in 0..<10 where !ui.contains(where: { $0.label.contains("Input verified") }) {
      try await Task.sleep(for: .milliseconds(20))
      ui = try await Native.tree(p.processIdentifier)
    }
    guard ui.contains(where: { $0.label.contains("Input verified") }) else {
      throw Problem("No confirmation in UI")
    }
    print(direct ? "Local" : "Loopback", "milliseconds", elapsed)
    if direct {
      let root = AXUIElementCreateApplication(p.processIdentifier)
      guard let field = ui.first(where: { $0.label == "TextField Search" })?.native else {
        throw Problem("Missing field")
      }
      try Native.act(
        Step(kind: .click, target: 1, value: ""), element: field, pid: p.processIdentifier)
      guard
        AXUIElementSetAttributeValue(field, kAXValueAttribute as CFString, "" as CFString)
          == .success,
        let cleared: String = Native.attr(field, kAXValueAttribute), cleared.isEmpty
      else {
        throw Problem("Could not clear the fixture")
      }
      let message = "Keyboard check 1234 🌤️ and café"
      try Native.sendText(message, to: field, pid: p.processIdentifier)
      try await Task.sleep(for: .milliseconds(100))
      guard let focus: AXUIElement = Native.attr(root, kAXFocusedUIElementAttribute),
        let value: String = Native.attr(focus, kAXValueAttribute), value == message
      else {
        throw Problem("Keyboard read-back failed")
      }
      print("Verified Unicode keyboard fallback with read-back")
      guard p.isActive else { throw Problem("Test interrupted before scrolling.") }
      _ = try await session.run("Scroll", profile: profile)
      session.status = ""
      try await Task.sleep(for: .milliseconds(150))
      let scrolled = try await Native.tree(p.processIdentifier)
      guard let confirmation = scrolled.first(where: { $0.label.contains("Scroll verified") })
      else {
        throw Problem("No scroll input reached the temporary form")
      }
      print(confirmation.label)
      guard p.isActive else { throw Problem("Test interrupted before app search.") }
      let environment = WorkspaceContext.live()
      guard environment.windows.contains(where: { $0.pid == p.processIdentifier && $0.visible })
      else {
        throw Problem("Test window not detected.")
      }
      _ = try await session.run("Search for Taare in InteractionCheck", profile: profile)
      session.status = ""
      guard let readback: String = Native.attr(field, kAXValueAttribute), readback == "Taare" else {
        throw Problem("Search did not replace the previous query in the app.")
      }
      print("Verified replacement search in a native application")
    }
    _ = p.terminate()
    try await Task.sleep(for: .milliseconds(450))
    guard !panel.ignoresMouseEvents && panel.alphaValue == 1 else {
      throw Problem("Panel failed to return")
    }
    print("Verified search field typing, Play button action and read-back")
  }
}
