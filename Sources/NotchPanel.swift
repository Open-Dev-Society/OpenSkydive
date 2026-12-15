import SwiftUI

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
  private var transition: Task<Void, Never>?
  private var dismissed = false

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
  }

  func mount(_ screen: NSScreen) {
    guard let session else { return }
    let shape = NotchGeometry(screen: screen)
    geometry = shape
    let host = NSHostingView(rootView: PanelView(s: session, geometry: shape))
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
    if frame != next { setFrame(next, display: true) }
  }

  override func mouseEntered(with event: NSEvent) { hover(true) }
  override func mouseExited(with event: NSEvent) {
    if !frame.contains(NSEvent.mouseLocation) { hover(false) }
  }
  func hover(_ entered: Bool) {
    transition?.cancel()
    if !entered { dismissed = false }
    transition = Task { [weak self] in
      try? await Task.sleep(for: .milliseconds(entered ? 105 : 210))
      guard !Task.isCancelled, let self, let session = self.session else { return }
      if entered {
        guard !self.dismissed, session.compact, !session.active else { return }
        session.expanded = true
      } else if !self.isKeyWindow {
        session.expanded = false
      }
    }
  }
  override func resignKey() {
    super.resignKey()
    if !frame.contains(NSEvent.mouseLocation) { hover(false) }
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
    resignKey()
    session?.expanded = false
  }
}
