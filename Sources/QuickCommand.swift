import AppKit

/// Narrow grammar for requests that can be grounded without a planner.
enum QuickCommand {
  static func incomplete(_ text: String) -> Bool {
    let words = Intent.clean(text).lowercased().split(separator: " ")
    guard let last = words.last else { return true }
    if words.count == 1 {
      return [
        "switch", "open", "click", "type", "search", "launch", "find", "select", "show", "go",
      ].contains(last)
    }
    if words.first == "type" || words.first == "insert" { return false }
    if ["in", "on", "i", "inside", "within"].contains(last),
      words.contains(where: { ["search", "find", "serach", "seach"].contains($0) })
    {
      return true
    }
    return ["my", "the", "your", "a", "an", "and", "then", "into", "to", "using", "with", "for"]
      .contains(last)
  }
  static func parts(_ text: String) -> [String] {
    if let pair = Intent.group(text, #"^(scroll.*?),? (?:and then|and|then) (.+)$"#),
      scroll(Intent.clean(pair[0]).lowercased()) != nil, FeedAction.parse(pair[1]) != nil
    {
      return pair
    }
    // Only split on an explicit action boundary. Quoted dictation stays literal.
    let pattern =
      #"(?i),?\s+(?:and then|then|and)\s+(?=(?:click|tap|press|type|insert text|scroll|select all|(?:open |create |make )?(?:a )?new (?:tab|document))\b)"#
    guard let regex = try? NSRegularExpression(pattern: pattern) else { return [text] }
    var start = text.startIndex
    var result = [String]()
    for match in regex.matches(in: text, range: NSRange(text.startIndex..., in: text)) {
      guard let range = Range(match.range, in: text) else { continue }
      let clause = String(text[start..<range.lowerBound])
      if clause.filter({ "\"“”".contains($0) }).count % 2 != 0 { continue }
      let lower = Intent.clean(clause).lowercased()
      let literal = lower.hasPrefix("type ") || lower.hasPrefix("insert text ")
      if literal && !text[range].lowercased().contains("then")
        && !text[range.upperBound...].lowercased().hasPrefix("click ")
      {
        continue
      }
      guard
        (result.isEmpty && Step.quick(clause) != nil)
          || LocalRequest.parse(clause) != nil || target(clause) != nil
          || keys[lower] != nil || scroll(lower) != nil
      else { return [text] }
      result.append(clause)
      start = range.upperBound
    }
    guard !result.isEmpty, result.count < 6 else { return [text] }
    let last = String(text[start...])
    let lower = Intent.clean(last).lowercased()
    guard
      LocalRequest.parse(last) != nil || target(last) != nil || keys[lower] != nil
        || scroll(lower) != nil
    else { return [text] }
    return result + [last]
  }

  static let keys = [
    "press enter": "return", "press return": "return", "press tab": "tab",
    "press escape": "escape", "press space": "space", "press spacebar": "space",
    "press down arrow": "down", "press up arrow": "up", "press left arrow": "left",
    "press right arrow": "right", "press command l": "cmd+l", "press command f": "cmd+f",
    "select all": "cmd+a", "new tab": "cmd+t", "open a new tab": "cmd+t",
    "open new tab": "cmd+t", "new document": "cmd+n", "open a new document": "cmd+n",
    "create a new document": "cmd+n", "make a new document": "cmd+n",
  ]
  static func scroll(_ query: String) -> String? {
    if ["scroll", "scroll more", "keep scrolling", "scroll the page"].contains(query) {
      return "down"
    }
    if let direction = reel(query) { return direction }
    return Intent.group(
      query, #"^scroll (?:the page )?(down|up|left|right)(?: a bit| a little| please)?$"#)?.first
  }
  static func reel(_ query: String) -> String? {
    if [
      "next reel", "next short", "scroll reel", "scroll the reel", "scroll reels",
      "scroll the reels",
      "scroll to the next reel", "go to the next reel", "swipe up", "next video",
    ].contains(query) {
      return "down"
    }
    if ["previous reel", "previous short", "swipe down", "previous video"].contains(query) {
      return "up"
    }
    return nil
  }
  static func entry(_ query: String) -> (text: String, label: String)? {
    guard
      let fields = Intent.group(
        query,
        #"^(?:please )?(?:type|insert text) (.+?) (?:into|in) (?:the )?(.+?) (?:field|box)[.?!]?$"#),
      let literal = LocalRequest.parse("type " + fields[0]), case .type(let text) = literal
    else { return nil }
    return (text, fields[1].lowercased())
  }

  static func target(_ query: String) -> (kind: Kind, label: String)? {
    if let input = entry(query) { return (.type, input.label) }
    guard
      let parts = Intent.group(
        Intent.clean(query),
        #"^(click|tap|press|point to|show me|where is) (?:on )?(?:the )?(?:button (?:called |named )?)?(.+?)(?: button)?$"#
      )
    else { return nil }
    let spoken = parts[1].lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "\"“”"))
    let label = ["expore", "explor", "explore tab"].contains(spoken) ? "explore" : spoken
    guard !label.contains(" then "), !label.contains(" and ") else { return nil }
    return (["click", "tap", "press"].contains(parts[0].lowercased()) ? .click : .point, label)
  }

  // Only after app, web and folder routing. Use a unique, visible
  // navigation control. A text mention or an ambiguous label needs context.
  static func navigationMatch(_ query: String, in controls: [Control], app: String) -> Step? {
    if target(query)?.kind == .point { return nil }
    let contextual = ForegroundIntent.label(query)
    guard
      let name = contextual ?? Intent.group(
        Intent.clean(query),
        #"^(?:open(?: up)?|go to|take me to|select|choose|switch to) (?:the )?(.+?)(?: button| link)?$"#
      )?.first?.lowercased(), name != "all", name.count <= 90,
      Intent.group(name, #"\b(and|then|or|except|without|instead)\b"#) == nil
    else { return nil }
    let matches = controls.indices.filter { index in
      let item = controls[index]
      return item.visible == true && item.enabled && item.name == name
        && (contextual == nil || Intent.browser(app) == nil || item.inBrowserPage)
        && ["button", "link", "menuitem", "tab"].contains(item.role)
    }
    guard matches.count == 1, let index = matches.first else { return nil }
    let step = Step(kind: .click, target: index + 1, value: "")
    return step.needsReview(in: controls, app: app, strict: false) ? nil : step
  }

  static func match(_ query: String, in controls: [Control]) throws -> Step? {
    guard let target = target(query) else { return nil }
    var indices = controls.indices.filter { i in
      let item = controls[i]
      return item.visible != false && (item.enabled || target.kind == .point)
        && (item.name == target.label
          || (target.label == "explore"
            && ["explore tab", "explore button", "explore page"].contains(item.name)))
    }
    if target.kind == .type {
      indices = indices.filter { i in
        let role = controls[i].label.lowercased().split(separator: " ").first ?? ""
        return ["textfield", "textarea", "combobox", "searchfield", "textbox", "searchbox"]
          .contains(role)
      }
    }
    let actionable = indices.filter { i in
      let role = controls[i].label.lowercased().split(separator: " ").first ?? ""
      return [
        "button", "link", "tab", "textfield", "textarea", "combobox", "searchfield", "menuitem",
        "checkbox", "radiobutton",
      ].contains(role)
    }
    if !actionable.isEmpty { indices = actionable }
    guard let index = indices.first else { return nil }
    guard indices.count == 1 else {
      throw Problem("More than one control matches “\(target.label)”. Which one?")
    }
    return Step(kind: target.kind, target: index + 1, value: entry(query)?.text ?? "")
  }
}

extension Session {
  func run(_ query: String, profile: Profile) async throws -> String {
    let connected = web.connected && (targetsConnectedBrowser || Intent.referencesConnectedWindow(query))
    let pinned = connected ? try await web.pinRun() : nil
    connectedRunID = pinned
    defer {
      if connectedRunID == pinned { connectedRunID = nil }
      if let pinned { Task { await web.unpinRun(pinned) } }
    }
    defer { if !Task.isCancelled { preview.cancel() } }
    if let request = CardRequest(query) { return try await showCards(request, profile: profile) }
    if let result = try await followGuide(query) { return result }
    cards.clear()
    if let plan = PostTask.parse(query) {
      refreshPermissions()
      return try await postTask(plan)
    }
    if let chain = Intent.searchChain(
      query, active: destinationApp?.localizedName)
    {
      refreshPermissions()
      let result = try await searchApp(chain.app, terms: chain.words)
      if result == "Cancelled." { return result }
      try await Task.sleep(for: .milliseconds(180))
      guard let front = destinationApp, front.localizedName == chain.app
      else {
        throw Problem(result + " The app changed before the next action.")
      }
      return try await runOne(
        chain.next, profile: profile, afterSearch: (front.processIdentifier, result))
    }
    let chainQuery = connected ? Intent.withoutConnectedWindowSuffix(query) : query
    let parts = QuickCommand.parts(chainQuery)
    if parts.count == 1 || strictReview { return try await runOne(query, profile: profile) }
    inspection.expect(parts)
    var result = ""
    for (index, part) in parts.enumerated() {
      try checkForDirectionChange()
      status = "Step \(index + 1) of \(parts.count)"
      if index == 0, let name = Intent.appCommand(
        part, active: destinationApp?.localizedName)
      {
        inspection.interpret("Start in " + name + " and continue with the remaining steps")
        let action = inspection.start("Open " + name)
        status = "Opening " + name
        let pid = try await Desktop.launch(name)
        try followLaunchedApp(pid)
        inspection.mark(action, .verified)
        if let browser = Intent.browser(name) { preferredBrowser = browser }
        if AXIsProcessTrusted() {
          let root = AXUIElementCreateApplication(pid)
          for _ in 0..<40 {
            if let _: AXUIElement = Native.attr(root, kAXFocusedWindowAttribute) { break }
            try await Task.sleep(for: .milliseconds(25))
          }
        }
      } else {
        result = try await runOne(part, profile: profile, partOfChain: true)
        if result == "Cancelled." { return result }
      }
      if index + 1 < parts.count {
        if !connected, let pid = destinationApp?.processIdentifier,
          case .type = LocalRequest.parse(parts[index + 1]), permissions.ready
        {
          let root = AXUIElementCreateApplication(pid)
          var ready = false
          for delay in [12, 16, 24, 32, 45, 60, 80, 100, 120, 140, 160] {
            try await Task.sleep(for: .milliseconds(delay))
            try await waitForDestination(destination, foreground: true)
            try Native.verify(pid)
            if let field: AXUIElement = Native.attr(root, kAXFocusedUIElementAttribute),
              Native.isEditable(field)
            {
              ready = true
              break
            }
          }
          guard ready else {
            throw Problem("The text field didn’t become ready. I stopped before typing.")
          }
        } else {
          try await Task.sleep(for: .milliseconds(45))
        }
      }
    }
    return result
  }

  func quickInput(_ query: String) async throws -> String? {
    guard let app = destinationApp, permissions.ready else { return nil }
    let target = destination
    let pid = app.processIdentifier
    let root = AXUIElementCreateApplication(pid)
    func window() -> AXUIElement? { Native.attr(root, kAXFocusedWindowAttribute) }
    if let direction = QuickCommand.scroll(query), let active = target?.window ?? window()
    {
      inspection.interpret("Scroll the current window in " + (app.localizedName ?? "this app"))
      let action = inspection.start("Scroll " + direction)
      status = "Scrolling " + direction
      try await waitForDestination(target, foreground: true)
      guard let center = Native.center(active) else { throw Problem("The scroll window has no visible position.") }
      marker(center, status)
      defer { marker(nil, "done") }
      await arrive()
      try await waitForDestination(target, foreground: true)
      guard window() == active else { throw Problem("The window changed before scrolling.") }
      let amount = QuickCommand.reel(query) == nil ? 420 : 790
      try await Native.scroll(direction, pixels: amount, at: center, pid: pid) {
        try await self.waitForDestination(target, foreground: true)
        guard let position = Native.center(active) else { throw Problem("The scroll window closed.") }
        return position
      }
      inspection.mark(action, .sent)
      return "Scrolled " + direction + "."
    }
    guard let key = QuickCommand.keys[query], key != "cmd+t" else { return nil }
    let old = window()
    if key == "cmd+n" && app.bundleIdentifier != "com.apple.TextEdit" { return nil }
    try await waitForDestination(target, foreground: true)
    try Native.press(key, pid: pid)
    if key == "cmd+n" {
      for _ in 0..<50 {
        try await Task.sleep(for: .milliseconds(25))
        if let current = window(), current != old,
          let field: AXUIElement = Native.attr(root, kAXFocusedUIElementAttribute),
          Native.isEditable(field)
        {
          target?.followOpenedWindow(current)
          return "Created a document."
        }
      }
      throw Problem("I couldn’t verify a new editable document in TextEdit.")
    }
    return key == "cmd+a" ? "Selected all." : "Pressed " + key + "."
  }
}
