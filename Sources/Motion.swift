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
    let width = max(424, frame.width + 104)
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
        session.showReply()
      } label: {
        Orb(listening: session.listening, busy: session.busy, volume: session.level)
          .scaleEffect(height * 0.72 / 62).frame(width: geometry.wing, height: height)
          .offset(x: 2).contentShape(Rectangle())
          .overlay(alignment: .bottomTrailing) {
            if !session.busy && !session.answer.isEmpty {
              Circle().fill(session.failed ? Color.orange : .mint)
                .frame(width: 6, height: 6).padding(4)
            }
          }
      }.buttonStyle(.plain)
        .help(
          session.busy ? session.status : session.answer.isEmpty ? "Switch to typing" : "Show reply"
        )
        .accessibilityLabel(session.busy ? session.status : "Show OpenSkydive")
      // The camera cutout occupies this entire span. Never put content beneath it.
      Color.clear.frame(width: geometry.gap, height: height).accessibilityHidden(true)
      Button {
        if session.active {
          session.stop()
        } else if session.compact || session.previewingInput {
          session.showReply()
        } else {
          session.hide()
        }
      } label: {
        Group {
          if !session.active {
            Image(
              systemName: (session.compact || session.previewingInput)
                ? "chevron.down" : "chevron.up"
            )
            .font(.system(size: 11, weight: .semibold)).foregroundStyle(
              .white.opacity(hovering ? 1 : 0.66))
          } else if session.listening && !hovering {
            HStack(spacing: 2) {
              ForEach(0..<5, id: \.self) { column in
                let weight = [0.35, 0.75, 1.0, 0.66, 0.4][column]
                let amplitude = reduced ? 0.55 : max(0.22, session.level)
                Capsule().fill(.cyan).frame(
                  width: 2.4, height: 3 + height * 0.55 * weight * amplitude)
              }
            }.animation(reduced ? nil : .linear(duration: 0.09), value: session.level)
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
                RoundedRectangle(cornerRadius: 1.2).fill(hovering ? Color.red : .white)
                  .frame(width: height * 0.19, height: height * 0.19)
              }.frame(width: height * 0.55, height: height * 0.55)
            }
          }
        }
        .offset(x: -2).frame(width: geometry.wing, height: height).contentShape(Rectangle())
      }.buttonStyle(.plain).accessibilityLabel(
        session.active
          ? "Stop task"
          : (session.compact || session.previewingInput) ? "Expand input" : "Collapse input"
      )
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
    panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
    panel.ignoresMouseEvents = !interactive
    return panel
  }
  private let cursor = overlay()
  private let pulse = overlay()
  private var pulseEnd: Task<Void, Never>?
  private var movement: Task<Void, Never>?
  private var dismissal: Task<Void, Never>?
  private var tip: CGPoint?
  private var reduced: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }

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
    dismissal?.cancel()
    guard let point else {
      if label.isEmpty {
        movement?.cancel()
        pulseEnd?.cancel()
        pulse.orderOut(nil)
        tip = nil
        cursor.orderOut(nil)
      } else {
        dismissal = Task {
          try? await Task.sleep(for: .milliseconds(260))
          for i in 1...8 {
            guard !Task.isCancelled else { return }
            cursor.alphaValue = 1 - CGFloat(i) / 8
            try? await Task.sleep(for: .milliseconds(15))
          }
          if !Task.isCancelled { cursor.orderOut(nil) }
        }
      }
      return
    }
    movement?.cancel()
    let base = NSScreen.screens[0].frame.maxY
    let destination = CGPoint(x: point.x, y: base - point.y)
    let bounds = NSScreen.screens.first { $0.frame.contains(destination) }?.frame
    let flip = destination.x + 265 > (bounds?.maxX ?? .infinity)
    let up = destination.y - 55 < (bounds?.minY ?? -.infinity)
    let origin = NotchGeometry(
      screen: NSScreen.screens.first { $0.auxiliaryTopLeftArea != nil } ?? NSScreen.screens[0]
    ).frame
    let start = tip ?? CGPoint(x: origin.midX, y: base - origin.minY)
    let length = hypot(point.x - start.x, point.y - start.y)
    let duration =
      reduced || length < 3 ? 0 : min(0.22, 0.095 + length / 8800) * CursorSpeed.current.factor
    let host = NSHostingView(rootView: PointView(name: label, flip: flip, up: up))
    host.sizingOptions = []
    cursor.contentView = host
    cursor.setContentSize(NSSize(width: 265, height: 55))
    cursor.alphaValue = 1
    movement = Task {
      let clock = ProcessInfo.processInfo
      let began = clock.systemUptime
      while !Task.isCancelled {
        let t = duration == 0 ? 1 : min(1, (clock.systemUptime - began) / duration)
        let p = Motion.arc(from: start, to: point, fraction: t)
        tip = p
        cursor.setFrameTopLeftPoint(
          CGPoint(x: p.x - (flip ? 263 : 2), y: base - p.y + (up ? 53 : 2)))
        if !cursor.isVisible { cursor.orderFrontRegardless() }
        if t >= 1 { return }
        try? await Task.sleep(for: .milliseconds(10))
      }
    }
  }
}
