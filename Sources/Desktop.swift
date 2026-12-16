import AppKit
import ScreenCaptureKit
import Vision

struct Problem: LocalizedError {
  let message: String
  init(_ message: String) { self.message = message }
  var errorDescription: String? { message }
}

typealias Object = [String: Any]

/// Keep the model outside the command boundary. All executable names and arguments
/// are selected here or in the action switch, never interpolated into a shell.
final class Child: @unchecked Sendable {
  private let task = Process()
  private let lock = NSLock()
  private var stopped = false

  func cancel() {
    lock.lock()
    defer { lock.unlock() }
    stopped = true
    if task.isRunning { task.terminate() }
  }

  func run(
    _ url: URL, _ args: [String], input: String? = nil, directory: URL? = nil, timeout: Double = 12
  ) async throws -> Data {
    try await withTaskCancellationHandler {
      try await withCheckedThrowingContinuation { continuation in
        DispatchQueue.global(qos: .userInitiated).async { [self] in
          let out = Pipe()
          let source = Pipe()
          task.executableURL = url
          task.arguments = args
          task.currentDirectoryURL = directory
          task.standardInput = source
          task.standardOutput = out
          task.standardError = FileHandle.nullDevice
          var env = ProcessInfo.processInfo.environment
          env["AGENT_DESKTOP_HOME"] =
            NSHomeDirectory() + "/Library/Application Support/OpenSkydive/Desktop"
          env["PATH"] = "/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin"
          task.environment = env
          do {
            lock.lock()
            do {
              guard !stopped else { throw CancellationError() }
              try task.run()
            } catch {
              lock.unlock()
              throw error
            }
            lock.unlock()
            DispatchQueue.global().asyncAfter(deadline: .now() + timeout) { [weak self] in
              self?.cancel()
            }
            if let input { try? source.fileHandleForWriting.write(contentsOf: Data(input.utf8)) }
            source.fileHandleForWriting.closeFile()
            let bytes = out.fileHandleForReading.readDataToEndOfFile()
            task.waitUntilExit()
            lock.lock()
            let cancelled = stopped
            lock.unlock()
            if cancelled { throw Problem("The operation stopped or timed out.") }
            if bytes.isEmpty && task.terminationStatus != 0 {
              throw Problem("The helper failed. Check its installation and sign-in.")
            }
            continuation.resume(returning: bytes)
          } catch { continuation.resume(throwing: error) }
        }
      }
    } onCancel: {
      self.cancel()
    }
  }
}

struct Control {
  var ref: String
  var label: String
  var point: CGPoint?
  var native: AXUIElement? = nil
  var visible: Bool? = nil
  var selected = false
  var video = false
  var post: String? = nil
  var pageURL: URL? = nil
  var searchField = false
  var bounds: CGRect?
  var enabled = true
  var section = ""
  var row: InterfaceRow?
  var focused = false
  var inBrowserPage = false

  static func attachPost(to items: inout [Control], from start: Int) {
    let range = start..<items.count
    let reactions = range.filter { items[$0].isReaction }
    guard reactions.count == 1, let i = reactions.first, items[i].post == nil else { return }
    let text = items[range].filter {
      !["button", "link", "time", "checkbox", "togglebutton"].contains($0.role)
    }
    .map { String($0.label.drop(while: { $0 != " " }).dropFirst()) }
    .filter { !$0.isEmpty }.joined(separator: "\n")
    if !text.isEmpty { items[i].post = String(text.prefix(3000)) }
  }

  static func flatten(_ tree: Object, vivaldi: Bool = false) -> [Control] {
    var items = [Control]()
    func visit(
      _ node: Object, section: String = "", inBrowserPage: Bool = false,
      hasWebAreaAncestor: Bool = false
    ) {
      guard items.count < 500 else { return }
      let role = node["role"] as? String ?? ""
      if role.lowercased().contains("secure") || role.lowercased().contains("password") { return }
      let ref = node["ref_id"] as? String ?? node["ref"] as? String ?? ""
      let words = ["name", "title", "value", "description", "label"].compactMap {
        node[$0] as? String
      }.filter { !$0.isEmpty }
      var point: CGPoint?
      var bounds: CGRect?
      if let b = node["bounds"] as? [String: Double], let x = b["x"], let y = b["y"] {
        bounds = CGRect(x: x, y: y, width: b["width"] ?? 0, height: b["height"] ?? 0)
        point = CGPoint(x: x + (b["width"] ?? 0) / 2, y: y + (b["height"] ?? 0) / 2)
      }
      let start = items.count
      if !ref.isEmpty || !words.isEmpty {
        let name = String(words.joined(separator: " ").prefix(280))
        items.append(
          Control(
            ref: ref, label: "\(role) \(name)", point: point,
            selected: node["pressed"] as? Bool == true || node["selected"] as? Bool == true,
            bounds: bounds, enabled: node["enabled"] as? Bool != false, section: section,
            focused: node["focused"] as? Bool == true, inBrowserPage: inBrowserPage))
      }
      let context = InterfaceMap.section(role: role, name: words.first ?? "", parent: section)
      let isWebArea = WindowInput.isBrowserPageRole(role)
      // Vivaldi wraps its own toolbar and tab strip in the outer web area.
      let childrenInPage = inBrowserPage || (isWebArea && (!vivaldi || hasWebAreaAncestor))
      for child in node["children"] as? [Object] ?? [] {
        visit(
          child, section: context, inBrowserPage: childrenInPage,
          hasWebAreaAncestor: hasWebAreaAncestor || isWebArea)
      }
      if InterfaceMap.isRow(role) {
        InterfaceMap.group(&items, from: start, title: words.first ?? "")
      }
      if [role, node["role_description"] as? String, node["subrole"] as? String].contains(where: {
        ["article", "axarticle", "axdocumentarticle"].contains($0?.lowercased() ?? "")
      }) {
        attachPost(to: &items, from: start)
      }
    }
    visit(tree)
    return items
  }
}

