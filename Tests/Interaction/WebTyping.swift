import AppKit

extension LoopCheck {
  // A fresh browser profile and a local page exercise native entry, bypassing Playwright.
  @MainActor static func checkWebTyping() async throws {
    let tmp = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)
    let page = tmp.appendingPathComponent("test.html")
    let input = """
      <!doctype html><meta charset="utf-8"><title>OpenSkydive test form</title>
      <input autofocus aria-label="OpenSkydive typing fixture" style="width:90%;font-size:25px">
      <script>const field=document.querySelector('input');
      field.addEventListener('input',()=>{
        if(field.value.endsWith(' today'))setTimeout(()=>field.select(),100)
        if(field.value==='reject')setTimeout(()=>{field.value='rreject'},15)
      })
      </script>
      """
    try input.write(to: page, atomically: true, encoding: .utf8)
    let browser = Process()
    browser.executableURL = URL(fileURLWithPath: "/Applications/Vivaldi.app/Contents/MacOS/Vivaldi")
    browser.arguments = [
      "--user-data-dir=" + tmp.appendingPathComponent("profile").path, "--no-first-run",
      "--no-default-browser-check", "--disable-vivaldi", "--force-renderer-accessibility",
      "--app=" + page.absoluteString,
    ]
    browser.standardError = FileHandle.nullDevice
    try browser.run()
    defer {
      if browser.isRunning {
        browser.terminate()
        browser.waitUntilExit()
      }
      try? FileManager.default.removeItem(at: tmp)
    }
    let pid = browser.processIdentifier
    let root = AXUIElementCreateApplication(pid)
    var field: AXUIElement?
    for i in 0..<60 {
      try await Task.sleep(for: .milliseconds(100))
      if i == 8 { NSRunningApplication(processIdentifier: pid)?.activate() }
      if let el: AXUIElement = Native.attr(root, kAXFocusedUIElementAttribute),
        Native.isEditable(el),
        let label: String = Native.attr(el, kAXDescriptionAttribute),
        label == "OpenSkydive typing fixture"
      {
        field = el
        break
      }
    }
    guard let field else { throw Problem("Fixture focus not verified") }
    try Native.verify(pid)
    guard Native.webEditor(field) else { throw Problem("Expected a web editor") }
    let message = "x moon coffee balloon 🌙 café"
    try await Native.insert(message, into: field, pid: pid)
    try await Native.insert(" today", into: field, pid: pid)
    try await Task.sleep(for: .milliseconds(200))
    guard let got: String = Native.attr(field, kAXValueAttribute), got == message + " today" else {
      throw Problem("Unexpected web input")
    }
    do {
      try await Native.insert("reject", into: field, pid: pid)
      throw Problem("A site-modified value was treated as a success")
    } catch let e as Problem {
      guard e.message.contains("couldn’t verify") else { throw e }
    }
    guard let final: String = Native.attr(field, kAXValueAttribute), final == "rreject" else {
      throw Problem("Unexpected retry")
    }
    print(
      "Verified Vivaldi webpage insertion, deliberate repeated letters, Unicode, append, and no retry after a site changed the value"
    )
  }
}
