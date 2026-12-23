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
        #expect(result == .available("0.10.0", page: URL(string:"https://github.com/example/Pickly/releases/tag/v0.10.0")!, download: nil))
    }

    @Test func onlyOffersMatchingUniversalInstallerFromConfiguredRepository() async throws {
        let checker = try #require(GitHubUpdates(repository: "kingabird/Pickly", version: "0.9.3"))
        let page = URL(string: "https://github.com/kingabird/Pickly/releases/tag/v0.9.4")!
        let dmg = "Pickly-0.9.4-1-universal.dmg"
        let download = URL(string: "https://github.com/kingabird/Pickly/releases/download/v0.9.4/\(dmg)")!
        for (names, expected) in [
            ([dmg + ".sha256", dmg], download as URL?),
            (["Pickly-0.9.4-1-arm64.dmg", "Pickly-0.9.3-1-universal.dmg", dmg + ".sha256"], nil),
            (["Pickly-0.9.4-../1-universal.dmg", "Pickly-0.9.4-0-universal.dmg"], nil),
            ([dmg, "Pickly-0.9.4-2-universal.dmg"], nil)
        ] {
            let result = await checker.check { request in
                let assets = names.map { ["name": $0, "browser_download_url": "https://example.org/unsafe"] }
                let data = try JSONSerialization.data(withJSONObject: [
                    "tag_name": "v0.9.4", "draft": false, "prerelease": false, "assets": assets
                ])
                return (data, HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!)
            }
            #expect(result == .available("0.9.4", page: page, download: expected))
        }
    }

    @Test func failuresAndInvalidTagsDoNotClaimUpToDate() async throws {
        let checker = try #require(GitHubUpdates(repository: "example/Pickly", version: "1.0"))
        let offline = await checker.check { _ in throw URLError(.notConnectedToInternet) }
        #expect(offline == .unavailable)
        for (tag, code, preview, expected) in [
            ("v1.0.0", 200, false, GitHubUpdates.Status.upToDate), ("0.9.9", 200, false, .upToDate),
            ("v1.1.0", 404, false, .noRelease), ("v1.1.0", 200, true, .unavailable),
            ("v1.1.0", 403, false, .unavailable), ("v1.1.0", 500, false, .unavailable),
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
