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
    return ["my", "the", "your", "a", "an", "and", "then", "into", "to", "using", "with", "for"]
      .contains(last)
  }
  static func join(_ prefix: String, _ fragment: String) -> String {
    if prefix.isEmpty || fragment.lowercased().hasPrefix(prefix.lowercased() + " ") {
      return fragment
    }
    if Intent.group(
      fragment, #"^(open|switch|launch|click|type|search|stop|cancel|show|allow|approve)\b"#) != nil
    {
      return fragment
    }
    return prefix + " " + fragment
  }
  static func pause(after text: String) -> Double {
    let words = Intent.clean(text).lowercased().split(separator: " ")
    if let last = words.last,
      ["and", "then", "in", "into", "for", "to", "the", "type", "click", "open", "search"].contains(
        last)
    {
      return 1.15
    }
    if words.contains("type") || words.contains("dictate") { return 0.82 }
    if Step.quick(text) != nil { return 0.38 }
    return words.count <= 5 ? 0.52 : 0.72
  }

  static func parts(_ text: String) -> [String] {
    // Only split on an explicit action boundary. Quoted dictation stays literal.
    let pattern =
      #"(?i),?\s+(?:and then|then|and)\s+(?=(?:click|tap|type|insert text|scroll|select all|(?:open |create |make )?(?:a )?new (?:tab|document))\b)"#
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
    "select all": "cmd+a", "new tab": "cmd+t", "open a new tab": "cmd+t",
    "open new tab": "cmd+t", "new document": "cmd+n", "open a new document": "cmd+n",
    "create a new document": "cmd+n", "make a new document": "cmd+n",
  ]
  static func scroll(_ query: String) -> String? {
    Intent.group(query, #"^scroll (?:the page )?(down|up|left|right)$"#)?.first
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
        #"^(click|tap|point to|show me|where is) (?:on )?(?:the )?(.+?)(?: button)?$"#)
    else { return nil }
    let label = parts[1].lowercased()
    guard !label.contains(" then "), !label.contains(" and ") else { return nil }
    return (["click", "tap"].contains(parts[0].lowercased()) ? .click : .point, label)
  }

  static func match(_ query: String, in controls: [Control]) throws -> Step? {
    guard let target = target(query) else { return nil }
    var indices = controls.indices.filter { i in
      let components = controls[i].label.lowercased().split(separator: " ", maxSplits: 1)
      return components.count == 2 && components[1] == target.label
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
    let parts = QuickCommand.parts(query)
    if parts.count == 1 || strictReview { return try await runOne(query, profile: profile) }
    var result = ""
    var expected = NSWorkspace.shared.frontmostApplication?.processIdentifier
    for (index, part) in parts.enumerated() {
      try Task.checkCancellation()
      guard expected == NSWorkspace.shared.frontmostApplication?.processIdentifier else {
        throw Problem("The foreground app changed. Stopped before the next action.")
      }
      if index == 0, let name = Step.quick(part)?.value {
        status = "Opening " + name
        expected = try await Desktop.launch(name)
        if let browser = Intent.browser(name) { preferredBrowser = browser }
        if let expected, AXIsProcessTrusted() {
          let root = AXUIElementCreateApplication(expected)
          for _ in 0..<40 {
            if let _: AXUIElement = Native.attr(root, kAXFocusedWindowAttribute) { break }
            try await Task.sleep(for: .milliseconds(25))
          }
        }
      } else {
        result = try await runOne(part, profile: profile, localOnly: true)
        if result == "Cancelled." { return result }
      }
      if index + 1 < parts.count {
        try await Task.sleep(for: .milliseconds(45))
      }
    }
    return result
  }

  func quickInput(_ query: String) async throws -> String? {
    guard let app = NSWorkspace.shared.frontmostApplication, permissions.ready else { return nil }
    let pid = app.processIdentifier
    let root = AXUIElementCreateApplication(pid)
    func window() -> AXUIElement? { Native.attr(root, kAXFocusedWindowAttribute) }
    if let direction = QuickCommand.scroll(query), let active = window(),
      let center = Native.center(active)
    {
      status = "Scrolling " + direction
      marker(center, status)
      defer { marker(nil, "done") }
      try Native.pointer(Step(kind: .scroll, target: 0, value: direction), at: center, pid: pid)
      return "Scrolled " + direction + "."
    }
    guard let key = QuickCommand.keys[query], key != "cmd+t" else { return nil }
    let old = window()
    if key == "cmd+n" && app.bundleIdentifier != "com.apple.TextEdit" { return nil }
    try Native.press(key, pid: pid)
    if key == "cmd+n" {
      for _ in 0..<50 {
        try await Task.sleep(for: .milliseconds(25))
        try Native.verify(pid)
        if let current = window(), current != old,
          let field: AXUIElement = Native.attr(root, kAXFocusedUIElementAttribute),
          Native.isEditable(field)
        {
          return "Created a document."
        }
      }
      throw Problem("I couldn’t verify a new editable document in TextEdit.")
    }
    return "Selected all."
  }
}
