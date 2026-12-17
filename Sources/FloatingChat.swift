import SwiftUI

private final class ChatWindow: NSPanel {
  var submit: () -> Void = {}
  override var canBecomeKey: Bool { true }
  override var canBecomeMain: Bool { false }

  override func sendEvent(_ event: NSEvent) {
    if event.type == .keyDown, [36, 76].contains(event.keyCode),
      !event.modifierFlags.contains(.shift), let editor = firstResponder as? NSTextView,
      !editor.hasMarkedText()
    {
      submit()
      return
    }
    super.sendEvent(event)
  }
}

private final class FloatingHost<Content: View>: NSHostingView<Content> {
  override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

@MainActor final class FloatingChat {
  private let window = ChatWindow(
    contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
    backing: .buffered, defer: false)
  private weak var screen: NSScreen?
  private weak var session: Session?
  var visible: Bool { window.isVisible }
  var focused: Bool { window.isKeyWindow }

  func attach(_ session: Session, close: @escaping () -> Void) {
    self.session = session
    window.backgroundColor = .clear
    window.isOpaque = false
    window.isFloatingPanel = true
    window.hasShadow = true
    window.hidesOnDeactivate = false
    window.isReleasedWhenClosed = false
    window.level = .statusBar
    window.collectionBehavior = [.canJoinAllSpaces, .canJoinAllApplications, .fullScreenAuxiliary, .ignoresCycle]
    window.title = "OpenSkydive Chat"
    let send: () -> Void = { [weak self, weak session] in
      guard let self, let session, !session.busy, session.review.isEmpty else { return }
      let text = session.draft.trimmingCharacters(in: .whitespacesAndNewlines)
      guard !text.isEmpty else { return }
      session.draft = ""
      self.releaseKeyboard()
      session.submit(text)
    }
    let host = FloatingHost(rootView: FloatingChatView(
      session: session, send: send, close: close,
      decide: { [weak self, weak session] allowed in
        self?.releaseKeyboard()
        session?.approve(allowed)
      }))
    host.sizingOptions = []
    host.safeAreaRegions = []
    window.contentView = host
    window.submit = send
  }

  func show(focus: Bool) {
    if !visible {
      screen = NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) } ?? NSScreen.main
      position(avoiding: nil)
    }
    window.orderFrontRegardless()
    if focus {
      window.makeKey()
      session?.chatFocus += 1
    }
  }

  func hide() {
    releaseKeyboard()
    window.orderOut(nil)
  }

  func releaseKeyboard() {
    guard window.isKeyWindow else { return }
    window.makeFirstResponder(nil)
    window.resignKey()
  }

  func avoid(_ point: CGPoint?) {
    if visible { position(avoiding: point) }
  }

  static func frame(in area: CGRect, avoiding point: CGPoint?) -> CGRect {
    let size = CGSize(width: min(438, area.width - 32), height: min(375, area.height * 0.47))
    let bottom = CGRect(x: area.midX - size.width / 2, y: area.minY + 20,
      width: size.width, height: size.height)
    guard let point, bottom.insetBy(dx: -16, dy: -16).contains(point) else { return bottom }
    return CGRect(x: bottom.minX, y: area.maxY - size.height - 25, width: size.width, height: size.height)
  }

  private func position(avoiding point: CGPoint?) {
    guard let screen = screen.flatMap({ old in NSScreen.screens.first { $0 == old } }) ?? NSScreen.main,
      let primary = NSScreen.screens.first
    else { return }
    let anchor = point.map { CGPoint(x: $0.x, y: primary.frame.maxY - $0.y) }
    let frame = Self.frame(in: screen.visibleFrame, avoiding: anchor).integral
    if window.frame != frame { window.setFrame(frame, display: true) }
  }
}

@MainActor final class FloatingApproval {
  private let window = Feedback.overlay(interactive: true)

