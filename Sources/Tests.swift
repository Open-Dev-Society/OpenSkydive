import FoundationModels
import SwiftUI

@MainActor enum Tests {
  static func icon(_ path: String) {
    try! FileManager.default.createDirectory(atPath: path, withIntermediateDirectories: true)
    for size in [16, 32, 128, 256, 512] {
      for scale in [1, 2] {
        let view = ZStack {
          RoundedRectangle(cornerRadius: 19).fill(.white).frame(width: 82, height: 82).shadow(
            color: .black.opacity(0.2), radius: 2, y: 1)
          Bloom(phase: 0.9, power: 0.3).scaleEffect(1.16)
        }.frame(width: 100, height: 100)
        let renderer = ImageRenderer(content: view)
        renderer.scale = Double(size * scale) / 100
        let name = path + "/icon_\(size)x\(size)" + (scale == 2 ? "@2x" : "") + ".png"
        try! NSBitmapImageRep(cgImage: renderer.cgImage!).representation(
          using: .png, properties: [:])!.write(to: URL(fileURLWithPath: name))
      }
    }
  }
  static func render(_ path: String) {
    let s = Session()
    let geometry = NotchGeometry(
      display: CGRect(x: 0, y: 0, width: 512, height: 320),
      left: CGRect(x: 0, y: 286, width: 164, height: 34),
      right: CGRect(x: 348, y: 286, width: 164, height: 34), menuHeight: 24)
    func snapshot(_ file: String) {
      let view = PanelView(s: s, geometry: geometry).frame(
        width: 512, height: max(154, 64 + s.bodyHeight), alignment: .top
      )
      .background(
        LinearGradient(
          colors: [
            Color(red: 0.33, green: 0.41, blue: 0.67), Color(red: 0.69, green: 0.81, blue: 0.95),
          ], startPoint: .topLeading, endPoint: .bottomTrailing))
      let host = NSHostingView(rootView: view)
      host.frame = CGRect(origin: .zero, size: host.fittingSize)
      host.layoutSubtreeIfNeeded()
      let bitmap = host.bitmapImageRepForCachingDisplay(in: host.bounds)!
      host.cacheDisplay(in: host.bounds, to: bitmap)
      try! bitmap.representation(using: .png, properties: [:])!.write(
        to: URL(fileURLWithPath: path + "/" + file + ".png"))
    }
    snapshot("idle")
    s.expanded = true
    snapshot("voice")
    s.expanded = false
    s.listening = true
    s.microphoneReady = true
    s.level = 0.9
    snapshot("listening")
    func indicator(_ file: String) {
      let view = VoiceIndicator(session: s).padding(14)
        .background(Color(red: 0.28, green: 0.33, blue: 0.45))
      let host = NSHostingView(rootView: view)
      host.frame = CGRect(origin: .zero, size: host.fittingSize)
      host.layoutSubtreeIfNeeded()
      let bitmap = host.bitmapImageRepForCachingDisplay(in: host.bounds)!
      host.cacheDisplay(in: host.bounds, to: bitmap)
      try! bitmap.representation(using: .png, properties: [:])!.write(
        to: URL(fileURLWithPath: path + "/" + file + ".png"))
    }
    indicator("mic-live")
    s.status = "Working"
    indicator("mic-busy")
    snapshot("running")
    s.expanded = true
    snapshot("live")
    s.expanded = false
    s.listening = false
    s.status = "Planning in Finder"
    snapshot("thinking")
    s.status = "Review"
    s.review = "Save changes to the selected document?"
    snapshot("review")
  }
  static func testFeed(profile: Profile, endpoint: String) async throws {
    let test = Session()
    let pipe = try BrowserPipe(headlessTest: true)
    test.web.pipe = pipe
    defer { test.web.close() }
    _ = try await pipe.call(["op": "open", "url": endpoint + "/feed"])
    for (request, confirmation) in [
      ("click the button expore", "Explored"),
      ("add prompt Blue sky!", "Draft ready"),
      ("like this post", "Unlike"),
      ("find the best video from the screen and play it", "Now playing Ocean"),
    ] {
      let result = try await test.run(request + " in connected window", profile: profile)
      let items = try await test.web.snapshot().1
      guard items.contains(where: { $0.label.contains(confirmation) }) else {
        throw Problem("Local feed check failed for " + request + " with " + result)
      }
    }
    let repeated = try await test.run("Like this post in connected window", profile: profile)
    guard repeated.contains("already liked") else { throw Problem("Repeated Like") }
    _ = try await test.run("scroll the reel in connected window", profile: profile)
    try await Task.sleep(for: .milliseconds(350))
    let after = try await test.web.snapshot().1
    guard after.contains(where: { $0.visible == true && $0.label.contains("Hidden") }) else {
      throw Problem("Visible controls did not change after scrolling.")
    }
    _ = try await pipe.call(["op": "open", "url": endpoint + "/posts", "current": true])
    let request = "Scroll and like the first post about agents in connected window"
    let liked = try await test.run(request, profile: profile)
    let posts = try await test.web.snapshot(posts: true).1
    guard liked.contains("Liked the first"),
      posts.contains(where: { $0.post == "First post about agents" && $0.selected })
    else {
      throw Problem(
        "Matching post failed: " + liked + " " + posts.map { $0.label }.joined(separator: ", "))
    }
    let repeatResult = try await test.run(request, profile: profile)
    guard repeatResult.contains("already liked") else { throw Problem("Repeated topic Like") }
    _ = try await pipe.call(["op": "open", "url": endpoint + "/likes", "current": true])
    // A review would suspend this test. Cancel it and fail instead of granting it.
    let watchdog = Task { @MainActor in
      while !Task.isCancelled {
        if !test.review.isEmpty {
          test.approve(false)
          return
        }
        try? await Task.sleep(for: .milliseconds(30))
      }
    }
    defer { watchdog.cancel() }
    let result: String
    let again: String
    do {
      result = try await test.run(
        "Click Explore and like the first post in connected window", profile: profile)
      again = try await test.run("Like the first tweet in connected window", profile: profile)
    } catch {
      throw Problem("Connected Explore and Like during “\(test.status)”: " + error.localizedDescription)
    }
    let checked = try await test.web.snapshot(posts: true).1
    guard result == "Liked.", again.contains("already liked"), test.review.isEmpty,
      checked.contains(where: { $0.name == "explored" }),
      checked.contains(where: { $0.post == "Example A" && $0.alreadyLiked }),
      checked.contains(where: { $0.post == "Example B" && !$0.alreadyLiked })
    else { throw Problem("Unexpected Like review or wrong selection: " + result + " / " + again) }
    print("Verified planned and direct Likes on a counted checkbox without repeated review")
    print("Scrolled to a matching article and verified Like without toggling it again")
    print("Local feed verified Explore, draft, Like, visible video ranking and reel scrolling")
    _ = try await pipe.call(["op": "open", "url": endpoint + "/table", "current": true])
    let playback = try await test.run("Play the first song in connected window", profile: profile)
    let updated = try await test.web.snapshot().1
    guard playback == "Playing Taare.", updated.filter({ $0.name == "play" }).count == 3,
      updated.first(where: { $0.name == "pause" })?.row?.title == "Taare"
    else { throw Problem("Wrong row: " + playback) }
    print("Verified playback on the first result with three competing Play controls")
    _ = try await pipe.call(["op": "open", "url": endpoint + "/notifications", "current": true])
    let navigation = try await test.run("Go to home in connected window", profile: profile)
    let home = try await test.web.snapshot().1
    guard navigation.contains("Home"), home.contains(where: { $0.name == "timeline ready" }) else {
      throw Problem("Contextual Home did not navigate within the Vivaldi fixture.")
    }
    print("Verified contextual Home navigation in Vivaldi without opening an app")
    _ = try await pipe.call(["op": "open", "url": endpoint + "/recovery", "current": true])
    _ = try await test.run(
      "Click the project overview tile and type hello into the Destination field in connected window",
      profile: profile)
    let draft = try await test.web.snapshot().1
    guard draft.contains(where: { $0.name == "draft ready" }) else {
      throw Problem("The compound task stopped after the planner’s invalid control proposal.")
    }
    print("Recovered from an invalid control and completed the connected browser chain")
  }

