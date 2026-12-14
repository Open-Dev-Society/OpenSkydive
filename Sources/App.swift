import Carbon.HIToolbox
import SwiftUI

final class FloatingPanel: NSPanel {
  override var canBecomeKey: Bool { true }
  override var canBecomeMain: Bool { false }
  override func performKeyEquivalent(with event: NSEvent) -> Bool {
    if event.modifierFlags.intersection(.deviceIndependentFlagsMask) == .command,
      let key = event.charactersIgnoringModifiers,
      let action = ["a": "selectAll:", "c": "copy:", "v": "paste:", "x": "cut:", "z": "undo:"][key]
    {
      return NSApp.sendAction(NSSelectorFromString(action), to: nil, from: nil)
    }
    return super.performKeyEquivalent(with: event)
  }
}

@MainActor final class App: NSObject, NSApplicationDelegate, NSMenuDelegate {
  let session = Session()
  var panel: FloatingPanel!
  var pointer: NSPanel!
  var prefs: NSWindow?
  var item: NSStatusItem!
  var hotKey: EventHotKeyRef?
  var shortcut = "⌃Space"
  var lastEsc: TimeInterval = 0
  var start: NSPoint?
  var dock = UserDefaults.standard.integer(forKey: "position")
  var screen: NSScreen {
    NSScreen.screens.first(where: { $0.frame.contains(NSEvent.mouseLocation) })
      ?? NSScreen.screens[0]
  }
  var currentScreen: NSScreen?

