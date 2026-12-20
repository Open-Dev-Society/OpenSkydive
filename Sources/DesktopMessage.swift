import SwiftUI

// The panel never becomes key. Short messages let clicks reach the app below.
@MainActor final class DesktopMessage {
  enum Kind { case answer, error }
  private let panel = Feedback.overlay()
  private var timeout: Task<Void, Never>?
  private var lastOffer: (String, Date)?
  var visible: Bool { panel.isVisible }

  func hide() {
    timeout?.cancel()
    timeout = nil
    panel.orderOut(nil)
    panel.contentView = nil
  }

  func show(_ kind: Kind, text: String, action: (String, () -> Void)? = nil, quietRepeats: Bool = false) {
    guard !text.isEmpty else {
      hide()
      return
    }
    if quietRepeats {
      if let lastOffer, lastOffer.0 == text, Date().timeIntervalSince(lastOffer.1) < 25 { return }
      lastOffer = (text, .now)
    }
    timeout?.cancel()
    let screens = NSScreen.screens
    guard let primary = screens.first else { return }
    let front = NSWorkspace.shared.frontmostApplication
    var screen = screens.first(where: { $0.frame.contains(NSEvent.mouseLocation) }) ?? primary
    if let front, front.processIdentifier != getpid(), AXIsProcessTrusted(),
      let window = Native.window(front.processIdentifier), let frame = Native.frame(window)
    {
      let center = CGPoint(x: frame.midX, y: primary.frame.maxY - frame.midY)
      screen = screens.first(where: { $0.frame.contains(center) }) ?? screen
    }
    let area = screen.visibleFrame.insetBy(dx: 16, dy: 20)
    let layout = DesktopText.layout(for: text, area: area.size)
    let long = layout.scroll
    let view = DesktopMessageHost(
      rootView: DesktopText(
        kind: kind, message: text, layout: layout, close: { [weak self] in self?.hide() },
        action: action))
    let size = view.fittingSize
    let rect = CGRect(
      x: area.midX - size.width / 2, y: area.minY, width: size.width, height: size.height)
    view.sizingOptions = []
    panel.ignoresMouseEvents = !long && action == nil
    panel.setFrame(rect.integral, display: true)
    panel.contentView = view
    panel.orderFrontRegardless()
    let lifetime = long ? 45 : (kind == .error ? 10 : min(14, 3 + text.count / 16))
    timeout = Task { [weak self] in
      for _ in 0..<(lifetime * 4) {
        try? await Task.sleep(for: .milliseconds(250))
        guard !Task.isCancelled else { return }
        if let front, !front.isActive { break }
      }
      self?.hide()
    }
  }
}

private final class DesktopMessageHost: NSHostingView<DesktopText> {
  override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

struct DesktopText: View {
  let kind: DesktopMessage.Kind
  let message: String
  struct Layout {
    let width: CGFloat
    let height: CGFloat
    let scroll: Bool
  }
  let layout: Layout
  let close: () -> Void
  var action: (String, () -> Void)? = nil

  private static func label(_ text: String, width: CGFloat) -> some View {
    Text(verbatim: text)
      .font(.system(size: 16, weight: .medium))
      .lineSpacing(3)
      .frame(width: width, alignment: .leading)
      .fixedSize(horizontal: false, vertical: true)
  }

  // Constrain the text column before asking SwiftUI for its wrapped height.
  // Otherwise the hosting view can report one line even for a multi-line answer.
  @MainActor static func layout(for text: String, area: CGSize) -> Layout {
    let font = NSFont.systemFont(ofSize: 16, weight: .medium)
    let natural = ceil((text as NSString).size(withAttributes: [.font: font]).width) + 2
    let width = min(max(1, natural), 540, max(1, area.width - 136))
    let limit = min(330, area.height * 0.48)
    let height = ceil(NSHostingView(rootView: label(text, width: width)).fittingSize.height)
    return Layout(
      width: width, height: min(height, limit),
      scroll: height > limit || text.count > 160 || text.filter { $0.isNewline }.count > 3)
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 8) {
      HStack(alignment: layout.height > 30 ? .top : .center, spacing: 12) {
        Image(systemName: kind == .error ? "exclamationmark.circle" : "sparkles")
          .font(.system(size: 17, weight: .semibold))
          .foregroundStyle(kind == .error ? Color.orange : .cyan)
        if layout.scroll {
          ScrollView {
            Self.label(message, width: layout.width)
          }.frame(width: layout.width, height: layout.height)
          Button(action: close) { Image(systemName: "xmark.circle.fill").font(.title3) }
            .buttonStyle(.plain).accessibilityLabel("Dismiss answer")
        } else {
          Self.label(message, width: layout.width)
        }
      }
      if let (title, run) = action {
        Button(title, action: run)
          .buttonStyle(.borderedProminent).tint(.blue).controlSize(.small)
          .padding(.leading, 28)
      }
    }
    .foregroundStyle(.white)
    .padding(.horizontal, 18).padding(.vertical, 13)
    .background(Color(white: 0.07).opacity(0.94), in: RoundedRectangle(cornerRadius: 20))
    .overlay(RoundedRectangle(cornerRadius: 20).strokeBorder(.white.opacity(0.2)))
    .shadow(color: .black.opacity(0.26), radius: 12, y: 5).padding(14)
    .environment(\.colorScheme, .dark)
  }
}