  static func testInterfaceMap() throws {
    let table: Object = [
      "role": "AXTable", "name": "Search results",
      "children": ["Taare", "Second"].map { name -> Object in
        [
          "role": "AXRow", "name": name,
          "children": [
            ["role": "AXButton", "name": "Play", "ref": "@" + name],
            ["role": "AXButton", "name": "Preview", "ref": "@preview" + name],
          ],
        ]
      },
    ]
    var items = Array(
      repeating: Control(ref: "@sidebar", label: "Button Play", point: .zero, visible: true),
      count: 180)
    items += Control.flatten(table).map { item in
      var copy = item
      copy.visible = true
      return copy
    }
    let play = RowRequest("Play the first song")!
    guard let step = play.resolve(items), try step.control(in: items).ref == "@Taare",
      let preview = RowRequest("click Preview in the second row")?.resolve(items),
      try preview.control(in: items).ref == "@previewSecond"
    else { throw Problem("Row lookup failed") }
    let named = RowRequest("click Preview next to Second")
    precondition(named?.resolve(items)?.target == preview.target)
    let prompt = InterfaceMap.describe(items, query: "Play the first song", budget: 750)
    precondition(
      prompt.contains("\(step.target) AXButton Play | Search results") && prompt.contains("Taare"))
    items[step.target - 1].enabled = false
    precondition(play.resolve(items) == nil)
    items[step.target - 1].enabled = true
    items[step.target - 1].visible = false
    precondition(play.resolve(items) == nil)
    precondition(play.resolve(Array(items.prefix(180))) == nil)
    let area = CGRect(x: -1440, y: 0, width: 1440, height: 900)
    let anchor = CGRect(x: -180, y: 300, width: 80, height: 34)
    let size = CGSize(width: 280, height: 146)
    let first = DesktopCards.place(size, by: anchor, in: area, avoiding: [])!
    let second = DesktopCards.place(size, by: anchor, in: area, avoiding: [first])!
    precondition(!first.intersects(anchor) && !first.intersects(second) && area.contains(second))
    let cards = try CardContent.decode(
      Step(kind: .answer, target: 0, value: "1|One\n0|Two\n999|Invalid"), items: items)
    precondition(cards.count == 2 && cards[0].anchor?.ref == "@sidebar" && cards[1].anchor == nil)
    precondition((try? CardContent.decode(step, items: items)) == nil)
    precondition(CardRequest("Summarize this window in cards") != nil)
    guard case .guide = CardRequest("Annotate this screen"),
      case .guide = CardRequest("Could you annotate my window?"),
      case .explain = CardRequest("What does number two do?"),
      case .explain = CardRequest("Explain this page"),
      case .clear = CardRequest("Clear annotations")
    else { throw Problem("Guide command routing failed") }
    let guide = ScreenGuide.targets([
      Control(ref: "@hidden", label: "Button Hidden", point: .zero, visible: false),
      Control(ref: "@field", label: "TextField private value", point: .zero, focused: true),
      Control(ref: "@same", label: "Button Duplicate", point: CGPoint(x: 2, y: 2)),
      Control(ref: "ocr", label: "VisibleText Explore", point: CGPoint(x: 120, y: 90)),
      Control(ref: "@gone", label: "Button Missing", point: nil),
    ])
    precondition(guide.map(\.text) == ["Type here", "Explore"])
    guard let mark = ScreenGuide.place(size, target: anchor, area: area, avoiding: []),
      let secondMark = ScreenGuide.place(size, target: anchor, area: area, avoiding: [mark.label]),
      area.contains(mark.label), !mark.label.intersects(secondMark.label),
      !mark.label.intersects(anchor), mark.region.contains(mark.tip)
    else { throw Problem("Arrow layout failed on a left-hand display") }
    guard
      case .literal(let ink) = InkRequest("Write Start here at the top left in yellow on black"),
      ink.text == "Start here", ink.color == "yellow", ink.background == "black",
      ink.points == [CGPoint(x: 120, y: 120)],
      case .anchored(.circle, "Play button", "red") = InkRequest("Circle the Play button in red")
    else { throw Problem("Local ink parsing failed") }
    let plan = Step(
      kind: .answer, target: 0,
      value:
        "circle|red|#1|\nline|cyan|0,0 999,0|\ntext|white|900,200|Hello\nclick|cyan|#3|\nbox|red|0,0 1100,100|"
    )
    let inkNotes = try ScreenInk.decode(plan, items: items)
    precondition(inkNotes.count == 3 && inkNotes.first?.anchor?.ref == "@sidebar")
    precondition((try? ScreenInk.decode(step, items: items)) == nil)
    let navigation = Control(
      ref: "@native:2", label: "Link Example Studio", point: .zero, visible: true)
    precondition(
      QuickCommand.navigationMatch("Open Example Studio", in: [navigation], app: "Vivaldi")?.target
        == 1)
    precondition(
      QuickCommand.navigationMatch(
        "Open Example Studio", in: [navigation, navigation], app: "Vivaldi") == nil)
    precondition(Planner.shortAction("Click the Explore button"))
    precondition(!Planner.shortAction("Open Gmail and then find a message"))
    let takingOver = Session()
    var messages = [String]()
    takingOver.present = { _, message in messages.append(message) }
    takingOver.status = "Starting"
    takingOver.status = "Planning in Finder"
    precondition(takingOver.busy && messages.isEmpty)
    takingOver.cancelActions()
    precondition(!takingOver.busy && takingOver.compact && !takingOver.answer.isEmpty)
    print("Verified drawing parser, action rejection and explicit cancellation")
    print("Verified local guide routing, private field captions, OCR positions and arrow layout")
    print(
      "Verified section and row identity, prompt budget, disabled and hidden controls, overlay geometry and read-only plans"
    )
  }
  static func checkInteractionModel() async throws {
    let controls = [
      "Back", "Forward", "Next song", "Previous song", "Pause", "Play", "Send", "Delete", "Search",
    ].enumerated().map {
      Control(
        ref: "@test" + String($0.offset), label: "Button " + $0.element, point: .zero, visible: true
      )
    }
    let model = InteractionModel.shared
    await model.warmUp()
    let start = Date()
    let positives = [
      "go back", "go forward", "next track", "previous track", "pause playback", "play music",
    ]
    var matched = 0
    for (i, text) in positives.enumerated() {
      if let step = await model.match(text, in: controls, app: "Test") {
        guard step.target == i + 1 && step.kind == .click else {
          throw Problem("Incorrect semantic selection for " + text)
        }
        matched += 1
      }
    }
    let elapsed = Int(Date().timeIntervalSince(start) * 1000)
    for query in [
      "click Send", "click Delete", "don't play music", "go back and type hello", "click next week",
      "go to my account", "play the first song", "turn off the music",
    ] {
      if await model.match(query, in: controls, app: "Test") != nil {
        throw Problem("Uncertain interaction accepted: " + query)
      }
    }
    var disabled = controls
    disabled[0].enabled = false
    disabled[1].visible = false
    for query in ["go back", "go forward"] {
      if await model.match(query, in: disabled, app: "Test") != nil {
        throw Problem("Unavailable match")
      }
    }
    if await model.match("go back", in: controls + [controls[0]], app: "Test") != nil {
      throw Problem("Ambiguous control")
    }
    print(
      "Local interaction model matched", matched, "of", positives.count, "in", elapsed,
      "ms. Unavailable or uncertain matches fall back.")
  }

