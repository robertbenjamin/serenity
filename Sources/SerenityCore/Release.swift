import Foundation

/// The newest release on GitHub. Its values end up in a script that runs as root, so anything unexpected is refused.
public struct Release: Sendable, Equatable {
    public static let latest = URL(string: "https://api.github.com/repos/robertbenjamin/serenity/releases/latest")!

    public let version: String
    public let package: URL
    public let sha256: String

    private struct Response: Decodable {
        struct Asset: Decodable {
            var name: String
            var digest: String?
            var browser_download_url: URL
        }
        var tag_name: String
        var assets: [Asset]
    }

    /// Nil when the release is not newer than `current`, so an update never goes back to an older version.
    public init?(response: Data, newerThan current: String) throws {
        let response = try JSONDecoder().decode(Response.self, from: response)
        guard let version = response.tag_name.wholeMatch(of: /v([0-9]+(?:\.[0-9]+)*)/)?.1,
              version.compare(current, options: .numeric) == .orderedDescending,
              let asset = response.assets.first(where: { $0.name == "Serenity.pkg" }),
              asset.browser_download_url.scheme == "https",
              let sha256 = asset.digest?.wholeMatch(of: /sha256:([0-9a-f]{64})/)?.1 else { return nil }
        self.version = String(version)
        self.sha256 = String(sha256)
        package = asset.browser_download_url
    }
}
