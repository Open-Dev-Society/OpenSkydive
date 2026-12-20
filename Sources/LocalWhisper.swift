import Foundation

// Collect one instruction at a time. Keep a short pre-roll for quiet initial
// consonants. Silence separates turns without restarting the microphone.
struct SpeechTurns {
  enum Event {
    case partial([Float])
    case early([Float])
    case final([Float], reuseEarly: Bool)
  }

  private var samples = [Float]()
  private var voiced = 0
  private var quiet = 0
  private var floor = 0.00065
  private var recentLevels = [Double]()
  private var levelIndex = 0
  private var peak = 0.0
  private var overflow = false
  private var triedEarly = false
  private var previewAt = 0
  private(set) var earlyValid = false
  var hearingSpeech: Bool { voiced > 0 }

  mutating func feed(_ frame: [Float], rate: Double, rms: Double) throws -> Event? {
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
      earlyValid = false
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
    let hasSpeech = voiced >= Int(rate * 0.09) && peak > floor * 2.1
    guard quiet >= Int(rate * pause) else {
      if pause == 0.36, quiet >= Int(rate * 0.22), hasSpeech, !triedEarly {
        triedEarly = true
        earlyValid = true
        return .early(mono16k(rate: rate))
      }
      if loud && !overflow && samples.count < Int(rate * 7),
        voiced >= Int(rate * 0.8), voiced - previewAt >= Int(rate * 0.72)
      {
        previewAt = voiced
        return .partial(mono16k(rate: rate))
      }
      return nil
    }
    defer {
      samples.removeAll(keepingCapacity: true)
      quiet = 0
      voiced = 0
      overflow = false
      peak = 0
      triedEarly = false
      previewAt = 0
      earlyValid = false
    }
    guard !overflow else {
      throw Problem("That instruction was too long. Split it into two shorter requests.")
    }
    guard hasSpeech else { return nil }
    return .final(mono16k(rate: rate), reuseEarly: earlyValid)
  }

  private func mono16k(rate: Double) -> [Float] {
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
  private final class EarlyDecode {
    var text: String?
    var finalSamples: [Float]?
  }
  static let modelName = "ggml-large-v3-turbo-q5_0"
  static let downloadedModel = URL.applicationSupportDirectory.appendingPathComponent(
    "OpenSkydive/Models/\(modelName).bin")
  static var model: URL {
    Bundle.main.url(forResource: modelName, withExtension: "bin", subdirectory: "Models")
      ?? downloadedModel
  }
  static var executable: URL? {
    Bundle.main.executableURL?.deletingLastPathComponent().appendingPathComponent("WhisperWorker")
  }
  static var installed: Bool {
    engineInstalled && FileManager.default.isReadableFile(atPath: model.path)
  }
  static var engineInstalled: Bool {
    guard let executable else { return false }
    return FileManager.default.isExecutableFile(atPath: executable.path)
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
  private var earlyDecode: EarlyDecode?
  var hearingSpeech: Bool { turns.hearingSpeech }
  var decoding: ((Bool) -> Void)?
  var preview: ((String) -> Void)?
  var rolling: ((String) -> Void)?
  private var turn = UUID()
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
    resetTurn()
    decoding = nil
    preview = nil
    rolling = nil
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

  func resetTurn() {
    turns = SpeechTurns()
    turn = UUID()
    earlyDecode = nil
  }

  func append(_ frame: [Float], rate: Double, rms: Double) {
    guard !stopped else { return }
    do {
      switch try turns.feed(frame, rate: rate, rms: rms) {
      case .partial(let samples) where pending == 0:
        let id = turn
        exchange(samples) { [weak self] text in
          guard let self, self.turn == id, let speech = Self.requestText(text),
            !speech.hasPrefix("[") else { return }
          self.rolling?(speech)
        }
      case .early(let samples) where pending == 0:
        let candidate = EarlyDecode()
        earlyDecode = candidate
        exchange(samples) { [weak self] text in
          if let final = candidate.finalSamples {
            self?.finishEarly(text, final: final)
          } else {
            candidate.text = text
            if self?.earlyDecode === candidate, let speech = Self.requestText(text),
              !speech.hasPrefix("[")
            {
              self?.preview?(speech)
            }
          }
        }
      case .final(let samples, let reuseEarly):
        turn = UUID()
        let candidate = reuseEarly ? earlyDecode : nil
        earlyDecode = nil
        if let candidate {
          decoding?(true)
          if let text = candidate.text {
            finishEarly(text, final: samples)
          } else {
            candidate.finalSamples = samples
          }
        } else {
          try decodeFinal(samples)
        }
      default:
        if !turns.earlyValid { earlyDecode = nil }
      }
    } catch { failed(error.localizedDescription) }
  }

  private func decodeFinal(_ samples: [Float]) throws {
    guard pending < 5 else { throw Problem("Whisper is falling behind. Start voice again.") }
    decoding?(true)
    exchange(samples) { [weak self] text in self?.deliver(text) }
  }

  private func finishEarly(_ text: String, final: [Float]) {
    // Reuse a complete result only if no speech resumed. Give an empty
    // or incomplete result the full clip and its longer silence tail.
    if let command = Self.requestText(text),
      !command.hasPrefix("["), LiveSpeech.complete(command)
    {
      deliver(command)
    } else {
      do { try decodeFinal(final) } catch { failed(error.localizedDescription) }
    }
  }

  private func deliver(_ text: String) {
    decoding?(pending > 0)
    if let speech = Self.requestText(text) { receive(speech, true) }
  }

  // Whisper sometimes produces boilerplate from quiet or non-speech input.
  // Ignore only whole utterances so a real request can follow a courtesy phrase.
  static func requestText(_ text: String) -> String? {
    let lower = text.lowercased()
    guard !lower.contains("[blank_audio]"), !lower.hasPrefix("[music]"),
      !lower.contains("openskydive, vivaldi, spotify, youtube"), !text.isEmpty
    else { return nil }
    guard !["thankyou", "thanks", "thankyouforwatching", "thanksforwatching"].contains(Intent.key(text))
    else { return nil }
    return singleTurn(text)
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
  private func exchange(_ samples: [Float]?, completion: ((String) -> Void)? = nil) {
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
          completion?(text)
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
