import SwiftUI

enum CardRequest {
  case clear
  case note(String)
  case label(String, String)
  case explain(String)
  init?(_ query: String) {
    let text = Intent.clean(query)
    if Intent.group(
      text, #"^(?:clear|hide|dismiss|remove) (?:the |all )?(?:cards|annotations|overlays|labels)$"#)
      != nil
    {
      self = .clear
    } else if let args = Intent.group(
      query,
      #"^(?:please )?(?:write|put|show|add|place) (?:a )?(?:note|card)(?: on (?:my |the )?(?:screen|desktop))?(?: saying| that says| reading|:)\s+(.+)$"#
    ) {
      self = .note(args[0])
    } else if let args = Intent.group(
      query,
      #"^(?:please )?(?:label|annotate) (?:the )?(.+?)(?: button| field)? (?:with|saying) (.+)$"#)
    {
      self = .label(args[0], args[1])
    } else if Intent.group(
      text,
      #"^(?:(?:summari[sz]e|explain|describe|show|outline|break down) .+ (?:in|on|with|as) (?:[a-z0-9]+ )?cards?|annotate (?:this|the|my) (?:window|screen|page|interface)(?: .*)?)$"#
    ) != nil {
      self = .explain(text)
    } else {
      return nil
    }
  }
}

struct CardContent {
  let anchor: Control?
  let text: String

  static func decode(_ step: Step, items: [Control]) throws -> [Self] {
    guard step.kind == .answer else {
      throw Problem("I didn’t get a text annotation. No action taken.")
    }
    var cards = [Self]()
    for line in step.value.split(whereSeparator: \.isNewline).prefix(3) {
      let pieces = line.split(separator: "|", maxSplits: 1)
      let id = pieces.count == 2 ? Int(pieces[0].trimmingCharacters(in: .whitespaces)) : 0
      guard let id, id >= 0, id <= items.count else { continue }
      let item = id == 0 ? nil : items[id - 1]
      guard item?.visible != false, let body = pieces.last?.trimmingCharacters(in: .whitespaces),
        !body.isEmpty
      else { continue }
      cards.append(Self(anchor: item, text: String(body.prefix(320))))
    }
    guard !cards.isEmpty else { throw Problem("I couldn’t match the annotations to this window.") }
    return cards
  }
}

private struct CardView: View {
  let heading: String
  let message: String
  var body: some View {
    VStack(alignment: .leading, spacing: 6) {
      HStack(spacing: 6) {
        Image(systemName: "text.bubble.fill").foregroundStyle(.blue)
        Text(verbatim: heading).font(.system(size: 12, weight: .semibold)).lineLimit(1)
          .foregroundStyle(.secondary)
      }
      Text(verbatim: message).font(.system(size: 15, weight: .medium)).lineSpacing(2).lineLimit(9)
        .fixedSize(horizontal: false, vertical: true)
    }.padding(14).frame(width: 268, alignment: .leading)
      .background(.thickMaterial, in: RoundedRectangle(cornerRadius: 16))
      .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(.primary.opacity(0.12)))
      .shadow(color: .black.opacity(0.2), radius: 7, y: 3).padding(12)
  }
}

@MainActor final class DesktopCards {
  private var panels = [NSPanel]()
  private var timer: Task<Void, Never>?
  var displayed: Int { panels.filter(\.isVisible).count }
  func clear() {
    timer?.cancel()
    timer = nil
    panels.forEach { $0.orderOut(nil) }
    panels.removeAll()
  }

  // AX and Quartz count y downwards from the top of the primary display.
  static func flip(_ rect: CGRect, top: CGFloat) -> CGRect {
    CGRect(x: rect.minX, y: top - rect.maxY, width: rect.width, height: rect.height)
  }
  static func place(_ size: CGSize, by target: CGRect, in area: CGRect, avoiding used: [CGRect])
    -> CGRect?
  {
    let xs = [target.maxX + 2, target.minX - size.width - 2, area.maxX - size.width, area.minX]
    let ys =
      [
        target.midY - size.height / 2, target.maxY + 2, target.minY - size.height - 2,
        area.maxY - size.height, area.minY,
      ] + used.flatMap { [$0.minY - size.height, $0.maxY] }
    for x in xs {
      for y in ys {
        let rect = CGRect(
          x: min(max(x, area.minX), area.maxX - size.width),
          y: min(max(y, area.minY), area.maxY - size.height), width: size.width, height: size.height
        )
        if area.contains(rect)
          && !used.contains(where: {
            $0.intersection(rect).height > 0 && $0.intersection(rect).width > 0
          }) && !rect.intersects(target)
        {
          return rect
        }
      }
    }
    return nil
  }

