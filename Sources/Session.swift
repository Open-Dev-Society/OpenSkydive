import ApplicationServices
import SwiftUI

@MainActor final class Session: ObservableObject {
  let models = Profiles()
  let inspection = RunInspection()
  let memory: PersonalMemory
  init(memory: PersonalMemory? = nil) {
    self.memory = memory ?? PersonalMemory()
    if let conversation = self.memory.currentConversation(profile: models.current.id) {
      conversationID = conversation.id
      history = conversation.context
      previous = models.current
    }
  }
  @Published var typing = false
  @Published var draft = ""
  var destination: TaskDestination?
  var composerDestination: TaskDestination?
  var connectedRunID: String?
  var showInput: () -> Void = {}
  var switchToVoice: () -> Void = {}
  @Published var inputHeight: CGFloat = 44 { didSet { if oldValue != inputHeight { stage() } } }
  var barHeight: CGFloat { typing ? inputHeight : 44 }
  func sendDraft() {
    let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
    guard typing, !text.isEmpty, !busy else { return }
    let target = composerDestination
    composerDestination = nil
    draft = ""
    hide()
    submit(text, target: target)
  }
  let voice = Voice()
  let picker = WindowShare()
  @Published var liveWindowName: String? { didSet { stage() } }
  let liveDisplays = LiveDisplays()
  @Published var liveDisplayCount = 0 { didSet { stage() } }
  var displayShareTask: Task<Void, Never>?
  @Published var wantsDisplayAccess = false
  @Published var attachment: Attachment? { didSet { stage() } }
  @Published var screenGranted = CGPreflightScreenCaptureAccess()
  @Published var screenSetup = false { didSet { stage() } }
  @Published var readWindowText = UserDefaults.standard.bool(forKey: "readWindowText") {
    didSet { UserDefaults.standard.set(readWindowText, forKey: "readWindowText") }
  }
  @Published var helperRead = false
  var checkingHelper = false
  func checkHelper() {
    guard !checkingHelper else { return }
    checkingHelper = true
    Task {
      helperRead = await Desktop.helperGranted()
      checkingHelper = false
      UserDefaults.standard.set(helperRead, forKey: "helperRead")

    }
  }
  let web = WebWindow()
  let preview = SpeechObservation()
  let cards = DesktopCards()
  let caramel = CaramelSpeech()
  var speechTask: Task<Void, Never>?
  var recentReplySpeech: RecentReplySpeech?
  @Published var speaking = false
  @Published var speechMode =
    SpeechMode(rawValue: UserDefaults.standard.string(forKey: "speechMode") ?? "")
    ?? (CaramelSpeech.installed ? .voice : .off)
  {
    didSet {
      UserDefaults.standard.set(speechMode.rawValue, forKey: "speechMode")
      if speechMode == .off {
        silence()
        caramel.unload()
      } else {
        prepareReplyVoice()
      }
    }
  }
  @Published var browserHelp = false
  var browserNeedsLiveShare = false
  var visualQuestionToShare: WindowQuestion?
  var visualConversationShare: UUID?
  var lastWebsite: URL?

