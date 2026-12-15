import AppKit

extension Control {
  var guideField: Bool {
    ["textfield", "textarea", "textbox", "combobox", "searchbox", "searchfield"].contains(role)
  }
}

/// Read-only visual orientation. No planner, provider, or generated input events.
enum ScreenGuide {
  static func targets(_ items: [Control]) -> [CardContent] {
    var candidates = [(Int, Int, Control, String)]()
    for (index, item) in items.enumerated() {
      guard item.visible != false, item.enabled, let point = item.point,
        point.x.isFinite, point.y.isFinite,
        item.interactive || ["heading", "visibletext", "statictext"].contains(item.role)
      else { continue }
      let field = item.guideField
      let title =
        item.label.split(separator: " ", maxSplits: 1).dropFirst().first
        .map { $0.split(whereSeparator: \.isWhitespace).joined(separator: " ") } ?? ""
      guard field || (!title.isEmpty && title.count <= 78),
        !["close", "minimize", "zoom", "full screen", "close window", "close tab"]
          .contains(item.name)
      else { continue }
      var score = item.interactive ? 40 : (item.role == "heading" ? 32 : 10)
      if item.primarySection { score += 24 }
      if item.focused { score += 35 }
      if item.selected { score += 8 }
      if field { score += 24 }
      if item.searchField { score += 10 }
      let caption: String
      if field {
        // A text field's accessible name can be its current value.
        caption = item.searchField || item.role.hasPrefix("search") ? "Search here" : "Type here"
      } else {
        let prefix = item.role == "link" ? "Open " : ""
        caption = prefix + String(title.prefix(34)) + (title.count > 34 ? "…" : "")
      }
      candidates.append((score, index, item, caption))
    }
    candidates.sort { $0.0 == $1.0 ? $0.1 < $1.1 : $0.0 > $1.0 }
    var chosen = [CardContent]()
    for (_, _, item, text) in candidates {
      guard let p = item.point,
        !chosen.contains(where: { note in
          if note.text == text { return true }
          guard let q = note.anchor?.point else { return false }
          return hypot(p.x - q.x, p.y - q.y) < 60
        })
      else { continue }
      chosen.append(CardContent(anchor: item, text: text))
      if chosen.count == 4 { break }
    }
    return chosen
  }

  struct Placement {
    let label: CGRect
    let start: CGPoint
    let tip: CGPoint
    var region: CGRect {
      label.union(CGRect(origin: tip, size: CGSize(width: 1, height: 1)))
        .insetBy(dx: -10, dy: -10).integral
    }
  }

  static func place(_ size: CGSize, target: CGRect, area: CGRect, avoiding: [CGRect]) -> Placement?
  {
    let x = target.midX
    let y = target.midY
    guard area.contains(CGPoint(x: x, y: y)) else { return nil }
    let w = size.width
    let h = size.height
    for gap: CGFloat in [54, 94, 144] {
      let positions = [
        (target.maxX + gap, y - h / 2), (target.minX - gap - w, y - h / 2),
        (x - w / 2, target.minY - gap - h), (x - w / 2, target.maxY + gap),
      ]
      for (left, bottom) in positions {
        let label = CGRect(
          x: min(max(left, area.minX), area.maxX - w),
          y: min(max(bottom, area.minY), area.maxY - h), width: w, height: h)
        guard area.contains(label), !label.intersects(target.insetBy(dx: -26, dy: -26)),
          !avoiding.contains(where: { $0.intersects(label.insetBy(dx: -5, dy: -5)) })
        else { continue }
        let start = CGPoint(
          x: min(max(x, label.minX), label.maxX),
          y: min(max(y, label.minY), label.maxY))
        let tip = CGPoint(
          x: min(max(start.x, target.minX), target.maxX),
          y: min(max(start.y, target.minY), target.maxY))
        return Placement(label: label, start: start, tip: tip)
      }
    }
    return nil
  }
}

/// Coordinates are AppKit screen points, including negative origins on external displays.
final class GuideMark: NSView {
  private let placement: ScreenGuide.Placement
  private let title: NSAttributedString

