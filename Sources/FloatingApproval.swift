import SwiftUI

private final class FloatingHost<Content: View>: NSHostingView<Content> {
  override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

@MainActor final class FloatingApproval {
  private let window = Feedback.overlay(interactive: true)

  func update(_ session: Session) {
    guard !session.review.isEmpty,
      let screen = NSScreen.screens.first(where: { $0.frame.contains(NSEvent.mouseLocation) }) ?? NSScreen.main
    else {
      window.orderOut(nil)
      window.contentView = nil
      return
    }
    let width = min(398, screen.visibleFrame.width - 32)
    let host = FloatingHost(rootView: ActionApproval(
      description: session.review,
      cancel: { [weak session] in session?.approve(false) },
      approve: { [weak session] in session?.approve(true) })
      .padding(14)
      .background(Color(white: 0.09), in: RoundedRectangle(cornerRadius: 19))
      .overlay(RoundedRectangle(cornerRadius: 19).strokeBorder(.white.opacity(0.16)))
      .padding(8)
      .frame(width: width)
      .environment(\.colorScheme, .dark))
    let area = screen.visibleFrame
    let size = host.fittingSize
    host.sizingOptions = []
    window.contentView = host
    window.setFrame(CGRect(x: area.midX - size.width / 2, y: area.minY + 20,
      width: size.width, height: size.height).integral, display: true)
    window.orderFrontRegardless()
  }
}

private struct ActionApproval: View {
  let description: String
  let cancel: () -> Void
  let approve: () -> Void

  var body: some View {
    VStack(alignment: .leading, spacing: 9) {
      Label("Review action", systemImage: "hand.raised.fill")
        .font(.system(size: 12, weight: .semibold)).foregroundStyle(.orange)
      ViewThatFits(in: .vertical) {
        Text(verbatim: description).font(.system(size: 13)).fixedSize(horizontal: false, vertical: true)
        ScrollView {
          Text(verbatim: description).font(.system(size: 13)).frame(maxWidth: .infinity, alignment: .leading)
        }
      }.frame(maxHeight: 78, alignment: .topLeading)
      HStack(spacing: 7) {
        Spacer(minLength: 0)
        Button("Cancel", action: cancel)
        Button("Continue", action: approve).buttonStyle(.borderedProminent).tint(.blue)
      }.controlSize(.small)
    }.frame(maxWidth: .infinity, alignment: .leading)
  }
}
