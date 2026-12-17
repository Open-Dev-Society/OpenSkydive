import SwiftUI

private final class NotchHost: NSHostingView<PanelView> {
  override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

final class NotchPanel: NSPanel {
  override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect {
    frameRect
  }
  override var canBecomeKey: Bool { session?.typing == true }
  override func performKeyEquivalent(with event: NSEvent) -> Bool {
    if session?.typing == true,
      event.modifierFlags.intersection(.deviceIndependentFlagsMask) == .command,
      let key = event.charactersIgnoringModifiers,
      let action = ["a": "selectAll:", "c": "copy:", "v": "paste:", "x": "cut:", "z": "undo:"][key]
    {
      return NSApp.sendAction(NSSelectorFromString(action), to: nil, from: nil)
    }
    return super.performKeyEquivalent(with: event)
  }
  override var canBecomeMain: Bool { false }
  private var geometry: NotchGeometry?
  private weak var session: Session?
  private var shrink: Task<Void, Never>?
  private var transition: Task<Void, Never>?
  private var dismissed = false
  private var pointerInside = false
  private var pointerTimer: Timer?
  private var consumedHeaderDown = false
  private let indicator = Feedback.overlay(interactive: true)
  private var targetPoint: CGPoint?
  private var pointerScreen: NSScreen? {
    let point = NSEvent.mouseLocation
    return NSScreen.screens.first { $0.frame.insetBy(dx: 0, dy: -1).contains(point) }
  }

  func avoidTarget(_ point: CGPoint?) {
    targetPoint = point
    positionIndicator()
  }

  private func positionIndicator(raise: Bool = false) {
    guard let session, session.showVoiceIndicator,
      let display = pointerScreen ?? screen ?? NSScreen.main
    else {
      if indicator.isVisible { indicator.orderOut(nil) }
      return
    }
    var area = display.visibleFrame
    let strip = NotchGeometry(screen: display).frame
    let ceiling = session.compact ? strip.minY : frame.minY
    area.size.height = min(area.maxY, ceiling) - area.minY
    let target = targetPoint.map {
      CGPoint(x: $0.x, y: (NSScreen.screens.first?.frame.maxY ?? 0) - $0.y)
    }
    let rect = VoiceIndicator.frame(in: area, avoiding: target)
    if rect != indicator.frame { indicator.setFrame(rect, display: true) }
    if raise || !indicator.isVisible || !indicator.isOnActiveSpace {
      indicator.orderFrontRegardless()
    }
  }

  private func followPointerScreen() {
    if let display = pointerScreen, NotchGeometry(screen: display).frame != geometry?.frame {
      mount(display)
    }
  }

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
    let indicatorHost = VoiceIndicatorHost(rootView: VoiceIndicator(session: session))
    indicatorHost.sizingOptions = []
    indicator.contentView = indicatorHost
    indicator.level = .popUpMenu
    indicator.collectionBehavior = collectionBehavior
    indicator.isReleasedWhenClosed = false
    indicator.hasShadow = true
    session.switchToVoice = { [weak self, weak session] in
      guard let self, let session else { return }
      session.typing = false
      self.resignKey()
      session.beginListening()
      session.previewingVoice = self.frame.contains(NSEvent.mouseLocation)
    }
    session.showInput = { [weak self] in self?.openInput() }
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
    defer { positionIndicator() }
    if session.typing && !session.expanded {
      if isKeyWindow { resignKey() }
      session.typing = false
    }
    let next = geometry.frame(bodyHeight: session.bodyHeight)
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
    if session?.compact == true { followPointerScreen() }
    layoutNotch()
    orderFrontRegardless()
    positionIndicator(raise: true)
    trackPointer()
  }

  private func trackPointer() {
    let point = NSEvent.mouseLocation
    if session?.showVoiceIndicator == true {
      if session?.compact == true { followPointerScreen() }
      positionIndicator()
    }
    if session?.compact == true,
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
    if event.type == .keyDown, session?.typing == true,
      [36, 76].contains(event.keyCode), !event.modifierFlags.contains(.shift),
      (firstResponder as? NSTextView)?.hasMarkedText() != true
    {
      session?.sendDraft()
      return
    }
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
        guard !self.dismissed, session.compact else { return }
        self.orderFrontRegardless()
        session.previewingVoice = true
      } else if session.previewingVoice {
        session.previewingVoice = false
      }
    }
  }
  func openInput() {
    guard let session else { return }
    guard !session.busy, session.review.isEmpty else {
      session.present(.error, "Finish or cancel the current task before typing.")
      return
    }
    transition?.cancel()
    followPointerScreen()
    if session.listening { session.endListening() }
    session.composerDestination = TaskDestination.capture()
    session.expanded = true
    session.inputHeight = 44
    session.typing = true
    layoutNotch()
    makeKeyAndOrderFront(nil)
  }
  override func resignKey() {
    super.resignKey()
    if let session, session.typing {
      session.typing = false
      if session.expanded { session.expanded = false }
    }
  }
  func openVoice() {
    guard let session else { return }
    transition?.cancel()
    followPointerScreen()
    session.expanded = true
    orderFrontRegardless()
  }
  func collapse() {
    transition?.cancel()
    dismissed = frame.contains(NSEvent.mouseLocation)
    pointerInside = dismissed
    if isKeyWindow { resignKey() }
    session?.typing = false
    session?.expanded = false
  }
}
