import Carbon.HIToolbox
import SwiftUI

@MainActor final class App: NSObject, NSApplicationDelegate, NSMenuDelegate {
  let session = Session()
  private lazy var updates = Updates()
  private var whisperDownload: Task<Void, Never>?
  var panel: NotchPanel!
  let feedback = Feedback()
  var prefs: NSWindow?
  var historyWindow: NSWindow?
  private var inspector: NSPanel?
  var item: NSStatusItem!
  var hotKey: EventHotKeyRef?
  var typingKey: EventHotKeyRef?
  var voiceKey: EventHotKeyRef?
  private var heldShortcuts = Set<UInt32>()
  let message = DesktopMessage()
  let approval = FloatingApproval()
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
    session.usesFloatingReview = true
    session.reviewChanged = { [weak self] in
      guard let self else { return }
      self.approval.update(self.session)
    }
    session.present = { [weak self] kind, text in
      guard let self else { return }
      if kind == .error, let question = self.session.visualQuestionToShare {
        self.message.show(kind, text: text, action: ("Share Window & Answer", { [weak self] in
          self?.message.hide()
          self?.session.shareForQuestion(question)
        }))
      } else if kind == .error && self.session.browserNeedsLiveShare {
        self.message.show(kind, text: text, action: ("Share Window Live", { [weak self] in
          self?.message.hide()
          self?.session.share(live: true)
        }), quietRepeats: true)
      } else {
        self.message.show(kind, text: text)
      }
    }
    session.dismissMessage = { [weak self] in self?.message.hide() }
    session.showVoice = { [weak self] in
      guard let self else { return }
      self.show()
    }
    session.hide = { [weak self] in self?.hide() }
    feedback.attach(session)
    if args.contains("--use-swooplet"),
      let profile = session.models.all.first(where: { $0.provider == .swooplet }),
      Swooplet.installed
    {
      session.models.select(profile.id)
    }
    if session.models.current.provider == .swooplet && Swooplet.installed {
      Task { try? await Swooplet.shared.warm() }
    }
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
    updates.start { [weak self] available in
      self?.item.button?.image = NSImage(
        systemSymbolName: available ? "arrow.down.circle" : "cursorarrow.rays",
        accessibilityDescription: available ? "OpenSkydive update available" : "OpenSkydive")
    }
    setupKeys()
    session.voice.prepareWhisper()
    session.prepareReplyVoice()
    UserDefaults.standard.set(
      LocalWhisper.enabled ? "Whisper Turbo" : "Apple Speech", forKey: "installedTranscription")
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
    if args.contains("--share-displays") {
      DispatchQueue.main.asyncAfter(deadline: .now() + 0.9) { self.session.shareAllDisplays() }
    }
    if args.contains("--pick-display") {
      DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { self.session.shareEntireDisplay() }
    }
    if args.contains("--show-run-inspector") { toggleRunInspector() }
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
    rebuildMenu(menu)
  }

  func rebuildMenu(_ menu: NSMenu) {
    menu.removeAllItems()
    func add(
      _ label: String, _ action: Selector, in targetMenu: NSMenu,
      symbol: String? = nil, shortcut: String = "", modifiers: NSEvent.ModifierFlags = []
    ) -> NSMenuItem {
      let row = targetMenu.addItem(withTitle: label, action: action, keyEquivalent: shortcut)
      row.target = self
      row.keyEquivalentModifierMask = modifiers
      if let symbol { row.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil) }
      return row
    }
    func group(_ name: String, _ symbol: String, in parent: NSMenu) -> NSMenu {
      let submenu = NSMenu(title: name)
      let item = parent.addItem(withTitle: name, action: nil, keyEquivalent: "")
      item.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
      item.submenu = submenu
      return submenu
    }

    _ = add(
      session.listening ? "Stop listening" : "Start listening", #selector(microphone), in: menu,
      symbol: session.listening ? "stop.circle" : "mic",
      shortcut: voiceKey == nil ? "" : "v", modifiers: [.control, .option])
    _ = add(
      session.typing ? "Close input" : "Type a command…", #selector(typeCommand), in: menu,
      symbol: "keyboard", shortcut: typingKey == nil ? "" : "t", modifiers: [.control, .option])
    let notchKey = inputShortcuts.first { $0.0 == shortcut }
    _ = add(
      session.compact ? "Show microphone" : "Collapse notch", #selector(toggle), in: menu,
      symbol: "rectangle.topthird.inset.filled",
      shortcut: hotKey == nil ? "" : (notchKey?.1 == kVK_ANSI_S ? "s" : " "),
      modifiers: notchKey?.2 == controlKey ? [.control] : [.control, .option])
    if session.busy { _ = add("Cancel task", #selector(cancelActions), in: menu, symbol: "xmark.circle") }
    if session.active { _ = add("Stop everything", #selector(stop), in: menu, symbol: "stop.circle") }

    menu.addItem(.separator())
    let conversation = group("Conversation", "bubble.left.and.bubble.right", in: menu)
    _ = add("New conversation", #selector(clear), in: conversation)
    _ = add("Conversation History…", #selector(showHistory), in: conversation)
    if !session.answer.isEmpty {
      _ = add("Show last answer", #selector(showLast), in: conversation)
      _ = add("Read aloud", #selector(speakLast), in: conversation)
    }
    if session.cards.displayed > 0 {
      _ = add("Clear annotations", #selector(clearMarks), in: conversation)
    }

    let workspace = group("Workspace", "macwindow", in: menu)
    let pickedDisplay = session.liveDisplays.usesPicker
    _ = add(pickedDisplay ? "Stop Sharing Display" : "Share Entire Display Live…",
      #selector(toggleEntireDisplayShare), in: workspace, symbol: "display")
    let sharingDisplays = !pickedDisplay && (session.liveDisplayCount > 0 || session.wantsDisplayAccess
      || session.displayShareTask != nil)
    _ = add(sharingDisplays ? "Stop Sharing All Displays" : "Share All Displays Live…",
      #selector(toggleDisplayShare), in: workspace, symbol: "display.2")
    _ = add(session.liveWindowName == nil ? "Share Window Live…" : "Stop Sharing Window",
      #selector(toggleLiveShare), in: workspace)
    _ = add("Share Snapshot…", #selector(share), in: workspace)
    _ = add("Open connected Vivaldi window", #selector(webOpen), in: workspace)
    if session.web.connected { _ = add("Close connected window", #selector(webClose), in: workspace) }
    workspace.addItem(.separator())
    _ = add(inspector?.isVisible == true ? "Hide Run Inspector" : "Show Run Inspector",
      #selector(toggleRunInspector), in: workspace, symbol: "list.bullet.rectangle")
    let review = add("Review every step", #selector(toggleReview), in: workspace)
    review.state = session.strictReview ? .on : .off

    let models = group("Personal AI", "sparkles", in: menu)
    _ = add("Manage models and memory…", #selector(settings), in: models)
    models.addItem(.separator())
    for profile in session.models.all {
      let row = add(profile.title, #selector(selectProfile(_:)), in: models)
      row.representedObject = profile.id
      row.state = session.models.selected == profile.id ? .on : .off
    }

    let preferences = group("Preferences", "gearshape", in: menu)
    let keyMenu = group("Notch shortcut", "keyboard", in: preferences)
    for (title, _, _) in inputShortcuts {
      let row = add(title, #selector(changeInputShortcut(_:)), in: keyMenu)
      row.state = title == shortcut ? .on : .off
    }
    let recognition = group("Transcription", "waveform", in: preferences)
    for (index, label) in ["Whisper Turbo · English", "Apple Speech"].enumerated() {
      let row = add(label, #selector(changeRecognizer(_:)), in: recognition)
      row.tag = index
      row.state = LocalWhisper.enabled == (index == 0) ? .on : .off
      if index == 0 && !LocalWhisper.installed {
        row.title += " (not installed)"
        row.action = nil
      }
    }
    if whisperDownload != nil {
      _ = add("Cancel Whisper download", #selector(cancelWhisperDownload), in: recognition)
    } else if !LocalWhisper.installed && LocalWhisper.engineInstalled {
      _ = add("Download Whisper Turbo (574 MB)", #selector(downloadWhisper), in: recognition)
    }
    let replies = group("Spoken replies", "speaker.wave.2", in: preferences)
    for mode in SpeechMode.allCases {
      let row = add(mode.rawValue, #selector(changeSpeech(_:)), in: replies)
      row.state = session.speechMode == mode ? .on : .off
    }
    let replyVoices = group("Reply voice", "waveform", in: replies)
    let caramelInstalled = CaramelSpeech.installed
    let currentVoice = ReplyVoice.current
    for voice in ReplyVoice.allCases {
      let available = voice == .system || caramelInstalled
      let row = add(voice.rawValue, #selector(changeReplyVoice(_:)), in: replyVoices)
      row.state = currentVoice == voice ? .on : .off
      if !available {
        row.title += " (not installed)"
        row.action = nil
      }
    }
    if !caramelInstalled {
      _ = add("Set up Caramel‑2…", #selector(caramelHelp), in: replyVoices)
    } else {
      replyVoices.addItem(.separator())
      _ = add("Play voice sample", #selector(sampleReplyVoice), in: replyVoices)
      _ = add("Open Voice Studio…", #selector(openVoiceStudio), in: replyVoices)
    }
    let pace = group("Cursor speed", "cursorarrow", in: preferences)
    for option in CursorSpeed.allCases {
      let row = add(option.rawValue, #selector(setPace(_:)), in: pace)
      row.state = CursorSpeed.current == option ? .on : .off
    }
    let permissions = group("Permissions", "lock.shield", in: menu)
    let device = add("Device Control and Data Access…", #selector(access), in: permissions)
    device.state = AXIsProcessTrusted() ? .on : .off
    let screen = add("Screen Recording…", #selector(capture), in: permissions)
    screen.state = CGPreflightScreenCaptureAccess() ? .on : .off
    let read = add("Read active window text", #selector(toggleScreen), in: permissions)
    read.state = session.readWindowText ? .on : .off
    _ = add("Show in Finder", #selector(reveal), in: permissions)

    menu.addItem(.separator())
    let updateMenu = group(
      updates.pendingVersion == nil ? "Updates" : "Update available",
      "arrow.down.circle", in: menu)
    updateMenu.autoenablesItems = false
    let check = add("Check for Updates…", #selector(checkUpdates), in: updateMenu)
    check.isEnabled = updates.canCheck
    let automatic = add("Check automatically", #selector(toggleUpdateChecks), in: updateMenu)
    automatic.state = updates.automaticallyChecks ? .on : .off
    if updates.canInstallAutomatically {
      let install = add("Install automatically", #selector(toggleUpdateInstalls), in: updateMenu)
      install.state = updates.automaticallyInstalls ? .on : .off
      install.isEnabled = updates.automaticallyChecks
    }
    updateMenu.addItem(.separator())
    _ = add(
      updates.pendingVersion.map { "View \($0) on GitHub" } ?? "View release notes",
      #selector(openReleases), in: updateMenu)
    updateMenu.addItem(.sectionHeader(title: "Installed \(updates.currentVersion)"))
    _ = add("Quit OpenSkydive", #selector(quit), in: menu, symbol: "power", shortcut: "q", modifiers: .command)
  }

  @objc private func checkUpdates() { updates.checkNow() }
  @objc private func openReleases() { updates.openReleases() }
  @objc private func toggleUpdateChecks() { updates.automaticallyChecks.toggle() }
  @objc private func toggleUpdateInstalls() { updates.automaticallyInstalls.toggle() }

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
  @objc func downloadWhisper() {
    guard whisperDownload == nil, !LocalWhisper.installed, LocalWhisper.engineInstalled else { return }
    message.show(.answer, text: "Downloading Whisper Turbo for offline transcription.")
    whisperDownload = Task {
      defer { whisperDownload = nil }
      do {
        try await WhisperDownload.install(at: LocalWhisper.downloadedModel)
        UserDefaults.standard.set(false, forKey: "useAppleSpeech")
        session.voice.prepareWhisper()
        message.show(.answer, text: "Whisper Turbo is ready for the next voice session.")
      } catch {
        if !Task.isCancelled {
          message.show(.error, text: "Whisper couldn’t be downloaded or verified. Try again from Transcription.")
        }
      }
    }
  }
  @objc func cancelWhisperDownload() { whisperDownload?.cancel() }
  @objc func changeSpeech(_ sender: NSMenuItem) {
    if let mode = SpeechMode(rawValue: sender.title) { session.speechMode = mode }
  }
  @objc func changeReplyVoice(_ sender: NSMenuItem) {
    guard let voice = ReplyVoice(rawValue: sender.title) else { return }
    session.silence()
    UserDefaults.standard.set(voice.rawValue, forKey: "replyVoice")
    if voice == .system { session.caramel.unload() }
    session.prepareReplyVoice()
  }
  @objc func sampleReplyVoice() {
    session.silence()
    session.playReply("I’m right here. <p:200> What should we do next?")
  }
  @objc func caramelHelp() {
    NSWorkspace.shared.open(URL(string: "https://github.com/Open-Dev-Society/OpenSkydive#local-caramel-2-voice")!)
  }
  @objc func openVoiceStudio() {
    session.caramel.openStudio { [weak self] message in self?.message.show(.error, text: message) }
  }
  @objc func share() {
    show()
    session.share()
  }
  @objc func toggleLiveShare() {
    if session.liveWindowName != nil { session.picker.stopLive() }
    else { session.share(live: true) }
  }
  @objc func toggleDisplayShare() {
    if !session.liveDisplays.usesPicker && (session.liveDisplayCount > 0 || session.wantsDisplayAccess
      || session.displayShareTask != nil)
    {
      session.stopAllDisplays()
    } else {
      session.shareAllDisplays()
    }
  }
  @objc func toggleEntireDisplayShare() {
    if session.liveDisplays.usesPicker { session.stopAllDisplays() }
    else { session.shareEntireDisplay() }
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
    whisperDownload?.cancel()
    session.web.close()
    session.mute()
    session.stopSharing()
    session.caramel.unload()
    session.caramel.closeStudio()
    Swooplet.shared.stop()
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
    session.newConversation()
    show()
  }
  @objc func toggleRunInspector() {
    if let inspector {
      if inspector.isVisible { inspector.orderOut(nil) } else { inspector.orderFrontRegardless() }
      return
    }
    let panel = NSPanel(
      contentRect: NSRect(x: 0, y: 0, width: 374, height: 410),
      styleMask: [.titled, .closable, .resizable, .utilityWindow, .nonactivatingPanel],
      backing: .buffered, defer: false)
    panel.title = "OpenSkydive Run Inspector"
    panel.isReleasedWhenClosed = false
    panel.isFloatingPanel = true
    panel.hidesOnDeactivate = false
    panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
    panel.contentView = NSHostingView(rootView: RunInspectorView(run: session.inspection))
    if let screen = NSScreen.screens.first(where: { $0.frame.contains(NSEvent.mouseLocation) }) {
      panel.setFrameTopLeftPoint(NSPoint(
        x: screen.visibleFrame.maxX - panel.frame.width - 18, y: screen.visibleFrame.maxY - 56))
    }
    inspector = panel
    panel.orderFrontRegardless()
  }
  @objc func showHistory() {
    hide()
    if historyWindow == nil {
      let win = NSWindow(
        contentRect: NSRect(x: 0, y: 0, width: 760, height: 535),
        styleMask: [.titled, .closable, .resizable], backing: .buffered, defer: false)
      win.title = "OpenSkydive Conversations"
      win.isReleasedWhenClosed = false
      win.contentMinSize = NSSize(width: 570, height: 350)
      win.contentView = NSHostingView(rootView: ConversationHistoryView(
        memory: session.memory,
        resume: { [weak self] conversation in
          guard let self, self.session.resumeConversation(conversation) else { return false }
          self.historyWindow?.close()
          self.panel.openInput()
          return true
        },
        deleted: { [weak self] id in
          if let self, self.session.conversationID == id { self.session.newConversation() }
        }))
      win.center()
      historyWindow = win
    }
    NSApp.activate(ignoringOtherApps: true)
    historyWindow?.makeKeyAndOrderFront(nil)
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
    if session.liveDisplayCount > 0 {
      if session.liveDisplays.usesPicker {
        if !session.liveDisplays.layoutIsCurrent { session.stopAllDisplays() }
      } else {
        session.stopAllDisplays()
        session.shareAllDisplays()
      }
    }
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
    session.stopSharing()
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
