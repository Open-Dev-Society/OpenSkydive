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
    s.listening = true
    s.expanded = false
    s.level = 0.3
    func snapshot(_ file: String) {
      let panel = PanelView(s: s, resize: { _ in }, drag: { _, _ in })
      let view = panel.frame(width: 450, height: s.accessNeeded ? 365 : 210).background(
        LinearGradient(
          colors: [Color.cyan, Color.pink.opacity(0.45), Color.orange], startPoint: .topLeading,
          endPoint: .bottomTrailing)
      ).background(.white)
      let host = NSHostingView(rootView: view)
      host.frame = CGRect(x: 0, y: 0, width: 450, height: s.accessNeeded ? 365 : 210)
      host.layoutSubtreeIfNeeded()
      let bitmap = host.bitmapImageRepForCachingDisplay(in: host.bounds)!
      host.cacheDisplay(in: host.bounds, to: bitmap)
      try! bitmap.representation(using: .png, properties: [:])!.write(
        to: URL(fileURLWithPath: path + "/" + file + ".png"))
    }
    snapshot("listening")
    s.listening = false
    s.expanded = true
    snapshot("typing")
    s.accessNeeded = true
    s.permissions = AccessState(read: false, input: false)
    snapshot("access")
    s.accessNeeded = false
    let view = Text("OpenSkydive Settings").font(.largeTitle).padding(18).background(.white)
      .foregroundStyle(.black)
    s.attachment = Attachment(
      image: ImageRenderer(content: view).cgImage!, name: "System Settings",
      lines: ["OpenSkydive Settings"])
    snapshot("share")
  }
  static func run() async throws {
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
    for example in [
      "play with me", "start chess practice", "play chess against me", "play chess",
      "practice a 3 minute match on chess.com", "let’s play chess",
    ] {
      guard LocalRequest.parse(example) == .practice else {
        throw Problem("Practice routing failed for " + example)
      }
    }
    precondition(LocalRequest.parse("prepare a 3 minute game on chess.com") == nil)
    precondition(LocalRequest.parse("type Hello, world!") == .type("Hello, world!"))
    precondition(LocalRequest.parse("type hello and press return") == nil)
    precondition(LocalRequest.parse("type play chess with me") == (.type("play chess with me")))
    precondition(LocalRequest.parse("Find Alice on this page") == .find("Alice"))
    let key = try Native.key("cmd+shift+t")
    precondition(key.0 == 17 && key.1.contains(.maskCommand) && key.1.contains(.maskShift))
    precondition((try? Native.key("bogus+g")) == nil)
    let passive = Session()
    passive.refreshPermissions()
    precondition(!passive.accessNeeded && !passive.screenSetup)
    precondition(WindowInput.observationOnly("what is on my screen"))
    precondition(!WindowInput.observationOnly("click play"))
    var photo = Profile(.claude)
    precondition(!photo.sendsDisplay)
    photo.vision = true
    precondition(photo.sendsDisplay)
    photo.provider = .api
    precondition(!photo.sendsDisplay)
    print("Passive permission checks, native shortcuts and opt-in image routing passed")
    print("Focused typing, Find and unrated chess commands passed")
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
    print("Checks passed")
  }
}
