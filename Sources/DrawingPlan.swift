import AppKit

extension InkRequest {
  // Parse complete marks before splitting. Names and captions can contain "and".
  static func local(_ raw: String) -> InkRequest? {
    let text = Intent.clean(raw)
    let colors = "(" + ScreenInk.palette.keys.sorted().joined(separator: "|") + ")"
    let whereAt = #"((?:top|bottom)(?:[ -](?:left|right))?|left|right|center|centre|middle)"#
    let screen = #"(?: (?:of |on )?(?:this |the |my )?(?:screen|window|display|desktop))?"#
    if let names = Intent.group(
      text,
      #"^(?:draw (?:a |an )?)?(?:circles? around|circle|highlight|boxes around|arrows to) (.+?)(?: and |, )(.+)$"#
    ),
      !names[1].lowercased().hasPrefix("then ")
    {
      let lower = text.lowercased()
      let tool: ScreenInk.Tool =
        lower.contains("arrow")
        ? .arrow : lower.contains("box") ? .box : lower.contains("highlight") ? .highlight : .circle
      return .batch(names.map { .anchored(tool, Intent.strip($0, #"^the "#), "cyan") })
    }
    if let targets = Intent.group(
      text,
      #"^(?:draw|make|show|sketch) (?:me )?(?:a )?(?:flow ?chart|flow|diagram|pipeline)(?: of| from| for| showing|:)? (.+)$"#
    ) {
      let labels = targets[0].replacingOccurrences(
        of: #"(?i)\s+(?:to|then|followed by|arrow)\s+|\s*(?:→|->)\s*"#, with: "\n",
        options: .regularExpression
      ).components(separatedBy: "\n")
      if (2...5).contains(labels.count), labels.allSatisfy({ !$0.isEmpty && $0.count <= 38 }) {
        let pitch = 700 / CGFloat(labels.count - 1)
        var marks = [InkRequest]()
        for (index, label) in labels.enumerated() {
          let y = 150 + CGFloat(index) * pitch
          if index > 0 {
            marks.append(
              .literal(
                ScreenInk(
                  tool: .arrow,
                  points: [CGPoint(x: 500, y: y - pitch + 48), CGPoint(x: 500, y: y - 48)])))
          }
          marks.append(
            .literal(
              ScreenInk(tool: .text, color: "white", points: [CGPoint(x: 500, y: y)], text: label)))
        }
        return .batch(marks)
      }
    }
    if let parts = Intent.group(
      text,
      #"^(?:draw |put |show |make )?(?:a |an )?(?:"# + colors + #" )?(?:arrow|line) from (?:the )?"#
        + whereAt + #" to (?:the )?"# + whereAt + screen + "$"),
      let start = ScreenInk.position(parts[1]), let end = ScreenInk.position(parts[2]), start != end
    {
      return .literal(
        ScreenInk(
          tool: text.lowercased().contains("line from") ? .line : .arrow,
          color: parts[0].isEmpty ? "cyan" : parts[0].lowercased(), points: [start, end]))
    }
    if let parts = Intent.group(
      text,
      #"^(?:draw|show|put|make|sketch) (?:me )?(?:a |an )?(?:"# + colors
        + #" )?(circle|box|square|rectangle|triangle|arrow)(?: (?:at|in|on|to) (?:the )?"# + whereAt
        + #"(?: corner)?)?"# + screen + #"(?: in "# + colors + #")?$"#),
      let p = ScreenInk.position(parts[2].isEmpty ? "center" : parts[2])
    {
      let color = [parts[0], parts[3]].first { !$0.isEmpty }?.lowercased() ?? "cyan"
      let a = CGPoint(x: p.x - 95, y: p.y - 95)
      let b = CGPoint(x: p.x + 95, y: p.y + 95)
      switch parts[1].lowercased() {
      case "triangle":
        let peak = CGPoint(x: p.x, y: a.y)
        return .literal(
          ScreenInk(tool: .stroke, color: color, points: [peak, b, CGPoint(x: a.x, y: b.y), peak]))
      case "arrow": return .literal(ScreenInk(tool: .arrow, color: color, points: [a, b]))
      case "circle": return .literal(ScreenInk(tool: .circle, color: color, points: [a, b]))
      default: return .literal(ScreenInk(tool: .box, color: color, points: [a, b]))
      }
    }
    if let clock = Intent.group(
      text,
      #"^(?:draw|show|sketch) (?:me )?(?:an? )?(?:analog )?clock (?:showing|at|with) (one|two|three|four|five|six|seven|eight|nine|ten|eleven|twelve|\d{1,2})(?::(\d{2}))?(?: o['’]?clock)?(?: in the (?:middle|center))?(?: (?:of|on) (?:my |the )?screen)?$"#
    ) {
      let hours = [
        "twelve", "one", "two", "three", "four", "five", "six", "seven", "eight", "nine", "ten",
        "eleven",
      ]
      if let hour = Int(clock[0]) ?? hours.firstIndex(of: clock[0].lowercased()), hour < 24,
        let minute = Int(clock[1].isEmpty ? "0" : clock[1]), minute < 60
      {
        func point(_ turn: Double, _ radius: Double) -> CGPoint {
          CGPoint(x: 500 + sin(turn * 2 * .pi) * radius, y: 500 - cos(turn * 2 * .pi) * radius)
        }
        var marks: [InkRequest] = [
          .literal(
            ScreenInk(
              tool: .circle, points: [CGPoint(x: 185, y: 185), CGPoint(x: 815, y: 815)],
              squareCanvas: true))
        ]
        for number in 1...12 {
          marks.append(
            .literal(
              ScreenInk(
                tool: .text, color: "white", points: [point(Double(number) / 12, 258)],
                text: String(number), squareCanvas: true)))
        }
        let center = CGPoint(x: 500, y: 500)
        marks.append(
          .literal(
            ScreenInk(
              tool: .line, color: "orange",
              points: [center, point((Double(hour) + Double(minute) / 60) / 12, 136)],
              squareCanvas: true)))
        marks.append(
          .literal(
            ScreenInk(
              tool: .line, points: [center, point(Double(minute) / 60, 208)], squareCanvas: true)))
        return .batch(marks)
      }
    }
    if let parts = Intent.group(
      text,
      #"^(?:write|display|draw text|put) (?:the text )?(.+?) (?:anywhere )?(?:on|over|across) (?:this |my |the )?(?:screen|desktop|display)(?: (?:saying|that says) (.+))?$"#
    ) {
      let words = parts[1].isEmpty ? parts[0] : parts[1]
      return .literal(
        ScreenInk(
          tool: .text, color: "white", points: [CGPoint(x: 500, y: 500)],
          text: String(words.prefix(160))))
    }
    if let parts = Intent.group(
      text,
      #"^(?:write|draw text|put|show) (?:something |text )?(?:on|over) (?:my |the |this )?(?:screen|desktop|display)(?: saying| that says|:)? (.+)$"#
    ) {
      return .literal(
        ScreenInk(
          tool: .text, color: "white", points: [CGPoint(x: 500, y: 500)],
          text: String(parts[0].prefix(160))))
    }
    return nil
  }

  var directNotes: [CardContent]? {
    switch self {
    case .literal(let mark): return [CardContent(anchor: nil, text: mark.text, ink: mark)]
    case .batch(let commands):
      let parts = commands.compactMap(\.directNotes)
      return parts.count == commands.count ? parts.flatMap { $0 } : nil
    default: return nil
    }
  }

  // Read-only targeting. Prefer a unique actionable AX element, then a
  // matching visible label or OCR box. Never send events from a drawing.
  func resolve(_ controls: [Control]) -> [CardContent]? {
    if let notes = directNotes { return notes }
    switch self {
    case .batch(let commands):
      let parts = commands.compactMap { $0.resolve(controls) }
      return parts.count == commands.count ? parts.flatMap { $0 } : nil
    case .anchored(let tool, let target, let color):
      let name = Intent.strip(
        target.lowercased(), #"^(?:the |a )| (?:button|icon|box|field|tab|link)$"#)
      let items = controls.filter { $0.point != nil && $0.visible != false }
      if let step = RowRequest("show me " + target)?.resolve(items),
        let item = try? step.control(in: items)
      {
        return [CardContent(anchor: item, text: "", ink: ScreenInk(tool: tool, color: color))]
      }
      var best = 0
      var matches = [Control]()
      for item in items {
        let exact = item.name == name || item.name == target.lowercased()
        let search = name == "search" && (item.searchField || item.role.hasPrefix("search"))
        let prefix = item.name.hasPrefix(name + " ") && item.name.count < 90
        guard exact || search || prefix else { continue }
        let score =
          (exact ? 100 : search ? 90 : 45) + (item.interactive ? 14 : 0) + (item.focused ? 5 : 0)
        if score > best {
          matches = []
          best = score
        }
        if score == best { matches.append(item) }
      }
      guard let item = matches.first, matches.count == 1 else { return nil }
      return [CardContent(anchor: item, text: "", ink: ScreenInk(tool: tool, color: color))]
    default: return nil
    }
  }
}
