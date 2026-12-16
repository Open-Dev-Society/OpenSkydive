import Foundation

// Collect one instruction at a time. Keep a short pre-roll for quiet initial
// consonants. Silence separates turns without restarting the microphone.
struct SpeechTurns {
  private var samples = [Float]()
  private var voiced = 0
  private var quiet = 0
  private var floor = 0.00065
  private var recentLevels = [Double]()
  private var levelIndex = 0
  private var peak = 0.0
  private var overflow = false

  mutating func feed(_ frame: [Float], rate: Double, rms: Double) throws -> [Float]? {
    guard !frame.isEmpty, rate > 0 else { return nil }
    // Re-estimate ambient sound even during a turn. A fan that starts
    // above the original threshold used to hold one recording open forever.
    let capacity = max(12, Int(1.6 * rate / Double(frame.count)))
    if recentLevels.count < capacity {
      recentLevels.append(rms)
    } else {
      recentLevels[levelIndex % capacity] = rms
    }
    levelIndex += 1
    if levelIndex % 4 == 0 && recentLevels.count >= 8 {
      let low = recentLevels.sorted()[recentLevels.count / 6]
      let weight = low < floor ? 0.55 : (voiced == 0 ? 0.24 : 0.07)
      floor += (low - floor) * weight
    }
    peak = max(peak, rms)
    let loud = rms > max(0.0012, floor * (voiced > 0 ? 1.65 : 2.6))
    if loud {
      voiced += frame.count
      quiet = 0
    } else {
      quiet += frame.count
      if voiced == 0 { peak = 0 }
    }
    if !overflow { samples.append(contentsOf: frame) }
    if voiced == 0 {
      let keep = Int(rate * 0.25)
      if samples.count > keep { samples.removeFirst(samples.count - keep) }
      return nil
    }
    if samples.count > Int(rate * 27) { overflow = true }
    // Short requests settle quickly. Give longer dictation room for pauses.
    let pause = samples.count < Int(rate * 3.2) ? 0.36 : 0.53
    guard quiet >= Int(rate * pause) else { return nil }
    defer {
      samples.removeAll(keepingCapacity: true)
      quiet = 0
      voiced = 0
      overflow = false
      peak = 0
    }
    guard !overflow else {
      throw Problem("That instruction was too long. Split it into two shorter requests.")
    }
    guard voiced >= Int(rate * 0.09), peak > floor * 2.1 else { return nil }
    // Average each source interval into 16 kHz mono, preserving the duration
    // at both 44.1 and 48 kHz. No audio is written to disk.
    let scale = rate / 16000
    return (0..<Int(Double(samples.count) / scale)).map { i -> Float in
      let start = Int(Double(i) * scale)
      let end = min(samples.count, max(start + 1, Int(Double(i + 1) * scale)))
      return samples[start..<end].reduce(0, +) / Float(end - start)
    }
  }
}

final class LocalWhisper {
  static var model: URL {
    URL.applicationSupportDirectory.appendingPathComponent(
      "OpenSkydive/Models/ggml-large-v3-turbo-q5_0.bin")
  }
  static var executable: URL? {
    Bundle.main.executableURL?.deletingLastPathComponent().appendingPathComponent("WhisperWorker")
  }
  static var installed: Bool {
    guard let executable else { return false }
    return FileManager.default.isExecutableFile(atPath: executable.path)
      && FileManager.default.isReadableFile(atPath: model.path)
  }
  static var enabled: Bool {
    installed && !UserDefaults.standard.bool(forKey: "useAppleSpeech")
  }

  private let process = Process()
  private let input = Pipe()
  private let output = Pipe()
  private let queue = DispatchQueue(
    label: "org.opendevsociety.openskydive.whisper", qos: .userInitiated)
  private var turns = SpeechTurns()
  var decoding: ((Bool) -> Void)?
  private var pending = 0
  private var stopped = false
  private var timeout: Task<Void, Never>?
  var receive: (String, Bool) -> Void
  var failed: (String) -> Void