enum Desktop {
  static let helper = Bundle.main.bundleURL.appendingPathComponent("Contents/MacOS/agent-desktop")
  // Let the helper validate its own snapshot reference and choose a single
  // delivery method. Never repeat an action after an ambiguous result.
  static func pointerArguments(_ args: [String], target: Control, window: CGRect) -> [String] {
    guard let verb = args.first, ["click", "right-click", "scroll"].contains(verb),
      args.count > 1, args[1] == target.ref, target.ref.hasPrefix("@"),
      !target.ref.hasPrefix("@native:"), target.enabled, target.visible != false,
      let bounds = target.bounds, !bounds.isEmpty, let point = target.point,
      bounds.contains(point), window.contains(point)
    else { return args }
    return ["--headed"] + args
  }

  static func call(_ args: [String], input: String? = nil) async throws -> Object {
    try Task.checkCancellation()
    let result = try await Child().run(helper, args, input: input)
    try Task.checkCancellation()
    let dict = try JSONSerialization.jsonObject(with: result) as? Object
    guard dict?["ok"] as? Bool == true, let data = dict?["data"] as? Object else {
      let error = dict?["error"] as? Object
      if error?["code"] as? String == "PERM_DENIED" {
        throw Problem("Allow OpenSkydive in Device Control and Data Access, then try again.")
      }
      let message = error?["message"] as? String ?? "Desktop control failed."
      if error?["code"] as? String == "TARGET_NOT_ACTIONABLE"
        || message.hasPrefix("Target is not actionable")
        || message.contains("physical fallback is denied")
      {
        throw Problem("I couldn’t use that control. Try naming the visible button or field.")
      }
      throw Problem(message)
    }
    return data
  }

  static func helperGranted() async -> Bool {
    guard let permissions = try? await call(["permissions"]) else { return false }
    return (permissions["accessibility"] as? Object)?["state"] as? String == "granted"
  }

  static func observe(_ app: String) async throws -> [Control] {
    var args = [
      "snapshot", "--app", app, "--compact", "--include-bounds", "--max-depth", "40",
      "--timeout-ms", "5000",
    ]
    if Intent.browser(app) != nil { args += ["--force-electron-a11y"] }
    let data = try await call(args)
    guard let tree = data["tree"] as? Object else {
      throw Problem("No accessible window in \(app).")
    }
    return Control.flatten(tree, vivaldi: app == "Vivaldi")
  }

  // Ask Launch Services which app handles HTTPS. This only looks up the handler.
  static var defaultBrowser: URL? {
    NSWorkspace.shared.urlForApplication(toOpen: URL(string: "https://example.com/")!)
  }

  static func findApp(_ name: String) -> URL? {
    let key = name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    guard !key.isEmpty, !key.contains("/") else { return nil }
    if let browser = defaultBrowser,
      browser.deletingPathExtension().lastPathComponent.lowercased() == key
    {
      return browser
    }
    if let url = NSWorkspace.shared.runningApplications.first(where: {
      $0.activationPolicy == .regular && $0.localizedName?.lowercased() == key
    })?.bundleURL {
      return url
    }
    for folder in [
      "/Applications", "/System/Applications", "/System/Applications/Utilities",
      "/System/Library/CoreServices", NSHomeDirectory() + "/Applications",
    ] {
      let url = URL(fileURLWithPath: folder)
      // On the usual case-insensitive volume this avoids listing every app
      // for each spoken clause. Resolve the actual name for later comparisons.
      let exact = url.appendingPathComponent(key + ".app")
      if let filename = try? exact.resourceValues(forKeys: [.nameKey]).name,
        filename.lowercased() == key + ".app"
      {
        return url.appendingPathComponent(filename)
      }
      if let app = try? FileManager.default.contentsOfDirectory(
        at: url, includingPropertiesForKeys: nil
      ).first(where: {
        $0.pathExtension == "app"
          && $0.deletingPathExtension().lastPathComponent.lowercased() == key
      }) {
        return app
      }
    }
    return nil
  }

