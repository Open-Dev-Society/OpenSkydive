import AppKit

extension Session {
  func openVideoInYouTube(_ title: String, browser: String, profile: Profile) async throws -> String? {
    let noMatch = "Searched YouTube for “\(title)”. I left the results open."
    guard let search = Intent.search(title, site: "YouTube") else { return nil }
    if targetsConnectedBrowser {
      let (host, _) = try await web.snapshot()
      guard let origin = URL(string: "https://" + host), ForegroundIntent.isYouTube(origin)
      else { return nil }
      guard try await approveVideoSearch(title) else { return "Cancelled." }
      guard web.connected else { throw Problem("The connected browser closed before I could search.") }
      inspection.interpret("Find “\(title)” in the active YouTube tab")
      let searchStep = inspection.start("Search YouTube")
      try await web.open(search, current: true)
      inspection.mark(searchStep, .verified)
      guard web.connected else { return noMatch }
      let (resultsHost, controls) = try await web.snapshot()
      guard let origin = URL(string: "https://" + resultsHost), ForegroundIntent.isYouTube(origin),
        let result = try await chooseYouTubeVideo(
          title, candidates: controls.indices.filter { controls[$0].video },
          controls: controls, profile: profile),
        web.connected
      else { return noMatch }
      let openStep = inspection.start("Open " + controls[result].name)
      try await web.perform(Step(kind: .click, target: result + 1, value: ""), controls)
      inspection.mark(openStep, .sent)
      return "Opened a matching video on YouTube."
    }
    let target = destination
    try await waitForDestination(target)
    guard permissions.ready, let app = destinationApp,
      let window = target?.window ?? Native.window(app.processIdentifier),
      let original = await BrowserTabs.pageURL(in: window, browser: browser),
      ForegroundIntent.isYouTube(original)
    else { return nil }
    let pid = app.processIdentifier
    inspection.interpret("Find “\(title)” in the active YouTube tab")
    guard try await approveVideoSearch(title) else { return "Cancelled." }
    try await waitForDestination(target)
    guard target?.window == window,
      await BrowserTabs.pageURL(in: window, browser: browser) == original
    else { throw Problem("The YouTube tab changed before I could search.") }
    let searchStep = inspection.start("Search YouTube in " + browser)
    status = "Searching YouTube"
    func navigate(_ link: URL) async throws {
      try await waitForDestination(target, foreground: true)
      try Native.verify(pid)
      if browser == "Vivaldi", try await Native.openInVivaldiTab(link, app: app) { return }
      _ = try await Desktop.navigate(link, in: browser)
    }
    try await navigate(search)
    inspection.mark(searchStep, .sent)
    // Match a title only in the results for this query. A user switching
    // to another tab ends the search without another action.
    for delay in [80, 150, 270, 430, 650, 850] {
      try await Task.sleep(for: .milliseconds(delay))
      try await waitForDestination(target)
      guard let currentWindow = target?.window ?? Native.window(pid),
        let page = await BrowserTabs.pageURL(in: currentWindow, browser: browser),
        ForegroundIntent.isYouTube(page)
      else { continue }
      guard page.path == "/results",
        URLComponents(url: page, resolvingAgainstBaseURL: false)?.queryItems?
          .contains(URLQueryItem(name: "search_query", value: title)) == true
      else { continue }
      inspection.mark(searchStep, .verified)
      let controls = try await Native.tree(pid)
      let links = controls.enumerated().compactMap { index, item -> (index: Int, url: URL, id: String)? in
        guard item.inBrowserPage, item.video, item.visible == true,
          let node = item.native, let link: URL = Native.attr(node, kAXURLAttribute),
          let id = ForegroundIntent.youtubeVideoID(link)
        else { return nil }
        return (index, link, id)
      }
      guard !links.isEmpty else { continue }
      if let result = try await chooseYouTubeVideo(
        title, candidates: links.map(\.index), controls: controls, profile: profile),
        let match = links.first(where: { $0.index == result })
      {
        try await waitForDestination(target)
        guard target?.window == currentWindow,
          await BrowserTabs.pageURL(in: currentWindow, browser: browser) == page
        else { return noMatch }
        let openStep = inspection.start("Open a video matching “" + title + "”")
        status = "Opening the video"
        try await navigate(match.url)
        inspection.mark(openStep, .sent)
        for pause in [45, 95, 180, 350, 650] {
          try await Task.sleep(for: .milliseconds(pause))
          try await waitForDestination(target)
          if let openedWindow = target?.window ?? Native.window(pid),
            let url = await BrowserTabs.pageURL(in: openedWindow, browser: browser),
            ForegroundIntent.youtubeVideoID(url) == match.id
          {
            inspection.mark(openStep, .verified)
            return "Opened a matching video on YouTube."
          }
        }
        return "I requested the matching YouTube video. Check whether it loaded."
      }
      return noMatch
    }
    return "I requested YouTube results for “\(title)”. Check whether they loaded."
  }

  private func chooseYouTubeVideo(
    _ title: String, candidates: [Int], controls: [Control], profile: Profile
  ) async throws -> Int? {
    let visible = candidates.filter {
      let item = controls[$0]
      return item.role == "link" && item.visible == true && item.enabled && !item.name.isEmpty
    }
    if let exact = visible.first(where: {
      ForegroundIntent.videoTitleMatches(controls[$0].name, requested: title)
    }) { return exact }
    let words = title.lowercased().split(whereSeparator: { !$0.isLetter && !$0.isNumber })
      .filter { $0.count > 3 }
    let relevant = visible.filter { index in
      words.contains(where: { controls[index].name.contains($0) })
    }.prefix(10)
    guard !relevant.isEmpty else { return nil }
    let step = inspection.start("Compare the visible YouTube results", source: "AI planner")
    status = "Choosing a matching video"
    var textProfile = profile
    textProfile.vision = false
    do {
      let selection = try await Planner.next(
        query: "Choose a YouTube video for the title or topic “\(title)”. Match the actual subject, not only a word in common. Return click for one relevant video, or answer if no result is a good match.",
        history: [], app: "YouTube", controls: relevant.map { controls[$0] }, profile: textProfile)
      let index = selection.kind == .click ? Array(relevant)[safe: selection.target - 1] : nil
      inspection.mark(step, index == nil ? .stopped : .verified)
      return index
    } catch {
      try Task.checkCancellation()
      inspection.mark(step, .stopped)
      return nil
    }
  }

  private func approveVideoSearch(_ title: String) async throws -> Bool {
    if !strictReview { return true }
    status = "Review"
    review = "Find and open a matching YouTube video for “\(title)”"
    let allowed = await withCheckedContinuation { authorization = $0 }
    try Task.checkCancellation()
    return allowed
  }
}
