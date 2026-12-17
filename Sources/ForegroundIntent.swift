import Foundation

// A short destination spoken inside an app usually refers to that app's UI.
enum ForegroundIntent {
  private static let sections: Set<String> = [
    "home", "inbox", "notifications", "messages", "explore", "library", "profile",
    "feed", "following", "bookmarks", "activity",
  ]

  static func label(_ raw: String) -> String? {
    let query = Intent.clean(raw).lowercased()
    let name = Intent.strip(
      query,
      #"^(?:go(?: back)?(?: to)?|take me(?: back)? to|navigate to|switch to|open|show(?: me)?|select|choose)\s+(?:(?:the|my)\s+)?"#)
    let label = Intent.strip(name, #"\s+(?:page|tab|section|link)$"#)
    return sections.contains(label) ? label : nil
  }

  static func browserHistoryKey(_ raw: String, browser: String) -> String? {
    let text = Intent.clean(raw).lowercased()
    let back = ["back", "go back", "previous page", "go to the previous page"]
    let forward = ["forward", "go forward", "next page", "go to the next page"]
    if ["Vivaldi", "Google Chrome", "Safari", "Brave Browser", "Microsoft Edge"].contains(browser) {
      if back.contains(text) { return "cmd+[" }
      if forward.contains(text) { return "cmd+]" }
    }
    return nil
  }

  static func home(on page: URL, for query: String) -> URL? {
    guard label(query) == "home",
      ["x.com", "www.x.com", "twitter.com", "www.twitter.com"].contains(page.host?.lowercased() ?? ""),
      page.scheme == "https", page.user == nil, page.password == nil
    else { return nil }
    return URL(string: "https://x.com/home")
  }

  static func isYouTube(_ url: URL) -> Bool {
    url.scheme == "https" && url.user == nil && url.password == nil && url.port == nil
      && ["youtube.com", "www.youtube.com", "m.youtube.com"].contains(url.host?.lowercased() ?? "")
  }

  static func videoTitle(_ query: String) -> String? {
    guard let title = Intent.group(
      Intent.clean(query),
      #"^(?:open|play|watch|find|show me|put on) (?:(?:the|a) )?(.+?) video(?: (?:here|(?:on|in) you ?tube))?$"#
    )?.first?.trimmingCharacters(in: CharacterSet(charactersIn: " \"“”")),
      !title.isEmpty, title.utf8.count <= 300, !title.contains(where: \.isNewline),
      title.range(of: #"(?i)\b(?:first|second|last|next|previous|best|this|that|visible|from the screen|and then)\b"#,
        options: .regularExpression) == nil
    else { return nil }
    return title
  }

  static func youtubeVideoID(_ link: URL) -> String? {
    guard isYouTube(link) else { return nil }
    let id = link.path == "/watch"
      ? URLComponents(url: link, resolvingAgainstBaseURL: false)?.queryItems?
        .first(where: { $0.name == "v" })?.value
      : (link.path.hasPrefix("/shorts/") ? link.lastPathComponent : nil)
    guard let id, Intent.group(id, #"^[A-Za-z0-9_-]{11}$"#) != nil else { return nil }
    return id
  }

  static func videoTitleMatches(_ title: String, requested: String) -> Bool {
    let query = Intent.key(requested)
    return query.count >= 5 && Intent.key(title).contains(query)
  }

  static func isFollowUp(_ raw: String) -> Bool {
    Intent.group(
      Intent.clean(raw),
      #"^(?:explain (?:that|it)(?: again| more| in more detail)?|tell me more(?: about (?:that|it))?|what did (?:i just ask|you just say|we do last time)|what (?:were we|did we) (?:talking|talk) about(?: last time)?|summarize (?:our|this) conversation|continue (?:your answer|explaining))(?:\s*[.!?])?$"#
    ) != nil
  }

  static func refersToPast(_ query: String) -> Bool {
    Intent.group(query, #"\b(?:last time|previous conversation|same as before|as usual)\b"#) != nil
  }
}
