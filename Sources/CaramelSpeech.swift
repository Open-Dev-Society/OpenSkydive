import AppKit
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
  private static let support = URL.applicationSupportDirectory.appendingPathComponent("OpenSkydive")
  private static var runtime: (root: URL, python: URL)? {
    let bundles = [
      (Bundle.main.resourceURL?.appendingPathComponent("Caramel-2"), "Python/bin/python3.12"),
      (support.appendingPathComponent("Caramel-2"), ".venv/bin/python"),
    ]
    for (folder, executable) in bundles {
      guard let folder else { continue }
      let python = folder.appendingPathComponent(executable)
      let weights = ["config.json", "tokenizer.json", "model.safetensors", "vocoder.safetensors", "voices.safetensors"]
      if FileManager.default.isExecutableFile(atPath: python.path),
        weights.allSatisfy({ FileManager.default.isReadableFile(atPath: folder.appendingPathComponent("weights/" + $0).path) })
      {
        return (folder, python)
      }
    }
    return nil
  }
  private static var script: URL? {
    Bundle.main.url(forResource: "caramel-worker", withExtension: "py")
  }
  static var installed: Bool {
    script != nil && runtime != nil
  }

  private struct Worker {
    let process: Process
    let input: FileHandle
    let output: FileHandle
  }

  private var worker: Worker?
  private var studio: Process?
  private var studioURL: URL?
  private var player: AVAudioPlayerNode?
  private var rendering = false
  private(set) var startedPlayback = false

  @discardableResult
  func prepare() throws -> Bool {
    guard let runtime = Self.runtime, let script = Self.script else { return false }
    if worker?.process.isRunning == true { return true }

    let process = Process()
    let input = Pipe()
    let output = Pipe()
    _ = fcntl(input.fileHandleForWriting.fileDescriptor, F_SETNOSIGPIPE, 1)
    process.executableURL = runtime.python
    process.arguments = ["-I", "-B", "-u", script.path, runtime.root.path]
    process.currentDirectoryURL = runtime.root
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

  func openStudio(report: @escaping (String) -> Void) {
    if studio?.isRunning == true {
      if let studioURL { NSWorkspace.shared.open(studioURL) }
      return
    }
    guard let runtime = Self.runtime,
      let script = Bundle.main.url(forResource: "voice-studio", withExtension: "py")
    else { return }
    let process = Process()
    let output = Pipe()
    process.executableURL = runtime.python
    process.arguments = [
      "-I", "-B", "-u", script.path, runtime.root.path,
      Self.support.appendingPathComponent("Voice Studio").path,
    ]
    process.standardOutput = output
    process.standardError = FileHandle.nullDevice
    do { try process.run() } catch {
      report("Couldn’t start Voice Studio.")
      return
    }

    studio = process
    studioURL = nil
    let reader = output.fileHandleForReading
    DispatchQueue.global(qos: .userInitiated).async { [weak self] in
      var bytes = Data()
      for _ in 0..<6 {
        guard let byte = try? reader.read(upToCount: 1), let value = byte.first, value != 10 else { break }
        bytes.append(value)
      }
      let port = UInt16(String(decoding: bytes, as: UTF8.self))
      DispatchQueue.main.async { [weak self] in
        guard let self, self.studio === process else { return }
        guard process.isRunning, let port, port != 0,
          let url = URL(string: "http://127.0.0.1:\(port)/")
        else {
          self.closeStudio()
          report("Voice Studio couldn’t load Caramel‑2.")
          return
        }
        self.studioURL = url
        NSWorkspace.shared.open(url)
      }
    }
    Task { [weak self] in
      try? await Task.sleep(for: .seconds(30))
      guard let self, self.studio === process, self.studioURL == nil else { return }
      self.closeStudio()
      report("Voice Studio took too long to start. Try opening it again.")
    }
  }

  func closeStudio() {
    if let studio, studio.isRunning { studio.terminate() }
    studio = nil
    studioURL = nil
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

  func speak(_ text: String, voice: ReplyVoice, output: Voice.ReplyOutput? = nil,
    begin: () -> Bool
  ) async throws {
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

    let engine = output == nil ? AVAudioEngine() : nil
    let node = output?.node ?? AVAudioPlayerNode()
    let format = Voice.ReplyOutput.format
    player = node
    defer {
      stop()
      rendering = false
      player = nil
      engine?.stop()
      timeout.cancel()
    }

    if let engine {
      engine.attach(node)
      engine.connect(node, to: engine.mainMixerNode, format: format)
    }
    for try await chunk in chunks {
      try Task.checkCancellation()
      try enqueue(chunk, on: node, format: format)
      if !startedPlayback {
        guard begin() else { throw CancellationError() }
        try engine?.start()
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
