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
        if session.voiceRow {
          session.stop()
        } else if session.expanded {
          session.hide()
        } else {
          session.showReply()
        }
      } label: {
        Orb(listening: session.listening, busy: session.busy, volume: session.level)
          .scaleEffect(height * 0.72 / 62).frame(width: geometry.wing, height: height)
          .offset(x: 2).contentShape(Rectangle())
      }.buttonStyle(.plain)
        .help(session.voiceRow ? "Cancel listening" : "Type a request")
        .accessibilityLabel(session.voiceRow ? "Cancel listening" : "OpenSkydive input")
      // The camera cutout occupies this entire span. Never put content beneath it.
      Color.clear.frame(width: geometry.gap, height: height).accessibilityHidden(true)
      Button {
        session.useRightControl()
      } label: {
        Group {
          if session.voiceRow {
            Image(systemName: "xmark").font(.system(size: 12, weight: .semibold))
              .foregroundStyle(hovering ? .white : .white.opacity(0.72))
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
                RoundedRectangle(cornerRadius: 1.2).fill(hovering ? Color.red : .white)
                  .frame(width: height * 0.19, height: height * 0.19)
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

// The idle handle is draggable. During a task the entire panel is click-through.
private struct FloatingOrb: View {
  @ObservedObject var session: Session
  var body: some View {
    Orb(listening: session.voiceRow, busy: session.busy, volume: session.level)
      .scaleEffect(0.78).frame(width: 56, height: 56)
      .shadow(color: .black.opacity(0.25), radius: 2, y: 1)
      .accessibilityElement(children: .ignore)
      .accessibilityLabel("OpenSkydive cursor")
      .accessibilityHint("Drag to reposition. Click to open the notch.")
  }
}

private final class CursorHandle: NSHostingView<FloatingOrb> {
  var move: (CGPoint, Bool) -> Void = { _, _ in }
  var open: () -> Void = {}
  private var start = CGPoint.zero
  private var offset = CGPoint.zero
  private var moved = false

  override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
  override func hitTest(_ point: NSPoint) -> NSView? {
    hypot(point.x - bounds.midX, point.y - bounds.midY) <= 24 ? self : nil
  }
  override func resetCursorRects() { addCursorRect(bounds, cursor: .openHand) }
  override func mouseDown(with event: NSEvent) {
    guard let window else { return }
    start = NSEvent.mouseLocation
    offset = CGPoint(x: window.frame.midX - start.x, y: window.frame.midY - start.y)
    moved = false
  }
  override func mouseDragged(with event: NSEvent) {
    let point = NSEvent.mouseLocation
    guard moved || hypot(point.x - start.x, point.y - start.y) > 3 else { return }
    moved = true
    move(CGPoint(x: point.x + offset.x, y: point.y + offset.y), false)
  }
  override func mouseUp(with event: NSEvent) {
    if moved, let window {
      move(CGPoint(x: window.frame.midX, y: window.frame.midY), true)
    } else {
      open()
    }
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
    panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
    panel.ignoresMouseEvents = !interactive
    return panel
  }
  private let cursor = overlay()
  private let pulse = overlay()
  private var pulseEnd: Task<Void, Never>?
  private var movement: Task<Void, Never>?
  private var returnTrip: Task<Void, Never>?
  private var home = CGPoint.zero
  private var atTarget = false
  private var busy = false
  private static let locationKey = "floatingCursorCenter"
  private let side: CGFloat = 56
  private var tip: CGPoint?
  private var reduced: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }

  func attach(_ session: Session) {
    let handle = CursorHandle(rootView: FloatingOrb(session: session))
    handle.sizingOptions = []
    handle.move = { [weak self] center, save in
      guard let self, !self.busy else { return }
      self.park(at: center)
      if save {
        UserDefaults.standard.set(NSStringFromPoint(self.home), forKey: Self.locationKey)
      }
    }
    handle.open = { [weak session] in
      guard let session, !session.active else { return }
      session.showReply()
    }
    cursor.contentView = handle
    cursor.setContentSize(NSSize(width: side, height: side))
    session.taskActivity = { [weak self] active in
      guard let self else { return }
      self.busy = active
      self.cursor.ignoresMouseEvents = active || self.atTarget
      if active { self.returnTrip?.cancel() } else { self.goHome(after: 230) }
    }
    reposition()
    cursor.orderFrontRegardless()
  }

  func reposition(reset: Bool = false) {
    if reset { UserDefaults.standard.removeObject(forKey: Self.locationKey) }
    let saved = UserDefaults.standard.string(forKey: Self.locationKey).map(NSPointFromString)
    guard let fallback = NSScreen.main ?? NSScreen.screens.first else { return }
    if let saved, NSScreen.screens.contains(where: { $0.frame.contains(saved) }) {
      park(at: saved)
    } else {
      let area = fallback.visibleFrame
      park(at: CGPoint(x: area.maxX - 62, y: area.maxY - 136))
    }
  }

  private func park(at center: CGPoint) {
    guard
      let screen = NSScreen.screens.first(where: { $0.frame.contains(center) }) ?? cursor.screen
        ?? NSScreen.main
    else { return }
    let safe = screen.visibleFrame.insetBy(dx: side / 2, dy: side / 2)
    home = CGPoint(
      x: min(safe.maxX, max(safe.minX, center.x)),
      y: min(safe.maxY, max(safe.minY, center.y)))
    guard !atTarget else { return }
    place(homeTip)
    cursor.ignoresMouseEvents = busy
  }

  // The pointer's tip is seven points up and left of the flower's center.
  // Store it in the same global, top-left coordinate space as AX targets.
  private var screenTop: CGFloat { NSScreen.screens.first?.frame.maxY ?? 0 }
  private var homeTip: CGPoint { CGPoint(x: home.x - 7, y: screenTop - home.y - 7) }

  private func place(_ point: CGPoint) {
    tip = point
    cursor.setFrameOrigin(CGPoint(x: point.x + 7 - side / 2, y: screenTop - point.y - 7 - side / 2))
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
    returnTrip?.cancel()
    guard let point else {
      if label.isEmpty {
        pulseEnd?.cancel()
        pulse.orderOut(nil)
        goHome(after: 0)
      } else if !busy {
        goHome(after: 230)
      }
      return
    }
    atTarget = true
    cursor.ignoresMouseEvents = true
    glide(to: point, returning: false)
  }

  private func goHome(after delay: Int) {
    guard atTarget else { return }
    returnTrip?.cancel()
    returnTrip = Task { [weak self] in
      if delay > 0 { try? await Task.sleep(for: .milliseconds(delay)) }
      guard !Task.isCancelled, let self else { return }
      self.glide(to: self.homeTip, returning: true)
    }
  }

  private func glide(to point: CGPoint, returning: Bool) {
    movement?.cancel()
    let start = tip ?? homeTip
    let length = hypot(point.x - start.x, point.y - start.y)
    let duration =
      reduced || length < 3
      ? 0 : min(0.22, 0.095 + length / 8800) * CursorSpeed.current.factor * (returning ? 1.35 : 1)
    movement = Task {
      let clock = ProcessInfo.processInfo
      let began = clock.systemUptime
      while !Task.isCancelled {
        let t = duration == 0 ? 1 : min(1, (clock.systemUptime - began) / duration)
        place(Motion.arc(from: start, to: point, fraction: t))
        if t >= 1 {
          if returning {
            atTarget = false
            cursor.ignoresMouseEvents = busy
          }
          return
        }
        try? await Task.sleep(for: .milliseconds(8))
      }
    }
  }
}
