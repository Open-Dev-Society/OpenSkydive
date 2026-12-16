import SwiftUI

struct MemorySettings: View {
  @ObservedObject var memory: PersonalMemory
  @State private var editing = false
  @State private var original: String?
  @State private var label = ""
  @State private var value = ""
  @State private var problem = ""
  @State private var confirm = false
  @State private var vocabularyOpen = false
  @State private var heard = ""
  @State private var intended = ""

  private func setting(_ key: WritableKeyPath<PersonalMemory.State, Bool>) -> Binding<Bool> {
    Binding(
      get: { memory.state[keyPath: key] },
      set: { new in
        memory.change { $0[keyPath: key] = new }
      })
  }

  private func edit(_ item: PersonalMemory.Entry?) {
    original = item?.id
    label = item?.preference == nil ? item?.name ?? "" : ""
    value = item?.preference ?? item?.destinations.joined(separator: " then ") ?? ""
    problem = ""
    editing = true
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 12) {
      HStack {
        Text("Memory").font(.title2.bold())
        Spacer()
        Button("Voice corrections…") {
          problem = ""
          vocabularyOpen = true
        }
        Button("Add…") { edit(nil) }.buttonStyle(.borderedProminent)
      }
      Text(
        "Saved on this Mac. Type or say “Remember my dashboard is localhost:3000”, then “Open my dashboard”."
      )
      .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
      Toggle(
        "Save direct statements like “I prefer short replies”",
        isOn: Binding(
          get: { memory.state.autoSave != false },
          set: { new in memory.change { $0.autoSave = new } }))
      Toggle("Learn which apps I open together", isOn: setting(\.learn))
      Text(
        "Counts pairs of app launches you request within three minutes. Ask “What do I usually open next?” after repeating a pair twice."
      )
      .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
      Toggle(
        "Include saved preferences with external AI requests", isOn: setting(\.sharePreferences))
      Toggle(
        "Include running app names and window counts with external AI", isOn: setting(\.shareApps))
      Text(
        "The on-device planner can use both. These switches don’t grant additional macOS permissions."
      )
      .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
      if !memory.issue.isEmpty { Text(memory.issue).foregroundStyle(.orange) }
      ScrollView {
        VStack(alignment: .leading, spacing: 14) {
          if memory.state.entries.isEmpty && memory.state.pairs.isEmpty {
            Text("No memories yet").foregroundStyle(.secondary)
          }
          ForEach(memory.state.entries) { item in
            HStack {
              VStack(alignment: .leading) {
                Text(item.preference == nil ? item.name : "Preference").font(.headline)
                Text(item.detail).foregroundStyle(.secondary).lineLimit(2)
              }
              Spacer()
              Button("Edit") { edit(item) }
              Button {
                memory.change { $0.entries.removeAll { $0.id == item.id } }
              } label: {
                Image(systemName: "trash")
              }.accessibilityLabel("Forget entry")
            }
          }
          ForEach(memory.state.pairs) { pair in
            HStack {
              Text(pair.from + " → " + pair.to)
              Spacer()
              Text("×\(pair.count)").foregroundStyle(.secondary)
              Button {
                memory.change { $0.pairs.removeAll { $0.id == pair.id } }
              } label: {
                Image(systemName: "trash")
              }.accessibilityLabel("Forget app pair")
            }
          }
        }.padding(12).frame(maxWidth: .infinity, alignment: .leading)
      }.frame(maxWidth: .infinity, maxHeight: .infinity).background(
        .quaternary, in: RoundedRectangle(cornerRadius: 10))
      HStack {
        Text("Don’t store passwords or private keys.").font(.caption).foregroundStyle(.secondary)
        Spacer()
        Button("Clear memory…", role: .destructive) { confirm = true }
          .disabled(
            memory.state.entries.isEmpty && memory.state.pairs.isEmpty && memory.vocabulary.isEmpty)
      }
    }.padding(20).frame(maxWidth: .infinity, maxHeight: .infinity)
      .confirmationDialog(
        "Delete all memories, app pairs and voice corrections on this Mac?", isPresented: $confirm
      ) {
        Button("Clear memory", role: .destructive) { memory.clear() }
      }
      .sheet(isPresented: $vocabularyOpen) {
        VStack(alignment: .leading, spacing: 14) {
          Text("Voice corrections").font(.title2.bold())
          Text("Teach OpenSkydive how to spell names in spoken commands. Saved only on this Mac.")
            .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
          HStack {
            TextField("Heard, e.g. Tare", text: $heard)
            Image(systemName: "arrow.right")
            TextField("Use, e.g. Taare", text: $intended)
            Button("Save") {
              do {
                try memory.teach(heard, intended)
                heard = ""
                intended = ""
                problem = ""
              } catch { problem = error.localizedDescription }
            }.keyboardShortcut(.defaultAction).disabled(heard.isEmpty || intended.isEmpty)
          }
          if !problem.isEmpty { Text(problem).foregroundStyle(.orange) }
          List(memory.vocabulary.keys.sorted(), id: \.self) { key in
            HStack {
              Text(key)
              Image(systemName: "arrow.right").foregroundStyle(.secondary)
              Text(memory.vocabulary[key] ?? "").bold()
              Spacer()
              Button("Edit") {
                heard = key
                intended = memory.vocabulary[key] ?? ""
              }
              Button {
                memory.change { $0.vocabulary?[key] = nil }
              } label: {
                Image(systemName: "trash")
              }.accessibilityLabel("Remove correction")
            }.buttonStyle(.borderless)
          }.frame(height: 166)
          HStack {
            Spacer()
            Button("Done") { vocabularyOpen = false }.keyboardShortcut(.cancelAction)
          }
        }.padding(24).frame(width: 490)
      }
      .sheet(isPresented: $editing) {
        VStack(alignment: .leading, spacing: 12) {
          Text(original == nil ? "New memory" : "Edit memory").font(.title2.bold())
          TextField("Name, such as work setup", text: $label)
          TextField("Preference, app or address", text: $value, axis: .vertical).lineLimit(2...5)
          Text(
            "Leave the name blank for a preference. For a setup, name it and separate apps or websites with “then”."
          ).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
          if !problem.isEmpty { Text(problem).foregroundStyle(.orange) }
          HStack {
            Spacer()
            Button("Cancel") { editing = false }.keyboardShortcut(.cancelAction)
            Button("Save") {
              do {
                try memory.save(name: label, value: value, replacing: original)
                editing = false
              } catch { problem = error.localizedDescription }
            }.keyboardShortcut(.defaultAction)
          }
        }.padding(24).frame(width: 400)
      }
  }
}
