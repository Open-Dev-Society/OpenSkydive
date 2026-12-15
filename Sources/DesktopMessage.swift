import SwiftUI

// The panel never becomes key. Short messages let clicks reach the app below.
@MainActor final class DesktopMessage {
  enum Kind { case listening, progress, answer, error }
  private let panel = Feedback.overlay()
  private var timeout: Task<Void, Never>?
  var visible: Bool { panel.isVisible }

  func hide() {
    timeout?.cancel()
    timeout = nil
    panel.orderOut(nil)
    panel.contentView = nil
  }

  func show(_ kind: Kind, text: String) {
    guard !text.isEmpty else {
      hide()
      return
    }
    timeout?.cancel()
    let screens = NSScreen.screens
    guard let primary = screens.first else { return }
    let front = NSWorkspace.shared.frontmostApplication
    var screen = screens.first(where: { $0.frame.contains(NSEvent.mouseLocation) }) ?? primary
    if kind == .listening && panel.isVisible, let previous = panel.screen {
      screen = previous
    } else if let front, front.processIdentifier != getpid(), AXIsProcessTrusted(),
      let window = Native.window(front.processIdentifier), let frame = Native.frame(window)
    {
      let center = CGPoint(x: frame.midX, y: primary.frame.maxY - frame.midY)
      screen = screens.first(where: { $0.frame.contains(center) }) ?? screen
    }
    let area = screen.visibleFrame.insetBy(dx: 16, dy: 20)
    let listening = kind == .listening
    let long = !listening && (text.count > 160 || text.filter { $0.isNewline }.count > 3)
    let body = listening && text.count > 125 ? "…" + String(text.suffix(122)) : text
    let view = NSHostingView(
      rootView: DesktopText(
        kind: kind, message: body, long: long, width: min(540, max(140, area.width - 95)),
        maxHeight: min(330, area.height * 0.48), close: { [weak self] in self?.hide() }))
    let size = view.fittingSize
    let rect = CGRect(
      x: area.midX - size.width / 2, y: area.minY, width: size.width, height: size.height)
    view.sizingOptions = []
    panel.ignoresMouseEvents = !long
    panel.setFrame(rect.integral, display: true)
    panel.contentView = view
    panel.orderFrontRegardless()
    if kind == .listening || kind == .progress { return }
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

private struct DesktopText: View {
  let kind: DesktopMessage.Kind
  let message: String
  let long: Bool
  let width: CGFloat
  let maxHeight: CGFloat
  let close: () -> Void

  var body: some View {
    HStack(alignment: long ? .top : .center, spacing: 12) {
      Image(
        systemName: kind == .listening
          ? "waveform"
          : kind == .error
            ? "exclamationmark.circle" : kind == .progress ? "cursorarrow.rays" : "sparkles"
      )
      .font(.system(size: 17, weight: .semibold))
      .foregroundStyle(kind == .error ? Color.orange : .cyan)
      if long {
        ScrollView {
          Text(verbatim: message).frame(maxWidth: .infinity, alignment: .leading)
            .fixedSize(horizontal: false, vertical: true)
        }.frame(
          width: width,
          height: min(
            maxHeight,
            CGFloat(max(3, message.count / 52 + message.filter { $0.isNewline }.count + 2)) * 23))
        Button(action: close) { Image(systemName: "xmark.circle.fill").font(.title3) }
          .buttonStyle(.plain).accessibilityLabel("Dismiss answer")
      } else {
        Text(verbatim: message).fixedSize(horizontal: false, vertical: true)
          .frame(maxWidth: width, alignment: .leading)
          .fixedSize(horizontal: true, vertical: false)
      }
    }
    .font(.system(size: kind == .listening ? 18 : 16, weight: .medium))
    .lineSpacing(3).foregroundStyle(.white)
    .padding(.horizontal, 18).padding(.vertical, 13)
    .background(Color(white: 0.07).opacity(0.94), in: RoundedRectangle(cornerRadius: 20))
    .overlay(RoundedRectangle(cornerRadius: 20).strokeBorder(.white.opacity(0.2)))
    .shadow(color: .black.opacity(0.26), radius: 12, y: 5).padding(14)
    .environment(\.colorScheme, .dark)
  }
}
