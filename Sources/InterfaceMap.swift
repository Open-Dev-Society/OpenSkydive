import AppKit

/// IDs are local to one observation. The native handle and title guard against row reuse.
struct InterfaceRow {
  let id: String
  let title: String
  var element: AXUIElement?
  var originalName: String = ""
}

enum InterfaceMap {
  static func section(role: String, name: String, parent: String, subrole: String = "") -> String {
    if subrole == "AXLandmarkMain" { return "Main" }
    if subrole == "AXLandmarkNavigation" { return "Navigation" }
    let key = role.lowercased()
    guard
      [
        "table", "list", "grid", "outline", "toolbar", "axlist", "axtable", "axgrid", "axoutline",
        "axtoolbar",
      ].contains(key)
    else { return parent }
    let title = name.isEmpty ? role : String(name.prefix(70))
    return parent.isEmpty ? title : String((parent + " / " + title).suffix(100))
  }
  static func isRow(_ role: String) -> Bool {
    ["row", "listitem", "outlineitem", "axrow", "axlistitem", "axoutlinerow"].contains(
      role.lowercased())
  }

  static func group(
    _ items: inout [Control], from start: Int, title: String, element: AXUIElement? = nil
  ) {
    guard start < items.count else { return }
    var parts = title.isEmpty ? [] : [title]
    for child in items[start...]
    where child.row == nil && ["link", "statictext", "heading", "cell"].contains(child.role) {
      let text = String(child.label.drop(while: { $0 != " " }).dropFirst())
      if text.contains(where: { $0.isLetter || $0.isNumber }) && !parts.contains(text) {
        parts.append(text)
      }
      if parts.count >= 4 { break }
    }
    let row = InterfaceRow(
      id: String(start + 1), title: String(parts.joined(separator: " · ").prefix(120)),
      element: element, originalName: title)
    for i in start..<items.count where items[i].row == nil { items[i].row = row }
  }

  // Rank before truncation. Keep the original action IDs and visual reading order in the prompt.
  static func describe(_ items: [Control], query: String, budget: Int) -> String {
    let terms = Set(
      query.lowercased().split { !$0.isLetter && !$0.isNumber }.filter {
        $0.count > 2 && !["the", "and", "for", "this", "that"].contains($0)
      })
    var lines = [(Int, Int, String)]()
    for (i, c) in items.enumerated() {
      var score = c.visible == false ? -100 : (c.visible == true ? 5 : 0)
      if c.focused || ["window", "webarea"].contains(c.role) { score += 30 }
      if c.primarySection { score += 10 }
      if c.row != nil { score += 2 }
      if c.interactive && c.enabled { score += 4 }
      if !terms.isDisjoint(
        with: (c.name + " " + c.section.lowercased() + " " + (c.row?.title.lowercased() ?? ""))
          .split { !$0.isLetter && !$0.isNumber })
      {
        score += 20
      }
      var line = "\(i+1) " + c.label
      if !c.section.isEmpty { line += " | " + c.section }
      if let row = c.row { line += " | row \(row.id) " + row.title }
      if let p = c.point, p.x.isFinite, p.y.isFinite {
        line += " @\(p.x.rounded()),\(p.y.rounded())"
      }
      if c.focused { line += " focused" }
      if c.selected { line += " selected" }
      if !c.enabled { line += " disabled" }
      if c.visible == false { line += " offscreen" }
      lines.append((score, i, line.split(whereSeparator: \.isNewline).joined(separator: " ")))
    }
    var remaining = budget
    var chosen = [(Int, String)]()
    for (_, i, line) in lines.sorted(by: { $0.0 > $1.0 }) where line.count + 1 <= remaining {
      chosen.append((i, line))
      remaining -= line.count + 1
    }
    return chosen.sorted { $0.0 < $1.0 }.map { $0.1 }.joined(separator: "\n")
  }
}

extension Control {
  var primarySection: Bool {
    let s = section.lowercased()
    return s.hasPrefix("main") || s.contains("results")
  }
  var interactive: Bool {
    [
      "button", "checkbox", "radiobutton", "link", "menuitem", "option", "switch", "tab",
      "textfield", "textarea", "combobox", "searchbox", "textbox", "searchfield",
    ].contains(role)
  }

  // A new AX handle may describe the same control after a view redraws.
  // Resolve it only from a fresh observation of the original window.
  func replacement(in controls: [Control]) -> Control? {
    guard native != nil, !name.isEmpty else { return nil }
    let matches = controls.filter { candidate in
      candidate.native != nil && candidate.enabled && candidate.visible != false
        && candidate.role == role && candidate.name == name && candidate.section == section
        && candidate.row?.title == row?.title && candidate.row?.originalName == row?.originalName
        && candidate.inBrowserPage == inBrowserPage && candidate.pageURL == pageURL
        && candidate.post == post
    }
    return matches.count == 1 ? matches.first : nil
  }
}

