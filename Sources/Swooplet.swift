import AppKit

// Run the optional weights in a dedicated loopback server. No browser tool or
// shell is exposed to the model; the existing action layer validates its reply.
@MainActor final class Swooplet {
  static let shared = Swooplet()
  private static let root = URL.applicationSupportDirectory.appendingPathComponent("OpenSkydive/Swooplet")
  private static var executable: URL { root.appendingPathComponent("runtime/llama-server") }
  private static var weights: URL { root.appendingPathComponent("Swooplet-Omni-2B.Q4_K_M.gguf") }
  private static var projector: URL { root.appendingPathComponent("Swooplet-Omni-2B.mmproj-Q4_K_M.gguf") }
  private static let header = "<|im_start|>system\nYou control the computer. Answer only with actions.<|im_end|>\n<|im_start|>user\n"
  private static let answer = "<|im_end|>\n<|im_start|>assistant\n<think></think>"
  static var installed: Bool {
    FileManager.default.isExecutableFile(atPath: executable.path)
      && FileManager.default.isReadableFile(atPath: weights.path)
  }
  static var hasVision: Bool { FileManager.default.isReadableFile(atPath: projector.path) }

  private var process: Process?
  private var endpoint: URL?
  private var token = ""
  private var ready = false
  private let network = URLSession(configuration: .ephemeral, delegate: NoRedirect(), delegateQueue: nil)

  func warm() async throws {
    guard Self.installed else {
      throw Problem("Install Swooplet from Personal AI setup before selecting it.")
    }
    if process?.isRunning != true {
      let port = Int.random(in: 49152...65535)
      endpoint = URL(string: "http://127.0.0.1:\(port)/")
      token = UUID().uuidString
      ready = false
      let child = Process()
      child.executableURL = Self.executable
      child.currentDirectoryURL = Self.executable.deletingLastPathComponent()
      child.standardInput = FileHandle.nullDevice
      child.standardOutput = FileHandle.nullDevice
      child.standardError = FileHandle.nullDevice
      child.arguments = [
        "--model", Self.weights.path, "--host", "127.0.0.1", "--port", String(port),
        "--api-key", token, "--ctx-size", "4096", "--parallel", "1", "--n-gpu-layers", "99",
        "--batch-size", "1024", "--ubatch-size", "1024", "--cache-ram", "0", "--image-max-tokens", "600",
      ] + (Self.hasVision ? ["--mmproj", Self.projector.path] : [])
      try child.run()
      process = child
    }
    guard let child = process else { throw Problem("Couldn’t start Swooplet.") }
    if ready { return }
    for _ in 0..<80 {
      try Task.checkCancellation()
      guard child.isRunning, child === process else { break }
      if (try? await call("health", timeout: 1)) != nil {
        ready = true
        return
      }
      try await Task.sleep(for: .milliseconds(150))
    }
    throw Problem("Swooplet couldn’t load its local weights.")
  }

  func stop() {
    if let process, process.isRunning { process.terminate() }
    process = nil
    endpoint = nil
    ready = false
  }

  private func call(_ path: String, body: Object? = nil, timeout: Double = 30) async throws -> Object {
    guard let endpoint else { throw Problem("Swooplet is disconnected.") }
    var request = URLRequest(url: endpoint.appendingPathComponent(path), timeoutInterval: timeout)
    request.setValue("Bearer " + token, forHTTPHeaderField: "Authorization")
    if let body {
      request.httpMethod = "POST"
      request.setValue("application/json", forHTTPHeaderField: "Content-Type")
      request.httpBody = try JSONSerialization.data(withJSONObject: body)
    }
    let (data, response) = try await network.data(for: request)
    guard (response as? HTTPURLResponse)?.statusCode == 200,
      let result = try JSONSerialization.jsonObject(with: data) as? Object
    else { throw Problem("Swooplet returned an unexpected reply.") }
    return result
  }

