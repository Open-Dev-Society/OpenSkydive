import Foundation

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
      var useSystem = selected == .system
      if !useSystem {
        do {
          try await caramel.speak(text, voice: selected, begin: beginReplyAudio)
        } catch is CancellationError {
          // A new utterance takes precedence over audio that hasn't started.
        } catch {
          useSystem = !caramel.startedPlayback
        }
      }
      if !Task.isCancelled && useSystem && beginReplyAudio() {
        let plainText = text.replacingOccurrences(of: #"<p:[0-9]+>"#, with: "", options: .regularExpression)
        _ = try? await Child().run(
          URL(fileURLWithPath: "/usr/bin/say"), [], input: plainText, timeout: 150)
      }
      if voice.replyAudioPlaying { try? await Task.sleep(for: .milliseconds(180)) }
      guard !Task.isCancelled else { return }
      voice.resumeAfterReply()
      speaking = false
      speechTask = nil
    }
  }

  private func beginReplyAudio() -> Bool {
    guard !listening || (!transcribing && transcript.isEmpty && voice.pauseForReply()) else {
      return false
    }
    level = 0
    return true
  }
}
