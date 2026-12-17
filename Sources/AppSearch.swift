import AppKit

extension Intent {
  static func searchChain(_ text: String, active: String?) -> (
    app: String, words: String, next: String
  )? {
    guard
      let pair = group(
        clean(text),
        #"^(.+?),? (?:then|and then|and) ((?:play|click|tap|scroll|select|read|summarize|describe)\b.+)$"#
      ),
      pair[0].filter({ "\"“”".contains($0) }).count % 2 == 0,
      case .appSearch(let name, let words) = resolve(pair[0], active: active)
    else { return nil }
    return (name, words, pair[1])
  }

  static func searchDestination(
    _ raw: String, active: String?, preferred: String?, explicitBrowser: Bool
  ) -> Destination? {
    let text = clean(raw)
    let verb = #"(?:search|serach|seach|look up|find)"#
    func route(_ target: String, _ terms: String, required: Bool = true) -> Destination? {
      let name = strip(target, #"^(?:the |my )|(?: app| application)$"#)
      let words = terms.trimmingCharacters(in: CharacterSet(charactersIn: " \"“”"))
      guard !words.isEmpty else { return nil }
      if let url = search(words, site: name) { return .web(url, preferred) }
      if let browser = browser(name), let url = search(words, site: "google") {
        return .web(url, browser)
      }
      if ["web", "internet", "online"].contains(name.lowercased()),
        let url = search(words, site: "google")
      {
        return .web(url, preferred)
      }
      if ["spotify", "spotifi", "spottyfi", "spotifai"].contains(key(name)) {
        if explicitBrowser, let url = AppSearch.spotifyWeb(words) { return .web(url, preferred) }
        return .appSearch("Spotify", words)
      }
      if let app = application(name) { return .appSearch(app, words) }
      if ["x", "xcom", "twitter"].contains(key(name)) {
        var url = URLComponents(string: "https://x.com/search")!
        url.queryItems = [URLQueryItem(name: "q", value: words)]
        if let url = url.url { return .web(url, preferred) }
      }
      return required ? .unknownSearch(target) : nil
    }
    // Parse the scope before the generic web-search fallback. Quoted text,
    // dictation, and unrelated commands never enter this grammar.
    if let parts = group(
      text,
      #"^(?:open |launch |switch to |in |on |use )?(.{1,48}?)(?:,? (?:and then |and |then |to )?|, )"#
        + verb + #"(?: for)? (.+)$"#),
      !["search", "find", "look", "serach", "seach", "type", "insert"].contains(
        parts[0].lowercased().split(separator: " ").first.map(String.init) ?? ""),
      let result = route(parts[0], parts[1], required: false)
    {
      if let b = browser(parts[0]),
        let nested = searchDestination(
          "search " + parts[1], active: nil, preferred: b, explicitBrowser: true)
      {
        return nested
      }
      return result
    }
    guard let rest = group(text, "^" + verb + #"(?: for)? (.+)$"#)?.first else { return nil }
    if let parts = group(rest, #"^(?:the web|online|the internet)(?: for)? (.+)$"#),
      let url = search(parts[0], site: "google")
    {
      return .web(url, preferred)
    }
    if let parts = group(rest, #"^(?:in |on )?(.{1,48}?) for (.+)$"#),
      let result = route(parts[0], parts[1], required: rest.lowercased().hasPrefix("in "))
    {
      return result
    }
    if let parts = group(rest, #"^(.+) (?:in|on|using|inside|within) (.{1,48})$"#) {
      if ["this app", "the current app", "current app", "this window", "this page", "this tab"]
        .contains(parts[1].lowercased())
      {
        if let active { return .appSearch(active, parts[0]) }
        return .unknownSearch(parts[1])
      }
      return route(parts[1], parts[0], required: !text.lowercased().hasPrefix("find "))
    }
    if let parts = group(rest, #"^(.+) i (.{1,40})$"#),
      let result = route(parts[1], parts[0], required: false)
    {
      return result
    }
    if let parts = group(rest, #"^(?:on|in) (\S+) (.+)$"#),
      let result = route(parts[0], parts[1], required: false)
    {
      return result
    }
    if let site = group(
      text, #"^search (you ?tube|git ?hub|google(?: maps)?|reddit|duckduckgo) (.+)$"#)
    {
      return route(site[0], site[1])
    }
    if rest.lowercased().hasPrefix("the web ") || rest.lowercased().hasPrefix("online ")
      || explicitBrowser
    {
      return nil
    }
    if text.lowercased().hasPrefix("find ") { return nil }
    if let parts = group(rest, #"^(spotify|spot ify) (.+)$"#) { return route(parts[0], parts[1]) }
    if let active, browser(active) == nil, active != "OpenSkydive" {
      return .appSearch(active, strip(rest, #"\s+(?:here|in this app)$"#))
    }
    return nil
  }
}

enum AppSearch {
  static func encoded(_ words: String) -> String? {
    words.addingPercentEncoding(withAllowedCharacters: .alphanumerics)
  }
  static func spotifyWeb(_ words: String) -> URL? {
    encoded(words).flatMap { URL(string: "https://open.spotify.com/search/" + $0) }
  }
  static func spotifyURI(_ words: String) -> URL? {
    encoded(words).flatMap { URL(string: "spotify:search:" + $0) }
  }

  static func searchField(_ controls: [Control]) throws -> Control? {
    let matches = controls.filter { item in
      item.visible != false
        && ["textfield", "textarea", "combobox", "searchfield", "searchbox"].contains(item.role)
        && item.searchField
    }
    if matches.count > 1 {
      let primary = matches.filter { ["search", "search…", "search..."].contains($0.name) }
      guard primary.count == 1 else {
        throw Problem("There are several search fields. Name the one you want.")
      }
      return primary.first
    }
    return matches.first
  }
}

extension Session {
  func searchApp(_ app: String, terms: String) async throws -> String {
    guard !terms.isEmpty, terms.utf8.count < 2048,
      terms.rangeOfCharacter(from: .controlCharacters) == nil
    else { throw Problem("Use a single search phrase.") }
    inspection.interpret("Search inside " + app)
    let action = inspection.start("Search " + app + " for “" + terms + "”")
    if strictReview {
      status = "Review"
      review = "Search in \(app) for \(terms)"
      let ok = await withCheckedContinuation { authorization = $0 }
      try Task.checkCancellation()
      guard ok else { return "Cancelled." }
    }
    status = "Searching in " + app
    if app == "Spotify" {
      guard let installed = Desktop.findApp("Spotify") else {
        guard let url = AppSearch.spotifyWeb(terms) else {
          throw Problem("I couldn’t build the Spotify search.")
        }
        _ = try await Desktop.navigate(url, in: preferredBrowser)
        inspection.mark(action, .sent)
        return "Opened Spotify search in the browser."
      }
      guard Bundle(url: installed)?.bundleIdentifier == "com.spotify.client",
        let uri = AppSearch.spotifyURI(terms)
      else { throw Problem("I couldn’t verify Spotify on this Mac.") }
      try Task.checkCancellation()
      let opened = try await NSWorkspace.shared.open(
        [uri], withApplicationAt: installed, configuration: NSWorkspace.OpenConfiguration())
      guard opened.bundleIdentifier == "com.spotify.client" else {
        throw Problem("I couldn’t reach Spotify.")
      }
      if AXIsProcessTrusted() {
        let root = AXUIElementCreateApplication(opened.processIdentifier)
        _ = AXUIElementSetAttributeValue(root, "AXManualAccessibility" as CFString, kCFBooleanTrue)
        for _ in 0..<4 {
          try await Task.sleep(for: .milliseconds(220))
          guard opened.isActive else { continue }
          let controls = try await Native.tree(opened.processIdentifier)
          if controls.contains(where: {
            $0.role == "webarea" && $0.name.localizedCaseInsensitiveContains(terms)
          }) {
            inspection.mark(action, .verified)
            return "Showing Spotify results for “\(terms)”."
          }
        }
      }
      inspection.mark(action, .sent)
      return "Sent “\(terms)” to Spotify search."
    }
    let pid = try await Desktop.launch(app)
    try followLaunchedApp(pid)
    guard permissions.ready else { throw Problem(Native.access) }
    let result = try await searchWindow(pid: pid, app: app, terms: terms)
    inspection.mark(action, .verified)
    return result
  }

  func searchWindow(pid: pid_t, app: String, terms: String) async throws -> String {
    let target = destination
    func ready() async throws {
      try await waitForDestination(target, foreground: true)
      try Native.verify(pid)
    }
    try await ready()
    let root = AXUIElementCreateApplication(pid)
    _ = AXUIElementSetAttributeValue(root, "AXManualAccessibility" as CFString, kCFBooleanTrue)
    var revealed = false
    for _ in 0..<5 {
      try await ready()
      let items = try await Native.tree(pid, window: target?.window)
      try await ready()
      if let field = try AppSearch.searchField(items), let element = field.native,
        Native.isEditable(element)
      {
        if let point = field.point { marker(point, "Search in " + app) }
        defer { marker(nil, "done") }
        await arrive()
        try await ready()
        try Native.act(Step(kind: .click, target: 1, value: ""), element: element, pid: pid)
        for delay in [10, 16, 24, 36, 60, 90, 140] {
          try await ready()
          if let field: AXUIElement = Native.attr(root, kAXFocusedUIElementAttribute),
            field == element
          {
            break
          }
          try await Task.sleep(for: .milliseconds(delay))
        }
        try await ready()
        guard let focused: AXUIElement = Native.attr(root, kAXFocusedUIElementAttribute),
          focused == element
        else { throw Problem("The search field lost focus. I stopped.") }
        let value: String = Native.attr(element, kAXValueAttribute) ?? ""
        if !value.isEmpty {
          var range = CFRange(location: 0, length: value.utf16.count)
          let selectedRange = AXValueCreate(.cfRange, &range).map {
            AXUIElementSetAttributeValue(element, kAXSelectedTextRangeAttribute as CFString, $0)
          }
          if selectedRange != .success {
            try await ready()
            try Native.press("cmd+a", pid: pid)
          }
          for _ in 0..<8 {
            if let selected: String = Native.attr(element, kAXSelectedTextAttribute),
              selected == value
            {
              break
            }
            try await Task.sleep(for: .milliseconds(35))
          }
          guard let selected: String = Native.attr(element, kAXSelectedTextAttribute),
            selected == value
          else {
            throw Problem("I couldn’t select the previous search.")
          }
        }
        try await ready()
        guard let current: AXUIElement = Native.attr(root, kAXFocusedUIElementAttribute),
          current == element
        else { throw Problem("The field changed. I stopped.") }
        try await Native.insert(terms, into: element, pid: pid)
        for delay in [0, 12, 22, 36, 50, 70, 90, 120] {
          if delay > 0 { try await Task.sleep(for: .milliseconds(delay)) }
          try await waitForDestination(target)
          if let actual: String = Native.attr(element, kAXValueAttribute), actual == terms {
            return "Entered “\(terms)” in \(app)’s search field."
          }
        }
        throw Problem("I couldn’t verify the search text in " + app + ".")
      }
      let buttons = items.filter {
        $0.visible == true && $0.role == "button" && $0.name == "search"
      }
      if !revealed, buttons.count == 1, let button = buttons.first, let el = button.native {
        if let point = button.point { marker(point, "Search") }
        defer { marker(nil, "done") }
        await arrive()
        try await ready()
        try Native.act(Step(kind: .click, target: 1, value: ""), element: el, pid: pid)
        revealed = true
      }
      try await Task.sleep(for: .milliseconds(140))
    }
    throw Problem(
      "I couldn’t identify a search field in \(app). Say “search the web for \(terms)” if you want a web search."
    )
  }
}
