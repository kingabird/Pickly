import Foundation

struct GitHubUpdates: Sendable {
    enum Status: Equatable {
        case upToDate, noRelease, unavailable
        case available(String, page: URL, download: URL?)
    }

    private let repository: String
    private let current: [Int]
    let releasesURL: URL

    init?(repository: String? = Bundle.main.object(forInfoDictionaryKey: "PicklyGitHubRepository") as? String,
          version: String? = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String) {
        guard let repository, let version, let current = Self.numbers(version) else { return nil }
        let parts = repository.split(separator: "/", omittingEmptySubsequences: false)
        guard parts.count == 2, parts.allSatisfy({ part in
            !part.isEmpty && part != "." && part != ".." && part.allSatisfy {
                $0.isASCII && ($0.isLetter || $0.isNumber || "-_.".contains($0))
            }
        }), let releasesURL = URL(string: "https://github.com/\(repository)/releases") else { return nil }
        self.releasesURL = releasesURL
        self.repository = repository
        self.current = current
    }

    private static func numbers(_ version: String) -> [Int]? {
        let parts = version.split(separator: ".", omittingEmptySubsequences: false)
        guard (2...3).contains(parts.count),
              parts.allSatisfy({ !$0.isEmpty && $0.allSatisfy { $0.isASCII && $0.isNumber } }) else { return nil }
        let numbers = parts.compactMap { Int($0) }
        guard numbers.count == parts.count else { return nil }
        return numbers.count == 2 ? numbers + [0] : numbers
    }

    private struct Release: Decodable {
        struct Asset: Decodable {
            let name: String
        }

        let tag_name: String
        let draft: Bool
        let prerelease: Bool
        let assets: [Asset]?

        // Only link a single unambiguous universal DMG. Never follow URLs from the payload.
        func installerName(version: String) -> String? {
            let prefix = "Pickly-\(version)-"
            let suffix = "-universal.dmg"
            let matches = (assets ?? []).filter { asset in
                guard asset.name.hasPrefix(prefix), asset.name.hasSuffix(suffix) else { return false }
                let build = asset.name.dropFirst(prefix.count).dropLast(suffix.count)
                return !build.isEmpty && build.first != "0" && build.allSatisfy { $0.isASCII && $0.isNumber }
            }
            return matches.count == 1 ? matches[0].name : nil
        }
    }

    private static let session = URLSession(configuration: .ephemeral)

    func check(load: @Sendable (URLRequest) async throws -> (Data, URLResponse) = {
        try await session.data(for: $0)
    }) async -> Status {
        guard let endpoint = URL(string: "https://api.github.com/repos/\(repository)/releases/latest") else {
            return .unavailable
        }
        var request = URLRequest(url: endpoint, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 12)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("Pickly", forHTTPHeaderField: "User-Agent")
        guard let (data, response) = try? await load(request),
              let http = response as? HTTPURLResponse else { return .unavailable }
        if http.statusCode == 404 { return .noRelease }
        guard http.statusCode == 200,
              let release = try? JSONDecoder().decode(Release.self, from: data),
              !release.draft, !release.prerelease else { return .unavailable }
        let tag = release.tag_name
        let version = tag.hasPrefix("v") ? String(tag.dropFirst()) : tag
        guard let latest = Self.numbers(version) else { return .unavailable }
        guard current.lexicographicallyPrecedes(latest) else { return .upToDate }
        let page = releasesURL.appending(path: "tag/\(tag)")
        let download = release.installerName(version: version).map {
            releasesURL.appending(path: "download/\(tag)/\($0)")
        }
        return .available(version, page: page, download: download)
    }
}
