import AVFoundation
import Speech

// Keep a single audio tap while the recognizer hands off between utterances.
// The audio thread only needs a strong reference to the current request.
private final class SpeechInput: @unchecked Sendable {
  private let lock = NSLock()
  private var current: SFSpeechAudioBufferRecognitionRequest?
  func select(_ request: SFSpeechAudioBufferRecognitionRequest?) {
    lock.withLock { current = request }
  }
  func append(_ buffer: AVAudioPCMBuffer) {
    lock.withLock { current }?.append(buffer)
  }
  func append(_ buffer: CMSampleBuffer) {
    lock.withLock { current }?.appendAudioSampleBuffer(buffer)
  }
}

final class Voice {
  struct ReplyOutput {
    let node: AVAudioPlayerNode
    static let format = AVAudioFormat(standardFormatWithSampleRate: 48_000, channels: 1)!
  }
  private(set) var replyOutput: ReplyOutput?
  private var microphone: MicrophoneCapture?
  private var route: String?
  private var failedDuplex = false
  private static let failedRouteKey = "failedVoiceProcessingRoute"
  @MainActor var captureRunning: Bool { microphone?.running ?? (engine?.isRunning == true) }
  @MainActor func fallBackToDirectInput() {
    failedDuplex = true
    if let route { UserDefaults.standard.set(route, forKey: Self.failedRouteKey) }
  }
  var onReplyInterruption: (() -> Void)?
  private var canInterruptReply = false
  private var replyOnset = 0.0
  private var replyPreroll = [Float]()
  private var generation = UUID()
  private var input = SpeechInput()
  private var rotation: Task<Void, Never>?
  private var receive: ((String, Bool) -> Void)?
  private var failed: ((String) -> Void)?
  private var lastSound = -Double.infinity
  private(set) var replyAudioPlaying = false
  @MainActor var hearingSpeech: Bool {
    ProcessInfo.processInfo.systemUptime - lastSound < 0.22
  }
  private var partial = ""
  private var hints = [String]()

  var decoding: ((Bool) -> Void)?
  private var whisper: LocalWhisper?
  private var warmWorker: LocalWhisper?
  private var warmup: Task<Void, Never>?

  // Load Metal kernels without opening the microphone or observing the screen.
  // Each decode uses a fresh context. Park only a fully drained worker.
  @MainActor func prepareWhisper() {
    warmup?.cancel()
    guard LocalWhisper.enabled, let worker = LocalWhisper.executable else {
      warmWorker?.stop()
      warmWorker = nil
      return
    }
    guard whisper == nil, warmWorker == nil else { return }
    warmWorker = try? LocalWhisper(
      worker: worker, receive: { _, _ in },
      failed: { [weak self] _ in
        self?.warmWorker = nil
      })
  }

