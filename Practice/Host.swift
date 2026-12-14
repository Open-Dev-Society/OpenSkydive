import AppKit
import WebKit

@main @MainActor
final class ChessPractice: NSObject, NSApplicationDelegate, WKScriptMessageHandlerWithReply,
  WKNavigationDelegate
{
  var window: NSWindow!
  var web: WKWebView!
  let test = CommandLine.arguments.contains("--self-test")
  let profile: Profile? = {
    guard
      let prefs = UserDefaults.standard.persistentDomain(forName: "org.opendevsociety.openskydive"),
      let saved = prefs["profiles"] as? Data,
      let list = try? JSONDecoder().decode([Profile].self, from: saved),
      var current = list.first(where: { $0.id.uuidString == prefs["active"] as? String })
    else { return nil }
    current.vision = false
    return current
  }()
  var request: Task<Void, Never>?
  static func main() {
    signal(SIGPIPE, SIG_IGN)
    let app = NSApplication.shared
    let controller = ChessPractice()
    app.delegate = controller
    app.setActivationPolicy(controller.test ? .accessory : .regular)
    withExtendedLifetime(controller) { app.run() }
  }
  func applicationDidFinishLaunching(_ notification: Notification) {
    let config = WKWebViewConfiguration()
    config.websiteDataStore = .nonPersistent()
    config.userContentController.addScriptMessageHandler(
      self, contentWorld: .page, name: "practice")
    let size = NSSize(width: 1000, height: 720)
    window = NSWindow(
      contentRect: NSRect(origin: .zero, size: size),
      styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false
    )
    window.title = "Chess Practice — OpenSkydive"
    window.appearance = NSAppearance(named: .darkAqua)
    window.minSize = NSSize(width: 765, height: 592)
    window.isReleasedWhenClosed = false
    window.center()
    web = WKWebView(frame: NSRect(origin: .zero, size: size), configuration: config)
    web.navigationDelegate = self
    window.contentView = web
    if !test {
      let menu = NSMenu()
      let main = menu.addItem(withTitle: "Chess Practice", action: nil, keyEquivalent: "")
      main.submenu = NSMenu()
      main.submenu?.addItem(
        withTitle: "Quit Chess Practice", action: #selector(NSApplication.terminate(_:)),
        keyEquivalent: "q")
      let edit = menu.addItem(withTitle: "Edit", action: nil, keyEquivalent: "")
      edit.submenu = NSMenu(title: "Edit")
      for (title, key) in [("Cut", "x"), ("Copy", "c"), ("Paste", "v"), ("Select All", "a")] {
        edit.submenu?.addItem(
          withTitle: title,
          action: NSSelectorFromString(
            title.prefix(1).lowercased() + title.dropFirst().replacingOccurrences(of: " ", with: "")
              + ":"), keyEquivalent: key)
      }
      NSApp.mainMenu = menu
      window.makeKeyAndOrderFront(nil)
      NSApp.activate(ignoringOtherApps: true)
    } else {
      DispatchQueue.main.asyncAfter(deadline: .now() + 25) {
        print("Practice test timeout")
        exit(1)
      }
      window.orderBack(nil)
    }
    let url = Bundle.main.url(forResource: "board", withExtension: "html")!
    web.loadFileURL(url, allowingReadAccessTo: url.deletingLastPathComponent())
  }
  func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
  func applicationWillTerminate(_ n: Notification) { request?.cancel() }
  func webView(
    _ view: WKWebView, decidePolicyFor action: WKNavigationAction,
    decisionHandler: @escaping (WKNavigationActionPolicy) -> Void
  ) {
    decisionHandler(
      action.request.url == Bundle.main.url(forResource: "board", withExtension: "html")
        && action.targetFrame?.isMainFrame == true ? .allow : .cancel)
  }
  func userContentController(
    _ userContentController: WKUserContentController, didReceive message: WKScriptMessage,
    replyHandler reply: @escaping @MainActor (Any?, String?) -> Void
  ) {
    guard message.frameInfo.isMainFrame, let body = message.body as? Object,
      let op = body["op"] as? String
    else {
      reply(nil, "Invalid input")
      return
    }
    switch op {
    case "init":
      reply(
        [
          "name": test ? "Fixture" : profile?.title ?? "",
          "memory": test ? "{}" : UserDefaults.standard.string(forKey: "lines") ?? "{}",
          "test": test,
        ] as Object, nil)
    case "save":
      guard let json = body["memory"] as? String, json.utf8.count < 500000 else {
        reply(nil, "Memory limit reached.")
        return
      }
      if !test { UserDefaults.standard.set(json, forKey: "lines") }
      reply(true, nil)
    case "cancel":
      request?.cancel()
      reply(true, nil)
    case "move":
      guard let fen = body["fen"] as? String,
        fen.range(
          of: #"^[prnbqkPRNBQK1-8/]+ [wb] [KQkq-]+ [a-h1-8-]+ [0-9]+ [0-9]+$"#,
          options: .regularExpression) != nil,
        let moves = body["moves"] as? [String], (1...230).contains(moves.count),
        moves.allSatisfy({
          $0.range(of: #"^[a-h][1-8][a-h][1-8][qrbn]?$"#, options: .regularExpression) != nil
        })
      else {
        reply(nil, "Bad position")
        return
      }
      if test {
        reply(moves.contains("e7e5") ? "e7e5" : moves[0], nil)
        return
      }
      guard let profile else {
        reply(nil, "Choose an AI in OpenSkydive, then reopen Chess Practice.")
        return
      }
      request?.cancel()
      request = Task {
        do {
          let input = """
            You are the opponent in a private, unrated chess practice game inside OpenSkydive. Pick a strong legal move for the side to move. Reply with exactly one UCI move from the list, no punctuation or explanation. The app applies it locally.
            FEN: \(fen)
            Legal choices: \(moves.joined(separator:" "))
            """
          let result = try await Planner.chat(query: input, profile: profile).trimmingCharacters(
            in: .whitespacesAndNewlines
          ).lowercased()
          try Task.checkCancellation()
          guard moves.contains(result) else {
            reply(nil, "The AI did not return a legal move.")
            return
          }
          reply(result, nil)
        } catch { reply(nil, String(error.localizedDescription.prefix(140))) }
      }
    case "verified" where test:
      reply(true, nil)
      let passed = body["ok"] as? Bool == true
      print("Chess practice", body["message"] as? String ?? "")
      web.takeSnapshot(with: nil) { image, error in
        if let data = image?.tiffRepresentation,
          let png = NSBitmapImageRep(data: data)?.representation(using: .png, properties: [:])
        {
          try? png.write(to: URL(fileURLWithPath: CommandLine.arguments.last!))
        }
        exit(passed ? 0 : 1)
      }
    default: reply(nil, "Unknown operation")
    }
  }
}
