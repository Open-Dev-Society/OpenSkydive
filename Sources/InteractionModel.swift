import NaturalLanguage

/// A local semantic ranker, separate from the generative provider. It can only
/// select a visible control. It cannot invent input, keys or new actions.
actor InteractionModel {
  static let shared = InteractionModel()
  private lazy var embedding = NLEmbedding.sentenceEmbedding(for: .english)
  func warmUp() {
    _ = embedding?.vector(for: "show controls")
  }

  private func words(_ s: String) -> Set<String> {
    Set(s.lowercased().split { !$0.isLetter && !$0.isNumber }.map(String.init))
  }
  // Only local, user-owned memory is searched here. A semantic match can
  // display a note, never launch an app or authorize an action.
  func recall(_ topic: String, rows: [String]) -> [String] {
    let query = topic.lowercased()
    let exact = rows.filter { $0.localizedCaseInsensitiveContains(query) }
    if !exact.isEmpty { return Array(exact.prefix(5)) }
    let terms = words(query).subtracting(["my", "a", "the", "of", "me"])
    guard !terms.isEmpty else { return [] }
    let ranked = rows.compactMap { row -> (String, Double)? in
      let common = words(row).intersection(terms)
      let distance = embedding?.distance(between: query, and: row.lowercased()) ?? 2
      guard !common.isEmpty || distance < 0.8 else { return nil }
      return (row, distance - Double(common.count))
    }
    return ranked.sorted { $0.1 < $1.1 }.prefix(3).map { $0.0 }
  }

  func match(_ query: String, in controls: [Control], app: String) -> Step? {
    let q = Intent.clean(query).lowercased()
    let kind: Kind
    let label: String
    if let named = QuickCommand.target(q), [.click, .point].contains(named.kind) {
      kind = named.kind
      label = named.label
    } else if let target = Intent.group(
      q, #"^(?:go to|jump to|take me to|switch to|navigate to) (?:the )?(.+)$"#)?.first
    {
      label = target
      kind = .click
    } else if Intent.group(
      q,
      #"^(?:go (?:back|forward)|(?:play|pause|resume) (?:music|playback|video)|(?:next|previous) (?:song|track))$"#
    ) != nil {
      label = q
      kind = .click
    } else {
      return nil
    }

    let terms = words(label)
    let excluded: Set<String> = [
      "no", "not", "never", "without", "don't", "don", "except", "instead", "and", "then", "or",
      "from", "in", "on", "for", "to", "with", "off", "all", "first", "second", "third", "last",
      "above", "below",
    ]
    guard !terms.isEmpty, terms.count <= 5, terms.isDisjoint(with: excluded), !label.contains("n’t")
    else { return nil }
    // Shortlist by shared meaning-bearing terms. Keep directional words and
    // numbers exact. Opposing buttons can be very close in embedding space.
    let ignored: Set<String> = [
      "go", "please", "button", "tab", "menu", "the", "my", "page", "icon", "control",
    ]
    let required: Set<String> = [
      "next", "previous", "back", "forward", "up", "down", "left", "right", "play", "pause", "stop",
      "resume", "show", "hide", "enable", "disable", "start", "end", "open", "close",
    ]
    let keywords = terms.subtracting(ignored)
    guard !keywords.isEmpty else { return nil }
    let media: Set<String> = ["music", "song", "track", "playback", "audio"]
    var candidates = [(Int, String)]()
    for (index, c) in controls.enumerated() where c.visible == true && c.enabled {
      guard ["button", "link", "tab", "menuitem"].contains(c.role), c.ref.hasPrefix("@"),
        !c.name.isEmpty, c.name.count < 64, !c.isReaction
      else { continue }
      let tokens = words(c.name)
      let content = tokens.subtracting(ignored)
      guard !keywords.isDisjoint(with: content),
        terms.intersection(required) == tokens.intersection(required),
        tokens.isDisjoint(with: excluded),
        terms.filter({ Int($0) != nil }) == tokens.filter({ Int($0) != nil })
      else { continue }
      // Avoid guessing an item from only a common word in a longer title.
      let modifiers = keywords.symmetricDifference(content)
      let transport = keywords.intersection(required)
      guard
        keywords == content
          || (keywords.count <= 2 && content.count <= 2 && !transport.isEmpty
            && (modifiers.isSubset(of: media)
              || modifiers == ["video"] && content == transport))
      else { continue }
      candidates.append((index, c.name))
      if candidates.count > 12 { return nil }
    }
    guard !candidates.isEmpty, let embedding else { return nil }
    var ranked = [(Int, Double)]()
    for (index, name) in candidates {
      if Task.isCancelled { return nil }
      let distance = embedding.distance(between: label, and: name)
      ranked.append((index, distance))
    }
    ranked.sort { $0.1 < $1.1 }
    guard let best = ranked.first, best.1 < 0.90, ranked.count == 1 || ranked[1].1 - best.1 > 0.16
    else { return nil }
    let step = Step(kind: kind, target: best.0 + 1, value: "")
    guard !step.needsReview(in: controls, app: app, strict: false) else { return nil }
    return step
  }
}
