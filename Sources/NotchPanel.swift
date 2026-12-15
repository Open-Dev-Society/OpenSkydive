import SwiftUI

private final class NotchHost: NSHostingView<PanelView> {
  override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

final class NotchPanel: NSPanel {
  override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect {
    frameRect
  }
  override var canBecomeKey: Bool { false }
  override var canBecomeMain: Bool { false }
  private var geometry: NotchGeometry?
  private weak var session: Session?
  private var shrink: Task<Void, Never>?
  private var transition: Task<Void, Never>?
  private var dismissed = false
  private var pointerInside = false
  private var pointerTimer: Timer?
  private var consumedHeaderDown = false

  deinit { pointerTimer?.invalidate() }

  convenience init(session: Session, screen: NSScreen) {
    self.init(
      contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered,
      defer: false)
    self.session = session
    backgroundColor = .clear
    isOpaque = false
    hasShadow = false
    // Full-screen apps can reveal the system menu strip over ordinary status panels.
    level = .popUpMenu
    collectionBehavior = [
      .canJoinAllSpaces, .canJoinAllApplications, .fullScreenAuxiliary,
      .stationary, .ignoresCycle,
    ]
    hidesOnDeactivate = false
    isReleasedWhenClosed = false
    isFloatingPanel = true
    session.stage = { [weak self] in self?.layoutNotch() }
    mount(screen)
    NSWorkspace.shared.notificationCenter.addObserver(
      self, selector: #selector(spaceChanged), name: NSWorkspace.activeSpaceDidChangeNotification,
      object: nil)
    // Tracking areas sometimes miss the menu strip, especially after switching Spaces.
    // Observe position only. Hover must never activate the app or take keyboard focus.
    let timer = Timer(timeInterval: 0.075, repeats: true) { [weak self] _ in
      MainActor.assumeIsolated {
        self?.trackPointer()
      }
    }
    timer.tolerance = 0.025
    RunLoop.main.add(timer, forMode: .common)
    pointerTimer = timer
  }

  func mount(_ screen: NSScreen) {
    guard let session else { return }
    let shape = NotchGeometry(screen: screen)
    geometry = shape
    let host = NotchHost(rootView: PanelView(s: session, geometry: shape))
    host.sizingOptions = []
    host.safeAreaRegions = []
    contentView = host
    let area = NSTrackingArea(
      rect: .zero, options: [.activeAlways, .mouseEnteredAndExited, .inVisibleRect], owner: self,
      userInfo: nil)
    host.addTrackingArea(area)
    layoutNotch()
    orderFrontRegardless()
  }

  func layoutNotch() {
    guard let session, let geometry else { return }
    let next = geometry.frame(bodyHeight: session.bodyHeight)
    if session.active { transition?.cancel() }
    shrink?.cancel()
    guard frame != next else { return }
    // Give the SwiftUI silhouette room to contract before trimming the native window.
    if session.compact, frame.height > next.height, frame.maxY == next.maxY,
      !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    {
      shrink = Task { [weak self] in
        try? await Task.sleep(for: .milliseconds(180))
        guard !Task.isCancelled, let self, self.session?.compact == true else { return }
        self.setFrame(next, display: true)
      }
    } else {
      setFrame(next, display: true)
    }
  }

  @objc private func spaceChanged() {
    pointerInside = false
    dismissed = false
    if session?.previewingVoice == true { session?.previewingVoice = false }
    layoutNotch()
    orderFrontRegardless()
    trackPointer()
  }

  private func trackPointer() {
    let point = NSEvent.mouseLocation
    if session?.compact == true, session?.active == false,
      let screen = NSScreen.screens.first(where: {
        abs($0.frame.maxY - point.y) <= 36 && point.x >= $0.frame.minX && point.x < $0.frame.maxX
      })
    {
      let strip = NotchGeometry(screen: screen).frame
      if strip != geometry?.frame, strip.insetBy(dx: -1, dy: -1).contains(point) {
        pointerInside = false
        mount(screen)
      }
    }
    let hitArea = session?.compact == true ? geometry?.frame ?? frame : frame
    // maxY itself is excluded by CGRect.contains, but a pointer pushed to the
    // top edge on a full-screen Space can have exactly that coordinate.
    let inside = hitArea.insetBy(dx: -1, dy: -1).contains(point)
    if inside && (!isVisible || !isOnActiveSpace) { orderFrontRegardless() }
    guard inside != pointerInside else { return }
    pointerInside = inside
    hover(inside)
  }

  override func mouseEntered(with event: NSEvent) { trackPointer() }
  override func mouseExited(with event: NSEvent) {
    trackPointer()
  }

  // Resolve a click on mouse-down, before a hover resize can move the SwiftUI buttons.
  override func sendEvent(_ event: NSEvent) {
    if event.type == .leftMouseUp && consumedHeaderDown {
      consumedHeaderDown = false
      return
    }
    if event.type == .leftMouseDown, let geometry, let session {
      consumedHeaderDown = false
      let p = event.locationInWindow
      if p.y >= frame.height - geometry.frame.height {
        let right = p.x >= frame.width / 2 + geometry.gap / 2
        consumedHeaderDown = true
        if right {
          session.useRightControl()
        } else if session.expanded {
          collapse()
        } else if session.voiceRow {
          session.stop()
        } else {
          openVoice()
        }
        return
      }
    }
    super.sendEvent(event)
  }

  func hover(_ entered: Bool) {
    transition?.cancel()
    if !entered { dismissed = false }
    transition = Task { [weak self] in
      try? await Task.sleep(for: .milliseconds(entered ? 50 : 120))
      guard !Task.isCancelled, let self, let session = self.session else { return }
      if entered {
        guard !self.dismissed, session.compact, !session.active else { return }
        self.orderFrontRegardless()
        session.previewingVoice = true
      } else if session.previewingVoice {
        session.previewingVoice = false
      }
    }
  }
  func openVoice() {
    guard let session, !session.listening && !session.finishingSpeech else { return }
    transition?.cancel()
    session.expanded = true
    orderFrontRegardless()
  }
  func collapse() {
    transition?.cancel()
    dismissed = frame.contains(NSEvent.mouseLocation)
    pointerInside = dismissed
    session?.expanded = false
  }
}
