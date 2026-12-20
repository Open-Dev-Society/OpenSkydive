import SwiftUI

struct Pointer: Shape {
  func path(in rect: CGRect) -> Path {
    var p = Path()
    p.move(to: CGPoint(x: 4, y: 0.7))
    p.addCurve(
      to: CGPoint(x: 19.7, y: 6), control1: CGPoint(x: 8, y: 1.6), control2: CGPoint(x: 16, y: 4.2))
    p.addCurve(
      to: CGPoint(x: 18.9, y: 12.4), control1: CGPoint(x: 23.3, y: 7.5),
      control2: CGPoint(x: 22.5, y: 11.3))
    p.addLine(to: CGPoint(x: 14.9, y: 13.6))
    p.addQuadCurve(to: CGPoint(x: 13.3, y: 15.5), control: CGPoint(x: 13.7, y: 13.9))
    p.addLine(to: CGPoint(x: 12.4, y: 19.2))
    p.addCurve(
      to: CGPoint(x: 5.9, y: 19.9), control1: CGPoint(x: 11.5, y: 23.1),
      control2: CGPoint(x: 7.1, y: 23.1))
    p.addLine(to: CGPoint(x: 0.5, y: 4.8))
    p.addCurve(
      to: CGPoint(x: 4, y: 0.7), control1: CGPoint(x: -0.4, y: 1.7), control2: CGPoint(x: 1.1, y: 0)
    )
    p.closeSubpath()
    return p.applying(CGAffineTransform(scaleX: rect.width / 22, y: rect.height / 22))
  }
}

struct Petals: Shape {
  var phase: Double
  var strength: Double
  func path(in rect: CGRect) -> Path {
    var path = Path()
    for i in 0...180 {
      let a = Double(i) * Double.pi / 90
      let r =
        rect.width
        * (0.444 + 0.041 * cos(6 * a + phase) + strength * 0.018 * sin(3 * a - phase * 1.3))
      let pt = CGPoint(x: rect.midX + r * cos(a), y: rect.midY + r * sin(a))
      if i == 0 { path.move(to: pt) } else { path.addLine(to: pt) }
    }
    path.closeSubpath()
    return path
  }
}

struct Bloom: View {
  var phase: Double
  var power: Double
  var body: some View {
    let shape = Petals(phase: phase, strength: power)
    ZStack {
      shape.fill(.white.opacity(0.56)).blur(radius: 1.7)
      ZStack {
        shape.fill(
          AngularGradient(
            colors: [.cyan, .blue, .indigo, .purple, .blue, .cyan],
            center: .center, angle: .radians(phase)))
        shape.fill(
          RadialGradient(
            colors: [Color.indigo.opacity(0.4), .clear],
            center: UnitPoint(x: 0.5 + sin(phase) * 0.24, y: 0.6 + cos(phase) * 0.2),
            startRadius: 1, endRadius: 24))
      }.scaleEffect(0.91).drawingGroup().blur(radius: 2.2)
      shape.stroke(.white.opacity(0.23), lineWidth: 1.25).blur(radius: 1.1)
      Pointer().fill(Color(red: 0.035, green: 0.09, blue: 0.24)).frame(width: 20, height: 20)
        .offset(x: 0.8, y: 1)
    }.frame(width: 62, height: 62).scaleEffect(0.985 + power * 0.105)
  }
}
struct Orb: View {
  var listening: Bool
  var busy: Bool
  var volume: Double
  @Environment(\.accessibilityReduceMotion) var reduced
  var body: some View {
    TimelineView(
      .animation(
        minimumInterval: 1 / (busy || listening ? 60.0 : 24.0),
        paused: reduced || (!busy && !listening))
    ) { frame in
      let t = frame.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 3600)
      Bloom(
        phase: reduced ? 0 : t * (busy ? 4.6 : listening ? 2.6 : 1.15),
        power: reduced ? 0 : (listening ? volume : 0.16 + sin(t * 2) * 0.12)
      )
      .animation(.linear(duration: 0.12), value: volume)
    }
  }
}

