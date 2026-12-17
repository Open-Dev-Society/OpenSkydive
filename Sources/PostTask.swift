import AppKit

struct PostTask {
  let topic: String
  let search: URL?
  let browser: String?
  let connected: Bool

  static func parse(_ request: String) -> PostTask? {
    let q = Intent.clean(request)
    let text = Intent.strip(q, #"\s+in (?:the )?connected (?:window|vivaldi)$"#)
    guard
      let parts = Intent.group(
        text,
        #"^(.*?)\blike (?:the )?first (?:visible )?(?:post|tweet) (?:about|on|mentioning|related to|that mentions) (.+)$"#
      ),
      parts[0].isEmpty
        || parts[0].range(
          of: #"(?:\b(?:and|then)|[,.;])\s*$"#, options: [.regularExpression, .caseInsensitive])
          != nil,
      parts[0].isEmpty
        || parts[0].range(
          of: #"^(open|launch|go to|scroll|search|find|visit)\b"#,
          options: [.regularExpression, .caseInsensitive]) != nil,
      text.range(
        of: #"\b(?:don.?t|not|never|avoid|unless|except|if|without|instead|unlike)\b"#,
        options: [.regularExpression, .caseInsensitive]) == nil,
      parts[1].count <= 90,
      parts[1].range(of: #"\b(?:then|and|or)\b"#, options: [.regularExpression, .caseInsensitive])
        == nil
    else { return nil }
    let topic = parts[1].trimmingCharacters(in: CharacterSet(charactersIn: "\"“” "))
    guard !topic.isEmpty else { return nil }
    let x =
      parts[0].range(
        of: #"\b(?:twitter|x(?:\s*\.?\s*com| dot com)?)\b"#,
        options: [.regularExpression, .caseInsensitive]) != nil
    var url = URLComponents(string: "https://x.com/search")!
    url.queryItems = [
      URLQueryItem(name: "q", value: topic), URLQueryItem(name: "src", value: "typed_query"),
    ]
    return PostTask(
      topic: topic, search: x ? url.url : nil, browser: Intent.namedBrowser(in: parts[0]),
      connected: q != text)
  }

  func correctPage(_ item: Control) -> Bool {
    guard search != nil else { return true }
    guard let url = item.pageURL, url.scheme == "https",
      ["x.com", "www.x.com"].contains(url.host ?? ""),
      url.path == "/search",
      let query = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first(
        where: { $0.name == "q" })?.value
    else { return false }
    return query.replacingOccurrences(of: "+", with: " ") == topic || query == topic
  }

  func matching(_ controls: [Control]) -> Control? {
    controls.first { item in
      guard item.visible == true, item.isReaction, correctPage(item),
        let text = item.post, !text.isEmpty,
        text.range(of: #"(?im)^(promoted|sponsored|ad)$"#, options: .regularExpression) == nil
      else { return false }
      return text.range(
        of: #"(?i)(?<![\p{L}\p{N}])"# + NSRegularExpression.escapedPattern(for: topic)
          + #"(?![\p{L}\p{N}])"#, options: .regularExpression) != nil
    }
  }
}

extension Control {
  var isReaction: Bool {
    ["button", "checkbox", "togglebutton"].contains(role)
      && name.range(
        of:
          #"^(?:[0-9.,km]+ likes?[,.\s]+)?(?:like|unlike)(?: (?:this )?(?:post|reel|video))?(?:[,. ]+[0-9.,km]+(?: likes?)?)?$"#,
        options: .regularExpression) != nil
  }
  var alreadyLiked: Bool { selected || name.contains("unlike") }
}

extension Session {
  func postTask(_ plan: PostTask) async throws -> String {
    let managed = web.connected && (targetsConnectedBrowser || plan.connected)
    if plan.connected && !managed { throw Problem("The connected window is closed.") }
    if let url = plan.search {
      status = "Finding posts"
      lastWebsite = url
      if managed {
        try await web.open(url)
      } else {
        let used = try await Desktop.navigate(url, in: plan.browser ?? preferredBrowser)
        preferredBrowser = used
        for _ in 0..<40 {
          if NSWorkspace.shared.frontmostApplication?.localizedName == used { break }
          try await Task.sleep(for: .milliseconds(30))
        }
        guard let app = NSWorkspace.shared.frontmostApplication, app.localizedName == used else {
          throw Problem("The requested browser didn’t come forward.")
        }
        try followLaunchedApp(app.processIdentifier)
      }
    }
    guard let front = destinationApp,
      managed || Intent.browser(front.localizedName ?? "") != nil
    else {
      throw Problem("Open the feed in a browser first.")
    }
    let pid = front.processIdentifier
    let destination = self.destination
    if !managed {
      await destination?.pinTab()
      try await waitForDestination(destination)
    }
    let root = AXUIElementCreateApplication(pid)
    if !managed {
      guard permissions.ready else { throw Problem(Native.access) }
      if front.bundleIdentifier == "com.vivaldi.Vivaldi" {
        _ = AXUIElementSetAttributeValue(root, "AXManualAccessibility" as CFString, kCFBooleanTrue)
      }
    }
    let window = managed ? nil : destination?.window ?? Native.window(pid)
    func checkTarget(foreground: Bool = false) async throws {
      try Task.checkCancellation()
      guard !managed else { return }
      try await waitForDestination(destination, foreground: foreground)
      if foreground { try Native.verify(pid) }
    }
    func read() async throws -> [Control] {
      try await checkTarget()
      if managed { return try await web.snapshot(posts: true).1 }
      let tree = try await Native.tree(pid, window: window, posts: true)
      if plan.search != nil || tree.contains(where: { $0.post != nil }) { return tree }
      guard destination?.acceptsForegroundInput != false,
        let area = window.flatMap({ Native.frame($0) })
      else { return tree }
      var fallback = try await Desktop.observe(front.localizedName ?? "Vivaldi")
      for i in fallback.indices {
        fallback[i].visible = fallback[i].point.map { area.contains($0) } ?? false
      }
      return fallback
    }
    var scrolled = 0
    var feedPage: URL?
    var waiting = 0
    while true {
      status = "Looking for " + plan.topic
      let items = try await read()
      let page = items.first { $0.post != nil && plan.correctPage($0) }?.pageURL
      if let feedPage, let page, page != feedPage { throw Problem("The feed changed. I stopped.") }
      if feedPage == nil { feedPage = page }
      if let target = plan.matching(items) {
        if target.alreadyLiked { return "The first matching post is already liked." }
        guard let context = target.post else { throw Problem("Post text unavailable.") }
        if strictReview {
          status = "Review"
          review = "Like this post?\n" + String(context.prefix(220))
          let confirmed = await withCheckedContinuation { authorization = $0 }
          try Task.checkCancellation()
          guard confirmed else { return "Cancelled." }
        }
        status = "Liking matching post"
        if let point = target.point { marker(point, "Like") }
        defer { marker(nil, "done") }
        await arrive()
        try await checkTarget(foreground: true)
        let refreshed = try await read()
        guard let item = plan.matching(refreshed), item.post == context,
          item.pageURL == target.pageURL, !item.alreadyLiked
        else {
          throw Problem("The matching post changed. No Like was sent.")
        }
        try await checkTarget(foreground: true)
        let click = Step(kind: .click, target: 1, value: "")
        if managed {
          try await web.perform(click, [item], like: true)
        } else if let element = item.native {
          try Native.act(click, element: element, pid: pid)
        } else if let point = item.point {
          try Native.pointer(click, at: point, pid: pid)
        } else {
          throw Problem("No accessible Like button.")
        }
        for _ in 0..<4 {
          try await Task.sleep(for: .milliseconds(110))
          guard let after = try? await read() else {
            try Task.checkCancellation()
            break
          }
          if let updated = plan.matching(after), updated.alreadyLiked,
            updated.post == context, updated.pageURL == item.pageURL
          {
            return "Liked the first matching post about " + plan.topic + "."
          }
        }
        return "I clicked Like once but couldn’t verify the change. I won’t click again."
      }
      if scrolled == 0
        && !items.contains(where: { $0.post != nil && $0.isReaction && plan.correctPage($0) })
        && waiting < 6
      {
        waiting += 1
        try await Task.sleep(for: .milliseconds(350))
        continue
      }
      guard scrolled < 5,
        scrolled > 0 || items.contains(where: { $0.post != nil && plan.correctPage($0) })
      else {
        return "I couldn’t verify a matching post about " + plan.topic + ". Nothing was liked."
      }
      status = "Scanning posts"
      if managed {
        try await web.scroll("down", reel: false)
      } else {
        try await checkTarget(foreground: true)
        guard try await quickInput("scroll down") != nil else {
          throw Problem("Couldn’t reach the feed to scroll.")
        }
      }
      scrolled += 1
      try await Task.sleep(for: .milliseconds(250))
    }
  }
}
