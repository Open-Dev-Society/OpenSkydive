import SwiftUI

private final class NotchHost: NSHostingView<PanelView> {
  override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

final class NotchPanel: NSPanel {
  override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect {
    frameRect
  }
  override var canBecomeKey: Bool { true }
  override var canBecomeMain: Bool { false }
  override func performKeyEquivalent(with event: NSEvent) -> Bool {
    if event.modifierFlags.intersection(.deviceIndependentFlagsMask) == .command,
      let key = event.charactersIgnoringModifiers,
      let action = ["a": "selectAll:", "c": "copy:", "v": "paste:", "x": "cut:", "z": "undo:"][key]
    {
      return NSApp.sendAction(NSSelectorFromString(action), to: nil, from: nil)
    }
    return super.performKeyEquivalent(with: event)
  }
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
    level = NSWindow.Level(rawValue: NSWindow.Level.statusBar.rawValue + 1)
    collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
    hidesOnDeactivate = false
    isReleasedWhenClosed = false
    isFloatingPanel = true
    session.stage = { [weak self] in self?.layoutNotch() }
    session.resign = { [weak self] in self?.resignKey() }
    mount(screen)
    // Tracking areas sometimes miss the menu strip, especially after switching Spaces.
    // Observe position only. Hover must never activate the app or take keyboard focus.
    let timer = Timer(timeInterval: 0.12, repeats: true) { [weak self] _ in
      MainActor.assumeIsolated {
        guard let self, self.isVisible else { return }
        self.trackPointer()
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
    if session.compact && isKeyWindow { resignKey() }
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

  private func trackPointer() {
    let hitArea = session?.compact == true ? geometry?.frame ?? frame : frame
    let inside = hitArea.contains(NSEvent.mouseLocation)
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
          openInput()
        }
        return
      }
      if session.previewingInput { session.expanded = true }
    }
    super.sendEvent(event)
  }

  func hover(_ entered: Bool) {
    transition?.cancel()
    if !entered { dismissed = false }
    transition = Task { [weak self] in
      try? await Task.sleep(for: .milliseconds(entered ? 65 : 120))
      guard !Task.isCancelled, let self, let session = self.session else { return }
      if entered {
        guard !self.dismissed, session.compact, !session.active else { return }
        session.previewingInput = true
      } else if !self.isKeyWindow && session.previewingInput {
        session.previewingInput = false
      }
    }
  }
  override func resignKey() {
    super.resignKey()
    if let session, session.expanded && !frame.contains(NSEvent.mouseLocation) {
      session.expanded = false
    }
  }
  func openInput() {
    guard let session, !session.listening && !session.finishingSpeech else { return }
    transition?.cancel()
    session.expanded = true
    makeKeyAndOrderFront(nil)
    session.focus = UUID()
  }
  func collapse() {
    transition?.cancel()
    dismissed = frame.contains(NSEvent.mouseLocation)
    pointerInside = dismissed
    resignKey()
    session?.expanded = false
  }
}
