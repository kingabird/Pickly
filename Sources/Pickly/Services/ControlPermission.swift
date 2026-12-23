import AppKit
@preconcurrency import ApplicationServices

/// A summary for the UI only. Access to an individual app can change at any time.
enum ControlAccess: Equatable {
    case denied, limited, full

    var canMonitor: Bool { self != .denied }
    var settingsButtonTitle: String { self == .denied ? "需要权限" : "管理权限…" }
}

enum ControlSettings {
    case accessibility, appProtection

    static var current: Self {
        if #available(macOS 27.3, *) { return .appProtection }
        return .accessibility
    }

    var pane: String {
        switch self {
        case .accessibility: "辅助功能"
        case .appProtection: "系统与 App 保护覆盖"
        }
    }

    func title(for scope: ControlAccess) -> String {
        switch scope {
        case .denied: "划词权限"
        case .limited: "部分应用已授权"
        case .full: self == .appProtection ? "已授权所有应用" : "辅助功能已授权"
        }
    }

    func guidance(for scope: ControlAccess) -> String {
        switch (self, scope) {
        case (.appProtection, .denied):
            "在「系统与 App 保护覆盖」列表左下角点「+」，选择 Pickly，再选择允许访问的应用。"
        case (.appProtection, .limited):
            "在「系统与 App 保护覆盖」点 Pickly 旁的 ⓘ，管理可划词的应用和接收选文的 Agent 应用。"
        case (.appProtection, .full):
            "可在「系统与 App 保护覆盖」中管理 Pickly 的访问范围和实时活动。"
        case (.accessibility, .denied):
            "在「隐私与安全性」的「辅助功能」中打开 Pickly。列表中没有时，拖入 Pickly 或点「+」添加。"
        case (.accessibility, _):
            "现在可以在其他应用里使用鼠标划词。"
        }
    }

    // The pane's URL still uses Accessibility on 27.3. Fall back to the
    // privacy overview, then the Settings app if the system rejects the URL.
    @MainActor
    static func open() {
        open(access: ControlPermission.scope, using: { NSWorkspace.shared.open($0) },
             showGuide: PermissionGuide.shared.present)
    }

    @MainActor
    static func open(access: ControlAccess, using openURL: (URL) -> Bool, showGuide: () -> Void) {
        let openedPane = open(using: openURL)
        if openedPane && access == .denied { showGuide() }
    }

    @MainActor
    @discardableResult
    static func open(using openURL: (URL) -> Bool) -> Bool {
        for (index, address) in [
            "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility",
            "x-apple.systempreferences:com.apple.preference.security",
            "x-apple.systempreferences:"
        ].enumerated() {
            if let url = URL(string: address), openURL(url) { return index == 0 }
        }
        let alert = NSAlert()
        alert.messageText = "无法打开系统设置"
        alert.informativeText = "请在「系统设置」的隐私设置中打开「\(current.pane)」。"
        alert.runModal()
        return false
    }
}

enum ControlPermission {
    static var scope: ControlAccess {
        if #available(macOS 27.3, *) {
            if trusted(for: kAXTrustedCheckTargetAllApplications) { return .full }
            return AXIsProcessTrusted() ? .limited : .denied
        }
        return AXIsProcessTrusted() ? .full : .denied
    }

    static func canControl(_ bundleID: String?) -> Bool {
        if #available(macOS 27.3, *) {
            guard let bundleID, !bundleID.isEmpty else { return trusted(for: kAXTrustedCheckTargetAllApplications) }
            return trusted(for: bundleID as CFString)
        }
        return AXIsProcessTrusted()
    }

    // Only an explicit menu click may request access to an "Ask First" target.
    @available(macOS 27.3, *)
    static func requestControl(of bundleID: String) {
        guard !bundleID.isEmpty, bundleID != kAXTrustedCheckTargetAllApplications as String else { return }
        AXIsProcessTrustedWithOptions([
            kAXTrustedCheckOptionTargetBundleIdentifier as String: bundleID,
            kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true
        ] as CFDictionary)
    }

    @available(macOS 27.3, *)
    private static func trusted(for target: CFString) -> Bool {
        // Passive checks must never trigger a prompt, even for "Ask First".
        AXIsProcessTrustedWithOptions([kAXTrustedCheckOptionTargetBundleIdentifier as String: target] as CFDictionary)
    }
}
