import AVFoundation
import Darwin

enum ReplyVoice: String, CaseIterable {
  case female = "Caramel‑2 · Female"
  case male = "Caramel‑2 · Male"
  case system = "macOS Voice"

  @MainActor static var current: Self {
    let installed = CaramelSpeech.installed
    if let saved = UserDefaults.standard.string(forKey: "replyVoice"), let voice = Self(rawValue: saved),
      voice == .system || installed
    {
      return voice
    }
    return installed ? .female : .system
  }

  var modelVoice: String {
    self == .male ? "caramel-2-male" : "caramel-2-female"
  }
}

@MainActor final class CaramelSpeech {
  static let root = URL.applicationSupportDirectory.appendingPathComponent("OpenSkydive/Caramel-2")
  private static var python: URL { root.appendingPathComponent(".venv/bin/python") }
  private static var script: URL? {
    Bundle.main.url(forResource: "caramel-worker", withExtension: "py")
  }
  static var installed: Bool {
    guard script != nil, FileManager.default.isExecutableFile(atPath: python.path) else { return false }
    return ["config.json", "tokenizer.json", "model.safetensors", "vocoder.safetensors", "voices.safetensors"]
      .allSatisfy { FileManager.default.isReadableFile(atPath: root.appendingPathComponent("weights/" + $0).path) }
  }

  private struct Worker {
    let process: Process
    let input: FileHandle
    let output: FileHandle
  }

  private var worker: Worker?
  private var player: AVAudioPlayerNode?
  private var rendering = false
  private(set) var startedPlayback = false

  @discardableResult
  func prepare() throws -> Bool {
    guard Self.installed, let script = Self.script else { return false }
    if worker?.process.isRunning == true { return true }

    let process = Process()
    let input = Pipe()
    let output = Pipe()
    _ = fcntl(input.fileHandleForWriting.fileDescriptor, F_SETNOSIGPIPE, 1)
    process.executableURL = Self.python
    process.arguments = ["-I", "-u", script.path, Self.root.path]
    process.currentDirectoryURL = Self.root
    process.standardInput = input
    process.standardOutput = output
    process.standardError = FileHandle.nullDevice
    try process.run()
    worker = Worker(
      process: process, input: input.fileHandleForWriting, output: output.fileHandleForReading)
    return true
  }

  func stop() {
    player?.stop()
    if rendering { unload() }
  }

  func unload() {
    if let worker, worker.process.isRunning { worker.process.terminate() }
    worker = nil
  }

  // Ask the model to speak short phrases, with a single reading per phrase.
  static func phrases(_ text: String) -> [String] {
    var phrases: [String] = []
    var current = ""
    for word in text.split(whereSeparator: \.isWhitespace) {
      if !current.isEmpty && current.count + word.count > 210 {
        phrases.append(current)
        current = ""
      }
      if !current.isEmpty { current += " " }
      current += word
      if current.count >= 55 && [".", "!", "?"].contains(current.last) {
        phrases.append(current)
        current = ""
      }
    }
    if !current.isEmpty { phrases.append(current) }
    return phrases
  }

  func speak(_ text: String, voice: ReplyVoice, begin: () -> Bool) async throws {
    guard player == nil else { throw CancellationError() }
    startedPlayback = false
    guard try prepare(), let worker else { throw Problem("Caramel‑2 is unavailable.") }
    let request = try JSONSerialization.data(withJSONObject: [
      "phrases": Self.phrases(text), "voice": voice.modelVoice,
    ])
    let (chunks, incoming) = AsyncThrowingStream<Data, Error>.makeStream()
    rendering = true
    let timeout = Task { [weak self] in
      try? await Task.sleep(for: .seconds(60))
      guard !Task.isCancelled else { return }
      self?.unload()
    }
    DispatchQueue.global(qos: .userInitiated).async {
      do {
        try worker.input.write(contentsOf: request + Data([10]))
        while true {
          let header = try Self.read(worker.output, count: 4)
          let count = Int(header.withUnsafeBytes { $0.loadUnaligned(as: UInt32.self) })
          if count == 0 { break }
          guard count <= 512 * 1024, count.isMultiple(of: MemoryLayout<Float>.size) else {
            throw Problem("Unexpected Caramel‑2 audio.")
          }
          incoming.yield(try Self.read(worker.output, count: count))
        }
        incoming.finish()
      } catch {
        incoming.finish(throwing: error)
      }
    }

    let engine = AVAudioEngine()
    let node = AVAudioPlayerNode()
    let format = AVAudioFormat(standardFormatWithSampleRate: 48_000, channels: 1)!
    player = node
    defer {
      stop()
      rendering = false
      player = nil
      engine.stop()
      timeout.cancel()
    }

    engine.attach(node)
    engine.connect(node, to: engine.mainMixerNode, format: format)
    for try await chunk in chunks {
      try Task.checkCancellation()
      try enqueue(chunk, on: node, format: format)
      if !startedPlayback {
        guard begin() else { throw CancellationError() }
        try engine.start()
        node.play()
        startedPlayback = true
      }
    }
    try Task.checkCancellation()
    timeout.cancel()
    rendering = false
    guard startedPlayback,
      let tail = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 256),
      let channel = tail.floatChannelData?[0] else { throw Problem("Caramel‑2 returned no audio.") }
    tail.frameLength = 256
    channel.initialize(repeating: 0, count: 256)
    let (done, outgoing) = AsyncStream<Void>.makeStream()
    node.scheduleBuffer(tail, completionCallbackType: .dataPlayedBack) { _ in outgoing.finish() }
    for await _ in done {}
  }

  private func enqueue(_ chunk: Data, on node: AVAudioPlayerNode, format: AVAudioFormat) throws {
    let count = AVAudioFrameCount(chunk.count / MemoryLayout<Float>.size)
    guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: count),
      let channel = buffer.floatChannelData?[0]
    else { throw Problem("Couldn’t queue Caramel‑2 audio.") }
    buffer.frameLength = count
    chunk.copyBytes(to: UnsafeMutableRawBufferPointer(start: channel, count: chunk.count))
    node.scheduleBuffer(buffer)
  }

  private nonisolated static func read(_ pipe: FileHandle, count: Int) throws -> Data {
    var data = Data()
    while data.count < count {
      guard let bytes = try pipe.read(upToCount: count - data.count), !bytes.isEmpty else {
        throw Problem("Caramel‑2 stopped before the reply finished.")
      }
      data.append(bytes)
    }
    return data
  }
}