  init(worker: URL, receive: @escaping (String, Bool) -> Void, failed: @escaping (String) -> Void)
    throws
  {
    self.receive = receive
    self.failed = failed
    process.executableURL = worker
    process.arguments = [Self.model.path]
    process.standardInput = input
    process.standardOutput = output
    process.standardError = FileHandle.nullDevice
    process.terminationHandler = { [weak self] _ in
      DispatchQueue.main.async { [weak self] in
        guard let self, !self.stopped else { return }
        self.failed("Whisper stopped. Restart voice or choose Apple Speech in the menu.")
      }
    }
    try process.run()
    exchange(nil)
  }

  // Never carry audio or a pending response across microphone sessions.
  func park(onFailure: @escaping (String) -> Void) -> Bool {
    guard !stopped, process.isRunning, pending == 0 else { return false }
    turns = SpeechTurns()
    decoding = nil
    receive = { _, _ in }
    failed = onFailure
    return true
  }

  func stop() {
    stopped = true
    timeout?.cancel()
    if process.isRunning { process.terminate() }
  }
  deinit { stop() }

  func append(_ frame: [Float], rate: Double, rms: Double) {
    guard !stopped else { return }
    do {
      guard let samples = try turns.feed(frame, rate: rate, rms: rms) else { return }
      guard pending < 5 else { throw Problem("Whisper is falling behind. Start voice again.") }
      decoding?(true)
      exchange(samples)
    } catch { failed(error.localizedDescription) }
  }

  // Guard against model loops in one clip. Never deduplicate across turns.
  static func singleTurn(_ text: String) -> String {
    let parts = text.components(separatedBy: CharacterSet(charactersIn: ".!?"))
      .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
    guard parts.count > 1, let first = parts.first,
      Intent.group(first, #"^(?:open|switch to|go to|launch|click|scroll|press|select|tap)\b"#) != nil,
      parts.dropFirst().allSatisfy({ $0.caseInsensitiveCompare(first) == .orderedSame })
    else { return text }
    return first
  }

  private static func read(_ pipe: FileHandle, _ count: Int) throws -> Data {
    var data = Data()
    while data.count < count {
      guard let next = try pipe.read(upToCount: count - data.count), !next.isEmpty else {
        throw Problem("Whisper couldn’t load the local model.")
      }
      data.append(next)
    }
    return data
  }

  // One in-order response per audio frame. A cancelled session drops all late results.
  private func exchange(_ samples: [Float]?) {
    pending += 1
    if pending == 1 { watch() }
    let reader = output.fileHandleForReading
    let writer = input.fileHandleForWriting
    queue.async { [weak self] in
      do {
        if let samples {
          var count = UInt32(samples.count)
          try writer.write(contentsOf: Data(bytes: &count, count: 4))
          try samples.withUnsafeBytes { try writer.write(contentsOf: Data($0)) }
        }
        let bytes = try Self.read(reader, 4).withUnsafeBytes { $0.loadUnaligned(as: UInt32.self) }
        guard bytes <= 8192 else { throw Problem("Unexpected Whisper response.") }
        let data = try Self.read(reader, Int(bytes))
        let text = String(decoding: data, as: UTF8.self).trimmingCharacters(
          in: .whitespacesAndNewlines)
        guard samples != nil || text == "ready" else { throw Problem("Whisper didn’t start.") }
        DispatchQueue.main.async { [weak self] in
          guard let self, !self.stopped else { return }
          self.pending -= 1
          self.watch()
          if samples != nil {
            self.decoding?(self.pending > 0)
            let lower = text.lowercased()
            guard !lower.contains("[blank_audio]"), !lower.hasPrefix("[music]"),
              !lower.contains("openskydive, vivaldi, spotify, youtube")
            else { return }
            if !text.isEmpty { self.receive(Self.singleTurn(text), true) }
          }
        }
      } catch {
        DispatchQueue.main.async { [weak self] in
          guard let self, !self.stopped else { return }
          self.failed(error.localizedDescription)
        }
      }
    }
  }
  private func watch() {
    timeout?.cancel()
    guard pending > 0 else { return }
    timeout = Task { @MainActor [weak self] in
      try? await Task.sleep(for: .seconds(25))
      guard let self, !Task.isCancelled, !self.stopped else { return }
      self.failed("Whisper stopped responding. Restart voice or choose Apple Speech in the menu.")
    }
  }
}
