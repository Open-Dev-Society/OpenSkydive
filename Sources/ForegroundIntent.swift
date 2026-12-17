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
