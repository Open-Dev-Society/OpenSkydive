import AppKit

@main enum LoopCheck {
  @MainActor static func main() async {
    do { try await run() } catch {
      print("Check stopped", error.localizedDescription)
      exit(1)
    }
  }
  @MainActor static func run() async throws {
    _ = NSApplication.shared
    let url = URL(fileURLWithPath: CommandLine.arguments[1])
    guard Bundle(url: url)?.bundleIdentifier == "org.opendevsociety.interaction-test" else {
      throw Problem("Missing fixture")
    }
    let c = NSWorkspace.OpenConfiguration()
    c.createsNewApplicationInstance = true
    let p = try await NSWorkspace.shared.openApplication(at: url, configuration: c)
    defer { _ = p.terminate() }
    for _ in 0..<20 {
      try await Task.sleep(for: .milliseconds(145))
      if p.isActive { break }
    }
    guard NSWorkspace.shared.frontmostApplication?.processIdentifier == p.processIdentifier else {
      throw Problem("The temporary form did not become active.")
    }
    let session = Session()
    session.readWindowText = false
    var profile = Profile(.api)
    profile.model = "loop"
    profile.endpoint = CommandLine.arguments[2]
    let result = try await session.run(
      "Enter Input check 25 in Search and click Play", profile: profile)
    guard result == "Verified" && !session.accessNeeded && !session.screenSetup else {
      throw Problem("Unexpected result")
    }
    let ui = try await Native.tree(p.processIdentifier)
    guard ui.contains(where: { $0.label.contains("Input verified") }) else {
      throw Problem("No confirmation in UI")
    }
    print("Verified search field typing, Play button action and read-back")
  }
}
