import ApplicationServices
import SwiftUI

struct AccessState: Equatable {
  var read: Bool
  var input: Bool
  var ready: Bool { read && input }
  static var live: Self { Self(read: AXIsProcessTrusted(), input: CGPreflightPostEventAccess()) }
  var summary: String {
    if ready { return "Device access enabled" }
    if read { return "Keyboard input is off" }
    return "Device control is off"
  }
}

struct AccessCard: View {
  @ObservedObject var s: Session
  var body: some View {
    VStack(alignment: .leading, spacing: 10) {
      HStack(spacing: 10) {
        Image(nsImage: NSWorkspace.shared.icon(forFile: Bundle.main.bundlePath))
          .resizable().frame(width: 44, height: 44)
          .onDrag { NSItemProvider(object: Bundle.main.bundleURL as NSURL) }
          .help("Drag OpenSkydive into the list in System Settings")
        VStack(alignment: .leading, spacing: 4) {
          Text(s.helperRead && !s.permissions.read ? "Helper access only" : s.permissions.summary)
            .font(.headline)
          HStack(spacing: 12) {
            indicator("Read controls", s.permissions.read || s.helperRead)
            indicator("Keyboard", s.permissions.input)
          }
        }
        Spacer()
        Button {
          s.accessNeeded = false
        } label: {
          Image(systemName: "xmark")
        }.buttonStyle(.plain)
      }
      Text(
        s.permissions.ready
          ? "Access is enabled. Return to the app you want to control and retry your request."
          : "Enable this copy in Device Control and Data Access. If the switch is already on, use Show in Finder to check the app and re-add this copy."
      )
      .fixedSize(horizontal: false, vertical: true).font(.callout)
      Spacer(minLength: 0)
      HStack {
        if !s.permissions.ready {
          Button("Share Window") { s.share() }
          Button("Show in Finder") {
            NSWorkspace.shared.activateFileViewerSelecting([Bundle.main.bundleURL])
          }
        }
        Spacer()
        if s.permissions.ready {
          Button("Done") { s.accessNeeded = false }.buttonStyle(.borderedProminent)
        } else {
          Button("Open Settings") { s.openAccess() }.buttonStyle(.borderedProminent)
        }
      }
    }.padding(16).frame(height: 183).background(
      .regularMaterial, in: RoundedRectangle(cornerRadius: 20)
    ).frame(height: 191)
  }
  func indicator(_ title: String, _ on: Bool) -> some View {
    HStack(spacing: 3) {
      Image(systemName: on ? "checkmark.circle.fill" : "minus.circle.fill").foregroundStyle(
        on ? Color.green : Color.orange)
      Text(title)
    }.font(.caption).accessibilityLabel(title + (on ? " enabled" : " off"))
  }
}

extension Session {
  func refreshPermissions() {
    let screen = CGPreflightScreenCaptureAccess()
    if screenGranted != screen { screenGranted = screen }
    if screen && screenSetup { screenSetup = false }
    if screen && wantsDisplayAccess { shareAllDisplays() }
    if !screen && liveDisplayCount > 0 && !liveDisplays.usesPicker { stopAllDisplays() }
    if UserDefaults.standard.object(forKey: "screenGranted") as? Bool != screen {
      UserDefaults.standard.set(screen, forKey: "screenGranted")
    }
    let live = AccessState.live
    if live != permissions { permissions = live }
    if live.ready && accessNeeded { accessNeeded = false }
    if live.ready && blockedByAccess {
      blockedByAccess = false
      failed = false
      answer = "Device access is enabled. You can retry your request."
    }
    let defaults = UserDefaults.standard
    if defaults.object(forKey: "appDeviceAccess") as? Bool != live.read {
      defaults.set(live.read, forKey: "appDeviceAccess")
    }
    if defaults.object(forKey: "appInputAccess") as? Bool != live.input {
      defaults.set(live.input, forKey: "appInputAccess")
    }
  }
  func openAccess() {
    refreshPermissions()
    screenSetup = false
    accessNeeded = !permissions.ready
    if accessNeeded && blockedByAccess { answer = "" }
    if !permissions.ready {
      // Request keyboard posting only during a user-initiated setup.
      // Some systems grant AX reads first and report event posting separately.
      if permissions.read {
        _ = CGRequestPostEventAccess()
        refreshPermissions()
        if permissions.ready { return }
      } else {
        Task { @MainActor in
          for _ in 0..<60 {
            try? await Task.sleep(for: .seconds(1))
            guard !Task.isCancelled else { return }
            if AXIsProcessTrusted() {
              if !CGPreflightPostEventAccess() { _ = CGRequestPostEventAccess() }
              refreshPermissions()
              return
            }
          }
        }
      }
      openPrivacy("Accessibility")
    } else {
      answer = "Device control is already enabled."
    }
  }
}