  @MainActor func recycleWhisper() {
    guard LocalWhisper.enabled else { return }
    warmup?.cancel()
    warmup = Task { [weak self] in
      try? await Task.sleep(for: .milliseconds(250))
      guard !Task.isCancelled else { return }
      self?.prepareWhisper()
    }
  }
  private var engine: AVAudioEngine?
  private var task: SFSpeechRecognitionTask?
  private var request: SFSpeechAudioBufferRecognitionRequest?
  private var token = UUID()
  private var recognizer: SFSpeechRecognizer?
  @MainActor func pauseForReply(interruptible: Bool = false) -> Bool {
    guard !hearingSpeech, whisper?.hearingSpeech != true else { return false }
    replyAudioPlaying = true
    canInterruptReply = interruptible && replyOutput != nil
    replyOnset = 0
    replyPreroll.removeAll(keepingCapacity: true)
    input.select(nil)
    whisper?.resetTurn()
    return true
  }
  @MainActor func resumeAfterReply() {
    guard replyAudioPlaying else { return }
    replyAudioPlaying = false
    canInterruptReply = false
    replyOnset = 0
    replyPreroll.removeAll(keepingCapacity: true)
    startSegment()
  }
  func endCapture() {
    if engine == nil && microphone == nil { token = UUID() }
    rotation?.cancel()
    rotation = nil
    input.select(nil)
    engine?.stop()
    engine?.inputNode.removeTap(onBus: 0)
    engine = nil
    microphone?.stop()
    microphone = nil
    replyOutput = nil
    request?.endAudio()
    request = nil
  }
  func stop() {
    replyAudioPlaying = false
    token = UUID()
    generation = UUID()
    partial = ""
    receive = nil
    failed = nil
    lastSound = -Double.infinity
    endCapture()
    if let worker = whisper, warmWorker == nil, LocalWhisper.enabled,
      worker.park(onFailure: { [weak self] _ in self?.warmWorker = nil })
    {
      warmWorker = worker
    } else {
      whisper?.stop()
    }
    whisper = nil
    task?.cancel()
    task = nil
    recognizer = nil
  }
  @MainActor func begin(
    receive: @escaping (String, Bool) -> Void, level: @escaping (Double) -> Void,
    preview: @escaping (String) -> Void, rolling: @escaping (String) -> Void,
    enableDuplex: Bool,
    failed: @escaping (String) -> Void
  ) async throws {
    stop()
    let id = token
    let micStatus = AVCaptureDevice.authorizationStatus(for: .audio)
    let allowed =
      micStatus == .notDetermined
      ? await AVCaptureDevice.requestAccess(for: .audio) : micStatus == .authorized
    guard allowed else {
      throw Problem("Allow Microphone access in System Settings.")
    }
    guard id == token else { return }
    if LocalWhisper.enabled, let worker = LocalWhisper.executable {
      warmup?.cancel()
      if let ready = warmWorker {
        warmWorker = nil
        ready.receive = receive
        ready.failed = failed
        whisper = ready
      } else {
        whisper = try LocalWhisper(worker: worker, receive: receive, failed: failed)
      }
    } else {
      try await prepareApple(id: id)
    }
    guard id == token else { return }
    whisper?.decoding = decoding
    whisper?.preview = preview
    whisper?.rolling = rolling
    let currentRoute = MicrophoneCapture.route()
    if currentRoute != route { failedDuplex = false }
    route = currentRoute
    let knownFailure = route.map { $0 == UserDefaults.standard.string(forKey: Self.failedRouteKey) } == true
    try await startAudio(id: id, receive: receive, level: level, failed: failed,
      enableDuplex: enableDuplex && !failedDuplex && !knownFailure)
  }

  @MainActor private func prepareApple(id: UUID) async throws {
    var auth = SFSpeechRecognizer.authorizationStatus()
    if auth == .notDetermined {
      auth = await withCheckedContinuation { c in
        SFSpeechRecognizer.requestAuthorization { c.resume(returning: $0) }
      }
    }
    guard auth == .authorized else { throw Problem("Allow Speech Recognition in System Settings.") }
    guard id == token else { return }
    let options = [Locale.current, Locale(identifier: "en-US")].compactMap {
      SFSpeechRecognizer(locale: $0)
    }
    guard
      let recognizer = options.first(where: { $0.isAvailable && $0.supportsOnDeviceRecognition })
    else {
      throw Problem(
        "On-device speech is unavailable. Enable Dictation and download a supported language.")
    }
    self.recognizer = recognizer
    let names = (try? FileManager.default.contentsOfDirectory(atPath: "/Applications")) ?? []
    hints = Array(
      ([
        "Open browser", "Browser", "Annotate this screen", "Clear annotations", "Spotify",
        "Search in Spotify",
        "List open windows", "Here open", "Open X dot com",
        "Open X dot com here", "In this tab",
        "Vivaldi", "Open Vivaldi", "Vivaldi browser", "OpenSkydive", "YouTube", "GitHub", "ChatGPT",
      ] + names.filter { $0.hasSuffix(".app") }.map { String($0.dropLast(4)) }).prefix(90))
  }

