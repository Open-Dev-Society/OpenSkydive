import AppKit

// A notification is a reason to read the window again, never proof of success.
// Only watch the application being acted on, from immediately before input
// until the next observation. No desktop video or key events are collected.
@MainActor final class ScreenChange {
  private var observer: AXObserver?
  private var signalled = false
  private var timer: Task<Void, Never>?

  init?(_ pid: pid_t) {
    var created: AXObserver?
    guard
      AXObserverCreate(
        pid,
        { _, _, _, context in
          guard let context else { return }
          MainActor.assumeIsolated {
            let state = Unmanaged<ScreenChange>.fromOpaque(context).takeUnretainedValue()
            state.signalled = true
            state.timer?.cancel()
          }
        }, &created) == .success, let created
    else { return nil }
    let root = AXUIElementCreateApplication(pid)
    AXUIElementSetMessagingTimeout(root, 0.05)
    let context = Unmanaged.passUnretained(self).toOpaque()
    let events = [
      kAXFocusedUIElementChangedNotification, kAXFocusedWindowChangedNotification,
      kAXMenuOpenedNotification, kAXLayoutChangedNotification, kAXValueChangedNotification,
    ]
    var supported = false
    for event in events {
      let result = AXObserverAddNotification(created, root, event as CFString, context)
      if result == .success { supported = true }
      if result == .cannotComplete { break }
    }
    guard supported else { return nil }
    observer = created
    CFRunLoopAddSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(created), .commonModes)
  }

  func close() {
    if let observer {
      CFRunLoopRemoveSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .commonModes)
    }
    observer = nil
    timer?.cancel()
  }

  func wait(maximum: Int) async throws {
    try Task.checkCancellation()
    if !signalled {
      let delay = Task<Void, Never> { try? await Task.sleep(for: .milliseconds(maximum)) }
      timer = delay
      await withTaskCancellationHandler {
        await delay.value
      } onCancel: {
        delay.cancel()
      }
      timer = nil
      try Task.checkCancellation()
    }
    if signalled {
      signalled = false
      // Let the compositor finish a frame before looking for newly drawn controls.
      try await Task.sleep(for: .milliseconds(16))
    }
  }
}