  func update(_ session: Session, alongsideChat: Bool) {
    guard !alongsideChat, !session.review.isEmpty,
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

struct ActionApproval: View {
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

struct FloatingChatView: View {
  @ObservedObject var session: Session
  let send: () -> Void
  let close: () -> Void
  let decide: (Bool) -> Void
  @FocusState private var composerFocused: Bool

  var body: some View {
    VStack(spacing: 0) {
      HStack(spacing: 9) {
        Image(systemName: "sparkles").font(.system(size: 13, weight: .semibold)).foregroundStyle(.cyan)
        Text("OpenSkydive").font(.system(size: 13, weight: .semibold))
        Spacer()
        if session.busy && session.review.isEmpty {
          Button { session.cancelActions() } label: {
            Image(systemName: "stop.circle").font(.system(size: 15))
          }.buttonStyle(.plain).help("Cancel task").accessibilityLabel("Cancel task")
        }
        Button(action: close) {
          Image(systemName: "xmark").font(.system(size: 11, weight: .semibold))
            .padding(5).contentShape(Rectangle())
        }.buttonStyle(.plain).foregroundStyle(.secondary).help("Hide chat").accessibilityLabel("Hide chat")
      }.padding(.horizontal, 15).frame(height: 40)
      Divider()
      timeline
      if !session.review.isEmpty {
        ActionApproval(description: session.review,
          cancel: { decide(false) }, approve: { decide(true) })
          .padding(10).background(.orange.opacity(0.08), in: RoundedRectangle(cornerRadius: 11))
          .padding(.horizontal, 12).padding(.bottom, 8)
      } else if session.accessNeeded || session.blockedByAccess || session.screenSetup {
        HStack {
          Label(session.screenSetup ? "Screen access is off" : "Device Control is off",
            systemImage: "hand.raised").font(.caption)
            .foregroundStyle(.orange)
          Spacer()
          Button("Open Settings") {
            if session.screenSetup { session.requestScreen() } else { session.openAccess() }
          }.controlSize(.small)
        }.padding(.horizontal, 15).padding(.bottom, 8)
      }
      Divider()
      HStack(alignment: .bottom, spacing: 8) {
        TextField("Ask OpenSkydive…", text: $session.draft, axis: .vertical)
          .textFieldStyle(.plain).font(.system(size: 14)).lineLimit(1...3)
          .focused($composerFocused).onAppear { composerFocused = true }
          .onChange(of: session.chatFocus) { _, _ in composerFocused = true }
          .onSubmit(send)
          .accessibilityLabel("Chat message")
        Button(action: send) {
          Image(systemName: "arrow.up").font(.system(size: 12, weight: .bold))
            .frame(width: 28, height: 28)
            .background(.cyan, in: Circle()).foregroundStyle(.black)
        }.buttonStyle(.plain)
          .disabled(session.draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            || session.busy || !session.review.isEmpty)
          .accessibilityLabel("Send message")
      }
      .padding(.horizontal, 14).padding(.vertical, 10)
    }
    .background(Color(white: 0.085), in: RoundedRectangle(cornerRadius: 19))
    .clipShape(RoundedRectangle(cornerRadius: 19))
    .overlay(RoundedRectangle(cornerRadius: 19).strokeBorder(.white.opacity(0.16)))
    .environment(\.colorScheme, .dark)
  }

  private var timeline: some View {
    ScrollViewReader { reader in
      ScrollView {
        LazyVStack(alignment: .leading, spacing: 13) {
          ForEach(session.chatTurns) { turn in
            VStack(alignment: .leading, spacing: 7) {
              userLine(turn.request)
              if !turn.answer.isEmpty { Text(verbatim: turn.answer).textSelection(.enabled) }
            }
          }
          if session.busy, !session.lastRequest.isEmpty {
            userLine(session.lastRequest)
            if session.review.isEmpty {
              Label(session.status, systemImage: "sparkles").foregroundStyle(.secondary).font(.caption)
            }
          } else if session.chatTurns.isEmpty {
            Text("What would you like to do?").foregroundStyle(.secondary)
          }
          Color.clear.frame(height: 1).id("latest")
        }.font(.system(size: 14)).padding(14)
      }
      .onAppear { reader.scrollTo("latest", anchor: .bottom) }
      .onChange(of: session.chatTurns.last?.id) { _, _ in reader.scrollTo("latest", anchor: .bottom) }
      .onChange(of: session.busy) { _, _ in reader.scrollTo("latest", anchor: .bottom) }
    }
  }

  private func userLine(_ message: String) -> some View {
    Text(verbatim: message)
      .padding(.horizontal, 11).padding(.vertical, 7)
      .background(.white.opacity(0.075), in: RoundedRectangle(cornerRadius: 12))
      .frame(maxWidth: .infinity, alignment: .trailing)
  }
}
