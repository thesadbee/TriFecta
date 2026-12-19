import Foundation

public enum ReleaseCheck {
  public static func installedVersion(at plist: URL) -> String? {
    guard let info = NSDictionary(contentsOf: plist) else { return nil }
    for key in ["CFBundleShortVersionString", "CFBundleVersion"] {
      if let value = info[key] as? String, !value.isEmpty { return value }
    }
    return nil
  }

  public static func isNewer(current: String, latest: String) -> Bool {
    guard let a = components(current), let b = components(latest) else { return false }
    return a.lexicographicallyPrecedes(b)
  }

  private static func components(_ tag: String) -> [Int]? {
    let version = tag.hasPrefix("v") ? tag.dropFirst() : tag[...]
    let parts = version.split(separator: ".", omittingEmptySubsequences: false)
    guard (2...3).contains(parts.count) else { return nil }
    var numbers = parts.compactMap { Int($0) }
    guard numbers.count == parts.count, numbers.allSatisfy({ $0 >= 0 }) else { return nil }
    if numbers.count == 2 { numbers.append(0) }
    return numbers
  }

  public static func latest(repo: String, session: URLSession = .shared) async throws -> String {
    let api = "https://api.github.com/repos/\(repo)/releases/latest"
    let web = "https://github.com/\(repo)/releases"
    func request(_ url: String) -> URLRequest {
      URLRequest(url: URL(string: url)!, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 10)
    }
    do {
      let (data, response) = try await session.data(for: request(api))
      guard let http = response as? HTTPURLResponse, http.statusCode == 200,
            let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
            let tag = json["tag_name"] as? String, components(tag) != nil else {
        throw URLError(.badServerResponse)
      }
      return tag
    } catch {
      try Task.checkCancellation()
      // GitHub 的网页重定向不占用匿名 API 配额。
      var fallback = request(web + "/latest")
      fallback.httpMethod = "HEAD"
      let (_, response) = try await session.data(for: fallback)
      guard let http = response as? HTTPURLResponse, http.statusCode == 200,
            let url = http.url, url.absoluteString == web + "/tag/" + url.lastPathComponent,
            components(url.lastPathComponent) != nil else { throw error }
      return url.lastPathComponent
    }
  }
}
