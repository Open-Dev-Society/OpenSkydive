import SwiftUI

struct VoiceMeter: View {
  let level: Double
  let ready: Bool
  @Environment(\.accessibilityReduceMotion) private var reduced

  var body: some View {
    HStack(spacing: 2.5) {
      ForEach(0..<7, id: \.self) { index in
        let gain = [0.22, 0.48, 0.81, 1.0, 0.69, 0.46, 0.27][index]
        let intensity = reduced ? 0.44 : min(1, sqrt(max(0, level)))
        Capsule().fill(ready ? Color.cyan : Color.secondary)
          .frame(width: 2.5, height: ready ? 3 + gain * (4 + 16 * intensity) : 3)
      }
    }
    .frame(width: 34, height: 24)
    .animation(reduced ? nil : .linear(duration: 0.08), value: level)
    .accessibilityHidden(true)
  }
}

extension Session {
  var micStatus: String {
    if micReconnecting { return "Reconnecting mic…" }
    if voice.replyAudioPlaying { return "Speaking…" }
    if !microphoneReady { return lastAudio == nil ? "Starting…" : "No audio" }
    if transcribing { return "Decoding…" }
    return "Listening"
  }
  var showVoiceIndicator: Bool { listening && (compact || !review.isEmpty) }
  var heardText: String { transcript.isEmpty ? lastHeard : transcript }
}

// This stays in the usable display area even when the menu strip is hidden.
// Neither the meter nor the stop button takes keyboard focus from the target.
struct VoiceIndicator: View {
  @ObservedObject var session: Session
  static let size = CGSize(width: 338, height: 46)

  var body: some View {
    HStack(spacing: 4) {
      Button {
        session.endListening()
      } label: {
        HStack(spacing: 9) {
          VoiceMeter(level: session.level, ready: session.microphoneReady)
          VStack(alignment: .leading, spacing: 1) {
            if !session.heardText.isEmpty {
              Text(verbatim: session.heardText).font(.system(size: 13, weight: .medium))
                .lineLimit(1).truncationMode(.head)
            }
            Text(session.micStatus)
              .font(.system(size: session.heardText.isEmpty ? 13 : 10, weight: .semibold))
              .foregroundStyle(session.heardText.isEmpty ? .white : .secondary)
              .lineLimit(1)
          }.frame(maxWidth: .infinity, alignment: .leading)
          Image(systemName: "mic.slash.fill").font(.system(size: 13, weight: .medium))
            .foregroundStyle(.white.opacity(0.82)).frame(width: 28, height: 30)
        }.padding(.leading, 10).frame(height: 36).contentShape(Rectangle())
      }
      .accessibilityLabel("Stop listening")
      .accessibilityValue([session.micStatus, session.heardText].filter { !$0.isEmpty }.joined(separator: ", "))
      .help("Stop listening and keep the current task running")
      Capsule().fill(.white.opacity(0.18)).frame(width: 1, height: 17)
      if session.busy {
        CancelVoiceTask(cancel: session.cancelActions).frame(width: 38)
      } else if session.speaking {
        Button(action: session.silence) {
          Image(systemName: "speaker.slash").font(.system(size: 15, weight: .medium))
            .frame(width: 38, height: 36).contentShape(Rectangle())
        }.accessibilityLabel("Stop speaking").help("Stop speaking and keep listening")
      } else {
        Button {
          session.showInput()
        } label: {
          Image(systemName: "keyboard").font(.system(size: 16, weight: .medium))
            .frame(width: 38, height: 36).contentShape(Rectangle())
        }.accessibilityLabel("Stop listening and type").help("Stop listening and type")
      }
    }
    .buttonStyle(.plain)
    .padding(.horizontal, 6)
    .frame(width: Self.size.width, height: Self.size.height)
    .foregroundStyle(.white)
    .background(Color(white: 0.065).opacity(0.97), in: Capsule())
    .overlay(RoundedRectangle(cornerRadius: 20).strokeBorder(.white.opacity(0.21)))
    .environment(\.colorScheme, .dark)
  }

  static func frame(in area: CGRect, avoiding point: CGPoint?) -> CGRect {
    var rect = CGRect(
      x: floor(area.midX - size.width / 2), y: floor(area.maxY - size.height - 10),
      width: size.width, height: size.height)
    if let point, rect.insetBy(dx: -16, dy: -16).contains(point) {
      rect.origin.y = ceil(area.minY + 12)
    }
    return rect
  }
}

struct CancelVoiceTask: View {
  let cancel: () -> Void
  @Environment(\.accessibilityReduceMotion) private var reduced
  var body: some View {
    Button(action: cancel) {
      TimelineView(.animation(minimumInterval: 1 / 30.0, paused: reduced)) { clock in
        let turn = clock.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 1)
        ZStack {
          Circle().stroke(.white.opacity(0.18), lineWidth: 2)
          Circle().trim(from: 0, to: 0.68)
            .stroke(.cyan, style: StrokeStyle(lineWidth: 2, lineCap: .round))
            .rotationEffect(.degrees(reduced ? 0 : turn * 360))
          RoundedRectangle(cornerRadius: 1.6).fill(.white).frame(width: 8, height: 8)
        }.frame(width: 21, height: 21)
      }.frame(width: 34, height: 34).contentShape(Rectangle())
    }.buttonStyle(.plain).accessibilityLabel("Cancel task").help("Cancel task and keep listening")
  }
}

final class VoiceIndicatorHost: NSHostingView<VoiceIndicator> {
  override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}