  func applicationDidFinishLaunching(_ notification: Notification) {
    let args = CommandLine.arguments
    if args.contains("--test") {
      Task {
        do {
          try await Tests.run()
          exit(0)
        } catch {
          print("Failed:", error)
          exit(1)
        }
      }
      return
    }
    if args.contains("--preview") {
      Tests.render(args.last!)
      exit(0)
    }
    if args.contains("--browser-test") {
      Task {
        do {
          session.preferredBrowser = "Vivaldi"
          let message = try await session.run(
            "Prepare a 3 min game on chess.com", profile: Profile(.device))
          print(message, "connected PID", session.web.pid ?? 0, "active", session.web.active)
          let (_, items) = try await session.web.snapshot()
          guard items.contains(where: { $0.label.hasPrefix("button 3 min (") }),
            session.web.connected
          else { throw Problem("No connected page") }
          let followup = try await session.run(
            "Point to Start Game in the connected window", profile: Profile(.device))
          guard followup.lowercased().contains("start game") else { throw Problem(followup) }
          print("Verified connected follow-up", followup)
          session.web.close()
          exit(0)
        } catch {
          print(error)
          session.web.close()
          exit(1)
        }
      }
      return
    }
    if let other = NSRunningApplication.runningApplications(
      withBundleIdentifier: Bundle.main.bundleIdentifier ?? ""
    ).first(where: { $0.processIdentifier != getpid() }) {
      other.activate()
      NSApp.terminate(nil)
      return
    }
    panel = FloatingPanel(
      contentRect: NSRect(x: 0, y: 0, width: 400, height: 140),
      styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
    pointer = NSPanel(
      contentRect: NSRect(x: 0, y: 0, width: 265, height: 55),
      styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
    for window in [panel!, pointer!] {
      window.backgroundColor = .clear
      window.isOpaque = false
      window.hasShadow = false
      window.level = .statusBar
      window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
      window.hidesOnDeactivate = false
      window.isReleasedWhenClosed = false
      window.isFloatingPanel = true
    }
    pointer.ignoresMouseEvents = true
    session.hide = { [weak self] in self?.hide() }
    session.resign = { [weak self] in self?.panel.resignKey() }
    session.marker = { [weak self] p, name in self?.mark(p, name) }
    session.settings = { [weak self] in self?.settings() }
    let host = NSHostingView(
      rootView: PanelView(
        s: session, resize: { [weak self] _ in self?.layout() },
        drag: { [weak self] delta, done in self?.drag(delta, done) }))
    host.sizingOptions = []
    panel.contentView = host
    item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    item.button?.image = NSImage(
      systemSymbolName: "cursorarrow.rays", accessibilityDescription: "OpenSkydive")
    let menu = NSMenu()
    menu.delegate = self
    item.menu = menu
    setupKeys()
    refreshAccess()
    session.checkHelper()
    // Setup is opt-in. A missing capability never opens a panel on launch.
    if args.contains("--repair-permissions") {
      DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { self.session.requestRepair() }
    }
    Timer.scheduledTimer(withTimeInterval: 1.2, repeats: true) { [weak self] _ in
      Task { @MainActor in self?.refreshAccess() }
    }
    NotificationCenter.default.addObserver(
      self, selector: #selector(refreshAccess), name: NSApplication.didBecomeActiveNotification,
      object: nil)
    NotificationCenter.default.addObserver(
      self, selector: #selector(layout), name: NSApplication.didChangeScreenParametersNotification,
      object: nil)
    show()
    if args.contains("--request-control") && !session.permissions.ready {
      DispatchQueue.main.asyncAfter(deadline: .now() + 0.55) { self.session.openAccess() }
    }
    if args.contains("--request-screen") {
      DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { self.session.requestScreen() }
    }
    if args.contains("--smoke") {
      Task { @MainActor in
        do {
          try await Task.sleep(for: .milliseconds(550))
          print(
            "Panel visible", panel.isVisible, "key", panel.isKeyWindow, "shortcut", shortcut,
            "responder", String(describing: panel.firstResponder?.className))
          precondition(panel.isVisible && panel.frame.width >= 380)
          session.submit("Open Calculator")
          await session.work?.value
          print("Launch flow", session.answer)
          precondition(session.answer == "Opened Calculator.")
          try await Task.sleep(for: .milliseconds(400))
          print("Active app", NSWorkspace.shared.frontmostApplication?.localizedName ?? "unknown")
          settings()
          try await Task.sleep(for: .milliseconds(550))
          precondition(prefs?.isVisible == true)
          if let host = prefs?.contentView,
            let bitmap = host.bitmapImageRepForCachingDisplay(in: host.bounds)
          {
            host.cacheDisplay(in: host.bounds, to: bitmap)
            try bitmap.representation(using: .png, properties: [:])!.write(
              to: URL(fileURLWithPath: args.last!))
          }
          prefs?.close()
          try await Task.sleep(for: .milliseconds(500))
          precondition(panel.isVisible)
          print("Settings opened and closed, panel restored")
          session.submit("Where is the Play button?")
          session.stop()
          try await Task.sleep(for: .milliseconds(350))
          precondition(!session.active && session.answer.isEmpty)
          print("Stop passed")
          if Desktop.findApp("Vivaldi") != nil {
            session.submit("Hey, could you open Vi Valdi for me?")
            await session.work?.value
            try await Task.sleep(for: .milliseconds(850))
            let active = NSWorkspace.shared.frontmostApplication?.bundleIdentifier
            print("Vivaldi check", session.answer, active ?? "unknown")
            guard session.preferredBrowser == "Vivaldi", active == "com.vivaldi.Vivaldi",
              session.review.isEmpty
            else { throw Problem("Vivaldi failed to come forward") }
          }
          exit(0)
        } catch {
          print(error)
          exit(1)
        }
      }
    }
  }
  func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool
  {
    show()
    return true
  }
  func menuNeedsUpdate(_ menu: NSMenu) {
    menu.removeAllItems()
    func add(_ label: String, _ action: Selector) -> NSMenuItem {
      let row = menu.addItem(withTitle: label, action: action, keyEquivalent: "")
      row.target = self
      return row
    }
    _ = add((panel.isVisible ? "Hide" : "Show") + " OpenSkydive    " + shortcut, #selector(toggle))
    _ = add(session.listening ? "Switch to typing    ⌘D" : "Voice    ⌘D", #selector(voice))
    if session.active { _ = add("Stop    Esc Esc", #selector(stop)) }
    let replyMenu = NSMenu()
    for mode in SpeechMode.allCases {
      let row = replyMenu.addItem(
        withTitle: mode.rawValue, action: #selector(changeSpeech(_:)), keyEquivalent: "")
      row.target = self
      row.state = session.speechMode == mode ? .on : .off
    }
    menu.addItem(withTitle: "Spoken replies", action: nil, keyEquivalent: "").submenu = replyMenu
    _ = add("New conversation", #selector(clear))
    _ = add("Chess Practice…", #selector(practice))
    _ = add("Share Window…", #selector(share))
    _ = add("Open connected Vivaldi window", #selector(webOpen))
    if session.web.connected { _ = add("Close connected window", #selector(webClose)) }
    let review = add("Review every step", #selector(toggleReview))
    review.state = session.strictReview ? .on : .off
    menu.addItem(.separator())
    _ = add("Personal AI…", #selector(settings))
    for p in session.models.all {
      let row = add(p.title, #selector(selectProfile(_:)))
      row.representedObject = p.id
      row.state = session.models.selected == p.id ? .on : .off
    }
    menu.addItem(.separator())
    let device = add("Device Control and Data Access…", #selector(access))
    device.state = AXIsProcessTrusted() ? .on : .off
    let screen = add("Screen Recording…", #selector(capture))
    screen.state = CGPreflightScreenCaptureAccess() ? .on : .off
    let read = add("Read active window text", #selector(toggleScreen))
    read.state = session.readWindowText ? .on : .off
    _ = add("Show in Finder", #selector(reveal))
    menu.addItem(.separator())
    _ = add("Quit OpenSkydive", #selector(quit))
  }
  @objc func changeSpeech(_ sender: NSMenuItem) {
    if let mode = SpeechMode(rawValue: sender.title) { session.speechMode = mode }
  }
  @objc func practice() {
    show()
    session.submit("Open Chess Practice")
  }
  @objc func share() {
    show()
    session.share()
  }
  @objc func webOpen() {
    show()
    session.connectedWindow()
  }
  @objc func webClose() {
    session.stop()
    session.web.close()
  }
  @objc func refreshAccess() {
    session.refreshPermissions()
  }
  @objc func reveal() { NSWorkspace.shared.activateFileViewerSelecting([Bundle.main.bundleURL]) }
  @objc func quit() {
    session.stop()
    NSApp.terminate(nil)
  }
  func applicationWillTerminate(_ notification: Notification) {
    session.web.close()
    session.silence()
  }
  @objc func access() {
    show()
    session.openAccess()
  }
  @objc func capture() {
    show()
    session.requestScreen()
  }
  @objc func toggleScreen() {
    if !session.readWindowText && !session.screenGranted {
      capture()
    } else {
      session.readWindowText.toggle()
    }
  }
  @objc func selectProfile(_ sender: NSMenuItem) {
    if let id = sender.representedObject as? UUID { session.models.select(id) }
  }
  @objc func toggleReview() { session.strictReview.toggle() }
  @objc func clear() {
    session.lastWebsite = nil
    session.preferredBrowser = nil
    session.lastRequest = ""
    session.stop()
    session.history = []
    session.draft = ""
    show()
  }
  @objc func settings() {
    hide()
    if prefs == nil {
      let win = NSWindow(
        contentRect: NSRect(x: 0, y: 0, width: 705, height: 510),
        styleMask: [.titled, .closable, .miniaturizable], backing: .buffered, defer: false)
      win.isReleasedWhenClosed = false
      win.title = "OpenSkydive"
      win.contentView = NSHostingView(rootView: Preferences(models: session.models))
      win.center()
      prefs = win
      NotificationCenter.default.addObserver(
        self, selector: #selector(prefsClosed), name: NSWindow.willCloseNotification, object: win)
    }
    NSApp.activate(ignoringOtherApps: true)
    prefs?.makeKeyAndOrderFront(nil)
  }
  @objc func prefsClosed() {
    NSApp.deactivate()
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { self.show() }
  }
  @objc func layout() {
    let rect = (currentScreen ?? screen).visibleFrame
    let width = session.width + 20
    let height = session.height + 20
    let x = dock < 0 ? rect.minX + 8 : dock > 0 ? rect.maxX - width - 8 : rect.midX - width / 2
    panel.setFrame(
      NSRect(x: x.rounded(), y: rect.maxY - height, width: width, height: height), display: true)
  }
  func drag(_ delta: CGSize, _ done: Bool) {
    if start == nil { start = panel.frame.origin }
    let pos = start!
    panel.setFrameOrigin(NSPoint(x: pos.x + delta.width, y: pos.y - delta.height))
    if done {
      start = nil
      currentScreen = screen
      let relative = (NSEvent.mouseLocation.x - screen.frame.midX) / screen.frame.width
      dock = abs(relative) < 0.2 ? 0 : (relative < 0 ? -1 : 1)
      UserDefaults.standard.set(dock, forKey: "position")
      layout()
    }
  }
  func mark(_ point: CGPoint?, _ name: String) {
    guard let point else {
      pointer.orderOut(nil)
      return
    }
    pointer.contentView = NSHostingView(rootView: PointView(name: name))
    pointer.setFrameTopLeftPoint(NSPoint(x: point.x, y: NSScreen.screens[0].frame.maxY - point.y))
    pointer.orderFrontRegardless()
  }
  func show() {
    currentScreen = screen
    session.typeMode()
    layout()
    panel.makeKeyAndOrderFront(nil)
  }
  func hide() {
    session.stop()
    panel.orderOut(nil)
  }
  @objc func toggle() { if panel.isVisible { hide() } else { show() } }
  @objc func stop() {
    session.stop()
    panel.makeKeyAndOrderFront(nil)
  }
  @objc func voice() {
    if !panel.isVisible { show() }
    session.toggleVoice()
    if !session.listening { panel.makeKeyAndOrderFront(nil) }
  }
  func handleEsc(_ event: NSEvent) {
    if session.active {
      if event.timestamp - lastEsc < 1 { stop() }
      lastEsc = event.timestamp
    } else if panel.isKeyWindow {
      hide()
    }
  }
  func setupKeys() {
    var event = EventTypeSpec(
      eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
    InstallEventHandler(
      GetApplicationEventTarget(),
      { _, _, _ in
        DispatchQueue.main.async { (NSApp.delegate as? App)?.toggle() }
        return noErr
      }, 1, &event, nil, nil)
    let id = EventHotKeyID(signature: 0x534B_5944, id: 1)
    if RegisterEventHotKey(
      UInt32(kVK_Space), UInt32(controlKey), id, GetApplicationEventTarget(), 0, &hotKey) != noErr
    {
      shortcut = "⌃⌥Space"
      if RegisterEventHotKey(
        UInt32(kVK_Space), UInt32(controlKey | optionKey), id, GetApplicationEventTarget(), 0,
        &hotKey) != noErr
      {
        shortcut = ""
      }
    }
    NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] e in
      guard let self, self.panel.isVisible else { return e }
      if e.keyCode == 53 {
        self.handleEsc(e)
        return nil
      }
      if e.modifierFlags.contains(.command), e.charactersIgnoringModifiers == "d" {
        self.voice()
        return nil
      }
      return e
    }
    NSEvent.addGlobalMonitorForEvents(matching: .keyDown) { [weak self] e in
      if e.keyCode == 53 {
        DispatchQueue.main.async { if self?.session.active == true { self?.handleEsc(e) } }
      }
    }
  }
}

@main enum Main {
  @MainActor static func main() {
    signal(SIGPIPE, SIG_IGN)
    let app = NSApplication.shared
    if CommandLine.arguments.contains("--icon") {
      Tests.icon(CommandLine.arguments.last!)
      return
    }
    app.setActivationPolicy(.accessory)
    let delegate = App()
    app.delegate = delegate
    withExtendedLifetime(delegate) { app.run() }
  }
}
