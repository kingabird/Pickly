import Foundation
import Testing
@testable import Pickly

struct GitHubUpdatesTests {
    @Test(arguments: ["", "owner", "../repo", "owner/..", "evil.org/a/b", "owner/repo?query=1", "https://github.com/user/repo"])
    func disabledWithoutValidRepository(repository: String) {
        #expect(GitHubUpdates(repository: repository, version: "1.0.0") == nil)
    }

    @Test func checksStableVersionAndBuildsTrustedLink() async throws {
        let checker = try #require(GitHubUpdates(repository: "example/Pickly", version: "0.9.1"))
        let result = await checker.check { request in
            let url = try #require(request.url)
            #expect(url.absoluteString == "https://api.github.com/repos/example/Pickly/releases/latest")
            #expect(request.value(forHTTPHeaderField: "User-Agent") == "Pickly")
            #expect(request.httpBody == nil)
            let data = Data(#"{"tag_name":"v0.10.0","draft":false,"prerelease":false,"html_url":"https://example.org/"}"#.utf8)
            return (data, HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!)
        }
        #expect(result == .available("0.10.0", URL(string:"https://github.com/example/Pickly/releases/tag/v0.10.0")!))
    }

    @Test func failuresAndInvalidTagsDoNotClaimUpToDate() async throws {
        let checker = try #require(GitHubUpdates(repository: "example/Pickly", version: "1.0"))
        let offline = await checker.check { _ in throw URLError(.notConnectedToInternet) }
        #expect(offline == .unavailable)
        for (tag, code, preview, expected) in [
            ("v1.0.0", 200, false, GitHubUpdates.Status.upToDate), ("0.9.9", 200, false, .upToDate),
            ("v1.1.0", 404, false, .unavailable), ("v1.1.0", 200, true, .unavailable),
            ("v1.1.0-beta", 200, false, .unavailable), ("../other", 200, false, .unavailable)
        ] {
            let status = await checker.check { request in
                let data = try JSONSerialization.data(withJSONObject: ["tag_name":tag, "draft":false, "prerelease":preview])
                return (data, HTTPURLResponse(url: request.url!, statusCode: code, httpVersion: nil, headerFields: nil)!)
            }
            #expect(status == expected)
        }
    }
}
