import SwiftUI

enum CursorSpeed: String, CaseIterable {
  case slow = "Slow"
  case normal = "Normal"
  case fast = "Fast"
  static var current: Self {
    Self(rawValue: UserDefaults.standard.string(forKey: "cursorSpeed") ?? "") ?? .normal
  }
  var factor: Double {
    switch self {
    case .slow: return 2.2
    case .normal: return 1
    case .fast: return 0.35
    }
  }
}

enum Motion {
  static func arc(from: CGPoint, to: CGPoint, fraction: Double) -> CGPoint {
    let t = min(1, max(0, fraction))
    let u = t * t * (3 - 2 * t)
    let dx = to.x - from.x
    let dy = to.y - from.y
    let bend = min(48, hypot(dx, dy) * 0.10) * 4 * u * (1 - u)
    return CGPoint(x: from.x + dx * u, y: from.y + dy * u - bend)
  }
}

struct NotchGeometry {
  let frame: CGRect
  let wing: CGFloat
  var gap: CGFloat { frame.width - 2 * wing }

  func frame(bodyHeight: CGFloat) -> CGRect {
    guard bodyHeight > 0 else { return frame }
    let width = max(436, frame.width + 104)
    return CGRect(
      x: floor(frame.midX - width / 2), y: frame.minY - bodyHeight, width: width,
      height: frame.height + bodyHeight)
  }
  init(screen: NSScreen) {
    self.init(
      display: screen.frame, left: screen.auxiliaryTopLeftArea,
      right: screen.auxiliaryTopRightArea, menuHeight: NSStatusBar.system.thickness)
  }
  init(display: CGRect, left: CGRect?, right: CGRect?, menuHeight: CGFloat) {
    if let left, let right, right.minX > left.maxX, min(left.height, right.height) > 0 {
      // NSPanel rounds its edges to whole points. Round inward at the bottom
      // so a 33.5-point menu strip never produces a row of pixels below it.
      let strip = min(left.height, right.height)
      let height = floor(strip)
      wing = left.maxX - floor(left.maxX - ceil(strip * 1.25))
      frame = CGRect(
        x: left.maxX - wing, y: display.maxY - height,
        width: right.minX - left.maxX + 2 * wing, height: height)
    } else {
      let height = floor(max(22, menuHeight))
      wing = ceil(height * 1.25)
      frame = CGRect(
        x: floor(display.midX - wing), y: display.maxY - height, width: 2 * wing, height: height)
    }
  }
}

struct NotchSilhouette: Shape {
  func path(in r: CGRect) -> Path {
    let shoulder = min(9, r.height * 0.17)
    let corner = min(22, r.height * 0.42)
    var p = Path()
    p.move(to: .zero)
    p.addQuadCurve(to: CGPoint(x: shoulder, y: shoulder), control: CGPoint(x: shoulder, y: 0))
    p.addLine(to: CGPoint(x: shoulder, y: r.height - corner))
    p.addQuadCurve(
      to: CGPoint(x: shoulder + corner, y: r.height),
      control: CGPoint(x: shoulder, y: r.height))
    p.addLine(to: CGPoint(x: r.width - shoulder - corner, y: r.height))
    p.addQuadCurve(
      to: CGPoint(x: r.width - shoulder, y: r.height - corner),
      control: CGPoint(x: r.width - shoulder, y: r.height))
    p.addLine(to: CGPoint(x: r.width - shoulder, y: shoulder))
    p.addQuadCurve(to: CGPoint(x: r.width, y: 0), control: CGPoint(x: r.width - shoulder, y: 0))
    p.closeSubpath()
    return p
  }
}

