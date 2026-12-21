import Combine
import Foundation

@MainActor
final class TranslationWindowState: ObservableObject {
    @Published var isPinned = false
    @Published private(set) var manualSize: CGSize?
    private let defaults: UserDefaults
    private static let sizeKey = "translation.windowSize"
    static let minimumSize = CGSize(width: 420, height: 104)

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        if let values = defaults.array(forKey: Self.sizeKey) as? [Double], values.count == 2,
           values.allSatisfy({ $0.isFinite && $0 > 0 }) {
            manualSize = CGSize(width: values[0], height: values[1])
        }
    }

    func remember(_ size: CGSize) {
        guard size.width >= Self.minimumSize.width, size.height >= Self.minimumSize.height else { return }
        manualSize = size
        defaults.set([Double(size.width), Double(size.height)], forKey: Self.sizeKey)
    }

    func resetSize() {
        defaults.removeObject(forKey: Self.sizeKey)
        manualSize = nil
    }

    func size(in visibleFrame: CGRect) -> CGSize {
        let size = manualSize ?? TranslationCardView.initialSize
        return CGSize(width: min(max(size.width, Self.minimumSize.width), visibleFrame.width - 16),
                      height: min(max(size.height, Self.minimumSize.height), visibleFrame.height - 16))
    }
}