  func show(_ notes: [CardContent], app: NSRunningApplication, window: AXUIElement?) throws {
    clear()
    guard let primary = NSScreen.screens.first else { throw Problem("No display available.") }
    let pid = app.processIdentifier
    let top = primary.frame.maxY
    let initial = window.flatMap { Native.frame($0) }
    var frames = [CGRect]()
    var anchors = [(AXUIElement, CGRect)]()
    for note in notes {
      let c = note.anchor
      let point = c?.point.map { CGRect(x: $0.x - 6, y: $0.y - 6, width: 12, height: 12) }
      let rect = (c?.bounds ?? point).map { Self.flip($0, top: top) }
      let owner = initial.map { Self.flip($0, top: top) } ?? primary.visibleFrame
      let screen =
        NSScreen.screens.first {
          $0.frame.contains(CGPoint(x: rect?.midX ?? owner.midX, y: rect?.midY ?? owner.midY))
        } ?? primary
      let area = screen.visibleFrame.insetBy(dx: 6, dy: 6)
      let target =
        rect
        ?? CGRect(
          x: min(owner.maxX, area.maxX) - 1, y: min(owner.maxY, area.maxY) - 1, width: 1, height: 1)
      let title = c.map { String($0.label.prefix(60)) } ?? app.localizedName ?? "Note"
      let view = NSHostingView(
        rootView: CardView(heading: "OpenSkydive · " + title, message: note.text))
      let size = view.fittingSize
      guard
        let frame = Self.place(size, by: target, in: area, avoiding: frames)
          ?? Self.place(
            size, by: CGRect(x: area.maxX + 2, y: area.maxY, width: 1, height: 1), in: area,
            avoiding: frames)
      else { continue }
      frames.append(frame)
      if let el = c?.native, let bounds = c?.bounds { anchors.append((el, bounds)) }
      if let rect, rect.width < area.width * 0.8, rect.height < area.height * 0.6 {
        let outline = Feedback.overlay()
        outline.contentView = NSHostingView(
          rootView: RoundedRectangle(cornerRadius: 9).strokeBorder(.blue, lineWidth: 2.5))
        outline.setFrame(rect.insetBy(dx: -4, dy: -4), display: true)
        panels.append(outline)
      }
      let panel = Feedback.overlay()
      panel.contentView = view
      panel.setFrame(frame, display: true)
      panels.append(panel)
    }
    guard !panels.isEmpty, app.isActive, window == nil || Native.window(pid) == window,
      anchors.allSatisfy({ Native.frame($0.0) == $0.1 })
    else {
      clear()
      throw Problem("The window changed before I could place the cards.")
    }
    panels.forEach { $0.orderFrontRegardless() }
    timer = Task { [weak self] in
      for _ in 0..<100 {
        try? await Task.sleep(for: .milliseconds(300))
        guard !Task.isCancelled else { return }
        if !app.isActive || (window != nil && Native.window(pid) != window)
          || window.flatMap({ Native.frame($0) }) != initial
          || !anchors.allSatisfy({ Native.frame($0.0) == $0.1 })
        {
          break
        }
      }
      self?.clear()
    }
  }
}

extension Session {
  func showCards(_ request: CardRequest, profile: Profile) async throws -> String {
    cards.clear()
    if case .clear = request { return "Cards cleared." }
    guard let app = NSWorkspace.shared.frontmostApplication else {
      throw Problem("Select a window first.")
    }
    let pid = app.processIdentifier
    let window = AXIsProcessTrusted() ? Native.window(pid) : nil
    let notes: [CardContent]
    if case .note(let text) = request {
      notes = [CardContent(anchor: nil, text: String(text.prefix(320)))]
    } else {
      var items = window == nil ? [] : try await Native.tree(pid)
      if readWindowText && CGPreflightScreenCaptureAccess()
        && !WindowInput.usable(items, app: app.localizedName ?? "")
      {
        items += try await Desktop.windowText(pid: pid)
      }
      guard app.isActive, window == nil || Native.window(pid) == window else {
        throw Problem("The window changed.")
      }
      switch request {
      case .label(let name, let message):
        guard
          let step = try RowRequest("show me " + name)?.resolve(items)
            ?? QuickCommand.match("show me " + name, in: items),
          let item = try? step.control(in: items), item.point != nil
        else { throw Problem("I couldn’t locate “" + name + "” in this window.") }
        notes = [CardContent(anchor: item, text: String(message.prefix(320)))]
      case .explain(let query):
        items.removeAll { $0.visible == false }
        let step = try await Planner.next(
          query: query, history: [], app: app.localizedName ?? "", controls: items,
          profile: profile, annotation: true)
        notes = try CardContent.decode(step, items: items)
      default: return ""
      }
    }
    try Task.checkCancellation()
    try cards.show(notes, app: app, window: window)
    return "Showing " + (notes.count == 1 ? "a card." : "\(notes.count) cards.")
  }
}
