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
    if CommandLine.arguments.contains("--web-typing") {
      try await checkWebTyping()
      return
    }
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
  // Deliver both halves of the click through the real panel. A direct openVoice()
  // call cannot catch the old hover-then-click toggle race.
  @MainActor static func clickHeader(_ panel: NotchPanel, screen: NSScreen, right: Bool) throws {
    let geometry = NotchGeometry(screen: screen)
    let dx = (geometry.frame.width - geometry.wing) / 2
    let point = CGPoint(
      x: panel.frame.width / 2 + (right ? dx : -dx),
      y: panel.frame.height - geometry.frame.height / 2)
    for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
      guard
        let event = NSEvent.mouseEvent(
          with: type, location: point, modifierFlags: [],
          timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: panel.windowNumber,
          context: nil, eventNumber: 1, clickCount: 1, pressure: 1)
      else { throw Problem("Could not create panel click") }
      panel.sendEvent(event)
    }
  }

  @MainActor static func enter(
    _ command: String, panel: NotchPanel, session: Session,
    screen: NSScreen
  ) async throws {
    guard let fixture = NSWorkspace.shared.frontmostApplication,
      fixture.bundleIdentifier == "org.opendevsociety.interaction-test"
    else { throw Problem("Test form lost focus before " + command) }
    panel.hover(true)
    try await Task.sleep(for: .milliseconds(180))
    try clickHeader(panel, screen: screen, right: false)
    try await Task.sleep(for: .milliseconds(160))
    guard session.expanded, !panel.isKeyWindow, fixture.isActive else {
      throw Problem("The voice panel took focus or failed to open")
    }
    // Supply the recognizer result without recording or injecting a key event.
    session.listening = true
    session.expanded = false
    session.hear(command, final: true)
    session.endListening()
    try await Task.sleep(for: .milliseconds(60))
    await session.work?.value
    guard session.lastRequest == command, !session.failed, !panel.isKeyWindow else {
      throw Problem("Panel submission failed for " + command + ": " + session.answer)
    }
  }

  // Exercise the actual utility windows without recording audio or typing into another app.
  @MainActor static func checkListening() async throws {
    let session = Session()
    let screen = NSScreen.screens[0]
    let panel = NotchPanel(session: session, screen: screen)
    defer { panel.orderOut(nil) }
    let compact = NotchGeometry(screen: screen).frame
    let previous = NSWorkspace.shared.frontmostApplication
    let feedback = Feedback()
    feedback.attach(session)
    defer { withExtendedLifetime(feedback) {} }
    func pointerVisible() -> Bool {
      NSApp.windows.contains {
        $0.isVisible && $0.ignoresMouseEvents && $0.frame.size == NSSize(width: 48, height: 48)
      }
    }
    guard !pointerVisible(),
      panel.collectionBehavior.contains([.canJoinAllApplications, .fullScreenAuxiliary])
    else {
      throw Problem("Idle cursor or incorrect Space behavior")
    }
    guard panel.isVisible, !panel.isKeyWindow, panel.frame == compact, !session.listening else {
      throw Problem("Idle notch")
    }
    panel.hover(true)
    try await Task.sleep(for: .milliseconds(280))
    guard !panel.isKeyWindow, panel.frame.width > compact.width, panel.frame.maxY == compact.maxY,
      NSWorkspace.shared.frontmostApplication == previous
    else { throw Problem("Hover focus or position") }
    panel.hover(false)
    try await Task.sleep(for: .milliseconds(340))
    guard panel.frame == compact else { throw Problem("Collapse") }
    session.hide = { [weak panel] in panel?.collapse() }
    session.showVoice = { [weak panel] in panel?.openVoice() }
    panel.hover(true)
    try await Task.sleep(for: .milliseconds(200))
    try clickHeader(panel, screen: screen, right: false)
    try await Task.sleep(for: .milliseconds(240))
    guard !panel.isKeyWindow, session.expanded, !session.listening else {
      throw Problem("Opening the voice controls should keep the other app focused")
    }
    try clickHeader(panel, screen: screen, right: true)
    guard session.compact else { throw Problem("Second click did not collapse voice controls") }
    try clickHeader(panel, screen: screen, right: false)
    try await Task.sleep(for: .milliseconds(180))
    guard !panel.isKeyWindow, session.expanded else {
      throw Problem("Logo did not show the microphone")
    }
    panel.collapse()
    try await Task.sleep(for: .milliseconds(220))
    var errorObserved = false
    session.present = { kind, text in errorObserved = kind == .error && text == "Example failure" }
    session.speechError("Example failure")
    guard errorObserved, session.compact, !panel.isKeyWindow, panel.frame.height == compact.height
    else {
      throw Problem("Failure hidden or took keyboard focus")
    }
    session.stop()
    session.listening = true
    session.microphoneReady = true
    var stream = LiveSpeech()
    guard LiveSpeech.timing("open browser") == (240, false),
      LiveSpeech.timing("scroll down").delay <= 300,
      LiveSpeech.timing("search for taare").delay > LiveSpeech.timing("browser").delay,
      stream.update("Open Spotify and then search for", final: false) == ["Open Spotify"],
      stream.update("Open Spotify and then search for Taare", final: false).isEmpty,
      stream.update("Open Spotify, and then search for Taare.", final: true) == [
        "search for Taare."
      ],
      stream.update("Browser", final: false).isEmpty, stream.commit() == "Browser",
      stream.update("Browser", final: false).isEmpty, stream.commit() == "Browser",
      stream.update("Open browser", final: true) == ["Open browser"],
      stream.update("Switch my", final: true).isEmpty,
      stream.update("tab", final: true) == ["Switch my tab"],
      stream.update("Type hello and then click Play", final: false).isEmpty
    else { throw Problem("Recognition revisions or clause splitting") }
    // Local only. Confirm work completes without a mic tap, then queue another
    // command before the task gets its first turn on the main actor.
    session.hear("Clear annotations", final: false)
    try await Task.sleep(for: .milliseconds(920))
    guard session.listening, pointerVisible(), session.lastRequest == "Clear annotations",
      session.answer == "Cards cleared.", panel.frame == compact, !panel.isKeyWindow
    else { throw Problem("Automatic execution with microphone open") }
    // The recognizer may never finalize the previous turn. A standalone
    // partial from the next one must still run, even after a cancellation.
    session.hear("Clear marks", final: false)
    try await Task.sleep(for: .milliseconds(960))
    guard session.listening, session.lastRequest == "Clear marks",
      session.answer == "Cards cleared.", session.work == nil
    else { throw Problem("Second standalone voice request was ignored") }
    session.hear("Open", final: false)
    session.cancelActions()
    session.hear("Clear marks", final: true)
    session.hear("Clear arrows", final: true)
    guard session.busy, session.listening, session.speechQueue.map(\.command) == ["Clear arrows"]
    else { throw Problem("Live task queue") }
    try clickHeader(panel, screen: screen, right: true)
    guard !session.listening, session.busy else { throw Problem("Mic stop cancelled a run") }
    await session.work?.value
    await session.work?.value
    try await Task.sleep(for: .milliseconds(230))
    guard !pointerVisible(), !session.active, session.lastRequest == "Clear arrows",
      session.answer == "Cards cleared.", panel.frame == compact
    else { throw Problem("Live follow-up or pointer dismissal") }
    print(
      "Verified live dispatch, revisions, multi-clause speech, follow-up order, compact listening and independent mic stop"
    )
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
    feedback.attach(session)
    let screen = NSScreen.main!
    let panel = NotchPanel(session: session, screen: screen)
    defer { panel.orderOut(nil) }
    var markers = [CGPoint]()
    session.arrive = { await feedback.arrive() }
    session.marker = { point, label in
      if let point { markers.append(point) }
      feedback.mark(point, label)
    }
    guard p.isActive else { throw Problem("Test interrupted before input.") }
    if direct {
      try await enter("Annotate this screen", panel: panel, session: session, screen: screen)
      try await Task.sleep(for: .milliseconds(400))
      let labels = NSApp.windows.filter { $0.isVisible && $0.contentView is GuideMark }
      guard p.isActive else { throw Problem("The temporary form lost focus after annotation") }
      guard labels.count >= 2, labels.allSatisfy({ $0.ignoresMouseEvents }) else {
        throw Problem("Not enough click-through labels on the active form")
      }
      print("Verified simulated speech for Annotate this screen:", labels.count, "arrows")
      guard let index = session.cards.numbered.firstIndex(where: { $0.name == "next song" }) else {
        throw Problem("Expected a label for Next song")
      }
      try await enter(
        "Click number " + String(index + 1), panel: panel, session: session, screen: screen)
      let advanced = try await Native.tree(p.processIdentifier)
      guard advanced.contains(where: { $0.label.contains("Track advanced") }) else {
        throw Problem("The numbered control didn’t respond")
      }
      markers.removeAll()
      for command in [
        "Circle the Play button in red", "Draw a blue arrow to the Play button",
        "Write Start here at the top left in yellow on black",
      ] {
        try await enter(command, panel: panel, session: session, screen: screen)
        guard p.isActive,
          NSApp.windows.contains(where: {
            $0.isVisible && $0.ignoresMouseEvents && $0.contentView is InkView
          })
        else { throw Problem("No ink for " + command) }
      }
      print("Verified numbered click by readback, circle, arrow and positioned text")
      try await enter("Clear annotations", panel: panel, session: session, screen: screen)
      guard session.cards.displayed == 0 else { throw Problem("Annotations stayed on screen") }
      try await enter(
        "Put a note on screen saying Review this later", panel: panel,
        session: session, screen: screen)
      guard session.cards.displayed == 1 && p.isActive else { throw Problem("Note missing") }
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
    let result: String
    if direct {
      try await enter(
        "Type Input check 25 then click on the Play button", panel: panel,
        session: session, screen: screen)
      result = session.answer
    } else {
      result = try await session.run(
        "Enter Input check 25 in Search and click Play", profile: profile)
    }
    let elapsed = Int((ProcessInfo.processInfo.systemUptime - start) * 1000)
    let actual = panel.frame
    guard actual == NotchGeometry(screen: screen).frame else {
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
      if await InteractionModel.shared.match("next track", in: ui, app: "Test") != nil {
        let started = Date()
        _ = try await session.run("Next track", profile: profile)
        session.status = ""
        let refreshed = try await Native.tree(p.processIdentifier)
        guard refreshed.contains(where: { $0.label.contains("Track advanced") }) else {
          throw Problem("Semantic control failed readback")
        }
        print(
          "Local model selected Next song and verified the result in",
          Int(Date().timeIntervalSince(started) * 1000), "ms")
      }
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
      try await enter("Scroll", panel: panel, session: session, screen: screen)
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