struct Island: View {
  @ObservedObject var session: Session
  let geometry: NotchGeometry
  @Environment(\.accessibilityReduceMotion) private var reduced
  @State private var hovering = false
  var body: some View {
    let height = geometry.frame.height
    HStack(spacing: 0) {
      Button {
        if session.expanded {
          session.hide()
        } else {
          session.showVoice()
        }
      } label: {
        Orb(listening: session.listening, busy: session.busy, volume: session.level)
          .scaleEffect(height * 0.72 / 62).frame(width: geometry.wing, height: height)
          .overlay(alignment: .trailing) {
            if session.liveDisplayCount > 0 {
              Circle().fill(.orange).frame(width: 6, height: 6).padding(.trailing, 3)
                .accessibilityHidden(true)
            }
          }
          .offset(x: 2).contentShape(Rectangle())
      }.buttonStyle(.plain)
        .help("Microphone controls")
        .accessibilityLabel("OpenSkydive microphone controls")
        .accessibilityValue(session.liveDisplayCount > 0 ? "Sharing all displays live" : "")
      // The camera cutout occupies this entire span. Never put content beneath it.
      Color.clear.frame(width: geometry.gap, height: height).accessibilityHidden(true)
      Button {
        session.useRightControl()
      } label: {
        Group {
          if session.listening && !session.microphoneReady {
            Image(systemName: "mic.badge.xmark").foregroundStyle(.orange)
          } else if session.listening && !session.busy {
            HStack(spacing: 2) {
              ForEach(0..<5, id: \.self) { i in
                let height = [7.0, 12, 17, 11, 6][i]
                Capsule().fill(.cyan).frame(
                  width: 2.25, height: height * (reduced ? 0.75 : 0.5 + session.level * 0.65))
              }
            }.animation(reduced ? nil : .linear(duration: 0.09), value: session.level)
          } else if !session.active {
            Image(systemName: "chevron.down")
              .font(.system(size: 12, weight: .semibold))
              .foregroundStyle(hovering ? .white : .white.opacity(0.65))
              .rotationEffect(.degrees(session.expanded ? 180 : 0))
              .animation(reduced ? nil : .easeInOut(duration: 0.18), value: session.expanded)
          } else {
            TimelineView(.animation(minimumInterval: 1 / 60.0, paused: reduced)) { clock in
              let angle =
                clock.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 1) * 360
              ZStack {
                Circle().stroke(.white.opacity(0.22), lineWidth: 1.6)
                Circle().trim(from: 0.04, to: 0.78)
                  .stroke(
                    AngularGradient(colors: [.indigo, .cyan, .white, .indigo], center: .center),
                    style: StrokeStyle(lineWidth: 2, lineCap: .round)
                  )
                  .rotationEffect(.degrees(reduced ? 0 : angle))
                if session.listening {
                  Image(systemName: "mic.fill").font(.system(size: height * 0.31))
                    .foregroundStyle(.cyan)
                } else {
                  RoundedRectangle(cornerRadius: 1.2).fill(hovering ? Color.red : .white)
                    .frame(width: height * 0.19, height: height * 0.19)
                }
              }.frame(width: height * 0.55, height: height * 0.55)
            }
          }
        }
        .offset(x: -2).frame(width: geometry.wing, height: height).contentShape(Rectangle())
      }.buttonStyle(.plain)
        .accessibilityLabel(session.rightControlName)
        .help(session.rightControlName)
        .onHover { hovering = $0 }
    }.frame(width: geometry.frame.width, height: height)
      .ignoresSafeArea()
  }
}

// Borderless utility windows can normally be pushed below the menu bar by AppKit.
private final class OverlayPanel: NSPanel {
  override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect {
    frameRect
  }
  override var canBecomeKey: Bool { false }
  override var canBecomeMain: Bool { false }
}

// The pointer is visual feedback only. It never takes input from the underlying app.
private struct AgentPointer: View {
  @ObservedObject var session: Session
  @Environment(\.accessibilityReduceMotion) private var reduced
  var body: some View {
    Pointer().fill(
      LinearGradient(
        colors: [.cyan, .blue, .indigo], startPoint: .topLeading, endPoint: .bottomTrailing)
    )
    .overlay(Pointer().stroke(.white.opacity(0.94), lineWidth: 1.5))
    .frame(width: 24, height: 24)
    .shadow(color: .black.opacity(0.45), radius: 2, y: 1)
    .shadow(color: .cyan.opacity(0.52), radius: 5)
    .scaleEffect(
      session.listening && !session.busy && !reduced ? 1 + 0.16 * session.level : 1,
      anchor: .topLeading
    )
    .animation(reduced ? nil : .easeOut(duration: 0.08), value: session.level)
    .frame(width: 48, height: 48)
    .accessibilityHidden(true)
  }
}

