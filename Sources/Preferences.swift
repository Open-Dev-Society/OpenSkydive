import FoundationModels
import SwiftUI

struct Preferences: View {
  @ObservedObject var models: Profiles
  @ObservedObject var memory: PersonalMemory
  @State private var memoryOpen = false
  @State var editing: UUID?
  @State private var instructionsOpen = false
  @AppStorage("assistantPreferences") private var instructions = ""
  var body: some View {
    HStack(spacing: 0) {
      VStack(alignment: .leading, spacing: 4) {
        Text("Personal AI").font(.title2.bold()).padding(.horizontal, 10).padding(.vertical, 12)
        ScrollView {
          VStack(spacing: 3) {
            ForEach(models.all) { p in
              Button {
                memoryOpen = false
                editing = p.id
              } label: {
                HStack(spacing: 9) {
                  Image(systemName: p.provider.icon).frame(width: 19)
                  Text(p.title).lineLimit(1)
                  Spacer()
                  if p.id == models.selected {
                    Image(systemName: "checkmark").fontWeight(.semibold)
                  }
                }.padding(9).contentShape(Rectangle())
              }.buttonStyle(.plain).background(
                !memoryOpen && (editing ?? models.selected) == p.id
                  ? Color.accentColor.opacity(0.16) : .clear,
                in: RoundedRectangle(cornerRadius: 9))
            }
          }
        }
        Button {
          memoryOpen = true
        } label: {
          Label("Memory", systemImage: "brain").frame(maxWidth: .infinity, alignment: .leading)
            .padding(10).background(
              memoryOpen ? Color.accentColor.opacity(0.16) : .clear,
              in: RoundedRectangle(cornerRadius: 9))
        }.buttonStyle(.plain)
        Button {
          instructionsOpen = true
        } label: {
          Label("Custom instructions", systemImage: "text.bubble")
        }.buttonStyle(.plain).padding(.leading, 10)
          .popover(isPresented: $instructionsOpen) {
            VStack(alignment: .leading, spacing: 10) {
              Text("Custom instructions").font(.headline)
              Text("Sent to your selected AI for planning and drawing. Leave out secrets.")
                .font(.callout).foregroundStyle(.secondary).fixedSize(
                  horizontal: false, vertical: true)
              TextEditor(text: $instructions).frame(height: 120).accessibilityLabel(
                "Custom instructions"
              )
              .onChange(of: instructions) { _, value in
                if value.count > 1500 { instructions = String(value.prefix(1500)) }
              }
              HStack {
                Text("\(instructions.count) / 1500").font(.caption)
                Spacer()
                Button("Done") { instructionsOpen = false }.keyboardShortcut(.defaultAction)
              }
            }.padding(16).frame(width: 330)
          }
        Menu {
          ForEach(Provider.allCases.filter { $0 != .device }, id: \.self) { kind in
            Button(kind.rawValue) {
              var p = Profile(kind)
              p.name = "My " + kind.rawValue
              memoryOpen = false
              models.all.append(p)
              models.persist()
              editing = p.id
            }
          }
        } label: {
          Label("Add personal AI", systemImage: "plus")
        }.menuStyle(.borderlessButton).padding(10)
      }.padding(12).frame(width: 216).background(.thinMaterial)
      Divider()
      if memoryOpen {
        MemorySettings(memory: memory)
      } else if let p = models.all.first(where: { $0.id == (editing ?? models.selected) }) {
        ProfileForm(
          models: models, profile: p,
          remove: {
            models.all.removeAll { $0.id == p.id }
            if models.selected == p.id { models.selected = models.all[0].id }
            editing = models.selected
            models.persist()
          }
        ).id(p.id)
      }
    }.frame(width: 705, height: 510).background(Color(nsColor: .windowBackgroundColor))
  }
}

struct ProfileForm: View {
  @ObservedObject var models: Profiles
  @State var profile: Profile
  var remove: () -> Void
  @State private var key = ""
  @State private var info = ""
  @State private var choices = [String]()
  @State private var pending = false
  @State private var confirm = false
  var source: Provider { profile.provider }

