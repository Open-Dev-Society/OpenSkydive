import AppKit

/// Resolve explicit destinations before consulting a model. A spoken browser
/// name is a constraint on where the action happens, never a search term.
enum Intent {
  static let browsers = [
    "Vivaldi", "Safari", "Google Chrome", "Firefox", "Brave Browser", "Microsoft Edge", "Arc",
    "Zen",
  ]
  static let sites = [
    "youtube": "www.youtube.com", "gmail": "mail.google.com",
    "google": "www.google.com",
    "googlemaps": "maps.google.com", "googledrive": "drive.google.com", "github": "github.com",
    "googlecalendar": "calendar.google.com", "googledocs": "docs.google.com",
    "reddit": "www.reddit.com",
    "linkedin": "www.linkedin.com", "instagram": "www.instagram.com", "chatgpt": "chatgpt.com",
    "whatsappweb": "web.whatsapp.com", "wikipedia": "www.wikipedia.org",
    "netflix": "www.netflix.com",
    "twitter": "x.com", "stackoverflow": "stackoverflow.com", "amazon": "www.amazon.com",
  ]
  static let aliases = [
    "vivaldi": "Vivaldi", "vivaldibrowser": "Vivaldi", "vivaldy": "Vivaldi", "vivalti": "Vivaldi",
    "vivaaldi": "Vivaldi", "wevaldi": "Vivaldi", "vevaldi": "Vivaldi", "vavaldy": "Vivaldi",
    "vvaldi": "Vivaldi", "viability": "Vivaldi",
    "vivalent": "Vivaldi", "vivaldee": "Vivaldi", "vivaldhi": "Vivaldi", "vivaallday": "Vivaldi",
    "chrome": "Google Chrome", "brave": "Brave Browser", "edge": "Microsoft Edge",
    "calc": "Calculator", "settings": "System Settings", "systempreferences": "System Settings",
    "vscode": "Visual Studio Code", "vscodeeditor": "Visual Studio Code",
    "chatgpt": "ChatGPT", "whatsapp": "WhatsApp", "applemusic": "Music", "applenotes": "Notes",
    "applehome": "Home",
    "applemail": "Mail", "keynote": "Keynote Creator Studio", "pages": "Pages Creator Studio",
    "numbers": "Numbers Creator Studio",
  ]
  static let opening =
    #"^(?:open(?: up)?|load|launch|start|pull up|bring up|bring back|switch to|go to|take me to|visit|navigate to|show me|run)\s+(?:(?:the|my)\s+)?"#
  static func key(_ s: String) -> String { s.lowercased().filter { $0.isLetter || $0.isNumber } }
  static func strip(_ s: String, _ expression: String) -> String {
    s.replacingOccurrences(
      of: expression, with: "", options: [.regularExpression, .caseInsensitive]
    ).trimmingCharacters(in: .whitespacesAndNewlines)
  }
  static func clean(_ s: String) -> String {
    var t = s.trimmingCharacters(in: .whitespacesAndNewlines)
    t = strip(
      t,
      #"^(?:(?:hey(?: (?:open ?)?skydive)?|ok(?:ay)?|please|now|then|and then|and|can you|could you|would you|will you|kindly|i (?:want|need) you to|just)[, ]+)+"#
    )
    return strip(t, #"(?:(?:[, ]+(?:please|for me|right now))|[.?!,])+$"#)
  }
  static func group(_ s: String, _ regex: String) -> [String]? {
    guard
      let match = try? NSRegularExpression(pattern: regex, options: [.caseInsensitive]).firstMatch(
        in: s, range: NSRange(s.startIndex..., in: s))
    else { return nil }
    return (1..<match.numberOfRanges).map { index in
      guard let range = Range(match.range(at: index), in: s) else { return "" }
      return String(s[range])
    }
  }
  static func browser(_ raw: String) -> String? {
    let k = key(strip(raw, #"^(?:the |my )|(?: browser| app)$"#))
    if let name = aliases[k], browsers.contains(name) { return name }
    if let exact = browsers.first(where: { key($0) == k }) { return exact }
    // Voice often splits "Vi Valdi" or substitutes one vowel.
    if k.range(of: #"^(?:v|w)[iae]v[aoue]l[dt](?:i|y|ee|ie)$"#, options: .regularExpression) != nil
    {
      return "Vivaldi"
    }
    return nil
  }
  static func namedBrowser(in query: String) -> String? {
    let words = query.split(whereSeparator: { !$0.isLetter }).map(String.init)
    for i in words.indices {
      for count in [2, 1] where i + count <= words.count {
        if let name = browser(words[i..<(i + count)].joined(separator: " ")) { return name }
      }
    }
    return nil
  }
  static func application(_ raw: String) -> String? {
    let name = strip(raw, #"(?: application| app|\.app)$"#)
    guard !name.isEmpty, !name.contains("/"), !name.contains(":") else { return nil }
    if let browser = browser(name) { return browser }
    let canonical = aliases[key(name)] ?? name
    if let url = Desktop.findApp(canonical) ?? Desktop.findApp(name) {
      return url.deletingPathExtension().lastPathComponent
    }
    return nil
  }
  static func asksForDefaultBrowser(_ query: String) -> Bool {
    let text = clean(query)
    let name = strip(strip(text, opening), #"^(?:the|my)\s+"#)
    return ["browser", "web browser", "default browser", "default web browser", "internet browser"]
      .contains(name.lowercased())
  }
  static func appCommand(_ query: String, active: String? = nil) -> String? {
    let text = clean(query)
    if active != nil, ForegroundIntent.label(text) != nil { return nil }
    let name = strip(text, opening)
    if asksForDefaultBrowser(text) {
      return Desktop.defaultBrowser?.deletingPathExtension().lastPathComponent
    }
    guard name != text || browser(text) != nil else { return nil }
    return application(name)
  }
  enum Destination {
    case app(String)
    case folder(URL)
    case web(URL, String?)
    case first(String, String)
    case appSearch(String, String)
    case unknownSearch(String)
  }
  static func search(_ terms: String, site: String) -> URL? {
    let endpoint: [String: (String, String)] = [
      "youtube": ("https://www.youtube.com/results", "search_query"),
      "github": ("https://github.com/search", "q"),
      "google": ("https://www.google.com/search", "q"),
      "googlemaps": ("https://www.google.com/maps/search/", "query"),
      "reddit": ("https://www.reddit.com/search/", "q"),
      "duckduckgo": ("https://duckduckgo.com/", "q"),
    ]
    guard let (base, param) = endpoint[key(site)], !terms.isEmpty else { return nil }
    var components = URLComponents(string: base)!
    components.queryItems = [URLQueryItem(name: param, value: terms)]
    if key(site) == "googlemaps" {
      components.queryItems?.append(URLQueryItem(name: "api", value: "1"))
    }
    components.percentEncodedQuery = components.percentEncodedQuery?.replacingOccurrences(
      of: "+", with: "%2B")
    return components.url
  }
  // A spoken port belongs to the address. Keep it out of browser search,
  // and never infer a development port from the title of a nearby tab.
  static func localURL(_ name: String) -> URL? {
    guard
      let parts = group(
        name,
        #"^(?:(https?)://)?(local\s?host|127\.0\.0\.1)(?:(?:\s*:\s*|\s+(?:(?:(?:on|at) )?port |colon )?)([0-9]{1,5}|[0-9]{1,2},[0-9]{3}|[0-9](?: [0-9]){1,4}))?([/?#][^\s]*)?$"#
      )
    else { return nil }
    let scheme = parts[0].isEmpty ? "http" : parts[0].lowercased()
    let host = parts[1] == "127.0.0.1" ? parts[1] : "localhost"
    var address = scheme + "://" + host
    if !parts[2].isEmpty {
      guard let port = UInt16(parts[2].filter { $0.isNumber }), port > 0 else { return nil }
      address += ":\(port)"
    }
    guard let url = URL(string: address + parts[3]), url.host == host,
      url.user == nil, url.password == nil
    else { return nil }
    return url
  }

  static func webURL(_ name: String) -> URL? {
    if let url = localURL(name) { return url }
    if ["googlemail", "gmailinbox"].contains(key(name)) {
      return URL(string: "https://mail.google.com")
    }
    if let host = sites[key(name)] { return URL(string: "https://" + host) }
    if name.lowercased() == "x com" { return URL(string: "https://x.com") }
    let text = name.replacingOccurrences(of: " dot ", with: ".", options: .caseInsensitive)
      .replacingOccurrences(of: #"\s*\.\s*"#, with: ".", options: .regularExpression)
    guard text.rangeOfCharacter(from: .whitespacesAndNewlines) == nil,
      let url = URL(string: text.contains("://") ? text : "https://" + text),
      let host = url.host, host.contains("."), url.user == nil, url.password == nil,
      ["https", "http"].contains(url.scheme?.lowercased() ?? ""),
      host.range(of: #"^[a-zA-Z0-9.-]+\.[a-zA-Z]{2,}$"#, options: .regularExpression) != nil
    else { return nil }
    return url
  }

  enum TabPreference { case current, new, automatic }
  // Parse placement as part of navigation, without changing searches or literal text.
  static func navigation(_ raw: String) -> (text: String, tab: TabPreference) {
    let text = clean(raw)
    let original: (String, TabPreference) = (text, .automatic)
    // Speech recognition often writes the placement cue as “hair” or “hear”.
    // Only interpret a leading cue immediately before a navigation command.
    let prefix = strip(
      text, #"^(?:(?:right )?(?:here|hear|hair)|in (?:this|the current|the same) tab)[,.]?\s+"#)
    let leading = prefix != text
    let command = leading ? clean(prefix) : text
    if leading && strip(command, opening) == command { return original }
    let parts = group(
      command,
      #"^(.+?)(?:,?\s+)((?:right )?(?:here|hear|hair)|there|(?:in|on) (?:this|the current|the same|current|same|a new|a separate|a seperate|new|another) tab|in (?:this|the same) (?:window|browser))$"#
    )
    guard leading || parts != nil else { return original }
    let core = parts?[0] ?? command
    if core.range(
      of: #"^(?:type|insert|search|look up|find|google)\s"#,
      options: [.regularExpression, .caseInsensitive]) != nil
    {
      return original
    }
    // Require a real address or a known site before removing the placement phrase.
    let destination =
      leading
      ? strip(core, opening)
      : strip(
        core, #"^.*\b(?:open(?: up)?|visit|navigate to|go to|take me to|load)\s+(?:(?:the|my) )?"#)
    let site = strip(
      destination, #"\s+(?:in|on|with|using) (?:vivaldi|safari|chrome|firefox|brave|arc|edge)$"#)
    guard webURL(site) != nil else { return original }
    let suffix = parts?[1].lowercased() ?? "here"
    if suffix == "there" { return (core, .automatic) }
    let newTab = ["new", "separate", "seperate", "another"].contains { suffix.contains($0) }
    return (core, newTab ? .new : .current)
  }

  static func resolve(_ raw: String, using current: String? = nil, active: String? = nil)
    -> Destination?
  {
    var text = navigation(raw).text
    // Conversational qualifiers on a known service shouldn't send a simple
    // navigation request through the general planner.
    if let parts = group(text, #"^((?:open|switch to|go to|bring up|take me to) (?:the |my )?)(.+?) (?:for me|again|right now|website|site|in (?:the |my )?browser)$"#),
      sites[key(parts[1])] != nil {
      text = parts[0] + parts[1]
    }
    guard !text.isEmpty else { return nil }
    var preferred = current
    var explicitBrowser = false
    if let b = browser(text) { return .app(b) }
    if let parts = group(text, #"^(.+)\s+(?:using|on|in|with)\s+(.+)$"#), let b = browser(parts[1])
    {
      text = parts[0]
      preferred = b
      explicitBrowser = true
    } else if let parts = group(
      text,
      #"^(?:in |using |use |on )?(.{2,25}?)(?:, | to | and | )((?:open|visit|search|go to|look up|google|find) .+)$"#
    ), let b = browser(parts[0]) {
      text = parts[1]
      preferred = b
      explicitBrowser = true
    }
    if let target = searchDestination(
      text, active: active, preferred: preferred, explicitBrowser: explicitBrowser)
    {
      return target
    }
    if let parts = group(text, #"^(.+?)(?:,? (?:and then|and|then|to) |, )(.+)$"#) {
      if let app = appCommand(parts[0], active: active) {
        if let b = browser(app), case .web(let url, _) = resolve(parts[1], using: b) {
          return .web(url, b)
        }
        return .first(app, parts[1])
      }
      let site = strip(parts[0], opening)
      if let terms = group(parts[1], #"^(?:search(?: for)?|look up|find) (.+)$"#)?.first,
        let url = search(terms, site: site)
      {
        return .web(url, preferred)
      }
    }
    if let parts = group(
      text,
      #"^(?:search|find|look up)(?: for)? (.+?) (?:on|in) (you ?tube|git ?hub|google(?: maps)?|reddit|duckduckgo)$"#
    ),
      let url = search(parts[0], site: parts[1])
    {
      return .web(url, preferred)
    }
    if let parts = group(
      text,
      #"^(?:search(?: on)? )?(you ?tube|git ?hub|google(?: maps)?|reddit|duckduckgo)(?: search)?(?: for)? (.+)$"#
    ),
      let url = search(parts[1], site: parts[0])
    {
      return .web(url, preferred)
    }
    if let terms = group(text, #"^(?:search(?: the web)?(?: for)?|look up|find online) (.+)$"#)?
      .first,
      let url = search(terms, site: "google")
    {
      return .web(url, preferred)
    }
    let name = strip(text, opening)
    if !explicitBrowser, let app = appCommand(text, active: active) { return .app(app) }
    if name != text {
      let folder = key(strip(name, #" folder$"#))
      let folders = [
        "desktop": "Desktop", "downloads": "Downloads", "documents": "Documents",
        "pictures": "Pictures", "movies": "Movies",
      ]
      if let path = folders[folder] {
        return .folder(FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(path))
      }
      if folder == "applications" { return .folder(URL(fileURLWithPath: "/Applications")) }
    }
    if name != text || explicitBrowser || text.contains(".") || sites[key(name)] != nil
      || localURL(name) != nil,
      let url = webURL(name)
    {
      return .web(url, preferred)
    }
    return nil
  }
}

extension Desktop {
  @MainActor static func navigate(_ url: URL, in browser: String?) async throws -> String {
    try Task.checkCancellation()
    let target: URL
    if let browser {
      guard let installed = findApp(browser) else {
        throw Problem("I couldn’t find \(browser). No other browser was opened.")
      }
      target = installed
    } else {
      guard let handler = NSWorkspace.shared.urlForApplication(toOpen: url) else {
        throw Problem("No default browser is configured.")
      }
      target = handler
    }
    let launched = try await NSWorkspace.shared.open(
      [url], withApplicationAt: target, configuration: NSWorkspace.OpenConfiguration())
    guard launched.bundleIdentifier == Bundle(url: target)?.bundleIdentifier else {
      throw Problem("The selected browser didn’t open.")
    }
    return target.deletingPathExtension().lastPathComponent
  }
}

extension Step {
  // Default review policy: keep an explicit boundary around changes with
  // consequences outside the current view, and ambiguous physical input.
  func needsReview(in controls: [Control], app: String, strict: Bool, like: LikeTarget? = nil)
    -> Bool
  {
    if strict { return true }
    switch kind {
    case .launch:
      return Intent.browser(value) == nil
        && ![
          "Calculator", "Music", "Finder", "Notes", "Calendar", "TextEdit", "Spotify", "Preview",
        ].contains(value)
    case .scroll, .point, .answer, .finish: return false
    case .press:
      let shortcuts = [
        "tab", "shift+tab", "up", "down", "left", "right", "escape", "cmd+f", "cmd+a", "cmd+c",
        "cmd+l", "cmd+t", "cmd+n", "cmd+r", "cmd+shift+]", "cmd+shift+[",
      ]
      return !shortcuts.contains(value.lowercased())
    case .click, .rightClick, .doubleClick, .type:
      guard let control = try? control(in: controls), control.ref.hasPrefix("@") else {
        return true
      }
      if control.isReaction {
        guard kind == .click, let like, Intent.browser(app) != nil, !control.alreadyLiked,
          (try? like.index(in: controls)) == target - 1
        else { return true }
        return false
      }
      let label = control.label.lowercased()
      if label.range(
        of:
          #"\b(send|reply|share|post|submit|commit|publish|pay|checkout|order|purchase|buy|subscribe|transfer|delete|remove|trash|erase|discard|empty|reset|confirm|allow|approve|authorize|install|run|execute|save|replace|move|upload|download|accept|invite|call|password|passcode|secret|token|credential|card|pin|sign|log|logout|quit|close|cancel|uninstall|permission|access|connect|disconnect|enable|disable)\b"#,
        options: .regularExpression) != nil
      {
        return true
      }
      if [
        "Terminal", "iTerm2", "System Settings", "Keychain Access", "Password", "Passwords",
        "Xcode",
      ].contains(app) {
        return true
      }
      if kind == .type {
        let field =
          (control.native != nil || control.ref.hasPrefix("@web"))
          && ["textfield", "textarea", "combobox", "searchfield", "textbox", "searchbox"]
            .contains(String(label.prefix(while: { $0 != " " })))
        return (!field && !label.contains("search"))
          || value.rangeOfCharacter(from: .controlCharacters) != nil
      }
      if kind == .rightClick { return false }
      return label.range(
        of:
          #"\b(back|forward|previous|next|home|explore|reels|shorts|search|find|view|show|play|pause|textfield|textarea|searchfield|stop|library|browse|tab|tabs|history|bookmarks|sidebar|menu|filter|sort|expand|collapse|zoom|reload|refresh|help|inbox|today|calendar|favorites|recents|folder|axlink|link|axtab)\b"#,
        options: .regularExpression) == nil
    case .drag: return true
    }
  }
}