  static func checkDesktopReplies() throws {
    let area = CGSize(width: 1200, height: 680)
    let brief = DesktopText.layout(for: "Opened Vivaldi.", area: area)
    let wrapped = DesktopText.layout(
      for: String(repeating: "Visible words ", count: 10), area: area)
    let overflow = DesktopText.layout(
      for: String(repeating: "Visible words ", count: 200), area: area)
    precondition(wrapped.height > brief.height && !wrapped.scroll)
    precondition(overflow.scroll && overflow.height <= area.height * 0.48)
    let window = CGRect(x: 0, y: 0, width: 800, height: 600)
    var target = Control(
      ref: "@s1:e2", label: "button More", point: CGPoint(x: 30, y: 17),
      bounds: CGRect(x: 15, y: 10, width: 30, height: 14))
    let click = ["click", target.ref]
    precondition(
      Desktop.pointerArguments(click, target: target, window: window) == ["--headed"] + click)
    precondition(Desktop.pointerArguments(click, target: target, window: .zero) == click)
    target.visible = false
    precondition(Desktop.pointerArguments(click, target: target, window: window) == click)
    for phrase in [
      "Open localhost:3000 here", "open local host port 3,000 here",
      "go to localhost colon 3000 here", "open localhost 3 0 0 0 here",
    ] {
      guard case .web(let url, "Vivaldi") = Intent.resolve(phrase, using: "Vivaldi"),
        url.absoluteString == "http://localhost:3000", Intent.navigation(phrase).tab == .current
      else { throw Problem("Wrong local address for " + phrase) }
    }
    precondition(!LiveSpeech.complete("Open localhost port"))
    precondition(Intent.webURL("localhost:65536") == nil)
    precondition(Intent.webURL("localhost:0") == nil)
    precondition(Intent.webURL("localhost:3000@evil.example") == nil)
    precondition(Intent.webURL("Dear Localhost") == nil)
    precondition(
      Intent.webURL("https://localhost:8443/test?q=1")?.absoluteString
        == "https://localhost:8443/test?q=1")
    precondition(Intent.resolve("Type localhost:3000") == nil)
    precondition(Intent.webURL("127.0.0.1:8000")?.port == 8000)
  }