  @MainActor private func startAudio(
    id: UUID, receive: @escaping (String, Bool) -> Void,
    level: @escaping (Double) -> Void, failed: @escaping (String) -> Void, enableDuplex: Bool
  ) async throws {
    if enableDuplex {
      do {
        try startAudioEngine(id: id, level: level)
      } catch {
        fallBackToDirectInput()
        try await startMicrophone(id: id, level: level)
      }
    } else {
      try await startMicrophone(id: id, level: level)
    }
    guard token == id else { return }
    self.receive = receive
    self.failed = failed
    startSegment()
  }

  @MainActor private func startAudioEngine(
    id: UUID, level: @escaping (Double) -> Void
  ) throws {
    let engine = AVAudioEngine()
    let mic = engine.inputNode
    do {
      try mic.setVoiceProcessingEnabled(true)
      let node = AVAudioPlayerNode()
      engine.attach(node)
      engine.connect(node, to: engine.mainMixerNode, format: ReplyOutput.format)
      let format = mic.outputFormat(forBus: 0)
      guard format.sampleRate > 0, format.channelCount > 0 else {
        throw Problem("Choose an available microphone in Sound settings.")
      }
      installInputTap(engine: engine, format: format, id: id, usingWhisper: whisper != nil, level: level)
      self.engine = engine
      replyOutput = ReplyOutput(node: node)
      engine.prepare()
      try engine.start()
    } catch {
      if self.engine === engine {
        engine.stop()
        mic.removeTap(onBus: 0)
        self.engine = nil
        replyOutput = nil
      }
      throw error
    }
  }

  @MainActor private func installInputTap(
    engine: AVAudioEngine, format: AVAudioFormat, id: UUID, usingWhisper: Bool,
    level: @escaping (Double) -> Void
  ) {
    let rate = format.sampleRate
    let input = SpeechInput()
    self.input = input
    engine.inputNode.installTap(onBus: 0, bufferSize: 1024, format: format) { [weak self, weak engine] buffer, _ in
      if !usingWhisper { input.append(buffer) }
      if buffer.frameLength > 0, let samples = buffer.floatChannelData?[0] {
        var energy: Float = 0
        for i in stride(from: 0, to: Int(buffer.frameLength), by: 8) {
          energy += samples[i] * samples[i]
        }
        let rms = sqrt(Double(energy) / Double(max(1, buffer.frameLength / 8)))
        let volume = min(1, rms * 12)
        let frame = Array(UnsafeBufferPointer(start: samples, count: Int(buffer.frameLength)))
        DispatchQueue.main.async { [weak self] in
          guard let self, let engine, self.engine === engine, self.token == id else { return }
          if self.replyAudioPlaying {
            if self.canInterruptReply {
              self.listenDuringReply(frame, rate: rate, rms: rms, format: format)
              level(volume)
            } else {
              level(0)
            }
            return
          }
          self.processInput(frame, rate: rate, rms: rms, level: level)
        }
      }
    }
  }

  @MainActor private func startMicrophone(id: UUID, level: @escaping (Double) -> Void) async throws {
    let input = SpeechInput()
    self.input = input
    let usingWhisper = whisper != nil
    let capture = MicrophoneCapture { [weak self] buffer, samples, rate in
      if !usingWhisper { input.append(buffer) }
      let rms = Self.rms(samples)
      DispatchQueue.main.async { [weak self] in
        guard let self, self.token == id, self.microphone != nil else { return }
        if self.replyAudioPlaying {
          level(0)
          return
        }
        self.processInput(samples, rate: rate, rms: rms, level: level)
      }
    }
    microphone = capture
    try await capture.start()
  }

  private static func rms(_ samples: [Float]) -> Double {
    let sum = stride(from: 0, to: samples.count, by: 8).reduce(Float(0)) { energy, i in
      energy + samples[i] * samples[i]
    }
    return sqrt(Double(sum) / Double(max(1, (samples.count + 7) / 8)))
  }

