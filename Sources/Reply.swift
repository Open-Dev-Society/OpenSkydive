import Foundation
import AVFoundation

enum SpeechMode: String, CaseIterable {
  case voice = "Voice requests"
  case always = "All replies"
  case off = "Off"
}

extension Session {
  static func spokenText(_ message: String) -> String {
    String(message.prefix(1600))
      .replacingOccurrences(of: "[[", with: "")
      .replacingOccurrences(of: "÷", with: " divided by ")
      .replacingOccurrences(of: "×", with: " times ")
      .replacingOccurrences(of: "=", with: " equals ")
      .replacingOccurrences(of: "**", with: "")
  }
  func silence() {
    speechTask?.cancel()
    speechTask = nil
    voice.replyOutput?.node.stop()
    caramel.stop()
    voice.resumeAfterReply()
    speaking = false
  }
  func prepareReplyVoice() {
    if speechMode != .off && ReplyVoice.current != .system { _ = try? caramel.prepare() }
  }
  func readReply() {
    if speaking {
      silence()
      return
    }
    guard !answer.isEmpty else { return }
    playReply(Self.spokenText(answer))
  }
  func playReply(_ text: String) {
    guard !speaking else { return }
    speaking = true
    speechTask = Task {
      let selected = ReplyVoice.current
      let output = listening ? voice.replyOutput : nil
      var useSystem = selected == .system
      if !useSystem {
        do {
          try await caramel.speak(text, voice: selected, output: output) {
            self.beginReplyAudio(interruptible: output != nil)
          }
        } catch is CancellationError {
          // A new utterance takes precedence over audio that hasn't started.
        } catch {
          useSystem = !caramel.startedPlayback
        }
      }
      if !Task.isCancelled && useSystem {
        let plainText = text.replacingOccurrences(of: #"<p:[0-9]+>"#, with: "", options: .regularExpression)
        if let output {
          do {
            try await playSystemReply(plainText, through: output)
          } catch is CancellationError {
            // The next utterance or the stop control ended this reply.
          } catch {
            if !Task.isCancelled && !voice.replyAudioPlaying && beginReplyAudio() {
              _ = try? await Child().run(URL(fileURLWithPath: "/usr/bin/say"), [],
                input: plainText, timeout: 150)
            }
          }
        } else if beginReplyAudio() {
          _ = try? await Child().run(URL(fileURLWithPath: "/usr/bin/say"), [],
            input: plainText, timeout: 150)
        }
      }
      if voice.replyAudioPlaying { try? await Task.sleep(for: .milliseconds(180)) }
      guard !Task.isCancelled else { return }
      voice.resumeAfterReply()
      speaking = false
      speechTask = nil
    }
  }

  private func playSystemReply(_ text: String, through output: Voice.ReplyOutput) async throws {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false,
      attributes: [.posixPermissions: 0o700])
    defer { try? FileManager.default.removeItem(at: folder) }
    let wav = folder.appendingPathComponent("reply.wav")
    _ = try await Child().run(URL(fileURLWithPath: "/usr/bin/say"),
      ["--file-format=WAVE", "--data-format=LEF32@48000", "-o", wav.path],
      input: text, timeout: 45)
    try Task.checkCancellation()
    let file = try AVAudioFile(forReading: wav)
    guard file.processingFormat.sampleRate == Voice.ReplyOutput.format.sampleRate,
      file.processingFormat.channelCount == Voice.ReplyOutput.format.channelCount,
      let current = voice.replyOutput, current.node === output.node,
      beginReplyAudio(interruptible: true)
    else { throw CancellationError() }
    let (events, completion) = AsyncStream<Void>.makeStream()
    output.node.scheduleFile(file, at: nil, completionCallbackType: .dataPlayedBack) { _ in
      completion.finish()
    }
    output.node.play()
    for await _ in events {}
  }

  private func beginReplyAudio(interruptible: Bool = false) -> Bool {
    guard !listening || (!transcribing && transcript.isEmpty && voice.pauseForReply(interruptible: interruptible)) else {
      return false
    }
    level = 0
    return true
  }
}
