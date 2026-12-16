import AppKit
#if OPEN_SKYDIVE_SPARKLE
  import Sparkle
#endif

// All shipped releases use a three-part version and, for previews, a numeric suffix.
struct ReleaseVersion: Comparable {
  let numbers: [Int]
  let preview: Int?

  init?(_ tag: String) {
    let version = tag.hasPrefix("v") ? String(tag.dropFirst()) : tag
    let pieces = version.components(separatedBy: "-preview.")
    let parts = pieces[0].split(separator: ".", omittingEmptySubsequences: false)
    guard (1...2).contains(pieces.count), parts.count == 3,
      parts.allSatisfy({ $0.range(of: #"^[0-9]+$"#, options: .regularExpression) != nil })
    else { return nil }
    let numbers = parts.compactMap { Int($0) }
    guard numbers.count == 3 else { return nil }
    self.numbers = numbers
    if pieces.count == 2 {
      guard let index = Int(pieces[1]), index > 0, String(index) == pieces[1] else { return nil }
      preview = index
    } else {
      preview = nil
    }
  }

  static func < (left: Self, right: Self) -> Bool {
    if left.numbers != right.numbers {
      return left.numbers.lexicographicallyPrecedes(right.numbers)
    }
    if let leftPreview = left.preview {
      return right.preview.map { leftPreview < $0 } ?? true
    }
    return false
  }
}

@MainActor final class Updates {
  private static let releases = URL(string: "https://github.com/Open-Dev-Society/OpenSkydive/releases")!
  private static let api = URL(
    string: "https://api.github.com/repos/Open-Dev-Society/OpenSkydive/releases?per_page=20")!
  private static let checkKey = "openSkydivePreviewUpdateChecks"
  private static let successfulCheckKey = "openSkydiveLastPreviewUpdateCheck"

  #if OPEN_SKYDIVE_SPARKLE
    private let controller = SPUStandardUpdaterController(
      startingUpdater: true, updaterDelegate: nil, userDriverDelegate: nil)
  #else
    private var timer: Timer?
    private var checking = false
    private(set) var availableTag: String?
    var onAvailabilityChange: ((Bool) -> Void)?

    private struct Release: Decodable {
      struct Asset: Decodable { let name: String }
      let tag_name: String
      let draft: Bool
      let assets: [Asset]
    }
  #endif

  var currentVersion: String {
    Bundle.main.object(forInfoDictionaryKey: "OpenSkydiveReleaseTag") as? String
      ?? Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
      ?? "OpenSkydive"
  }

  var canInstallAutomatically: Bool {
    #if OPEN_SKYDIVE_SPARKLE
      true
    #else
      false
    #endif
  }

  var automaticallyChecks: Bool {
    get {
      #if OPEN_SKYDIVE_SPARKLE
        controller.updater.automaticallyChecksForUpdates
      #else
        UserDefaults.standard.object(forKey: Self.checkKey) as? Bool ?? true
      #endif
    }
    set {
      #if OPEN_SKYDIVE_SPARKLE
        controller.updater.automaticallyChecksForUpdates = newValue
      #else
        UserDefaults.standard.set(newValue, forKey: Self.checkKey)
        if newValue { checkInBackground() }
      #endif
    }
  }

  var automaticallyInstalls: Bool {
    get {
      #if OPEN_SKYDIVE_SPARKLE
        controller.updater.automaticallyDownloadsUpdates
      #else
        false
      #endif
    }
    set {
      #if OPEN_SKYDIVE_SPARKLE
        controller.updater.automaticallyDownloadsUpdates = newValue
      #endif
    }
  }

  var canCheck: Bool {
    #if OPEN_SKYDIVE_SPARKLE
      controller.updater.canCheckForUpdates
    #else
      !checking
    #endif
  }

  var pendingVersion: String? {
    #if OPEN_SKYDIVE_SPARKLE
      nil
    #else
      availableTag
    #endif
  }

  func start(onAvailabilityChange: @escaping (Bool) -> Void) {
    #if !OPEN_SKYDIVE_SPARKLE
      self.onAvailabilityChange = onAvailabilityChange
      checkInBackground()
      timer = Timer.scheduledTimer(withTimeInterval: 3600, repeats: true) { [weak self] _ in
        Task { @MainActor in self?.checkInBackground() }
      }
    #endif
  }

  func checkNow() {
    #if OPEN_SKYDIVE_SPARKLE
      controller.checkForUpdates(nil)
    #else
      Task { await checkPreview(interactive: true) }
    #endif
  }

  func openReleases() {
    if let pendingVersion {
      NSWorkspace.shared.open(Self.releases.appendingPathComponent("tag").appendingPathComponent(pendingVersion))
    } else {
      NSWorkspace.shared.open(Self.releases)
    }
  }

  #if !OPEN_SKYDIVE_SPARKLE
    private func checkInBackground() {
      guard automaticallyChecks else { return }
      let last = UserDefaults.standard.object(forKey: Self.successfulCheckKey) as? Date
      guard last.map({ Date().timeIntervalSince($0) >= 86400 }) ?? true else { return }
      Task { await checkPreview(interactive: false) }
    }

    private func checkPreview(interactive: Bool) async {
      guard !checking, let installed = ReleaseVersion(currentVersion) else { return }
      checking = true
      defer { checking = false }
      do {
        var request = URLRequest(url: Self.api, timeoutInterval: 12)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse, http.statusCode == 200,
          http.url?.scheme == "https", http.url?.host == Self.api.host, data.count < 2_000_000
        else { throw Problem("The release service is temporarily unavailable.") }
        let releases = try JSONDecoder().decode([Release].self, from: data)
        let newer = releases.compactMap { release -> (ReleaseVersion, String)? in
          guard !release.draft, let version = ReleaseVersion(release.tag_name), version > installed,
            release.assets.contains(where: { asset in
              asset.name.hasPrefix("OpenSkydive-")
                && (asset.name.hasSuffix("-arm64.dmg") || asset.name.hasSuffix("-arm64.pkg"))
            })
          else { return nil }
          return (version, release.tag_name)
        }.max { $0.0 < $1.0 }
        availableTag = newer?.1
        UserDefaults.standard.set(Date(), forKey: Self.successfulCheckKey)
        onAvailabilityChange?(availableTag != nil)
        if interactive, let tag = availableTag {
          if show("OpenSkydive \(tag) is available", "Download the preview from GitHub.", button: "Open Release") {
            openReleases()
          }
        } else if interactive {
          _ = show("You’re up to date", "This Mac is running OpenSkydive \(currentVersion).")
        }
      } catch {
        if interactive {
          _ = show("Couldn’t check for updates", "Try again in a moment, or open the Releases page.")
        }
      }
    }

    private func show(_ title: String, _ detail: String, button: String? = nil) -> Bool {
      NSApp.activate(ignoringOtherApps: true)
      let alert = NSAlert()
      alert.messageText = title
      alert.informativeText = detail
      if let button { alert.addButton(withTitle: button) }
      alert.addButton(withTitle: button == nil ? "OK" : "Later")
      return alert.runModal() == .alertFirstButtonReturn && button != nil
    }
  #endif
}