  init?(_ text: String, number: Int, target: CGRect, area: CGRect, avoiding: [CGRect]) {
    let string = NSAttributedString(
      string: "\(number)   " + text,
      attributes: [
        .font: NSFont.systemFont(ofSize: 13, weight: .semibold), .foregroundColor: NSColor.white,
      ])
    let bounds = string.boundingRect(
      with: NSSize(width: min(244, max(60, area.width - 30)), height: .greatestFiniteMagnitude),
      options: [.usesLineFragmentOrigin, .usesFontLeading])
    let size = CGSize(width: ceil(bounds.width) + 26, height: max(32, ceil(bounds.height) + 16))
    guard let mark = ScreenGuide.place(size, target: target, area: area, avoiding: avoiding)
    else { return nil }
    title = string
    placement = mark
    super.init(frame: CGRect(origin: .zero, size: mark.region.size))
  }
  required init?(coder: NSCoder) { nil }
  var region: CGRect { placement.region }
  var labelRect: CGRect { placement.label }
  override func draw(_ dirtyRect: NSRect) {
    super.draw(dirtyRect)
    let offset = NSAffineTransform()
    offset.translateX(by: -region.minX, yBy: -region.minY)
    offset.concat()
    let start = placement.start
    let tip = placement.tip
    let angle = atan2(tip.y - start.y, tip.x - start.x)
    let arrow = NSBezierPath()
    arrow.move(to: start)
    arrow.line(to: tip)
    for delta in [-0.53, 0.53] {
      arrow.move(to: tip)
      arrow.line(to: NSPoint(x: tip.x - 9 * cos(angle + delta), y: tip.y - 9 * sin(angle + delta)))
    }
    arrow.lineCapStyle = .round
    arrow.lineWidth = 4
    NSColor.black.withAlphaComponent(0.7).setStroke()
    arrow.stroke()
    arrow.lineWidth = 2
    NSColor.cyan.setStroke()
    arrow.stroke()
    let r = placement.label
    let pill = NSBezierPath(roundedRect: r, xRadius: 12, yRadius: 12)
    NSColor(white: 0.065, alpha: 0.96).setFill()
    pill.fill()
    NSColor.cyan.withAlphaComponent(0.8).setStroke()
    pill.stroke()
    title.draw(
      with: r.insetBy(dx: 12, dy: 7), options: [.usesLineFragmentOrigin, .usesFontLeading])
  }
}

extension Session {
  // Retain the actual AX handle only while its label is on screen. Never send
  // a number back to the model as if it were an ID from a fresh observation.
  func followGuide(_ request: String) async throws -> String? {
    guard
      let parts = Intent.group(
        Intent.clean(request),
        #"^(?:click|tap|press|choose|select) (?:on )?(?:the )?(?:(?:label|arrow|item|number) )?#?(one|two|three|four|five|[1-5]|it|that)$"#
      )
    else { return nil }
    let spoken = parts[0].lowercased()
    let number: Int
    if spoken == "it" || spoken == "that" {
      if cards.numbered.isEmpty { return nil }
      guard cards.numbered.count == 1 else { throw Problem("Which numbered item?") }
      number = 1
    } else {
      guard
        let index = Int(spoken) ?? ["one": 1, "two": 2, "three": 3, "four": 4, "five": 5][spoken]
      else { return nil }
      number = index
    }
    if cards.numbered.isEmpty {
      if request.range(of: #"(?i)(label|arrow|number|#)"#, options: .regularExpression) == nil {
        return nil
      }
      throw Problem("There’s no guide on screen. Ask me to annotate this screen first.")
    }
    guard let target = cards.numbered[safe: number - 1], let window = cards.guideWindow,
      let front = NSWorkspace.shared.frontmostApplication, let node = target.native,
      let point = target.point, target.interactive, target.enabled, !target.isReaction
    else {
      throw Problem("That number has no clickable control. Try naming the button.")
    }
    let pid = front.processIdentifier
    let name = front.localizedName ?? "this app"
    let step = Step(kind: .click, target: 1, value: "")
    cards.clear()
    func verifyTarget() throws {
      try Native.verify(pid, point: point)
      guard Native.window(pid) == window, Native.unchanged(target) else {
        throw Problem("The numbered control moved or changed. Ask for a fresh guide.")
      }
    }
    try verifyTarget()
    if strictReview {
      status = "Review"
      review = "Click " + target.label + " in " + name
      let allowed = await withCheckedContinuation { authorization = $0 }
      try Task.checkCancellation()
      guard allowed else { return "Cancelled." }
      try await Native.returnFromReview(to: front, window: window)
    }
    status = "Selecting item " + String(number)
    marker(point, status)
    defer { marker(nil, "done") }
    await arrive()
    try Task.checkCancellation()
    try verifyTarget()
    try Native.act(step, element: node, pid: pid)
    return "Clicked " + target.label + "."
  }
}
