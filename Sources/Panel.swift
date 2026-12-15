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
    let width = geometry.frame(bodyHeight: 1).width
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
    .onChange(of: s.focus) { _, _ in focused = true }
    .onChange(of: s.compact) { _, compact in if compact { focused = false } }
    .onChange(of: s.voiceRow) { _, active in if active { focused = false } }
  }
  private var micTitle: String {
    s.finishingSpeech ? "Finishing" : s.listening ? "Finish speaking" : "Start listening"
  }
  private var voiceText: String {
    if !s.transcript.isEmpty { return s.transcript }
    if s.finishingSpeech { return "Finishing…" }
    return s.microphoneReady ? "Listening…" : "Starting microphone…"
  }
  private var content: some View {
    VStack(spacing: 0) {
      if !s.review.isEmpty {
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
      if s.review.isEmpty {
        HStack(spacing: 8) {
          if s.voiceRow {
            HStack(spacing: 2) {
              ForEach(0..<9, id: \.self) { i in
                let gain = [0.23, 0.5, 0.8, 0.36, 1, 0.65, 0.43, 0.76, 0.28][i]
                Capsule().fill(.cyan)
                  .frame(width: 2.5, height: 3 + gain * (reduced ? 14 : max(4, s.level * 25)))
              }
            }
            .animation(reduced ? nil : .linear(duration: 0.085), value: s.level)
            .accessibilityHidden(true)
            Text(verbatim: voiceText).font(.system(size: 14, weight: .medium))
              .lineLimit(1).truncationMode(.head)
              .foregroundStyle(.white.opacity(s.transcript.isEmpty ? 0.74 : 1))
              .frame(maxWidth: .infinity, alignment: .leading)
          } else {
            Button {
              s.settings()
            } label: {
              Image(systemName: "slider.horizontal.3").frame(width: 24, height: 32)
            }.help("Personal AI").accessibilityLabel("Personal AI")
            Button {
              s.share()
            } label: {
              Image(systemName: "macwindow").frame(width: 24, height: 32)
            }.help("Share Window").accessibilityLabel("Share Window")
            Rectangle().fill(.white.opacity(0.14)).frame(width: 1, height: 16)
            TextField("Ask OpenSkydive…", text: $s.draft)
              .font(.system(size: 14)).foregroundStyle(.white).textFieldStyle(.plain)
              .focused($focused).onSubmit { s.submit(s.draft) }
            if !s.draft.isEmpty {
              Button {
                s.submit(s.draft)
              } label: {
                Image(systemName: "arrow.up.circle.fill").font(.system(size: 24)).foregroundStyle(
                  .cyan)
              }.help("Send").accessibilityLabel("Send")
            }
          }
          Button {
            s.toggleMicrophone()
          } label: {
            Image(systemName: "mic.fill").font(.system(size: 15, weight: .semibold))
              .foregroundStyle(s.voiceRow ? Color.black : Color.white)
              .frame(width: 32, height: 32)
              .background(s.voiceRow ? Color.cyan : Color.white.opacity(0.10), in: Circle())
              .contentShape(Circle())
          }
          .help(micTitle).accessibilityLabel(micTitle)
          .disabled(s.finishingSpeech)
        }.buttonStyle(.plain).foregroundStyle(.white.opacity(0.76))
          .animation(reduced ? nil : .easeInOut(duration: 0.16), value: s.voiceRow)
          .padding(.leading, 11).padding(.trailing, 5).frame(height: 42)
          .background(.white.opacity(0.095), in: RoundedRectangle(cornerRadius: 14))
          .overlay(
            RoundedRectangle(cornerRadius: 14).strokeBorder(
              (focused || s.voiceRow) ? Color.cyan.opacity(0.65) : Color.white.opacity(0.12))
          )
          .frame(height: 48)
      }
    }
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