  @discardableResult @MainActor static func launch(_ name: String) async throws -> pid_t {
    guard let url = findApp(name) else {
      throw Problem("Couldn’t find an installed app named \(name).")
    }
    try Task.checkCancellation()
    let opened = try await NSWorkspace.shared.openApplication(
      at: url, configuration: NSWorkspace.OpenConfiguration())
    guard opened.bundleIdentifier == Bundle(url: url)?.bundleIdentifier else {
      throw Problem("Couldn’t verify that " + name + " opened.")
    }
    if !opened.isActive { opened.activate() }
    for _ in 0..<80 {
      try Task.checkCancellation()
      if opened.isActive
        && NSWorkspace.shared.frontmostApplication?.processIdentifier == opened.processIdentifier
      {
        return opened.processIdentifier
      }
      try await Task.sleep(for: .milliseconds(20))
    }
    throw Problem(name + " didn’t come to the front.")
  }

  @MainActor static func capture() async throws -> CGImage {
    guard CGPreflightScreenCaptureAccess() else {
      throw Problem("Enable Screen Recording for OpenSkydive, or turn off screenshots.")
    }
    let content = try await SCShareableContent.excludingDesktopWindows(
      false, onScreenWindowsOnly: true)
    guard let display = content.displays.first(where: { $0.displayID == CGMainDisplayID() }) else {
      throw Problem("No primary display.")
    }
    let filter = SCContentFilter(
      display: display,
      excludingApplications: content.applications.filter { $0.processID == getpid() },
      exceptingWindows: [])
    let config = SCStreamConfiguration()
    config.width = display.width
    config.height = display.height
    config.showsCursor = false
    return try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)
  }
  @MainActor static func windowText(pid: pid_t, matching bounds: CGRect? = nil) async throws
    -> [Control]
  {
    guard CGPreflightScreenCaptureAccess() else { throw Problem("Screen Recording access is off.") }
    let content = try await SCShareableContent.excludingDesktopWindows(
      true, onScreenWindowsOnly: true)
    guard
      let window = content.windows.first(where: { candidate in
        let frame = candidate.frame
        guard
          candidate.owningApplication?.processID == pid && candidate.windowLayer == 0
            && frame.width > 90 && frame.height > 50
        else { return false }
        guard let bounds else { return true }
        return abs(bounds.midX - frame.midX) < 4 && abs(bounds.midY - frame.midY) < 4
          && abs(bounds.width - frame.width) < 4 && abs(bounds.height - frame.height) < 4
      })
    else { throw Problem("No visible window. Choose Share Window to select one.") }
    let config = SCStreamConfiguration()
    config.width = Int(window.frame.width.rounded())
    config.height = Int(window.frame.height.rounded())
    config.ignoreShadowsSingleWindow = true
    config.showsCursor = false
    let image = try await SCScreenshotManager.captureImage(
      contentFilter: SCContentFilter(desktopIndependentWindow: window), configuration: config)
    let result = try await recognize(image)
    return result.map { item in
      var adjusted = item
      if let p = item.point {
        adjusted.point = CGPoint(x: window.frame.minX + p.x, y: window.frame.minY + p.y)
      }
      return adjusted
    }
  }
  static func readDisplay() async throws -> [Control] {
    return try await recognize(capture())
  }
  static func recognize(_ image: CGImage) async throws -> [Control] {
    try Task.checkCancellation()
    let request = VNRecognizeTextRequest()
    request.recognitionLevel = .fast
    try VNImageRequestHandler(cgImage: image).perform([request])
    return (request.results ?? []).prefix(100).compactMap { region in
      guard let text = region.topCandidates(1).first?.string else { return nil }
      let box = region.boundingBox
      let center = CGPoint(
        x: box.midX * CGFloat(image.width), y: (1 - box.midY) * CGFloat(image.height))
      return Control(ref: "ocr", label: "VisibleText " + String(text.prefix(140)), point: center)
    }
  }

  @MainActor static func screenshot(_ url: URL) async throws -> String {
    let image = try await capture()
    guard let data = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])
    else { throw Problem("Couldn’t read the display.") }
    try data.write(to: url)
    return "\(image.width)x\(image.height)"
  }
}

struct Attachment {
  let image: CGImage
  let name: String
  let lines: [String]
  var preview: NSImage {
    NSImage(cgImage: image, size: NSSize(width: image.width, height: image.height))
  }
  func jpeg() throws -> Data {
    guard
      let bytes = NSBitmapImageRep(cgImage: image).representation(
        using: .jpeg, properties: [.compressionFactor: 0.82])
    else { throw Problem("Unable to encode the selected window.") }
    return bytes
  }
}