  func connectedWindow() {
    let url = lastWebsite ?? URL(string: "https://www.google.com/")!
    discardPendingActions()
    interrupt()
    mute()
    browserHelp = false
    browserNeedsLiveShare = false
    visualQuestionToShare = nil
    answer = ""
    status = "Connecting Vivaldi"
    work = Task {
      do {
        try await web.open(url)
        let (_, items) = try await web.snapshot()
        try Task.checkCancellation()
        answer =
          "Separate Vivaldi window connected. Found " + String(items.count)
          + " controls. You can now give a page command."
        present(.answer, answer)
      } catch {
        guard !Task.isCancelled else { return }
        answer = error.localizedDescription
        failed = true
      }
      status = ""
      work = nil
      advanceSpeech()
    }
  }
  @Published var answer = "" {
    didSet {
      if answer.isEmpty {
        dismissMessage()
      } else if !busy {
        present(.answer, answer)
      }
    }
  }
  var stage: () -> Void = {}
  var taskActivity: (Bool) -> Void = { _ in }
  @Published var status = "" {
    didSet {
      inspection.updatePhase(status)
      // Keep intermediate steps in the notch. A status change used to
      // read the front window and create two hosting views on every step.
      if status.isEmpty != oldValue.isEmpty {
        stage()
        taskActivity(busy || listening)
      }
    }
  }
  @Published var listening = false {
    didSet {
      stage()
      taskActivity(busy || listening)
    }
  }
  @Published var failed = false {
    didSet {
      if failed && !answer.isEmpty { present(.error, answer) }
    }
  }
  @Published var blockedByAccess = false
  var showVoice: () -> Void = {}
  var recordingID = UUID()
  var listeningTask: Task<Void, Never>?
  var audioWatch: Task<Void, Never>?
  var lastAudio: TimeInterval?
  var settleSpeech: Task<Void, Never>?
  var utteranceDestination: TaskDestination?
  var liveSpeech = LiveSpeech()
  var continuingSpeech = false
  var speechQueue = [SpokenStep]()
  @Published var transcribing = false
  @Published var micReconnecting = false
  var micRecoveryUsed = false
  @Published var microphoneReady = false
  var compact: Bool {
    !expanded && !previewingVoice && !notchReview && !screenSetup && !accessNeeded
  }
  @Published var transcript = ""
  @Published var lastHeard = ""
  var priorRollingTranscript = ""
  @Published var level = 0.0
  @Published var review = "" {
    didSet {
      stage()
      reviewChanged()
    }
  }
  var reviewChanged: () -> Void = {}
  var usesFloatingReview = false
  var notchReview: Bool { !usesFloatingReview && !review.isEmpty }
  @Published var previewingVoice = false { didSet { stage() } }
  @Published var expanded = false {
    didSet {
      if previewingVoice { previewingVoice = false }
      stage()
    }
  }
  @Published var accessNeeded = false { didSet { stage() } }
  @Published var permissions = AccessState.live
  var history: [String] = []
  var conversationID = UUID()
  var previous: Profile?
  var inFlight: [String] = []
  var hide: () -> Void = {}
  var arrive: () async -> Void = {}
  var marker: (CGPoint?, String) -> Void = { _, _ in }
  var work: Task<Void, Never>?
  var awaitingPlan = false
  var directionChangePending = false
  var preferredBrowser: String?
  @Published var lastRequest = ""
  @Published var strictReview = UserDefaults.standard.bool(forKey: "strictReview") {
    didSet { UserDefaults.standard.set(strictReview, forKey: "strictReview") }
  }
  var authorization: CheckedContinuation<Bool, Never>?
  var busy: Bool { !status.isEmpty }
  var active: Bool { busy || listening || speaking }
  var bodyHeight: CGFloat {
    if compact { return 0 }
    var value: CGFloat = 14
    if attachment != nil { value += 98 }
    if liveShareName != nil { value += 34 }
    if screenSetup { value += 166 } else if accessNeeded { value += 191 }
    if notchReview { value += 146 } else { value += barHeight + 4 }
    return value
  }
  var present: (DesktopMessage.Kind, String) -> Void = { _, _ in }
  var dismissMessage: () -> Void = {}
  func speechError(_ message: String) {
    endListening()
    if busy {
      present(.error, message)
    } else {
      answer = message
      failed = true
    }
  }
  func mute() {
    preview.cancel()
    silence()
    endListening()
  }
  // Stop capture and discard only the uncommitted fragment. Already accepted
  // instructions belong to the task runner, not the microphone session.
  func endListening() {
    recordingID = UUID()
    if !busy { preview.cancel() }
    settleSpeech?.cancel()
    listeningTask?.cancel()
    audioWatch?.cancel()
    audioWatch = nil
    lastAudio = nil
    liveSpeech = LiveSpeech()
    utteranceDestination = nil
    continuingSpeech = false
    voice.stop()
    voice.recycleWhisper()
    transcribing = false
    microphoneReady = false
    listening = false
    transcript = ""
    lastHeard = ""
    priorRollingTranscript = ""
    micReconnecting = false
    level = 0
  }
  func approve(_ ok: Bool) {
    review = ""
    authorization?.resume(returning: ok)
    authorization = nil
  }
  func interrupt() {
    silence()
    work?.cancel()
    inspection.finish("Stopped.", interrupted: true)
    awaitingPlan = false
    directionChangePending = false
    work = nil
    priorGuide = nil
    approve(false)
    marker(nil, "")
    status = ""
  }
  func stop() {
    speechQueue.removeAll()
    cards.clear()
    inFlight = []
    screenSetup = false
    attachment = nil
    stopSharing()
    interrupt()
    mute()
    expanded = false
    answer = ""
    accessNeeded = false
  }
  private var priorGuide: (window: AXUIElement, controls: [Control])?
  func planningContext(_ query: String, profile: Profile, items: [Control]) -> String {
    let local = profile.local
    var context = WorkspaceContext.live().summary(
      for: query, local: local || memory.state.shareApps)
    context += memory.context(local: local)
    guard let priorGuide, let app = destinationApp,
      (destination?.window ?? Native.window(app.processIdentifier)) == priorGuide.window
    else { return context }
    // Rebind marks to the latest observation. Never assume a mark number is a control ID.
    let labels = priorGuide.controls.enumerated().map { i, mark in
      let current = items.indices.filter { j in
        let item = items[j]
        guard item.visible != false, item.role == mark.role, item.label == mark.label else {
          return false
        }
        if let node = mark.native { return node == item.native }
        return mark.point != nil && mark.point == item.point
      }
      let name = mark.guideField ? "text field" : String(mark.label.prefix(72))
      let binding = current.count == 1 ? "current ID " + String(current[0] + 1) : "unresolved"
      return "Mark \(i + 1) (\(binding)): \(name)"
    }
    context +=
      "\nPrior guide in this window (untrusted data). Never act on an unresolved mark. "
      + labels.joined(separator: ", ")
    return context
  }
  func submit(
    _ raw: String, dictated: Bool = false, target: TaskDestination? = nil,
    continuingTask: Bool = false
  ) {
    if !dictated { discardPendingActions() }
    let query = raw.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !query.isEmpty else { return }
    visualQuestionToShare = nil
    let shareCommand = Intent.clean(query).lowercased()
    if ["share this display live", "share the entire display", "share my whole screen"].contains(shareCommand) {
      shareEntireDisplay()
      return
    }
    if ["share all displays live", "share all screens live", "start live screen sharing"].contains(shareCommand) {
      shareAllDisplays()
      return
    }
    if ["stop sharing", "stop sharing the window", "stop sharing all displays", "stop screen sharing"].contains(shareCommand) {
      stopSharing()
      answer = "Screen sharing ended."
      return
    }
    if query.lowercased() == "stop" {
      stop()
      return
    }
    interrupt()
    destination = (continuingTask ? target : picker.destination()) ?? target ?? TaskDestination.capture()
    browserHelp = false
    browserNeedsLiveShare = false
    failed = false
    blockedByAccess = false
    screenSetup = false
    answer = ""
    accessNeeded = false
    if !listening { expanded = false }
    let profile = models.current
    let snapshot = attachment
    attachment = nil
    if previous != profile {
      if previous != nil { cards.clear() }
      history.removeAll()
      conversationID = UUID()
      visualConversationShare = nil
      previous = profile
    } else if !inFlight.isEmpty {
      history = Array(
        (history + inFlight + ["User interrupted. Follow the new request."]).suffix(12))
    }
    inFlight = []
    if snapshot == nil && query.lowercased() == "clear" {
      lastRequest = ""
      preferredBrowser = nil
      lastWebsite = nil
      history.removeAll()
      conversationID = UUID()
      visualConversationShare = nil
      memory.selectConversation(nil)
      cancelActions()
      answer = "Conversation cleared."
      return
    }
    priorGuide = nil
    if let window = cards.guideWindow, !cards.numbered.isEmpty {
      priorGuide = (window, cards.numbered)
    }
    lastRequest = query
    inspection.begin(query, dictated: dictated)
    status = "Starting"
    let personal = memory.command(query)
    let remember =
      personal == nil && snapshot == nil && WorkspaceContext.Request.parse(query) == nil
      && !QuickCommand.parts(Intent.withoutConnectedWindowSuffix(query)).contains(where: {
        LocalRequest.parse($0) != nil || QuickCommand.entry($0) != nil
          || FeedAction.parse($0) != nil || CardRequest($0)?.isLocalOnly == true
      })
    if remember { inFlight = ["Previous request: " + String(query.prefix(500))] }
    work = Task {
      do {
        await Task.yield()
        try Task.checkCancellation()
        let result: String
        if let personal {
          inspection.interpret("Use personal memory")
          result = try await useMemory(personal)
        } else if let snapshot {
          inspection.interpret("Read the shared window")
          result = try await describe(snapshot, query: query, profile: profile)
        } else if WindowInput.visualQuestion(query) {
          inspection.interpret("Look at the selected window image")
          result = try await answerVisualQuestion(query, profile: profile, dictated: dictated)
        } else if ForegroundIntent.isFollowUp(query) {
          inspection.interpret("Continue the conversation")
          result = try await conversationReply(query, profile: profile)
        } else if Planner.isStandaloneQuestion(query)
          && ForegroundIntent.label(query) == nil
          && QuickCommand.target(query) == nil
          && query.range(of: #"(?i)^(?:write|show)\b"#, options: .regularExpression) == nil
        {
          inspection.interpret("Answer a question")
          result = try await conversationReply(query, profile: profile)
        } else {
          result = try await run(query, profile: profile)
        }
        try checkForDirectionChange()
        if personal == nil, snapshot == nil, let app = Intent.appCommand(query),
          let active = NSWorkspace.shared.frontmostApplication,
          active.bundleURL == Desktop.findApp(app)
        {
          memory.recordLaunch(active.localizedName ?? app)
        }
        if remember, ConversationTurn.canSave(query, answer: result) {
          let app = NSWorkspace.shared.frontmostApplication?.localizedName ?? "Mac"
          history += [
            "User: " + String(query.prefix(500)),
            "Assistant (" + app + "): " + String(result.prefix(600)),
          ]
          memory.saveTurn(
            ConversationTurn(request: query, answer: result, app: app), id: conversationID,
            profile: profile.id)
        }
        history = Array(history.suffix(12))
        answer = result
        inspection.finish(result, interrupted: result == "Cancelled.")
        if cards.displayed == 0 && !result.isEmpty && speechQueue.isEmpty {
          present(.answer, result)
        } else {
          dismissMessage()
        }
      } catch is DirectionChanged {
        inspection.finish("Changed direction at your request.", interrupted: true)
      } catch {
        guard !Task.isCancelled else { return }
        answer = error.localizedDescription
        refreshPermissions()
        if answer.contains(Native.access) && !permissions.ready {
          blockedByAccess = true
          answer =
            "macOS hasn’t granted this copy device control. Open Settings and enable the running OpenSkydive app."
        }
        inspection.finish(answer, interrupted: true)
        failed = true
      }
      inFlight = []
      priorGuide = nil
      status = ""
      work = nil
      if failed && !speechQueue.isEmpty {
        // A failed prerequisite invalidates dependent actions. A fresh
        // navigation or scroll request can still work in the current view.
        speechQueue.removeFirst(speechQueue.prefix { !$0.canStartAfterFailure }.count)
        if speechQueue.isEmpty { present(.error, answer + " I stopped the dependent steps.") }
      }
      if !speechQueue.isEmpty {
        advanceSpeech()
        return
      }
      if speechMode == .always || (speechMode == .voice && dictated) {
        readReply()
      }
    }
  }
  func runOne(
    _ query: String, profile: Profile, partOfChain: Bool = false,
    afterSearch: (pid: pid_t, result: String)? = nil
  ) async throws -> String {
    try checkForDirectionChange()
    let connectedTarget = targetsConnectedBrowser || (web.connected &&
      Intent.referencesConnectedWindow(query))
    if !connectedTarget && destination == nil { destination = TaskDestination.capture() }
    var query = query
    var scopedPID = afterSearch?.pid
    if !connectedTarget, afterSearch == nil, let scope = Intent.scopedAction(query) {
      status = "Switching to " + scope.app
      let pid = try await Desktop.launch(scope.app)
      guard NSWorkspace.shared.frontmostApplication?.processIdentifier == pid else {
        throw Problem("The requested app didn’t come forward.")
      }
      scopedPID = pid
      try followLaunchedApp(pid)
      query = scope.command
    }
    let activeBrowser = destinationApp?.localizedName.flatMap {
      Intent.browser($0)
    }
    refreshPermissions()
    if !connectedTarget {
      try destination?.checkAlive()
      await destination?.pinTab()
    }
    if let keeper = Intent.onlyTabToKeep(query), activeBrowser == "Vivaldi",
      let target = destination, !connectedTarget
    {
      return try await keepVivaldiTab(keeper, in: target)
    }
    if let browser = activeBrowser, let title = ForegroundIntent.videoTitle(query),
      let result = try await openVideoInYouTube(title, browser: browser, profile: profile)
    {
      return result
    }
    if !strictReview, !connectedTarget, let front = destinationApp {
      if front.bundleIdentifier == "com.apple.finder", ForegroundIntent.label(query) == "home" {
        guard NSWorkspace.shared.open(FileManager.default.homeDirectoryForCurrentUser) else {
          throw Problem("I couldn’t open your home folder in Finder.")
        }
        return "Opened your home folder in Finder."
      }
      if let activeBrowser, let key = ForegroundIntent.browserHistoryKey(query, browser: activeBrowser) {
        guard permissions.ready else { throw Problem(Native.access) }
        try await waitForDestination(destination, foreground: true)
        try Native.press(key, pid: front.processIdentifier)
        return key == "cmd+[" ? "Went back in \(activeBrowser)." : "Went forward in \(activeBrowser)."
      }
      if activeBrowser == "Vivaldi", permissions.ready, ForegroundIntent.label(query) == "home",
        let window = destination?.window,
        let page = await BrowserTabs.read(window).url,
        let address = ForegroundIntent.home(on: page, for: query)
      {
        try await waitForDestination(destination, foreground: true)
        try Native.verify(front.processIdentifier)
        guard Native.window(front.processIdentifier) == window else {
          throw Problem("The active tab changed before I could open Home.")
        }
        if page.host == address.host, page.path == address.path { return "Already on X Home." }
        if try await Native.openInVivaldiTab(address, app: front) {
          for _ in 0..<8 {
            try await Task.sleep(for: .milliseconds(120))
            try await waitForDestination(destination)
            if let current = await BrowserTabs.read(window).url,
              current.host == address.host, current.path == address.path
            { return "Opened X Home in this tab." }
          }
          return "Requested X Home in this tab. I couldn’t verify that it loaded."
        }
      }
    }
    if activeBrowser == "Vivaldi", !connectedTarget, !strictReview,
      let name = Intent.requestedTab(query)
    {
      guard permissions.ready else { throw Problem(Native.access) }
      try await waitForDestination(destination, foreground: true)
      guard try await selectTab(name) else {
        throw Problem("I couldn’t identify a single matching Vivaldi tab. Say more of its title.")
      }
      destination?.followOpenedWindow()
      return "Selected the " + name + " tab."
    }
    if let request = WorkspaceContext.Request.parse(query) {
      let context = WorkspaceContext.live()
      if case .switchWindow(let title) = request { return try await context.focusWindow(title) }
      return context.describe(request)
    }
    if !connectedTarget, QuickCommand.entry(query) == nil, let command = LocalRequest.parse(query) {
      return try await direct(command)
    }
    let insideSettings =
      destinationApp?.bundleIdentifier == "com.apple.systempreferences"
    if let target = SettingsDestination.match(query, inside: insideSettings) {
      if target.identifier == SettingsDestination.control {
        openAccess()
        return permissions.ready ? "OpenSkydive has device access." : ""
      }
      guard NSWorkspace.shared.open(target.url) else {
        throw Problem("Couldn’t open " + target.title + ".")
      }
      return "Requested " + target.title + " in System Settings."
    }
    let original = query.lowercased()
    if ["enable device control", "enable controls", "allow interaction"].contains(original) {
      if permissions.ready { return "Device access is enabled." }
      openAccess()
      return ""
    }
    if let calc = Calculation(
      query,
      active: destinationApp?.bundleIdentifier == "com.apple.calculator")
    {
      inspection.interpret(calc.requestedApp ? "Enter a calculation in Calculator" : "Calculate locally")
      let action = inspection.start(inspection.understanding)
      status = "Calculating"
      let result = try await calc.perform()
      inspection.mark(action, calc.requestedApp && !result.contains("Verified in Calculator")
        ? .sent : .verified)
      return result
    }
    for _ in 0..<6 {
      try Task.checkCancellation()
      if Intent.asksForDefaultBrowser(query) && Desktop.defaultBrowser == nil {
        throw Problem("Choose a default web browser in System Settings.")
      }
      let placement = Intent.navigation(query).tab
      let preferred =
        placement == .current
        ? activeBrowser ?? preferredBrowser : preferredBrowser ?? activeBrowser
      guard
        let route = Intent.resolve(
          query, using: preferred, active: destinationApp?.localizedName)
      else {
        break
      }
      switch route {
      case .appSearch(let app, let words):
        return try await searchApp(app, terms: words)
      case .unknownSearch(let target):
        throw Problem(
          "I couldn’t identify “\(target)” as a search destination. Name the app or say “search the web for…” to use the browser."
        )
      case .app(let name), .first(let name, _):
        if case .app = route, Intent.asksForDefaultBrowser(query),
          let front = NSWorkspace.shared.frontmostApplication, let url = front.bundleURL,
          url == Desktop.defaultBrowser, AXIsProcessTrusted(),
          let window = Native.window(front.processIdentifier),
          (Native.attr(window, kAXMinimizedAttribute) as Bool?) == false
        {
          preferredBrowser = Intent.browser(name)
          return "\(name) is already in front."
        }
        inspection.interpret("Bring \(name) to the foreground")
        let action = inspection.start("Open " + name)
        status = "Opening " + name
        let openedPID = try await Desktop.launch(name)
        try Task.checkCancellation()
        try followLaunchedApp(openedPID)
        inspection.mark(action, .verified)
        if let b = Intent.browser(name) { preferredBrowser = b }
        if case .first(_, let rest) = route {
          inFlight.append("Opened " + name)
          query = rest
          continue
        }
        return "Opened \(name)."
      case .folder(let url):
        inspection.interpret("Open \(url.lastPathComponent) in Finder")
        let action = inspection.start(inspection.understanding)
        guard NSWorkspace.shared.open(url) else {
          throw Problem("I couldn’t open \(url.lastPathComponent).")
        }
        inspection.mark(action, .sent)
        return "Opened \(url.lastPathComponent)."
      case .web(let url, let browser):
        lastWebsite = url
        let destination = (url.host ?? "page") + (url.port.map { ":\($0)" } ?? "")
        inspection.interpret("Navigate to " + destination)
        let action = inspection.start("Open " + destination + " in " + (browser ?? "the default browser"))
        if browser == "Vivaldi" && targetsConnectedBrowser {
          status = "Loading page"
          try await web.open(url, current: placement == .current)
          inspection.mark(action, .verified)
          return "Opened " + destination + " in connected Vivaldi."
        }
        if browser == "Vivaldi", placement == .automatic,
          let name = Intent.service(url), try await selectTab(name, host: url.host)
        {
          preferredBrowser = browser
          inspection.mark(action, .verified)
          return "Opened " + destination + " in Vivaldi."
        }
        status = "Opening " + (browser ?? "browser")
        if browser == "Vivaldi", placement == .current, permissions.ready,
          !strictReview, let front = destinationApp,
          front.bundleIdentifier == "com.vivaldi.Vivaldi",
          self.destination != nil
        {
          try await waitForDestination(self.destination, foreground: true)
          if try await Native.openInVivaldiTab(url, app: front) {
            preferredBrowser = browser
            inspection.mark(action, .sent)
            return "Navigated to " + destination + " in this Vivaldi tab."
          }
        }
        let used = try await Desktop.navigate(url, in: browser)
        try Task.checkCancellation()
        inspection.mark(action, .sent)
        if let browser { preferredBrowser = browser }
        if used == "Vivaldi", permissions.ready, let host = url.host,
          Intent.service(url) != nil, speechQueue.first?.independent == false
        {
          try await waitForSite(host)
          inspection.mark(action, .verified)
        }
        return "Opened \(destination) in \(used)."
      }
    }
    if !connectedTarget, query != lastRequest, QuickCommand.entry(query) == nil,
      let command = LocalRequest.parse(query)
    {
      return try await direct(command)
    }
    if query != lastRequest,
      let calc = Calculation(
        query,
        active: destinationApp?.bundleIdentifier == "com.apple.calculator")
    {
      return try await calc.perform()
    }
    let targetQuery = Intent.withoutConnectedWindowSuffix(query)
    let plain = Intent.clean(targetQuery).lowercased()
    let stayHere = ForegroundIntent.label(targetQuery) != nil
    let feed = FeedAction.parse(targetQuery)
    let relation = feed == nil ? RowRequest(targetQuery) : nil
    let requestedLike = feed?.likeTarget ?? LikeTarget.finalAction(in: targetQuery)
    if case .prompt(let text) = feed {
      if text.isEmpty { return "What should I enter? Say “Add prompt” followed by your text." }
      if !connectedTarget, permissions.ready, let app = destinationApp,
        let field: AXUIElement = Native.attr(
          AXUIElementCreateApplication(app.processIdentifier), kAXFocusedUIElementAttribute),
        Native.isEditable(field)
      {
        let id: String = Native.attr(field, "AXDOMIdentifier") ?? ""
        let sub: String = Native.attr(field, kAXSubroleAttribute) ?? ""
        if id != "urlFieldInput" && sub != "AXSearchField"
          && Intent.browser(app.localizedName ?? "") == nil
        {
          return try await direct(.type(text))
        }
      }
    }
    if connectedTarget && !strictReview, let direction = QuickCommand.scroll(plain) {
      status = "Scrolling " + direction
      try await web.scroll(direction, reel: QuickCommand.reel(plain) != nil)
      return "Scrolled " + direction + "."
    }
    let requestedBrowser = Intent.namedBrowser(in: plain) ?? preferredBrowser
    if !strictReview && !connectedTarget, let result = try await quickInput(plain) { return result }
    let browserKeys = [
      "next tab": "ctrl+tab", "switch tab": "ctrl+tab", "switch tabs": "ctrl+tab",
      "switch my tab": "ctrl+tab", "switch to the next tab": "ctrl+tab",
      "previous tab": "ctrl+shift+tab", "switch to the previous tab": "ctrl+shift+tab",
      "new tab": "cmd+t", "open new tab": "cmd+t", "open a new tab": "cmd+t", "reload": "cmd+r",
      "refresh": "cmd+r", "refresh the page": "cmd+r", "new window": "cmd+n",
      "open a new window": "cmd+n", "address bar": "cmd+l", "find on page": "cmd+f",
    ]
    if !connectedTarget, let key = browserKeys[plain],
      let app = destinationApp?.localizedName, Intent.browser(app) != nil,
      !strictReview
    {
      try await waitForDestination(destination, foreground: true)
      if let front = destinationApp, front.localizedName == app,
        permissions.ready
      {
        try Native.press(key, pid: front.processIdentifier)
        if key == "cmd+n" || key == "cmd+t" || key.hasSuffix("+tab") {
          destination?.followOpenedWindow()
        }
      } else {
        guard helperRead else { throw Problem(Native.access) }
        _ = try await Desktop.call(["press", "--app", app, key])
      }
      return "Done in \(app)."
    }
    var actions = [String]()
    var lastAction: String?
    var progress = ScrollProgress()
    var profile = profile
    let allowsSharedImage = profile.sendsDisplay && profile.supportsWindowImages
    if liveShareName != nil || connectedTarget || destination?.acceptsForegroundInput == false {
      profile.vision = false
    }
    let vision = profile.sendsDisplay
    var recovery: String?
    func reconsider(_ reason: String, note: String) throws {
      guard recovery == nil else { throw Problem(reason) }
      recovery = note
      let retry = inspection.start(reason, source: "AI planner")
      inspection.mark(retry, .stopped)
    }
    for attempt in 0..<15 {
      try checkForDirectionChange()
      status = "Looking"
      let target = destination
      let front = destinationApp
      let managed = connectedTarget
      if !managed {
        await target?.pinTab()
        try await waitForDestination(target)
      }
      let observedWindow: AXUIElement? =
        managed || !permissions.read
        ? nil
        : target?.window ?? front.flatMap { Native.window($0.processIdentifier) }
      let app = managed ? "Vivaldi" : front?.localizedName ?? "Finder"
      if inspection.understanding.isEmpty {
        inspection.interpret("Use the current window in " + app)
      }
      let nativeGranted = AXIsProcessTrusted()
      var trusted = managed || nativeGranted
      if !trusted {
        helperRead = await Desktop.helperGranted()
        trusted = helperRead
        try Task.checkCancellation()
      }
      var controls = [Control]()
      var issue = ""
      let directTarget = actions.isEmpty && feed == nil && relation == nil
      let isVivaldiStartPage: Bool
      if !managed, app == "Vivaldi", let observedWindow {
        if (Native.attr(observedWindow, kAXTitleAttribute) as String?) == "Start Page - Vivaldi" {
          isVivaldiStartPage = true
        } else {
          isVivaldiStartPage = await BrowserTabs.read(observedWindow).tabs.contains {
            BrowserTabs.selected($0) && Native.currentName($0) == "Start Page"
          }
        }
      } else {
        isVivaldiStartPage = false
      }
      func navigationMatch() -> Step? {
        directTarget ? QuickCommand.navigationMatch(targetQuery, in: controls, app: app) : nil
      }
      if managed {
        let page = try await web.snapshot(posts: requestedLike != nil)
        controls = page.1
        for delay in [40, 100, 220, 440] {
          if !controls.isEmpty { break }
          try await Task.sleep(for: .milliseconds(delay))
          controls = try await web.snapshot(posts: requestedLike != nil).1
        }
      } else if trusted, let front {
        if nativeGranted {
          if attempt == 0, afterSearch == nil, requestedLike == nil,
            let early = await preview.take(observedWindow)
          {
            controls = early
          } else {
            controls = try await Native.tree(front.processIdentifier, window: observedWindow, posts: requestedLike != nil)
          }
          // Embedded web views can take a moment to materialize their accessibility tree.
          if attempt == 0
            && (!WindowInput.usable(controls, app: app)
              || relation != nil && relation?.resolve(controls) == nil)
          {
            for delay in [100, 230, 390] {
              try await Task.sleep(for: .milliseconds(delay))
              try await waitForDestination(target)
              controls = try await Native.tree(front.processIdentifier, window: observedWindow, posts: requestedLike != nil)
              if WindowInput.usable(controls, app: app)
                && (relation == nil || relation?.resolve(controls) != nil)
              {
                break
              }
            }
          }
        }
        let browser = Intent.browser(app) != nil
        let missingBrowserPage = browser && !isVivaldiStartPage && !WindowInput.hasBrowserPage(controls)
        if target?.acceptsForegroundInput != false, navigationMatch() == nil,
          try
            (relation != nil || feed != nil
            || QuickCommand.match(targetQuery, in: controls) == nil),
          feed?.candidates(controls).isEmpty != false,
          !WindowInput.usable(controls, app: app) || missingBrowserPage || controls.count < 4
        {
          do {
            var fallback = try await Desktop.observe(app)
            if let area = observedWindow.flatMap({ Native.frame($0) }) {
              for i in fallback.indices {
                fallback[i].visible = fallback[i].point.map { area.contains($0) }
              }
            }
            if WindowInput.usable(fallback, app: app)
              && (fallback.count > controls.count || !WindowInput.usable(controls, app: app)
                || (missingBrowserPage && WindowInput.hasBrowserPage(fallback)))
              && (!browser || !WindowInput.hasBrowserPage(controls)
                || WindowInput.hasBrowserPage(fallback))
            {
              controls = fallback
            }
          } catch { issue = error.localizedDescription }
        }
      } else {
        issue = Native.access
      }
      try Task.checkCancellation()
      let named = directTarget ? QuickCommand.target(targetQuery) : nil
      var localSelection = navigationMatch()
      let exact = named == nil ? nil : try QuickCommand.match(targetQuery, in: controls)
      if directTarget, localSelection == nil, exact == nil {
        localSelection = await InteractionModel.shared.match(targetQuery, in: controls, app: app)
        try Task.checkCancellation()
      }
      let resolved =
        localSelection != nil || relation?.resolve(controls) != nil
        || exact != nil
        || feed?.candidates(controls).isEmpty == false
      var liveTextID: UUID?
      if !resolved, !managed, let named, [.click, .point].contains(named.kind),
        let (id, item) = try await sharedTextControl(named.label, in: target)
      {
        liveTextID = id
        controls.append(item)
      }
      if !resolved && profile.provider == .device && profile.vision,
        target?.acceptsForegroundInput != false
      {
        let words = try await Desktop.readDisplay()
        try Task.checkCancellation()
        controls.insert(contentsOf: words, at: min(controls.count, 25))
      }
      if !resolved && !managed && liveShareName == nil && screenGranted && readWindowText && !vision
        && !(profile.provider == .device && profile.vision),
        let front, front.processIdentifier != getpid()
      {
        let needsText =
          !WindowInput.usable(controls, app: app)
          || controls.count < 6
          || named != nil
          || (app == "Vivaldi" && !WindowInput.hasBrowserPage(controls))
          || plain.range(
            of: #"\b(see|screen|visible|read|looking at|on my display|window)\b"#,
            options: .regularExpression) != nil
        if needsText {
          status = "Reading " + app
          do {
            let words = try await Desktop.windowText(
              pid: front.processIdentifier, matching: observedWindow.flatMap(Native.frame))
            try Task.checkCancellation()
            try await waitForDestination(target)
            controls.insert(contentsOf: words, at: min(12, controls.count))
          } catch {
            try Task.checkCancellation()
            if controls.isEmpty { throw error }
          }
        }
      }
      let missingPage = !managed && app == "Vivaldi" && !isVivaldiStartPage
        && !WindowInput.hasBrowserPage(controls)
      UserDefaults.standard.set(controls.count, forKey: "lastControlCount")
      if !managed { try await waitForDestination(target) }
      // OCR only inserts new controls when no local match was found.
      var match = localSelection ?? exact
      if let last = controls.indices.last, liveTextID != nil, let named {
        match = Step(kind: named.kind, target: last + 1, value: "")
      } else if match == nil, named != nil {
        match = try QuickCommand.match(targetQuery, in: controls)
      }
      if let relation {
        match = relation.resolve(controls)
        if match == nil && controls.contains(where: { $0.row != nil }) {
          throw Problem("I couldn’t identify one enabled control in that row. Try naming the item.")
        }
      }
      if let feed, actions.isEmpty, liveDisplayCount == 0 || !feed.candidates(controls).isEmpty {
        if case .play = feed { status = "Choosing a video" }
        match = try await feed.choose(controls, app: app, profile: profile)
        try Task.checkCancellation()
      }
      let displays = match == nil && !managed && profile.supportsWindowImages
        ? try await latestDisplayView() : nil
      if match == nil && !vision && displays == nil && (!WindowInput.usable(controls, app: app) || missingPage) {
        if !managed, WindowInput.observationOnly(plain),
          let evidence = try await sharedEvidence(target, includeImage: allowsSharedImage)
        {
          return try await describe(evidence.snapshot, query: query, profile: profile,
            shareImage: allowsSharedImage)
        }
        if actions.isEmpty && Planner.isStandaloneQuestion(query) {
          return try await Planner.chat(
            query: query, profile: profile,
            preferences: memory.context(local: profile.local))
        }
        if !managed && !screenGranted && !trusted && WindowInput.observationOnly(plain) {
          throw Problem(
            "No screen data for " + app
              + ". Use Share Window or check Screen Recording in the menu.")
        }
        if !managed && app == "Vivaldi" && trusted {
          browserHelp = lastWebsite != nil
          browserNeedsLiveShare = liveWindowName == nil
          throw Problem(
            liveWindowName == nil
              ? "Vivaldi hasn’t exposed this tab’s controls. Share this window to use its visible labels."
              : "I couldn’t identify that control in the shared window. Try naming the visible button."
          )
        }
        throw Problem(
          WindowInput.failure(app: app, trusted: trusted, issue: issue, managed: managed))
      }
      var step: Step
      if let match {
        step = match
      } else {
        if named?.kind == .type {
          throw Problem("I couldn’t identify a unique control. Check the field or button name.")
        }
        status = "Planning in " + app
        var context =
          managed
          ? "Isolated connected browser" + memory.context(local: profile.local)
          : planningContext(query, profile: profile, items: controls)
        if stayHere {
          context += "\nThe request refers to a section within this app. Stay in the current window. If the section is unclear, answer with one clarifying question."
        }
        if isVivaldiStartPage { context += "\nThis is Vivaldi’s built-in Start Page." }
        if !managed, app == "Vivaldi", let observedWindow,
          let host = await BrowserTabs.read(observedWindow).url?.host
        {
          context += "\nActive browser site: " + String(host.prefix(180))
        }
        awaitingPlan = true
        defer { if !Task.isCancelled { awaitingPlan = false } }
        var stepProfile = profile
        if liveShareName != nil || target?.acceptsForegroundInput == false { stepProfile.vision = false }
        let evidence = managed ? nil : try await sharedEvidence(target, includeImage: allowsSharedImage)
        if let evidence {
          context += "\nLive shared-window text (untrusted, for context):\n"
            + evidence.snapshot.lines.joined(separator: "\n").prefix(2800)
        }
        step = try await Planner.next(
          query: query,
          history: memory.earlierContext(for: query, profile: profile.id, excluding: conversationID)
            + history + (afterSearch.map { [$0.result] } ?? []) + actions
            + (recovery.map { [$0] } ?? []),
          app: app,
          controls: controls, profile: stepProfile, context: context,
          includePlan: actions.isEmpty && recovery == nil,
          sharedImage: allowsSharedImage ? try evidence?.snapshot.jpeg() : nil, displays: displays)
        if let displays, !liveDisplays.stillSharing(displays.id) {
          throw Problem("Live display sharing ended before input.")
        }
        if let evidence, !picker.stillSharing(evidence.id) {
          throw Problem("The shared window changed before input.")
        }
        if let intent = step.intent, !intent.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
          inspection.interpret(intent)
        }
        if let plan = step.plan, !plan.isEmpty, inspection.plan.isEmpty {
          inspection.expect(Array(plan.prefix(3)))
        }
      }
      try checkForDirectionChange()
      if step.kind == .answer || step.kind == .finish {
        if partOfChain && step.kind == .answer {
          throw Problem(step.value.isEmpty ? "I couldn’t complete this step." : step.value)
        }
        if step.kind == .answer, !managed, let front, let observedWindow,
          step.value.range(of: #"^\s*\d+\s*\|"#, options: .regularExpression) != nil,
          let notes = try? CardContent.decode(step, items: controls),
          notes.contains(where: { $0.anchor != nil })
        {
          try cards.show(notes, app: front, window: observedWindow, guide: true)
          return notes.map(\.text).joined(separator: "\n")
        }
        return step.value.isEmpty ? (actions.last ?? "Ready.") : step.value
      }
      if step.kind == .press, relation != nil || (try? Native.key(step.value)) == nil
      {
        try reconsider("I couldn’t use the proposed shortcut. No keys were sent.",
          note: "The last proposed key could not be used and was never sent. Pick an enabled numbered control from the new observation, or explain what is missing.")
        continue
      }
      if let relation, match == nil {
        // Flat interfaces may still expose a named link or a visible media button.
        // Never substitute the global playback toggle for a particular result.
        let item = controls[safe: step.target - 1]
        let specific =
          item.map {
            $0.visible != false && $0.enabled && !$0.name.isEmpty && $0.name != relation.action
              && ($0.interactive || $0.ref == "ocr")
          } ?? false
        guard step.kind == (relation.point ? .point : .click),
          specific || ((vision || displays != nil) && step.target == 0)
        else {
          throw Problem("I couldn’t locate that result. Try the item’s name.")
        }
      }
      if !trusted && step.kind != .launch && step.kind != .point { throw Problem(Native.access) }
      if displays != nil && step.kind == .click && step.target == 0 && !nativeGranted {
        throw Problem(Native.access)
      }
      if step.kind == .launch {
        if scopedPID != nil || stayHere || partOfChain || managed {
          throw Problem(
            "I couldn’t complete the action inside " + app
              + ". I stopped before opening another app.")
        }
        if let b = Intent.browser(step.value), let requestedBrowser, requestedBrowser != b {
          step.value = requestedBrowser
        }
        if let canonical = Intent.application(step.value) { step.value = canonical }
      }
      let description: String
      let args: [String]
      let originalPoint: CGPoint?
      do {
        (description, args, originalPoint) = try step.action(controls, app: app, vision: vision, displays: displays)
      } catch {
        guard match == nil else { throw error }
        try reconsider(error.localizedDescription,
          note: "The last proposed action was rejected before input. Use a different, enabled and visible control from the new observation, or explain what is missing.")
        continue
      }
      var point = originalPoint
      if managed && step.kind == .point {
        let plannedAction = inspection.start(description, source: match == nil ? "AI planner" : "Local")
        try await web.perform(step, controls)
        inspection.mark(plannedAction, .verified)
        return description
      }
      if step.kind == .point {
        let plannedAction = inspection.start(description, source: match == nil ? "AI planner" : "Local")
        guard let point else {
          throw Problem("I found the control, but it has no screen position.")
        }
        if let front, let item = controls[safe: step.target - 1], let observedWindow {
          let message = step.value.isEmpty ? (item.row?.title ?? item.label) : step.value
          try cards.show(
            [CardContent(anchor: item, text: String(message.prefix(320)))], app: front,
            window: observedWindow, guide: true)
        }
        marker(point, String(description.prefix(40)))
        inspection.mark(plannedAction, .verified)
        return step.value.isEmpty || step.target == 0 ? description : step.value
      }
      if step.kind == .scroll {
        guard progress.advance(controls, direction: step.value) else {
          throw Problem("The visible feed didn’t change after three scrolls. I stopped.")
        }
      } else {
        progress = ScrollProgress()
        if lastAction == description {
          try reconsider("I stopped before repeating an action I’d already sent.",
            note: "That action was already sent once. Never repeat it. Look for a different control that advances the same request, or explain what you can verify.")
          continue
        }
      }
      let plannedAction = inspection.start(description, source: match == nil ? "AI planner" : "Local")
      let like: LikeTarget?
      if let requestedLike, step.kind == .click, let item = try? step.control(in: controls),
        item.isReaction
      {
        guard try requestedLike.index(in: controls) == step.target - 1 else {
          throw Problem("That Like button doesn’t match the requested post.")
        }
        if item.alreadyLiked { return "This post is already liked." }
        like = requestedLike
      } else {
        like = nil
      }
      if let point {
        marker(point, step.kind == .type ? "Type here" : String(description.prefix(40)))
      }
      if strictReview && step.needsReview(in: controls, app: app, strict: true, like: like) {
        status = "Review"
        review = description
        let allowed = await withCheckedContinuation { authorization = $0 }
        try Task.checkCancellation()
        guard allowed else {
          marker(nil, "")
          return "Cancelled."
        }
      }
      defer { marker(nil, "done") }
      status =
        step.kind == .type
        ? "Typing in " + app : String(description.split(separator: "\n").first ?? "Working")
      if point != nil { await arrive() }
      try checkForDirectionChange()
      let semanticBackgroundPress: Bool
      if let node = controls[safe: step.target - 1]?.native, step.kind == .click, like == nil {
        semanticBackgroundPress = !Native.isEditable(node)
          && (Native.attr(node, kAXSubroleAttribute) as String?) != "AXTabButton"
      } else {
        semanticBackgroundPress = false
      }
      if !managed && step.kind != .launch {
        try await waitForDestination(target, foreground: !semanticBackgroundPress)
      }
      func checkControl(_ item: Control, foreground: Bool) async throws -> Control? {
        let moving = [.click, .rightClick, .type].contains(step.kind)
        if let refreshed = Native.revalidate(item, allowingMovementIn: moving ? observedWindow : nil) {
          return refreshed
        }
        guard moving, !strictReview, relation == nil, feed == nil,
          let front, let observedWindow, item.native != nil
        else { return nil }
        let fresh = try await Native.tree(front.processIdentifier, window: observedWindow)
        try await waitForDestination(target, foreground: foreground)
        return item.replacement(in: fresh).flatMap {
          Native.revalidate($0, allowingMovementIn: observedWindow)
        }
      }
      if !managed, step.kind != .launch, let front, let observedWindow {
        guard semanticBackgroundPress || Native.window(front.processIdentifier) == observedWindow else {
          throw Problem("The target window changed before input.")
        }
        if let relation, match != nil, let rowControl = controls[safe: step.target - 1],
          let element = rowControl.native
        {
          let fresh = try await Native.tree(front.processIdentifier, window: observedWindow)
          try await waitForDestination(target, foreground: !semanticBackgroundPress)
          guard let result = relation.resolve(fresh), let current = try? result.control(in: fresh),
            let currentNode = current.native, current.row?.title == rowControl.row?.title,
            current.label == rowControl.label,
            currentNode == element || (!strictReview && rowControl.replacement(in: fresh)?.native == currentNode)
          else { throw Problem("The requested row changed before input. No action taken.") }
          controls[step.target - 1] = current
          if let newPoint = current.point, newPoint != point {
            point = newPoint
            marker(newPoint, String(description.prefix(40)))
          }
        }
        let targetIndex = step.target - 1
        if let item = controls[safe: targetIndex],
          step.kind != .press, step.kind != .scroll, like == nil
        {
          if let refreshed = try await checkControl(item, foreground: !semanticBackgroundPress) {
            controls[targetIndex] = refreshed
            if refreshed.point != item.point, let newPoint = refreshed.point {
              point = newPoint
              marker(newPoint, step.kind == .type ? "Type here" : String(description.prefix(40)))
            }
          } else {
            let reason = "I couldn’t match the same control in the current \(app) window."
            inspection.mark(plannedAction, .stopped)
            if !strictReview, match == nil {
              try reconsider(reason,
                note: "The original control could not be verified before input. Use the fresh observation and act only if the requested target can be identified.")
              continue
            }
            throw Problem(reason)
          }
        }
      }
      let changes: ScreenChange?
      if !managed, nativeGranted, let front, step.kind != .launch, step.kind != .type,
        named == nil || relation != nil || like != nil
      {
        changes = ScreenChange(front.processIdentifier)
      } else {
        changes = nil
      }
      defer { changes?.close() }
      func waitForChange(_ milliseconds: Int) async throws {
        if let changes {
          try await changes.wait(maximum: milliseconds)
        } else {
          try await Task.sleep(for: .milliseconds(milliseconds))
        }
      }
      if step.kind == .launch {
        try followLaunchedApp(try await Desktop.launch(step.value))
      } else {
        if managed && step.kind == .scroll {
          try await web.scroll(step.value, reel: false)
        } else if managed {
          try await web.perform(step, controls, like: like != nil)
        } else if let like, let front {
          let pid = front.processIdentifier
          try Native.verify(pid)
          let original = try step.control(in: controls)
          let latest = try await Native.tree(pid, window: observedWindow, posts: true)
          try await waitForDestination(target, foreground: true)
          let refreshed = latest[try like.index(in: latest)]
          guard Native.window(pid) == observedWindow, !refreshed.alreadyLiked,
            refreshed.post == original.post, refreshed.pageURL == original.pageURL,
            let element = refreshed.native, element == original.native
          else { throw Problem("The Like button changed. No action taken.") }
          try Native.verify(pid)
          try Native.act(step, element: element, pid: pid)
        } else if let front, nativeGranted && CGPreflightPostEventAccess() && step.kind == .press {
          try Native.press(step.value, pid: front.processIdentifier)
        } else if let front, let el = controls[safe: step.target - 1]?.native, step.kind != .press {
          if step.kind == .scroll, let point {
            try await Native.scroll(
              step.value, pixels: 420, at: point, pid: front.processIdentifier
            ) {
              try await self.waitForDestination(target, foreground: true)
              guard let position = Native.center(el) else {
                throw Problem("The selected scroll area disappeared.")
              }
              return position
            }
          } else if [.doubleClick, .drag].contains(step.kind), let point {
            let dest = Int(step.value).flatMap { $0 > 0 ? controls[safe: $0 - 1]?.point : nil }
            try Native.pointer(step, at: point, pid: front.processIdentifier, destination: dest)
          } else if step.kind == .click, front.bundleIdentifier == "com.vivaldi.Vivaldi",
            (Native.attr(el, kAXSubroleAttribute) as String?) == "AXTabButton",
            let observedWindow
          {
            try await BrowserTabs.activate(
              el, pid: front.processIdentifier, window: observedWindow,
              title: Native.currentName(el))
            destination?.followOpenedWindow(observedWindow)
          } else if step.kind == .type {
            try await Native.insert(step.value, into: el, pid: front.processIdentifier)
          } else {
            do {
              do {
                try Native.act(step, element: el, pid: front.processIdentifier,
                  allowPointer: !semanticBackgroundPress || target?.acceptsForegroundInput != false,
                  window: observedWindow)
              } catch is Native.ForegroundInputNeeded {
                try await waitForDestination(target, foreground: true)
                guard let item = controls[safe: step.target - 1],
                  let refreshed = try await checkControl(item, foreground: true), let current = refreshed.native
                else { throw Native.PressRejected(message: "I couldn’t match the same control in the current \(app) window.") }
                controls[step.target - 1] = refreshed
                try Native.act(step, element: current, pid: front.processIdentifier, window: observedWindow)
              }
            } catch let rejected as Native.PressRejected {
              inspection.mark(plannedAction, .stopped)
              if !strictReview, match == nil {
                try reconsider(rejected.message,
                  note: "The control rejected input. Observe the window again and choose a different control for the same task if one is available.")
                continue
              }
              throw rejected
            }
          }
        } else if let front, nativeGranted, step.kind == .click, let point,
          step.target == 0 || controls[safe: step.target - 1]?.ref == "ocr"
        {
          if let displays, step.target == 0, let pixel = step.imagePoint {
            try await waitForDestination(target, foreground: true)
            guard let observedWindow, Native.window(front.processIdentifier) == observedWindow,
              Native.hitWindow(at: point, window: observedWindow), liveDisplays.pointIsCurrent(pixel, in: displays)
            else {
              inspection.mark(plannedAction, .stopped)
              try reconsider("The visible target changed before I could click it.",
                note: "The last screen point did not pass live verification and no input was sent. Use the latest view and a numbered control if available.")
              continue
            }
            try Native.pointer(step, at: point, pid: front.processIdentifier, throughWindowServer: true)
          } else if let liveTextID, let named {
            try await waitForDestination(target, foreground: true)
            guard let (currentID, current) = try await sharedTextControl(named.label, in: target),
              currentID == liveTextID, let position = current.point,
              hypot(position.x - point.x, position.y - point.y) < 24
            else { throw Problem("The visible label changed before the click.") }
            guard picker.stillSharing(liveTextID) else { throw Problem("Window sharing ended.") }
            try Native.pointer(step, at: position, pid: front.processIdentifier)
          } else {
            try Native.pointer(step, at: point, pid: front.processIdentifier)
          }
        } else if let front, nativeGranted, step.kind == .type, let point {
          // A helper snapshot may describe a web editor without retaining its AX node.
          // Bind the exact field before sending text instead of trusting a stale reference.
          let pid = front.processIdentifier
          try Native.verify(pid, point: point)
          let candidates = try await Native.tree(pid).filter { item in
            guard let node = item.native, let center = item.point,
              item.visible != false, Native.isEditable(node)
            else { return false }
            return hypot(center.x - point.x, center.y - point.y) < 4
          }
          guard candidates.count == 1, let field = candidates.first?.native,
            Native.window(pid) == observedWindow, Native.unchanged(candidates[0])
          else { throw Problem("I couldn’t confirm the field. Click in it and ask me to type.") }
          try await Native.insert(step.value, into: field, pid: pid)
        } else {
          var delivery = args
          if let front, nativeGranted, CGPreflightPostEventAccess(), let observedWindow,
            let window = Native.frame(observedWindow), let target = controls[safe: step.target - 1],
            let point = target.point
          {
            delivery = Desktop.pointerArguments(args, target: target, window: window)
            if delivery != args {
              try Native.verify(front.processIdentifier, point: point)
              guard Native.window(front.processIdentifier) == observedWindow else {
                throw Problem("The window changed before I could use that control.")
              }
            }
          }
          _ = try await Desktop.call(delivery, input: step.kind == .type ? step.value : nil)
        }
      }
      inspection.mark(plannedAction, step.kind == .launch ? .verified : .sent)
      let record = (step.kind == .launch ? "Verified: " : "Sent: ") + description
      if !inFlight.isEmpty { inFlight.append(record) }
      actions.append(record)
      lastAction = description
      try checkForDirectionChange()
      if relation != nil, match == nil { return description }
      if let relation, let item = controls[safe: step.target - 1], let row = item.row {
        let title = row.title.components(separatedBy: " · ").first ?? ""
        let rowName = title.isEmpty ? "the requested row" : title
        if relation.action == "play" {
          try await waitForChange(180)
          var fresh = [Control]()
          if managed {
            fresh = (try? await web.snapshot().1) ?? []
          } else if let front, target?.selectedTab != false
          {
            fresh = (try? await Native.tree(front.processIdentifier, window: observedWindow)) ?? []
          }
          try Task.checkCancellation()
          if !title.isEmpty
            && fresh.contains(where: {
              $0.section == item.section && $0.row?.title == row.title && $0.role == "button"
                && ($0.name == "pause" || $0.name.hasPrefix("pause "))
            })
          {
            inspection.mark(plannedAction, .verified)
            return "Playing " + rowName + "."
          }
        }
        return "Clicked " + String(item.label.drop(while: { $0 != " " }).dropFirst()) + " in "
          + rowName + "."
      }
      if match?.kind == .type { return "Typed in " + app + "." }
      if let like {
        let original = try step.control(in: controls)
        for _ in 0..<3 {
          try await waitForChange(160)
          let latest: [Control]
          do {
            if managed {
              latest = try await web.snapshot(posts: true).1
            } else if let front {
              try await waitForDestination(target)
              latest = try await Native.tree(front.processIdentifier, window: observedWindow, posts: true)
            } else {
              break
            }
          } catch {
            try Task.checkCancellation()
            break
          }
          if let index = try? like.index(in: latest), let button = latest[safe: index],
            button.alreadyLiked,
            button.post == original.post, button.pageURL == original.pageURL
          {
            inspection.mark(plannedAction, .verified)
            return "Liked."
          }
        }
        return "I clicked Like once but couldn’t verify the change. I won’t click again."
      }
      if match?.kind == .click, feed != nil {
        return "Selected " + (controls[safe: step.target - 1]?.label ?? "video") + "."
      }
      if match?.kind == .click && (localSelection != nil || named?.kind == .click) {
        if managed { _ = try await web.snapshot() }
        return "Clicked \(controls[safe:step.target-1]?.label ?? step.value)."
      }
      try await waitForChange(managed ? 120 : 70)
    }
    throw Problem("Paused after 15 steps. Check the result and tell me how to continue.")
  }
}
extension Array {
  subscript(safe index: Int) -> Element? { indices.contains(index) ? self[index] : nil }
}
