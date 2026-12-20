import SwiftUI

struct ConversationTurn: Codable, Identifiable {
  var id = UUID()
  var date = Date()
  let request: String
  let answer: String
  let app: String

  static func canSave(_ request: String, answer: String) -> Bool {
    guard !answer.isEmpty, answer != "Cancelled." else { return false }
    let text = request + "\n" + answer
    return text.range(
      of: #"(?i)\b(password|passcode|one.time code|secret|api[ _-]?key|private key|bearer|access token)\b|sk-[\w-]{10,}|gh[pousr]_"#,
      options: .regularExpression) == nil
  }
}

struct SavedConversation: Codable, Identifiable {
  let id: UUID
  let profile: UUID
  var turns: [ConversationTurn]
  var title: String { String((turns.first?.request ?? "Conversation").prefix(75)) }
  var updated: Date { turns.last?.date ?? .distantPast }
  var context: [String] {
    turns.suffix(6).flatMap { turn in
      ["User: " + String(turn.request.prefix(500)),
       "Assistant (" + turn.app + "): " + String(turn.answer.prefix(600))]
    }
  }
}

extension PersonalMemory {
  var conversations: [SavedConversation] { state.conversations ?? [] }
  var savesConversations: Bool { state.saveConversations ?? true }

  func currentConversation(profile: UUID) -> SavedConversation? {
    guard savesConversations else { return nil }
    return conversations.first { $0.id == state.activeConversation && $0.profile == profile }
  }

  func selectConversation(_ identifier: UUID?) {
    if identifier != state.activeConversation { change { $0.activeConversation = identifier } }
  }

  func earlierContext(for query: String, profile: UUID, excluding active: UUID) -> [String] {
    guard savesConversations, ForegroundIntent.refersToPast(query) else { return [] }
    let words = Set(Intent.clean(query).lowercased().split(whereSeparator: { !$0.isLetter })
      .filter { $0.count > 3 && !["last", "time", "conversation", "same", "before", "usual", "what", "about", "talk", "talking"].contains(String($0)) })
    let threads = conversations.filter { $0.profile == profile && $0.id != active }
    if words.isEmpty { return Array(threads.first?.context.suffix(2) ?? []) }
    var result: [String] = []
    for thread in threads {
      for turn in thread.turns.reversed() {
        guard words.contains(where: { turn.request.localizedCaseInsensitiveContains(String($0)) })
        else { continue }
        result.append("Earlier user request: " + String(turn.request.prefix(240)))
        result.append("Earlier assistant reply: " + String(turn.answer.prefix(260)))
        if result.count == 4 { return result }
      }
    }
    return result
  }

  func saveTurn(_ turn: ConversationTurn, id: UUID, profile: UUID) {
    guard savesConversations else { return }
    var items = conversations
    let prior = items.first { $0.id == id && $0.profile == profile }
    let clipped = ConversationTurn(
      request: String(turn.request.prefix(800)), answer: String(turn.answer.prefix(1400)),
      app: String(turn.app.prefix(80)))
    let turns = Array(((prior?.turns ?? []) + [clipped]).suffix(40))
    items.removeAll { $0.id == id }
    items.insert(SavedConversation(id: id, profile: profile, turns: turns), at: 0)
    change {
      $0.activeConversation = id
      $0.conversations = Array(items.prefix(75))
    }
  }

  func deleteConversation(_ id: UUID) {
    change {
      $0.conversations?.removeAll { $0.id == id }
      if $0.activeConversation == id { $0.activeConversation = nil }
    }
  }
}

extension Session {
  func newConversation() {
    draft = ""
    lastWebsite = nil
    preferredBrowser = nil
    lastRequest = ""
    stop()
    history = []
    visualConversationShare = nil
    conversationID = UUID()
    memory.selectConversation(nil)
  }

  func resumeConversation(_ conversation: SavedConversation) -> Bool {
    guard let profile = models.all.first(where: { $0.id == conversation.profile }) else { return false }
    newConversation()
    models.select(profile.id)
    previous = profile
    conversationID = conversation.id
    history = conversation.context
    memory.selectConversation(conversation.id)
    return true
  }