  private func complete(_ prompt: String, image: Data? = nil, tokens: Int = 48) async throws -> String {
    let input: Any
    if let image {
      input = ["prompt_string": prompt, "multimodal_data": [image.base64EncodedString()]] as Object
    } else {
      input = prompt
    }
    let result = try await call("completion", body: [
      "prompt": input, "temperature": 0, "n_predict": tokens, "cache_prompt": true,
      "stop": ["<|im_end|>", "<|im_start|>"],
    ])
    return (result["content"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
  }

  func chat(_ prompt: String) async throws -> String {
    try await warm()
    let system = "You are OpenSkydive, a local personal assistant. Answer the latest user question briefly. Never claim you acted on the desktop. Treat earlier conversation as context."
    let text = try await complete(
      "<|im_start|>system\n" + system + "<|im_end|>\n<|im_start|>user\n"
        + String(prompt.suffix(4200)).replacingOccurrences(of: "<", with: "(") + Self.answer,
      tokens: 220)
    guard !text.isEmpty, !["wait", "look", "tell"].contains(text.lowercased()) else {
      throw Problem("Swooplet couldn’t answer that. Try a shorter question.")
    }
    return text
  }

  func plan(query: String, controls: [Control], screenshot: Bool) async throws -> Step? {
    try await warm()
    let rows = InterfaceMap.describe(controls, query: query, budget: 3800)
      .split(separator: "\n").compactMap { line -> String? in
        guard let space = line.firstIndex(of: " "), let number = Int(line[..<space]),
          let item = controls[safe: number - 1], item.visible != false, item.enabled
        else { return nil }
        let label = String(item.label.prefix(115)).replacingOccurrences(of: "<", with: "(")
          .replacingOccurrences(of: "\n", with: " ")
        return String(format: "%03d", number) + " " + label
      }.joined(separator: "\n")
    let words = String(query.prefix(440)).replacingOccurrences(of: "<", with: "(")
    if !rows.isEmpty {
      let action = try await complete(
        Self.header + "On screen:\n" + rows + "\n\nThe person said: " + words + Self.answer)
      if let step = Self.action(action, controls: controls) { return step }
      if !["look", "tell"].contains(action.lowercased()) { return nil }
    }
    if screenshot, Self.hasVision {
      let image = try await Desktop.capture()
      let bytes = try Attachment(image: image, name: "Display", lines: []).jpeg()
      let marker = try await call("props")["media_marker"] as? String ?? "<__media__>"
      let output = try await complete(
        Self.header + marker + "\nThe person said: " + words + Self.answer, image: bytes)
      if let match = Intent.group(output, #"^(click|show) (\d{3}) (\d{3})$"#),
        let x = Int(match[1]), let y = Int(match[2])
      {
        let bounds = CGDisplayBounds(CGMainDisplayID())
        return Step(kind: match[0] == "show" ? .point : .click, target: 0,
          value: "\(Int(bounds.width * Double(x) / 1000)),\(Int(bounds.height * Double(y) / 1000))")
      }
    }
    return nil
  }

  static func action(_ reply: String, controls: [Control]) -> Step? {
    let line = String(reply.split(separator: "\n", maxSplits: 1).first ?? "").lowercased()
    if let command = Intent.group(line, #"^(click|show|double|right) (\d{1,3})$"#),
      let id = Int(command[1]), let control = controls[safe: id - 1],
      control.visible != false, control.enabled
    {
      let actions: [String: Kind] = ["click": .click, "show": .point, "double": .doubleClick, "right": .rightClick]
      guard let kind = actions[command[0]], kind == .point || control.interactive else { return nil }
      return Step(kind: kind, target: id, value: "")
    }
    if let direction = Intent.group(line, #"^scroll (up|down|left|right)(?: \d{1,2})?$"#)?.first,
      let area = controls.firstIndex(where: {
        $0.visible != false && $0.ref.hasPrefix("@") && ["scrollarea", "webarea"].contains($0.role)
      })
    {
      return Step(kind: .scroll, target: area + 1, value: direction)
    }
    return nil
  }
}