struct SettingsDestination {
  let title: String
  let identifier: String
  var url: URL { URL(string: "x-apple.systempreferences:" + identifier)! }
  static let control = "com.apple.preference.security?Privacy_Accessibility"
  static let panes: [(String, String, [String])] = [
    (
      "Device Control and Data Access", control,
      [
        "device control", "device access", "accessibility permissions", "accessibility access",
        "app control", "open skydive permissions", "system and app protection override",
      ]
    ),
    (
      "Privacy & Security", "com.apple.settings.PrivacySecurity.extension",
      ["privacy", "privacy and security", "security and privacy", "privacy permissions"]
    ),
    (
      "Screen Recording", "com.apple.preference.security?Privacy_ScreenCapture",
      ["screen and system audio recording", "screen recording permissions"]
    ),
    (
      "Microphone", "com.apple.preference.security?Privacy_Microphone",
      ["microphone permissions", "mic access", "microphone access"]
    ),
    (
      "Speech Recognition", "com.apple.preference.security?Privacy_SpeechRecognition",
      ["speech recognition permissions"]
    ),
    ("Accessibility", "com.apple.Accessibility-Settings.extension", []),
    ("Wi-Fi", "com.apple.wifi-settings-extension", []),
    ("Bluetooth", "com.apple.BluetoothSettings", []),
    ("Sound", "com.apple.Sound-Settings.extension", ["audio"]),
    ("Displays", "com.apple.Displays-Settings.extension", ["display", "screen brightness"]),
    ("Appearance", "com.apple.Appearance-Settings.extension", ["dark mode", "light mode"]),
    ("Keyboard", "com.apple.Keyboard-Settings.extension", []),
    ("Trackpad", "com.apple.Trackpad-Settings.extension", []),
    ("Notifications", "com.apple.Notifications-Settings.extension", []),
    ("Software Update", "com.apple.Software-Update-Settings.extension", ["software updates"]),
    ("Focus", "com.apple.Focus-Settings.extension", ["do not disturb"]),
    ("General", "com.apple.systempreferences.GeneralSettings", []),
  ]
  static func match(_ raw: String, inside: Bool) -> Self? {
    let text = Intent.clean(raw)
    let stripped = Intent.strip(text, Intent.opening)
    let prefix =
      #"^(?:in )?(?:system settings|system preferences|settings)(?:,? (?:and |then )?(?:open |show |go to |navigate to |find |select )?| *[>→:]+ *)"#
    var target = Intent.strip(stripped, prefix)
    target = Intent.strip(
      target, #"^(?:find|show|select|where is|where are|take me to)\s+(?:the )?"#)
    let key = Intent.key(
      Intent.strip(
        target,
        #"(?: in (?:my |the )?(?:system settings|settings|system preferences)| (?:settings|pane|panel|preferences))$"#
      ))
    guard stripped != text || inside || target != text || text.lowercased().contains("settings")
    else { return nil }
    for (title, id, aliases) in panes
    where ([title] + aliases).contains(where: { Intent.key($0) == key }) {
      return Self(title: title, identifier: id)
    }
    return nil
  }
}

enum WindowInput {
  static func isBrowserPageRole(_ role: String) -> Bool {
    ["webarea", "axwebarea", "document", "axdocument"].contains(
      role.lowercased().filter(\.isLetter))
  }

  static func hasBrowserPage(_ controls: [Control]) -> Bool {
    controls.contains { item in
      guard item.visible != false, !item.name.isEmpty else { return false }
      return item.ref == "ocr"
        || (item.inBrowserPage && !isBrowserPageRole(item.role)
          && usableControl(item, app: ""))
    }
  }

  static func observationOnly(_ request: String) -> Bool {
    request.range(
      of:
        #"^(?:what|which|where|tell me|describe|look|see|read|summari[sz]e|explain|show me|can you see|point to)\b"#,
      options: [.regularExpression, .caseInsensitive]) != nil
  }

