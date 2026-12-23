import AppKit
import ServiceManagement
import Testing
@testable import Pickly

@MainActor
private final class TestMonitor: SelectionMonitoring {
    var starts = 0
    var stops = 0
    var interruptions = 0
    var hasStarted = false
    var failToStart = false
    func start() {
        starts += 1
        hasStarted = !failToStart
    }
    func stop() {
        stops += 1
        hasStarted = false
    }
    func interrupt() { interruptions += 1 }
    func applicationChanged(to pid: pid_t?) {}
}

private final class TestPermission: AccessibilitySelectionReading {
    var trusted = false
    func isTrusted() -> Bool { trusted }
    var limited = false
    var requests = 0
    var controlAccess: ControlAccess { trusted ? (limited ? .limited : .full) : .denied }
    func canControl(_ bundleID: String?) -> Bool { trusted && !limited }
    func requestTrust() { requests += 1 }
    func secureInputEnabled() -> Bool { false }
    @MainActor func currentSelection(at pointer: CGPoint?) async -> SelectionReadResult { .empty }
}

@MainActor
private final class TestLoginItem: LoginItemManaging {
    var status = SMAppService.Status.notRegistered
    var registrations = 0
    var removals = 0
    var fail = false
    func register() throws {
        registrations += 1
        if fail { throw CocoaError(.fileNoSuchFile) }
        status = .requiresApproval
    }
    func unregister() async throws {
        removals += 1
        if fail { throw CocoaError(.fileWriteNoPermission) }
        status = .notRegistered
    }
}

@MainActor
struct AppLifecycleTests {
    @Test func revocationStopsListeningAndGrantRetriesFailedInstallation() throws {
        let suite = "PicklyTests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let reader = TestPermission()
        let monitor = TestMonitor()
        let app = PicklyController(defaults: defaults, reader: reader, monitor: monitor)
        app.refreshPermission()
        #expect(monitor.starts == 0)
        reader.trusted = true
        monitor.failToStart = true
        app.refreshPermission()
        monitor.failToStart = false
        app.refreshPermission()
        app.refreshPermission()
        #expect(monitor.starts == 2 && monitor.hasStarted)
        reader.trusted = false
        app.refreshPermission()
        #expect(!app.accessibilityGranted && !monitor.hasStarted && monitor.stops == 1)
        app.pause(until: .distantFuture)
        reader.trusted = true
        app.refreshPermission()
        #expect(app.accessibilityGranted && !monitor.hasStarted)
        app.resume()
        #expect(monitor.hasStarted && monitor.starts == 3)
    }

    @Test func loginFollowsApprovalWithoutDuplicateRequests() async {
        let item = TestLoginItem()
        let app = PicklyController(reader: TestPermission(), loginItem: item, monitor: TestMonitor())
        #expect(!app.loginRequested && item.registrations == 0)
        await app.setLoginEnabled(true)
        #expect(app.loginStatus == .requiresApproval && app.loginRequested)
        await app.setLoginEnabled(true)
        #expect(item.registrations == 1)
        item.status = .enabled
        app.refresh()
        #expect(app.loginStatus == .enabled)
        item.fail = true
        await app.setLoginEnabled(false)
        #expect(app.loginRequested && app.loginError != nil && !app.updatingLogin)
        item.fail = false
        await app.setLoginEnabled(false)
        await app.setLoginEnabled(false)
        #expect(!app.loginRequested && app.loginError == nil && item.removals == 2)
    }

    @Test func missingLoginItemReportsFailureAndCanRecover() async {
        let item = TestLoginItem()
        item.status = .notFound
        item.fail = true
        let app = PicklyController(reader: TestPermission(), loginItem: item, monitor: TestMonitor())
        await app.setLoginEnabled(true)
        #expect(!app.loginRequested && app.loginError != nil && !app.updatingLogin)
        item.status = .notRegistered
        app.refresh()
        #expect(app.loginStatus == .notRegistered && app.loginError == nil)
        item.fail = false
        await app.setLoginEnabled(true)
        #expect(app.loginRequested && app.loginError == nil)
    }
}