  var body: some View {
    VStack(alignment: .leading, spacing: 15) {
      HStack {
        Image(systemName: source.icon).font(.title2).foregroundStyle(Color.accentColor)
        Text(source.rawValue).font(.title2.bold())
        Spacer()
        if models.selected == profile.id { Text("Active").foregroundStyle(.secondary) }
      }
      if source == .device {
        Text(
          "Apple Intelligence runs on this Mac. Requests and accessible window text stay on device."
        ).fixedSize(horizontal: false, vertical: true)
        Toggle("Read visible text on the primary display", isOn: $profile.vision)
        Text("Uses local text recognition alongside Accessibility. Requires Screen Recording.")
          .font(.caption).foregroundStyle(.secondary)
        Label(
          SystemLanguageModel.default.isAvailable
            ? "Model available" : "Enable Apple Intelligence in System Settings", systemImage: "cpu"
        )
      } else if source == .swooplet {
        Text("Swooplet chooses controls and answers locally. It uses the current app’s visible controls first.")
          .fixedSize(horizontal: false, vertical: true)
        Toggle("Look at a screenshot when controls are missing", isOn: $profile.vision)
        Text("Screenshots stay on this Mac. Requires Screen Recording and the optional vision weights.")
          .font(.caption).foregroundStyle(.secondary)
        if !Swooplet.installed {
          Link("Set up Swooplet…", destination:
            URL(string: "https://github.com/Open-Dev-Society/OpenSkydive#local-swooplet")!)
        } else {
          Label("Local model installed", systemImage: "checkmark.circle")
        }
      } else {
        if let cli = source.cli {
          Text(
            "Uses your \(cli) CLI account. Your request, recent steps and active window text go to this provider. Its usage limits and charges apply."
          ).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
          Label(
            source.executable?.path ?? "Install \(cli) and sign in from Terminal",
            systemImage: source.executable == nil ? "exclamationmark.triangle" : "checkmark.circle"
          ).font(.caption).lineLimit(1).truncationMode(.middle)
        } else {
          Text(
            "Use an OpenAI-compatible endpoint. Requests and active window text go to this server. Keys are saved in the Mac login Keychain."
          ).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
        LabeledContent("Name") { TextField(source.rawValue, text: $profile.name).frame(width: 315) }
        if source.network {
          LabeledContent("Base URL") {
            TextField("https://example.com/v1", text: $profile.endpoint).frame(width: 315)
          }
          LabeledContent("API key") {
            SecureField("Optional · blank keeps saved key", text: $key).frame(width: 245)
            Button("Forget") {
              do {
                try KeyStore.save(profile.keyID, key: "")
                key = ""
                info = "Key removed."
              } catch { info = error.localizedDescription }
            }
          }
        }
        HStack {
          Text("Model")
          Spacer()
          TextField(
            source.network
              ? "Model ID"
              : (source == .opencode ? "provider/model or CLI default" : "CLI default"),
            text: $profile.model
          ).frame(width: source.network ? 205 : 315)
          if source.network {
            if choices.isEmpty {
              Button("Find models") { run(list: true) }.disabled(pending)
            } else {
              Menu("Choose") {
                ForEach(choices, id: \.self) { name in Button(name) { profile.model = name } }
              }.frame(width: 100)
            }
          }
        }
        if source == .codex || source == .claude {
          Toggle("Include a primary display screenshot with every step", isOn: $profile.vision)
          if profile.vision {
            Text("Sends other visible apps to this AI. Requires Screen Recording.").font(.caption)
              .foregroundStyle(.secondary)
          }
        }
      }
      Spacer()
      if !info.isEmpty { Text(info).font(.callout).textSelection(.enabled).lineLimit(3) }
      Divider()
      HStack {
        if source != .device {
          Button(role: .destructive) {
            confirm = true
          } label: {
            Image(systemName: "trash")
          }.help("Remove profile")
        }
        Button("Test connection") { run(list: false) }.disabled(pending)
        if pending { ProgressView().controlSize(.small) }
        Spacer()
        Button("Save & use") {
          do {
            try save()
            models.select(profile.id)
            info = "Ready for the next request."
          } catch { info = error.localizedDescription }
        }.buttonStyle(.borderedProminent).disabled(pending)
      }
    }.padding(26).frame(maxWidth: .infinity, alignment: .leading)
      .onChange(of: profile.endpoint) { _, _ in
        choices = []
        key = ""
      }
      .alert("Remove this AI profile?", isPresented: $confirm) {
        Button("Cancel", role: .cancel) {}
        Button("Remove", role: .destructive) {
          do {
            if source.network, let old = models.all.first(where: { $0.id == profile.id }) {
              try KeyStore.save(old.keyID, key: "")
            }
            remove()
          } catch { info = error.localizedDescription }
        }
      }
  }

  func save() throws {
    guard let i = models.all.firstIndex(where: { $0.id == profile.id }) else { return }
    if source.network {
      _ = try profile.base()
      if !key.isEmpty {
        try KeyStore.save(profile.keyID, key: key)
        key = ""
      }
      if models.all[i].keyID != profile.keyID { try KeyStore.save(models.all[i].keyID, key: "") }
    }
    models.all[i] = profile
    models.persist()
  }

  func run(list: Bool) {
    pending = true
    info = ""
    Task { @MainActor in
      defer { pending = false }
      do {
        try save()
        if list {
          choices = try await profile.models()
          info =
            choices.isEmpty
            ? "No models found. Install a model or enter its ID." : "Choose a model, then save."
        } else {
          var test = profile
          test.vision = false
          let _ = try await Planner.next(
            query: "Reply with the word Ready using answer.", history: [], app: "Test",
            controls: [], profile: test)
          info = "Connected. Received a valid action."
        }
      } catch { info = error.localizedDescription }
    }
  }
}
