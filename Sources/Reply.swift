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
  func silence(resume: Bool = false) {
    let restart = speaking && listening && resume
    speechTask?.cancel()
    speechTask = nil
    speaking = false
    if restart { startListening() }
  }
  func readReply() {
    if speaking {
      silence(resume: true)
      return
    }
    guard !answer.isEmpty else { return }
    let text = Self.spokenText(answer)
    quiet?.cancel()
    voice.stop()
    level = 0
    speaking = true
    speechTask = Task {
      do {
        _ = try await Child().run(
          URL(fileURLWithPath: "/usr/bin/say"), [], input: text, timeout: 150)
        try await Task.sleep(for: .milliseconds(300))
      } catch { if Task.isCancelled { return } }
      guard !Task.isCancelled else { return }
      speaking = false
      speechTask = nil
      if listening { startListening() }
    }
  }
}