  @MainActor private func processInput(
    _ samples: [Float], rate: Double, rms: Double, level: (Double) -> Void
  ) {
    let volume = min(1, rms * 12)
    if volume > 0.16 { lastSound = ProcessInfo.processInfo.systemUptime }
    level(volume)
    whisper?.append(samples, rate: rate, rms: rms)
  }

  @MainActor private func listenDuringReply(
    _ samples: [Float], rate: Double, rms: Double, format: AVAudioFormat
  ) {
    let duration = Double(samples.count) / rate
    replyOnset = rms >= 0.007 ? replyOnset + duration : 0
    replyPreroll.append(contentsOf: samples)
    let excess = replyPreroll.count - Int(rate * 0.17)
    if excess > 0 { replyPreroll.removeFirst(excess) }
    guard replyOnset >= 0.085, let onReplyInterruption else { return }
    let first = replyPreroll
    onReplyInterruption()
    lastSound = ProcessInfo.processInfo.systemUptime
    if let whisper {
      whisper.append(first, rate: rate, rms: rms)
    } else if format.channelCount == 1,
      let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(first.count)),
      let channel = buffer.floatChannelData?[0]
    {
      buffer.frameLength = AVAudioFrameCount(first.count)
      first.withUnsafeBufferPointer { source in
        if let data = source.baseAddress { channel.update(from: data, count: source.count) }
      }
      input.append(buffer)
    }
  }

  // A silent recognition segment is not a user request to stop recording.
  static func isQuietSegment(_ error: NSError) -> Bool {
    (error.domain == "kAFAssistantErrorDomain" && error.code == 1110)
      || (error.domain == SFSpeechErrorDomain && error.code == SFSpeechError.Code.timeout.rawValue)
  }

  // A settled partial ends this turn even if Apple hasn't emitted a final.
  // Keep the engine and its tap alive. Invalidate old callbacks before switching
  // audio to the new request, so the previous final cannot execute twice.
  @MainActor func startSegment() {
    guard !replyAudioPlaying, let recognizer, captureRunning, let receive, let failed else { return }
    rotation?.cancel()
    generation = UUID()
    let id = generation
    let request = SFSpeechAudioBufferRecognitionRequest()
    request.requiresOnDeviceRecognition = true
    request.shouldReportPartialResults = true
    request.taskHint = .unspecified
    request.contextualStrings = hints
    let previousRequest = self.request
    let previousTask = task
    input.select(request)
    self.request = request
    partial = ""
    rotation = Task { [weak self] in
      try? await Task.sleep(for: .seconds(54))
      guard !Task.isCancelled, let self, self.generation == id, !self.replyAudioPlaying else { return }
      receive(self.partial, true)
      guard self.generation == id else { return }
      self.startSegment()
    }
    task = recognizer.recognitionTask(with: request) { [weak self] result, error in
      DispatchQueue.main.async {
        guard let self, self.generation == id, !self.replyAudioPlaying else { return }
        if let result {
          let best = result.bestTranscription.formattedString
          var command = best
          if Intent.strip(Intent.clean(best), Intent.opening) != Intent.clean(best),
            Intent.namedBrowser(in: best) == nil, Intent.appCommand(best) == nil,
            let match = result.transcriptions.prefix(4).map({ $0.formattedString }).first(where: {
              Intent.appCommand($0) == "Vivaldi"
            })
          {
            command = match
          }
          if !command.isEmpty {
            self.partial = command
          }
          receive(self.partial, result.isFinal)
          if result.isFinal && self.captureRunning && self.generation == id {
            self.startSegment()
          }
        } else if let error {
          if Self.isQuietSegment(error as NSError) {
            receive(self.partial, true)
            if self.captureRunning && self.generation == id {
              self.startSegment()
            }
          } else {
            failed(error.localizedDescription)
          }
        }
      }
    }
    previousRequest?.endAudio()
    previousTask?.cancel()
  }
}
