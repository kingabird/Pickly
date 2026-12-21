import Foundation
import Testing
@testable import Pickly

struct WebLinkTests {
    @Test func opensWholeLinksWithoutChangingTheDestination() {
        let url = "https://example.com/a%20b?q=hello+world&n=2#part"
        #expect(WebLink.url(for: " \n\(url) \t")?.absoluteString == url)
        #expect(WebLink.url(for: "http://localhost:8080/path")?.absoluteString == "http://localhost:8080/path")
        #expect(WebLink.url(for: "www.example.com")?.absoluteString == "https://www.example.com")
        #expect(WebLink.url(for: "example.org/中文")?.path == "/中文")
    }

    @Test(arguments: [
        "", "plain text", "read https://example.com", "example.com\nexample.org",
        "https://example.com/a b", "file:///tmp/a", "mailto:dev@example.org", "dev@example.org",
        "javascript:alert(1)", "custom://example.com", "https://", "http:///example.com",
        "https://example.org@evil.example.com", "https://example.com:70000"
    ])
    func ignoresOtherSelections(_ text: String) {
        #expect(WebLink.url(for: text) == nil)
    }
}
