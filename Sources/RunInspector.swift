import SwiftUI

@MainActor final class RunInspection: ObservableObject {
  struct Action: Identifiable {
    enum State: String {
      case running = "In progress"
      case verified = "Verified"
      case sent = "Sent · outcome unverified"
      case stopped = "Stopped"
    }
    let id = UUID()
    let title: String
    let source: String
    var state: State = .running
  }

  @Published private(set) var request = ""
  @Published private(set) var input = ""
  @Published private(set) var understanding = ""
  @Published private(set) var plan: [String] = []
  @Published private(set) var actions: [Action] = []
  @Published private(set) var phase = ""
  @Published private(set) var outcome = ""
  private var active = false

  func begin(_ text: String, dictated: Bool) {
    active = true
    input = dictated ? "Voice transcript" : "Typed command"
    request = safe(text)
    understanding = ""
    plan = []
    actions = []
    phase = ""
    outcome = ""
  }

  func interpret(_ text: String) {
    guard active, !Task.isCancelled else { return }
    understanding = safe(text)
  }

  func expect(_ steps: [String]) {
    guard active, !Task.isCancelled else { return }
    plan = steps.map { safe($0) }
  }

  func updatePhase(_ text: String) {
    guard active, phase != text else { return }
    phase = text
  }

  func start(_ title: String, source: String = "Local") -> UUID? {
    guard active, !Task.isCancelled else { return nil }
    let action = Action(title: safe(title), source: source)
    actions.append(action)
    return action.id
  }

  func mark(_ id: UUID?, _ state: Action.State) {
    guard let id, !Task.isCancelled, let index = actions.firstIndex(where: { $0.id == id })
    else { return }
    actions[index].state = state
  }

  func finish(_ text: String, interrupted: Bool = false) {
    guard active else { return }
    active = false
    phase = ""
    for index in actions.indices where actions[index].state == .running {
      actions[index].state = interrupted ? .stopped : .sent
    }
    outcome = safe(text)
  }

  private func safe(_ text: String) -> String {
    guard text.isEmpty || ConversationTurn.canSave(text, answer: "Run inspection") else {
      return "Hidden because it may contain a credential."
    }
    return String(text.prefix(640))
  }
}

struct RunInspectorView: View {
  @ObservedObject var run: RunInspection

  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 16) {
        if run.request.isEmpty {
          Text("Give OpenSkydive a voice or typed command to inspect the run.")
            .foregroundStyle(.secondary)
        } else {
          detail(run.input, run.request)
          if !run.understanding.isEmpty { detail("Understood", run.understanding) }
          if !run.plan.isEmpty {
            detail("Plan", run.plan.enumerated().map { "\($0.offset + 1). \($0.element)" }
              .joined(separator: "\n"))
          }
          if !run.actions.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
              Text("Steps").font(.headline)
              ForEach(run.actions) { action in
                let icon = switch action.state {
                case .running: "circle.dotted"
                case .verified: "checkmark.circle.fill"
                case .sent: "arrow.up.right.circle"
                case .stopped: "exclamationmark.circle"
                }
                HStack(alignment: .top, spacing: 8) {
                  Image(systemName: icon)
                    .foregroundStyle(action.state == .verified ? Color.green : Color.secondary)
                    .accessibilityHidden(true)
                  VStack(alignment: .leading, spacing: 3) {
                    Text(verbatim: action.title).textSelection(.enabled)
                    Text(action.state.rawValue + " · " + action.source)
                      .font(.caption).foregroundStyle(.secondary)
                  }
                }
              }
            }
          }
          if !run.phase.isEmpty { detail("Now", run.phase) }
          if !run.outcome.isEmpty { detail("Result", run.outcome) }
        }
      }
      .frame(maxWidth: .infinity, alignment: .leading)
      .padding(18)
    }
    .frame(minWidth: 330, minHeight: 240)
  }

  private func detail(_ label: String, _ value: String) -> some View {
    VStack(alignment: .leading, spacing: 4) {
      Text(label).font(.headline)
      Text(verbatim: value).textSelection(.enabled)
    }
  }
}
