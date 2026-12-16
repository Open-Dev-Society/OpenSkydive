import Carbon.HIToolbox
import SwiftUI

@MainActor final class App: NSObject, NSApplicationDelegate, NSMenuDelegate {
  let session = Session()
  var panel: NotchPanel!
  let feedback = Feedback()
  var prefs: NSWindow?
  var item: NSStatusItem!
  var hotKey: EventHotKeyRef?
  var typingKey: EventHotKeyRef?
  var voiceKey: EventHotKeyRef?
  private var heldShortcuts = Set<UInt32>()
  let message = DesktopMessage()
  var shortcut = ""
  let inputShortcuts: [(String, Int, Int)] = [
    ("⌃Space", kVK_Space, controlKey), ("⌃⌥Space", kVK_Space, controlKey | optionKey),
    ("⌃⌥S", kVK_ANSI_S, controlKey | optionKey),
  ]
  var lastEsc: TimeInterval = 0
  var notchScreen: NSScreen {
    NSScreen.screens.first { $0.auxiliaryTopLeftArea != nil && $0.auxiliaryTopRightArea != nil }
      ?? NSScreen.screens[0]
  }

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
    if let other = NSRunningApplication.runningApplications(
      withBundleIdentifier: Bundle.main.bundleIdentifier ?? ""
    ).first(where: { $0.processIdentifier != getpid() }) {
      other.activate()
      NSApp.terminate(nil)
      return
    }
    panel = NotchPanel(session: session, screen: notchScreen)
    session.present = { [weak self] kind, text in self?.message.show(kind, text: text) }
    session.dismissMessage = { [weak self] in self?.message.hide() }
    session.showVoice = { [weak self] in
      guard let self else { return }
      self.show()
    }
    session.hide = { [weak self] in self?.hide() }
    feedback.attach(session)
    session.arrive = { [weak self] in await self?.feedback.arrive() }
    session.marker = { [weak self] p, name in
      self?.panel.avoidTarget(p)
      self?.feedback.mark(p, name)
    }
    item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    item.button?.image = NSImage(
      systemSymbolName: "cursorarrow.rays", accessibilityDescription: "OpenSkydive")
    let menu = NSMenu()
    menu.delegate = self
    item.menu = menu
    setupKeys()
    session.voice.prepareWhisper()
    UserDefaults.standard.set(
      LocalWhisper.enabled ? "Whisper Turbo" : "Apple Speech", forKey: "installedTranscription")
    // Observe only the event kind and source. Never collect keys or pointer paths.
    NSEvent.addGlobalMonitorForEvents(matching: [
      .keyDown, .leftMouseDown, .rightMouseDown, .leftMouseDragged,
    ]) { [weak self] event in
      if event.type == .keyDown, event.modifierFlags.contains(.control) {
        if [UInt16(kVK_Space), UInt16(kVK_ANSI_D), UInt16(kVK_ANSI_S)].contains(event.keyCode) {
          return
        }
        if event.modifierFlags.contains(.option),
          [UInt16(kVK_ANSI_T), UInt16(kVK_ANSI_V)].contains(event.keyCode)
        {
          return
        }
      }
      guard let source = event.cgEvent?.getIntegerValueField(.eventSourceUnixProcessID),
        source != Int64(getpid()), event.type != .keyDown || event.keyCode != 53
      else { return }
      Task { @MainActor in self?.session.takeOver() }
    }
    Task(priority: .utility) { await InteractionModel.shared.warmUp() }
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
    NSWorkspace.shared.notificationCenter.addObserver(
      self, selector: #selector(cancelMicrophone), name: NSWorkspace.willSleepNotification,
      object: nil)
    NSWorkspace.shared.notificationCenter.addObserver(
      self, selector: #selector(cancelMicrophone),
      name: NSWorkspace.sessionDidResignActiveNotification, object: nil)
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
          precondition(panel.isVisible && panel.frame == NotchGeometry(screen: notchScreen).frame)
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
    _ = add(
      (session.compact ? "Show microphone    " : "Collapse notch    ") + shortcut, #selector(toggle)
    )
    let typeTitle = session.typing ? "Close input" : "Type a command…"
    _ = add(typeTitle + (typingKey == nil ? "" : "    ⌃⌥T"), #selector(typeCommand))
    let micTitle = session.listening ? "Stop listening" : "Start listening"
    _ = add(micTitle + (voiceKey == nil ? "" : "    ⌃⌥V"), #selector(microphone))
    if !session.answer.isEmpty {
      _ = add("Show last answer", #selector(showLast))
      _ = add("Read aloud", #selector(speakLast))
    }
    if session.cards.displayed > 0 { _ = add("Clear annotations", #selector(clearMarks)) }
    let keyMenu = NSMenu()
    for (title, _, _) in inputShortcuts {
      let row = keyMenu.addItem(
        withTitle: title, action: #selector(changeInputShortcut(_:)), keyEquivalent: "")
      row.target = self
      row.state = title == shortcut ? .on : .off
    }
    menu.addItem(withTitle: "Notch shortcut", action: nil, keyEquivalent: "").submenu = keyMenu
    if session.busy { _ = add("Cancel task", #selector(cancelActions)) }
    if session.active { _ = add("Stop everything    Esc Esc", #selector(stop)) }
    let recognition = NSMenu()
    for (index, label) in ["Whisper Turbo · English", "Apple Speech"].enumerated() {
      let row = recognition.addItem(
        withTitle: label, action: #selector(changeRecognizer(_:)), keyEquivalent: "")
      row.target = self
      row.tag = index
      row.state = (LocalWhisper.enabled == (index == 0)) ? .on : .off
      if index == 0 && !LocalWhisper.installed {
        row.title += " (not installed)"
        row.action = nil
      }
    }
    menu.addItem(withTitle: "Transcription", action: nil, keyEquivalent: "").submenu = recognition
    let replyMenu = NSMenu()
    for mode in SpeechMode.allCases {
      let row = replyMenu.addItem(
        withTitle: mode.rawValue, action: #selector(changeSpeech(_:)), keyEquivalent: "")
      row.target = self
      row.state = session.speechMode == mode ? .on : .off
    }
    menu.addItem(withTitle: "Spoken replies", action: nil, keyEquivalent: "").submenu = replyMenu
    let pace = NSMenu()
    for option in CursorSpeed.allCases {
      let row = pace.addItem(
        withTitle: option.rawValue, action: #selector(setPace(_:)), keyEquivalent: "")
      row.target = self
      row.state = CursorSpeed.current == option ? .on : .off
    }
    menu.addItem(withTitle: "Cursor speed", action: nil, keyEquivalent: "").submenu = pace
    _ = add("New conversation", #selector(clear))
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
  @objc func setPace(_ sender: NSMenuItem) {
    if let pace = CursorSpeed(rawValue: sender.title) {
      UserDefaults.standard.set(pace.rawValue, forKey: "cursorSpeed")
    }
  }
  @objc func changeRecognizer(_ sender: NSMenuItem) {
    guard (sender.tag == 1) == LocalWhisper.enabled else { return }
    if session.listening { session.endListening() }
    UserDefaults.standard.set(sender.tag == 1, forKey: "useAppleSpeech")
    session.voice.prepareWhisper()
    message.show(.answer, text: sender.title + " selected for the next voice session.")
  }
  @objc func changeSpeech(_ sender: NSMenuItem) {
    if let mode = SpeechMode(rawValue: sender.title) { session.speechMode = mode }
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
    session.mute()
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
    session.draft = ""
    session.lastWebsite = nil
    session.preferredBrowser = nil
    session.lastRequest = ""
    session.stop()
    session.history = []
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
      win.contentView = NSHostingView(
        rootView: Preferences(models: session.models, memory: session.memory))
      win.center()
      prefs = win
      NotificationCenter.default.addObserver(
        self, selector: #selector(prefsClosed), name: NSWindow.willCloseNotification, object: win)
    }
    NSApp.activate(ignoringOtherApps: true)
    prefs?.makeKeyAndOrderFront(nil)
  }
  @objc func prefsClosed() { NSApp.deactivate() }
  @objc func layout() {
    panel.mount(notchScreen)
  }
  func show() { panel.openVoice() }
  func hide() { panel.collapse() }
  @objc func toggle() {
    if session.expanded { hide() } else { show() }
  }
  @objc func stop() {
    session.stop()
    panel.collapse()
  }
  @objc func cancelActions() { session.cancelActions() }
  @objc func typeCommand() {
    if session.typing { hide() } else { panel.openInput() }
  }
  @objc func microphone() {
    if session.typing { session.switchToVoice() } else { session.toggleMicrophone() }
  }
  @objc func showLast() { message.show(session.failed ? .error : .answer, text: session.answer) }
  @objc func speakLast() { session.readReply() }
  @objc func clearMarks() {
    session.cards.clear()
    message.hide()
  }
  @objc func cancelMicrophone() {
    if session.listening { session.mute() }
    message.hide()
    session.cards.clear()
  }
  func handleHotKey(_ id: UInt32, down: Bool) {
    if !down {
      heldShortcuts.remove(id)
      return
    }
    guard heldShortcuts.insert(id).inserted else { return }
    switch id {
    case 1: toggle()
    case 2: typeCommand()
    case 3: microphone()
    default: break
    }
  }
  func handleEsc(_ event: NSEvent) {
    if session.typing {
      hide()
      return
    }
    if session.active {
      if event.timestamp - lastEsc < 1 { stop() }
      lastEsc = event.timestamp
    } else if !session.compact {
      session.screenSetup = false
      session.accessNeeded = false
      hide()
    } else {
      clearMarks()
    }
  }
  private func registerInput(_ title: String) -> Bool {
    guard let (_, code, flags) = inputShortcuts.first(where: { $0.0 == title }) else {
      return false
    }
    var newRef: EventHotKeyRef?
    let id = EventHotKeyID(signature: 0x534B_5944, id: 1)
    guard
      RegisterEventHotKey(UInt32(code), UInt32(flags), id, GetApplicationEventTarget(), 0, &newRef)
        == noErr
    else { return false }
    if let hotKey { UnregisterEventHotKey(hotKey) }
    hotKey = newRef
    shortcut = title
    return true
  }
  @objc func changeInputShortcut(_ item: NSMenuItem) {
    guard item.title != shortcut else { return }
    if registerInput(item.title) {
      UserDefaults.standard.set(shortcut, forKey: "inputShortcut")
    } else {
      session.answer =
        "That shortcut is already in use. Choose another notch shortcut in the menu."
      session.failed = true
    }
  }
  func setupKeys() {
    var events = [kEventHotKeyPressed, kEventHotKeyReleased].map {
      EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32($0))
    }
    InstallEventHandler(
      GetApplicationEventTarget(),
      { _, event, _ in
        guard let event else { return OSStatus(eventNotHandledErr) }
        var key = EventHotKeyID()
        guard
          GetEventParameter(
            event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), nil,
            MemoryLayout<EventHotKeyID>.size, nil, &key) == noErr, key.signature == 0x534B_5944
        else { return OSStatus(eventNotHandledErr) }
        let down = GetEventKind(event) == UInt32(kEventHotKeyPressed)
        let id = key.id
        DispatchQueue.main.async { (NSApp.delegate as? App)?.handleHotKey(id, down: down) }
        return noErr
      }, 2, &events, nil, nil)
    _ = RegisterEventHotKey(
      UInt32(kVK_ANSI_T), UInt32(controlKey | optionKey),
      EventHotKeyID(signature: 0x534B_5944, id: 2), GetApplicationEventTarget(), 0, &typingKey)
    _ = RegisterEventHotKey(
      UInt32(kVK_ANSI_V), UInt32(controlKey | optionKey),
      EventHotKeyID(signature: 0x534B_5944, id: 3), GetApplicationEventTarget(), 0, &voiceKey)
    let chosen = UserDefaults.standard.string(forKey: "inputShortcut") ?? ""
    if !registerInput(chosen) {
      for (title, _, _) in inputShortcuts where title != chosen {
        if registerInput(title) { break }
      }
    }
    UserDefaults.standard.set(voiceKey != nil, forKey: "voiceShortcutAvailable")
    UserDefaults.standard.set(typingKey != nil, forKey: "typingShortcutAvailable")
    NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] e in
      guard let self,
        self.session.active || !self.session.compact || self.message.visible
          || self.session.cards.displayed > 0
      else { return e }
      if self.session.typing, self.panel.isKeyWindow, e.keyCode == kVK_ANSI_D,
        e.modifierFlags.intersection(.deviceIndependentFlagsMask) == .command
      {
        if !e.isARepeat { self.microphone() }
        return nil
      }
      if e.keyCode == 53 {
        self.handleEsc(e)
        return nil
      }
      return e
    }
    NSEvent.addGlobalMonitorForEvents(matching: .keyDown) { [weak self] e in
      if e.keyCode == 53 {
        DispatchQueue.main.async {
          if let self,
            self.session.active || !self.session.compact || self.message.visible
              || self.session.cards.displayed > 0
          {
            self.handleEsc(e)
          }
        }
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
