import AppKit
import ServiceManagement
import Testing
@testable import Pickly

@MainActor
private final class TestMonitor: SelectionMonitoring {
    var starts = 0
    var stops = 0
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
    func interrupt() {}
    func applicationChanged(to pid: pid_t?) {}
}

private final class TestPermission: AccessibilitySelectionReading {
    var trusted = false
    func isTrusted() -> Bool { trusted }
    func requestTrust() { Issue.record("Never prompt during a status check") }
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
