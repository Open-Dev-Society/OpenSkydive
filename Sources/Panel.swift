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
      .animation(minimumInterval: 1 / (busy || listening ? 60.0 : 24.0), paused: reduced)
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

struct CapsuleBackground: ViewModifier {
  func body(content: Content) -> some View {
    content.background(.white.opacity(0.29), in: Capsule()).background(
      .ultraThinMaterial, in: Capsule()
    )
    .overlay(Capsule().stroke(.white.opacity(0.38), lineWidth: 0.7))
    .shadow(color: .black.opacity(0.12), radius: 5, y: 2)
  }
}

struct PanelView: View {
  @ObservedObject var s: Session
  @FocusState var focused: Bool
  @State var over = false
  var resize: (CGSize) -> Void
  var drag: (CGSize, Bool) -> Void
  var body: some View {
    VStack(spacing: 0) {
      ZStack {
        Orb(listening: s.listening, busy: s.busy, volume: s.level)
          .contentShape(Circle()).onTapGesture {
            if s.expanded && !s.active { s.toggleVoice() } else { s.typeMode() }
          }.gesture(
            DragGesture(minimumDistance: 5, coordinateSpace: .global).onChanged {
              drag($0.translation, false)
            }.onEnded { drag($0.translation, true) }
          )
          .accessibilityLabel("OpenSkydive").help("Click to switch input · Drag to reposition")
        if over {
          Button {
            s.hide()
          } label: {
            Image(systemName: "xmark").font(.system(size: 10, weight: .semibold)).frame(
              width: 21, height: 21
            ).background(.regularMaterial, in: Circle())
          }
          .buttonStyle(.plain).offset(x: -41, y: -11).help("Hide OpenSkydive")
        }
      }.frame(height: 70).zIndex(1)
      if s.active {
        HStack(spacing: 8) {
          Text(s.label).font(.system(size: 13, weight: .medium)).lineLimit(1).onTapGesture {
            s.typeMode()
          }
          Button {
            s.stop()
          } label: {
            RoundedRectangle(cornerRadius: 2).fill(Color(nsColor: .windowBackgroundColor)).frame(
              width: 8, height: 8
            ).frame(width: 20, height: 20).background(.primary, in: Circle())
          }.buttonStyle(.plain).help("Stop · Esc twice").accessibilityLabel("Stop")
        }.padding(.leading, 13).padding(.trailing, 7).frame(height: 34).modifier(
          CapsuleBackground()
        ).environment(\.colorScheme, .light).offset(y: -11)
      }
      if !s.transcript.isEmpty {
        Text(s.transcript).lineLimit(1).truncationMode(.head).padding(.horizontal, 12).frame(
          height: 28
        ).modifier(CapsuleBackground()).frame(height: 32)
      }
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
      if !s.answer.isEmpty {
        VStack(alignment: .leading, spacing: 5) {
          HStack(alignment: .top) {
            ScrollView {
              Text(s.answer).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading)
            }
            Button {
              s.silence(resume: true)
              s.answer = ""
              s.marker(nil, "")
            } label: {
              Image(systemName: "xmark").foregroundStyle(.secondary)
            }.buttonStyle(.plain).help("Dismiss reply")
          }
          HStack {
            if !s.lastRequest.isEmpty {
              Button {
                s.editLast()
              } label: {
                Label(s.lastRequest, systemImage: "pencil").lineLimit(1).truncationMode(.middle)
              }
              .buttonStyle(.plain).foregroundStyle(.secondary).help("Edit request")
            }
            Spacer()
            Button {
              s.readReply()
            } label: {
              Image(systemName: s.speaking ? "speaker.slash.fill" : "speaker.wave.2.fill")
            }.buttonStyle(.plain).help(s.speaking ? "Stop speaking" : "Read aloud")
            if s.blockedByAccess && !s.permissions.ready && !s.accessNeeded {
              Button("Open Settings") { s.openAccess() }
            }
            if s.browserHelp { Button("Connected window") { s.connectedWindow() } }
            if s.accessNeeded {
              if !s.lastRequest.isEmpty { Button("Retry") { s.submit(s.lastRequest) } }
            }
          }.font(.caption)
        }.padding(14).frame(height: 102).background(
          .regularMaterial, in: RoundedRectangle(cornerRadius: 20)
        ).frame(height: 110)
      }
      if let shot = s.attachment { SharePreview(attachment: shot, session: s, profiles: s.models) }
      if s.expanded {
        HStack(spacing: 7) {
          Button {
            s.settings()
          } label: {
            Image(systemName: "slider.horizontal.3").frame(width: 26, height: 30)
          }.help("Personal AI")
          Button {
            s.share()
          } label: {
            Image(systemName: "macwindow").frame(width: 26, height: 30)
          }.help("Share Window").accessibilityLabel("Share Window")
          TextField(s.busy ? "Guide OpenSkydive…" : "Ask OpenSkydive…", text: $s.draft)
            .font(.system(size: 15)).textFieldStyle(.plain).focused($focused)
            .onSubmit { s.submit(s.draft) }
          Button {
            s.toggleVoice()
          } label: {
            Image(systemName: "mic").font(.system(size: 16, weight: .medium)).frame(
              width: 28, height: 32)
          }.help("Voice · ⌘D")
          if !s.draft.isEmpty {
            Button {
              s.submit(s.draft)
            } label: {
              Image(systemName: "arrow.up.circle.fill").font(.system(size: 27))
            }.help("Send")
          }
        }.buttonStyle(.plain).padding(.leading, 12).padding(.trailing, 9).frame(height: 44)
          .modifier(CapsuleBackground()).frame(height: 50)
          .onAppear { focused = true }
      }
    }.frame(width: s.width, height: s.height, alignment: .top).padding(10)
      .onHover { over = $0 }
      .onChange(of: s.focus) { _, _ in focused = true }
      .onChange(of: CGSize(width: s.width, height: s.height), initial: true) { _, size in
        resize(size)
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

struct PointView: View {
  var name: String
  var flip = false
  var up = false
  var body: some View {
    HStack(alignment: .top, spacing: 0) {
      Pointer().fill(
        LinearGradient(
          colors: [.cyan, .indigo], startPoint: .topLeading,
          endPoint: .bottomTrailing)
      )
      .overlay(Pointer().stroke(.white, lineWidth: 1.6)).frame(width: 24, height: 24)
      .shadow(color: .indigo.opacity(0.6), radius: 4, y: 2)
      Text(name).font(.callout.weight(.medium)).lineLimit(1).foregroundStyle(.white)
        .padding(.horizontal, 10).padding(.vertical, 5)
        .background(.black.opacity(0.88), in: Capsule())
        .scaleEffect(x: flip ? -1 : 1, y: up ? -1 : 1).padding(.top, 19)
    }.frame(width: 265, height: 55, alignment: .topLeading)
      .scaleEffect(x: flip ? -1 : 1, y: up ? -1 : 1)
  }
}