  func conversationReply(_ query: String, profile: Profile) async throws -> String {
    let clean = Intent.clean(query).lowercased()
    if ["what did i just ask", "what did you just say"].contains(clean) {
      let marker = clean == "what did i just ask" ? "User:" : "Assistant ("
      if let previous = history.last(where: { $0.hasPrefix(marker) }),
        let colon = previous.firstIndex(of: ":")
      {
        return String(previous[previous.index(after: colon)...]).trimmingCharacters(in: .whitespaces)
      }
      return "This conversation hasn’t started yet."
    }
    let earlier = memory.earlierContext(for: query, profile: profile.id, excluding: conversationID)
    let aboutCurrentView = ["explain ", "tell me more", "continue "].contains { clean.hasPrefix($0) }
    let useSharedView = aboutCurrentView && ForegroundIntent.isFollowUp(query)
    let continuingVisualTopic = visualConversationShare.map(picker.stillSharing) == true
    let displays = useSharedView && profile.supportsWindowImages ? try await latestDisplayView() : nil
    let includeImage = profile.supportsWindowImages && (profile.sendsDisplay || continuingVisualTopic || displays != nil)
    let evidence = useSharedView
      ? try await sharedEvidence(from: picker.frameForReading(), includeImage: includeImage) : nil
    if ForegroundIntent.isFollowUp(query), history.isEmpty, earlier.isEmpty, evidence == nil, displays == nil {
      return "What would you like me to explain or continue?"
    }
    let answer = try await Planner.chat(
      query: query, profile: profile, preferences: memory.context(local: profile.local),
      history: earlier + history, sharedWindow: displays?.snapshot ?? evidence?.snapshot,
      includeSharedImage: includeImage)
    if let displays, !liveDisplays.stillSharing(displays.id) {
      throw Problem("Display sharing ended while I was answering.")
    }
    if let evidence, !picker.stillSharing(evidence.id) {
      throw Problem("The window share ended while I was answering.")
    }
    return answer
  }
}

struct ConversationHistoryView: View {
  @ObservedObject var memory: PersonalMemory
  let resume: (SavedConversation) -> Bool
  let deleted: (UUID) -> Void
  @State private var selection: UUID?
  @State private var search = ""
  @State private var showDelete = false
  @State private var resumeIssue = false

  private var visible: [SavedConversation] {
    let term = search.trimmingCharacters(in: .whitespacesAndNewlines)
    return term.isEmpty ? memory.conversations : memory.conversations.filter { thread in
      thread.turns.contains {
        $0.request.localizedCaseInsensitiveContains(term) || $0.answer.localizedCaseInsensitiveContains(term)
      }
    }
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      HSplitView {
        VStack(spacing: 10) {
          TextField("Search conversations", text: $search)
            .textFieldStyle(.roundedBorder).padding(.horizontal, 12).padding(.top, 12)
          List(visible, selection: $selection) { thread in
            VStack(alignment: .leading, spacing: 4) {
              Text(thread.title).font(.body.weight(.medium)).lineLimit(1)
              Text(thread.updated, style: .date).font(.caption).foregroundStyle(.secondary)
            }.padding(.vertical, 3).tag(thread.id)
          }.listStyle(.sidebar)
        }.frame(minWidth: 215, idealWidth: 245)
        if let thread = visible.first(where: { $0.id == selection }) {
          VStack(alignment: .leading, spacing: 0) {
            HStack {
              Text(thread.title).font(.headline).lineLimit(1)
              Spacer()
              Button {
                showDelete = true
              } label: {
                Image(systemName: "trash")
              }.help("Delete conversation").accessibilityLabel("Delete conversation")
              Button("Continue") { resumeIssue = !resume(thread) }.buttonStyle(.borderedProminent)
            }.padding(14)
            Divider()
            ScrollView {
              LazyVStack(alignment: .leading, spacing: 16) {
                ForEach(thread.turns) { turn in
                  VStack(alignment: .leading, spacing: 8) {
                    Text(turn.request).fontWeight(.semibold)
                    Text(turn.answer)
                  }.frame(maxWidth: .infinity, alignment: .leading)
                    .padding(14)
                    .background(.quaternary.opacity(0.55), in: RoundedRectangle(cornerRadius: 12))
                }
              }.padding(16).textSelection(.enabled)
            }
          }.frame(minWidth: 320)
        } else {
          ContentUnavailableView(
            visible.isEmpty ? "No conversations found" : "Choose a conversation",
            systemImage: "bubble.left.and.bubble.right")
            .frame(minWidth: 320)
        }
      }
      Divider()
      Toggle("Save conversations on this Mac", isOn: Binding(
        get: { memory.savesConversations },
        set: { enabled in memory.change { $0.saveConversations = enabled } }))
        .padding(13)
      if !memory.issue.isEmpty {
        Text(memory.issue).foregroundStyle(.secondary).font(.caption).padding(.horizontal, 13)
      }
    }
    .alert("Delete this conversation?", isPresented: $showDelete) {
      Button("Delete", role: .destructive) {
        if let selection {
          memory.deleteConversation(selection)
          if !memory.conversations.contains(where: { $0.id == selection }) { deleted(selection) }
        }
        selection = nil
      }
      Button("Cancel", role: .cancel) {}
    }
    .alert("This conversation’s AI profile was removed.", isPresented: $resumeIssue) {}
  }
}
