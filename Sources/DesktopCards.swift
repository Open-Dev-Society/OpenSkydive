import SwiftUI

enum CardRequest {
  case clear
  case guide
  case ink(InkRequest, String)
  case note(String)
  case label(String, String)
  case explain(String)
  var isLocalOnly: Bool {
    switch self {
    case .explain, .ink(.compose, _): return false
    default: return true
    }
  }
  init?(_ query: String) {
    let text = Intent.clean(query)
    if Intent.group(
      text,
      #"^(?:clear|hide|dismiss|remove) (?:the |all )?(?:cards|annotations|overlays|labels|arrows|guide|drawings|marks|ink|notes)$"#
    )
      != nil
    {
      self = .clear
    } else if Intent.group(
      text,
      #"^(?:annotate|label|mark up|walk me through|show me around) (?:this|the|my) (?:screen|window|interface|page|app)(?: with (?:numbered )?(?:arrows|labels))?$"#
    ) != nil {
      self = .guide
    } else if Intent.group(
      text,
      #"^(?:what (?:am I looking at|does .+ do|is on (?:my|this|the) screen)|what.s on (?:my|this|the) screen|(?:describe|explain|walk me through) (?:this|the|my) (?:screen|page|window|app|interface|button|toolbar)|(?:where (?:do|can) I|show me how to|walk me through|how do I) .+)$"#
    ) != nil {
      self = .explain(text)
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
    } else if let ink = InkRequest(query) {
      self = .ink(ink, text)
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
  var ink: ScreenInk? = nil

  static func decode(_ step: Step, items: [Control]) throws -> [Self] {
    guard step.kind == .answer else {
      throw Problem("I didn’t get a text annotation. No action taken.")
    }
    var cards = [Self]()
    for line in step.value.split(whereSeparator: \.isNewline).prefix(5) {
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
  private(set) var numbered = [Control]()
  private(set) var guideWindow: AXUIElement?
  private var closePanel: NSPanel?
  var displayed: Int { panels.filter(\.isVisible).count }
  func clear() {
    timer?.cancel()
    timer = nil
    panels.forEach { $0.orderOut(nil) }
    panels.removeAll()
    numbered.removeAll()
    guideWindow = nil
    closePanel?.orderOut(nil)
    closePanel = nil
  }

  // Only the small close target intercepts input. The actual drawing stays click-through.
  private func updateCloseButton() {
    let pointer = NSEvent.mouseLocation
    if let closePanel, closePanel.isVisible,
      closePanel.frame.insetBy(dx: -4, dy: -4).contains(pointer)
    {
      return
    }
    guard let panel = panels.last(where: { $0.frame.contains(pointer) }) else {
      closePanel?.orderOut(nil)
      return
    }
    let close = closePanel ?? Feedback.overlay(interactive: true)
    if closePanel == nil {
      let view = NSHostingView(
        rootView: Button { [weak self] in
          self?.clear()
        } label: {
          Image(systemName: "xmark.circle.fill").font(.system(size: 20))
            .symbolRenderingMode(.palette).foregroundStyle(.white, .black)
        }.buttonStyle(.plain).accessibilityLabel("Clear annotations"))
      view.sizingOptions = []
      close.contentView = view
      closePanel = close
    }
    let r = (panel.contentView as? GuideMark)?.labelRect ?? panel.frame
    close.setFrame(CGRect(x: r.minX - 5, y: r.maxY - 20, width: 24, height: 24), display: true)
    close.orderFrontRegardless()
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

  @discardableResult
  func show(
    _ notes: [CardContent], app: NSRunningApplication, window: AXUIElement?,
    guide: Bool = false
  ) throws -> Int {
    clear()
    guard let primary = NSScreen.screens.first else { throw Problem("No display available.") }
    let pid = app.processIdentifier
    let top = primary.frame.maxY
    let initial = window.flatMap { Native.frame($0) }
    var frames = [CGRect]()
    var anchors = [(AXUIElement, CGRect)]()
    let occupied =
      guide
      ? notes.compactMap { note -> CGRect? in
        guard let p = note.anchor?.point else { return nil }
        return CGRect(x: p.x - 16, y: top - p.y - 12, width: 32, height: 24)
      } : []
    for note in notes {
      let c = note.anchor
      let point = c?.point.map { CGRect(x: $0.x - 6, y: $0.y - 6, width: 12, height: 12) }
      let rect = (c?.bounds ?? point).map { Self.flip($0, top: top) }
      let pointerDisplay =
        NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) } ?? primary
      let owner = initial.map { Self.flip($0, top: top) } ?? pointerDisplay.visibleFrame
      let screen =
        NSScreen.screens.first {
          $0.frame.contains(CGPoint(x: rect?.midX ?? owner.midX, y: rect?.midY ?? owner.midY))
        } ?? primary
      let area = screen.visibleFrame.insetBy(dx: 6, dy: 6)
      let target =
        rect
        ?? CGRect(
          x: min(owner.maxX, area.maxX) - 1, y: min(owner.maxY, area.maxY) - 1, width: 1, height: 1)
      if let ink = note.ink {
        guard let mark = InkView(ink, target: rect, owner: owner, area: area) else { continue }
        let panel = Feedback.overlay()
        panel.setFrame(mark.region, display: true)
        panel.contentView = mark
        panels.append(panel)
        frames.append(mark.region)
        if let el = c?.native, let bounds = c?.bounds { anchors.append((el, bounds)) }
        continue
      }
      if guide, let rect, let c,
        let mark = GuideMark(
          note.text, number: numbered.count + 1,
          target: rect.intersection(screen.frame), area: area, avoiding: frames + occupied)
      {
        let panel = Feedback.overlay()
        panel.setFrame(mark.region, display: true)
        panel.contentView = mark
        panels.append(panel)
        frames.append(mark.labelRect)
        numbered.append(c)
        guideWindow = window
        if let el = c.native, let bounds = c.bounds { anchors.append((el, bounds)) }
        continue
      }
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
    guard !panels.isEmpty else {
      throw Problem("I couldn’t place labels on visible controls in this window.")
    }
    guard app.isActive, window == nil || Native.window(pid) == window,
      anchors.allSatisfy({ Native.frame($0.0) == $0.1 })
    else {
      clear()
      throw Problem("The window changed before I could place the cards.")
    }
    // Render captions last so paths cannot cover their text.
    panels =
      panels.filter { ($0.contentView as? InkView)?.ink.tool != .text }
      + panels.filter { ($0.contentView as? InkView)?.ink.tool == .text }
    panels.forEach { $0.orderFrontRegardless() }
    timer = Task { [weak self] in
      for tick in 0..<1200 {
        try? await Task.sleep(for: .milliseconds(100))
        guard !Task.isCancelled else { return }
        self?.updateCloseButton()
        if tick % 3 != 0 { continue }
        if !app.isActive || (window != nil && Native.window(pid) != window)
          || window.flatMap({ Native.frame($0) }) != initial
          || !anchors.allSatisfy({ Native.frame($0.0) == $0.1 })
        {
          break
        }
      }
      self?.clear()
    }
    return frames.count
  }
}

extension Session {
  func showCards(_ request: CardRequest, profile: Profile) async throws -> String {
    cards.clear()
    if case .clear = request { return "Cards cleared." }
    guard let app = destinationApp else {
      throw Problem("Select a window first.")
    }
    let pid = app.processIdentifier
    let target = destination
    await target?.pinTab()
    try await waitForDestination(target)
    var profile = profile
    let sharedVision = profile.sendsDisplay && [.claude, .codex].contains(profile.provider)
    if liveShareName != nil || target?.acceptsForegroundInput == false { profile.vision = false }
    let window = AXIsProcessTrusted() ? target?.window ?? Native.window(pid) : nil
    let notes: [CardContent]
    var guide = false
    var shareID: UUID?
    var displayID: UUID?
    if case .ink(let plan, _) = request, let local = plan.directNotes {
      notes = local
    } else if case .note(let text) = request {
      notes = [CardContent(anchor: nil, text: String(text.prefix(320)))]
    } else {
      let priorStatus = status
      defer { if !Task.isCancelled { status = priorStatus } }
      status = "Reading " + (app.localizedName ?? "window")
      var items = [Control]()
      if let window {
        if let prepared = await preview.take(window), !prepared.isEmpty {
          items = prepared
        } else {
          do { items = try await Native.tree(pid, window: window) } catch {
            try Task.checkCancellation()
            // A missing AX tree should still allow OCR or an independent drawing.
            items = []
          }
        }
      }
      var needsText = !WindowInput.usable(items, app: app.localizedName ?? "")
      switch request {
      case .guide:
        guide = true
        needsText = ScreenGuide.targets(items).count < 2
      case .ink(let plan, _):
        if case .compose = plan {
          needsText = false
        } else {
          needsText = plan.resolve(items) == nil
        }
      case .label(let name, _):
        needsText = !items.contains { $0.visible != false && $0.name == name.lowercased() }
      default: break
      }
      var image: Data?
      if (needsText || sharedVision), let (id, frame) = picker.frame(for: target),
        let bounds = window.flatMap(Native.frame)
      {
        shareID = id
        if needsText {
          let xScale = bounds.width / CGFloat(frame.width)
          let yScale = bounds.height / CGFloat(frame.height)
          items += try await Desktop.recognize(frame).map { item in
            var label = item
            label.point = item.point.map {
              CGPoint(x: bounds.minX + $0.x * xScale, y: bounds.minY + $0.y * yScale)
            }
            return label
          }
        }
        if sharedVision { image = try Attachment(image: frame, name: "Shared window", lines: []).jpeg() }
      } else if needsText && liveWindowName == nil && readWindowText && CGPreflightScreenCaptureAccess() {
        do {
          let text = try await Desktop.windowText(pid: pid, matching: window.flatMap(Native.frame))
          items += text
        } catch {
          try Task.checkCancellation()
          if items.isEmpty { throw error }
        }
      }
      try await waitForDestination(target)
      switch request {
      case .guide:
        notes = ScreenGuide.targets(items)
        guard !notes.isEmpty else {
          let hint =
            readWindowText && CGPreflightScreenCaptureAccess()
            ? "Bring a window with visible text or controls to the front."
            : "Check Read active window text and Screen Recording in the OpenSkydive menu."
          throw Problem(
            "I found no visible labels in " + (app.localizedName ?? "this app") + ". " + hint)
        }
      case .ink(let command, let query):
        items.removeAll { $0.visible == false }
        if let resolved = command.resolve(items) {
          notes = resolved
        } else {
          status = "Planning drawing"
          let displays = profile.supportsWindowImages ? try await latestDisplayView() : nil
          displayID = displays?.id
          let step = try await Planner.next(
            query: query, history: history, app: app.localizedName ?? "",
            controls: items, profile: profile,
            context: planningContext(query, profile: profile, items: items), drawing: true,
            sharedImage: image, displays: displays)
          notes = try ScreenInk.decode(step, items: items)
        }
      case .label(let name, let message):
        guard
          let step = try RowRequest("show me " + name)?.resolve(items)
            ?? QuickCommand.match("show me " + name, in: items),
          let item = try? step.control(in: items), item.point != nil
        else { throw Problem("I couldn’t locate “" + name + "” in this window.") }
        notes = [CardContent(anchor: item, text: String(message.prefix(320)))]
      case .explain(let query):
        guide = !query.localizedCaseInsensitiveContains("card")
        status = "Finding controls"
        items.removeAll { $0.visible == false }
        let displays = profile.supportsWindowImages ? try await latestDisplayView() : nil
        displayID = displays?.id
        let step = try await Planner.next(
          query: query, history: history, app: app.localizedName ?? "", controls: items,
          profile: profile, context: planningContext(query, profile: profile, items: items),
          annotation: true, sharedImage: image, displays: displays)
        notes = try CardContent.decode(step, items: items)
      default: return ""
      }
    }
    try await waitForDestination(target, foreground: true)
    if let shareID, !picker.stillSharing(shareID) { throw Problem("The shared window changed.") }
    if let displayID, !liveDisplays.stillSharing(displayID) { throw Problem("Live display sharing ended.") }
    let count = try cards.show(notes, app: app, window: window, guide: guide)
    if case .ink = request { return "Drawing displayed." }
    if case .explain = request { return notes.map(\.text).joined(separator: "\n") }
    if guide { return count == 1 ? "Marked one item." : "Marked \(count) items." }
    return "Showing " + (count == 1 ? "a card." : "\(count) cards.")
  }
}