// The notch animates independently. Targeted input waits only for the cursor to arrive.
@MainActor final class Feedback {
  static func overlay(interactive: Bool = false) -> NSPanel {
    let panel = OverlayPanel(
      contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
      backing: .buffered, defer: false)
    panel.isOpaque = false
    panel.backgroundColor = .clear
    panel.hasShadow = false
    panel.hidesOnDeactivate = false
    panel.level = NSWindow.Level(rawValue: NSWindow.Level.statusBar.rawValue + 1)
    panel.collectionBehavior = [
      .canJoinAllSpaces, .canJoinAllApplications, .fullScreenAuxiliary, .ignoresCycle,
    ]
    panel.ignoresMouseEvents = !interactive
    return panel
  }
  private let cursor = overlay()
  private let pulse = overlay()
  private var pulseEnd: Task<Void, Never>?
  private var movement: Task<Void, Never>?
  private var tracking: Task<Void, Never>?
  private var dismissal: Task<Void, Never>?
  private var tip: CGPoint?
  private var reduced: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }
  private var screenTop: CGFloat { NSScreen.screens.first?.frame.maxY ?? 0 }

  func attach(_ session: Session) {
    let host = NSHostingView(rootView: AgentPointer(session: session))
    host.sizingOptions = []
    cursor.contentView = host
    cursor.setContentSize(NSSize(width: 48, height: 48))
    session.taskActivity = { [weak self, weak session] active in
      guard let self, let session else { return }
      self.update(active: active, listening: session.listening && !session.busy)
    }
  }

  private func update(active: Bool, listening: Bool) {
    dismissal?.cancel()
    tracking?.cancel()
    if !active {
      // Coalesce the end of recognition and the start of the same spoken task.
      dismissal = Task { [weak self] in
        await Task.yield()
        guard !Task.isCancelled, let self else { return }
        await self.movement?.value
        guard !Task.isCancelled else { return }
        if !self.reduced {
          for i in 1...7 {
            guard !Task.isCancelled else { return }
            self.cursor.alphaValue = 1 - CGFloat(i) / 7
            try? await Task.sleep(for: .milliseconds(15))
          }
        }
        guard !Task.isCancelled else { return }
        self.cursor.orderOut(nil)
        self.tip = nil
      }
      return
    }
    if !cursor.isVisible || listening {
      movement?.cancel()
      place(nearMouse())
    }
    cursor.alphaValue = 1
    cursor.orderFrontRegardless()
    guard listening, !reduced else { return }
    tracking = Task { [weak self] in
      while !Task.isCancelled {
        try? await Task.sleep(for: .milliseconds(16))
        guard !Task.isCancelled, let self, let current = self.tip else { return }
        let destination = self.nearMouse()
        let dx = destination.x - current.x
        let dy = destination.y - current.y
        if hypot(dx, dy) > 0.5 {
          self.place(CGPoint(x: current.x + dx * 0.25, y: current.y + dy * 0.25))
        }
      }
    }
  }

  // Leave the physical pointer and the expanded microphone unobstructed.
  private func nearMouse() -> CGPoint {
    let p = NSEvent.mouseLocation
    let screen = NSScreen.screens.first { $0.frame.insetBy(dx: 0, dy: -1).contains(p) }
    let area = screen?.frame ?? NSScreen.main?.frame ?? .zero
    let x = p.x + 62 > area.maxX ? p.x - 46 : p.x + 26
    let y = max(area.minY + 36, min(p.y - 22, area.maxY - 114))
    return CGPoint(x: x, y: screenTop - y)
  }

  private func place(_ point: CGPoint) {
    tip = point
    cursor.setFrameTopLeftPoint(CGPoint(x: point.x - 12, y: screenTop - point.y + 12))
  }

  func arrive() async {
    await movement?.value
    guard !Task.isCancelled, !reduced, let tip, cursor.isVisible else { return }
    pulseEnd?.cancel()
    let start = Date()
    let ripple = TimelineView(.animation) { clock in
      let t = min(1, max(0, clock.date.timeIntervalSince(start) / 0.34))
      Circle().stroke(.cyan.opacity(1 - t), lineWidth: 2)
        .background(Circle().fill(.indigo.opacity(0.22 * (1 - t))))
        .scaleEffect(0.18 + 0.8 * (1 - pow(1 - t, 2)))
    }
    let host = NSHostingView(rootView: ripple)
    host.sizingOptions = []
    pulse.contentView = host
    pulse.setFrame(
      CGRect(
        x: tip.x - 24, y: NSScreen.screens[0].frame.maxY - tip.y - 24,
        width: 48, height: 48), display: true)
    pulse.orderFrontRegardless()
    pulseEnd = Task {
      try? await Task.sleep(for: .milliseconds(350))
      if !Task.isCancelled { pulse.orderOut(nil) }
    }
  }

  func mark(_ point: CGPoint?, _ label: String) {
    guard let point else {
      if label.isEmpty {
        movement?.cancel()
        pulseEnd?.cancel()
        pulse.orderOut(nil)
      }
      return
    }
    tracking?.cancel()
    movement?.cancel()
    let start = tip ?? nearMouse()
    let length = hypot(point.x - start.x, point.y - start.y)
    let duration =
      reduced || length < 3 ? 0 : min(0.14, 0.05 + length / 13000) * CursorSpeed.current.factor
    movement = Task {
      let clock = ProcessInfo.processInfo
      let began = clock.systemUptime
      while !Task.isCancelled {
        let t = duration == 0 ? 1 : min(1, (clock.systemUptime - began) / duration)
        place(Motion.arc(from: start, to: point, fraction: t))
        if t >= 1 { return }
        try? await Task.sleep(for: .milliseconds(8))
      }
    }
  }
}