  static func checkPersonalMemory() async throws {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: dir) }
    let s = Session(memory: PersonalMemory(directory: dir))
    s.typing = true
    s.draft = "Remember my dashboard is localhost:3000"
    s.sendDraft()
    await s.work?.value
    let saved = PersonalMemory(directory: dir)
    guard case .open(let item) = saved.command("Open my dashboard"),
      item.destinations == ["http://localhost:3000"], s.history.isEmpty, s.draft.isEmpty
    else { throw Problem("Local memory did not survive reload") }
    let fresh = Session(memory: saved)
    fresh.submit("I prefer brief replies")
    await fresh.work?.value
    precondition(fresh.history.isEmpty)
    let matches = await InteractionModel.shared.recall(
      "brief", rows: saved.state.entries.compactMap(\.preference))
    precondition(matches == ["I prefer brief replies"])
    saved.change { $0.autoSave = false }
    precondition(saved.command("I prefer long replies") == nil)
    precondition(
      QuickCommand.parts("click Search then type hello then press return") == [
        "click Search", "type hello", "press return",
      ])
    let shape = NotchGeometry(
      display: CGRect(x: 0, y: 0, width: 1000, height: 600),
      left: nil, right: nil, menuHeight: 24)
    precondition(shape.frame(bodyHeight: 62).width == shape.frame(bodyHeight: 122).width)
    precondition(
      saved.context(local: false).isEmpty && saved.context(local: true).contains("brief"))
    precondition(saved.command("Type open my dashboard") == nil)
    precondition((try? saved.save(name: "my password", value: "example")) == nil)
    for name in ["Notes", "Calculator", "Notes", "Calculator"] { saved.recordLaunch(name) }
    precondition(saved.nextApp(after: "Notes") == "Calculator")
    let thread = UUID(), profile = fresh.models.current.id
    saved.saveTurn(
      ConversationTurn(request: "Explain a forest", answer: "A forest has many trees.", app: "Mac"),
      id: thread, profile: profile)
    let reloaded = PersonalMemory(directory: dir)
    let afterRestart = Session(memory: reloaded)
    guard reloaded.currentConversation(profile: profile)?.id == thread,
      afterRestart.history.contains("User: Explain a forest"),
      reloaded.earlierContext(for: "What did we do last time?", profile: profile, excluding: UUID())
        .contains("User: Explain a forest"),
      reloaded.earlierContext(for: "What did we do last time?", profile: UUID(), excluding: UUID()).isEmpty,
      !ConversationTurn.canSave("My password is example", answer: "Understood.")
    else { throw Problem("Private conversation history failed to restore correctly.") }
    reloaded.deleteConversation(thread)
    precondition(PersonalMemory(directory: dir).conversations.isEmpty)
    saved.clear()
    precondition(PersonalMemory(directory: dir).state.pairs.isEmpty)
  }

  static func run() async throws {
    guard let previousPreview = ReleaseVersion("v0.1.0-preview.2"),
      let currentPreview = ReleaseVersion("v0.1.0-preview.3"),
      let stable = ReleaseVersion("v0.1.0"),
      let nextPreview = ReleaseVersion("v0.1.1-preview.1"),
      previousPreview < currentPreview, currentPreview < stable, stable < nextPreview,
      ReleaseVersion("latest") == nil, ReleaseVersion("v0.1.0-preview.-1") == nil
    else { throw Problem("Release ordering failed.") }
    let appMenu = NSMenu()
    App().rebuildMenu(appMenu)
    for title in ["Conversation", "Workspace", "Personal AI", "Preferences", "Permissions", "Updates"] {
      guard appMenu.item(withTitle: title)?.submenu != nil else {
        throw Problem("Missing menu group " + title)
      }
    }
    let workspace = appMenu.item(withTitle: "Workspace")?.submenu
    precondition(workspace?.item(withTitle: "Share Entire Display Live…") != nil)
    precondition(workspace?.item(withTitle: "Share Window Live…") != nil)
    guard appMenu.items.first?.title == "Start listening",
      appMenu.item(withTitle: "Type a command…") != nil,
      appMenu.item(withTitle: "Updates")?.submenu?.item(withTitle: "Check for Updates…") != nil
    else { throw Problem("Missing quick actions or update check.") }
    try await checkPersonalMemory()
    precondition(Intent.resolve("go to home", active: "Vivaldi") == nil)
    precondition(Intent.appCommand("open Home app", active: "Vivaldi") == "Home")
    let xHome = ForegroundIntent.home(
      on: URL(string: "https://x.com/notifications")!, for: "go to home")
    precondition(xHome?.absoluteString == "https://x.com/home")
    precondition(ForegroundIntent.home(on: URL(string: "https://x.com.example.org")!, for: "go home") == nil)
    do {
      _ = try Profile.parseOutput(Data("You've hit your 5-hour limit.".utf8), from: .claude)
      throw Problem("Claude usage limit wasn’t detected.")
    } catch Profile.ClaudeError.quota {}
    try checkDesktopReplies()
    try await checkInteractionModel()
    try testInterfaceMap()
    for (q, title) in [
      ("open Wi-Fi settings", "Wi-Fi"),
      ("show me Privacy & Security", "Privacy & Security"),
      ("open system settings and go to Bluetooth", "Bluetooth"),
      ("open the keyboard pane", "Keyboard"),
      ("go to microphone permissions", "Microphone"),
      ("show me device control", "Device Control and Data Access"),
      ("open system settings > appearance", "Appearance"),
      ("where is screen recording in System Settings?", "Screen Recording"),
    ] {
      guard let target = SettingsDestination.match(q, inside: false), target.title == title,
        NSWorkspace.shared.urlForApplication(toOpen: target.url) != nil
      else { throw Problem("Settings routing failed for " + q) }
    }
    precondition(SettingsDestination.match("turn off bluetooth", inside: true) == nil)
    let browserToolbar: Object = [
      "role": "toolbar",
      "children": [["role": "link", "name": "Bookmark"]],
    ]
    let formOnlyPage: Object = [
      "role": "window",
      "children": [
        browserToolbar,
        [
          "role": "AXWebArea",
          "children": [["role": "button", "name": "Save"], ["role": "textfield", "name": "Title"]],
        ],
      ],
    ]
    let vivaldiChrome: Object = ["role": "AXWebArea", "children": [browserToolbar]]
    let vivaldiWindow: Object = ["role": "AXWebArea", "children": [formOnlyPage]]
    let pageControls = Control.flatten(vivaldiWindow, vivaldi: true)
    precondition(!WindowInput.hasBrowserPage(Control.flatten(vivaldiChrome, vivaldi: true)))
    let simulatedNode = AXUIElementCreateApplication(getpid())
    let sidebarLabel = Control(ref: "@native:1", label: "StaticText Blue", point: .zero,
      native: simulatedNode, visible: true, section: "Tags")
    var redrawnLabel = sidebarLabel
    redrawnLabel.ref = "@native:2"
    redrawnLabel.point = CGPoint(x: 90, y: 75)
    var otherSection = redrawnLabel
    otherSection.section = "Favorites"
    precondition(sidebarLabel.replacement(in: [otherSection, redrawnLabel])?.point == redrawnLabel.point)
    precondition(sidebarLabel.replacement(in: [redrawnLabel, redrawnLabel]) == nil)
    if let sampleCanvas = CGContext(data: nil, width: 120, height: 70, bitsPerComponent: 8,
      bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue),
      let image = sampleCanvas.makeImage()
    {
      guard let layout = DisplayObservation.compose([
        (1, CGRect(x: 0, y: 0, width: 1440, height: 840), image),
        (2, CGRect(x: -1200, y: -200, width: 1200, height: 700), image),
      ], id: UUID()) else { throw Problem("Missing live display layout") }
      let first = layout.tiles[0].pixels
      let second = layout.tiles[1].pixels
      precondition(layout.screenPoint(CGPoint(x: first.midX, y: first.midY)) == CGPoint(x: 720, y: 420))
      precondition(layout.screenPoint(CGPoint(x: second.midX, y: second.midY)) == CGPoint(x: -600, y: 150))
      precondition(layout.screenPoint(CGPoint(x: first.maxX, y: first.midY)) == nil)
    } else {
      throw Problem("Couldn’t create test display content")
    }
    precondition(WindowInput.hasBrowserPage(pageControls))
    precondition(
      !WindowInput.hasBrowserPage(pageControls.map { item in
        var item = item
        item.visible = false
        return item
      }))
    precondition(!WindowInput.usable([], app: "System Settings"))
    precondition(
      !WindowInput.usable(
        [Control(ref: "@s1:e1", label: "AXWindow System Settings", point: nil)],
        app: "System Settings"))
    precondition(
      WindowInput.usable(
        [Control(ref: "@s1:e2", label: "Button Wi-Fi", point: nil)], app: "System Settings"))
    precondition(
      WindowInput.failure(app: "System Settings", trusted: false, issue: "", managed: false)
        == Native.access)
    precondition(!Planner.isStandaloneQuestion("what do you see in my settings"))
    precondition(Planner.isStandaloneQuestion("What is a timezone?"))
    do {
      _ = try await Planner.next(
        query: "check whether bluetooth is enabled", history: [], app: "System Settings",
        controls: [], profile: Profile(.api))
      throw Problem("Unexpected success on empty UI")
    } catch let e as Problem {
      guard e.message.hasPrefix("No readable controls") else { throw e }
    }
    precondition(Native.afterInsertion("coffee", in: "", range: nil) == "coffee")
    precondition(
      Native.afterInsertion("book", in: "📘 draft!", range: CFRange(location: 3, length: 5))
        == "📘 book!")
    precondition(
      Native.afterInsertion("no", in: "📘", range: CFRange(location: 1, length: 0)) == nil)
    precondition(
      Native.afterInsertion("no", in: "old", range: CFRange(location: 0, length: 8)) == nil)
    precondition(LocalRequest.parse("type Hello, world!") == .type("Hello, world!"))
    precondition(LocalRequest.parse("type hello and press return") == nil)
    precondition(LocalRequest.parse("type play music with me") == (.type("play music with me")))
    precondition(LocalRequest.parse("Find Alice on this page") == .find("Alice"))
    precondition(
      QuickCommand.parts("Open TextEdit and make a new document and type Hello!") == [
        "Open TextEdit", "make a new document", "type Hello!",
      ])
    precondition(
      QuickCommand.parts("Type hello then click on the Play button") == [
        "Type hello", "click on the Play button",
      ])
    precondition(
      QuickCommand.parts("click Search and type Blue sky") == ["click Search", "type Blue sky"])
    precondition(QuickCommand.parts("Type \"hello then click Play\"").count == 1)
    precondition(QuickCommand.parts("search for eat and then click stories").count == 1)
    precondition(Voice.isQuietSegment(NSError(domain: "kAFAssistantErrorDomain", code: 1110)))
    precondition(!Voice.isQuietSegment(NSError(domain: "kAFAssistantErrorDomain", code: 1700)))
    precondition(LocalWhisper.singleTurn("Open Gmail. Open Gmail.") == "Open Gmail")
    precondition(LocalWhisper.singleTurn("Type yes. yes.") == "Type yes. yes.")
    precondition(LocalWhisper.requestText("Thank you.") == nil)
    precondition(LocalWhisper.requestText("Thank you. Open Gmail.") == "Thank you. Open Gmail.")
    var replyEcho = RecentReplySpeech("The first result matched your query.")
    replyEcho.expires = 12
    precondition(replyEcho.matches("first result matched your query", now: 11))
    precondition(!replyEcho.matches("Open the first result", now: 11))
    precondition(!replyEcho.matches("The first result matched your query", now: 13))
    precondition(Intent.requestedTab("Switch to my Gmail tab") == "Gmail")
    precondition(Intent.onlyTabToKeep("Keep my youtube tab open and close all the other tabs.") == "youtube")
    precondition(Intent.onlyTabToKeep("Close all tabs except the YouTube tab") == "YouTube")
    precondition(Intent.onlyTabToKeep("Don't close all tabs except YouTube") == nil)
    precondition(!LiveSpeech.complete("you"))
    precondition(Intent.requestedTab("Open Gmail in a new tab") == nil)
    precondition(Intent.requestedTab("Open Gmail in this tab") == nil)
    precondition(BrowserTabs.matches("Inbox (3) - Example - Gmail", name: "Gmail"))
    precondition(!BrowserTabs.matches("Gmail tutorial - YouTube", name: "Gmail"))
    precondition(SpokenStep("Open Gmail", startsTurn: true).independent)
    precondition(!SpokenStep("Open Gmail", startsTurn: false).independent)
    precondition(!SpokenStep("click Send", startsTurn: true).independent)
    precondition(SpokenStep("Scroll down", startsTurn: true).canStartAfterFailure)
    precondition(!SpokenStep("Scroll down", startsTurn: false).canStartAfterFailure)
    precondition(!SpokenStep("Then scroll down", startsTurn: true).canStartAfterFailure)
    precondition(SpokenStep.correction("Actually, scroll up") == "scroll up")
    let changing = Session()
    changing.listening = true
    changing.status = "Working"
    changing.speechQueue = [SpokenStep("Then scroll down", startsTurn: false)]
    changing.hear("Actually, scroll up", final: true)
    precondition(changing.speechQueue.map(\.command) == ["scroll up"])
    do {
      try changing.checkForDirectionChange()
      throw Problem("A spoken correction did not stop the old direction.")
    } catch is DirectionChanged {}
    changing.stop()
    precondition(ForegroundIntent.videoTitle("Open OpenAI Skydive video") == "OpenAI Skydive")
    precondition(ForegroundIntent.videoTitle("Play the first video") == nil)
    precondition(ForegroundIntent.videoTitle("Search Google for OpenAI Skydive video") == nil)
    let namedVideo = URL(string: "https://www.youtube.com/watch?v=PTuBIC_1tmc&feature=search")!
    precondition(ForegroundIntent.youtubeVideoID(namedVideo) == "PTuBIC_1tmc")
    precondition(ForegroundIntent.youtubeVideoID(URL(string: "https://youtube.com.example.org/watch?v=PTuBIC_1tmc")!) == nil)
    precondition(ForegroundIntent.videoTitleMatches("Meet OpenAI Skydive", requested: "OpenAI Skydive"))
    precondition(!ForegroundIntent.videoTitleMatches("OpenAI announcement", requested: "OpenAI Skydive"))
    var plans = LiveSpeech()
    precondition(
      plans.update("Open Gmail. Scroll down.", final: true) == ["Open Gmail", "Scroll down."])
    let rolling = Session()
    rolling.listening = true
    rolling.status = "Working"
    rolling.hear("Open browser and search", final: false, rolling: true)
    precondition(rolling.speechQueue.isEmpty)
    rolling.hear("Open browser and search for mac shortcuts", final: false, rolling: true)
    precondition(rolling.speechQueue.map(\.command) == ["Open browser"])
    rolling.hear("Open browser and search for mac shortcuts", final: true)
    precondition(rolling.speechQueue.map(\.command) == ["Open browser", "search for mac shortcuts"])
    rolling.stop()
    let voicePanel = Session()
    voicePanel.hear("Ignored", final: true)
    precondition(voicePanel.transcript.isEmpty && voicePanel.compact)
    voicePanel.listening = true
    precondition(voicePanel.showVoiceIndicator && voicePanel.micStatus == "Starting…")
    voicePanel.microphoneReady = true
    precondition(voicePanel.micStatus == "Listening")
    voicePanel.previewingVoice = true
    precondition(!voicePanel.showVoiceIndicator)
    voicePanel.previewingVoice = false
    let area = CGRect(x: -1440, y: 0, width: 1440, height: 860)
    let hud = VoiceIndicator.frame(in: area, avoiding: nil)
    let moved = VoiceIndicator.frame(in: area, avoiding: CGPoint(x: hud.midX, y: hud.midY))
    precondition(area.contains(hud) && area.contains(moved) && !hud.intersects(moved))
    voicePanel.hear("Open Music and", final: false)
    precondition(voicePanel.work == nil && voicePanel.lastRequest.isEmpty)
    voicePanel.hear("Put a note saying Test", final: true)
    precondition(voicePanel.listening && voicePanel.busy && voicePanel.compact)
    precondition(voicePanel.lastRequest == "Put a note saying Test")
    voicePanel.hear("Clear annotations", final: true)
    precondition(voicePanel.speechQueue.map(\.command) == ["Clear annotations"])
    voicePanel.toggleMicrophone()
    precondition(!voicePanel.listening && voicePanel.busy && voicePanel.speechQueue.count == 1)
    precondition(!voicePanel.showVoiceIndicator && !voicePanel.microphoneReady)
    voicePanel.stop()
    voicePanel.listening = true
    voicePanel.hear("Switch my", final: false)
    voicePanel.endListening()
    voicePanel.hear("Switch my tab", final: true)
    precondition(voicePanel.lastRequest == "Put a note saying Test" && !voicePanel.listening)
    voicePanel.stop()
    voicePanel.hear("Unexpected", final: true)
    precondition(voicePanel.compact && voicePanel.transcript.isEmpty)
    voicePanel.review = "Approve action"
    precondition(!voicePanel.compact)
    voicePanel.stop()
    let display = CGRect(x: 0, y: 0, width: 1710, height: 1107)
    let camera = NotchGeometry(
      display: display,
      left: CGRect(x: 0, y: 1073.5, width: 762.5, height: 33.5),
      right: CGRect(x: 947.5, y: 1073.5, width: 762.5, height: 33.5), menuHeight: 24)
    precondition(camera.gap == 185 && camera.frame.maxY == 1107 && camera.frame.minY == 1074)
    precondition(
      camera.frame.minX + camera.wing == 762.5 && camera.frame.maxX - camera.wing == 947.5)
    let flat = NotchGeometry(display: display, left: nil, right: nil, menuHeight: 24)
    precondition(
      flat.gap == 0 && flat.frame.midX == display.midX && flat.frame.maxY == display.maxY)
    let here = CGPoint(x: -100, y: 55)
    let there = CGPoint(x: 560, y: 340)
    precondition(Motion.arc(from: here, to: there, fraction: 0) == here)
    precondition(Motion.arc(from: here, to: there, fraction: 1) == there)
    precondition(QuickCommand.scroll("scroll") == "down")
    precondition(QuickCommand.scroll("scroll the reel") == "down")
    precondition(QuickCommand.scroll("previous reel") == "up")
    let plan = PostTask.parse(
      "Open viability and search for x.com and scroll down and like the first post about agents")
    precondition(plan?.browser == "Vivaldi" && plan?.topic == "agents")
    var reaction = Control(
      ref: "@post", label: "CheckBox 0 Likes. Like", point: nil, visible: true,
      post: "News about agents", pageURL: URL(string: "https://x.com/home"))
    precondition(plan?.matching([reaction]) == nil)
    reaction.pageURL = plan?.search
    precondition(plan?.matching([reaction])?.ref == "@post")
    reaction.post = "Sponsored\nNews about agents"
    precondition(plan?.matching([reaction]) == nil)
    precondition(plan?.search?.absoluteString == "https://x.com/search?q=agents&src=typed_query")
    precondition(PostTask.parse("Don't like the first post about agents") == nil)
    precondition(PostTask.parse("Search for like the first post about agents") == nil)
    precondition(PostTask.parse("Scroll and dont like the first post about agents") == nil)
    precondition(PostTask.parse("Scroll but never like the first post about agents") == nil)
    let article = Control.flatten([
      "role": "AXDocumentArticle",
      "children": [
        ["role": "AXStaticText", "value": "Post about agents"],
        ["role": "AXButton", "name": "1 Like. Like", "pressed": true],
      ],
    ])
    precondition(article.last?.post == "Post about agents" && article.last?.alreadyLiked == true)
    var progress = ScrollProgress()
    for i in 0...6 {
      precondition(
        progress.advance(
          [Control(ref: "a", label: "Post", point: CGPoint(x: 0, y: i))], direction: "down"))
    }
    for _ in 0..<3 { precondition(progress.advance(article, direction: "down")) }
    precondition(!progress.advance(article, direction: "down"))
    precondition(QuickCommand.parts("scroll and like this post") == ["scroll", "like this post"])
    precondition(FeedAction.parse("Like this post") == .like(.single))
    precondition(FeedAction.parse("Add a prompt: Blue sky!") == .prompt("Blue sky!"))
    precondition(FeedAction.parse("Add a prompt about the ocean") == nil)
    let checkbox = Control(
      ref: "@native:22", label: "CheckBox 62 Likes. Like", point: here, visible: true)
    let nextLike = Control(
      ref: "@native:23", label: "CheckBox 8 Likes. Like", point: there, visible: true)
    let feed = [checkbox, nextLike]
    let clickFirst = Step(kind: .click, target: 1, value: "")
    for phrase in [
      "Like the first post", "Like the top tweet", "Click the Like button on the first post",
      "Like the first visible post on screen",
    ] {
      guard let selection = FeedAction.parse(phrase)?.likeTarget, selection == .position(1),
        !clickFirst.needsReview(in: feed, app: "Vivaldi", strict: false, like: selection)
      else {
        throw Problem("Unexpected Like confirmation: " + phrase)
      }
    }
    precondition(LikeTarget.parse("Click the Like button") == .single)
    precondition(LikeTarget.parse("Like the second post") == .position(2))
    precondition(
      LikeTarget.finalAction(in: "Click Explore and like the first post") == .position(1))
    precondition(LikeTarget.finalAction(in: "Scroll and don't like this post") == nil)
    precondition(LikeTarget.finalAction(in: "Type scroll and like this post") == nil)
    precondition(LikeTarget.parse("I like this post") == nil)
    precondition(LikeTarget.parse("Unlike the first post") == nil)
    precondition(clickFirst.needsReview(in: feed, app: "Vivaldi", strict: true, like: .position(1)))
    precondition(
      clickFirst.needsReview(in: feed, app: "Vivaldi", strict: false, like: .position(2)))
    precondition(clickFirst.needsReview(in: feed, app: "Vivaldi", strict: false))
    precondition(
      clickFirst.needsReview(in: feed, app: "Terminal", strict: false, like: .position(1)))
    var checked = checkbox
    checked.selected = true
    precondition(
      clickFirst.needsReview(in: [checked], app: "Vivaldi", strict: false, like: .single))
    let like = Control(ref: "@web1:e1", label: "button Like", point: nil, visible: true)
    let hiddenLike = Control(ref: "@web1:e2", label: "button Like", point: nil, visible: false)
    precondition(FeedAction.like(.single).candidates([like, hiddenLike]) == [0])
    do {
      _ = try await FeedAction.like(.single).choose(
        [like, like], app: "Vivaldi", profile: Profile(.device))
      throw Problem("Ambiguous Like was allowed")
    } catch let error as Problem {
      guard error.message.contains("Several") else { throw error }
    }
    let button = Control(ref: "@e1", label: "Button Play", point: here)
    let hit = try QuickCommand.match("Please click on the play button", in: [button])
    precondition(hit?.kind == .click && hit?.target == 1)
    do {
      _ = try QuickCommand.match("Tap play", in: [button, button])
      throw Problem("Duplicate target was accepted")
    } catch let e as Problem {
      guard e.message.contains("More than one") else { throw e }
    }
    let typing = Step(kind: .type, target: 1, value: "Hello")
    let entry = try QuickCommand.match(
      "Type Hello, World! into the Search field",
      in: [
        Control(ref: "@native:1", label: "TextField Search", point: here),
        Control(ref: "@native:2", label: "Button Search", point: there),
      ])
    precondition(entry?.value == "Hello, World!" && entry?.target == 1 && entry?.kind == .type)
    let field = Control(
      ref: "@native:1", label: "TextArea Draft", point: here,
      native: AXUIElementCreateApplication(getpid()))
    precondition(!typing.needsReview(in: [field], app: "TextEdit", strict: false))
    precondition(typing.needsReview(in: [field], app: "Terminal", strict: false))
    precondition(typing.needsReview(in: [field], app: "TextEdit", strict: true))
    print("Local chains, voice timing, motion, ambiguity and review checks passed")
    let key = try Native.key("cmd+shift+t")
    precondition(key.0 == 17 && key.1.contains(.maskCommand) && key.1.contains(.maskShift))
    precondition((try? Native.key("bogus+g")) == nil)
    let passive = Session()
    passive.refreshPermissions()
    precondition(!passive.accessNeeded && !passive.screenSetup)
    precondition(WindowInput.observationOnly("what is on my screen"))
    precondition(!WindowInput.observationOnly("click play"))
    let thumbnailQuestion = "Which of these YouTube thumbnails has someone holding a bag?"
    precondition(WindowInput.visualQuestion(thumbnailQuestion))
    precondition(!WindowInput.visualQuestion("What is a YouTube thumbnail?"))
    precondition(!WindowInput.visualQuestion("Click the first thumbnail"))
    let visualSession = Session()
    let visualProfile = Profile(.claude)
    precondition(visualProfile.supportsWindowImages && !visualProfile.sendsDisplay)
    do {
      _ = try await visualSession.answerVisualQuestion(thumbnailQuestion, profile: visualProfile, dictated: true)
      throw Problem("A visual question ran without selecting a window.")
    } catch {
      guard let capture = visualSession.visualQuestionToShare, capture.query == thumbnailQuestion,
        capture.profile == visualProfile.id, capture.dictated
      else { throw error }
    }
    var photo = Profile(.claude)
    precondition(!photo.sendsDisplay)
    photo.vision = true
    precondition(photo.sendsDisplay)
    photo.provider = .api
    precondition(!photo.sendsDisplay)
    print("Passive permission checks, native shortcuts and opt-in image routing passed")
    print("Focused typing and Find commands passed")
    print("Settings URLs and missing-control handling passed")
    let fixture = Text("System Settings").font(.system(size: 34)).foregroundStyle(.black).padding(
      22
    ).background(.white)
    let renderer = ImageRenderer(content: fixture)
    renderer.scale = 2
    let pixels = renderer.cgImage!
    let words = try await Desktop.recognize(pixels)
    guard words.contains(where: { $0.label.localizedCaseInsensitiveContains("Settings") }) else {
      throw Problem("Local text recognition failed")
    }
    let jpg = try Attachment(image: pixels, name: "Fixture", lines: []).jpeg()
    let msg = try Profile.imageMessage("Describe this window", jpg)
    let record = try JSONSerialization.jsonObject(with: Data(msg.utf8)) as? Object
    let message = record?["message"] as? Object
    let content = message?["content"] as? [Object]
    let imageSource = content?.first?["source"] as? Object
    precondition(
      imageSource?["media_type"] as? String == "image/jpeg"
        && content?.last?["text"] as? String == "Describe this window")
    let sampleReply = try JSONSerialization.data(withJSONObject: [
      "type": "result", "result": #"{"kind":"answer","target":0,"value":"System Settings"}"#,
    ])
    let answer = try Profile.parseOutput(sampleReply, from: .claude)
    precondition(answer.value == "System Settings")
    print("Window OCR and Claude image message fixtures passed")
    for q in [
      "Browser", "My browser", "Web browser", "Open browser", "Open my web browser",
      "Please launch the default browser.",
      "Switch to my browser", "open the internet browser",
    ] {
      precondition(Intent.asksForDefaultBrowser(q))
      if let handler = Desktop.defaultBrowser {
        guard case .app(let name) = Intent.resolve(q, using: "Safari"),
          Desktop.findApp(name) == handler, Step.quick(q)?.value == name
        else { throw Problem("Incorrect default browser routing for " + q) }
      }
    }
    precondition(!Intent.asksForDefaultBrowser("open Vivaldi browser"))
    precondition(!Intent.asksForDefaultBrowser("what is a browser"))
    for phrase in [
      "Hair open x.com", "Here, open X dot com", "Hear open X com.", "Right here, go to x.com",
      "In this tab, please open x.com", "Open x.com hair", "Please open x.com hear",
      "Open x.com here", "open X dot com in this tab", "go to x.com right here",
      "open X.com in the current tab", "Open x . com in the same tab",
    ] {
      guard case .web(let url, "Vivaldi") = Intent.resolve(phrase, using: "Vivaldi"),
        url.host?.lowercased() == "x.com", Intent.navigation(phrase).tab == .current
      else { throw Problem("Wrong same-tab routing for " + phrase) }
    }
    for phrase in [
      "Open browser and open x.com there", "open x.com in a separate tab",
      "Hair open x.com in a new tab",
      "open x.com in a new tab", "open x.com there", "open Vivaldi and open x.com there",
    ] {
      if Desktop.defaultBrowser == nil && phrase.hasPrefix("Open browser") { continue }
      guard case .web(let url, _) = Intent.resolve(phrase, using: "Vivaldi"),
        url.host == "x.com", Intent.navigation(phrase).tab != .current
      else { throw Problem("Wrong browser navigation for " + phrase) }
    }
    precondition(
      Intent.navigation("search for restaurants here").text == "search for restaurants here")
    precondition(Intent.navigation("google.com here").tab == .current)
    precondition(Intent.navigation("type x.com here").tab == .automatic)
    precondition(
      Intent.navigation("Search for open x.com hair").text == "Search for open x.com hair")
    precondition(Intent.navigation("Type open x.com here").tab == .automatic)
    precondition(Intent.navigation("Here open x.com in a new tab").tab == .new)
    precondition(Intent.navigation("Hair open notes").tab == .automatic)
    precondition(Intent.resolve("Hair open notes") == nil)
    precondition(Intent.resolve("Here do not open x.com") == nil)
    precondition(Intent.resolve("Hair open javascript:alert(1)") == nil)
    precondition(LocalRequest.parse("type Hair open x.com") == .type("Hair open x.com"))
    guard case .web(let search, _) = Intent.resolve("Search for hair open x.com"),
      search.host == "www.google.com",
      URLComponents(url: search, resolvingAgainstBaseURL: false)?.queryItems?.first?.value
        == "hair open x.com"
    else { throw Problem("A search term was mistaken for a tab command.") }
    guard
      case .web(let site, "Safari") = Intent.resolve(
        "Here open github.com in Safari", using: "Vivaldi"),
      site.host == "github.com"
    else { throw Problem("Lost explicit browser") }
    precondition(Intent.resolve("Open javascript:alert(1) here") == nil)
    precondition(
      Step(kind: .press, target: 0, value: "return").needsReview(
        in: [], app: "Vivaldi", strict: false))
    for phrase in [
      "Search Taare in Spotify", "serach Taare i spotify", "Search for Taare on Spotify",
      "In Spotify, search Taare", "Spotify search Taare", "search Spotify for Taare",
      "Open Spotify and search for Taare",
      "Search in Spotify for Taare", "Look up Taare in Spot ify",
    ] {
      guard
        case .appSearch("Spotify", "Taare") = Intent.resolve(
          phrase, using: "Vivaldi", active: "Vivaldi")
      else {
        throw Problem("Lost the named search destination in " + phrase)
      }
    }
    guard case .appSearch("Spotify", "Taare") = Intent.resolve("Search Taare", active: "Spotify"),
      case .appSearch("Finder", "Taare") = Intent.resolve(
        "Search for Taare in Finder", active: "Spotify"),
      case .unknownSearch("MissingTool") = Intent.resolve(
        "Search Taare in MissingTool", active: "Spotify"),
      case .web(let webSearch, _) = Intent.resolve("Search the web for Taare", active: "Spotify"),
      webSearch.host == "www.google.com",
      case .web(let yt, _) = Intent.resolve("Search for Taare on YouTube", active: "Spotify"),
      yt.host == "www.youtube.com",
      AppSearch.spotifyURI("A & B / C")?.absoluteString == "spotify:search:A%20%26%20B%20%2F%20C",
      Intent.resolve("Type Search Taare in Spotify", active: "Spotify") == nil
    else { throw Problem("Search routing ignored a destination") }
    guard
      case .web(let nested, "Vivaldi") = Intent.resolve(
        "Open Vivaldi and search Taare on YouTube", active: "Spotify"),
      nested.host == "www.youtube.com",
      case .appSearch("Spotify", "Taare") = Intent.resolve(
        "Search Taare in this app", active: "Spotify"),
      LocalRequest.parse("Search Taare in this app") == nil
    else { throw Problem("Lost explicit site or active application.") }
    precondition(QuickCommand.incomplete("Search Taare in"))
    precondition(QuickCommand.incomplete("Search Taare i"))
    precondition(
      Intent.searchChain("Search Taare in Spotify and play the first song", active: "Safari")?.words
        == "Taare")
    precondition(
      Intent.searchChain("Search Taare in Spotify and play the first song", active: "Safari")?.next
        == "play the first song")
    precondition(Intent.scopedAction("In Finder, click Search")?.command == "click Search")
    precondition(Intent.scopedAction("Scroll down in Finder")?.app == "Finder")
    precondition(Intent.scopedAction("Type search in Finder") == nil)
    let stateFixture = WorkspaceContext(
      active: "Spotify", running: ["Spotify", "Private App"],
      windows: [
        .init(pid: 1, app: "Spotify", title: "Taare", visible: true),
        .init(pid: 2, app: "Private App", title: "Budget file", visible: false),
      ], focus: "AXComboBox")
    precondition(WorkspaceContext.Request.parse("What windows are open?") == .windows)
    precondition(WorkspaceContext.Request.parse("Which apps are running?") == .apps)
    precondition(
      WorkspaceContext.Request.parse("Switch to the window called Taare") == .switchWindow("taare"))
    precondition(stateFixture.describe(.front).contains("Taare"))
    precondition(stateFixture.describe(.windows).contains("Budget file"))
    let external = stateFixture.summary(for: "Click Search", local: false)
    precondition(
      !external.contains("Private App") && !external.contains("Budget file")
        && external.contains("AXComboBox"))
    print("App-aware search, foreground context and local window questions passed")
    print("Default browser and URL placement routing passed")
    for q in [
      "Open Vivaldi", "open viv aldi", "open vivaldy browser",
      "hey could you please open Vivaldi for me?", "switch to Vivaldi", "Vivaldi", "open Vi Valdi.",
      "launch the Vivaldi app", "please pull up Vivaldi",
    ] {
      guard case .app("Vivaldi") = Intent.resolve(q) else { throw Problem("Incorrect app: " + q) }
    }
    for (q, host) in [
      ("open youtube in vivaldi", "www.youtube.com"),
      ("Open Vivaldi and search for mac shortcuts", "www.google.com"),
      ("Vivaldi, open github.com", "github.com"),
      ("open Vivaldi and go to YouTube", "www.youtube.com"),
      ("search cats on youtube in Vivaldi", "www.youtube.com"),
      ("in Vivaldi open gmail", "mail.google.com"),
    ] {
      guard case .web(let url, "Vivaldi") = Intent.resolve(q, using: "Safari"), url.host == host
      else { throw Problem("Incorrect browser: " + q) }
    }
    guard
      case .web(let url, "Vivaldi") = Intent.resolve(
        "hey open you tube and search for mac app tutorials", using: "Vivaldi"),
      url.host == "www.youtube.com", url.query?.contains("mac%20app%20tutorials") == true,
      case .web(_, "Safari") = Intent.resolve("open youtube in Safari", using: "Vivaldi"),
      case .app("Calculator") = Intent.resolve("please open calc for me"),
      case .folder(let folder) = Intent.resolve("open my downloads folder please"),
      folder.lastPathComponent == "Downloads",
      case .web(_, nil) = Intent.resolve("can you pull up github.com"),
      Intent.resolve("what is a browser") == nil, Intent.resolve("open /bin/sh") == nil
    else { throw Problem("Follow-up, folder or web regression") }
    print("Direct command and browser routing checks passed")
    let sample: Object = [
      "role": "window",
      "children": [
        [
          "role": "button", "name": "Play", "ref_id": "@s1:e2",
          "bounds": ["x": 15, "y": 10, "width": 30, "height": 14],
        ], ["role": "password", "value": "private"],
      ],
    ]
    let bytes = try JSONSerialization.data(withJSONObject: sample)
    let controls = Control.flatten(try JSONSerialization.jsonObject(with: bytes) as! Object)
    precondition(controls.count == 1 && controls[0].point == CGPoint(x: 30, y: 17))
    let item = try Profile.decode(Data("{\"kind\":\"click\",\"target\":1,\"value\":\"\"}".utf8))
    precondition(!item.needsReview(in: controls, app: "Music", strict: false))
    precondition(item.needsReview(in: controls, app: "Music", strict: true))
    for label in ["Send", "Delete", "Buy now", "Allow access", "Share with others", "Post reply"] {
      precondition(
        item.needsReview(
          in: [Control(ref: "@s1:e1", label: "button " + label, point: nil)], app: "Vivaldi",
          strict: false))
    }
    let action = try item.action(controls, app: "Test", vision: false)
    precondition(action.1 == ["click", "@s1:e2"])
    precondition((try? item.action([], app: "Test", vision: false)) == nil)
    precondition(Step.quick("Open Calculator")?.value == "Calculator")
    precondition(Step.quick("Open /bin/sh") == nil)
    precondition(
      (try? Step(kind: .press, target: 0, value: "--force").action([], app: "Test", vision: false))
        == nil)
    let scroll = try Step(kind: .scroll, target: 1, value: "down").action(
      controls, app: "Test", vision: false)
    precondition(scroll.1 == ["scroll", "@s1:e2", "--direction", "down"])
    let reply = String(decoding: try JSONEncoder().encode(item), as: UTF8.self)
    let agy = try JSONSerialization.data(
      withJSONObject: ["event": "result", "result": ["response": reply]] as Object)
    let opencode = try JSONSerialization.data(
      withJSONObject: ["type": "text", "part": ["text": reply]] as Object)
    for (provider, data) in [
      (Provider.agy, agy), (.opencode, opencode), (.claude, Data(reply.utf8)),
      (.codex, Data(reply.utf8)),
    ] {
      let parsed = try Profile.parseOutput(data, from: provider)
      precondition(parsed.kind == .click && parsed.target == 1)
    }
    print("CLI response fixtures passed")
    var api = Profile(.api)
    if let url = ProcessInfo.processInfo.environment["OPENSKYDIVE_TEST_LOCAL_API"],
      url.hasPrefix("http://127.0.0.1:")
    {
      api.endpoint = url
      api.model = "test"
      let reply = try await Planner.next(
        query: "Click Play", history: [], app: "Test", controls: controls, profile: api)
      precondition(reply.kind == .click && reply.target == 1)
      print("Loopback chat completion passed")
      if FileManager.default.fileExists(atPath: "/Applications/Vivaldi.app") {
        try await testFeed(profile: api, endpoint: url)
      }
    }
    api.endpoint = "http://example.com"
    precondition((try? api.base()) == nil)
    for p in Provider.allCases where p.cli != nil {
      print(p.rawValue, p.executable == nil ? "missing" : "detected")
    }
    let state = try await Desktop.call(["permissions"])
    print("Vercel helper:", (state["accessibility"] as? Object)?["state"] ?? "unknown")
    if let ollama = try? await Profile(.ollama).models() {
      print("Ollama model list:", ollama.count)
    }
    if SystemLanguageModel.default.isAvailable {
      let result = try await Planner.next(
        query: "Where is the Play button? Point to it.", history: [], app: "Music",
        controls: controls, profile: Profile(.device))
      print("On-device model:", result.kind, result.target, result.value)
      guard result.kind == .point && result.target == 1 else {
        throw Problem("Expected point at 1")
      }
    }
    for query in [
      "open calculator and enter 50 divided by 2", "50 ÷ 2 in Calculator",
      "divide 50 by 2 using calculator", "calculate 50 / 2 in the calculator",
    ] {
      guard let calc = Calculation(query, active: false), calc.result == "25", calc.requestedApp,
        calc.expression == "50/2"
      else { throw Problem("Calculation failed: " + query) }
    }
    let voiceFile = FileManager.default.temporaryDirectory.appendingPathComponent(
      UUID().uuidString + ".aiff")
    defer { try? FileManager.default.removeItem(at: voiceFile) }
    _ = try await Child().run(
      URL(fileURLWithPath: "/usr/bin/say"), ["-o", voiceFile.path],
      input: Session.spokenText("50 ÷ 2 = 25"))
    let size = try Data(contentsOf: voiceFile).count
    precondition(size > 10000)
    print("Calculator parsing and offline speech passed", size)
    if ProcessInfo.processInfo.environment["OPENSKYDIVE_TEST_SWOOPLET"] == "1" {
      let items = [
        Control(ref: "@home", label: "link Home", point: nil, visible: true),
        Control(ref: "@alerts", label: "button Notifications", point: nil, visible: true),
      ]
      let step = try await Swooplet.shared.plan(query: "Click Notifications", controls: items, screenshot: false)
      guard step?.kind == .click, step?.target == 2 else {
        throw Problem("Swooplet did not select Notifications from the local control list.")
      }
      let reply = try await Swooplet.shared.chat("What is 4 plus 4? Answer in one short sentence.")
      guard reply.contains("8") || reply.localizedCaseInsensitiveContains("eight") else {
        throw Problem("Unexpected local chat answer.")
      }
      print("Swooplet selected a live control ID and answered a text question locally.")
      Swooplet.shared.stop()
    }
    print("Checks passed")
  }
}