  static func visualQuestion(_ request: String) -> Bool {
    let text = Intent.clean(request).lowercased()
    guard text.range(
      of: #"^(?:(?:can|could|do) you )?(?:what|which|who|where|how many|is there|are there|describe|explain|look at|tell me|see)\b"#,
      options: .regularExpression) != nil,
      text.range(of: #"^what (?:is|are) (?:(?:a|an) )?(?:youtube )?(?:thumbnails?|photos?|images?|pictures?)$"#,
        options: .regularExpression) == nil,
      QuickCommand.parts(text).count == 1
    else { return false }
    return text.range(
      of: #"\b(?:thumbnails?|photos?|pictures?|images?|illustrations?|faces?|colou?rs?|outfits?|wearing|looks? like|people (?:on|in)|you see|on (?:this|my|the) (?:screen|display)|(?:describe|look at) (?:this|the|my) (?:screen|window))\b"#,
      options: .regularExpression) != nil
  }
  // No control list is ever sent as a successful observation of a Mac window.
  static func usable(_ controls: [Control], app: String) -> Bool {
    controls.contains { usableControl($0, app: app) }
  }

  private static func usableControl(_ item: Control, app: String) -> Bool {
    let ignored = [
      "window", "application", "group", "toolbar", "splitgroup", "scrollarea", "unknown",
      "webarea", "document",
    ]
    if ignored.contains(item.role) { return false }
    if app == "System Settings"
      && ["button close", "button minimize", "button zoom", "button full screen"].contains(
        item.label.lowercased())
    {
      return false
    }
    return !item.label.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
  }
  static func failure(app: String, trusted: Bool, issue: String, managed: Bool) -> String {
    if !trusted { return Native.access }
    if managed {
      return "The connected page has no readable controls yet. Wait for it to load and retry."
    }
    if app == "System Settings" {
      return
        "macOS returned no readable settings controls. You can still open a pane by name, such as “Open Wi-Fi settings”."
    }
    if !issue.isEmpty { return issue }
    return
      "\(app) has no readable controls right now. Try another window or enable visible text recognition."
  }
}

extension Session {
  // Only an explicit, one-time repair launch uses this sequence.
  func requestRepair() {
    refreshPermissions()
    if !permissions.read {
      let options =
        [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
      _ = AXIsProcessTrustedWithOptions(options)
    }
    Task { @MainActor in
      for _ in 0..<45 {
        if AXIsProcessTrusted() { break }
        try? await Task.sleep(for: .seconds(1))
      }
      if AXIsProcessTrusted() && !CGPreflightPostEventAccess() { _ = CGRequestPostEventAccess() }
      if !CGPreflightScreenCaptureAccess() { _ = CGRequestScreenCaptureAccess() }
      refreshPermissions()
    }
  }
  func requestScreen() {
    refreshPermissions()
    screenSetup = !screenGranted
    accessNeeded = false
    answer = screenGranted ? "Screen access is already enabled." : ""
    readWindowText = true
    if !CGPreflightScreenCaptureAccess() { _ = CGRequestScreenCaptureAccess() }
    refreshPermissions()
  }
}

struct ScreenCard: View {
  @ObservedObject var s: Session
  var body: some View {
    VStack(alignment: .leading, spacing: 10) {
      HStack {
        Image(systemName: s.screenGranted ? "checkmark.circle.fill" : "display").foregroundStyle(
          s.screenGranted ? Color.green : Color.blue)
        Text(s.screenGranted ? "Screen access enabled" : "Allow screen access").font(.headline)
        Spacer()
        Button {
          s.screenSetup = false
          s.wantsDisplayAccess = false
        } label: {
          Image(systemName: "xmark")
        }.buttonStyle(.plain)
      }
      Text(
        s.wantsDisplayAccess
          ? "Allow live capture of all connected displays. Codex or Claude can receive the latest view when a request needs images."
          : s.screenGranted
          ? "OpenSkydive can read visible text in the active window on request. Recognized text goes to your selected AI. Clicking and typing use separate device access."
          : "Enable OpenSkydive in Screen & System Audio Recording. If macOS asks, quit and reopen the app. Only the visible text goes to your AI on request."
      )
      .font(.callout).fixedSize(horizontal: false, vertical: true)
      Spacer(minLength: 0)
      HStack {
        Button(s.wantsDisplayAccess ? "Pick a Display" : "Share Window") {
          s.screenSetup = false
          if s.wantsDisplayAccess { s.shareEntireDisplay() } else { s.share() }
        }
        Spacer()
        if s.screenGranted {
          Button("Done") { s.screenSetup = false }.buttonStyle(.borderedProminent)
        } else {
          Button("Show in Finder") {
            NSWorkspace.shared.activateFileViewerSelecting([Bundle.main.bundleURL])
          }
          Button("Open Settings") {
            NSWorkspace.shared.open(
              URL(
                string:
                  "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture")!)
          }.buttonStyle(.borderedProminent)
        }
      }
    }.padding(16).frame(height: 158).background(
      .regularMaterial, in: RoundedRectangle(cornerRadius: 20)
    ).frame(height: 166)
  }
}