struct PanelView: View {
  @ObservedObject var s: Session
  let geometry: NotchGeometry
  @FocusState private var focused: Bool
  @Environment(\.accessibilityReduceMotion) private var reduced
  var body: some View {
    let size = geometry.frame(bodyHeight: s.bodyHeight).size
    let width = geometry.frame(bodyHeight: max(1, s.bodyHeight)).width
    VStack(spacing: 0) {
      Island(session: s, geometry: geometry)
      if !s.compact {
        content
          .padding(.horizontal, 20).padding(.bottom, 12)
          .frame(width: width)
          .transition(.opacity.combined(with: .offset(y: reduced ? 0 : -8)))
      }
    }
    .frame(width: size.width, height: size.height, alignment: .top)
    .background(.black)
    .clipShape(NotchSilhouette())
    .animation(
      reduced ? nil : .timingCurve(0.2, 0.8, 0.24, 1, duration: s.compact ? 0.16 : 0.21),
      value: s.compact
    )
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    .environment(\.colorScheme, .dark)
    .ignoresSafeArea()
  }
  private var micTitle: String {
    s.listening ? "Stop listening" : "Start listening"
  }
  private var voiceText: String {
    if !s.microphoneReady { return s.micStatus }
    if !s.heardText.isEmpty { return s.heardText }
    return s.busy ? "Listening · " + s.status : s.micStatus
  }
  private var content: some View {
    VStack(spacing: 0) {
      if s.notchReview {
        VStack(alignment: .leading, spacing: 8) {
          ScrollView {
            Text(s.review).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading)
          }
          HStack {
            Spacer()
            Button("Cancel") { s.stop() }
            Button("Allow once") { s.approve(true) }.buttonStyle(.borderedProminent)
          }
        }.padding(14).frame(height: 138).background(
          .regularMaterial, in: RoundedRectangle(cornerRadius: 20)
        ).frame(height: 146)
      }
      if s.screenSetup { ScreenCard(s: s) } else if s.accessNeeded { AccessCard(s: s) }
      if let shot = s.attachment { SharePreview(attachment: shot, session: s, profiles: s.models) }
      if let name = s.liveWindowName {
        HStack {
          Label("Live · " + name, systemImage: "rectangle.inset.filled.and.person.filled")
            .lineLimit(1).foregroundStyle(.cyan)
          Spacer()
          Button("Stop sharing") { s.picker.stopLive() }.controlSize(.small)
        }.font(.caption).padding(.horizontal, 8).frame(height: 34)
      }
      if !s.notchReview { commandBar }
    }
  }

  private var commandBar: some View {
    HStack(spacing: 9) {
      if s.typing {
        TextField("Ask OpenSkydive…", text: $s.draft, axis: .vertical)
          .textFieldStyle(.plain).font(.system(size: 15)).lineLimit(1...5)
          .fixedSize(horizontal: false, vertical: true)
          .focused($focused).onAppear { focused = true }
          .accessibilityLabel("Command")
          .onGeometryChange(for: CGFloat.self) {
            ceil($0.size.height)
          } action: { height in
            guard s.typing else { return }
            s.inputHeight = min(108, max(44, height + 20))
          }
          .transition(.opacity)
      } else {
        Button {
          s.toggleMicrophone()
        } label: {
          HStack(spacing: 12) {
            if s.listening {
              VoiceMeter(level: s.level, ready: s.microphoneReady)
            } else {
              Image(systemName: "waveform").font(.system(size: 18, weight: .medium))
                .foregroundStyle(.white.opacity(0.52)).frame(width: 34)
                .accessibilityHidden(true)
            }
            Text(verbatim: s.listening ? voiceText : "Click to speak")
              .font(.system(size: 15, weight: .medium)).lineLimit(1).truncationMode(.head)
              .frame(maxWidth: .infinity, alignment: .leading)
          }.frame(height: 40).contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityLabel(micTitle)
          .accessibilityValue(s.listening ? voiceText : "")
      }
      Button {
        if s.typing { s.switchToVoice() } else { s.toggleMicrophone() }
      } label: {
        Image(systemName: s.listening ? "mic.slash.fill" : "mic.fill")
          .font(.system(size: s.listening ? 14 : 15, weight: .semibold))
          .foregroundStyle(s.listening ? Color.black : Color.white)
          .frame(width: 34, height: 34)
          .background(s.listening ? Color.cyan : Color.white.opacity(0.09), in: Circle())
      }.buttonStyle(.plain).help(micTitle).accessibilityLabel(micTitle)
      if s.typing {
        Button {
          s.sendDraft()
        } label: {
          Image(systemName: "arrow.up").font(.system(size: 16, weight: .bold))
            .foregroundStyle(.black).frame(width: 34, height: 34)
            .background(.cyan, in: Circle())
        }.buttonStyle(.plain).disabled(
          s.draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        )
        .accessibilityLabel("Run command").help("Return to run · Shift-Return for a new line")
      } else if s.listening && s.busy {
        CancelVoiceTask(cancel: s.cancelActions)
      } else {
        Button {
          s.showInput()
        } label: {
          Image(systemName: "keyboard").font(.system(size: 16, weight: .medium))
            .frame(width: 34, height: 34).contentShape(Rectangle())
        }.buttonStyle(.plain).disabled(s.busy)
          .help(s.listening ? "Stop listening and type" : "Type a command")
          .accessibilityLabel(s.listening ? "Stop listening and type" : "Type a command")
      }
    }
    .padding(.leading, 16).padding(.trailing, 7)
    .frame(height: s.barHeight)
    .background(
      Color.white.opacity(0.095), in: RoundedRectangle(cornerRadius: 22, style: .continuous)
    )
    .overlay(
      RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(
        s.listening || s.typing ? Color.cyan.opacity(0.56) : Color.white.opacity(0.14))
    )
    .animation(reduced ? nil : .easeInOut(duration: 0.15), value: s.typing)
    .animation(reduced ? nil : .easeInOut(duration: 0.13), value: s.barHeight)
    .frame(height: s.barHeight + 4)
  }
}

func openPrivacy(_ service: String) {
  if service == "Accessibility" && !AXIsProcessTrusted() {
    let options =
      [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
    _ = AXIsProcessTrustedWithOptions(options)
  }
  if service == "ScreenCapture" && !CGPreflightScreenCaptureAccess() {
    _ = CGRequestScreenCaptureAccess()
  }
  NSWorkspace.shared.open(
    URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_" + service)!)
}
