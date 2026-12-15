import AppKit

let app = NSApplication.shared
app.setActivationPolicy(.regular)
let window = NSWindow(
  contentRect: NSRect(x: 50, y: 55, width: 390, height: 177), styleMask: [.titled, .closable],
  backing: .buffered, defer: false)
window.title = "OpenSkydive local interaction test"
let field = NSTextField(frame: NSRect(x: 18, y: 84, width: 354, height: 26))
field.placeholderString = "Search"
field.setAccessibilityLabel("Search")
window.contentView?.addSubview(field)
let title = NSTextField(labelWithString: "Temporary input check")
title.font = NSFont.boldSystemFont(ofSize: 18)
title.frame = NSRect(x: 18, y: 127, width: 350, height: 27)
window.contentView?.addSubview(title)
let state = NSTextField(labelWithString: "Ready")
state.frame = NSRect(x: 130, y: 36, width: 130, height: 20)
window.contentView?.addSubview(state)
class Target: NSObject {
  @objc func advance() { state.stringValue = "Track advanced" }
  @objc func check() {
    if field.stringValue == "Input check 25" {
      state.stringValue = "Input verified"
      print("Verified button press with exact typed text")
      fflush(stdout)
    } else {
      state.stringValue = "Try again"
    }
  }
}
var scrollCount = 0
NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { event in
  if event.scrollingDeltaY < 0 {
    scrollCount += 1
    state.stringValue = "Scroll verified " + String(scrollCount)
  }
  return event
}
let target = Target()
let button = NSButton(title: "Play", target: target, action: #selector(Target.check))
button.frame = NSRect(x: 18, y: 30, width: 120, height: 32)
window.contentView?.addSubview(button)
let next = NSButton(title: "Next song", target: target, action: #selector(Target.advance))
next.frame = NSRect(x: 252, y: 30, width: 122, height: 32)
window.contentView?.addSubview(next)
window.makeKeyAndOrderFront(nil)
window.makeFirstResponder(field)
app.activate(ignoringOtherApps: true)
DispatchQueue.main.asyncAfter(deadline: .now() + 90) { NSApp.terminate(nil) }
app.run()