extension AppLifecycleTests {
    @Test(arguments: [SMAppService.Status.enabled, .notRegistered])
    func pendingLoginDecisionRefreshesWithoutReactivation(_ decision: SMAppService.Status) async {
        let item = TestLoginItem()
        let app = PicklyController(reader: TestPermission(), loginItem: item, monitor: TestMonitor())
        await app.setLoginEnabled(true)
        item.status = decision
        app.checkStatus(now: Date())
        #expect(app.loginStatus == decision)
        #expect(app.loginRequested == (decision == .enabled))
        #expect(item.registrations == 1 && item.removals == 0)
    }

    @Test func expiringPersistedPauseRechecksPermissionBeforeRestarting() throws {
        let suite = "PicklyTests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let reader = TestPermission()
        let monitor = TestMonitor()
        reader.trusted = true
        let deadline = Date().addingTimeInterval(300)
        defaults.set(deadline, forKey: "pauseUntil")
        let app = PicklyController(defaults: defaults, reader: reader, loginItem: TestLoginItem(), monitor: monitor)
        app.checkStatus(now: Date())
        #expect(app.isPaused && app.accessibilityGranted)
        reader.trusted = false
        app.checkStatus(now: deadline.addingTimeInterval(1))
        #expect(!app.isPaused && !app.accessibilityGranted)
        #expect(monitor.starts == 0 && defaults.object(forKey: "pauseUntil") == nil)
        reader.trusted = true
        app.checkStatus(now: deadline.addingTimeInterval(2))
        #expect(monitor.starts == 1 && monitor.hasStarted)
    }
}

extension AppLifecycleTests {
    @Test func accessScopeChangesWithoutRestartingOrPrompting() throws {
        let name = "PicklyTests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        let reader = TestPermission()
        let monitor = TestMonitor()
        let app = PicklyController(defaults: defaults, reader: reader, loginItem: TestLoginItem(), monitor: monitor)
        app.refreshPermission()
        #expect(app.controlAccess == .denied)
        reader.trusted = true
        reader.limited = true
        app.refreshPermission()
        #expect(app.controlAccess == .limited && monitor.hasStarted)
        reader.limited = false
        app.refreshPermission()
        #expect(app.controlAccess == .full && monitor.starts == 1)
        reader.limited = true
        app.refreshPermission()
        #expect(monitor.interruptions == 1 && monitor.starts == 1)
        reader.trusted = false
        app.refreshPermission()
        #expect(!monitor.hasStarted && app.controlAccess == .denied)
        #expect(reader.requests == 0)
    }

    @Test func opensSettingsWithOrWithoutExistingAuthorization() {
        let reader = TestPermission()
        let app = PicklyController(reader: reader, loginItem: TestLoginItem(), monitor: TestMonitor())
        var opens = 0
        for granted in [false, true] {
            reader.trusted = granted
            app.openPermissionSettings(using: .appProtection) { opens += 1 }
        }
        #expect(opens == 2 && reader.requests == 0)
        app.openPermissionSettings(using: .accessibility) { opens += 1 }
        #expect(reader.requests == 0)
        reader.trusted = false
        app.openPermissionSettings(using: .accessibility) { opens += 1 }
        #expect(opens == 4 && reader.requests == 1)
    }

    @Test(arguments: [1, 2, 3])
    func permissionLinkPrefersTheSpecificPaneAndStopsOnSuccess(success: Int) {
        var opened: [String] = []
        let direct = ControlSettings.open { url in
            opened.append(url.absoluteString)
            return opened.count == success
        }
        #expect(direct == (success == 1))
        #expect(opened.count == success)
        #expect(opened.first == "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")
        if success >= 2 { #expect(opened[1] == "x-apple.systempreferences:com.apple.preference.security") }
        if success == 3 { #expect(opened[2] == "x-apple.systempreferences:") }
    }

    @Test func instructionsMatchSystemAndScope() {
        #expect(ControlAccess.denied.settingsButtonTitle == "需要权限")
        #expect(ControlAccess.limited.settingsButtonTitle == "管理权限…")
        #expect(ControlAccess.full.settingsButtonTitle == "管理权限…")
        let modern = ControlSettings.appProtection
        #expect(modern.guidance(for: .denied).contains("系统与 App 保护覆盖"))
        #expect(modern.guidance(for: .limited).contains("Agent 应用"))
        #expect(modern.title(for: .limited) != modern.title(for: .full))
        #expect(modern.guidance(for: .full).contains("实时活动"))
        #expect(ControlSettings.accessibility.guidance(for: .denied).contains("辅助功能"))
    }
}
