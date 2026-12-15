import AVFoundation
import Speech

final class Voice {
  private var engine: AVAudioEngine?
  private var task: SFSpeechRecognitionTask?
  private var request: SFSpeechAudioBufferRecognitionRequest?
  private var token = UUID()
  private var recognizer: SFSpeechRecognizer?
  func endCapture() {
    if engine == nil { token = UUID() }
    engine?.stop()
    engine?.inputNode.removeTap(onBus: 0)
    engine = nil
    request?.endAudio()
    request = nil
  }
  func stop() {
    token = UUID()
    endCapture()
    task?.cancel()
    task = nil
    recognizer = nil
  }
  @MainActor func begin(
    receive: @escaping (String, Bool) -> Void, level: @escaping (Double) -> Void,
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
    else { throw Problem("On-device speech is unavailable. Enable Dictation or use typing.") }
    self.recognizer = recognizer
    let request = SFSpeechAudioBufferRecognitionRequest()
    request.requiresOnDeviceRecognition = true
    request.shouldReportPartialResults = true
    request.taskHint = .dictation
    let names = (try? FileManager.default.contentsOfDirectory(atPath: "/Applications")) ?? []
    request.contextualStrings = Array(
      ([
        "Annotate this screen", "Clear annotations", "Spotify", "Search in Spotify",
        "List open windows", "Here open", "Open X dot com",
        "Open X dot com here", "In this tab",
        "Vivaldi", "Open Vivaldi", "Vivaldi browser", "OpenSkydive", "YouTube", "GitHub", "ChatGPT",
      ] + names.filter { $0.hasSuffix(".app") }.map { String($0.dropLast(4)) }).prefix(90))
    self.request = request
    let engine = AVAudioEngine()
    let mic = engine.inputNode
    let format = mic.outputFormat(forBus: 0)
    guard format.sampleRate > 0, format.channelCount > 0 else {
      throw Problem("Choose an available microphone in Sound settings.")
    }
    mic.installTap(onBus: 0, bufferSize: 1024, format: format) { [weak self] buffer, _ in
      request.append(buffer)
      if let samples = buffer.floatChannelData?[0] {
        var peak: Float = 0
        for i in stride(from: 0, to: Int(buffer.frameLength), by: 8) {
          peak = max(peak, abs(samples[i]))
        }
        let volume = min(1, Double(peak) * 6)
        DispatchQueue.main.async { if self?.token == id { level(volume) } }
      }
    }
    self.engine = engine
    task = recognizer.recognitionTask(with: request) { [weak self] result, error in
      DispatchQueue.main.async {
        guard self?.token == id else { return }
        if let result {
          let best = result.bestTranscription.formattedString
          var command = best
          if Intent.appCommand(best) == nil, Intent.namedBrowser(in: best) == nil,
            let match = result.transcriptions.prefix(4).map({ $0.formattedString }).first(where: {
              Intent.appCommand($0) == "Vivaldi"
            }),
            Intent.strip(Intent.clean(best), Intent.opening) != Intent.clean(best)
          {
            command = match
          }
          receive(command, result.isFinal)
        } else if let error {
          failed(error.localizedDescription)
        }
      }
    }
    engine.prepare()
    try engine.start()
  }
}
