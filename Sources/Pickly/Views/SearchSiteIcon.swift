import SwiftUI
import CoreImage

/// Search icons are loaded once from disk. No selection or URL is sent to a favicon service.
@MainActor
enum SearchSiteIcon {
    private static let images = load(from: Bundle.main.resourceURL?.appendingPathComponent("DevelopmentIcons/SearchIcons"))

    static func load(from directory: URL?) -> [String: NSImage] {
        guard let directory, FileManager.default.fileExists(atPath: directory.path) else { return [:] }
        var result = [String: NSImage]()
        let context = CIContext(options: [.useSoftwareRenderer: true])
        for name in CustomSearch.iconNames.values {
            let url = directory.appendingPathComponent(name)
            guard let source = NSImage(contentsOf: url) else { continue }
            let image: NSImage
            if url.pathExtension == "ico" {
                // The red and orange tiles have almost no blue. Use that channel
                // for alpha so the white mark retains its antialiased edges.
                guard let raster = source.cgImage(forProposedRect: nil, context: nil, hints: nil) else { continue }
                let empty = CIVector(x: 0, y: 0, z: 0, w: 0)
                let mask = CIImage(cgImage: raster).applyingFilter("CIColorMatrix", parameters: [
                    "inputRVector": empty, "inputGVector": empty, "inputBVector": empty,
                    "inputAVector": CIVector(x: 0, y: 0, z: 1, w: 0)
                ])
                guard let rendered = context.createCGImage(mask, from: mask.extent) else { continue }
                image = NSImage(cgImage: rendered, size: source.size)
            } else {
                image = source
            }
            image.size = CGSize(width: 16, height: 16)
            image.isTemplate = true
            result[name] = image
        }
        return result
    }

    static func image(for site: CustomSearch) -> NSImage? {
        guard let name = site.websiteIconName else { return nil }
        return images[name]
    }
}
