import AppKit

/// Owns only the Vivaldi process launched by Browser.cjs with a temporary profile.
final class BrowserPipe: @unchecked Sendable {
  private let process = Process()
  private let input = Pipe()
  private let output = Pipe()
  private let queue = DispatchQueue(label: "OpenSkydive.browser")
  var running: Bool { process.isRunning }
  init() throws {
    guard
      let node = ["/opt/homebrew/bin/node", "/usr/local/bin/node"].first(where: {
        FileManager.default.isExecutableFile(atPath: $0)
      }),
      let script = Bundle.main.url(forResource: "Browser", withExtension: "cjs")
    else { throw Problem("Connected Vivaldi requires Node.js and the bundled browser component.") }
    process.executableURL = URL(fileURLWithPath: node)
    process.arguments = [script.path]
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
  var connected: Bool { pipe?.running == true }
  var active: Bool {
    connected && pid != nil && pid == NSWorkspace.shared.frontmostApplication?.processIdentifier
  }
  func close() {
    pipe?.close()
    pipe = nil
    pid = nil
  }
  func open(_ url: URL) async throws {
    if !connected {
      pipe = try BrowserPipe()
      pid = nil
    }
    let before = Set(
      NSRunningApplication.runningApplications(withBundleIdentifier: "com.vivaldi.Vivaldi").map(
        \.processIdentifier))
    _ = try await pipe?.call(["op": "open", "url": url.absoluteString])
    try Task.checkCancellation()
    if pid == nil {
      let new = NSRunningApplication.runningApplications(
        withBundleIdentifier: "com.vivaldi.Vivaldi"
      ).filter { !before.contains($0.processIdentifier) }
      if new.count == 1 { pid = new[0].processIdentifier }
    }
    if let pid { NSRunningApplication(processIdentifier: pid)?.activate() }
  }
  func snapshot() async throws -> (String, [Control]) {
    guard let pipe else { throw Problem("No connected browser.") }
    let result = try await pipe.call(["op": "snapshot"])
    let controls = (result["controls"] as? [[String: String]] ?? []).compactMap { row -> Control? in
      guard let ref = row["ref"], let label = row["label"] else { return nil }
      return Control(ref: ref, label: label, point: nil)
    }
    return (result["host"] as? String ?? "", controls)
  }
  func perform(_ step: Step, _ controls: [Control]) async throws {
    guard let pipe else { throw Problem("No connected browser.") }
    let ref = step.kind == .press ? "" : try step.control(in: controls).ref
    _ = try await pipe.call([
      "op": step.kind == .press ? "press" : "act", "ref": ref, "kind": step.kind.rawValue,
      "value": step.value,
    ])
  }

  /// Only set the time control. Starting matchmaking is a separate user decision.
  func setupBlitz() async throws -> String {
    let host = active ? try? await snapshot().0 : nil
    if host != "www.chess.com" {
      try await open(URL(string: "https://www.chess.com/play/online")!)
    }
    var performed = Set<String>()
    for _ in 0..<18 {
      try await Task.sleep(for: .milliseconds(420))
      let (host, items) = try await snapshot()
      guard host == "www.chess.com" || host == "chess.com" else {
        throw Problem("Chess.com changed pages. I stopped.")
      }
      if items.contains(where: { $0.label.hasPrefix("button 3 min (") })
        && items.contains(where: { $0.label.hasPrefix("button Start Game") })
      {
        return "3 min (Blitz) is selected in the separate Vivaldi window. Start Game is ready."
      }
      let option = items.firstIndex(where: { $0.label == "button 3 min" })
      let selector = items.firstIndex(where: {
        $0.label.range(of: #"^button \d+(\s*\+\s*\d+)? min \("#, options: .regularExpression) != nil
      })
      guard let index = option ?? selector else { continue }
      let label = items[index].label
      guard performed.insert(label).inserted else { continue }
      try await perform(Step(kind: .click, target: index + 1, value: ""), items)
    }
    throw Problem("Chess.com opened but I couldn’t verify the 3-minute option. No match started.")
  }
}