/// Resolve a relation to an actual row first, then find its child. Never count Play buttons
/// across the whole window, or skip a requested row just because its action is disabled.
struct RowRequest {
  let offset: Int
  let namedRow: String?
  let wantsMedia: Bool
  let action: String
  let point: Bool

  init?(_ text: String) {
    let q = Intent.clean(text).lowercased()
    let ordinal = #"(first|second|third|fourth|fifth|1st|2nd|3rd|4th|5th)"#
    let object = #"(?:row|result|song|track|item|file|episode|video|entry)"#
    let prefix = #"^(click|tap|press|show me|point to|where is) (?:the )?"#
    wantsMedia = Intent.group(q, #"\b(?:song|track|episode|video)$"#) != nil
    if let named = Intent.group(
      q, prefix + #"([\p{L}\d ]{1,32}?)(?: button)? (?:beside|next to) (.{1,100})$"#),
      !q.contains(" and "), !q.contains(" then "),
      Intent.group(named[2], "^(?:the )?" + ordinal + " " + object + "$") == nil
    {
      namedRow = named[2].trimmingCharacters(in: CharacterSet(charactersIn: "\"“”"))
      action = named[1]
      offset = 0
      point = ["show me", "point to", "where is"].contains(named[0])
      return
    }
    namedRow = nil
    let fields: [String]
    if let f = Intent.group(
      q,
      prefix + #"([\p{L}\d ]{1,32}?)(?: button)? (?:on|in|for|beside|next to) (?:the )?"# + ordinal
        + " " + object + "$")
    {
      fields = f
    } else if let f = Intent.group(
      q,
      #"^(play|pause|preview|open|show me|point to|click|select) (?:the )?"# + ordinal + " "
        + object + "$")
    {
      fields = [f[0], ["play", "pause", "preview"].contains(f[0]) ? f[0] : "", f[1]]
    } else {
      return nil
    }
    let ordinals = [
      "first", "second", "third", "fourth", "fifth", "1st", "2nd", "3rd", "4th", "5th",
    ]
    guard let n = ordinals.firstIndex(of: fields[2]) else { return nil }
    offset = n % 5
    action = fields[1]
    point = ["show me", "point to", "where is"].contains(fields[0])
  }

  func resolve(_ items: [Control]) -> Step? {
    var groups = [String: [Int]]()
    var order = [String]()
    for (i, c) in items.enumerated() where c.visible != false {
      guard let row = c.row else { continue }
      if groups[row.id] == nil { order.append(row.id) }
      groups[row.id, default: []].append(i)
    }
    func sectionScore(_ c: Control) -> Int {
      if c.section.lowercased().contains("results") { return 2 }
      return c.primarySection ? 1 : 0
    }
    let rows = order.compactMap { groups[$0] }.filter { indices in
      let c = items[indices[0]]
      if let namedRow {
        return c.row?.title.lowercased().components(separatedBy: " · ").first == namedRow
      }
      if wantsMedia
        && (c.section.lowercased().contains("library")
          || c.section.lowercased().contains("navigation"))
        && !c.primarySection
      {
        return false
      }
      return true
    }
    guard let best = rows.compactMap({ $0.first.map { sectionScore(items[$0]) } }).max() else {
      return nil
    }
    let candidates = rows.filter { sectionScore(items[$0[0]]) == best }
    if namedRow != nil && candidates.count != 1 { return nil }
    guard Set(candidates.map { items[$0[0]].section }).count == 1,
      let row = candidates[safe: offset]
    else { return nil }
    var targets = row.filter { i in
      let c = items[i]
      if action.isEmpty { return ["link", "row", "listitem", "option"].contains(c.role) }
      guard ["button", "link", "checkbox", "menuitem"].contains(c.role) else { return false }
      if c.name == action { return true }
      guard ["play", "pause", "preview"].contains(action),
        let title = c.row?.title.lowercased().components(separatedBy: " · ").first, !title.isEmpty
      else { return false }
      return c.name.hasPrefix(action + " " + title)
    }
    if action.isEmpty, targets.contains(where: { items[$0].role == "link" }) {
      targets = targets.filter { items[$0].role == "link" }
    }
    guard targets.count == 1, let i = targets.first, items[i].enabled, items[i].visible == true
    else { return nil }
    return Step(kind: point ? .point : .click, target: i + 1, value: "")
  }
}

extension Native {
  static func window(_ pid: pid_t) -> AXUIElement? {
    let app = AXUIElementCreateApplication(pid)
    return attr(app, kAXFocusedWindowAttribute) ?? attr(app, kAXMainWindowAttribute)
  }
  static func currentName(_ element: AXUIElement) -> String {
    for key in [
      kAXTitleAttribute, kAXDescriptionAttribute, kAXPlaceholderValueAttribute, kAXValueAttribute,
    ] {
      if let value: String = attr(element, key), !value.isEmpty { return value }
    }
    return ""
  }
  static func unchanged(_ control: Control) -> Bool {
    revalidate(control) != nil
  }

  // Use the same hit test as click delivery, including the label's own row.
  static func revalidate(_ control: Control, allowingMovementIn window: AXUIElement? = nil)
    -> Control?
  {
    guard let node = control.native else { return control }
    guard let role: String = attr(node, kAXRoleAttribute),
      String(role.dropFirst(2)).lowercased() == control.role,
      (attr(node, kAXEnabledAttribute) as Bool?) != false
    else { return nil }
    if (control.interactive || control.role == "statictext") && !isEditable(node),
      String(currentName(node).prefix(200)).lowercased().trimmingCharacters(
        in: .whitespacesAndNewlines) != control.name
    {
      return nil
    }
    if let row = control.row, let parent = row.element {
      guard currentName(parent) == row.originalName else { return nil }
    }
    guard let point = control.point else { return control }
    guard let now = center(node) else { return nil }
    if hypot(now.x - point.x, now.y - point.y) < 4 { return control }
    guard let window, control.visible != false,
      let visiblePoint = verifiedClickPoint(for: node, in: window)
    else { return nil }
    var refreshed = control
    refreshed.point = visiblePoint
    refreshed.bounds = frame(node)
    return refreshed
  }

  static func hits(_ element: AXUIElement, at point: CGPoint, accepting surfaces: [AXUIElement] = []) -> Bool {
    var hit: AXUIElement?
    guard
      AXUIElementCopyElementAtPosition(
        AXUIElementCreateSystemWide(), Float(point.x), Float(point.y), &hit) == .success
    else { return false }
    if let hit, surfaces.contains(hit) { return true }
    for _ in 0..<8 {
      guard let node = hit else { break }
      if node == element { return true }
      hit = attr(node, kAXParentAttribute)
    }
    return false
  }

  static func hitWindow(at point: CGPoint, window: AXUIElement) -> Bool {
    guard let area = frame(window), area.contains(point) else { return false }
    var hit: AXUIElement?
    guard AXUIElementCopyElementAtPosition(AXUIElementCreateSystemWide(), Float(point.x),
      Float(point.y), &hit) == .success, let hit else { return false }
    if let owner: AXUIElement = attr(hit, kAXWindowAttribute) { return owner == window }
    var node = hit
    for _ in 0..<24 {
      if node == window { return true }
      if (attr(node, kAXRoleAttribute) as String?) == "AXWindow" { return false }
      guard let parent: AXUIElement = attr(node, kAXParentAttribute) else { break }
      node = parent
    }
    return false
  }
}

// Overlap observation with local transcription or the end-of-speech timer.
// No screenshots, background polling or observation shared across commands.
@MainActor final class SpeechObservation {
  private var task: Task<[Control]?, Never>?
  private var window: AXUIElement?
  private var started = Date.distantPast
  private var owner: pid_t?
  func cancel() {
    task?.cancel()
    task = nil
    owner = nil
    window = nil
  }
  func prepare(_ pid: pid_t) {
    // Partial speech often arrives faster than one scan. Coalesce the bursts
    // instead of cancelling every scan just before it starts.
    if task != nil && owner == pid && Date().timeIntervalSince(started) < 0.55 { return }
    cancel()
    owner = pid
    started = Date()
    task = Task {
      try? await Task.sleep(for: .milliseconds(75))
      guard !Task.isCancelled, NSWorkspace.shared.frontmostApplication?.processIdentifier == pid,
        let current = Native.window(pid)
      else { return nil }
      window = current
      started = Date()
      return try? await Native.tree(pid)
    }
  }
  func take(_ target: AXUIElement?) async -> [Control]? {
    guard let target, window == target, Date().timeIntervalSince(started) < 0.65, let task else {
      cancel()
      return nil
    }
    self.task = nil
    window = nil
    let ownerPID = owner
    let result = await withTaskCancellationHandler {
      await task.value
    } onCancel: {
      task.cancel()
    }
    guard let ownerPID, !Task.isCancelled,
      NSWorkspace.shared.frontmostApplication?.processIdentifier == ownerPID,
      Native.window(ownerPID) == target
    else { return nil }
    return result
  }
}
