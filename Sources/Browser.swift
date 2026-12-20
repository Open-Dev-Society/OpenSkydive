import AppKit

extension Intent {
  static func referencesConnectedWindow(_ query: String) -> Bool {
    group(query, #"\bin (?:the )?connected (?:window|vivaldi)\b"#) != nil
  }

  static func withoutConnectedWindowSuffix(_ query: String) -> String {
    strip(query, #"\s+in (?:the )?connected (?:window|vivaldi)[.!?]?$"#)
  }
}

/// Owns only the Vivaldi process launched by Browser.cjs with a temporary profile.
final class BrowserPipe: @unchecked Sendable {
  private let process = Process()
  private let input = Pipe()
  private let output = Pipe()
  private let queue = DispatchQueue(label: "OpenSkydive.browser")
  var running: Bool { process.isRunning }
  init(headlessTest: Bool = false) throws {
    guard
      let node = ["/opt/homebrew/bin/node", "/usr/local/bin/node"].first(where: {
        FileManager.default.isExecutableFile(atPath: $0)
      }),
      let script = Bundle.main.url(forResource: "Browser", withExtension: "cjs")
    else { throw Problem("Connected Vivaldi requires Node.js and the bundled browser component.") }
    process.executableURL = URL(fileURLWithPath: node)
    process.arguments = [script.path] + (headlessTest ? ["--headless-test"] : [])
    process.standardInput = input
    process.standardOutput = output
    process.standardError = FileHandle.nullDevice
    process.environment = [
      "PATH": "/usr/bin:/bin:/usr/local/bin:/opt/homebrew/bin", "HOME": NSHomeDirectory(),
      "TMPDIR": NSTemporaryDirectory(),
    ]
    try process.run()
  }
  func close() {
    if process.isRunning { process.terminate() }
  }
  deinit { close() }
  func call(_ request: Object) async throws -> Object {
    try Task.checkCancellation()
    return try await withTaskCancellationHandler {
      try await withCheckedThrowingContinuation { continuation in
        queue.async { [self] in
          do {
            guard running else { throw Problem("The connected window closed. Open it again.") }
            try input.fileHandleForWriting.write(
              contentsOf: JSONSerialization.data(withJSONObject: request) + Data([10]))
            var bytes = Data()
            while bytes.last != 10 {
              let chunk = output.fileHandleForReading.availableData
              guard !chunk.isEmpty, bytes.count < 1_000_000 else {
                throw Problem("The Vivaldi connection ended. Reopen the connected window.")
              }
              bytes.append(chunk)
            }
            guard let json = try JSONSerialization.jsonObject(with: bytes) as? Object else {
              throw Problem("Invalid browser response.")
            }
            if let error = json["error"] as? String { throw Problem(error) }
            continuation.resume(returning: json)
          } catch { continuation.resume(throwing: error) }
        }
      }
    } onCancel: {
      self.close()
    }
  }
}

@MainActor final class WebWindow {
  var pipe: BrowserPipe?
  var pid: pid_t?
  private var pinnedRun: String?
  var connected: Bool { pipe?.running == true }
  var active: Bool {
    connected && pid != nil && pid == NSWorkspace.shared.frontmostApplication?.processIdentifier
  }
  func close() {
    pipe?.close()
    pipe = nil
    pid = nil
    pinnedRun = nil
  }
  func pinRun() async throws -> String? {
    guard let pipe else { return nil }
    let id = UUID().uuidString
    _ = try await pipe.call(["op": "pin", "id": id])
    pinnedRun = id
    return id
  }
  func unpinRun(_ id: String) async {
    guard pinnedRun == id else { return }
    pinnedRun = nil
    _ = try? await pipe?.call(["op": "unpin", "id": id])
  }
  func open(_ url: URL, current: Bool = false) async throws {
    if !connected {
      pipe = try BrowserPipe()
      pid = nil
    }
    let before = Set(
      NSRunningApplication.runningApplications(withBundleIdentifier: "com.vivaldi.Vivaldi").map(
        \.processIdentifier))
    _ = try await pipe?.call(["op": "open", "url": url.absoluteString, "current": current])
    try Task.checkCancellation()
    if pid == nil {
      let new = NSRunningApplication.runningApplications(
        withBundleIdentifier: "com.vivaldi.Vivaldi"
      ).filter { !before.contains($0.processIdentifier) }
      if new.count == 1 { pid = new[0].processIdentifier }
    }
    if pinnedRun == nil, let pid { NSRunningApplication(processIdentifier: pid)?.activate() }
  }
  func snapshot(posts: Bool = false) async throws -> (String, [Control]) {
    guard let pipe else { throw Problem("No connected browser.") }
    let result = try await pipe.call(["op": "snapshot", "posts": posts])
    let controls = (result["controls"] as? [[String: String]] ?? []).compactMap { row -> Control? in
      guard let ref = row["ref"], let label = row["label"] else { return nil }
      return Control(
        ref: ref, label: label, point: nil, visible: row["visible"] == "true",
        selected: row["selected"] == "true", video: row["video"] == "true", post: row["post"],
        pageURL: row["pageURL"].flatMap { URL(string: $0) }, enabled: row["enabled"] != "false",
        section: row["section"] ?? "",
        row: row["row"].map { InterfaceRow(id: $0, title: row["rowTitle"] ?? "") },
        focused: row["focused"] == "true", inBrowserPage: true)
    }
    return (result["host"] as? String ?? "", controls)
  }
  func scroll(_ direction: String, reel: Bool) async throws {
    guard let pipe else { throw Problem("No connected browser.") }
    _ = try await pipe.call(["op": "scroll", "direction": direction, "reel": reel])
  }
  func perform(_ step: Step, _ controls: [Control], like: Bool = false) async throws {
    guard let pipe else { throw Problem("No connected browser.") }
    let ref = step.kind == .press ? "" : try step.control(in: controls).ref
    let target = controls[safe: step.target - 1]
    _ = try await pipe.call([
      "op": step.kind == .press ? "press" : "act", "ref": ref, "kind": step.kind.rawValue,
      "row": target?.row?.id ?? "", "rowTitle": target?.row?.title ?? "",
      "label": target?.label ?? "",
      "value": step.value, "like": like, "post": controls[safe: step.target - 1]?.post ?? "",
    ])
  }
}
