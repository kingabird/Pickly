import Foundation
import Testing
@testable import Pickly

struct SearchDestinationTests {
    @Test func googleUsesPercentEncodedQuery() throws {
        let url = try #require(SearchDestination.google.url(for: "hello world"))
        #expect(url.absoluteString.contains("hello%20world"))
    }

    @Test func githubPreservesCodeAndUnicodeAsOneQuery() throws {
        let query = "C++ 中文 & Swift #1"
        let url = try #require(SearchDestination.github.url(for: query))
        let parts = try #require(URLComponents(url: url, resolvingAgainstBaseURL: false))
        #expect(parts.scheme == "https")
        #expect(parts.host == "github.com")
        #expect(parts.path == "/search")
        #expect(parts.queryItems == [URLQueryItem(name: "q", value: query)])
        #expect(parts.percentEncodedQuery?.contains("C%2B%2B") == true)
    }

    @Test func youtubeAndWikipediaUseTheirSearchParameters() throws {
        let youtube = try #require(SearchDestination.youtube.url(for: "lofi beats"))
        let wikipedia = try #require(SearchDestination.wikipedia.url(for: "Ada Lovelace"))
        #expect(youtube.query?.contains("search_query=lofi%20beats") == true)
        #expect(wikipedia.query?.contains("search=Ada%20Lovelace") == true)
    }
}

extension SearchDestinationTests {
    @Test func allSearchesPreserveSpecialCharacters() throws {
        let text = "C++ & Swift?# %2B/中文🙂\nA+B"
        let sites = SearchDestination.builtIns + CustomSearch.presets.map(SearchDestination.custom)
        for site in sites {
            let url = try #require(site.url(for: text))
            let parts = try #require(URLComponents(url: url, resolvingAgainstBaseURL: false))
            #expect(parts.scheme == "https")
            #expect(parts.fragment == nil)
            #expect(parts.queryItems?.filter { $0.value == text }.count == 1)
            #expect(parts.percentEncodedQuery?.contains("C%2B%2B") == true)
        }
    }

    @Test func pathTemplatesKeepTheHostAndExistingEncoding() throws {
        let template = try #require(SearchTemplate("https://docs.example.org/find/{query}?type=a%20b"))
        let url = try #require(template.url(for: "a/b?# +%"))
        #expect(url.absoluteString == "https://docs.example.org/find/a%2Fb%3F%23%20%2B%25?type=a%20b")
        #expect(template.url(for: "  ") == nil)
    }

    @Test(arguments: [
        "file:///tmp/{query}", "javascript:{query}", "http://example.org?q={query}",
        "https://{query}.example.org/search", "https://example.org:{query}/", "https://example.org/empty",
        "https://user:secret@example.org/?q={query}", "https:///path?q={query}",
        "https://example.org/?q={query}&q={query}", "https://example.org:99999/?q={query}",
        "https://example.org/?q={query} {word}", "https://example.org/%xy?q={query}"
    ])
    func invalidTemplatesAreRejected(template: String) {
        #expect(SearchTemplate(template) == nil)
    }
}
