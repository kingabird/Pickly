import AppKit
import Combine
import ServiceManagement

@MainActor
protocol LoginItemManaging {
    var status: SMAppService.Status { get }
    func register() throws
    func unregister() async throws
}

struct MainLoginItem: LoginItemManaging {
    var status: SMAppService.Status { SMAppService.mainApp.status }
    func register() throws { try SMAppService.mainApp.register() }
    func unregister() async throws { try await SMAppService.mainApp.unregister() }
}

@MainActor
final class PicklyController: ObservableObject {
    @Published var settingsPage: SettingsPage = .general
    @Published private(set) var controlAccess: ControlAccess = .denied
    var accessibilityGranted: Bool { controlAccess.canMonitor }
    @Published private(set) var pauseUntil: Date?
    @Published private(set) var exclusions: [String: String]
    @Published private(set) var loginStatus: SMAppService.Status
    @Published private(set) var updatingLogin = false
    @Published private(set) var loginError: String?
    var loginRequested: Bool { loginStatus == .enabled || loginStatus == .requiresApproval }

    let barSettings: BarSettings
    private let loginItem: any LoginItemManaging
    private let defaults: UserDefaults
    private let reader: any AccessibilitySelectionReading
    private var subscriptions = Set<AnyCancellable>()
    private lazy var overlay = OverlayCoordinator(settings: barSettings, defaults: defaults)
    private lazy var monitor: any SelectionMonitoring = {
        let monitor = SelectionMonitor(
            reader: reader,
            allowsApp: { [weak self] id in self?.allows(id) == true },
            exitDelay: { [barSettings] in .milliseconds(barSettings.delayMilliseconds) },
            onSelection: { [weak self] context in await self?.overlay.showActions(for: context) },
            onDismiss: { [weak self] in self?.overlay.hide() }
        )
        monitor.onEscape = { [weak self] in self?.overlay.hide(includingPinned: true) }
        monitor.onPointerExit = { [weak self] in self?.overlay.hideBar(animated: true) }
        overlay.onActionsEnded = { [weak monitor] in monitor?.cancelAutoDismiss() }
        return monitor
    }()

    init(defaults: UserDefaults = .standard, reader: any AccessibilitySelectionReading = AccessibilitySelectionReader(),
         loginItem: any LoginItemManaging = MainLoginItem(), monitor: (any SelectionMonitoring)? = nil) {
        self.loginItem = loginItem
        loginStatus = loginItem.status
        self.defaults = defaults
        self.reader = reader
        barSettings = BarSettings(defaults: defaults)
        exclusions = defaults.dictionary(forKey: "excludedApplications") as? [String: String] ?? [:]
        pauseUntil = defaults.object(forKey: "pauseUntil") as? Date
        if let monitor { self.monitor = monitor }
        expirePause()
    }

    var isPaused: Bool { pauseUntil != nil }
    var pauseDescription: String {
        guard let pauseUntil else { return accessibilityGranted ? "划词已启用" : "等待划词授权" }
        if pauseUntil == .distantFuture { return "划词已暂停" }
        return "暂停至 " + pauseUntil.formatted(date: .omitted, time: .shortened)
    }

    func allows(_ id: String?) -> Bool {
        guard !isPaused, let id, id != Bundle.main.bundleIdentifier else { return false }
        return exclusions[id] == nil && barSettings.hasAvailableActions
    }

    func start() {
        guard subscriptions.isEmpty else { return }
        refresh()
        let workspace = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.didActivateApplicationNotification, NSWorkspace.didWakeNotification] {
            workspace.publisher(for: name).receive(on: RunLoop.main)
                .sink { [weak self] _ in self?.refresh() }.store(in: &subscriptions)
        }
        for name in [NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification,
                     NSWorkspace.didMountNotification, NSWorkspace.didUnmountNotification] {
            workspace.publisher(for: name).receive(on: RunLoop.main)
                .sink { [weak self] _ in self?.barSettings.refreshInstalledChats() }.store(in: &subscriptions)
        }
        // A menu bar app may never become active when the user leaves System Settings.
        Timer.publish(every: 1, tolerance: 0.2, on: .main, in: .common).autoconnect()
            .sink { [weak self] now in self?.checkStatus(now: now) }
            .store(in: &subscriptions)
    }

    func checkStatus(now: Date) {
        refreshPermission()
        expirePause(now: now)
        // Approval can change in System Settings without another app activation.
        if loginStatus == .requiresApproval { refreshLoginStatus() }
    }

    func refresh() {
        refreshPermission()
        expirePause()
        barSettings.refreshInstalledChats()
        let front = NSWorkspace.shared.frontmostApplication
        monitor.applicationChanged(to: front?.processIdentifier)
        if let front, front.bundleIdentifier != Bundle.main.bundleIdentifier {
            if !allows(front.bundleIdentifier) { monitor.interrupt() }
        }
        refreshLoginStatus()
    }

    private func refreshLoginStatus() {
        guard !updatingLogin else { return }
        let status = loginItem.status
        if status != loginStatus {
            loginStatus = status
            loginError = nil
        }
    }

    func refreshPermission() {
        let scope = reader.controlAccess
        if scope != controlAccess {
            if controlAccess == .full && scope == .limited {
                monitor.interrupt()
                overlay.cancelActions()
            }
            controlAccess = scope
        }
        updateMonitoring()
    }

    private func updateMonitoring() {
        if accessibilityGranted && !isPaused {
            if !monitor.hasStarted { monitor.start() }
        } else if monitor.hasStarted {
            monitor.stop()
            overlay.cancelActions()
        }
    }

    func openPermissionSettings(using settings: ControlSettings = .current,
                                open: () -> Void = { ControlSettings.open() }) {
        // On 27.3 the user adds Pickly and chooses the apps in System Settings.
        // Don't request unrestricted access just to navigate to the pane.
        if settings == .accessibility && !reader.isTrusted() { reader.requestTrust() }
        open()
    }

    func pause(until date: Date) {
        guard date > Date() else { return }
        pauseUntil = date
        defaults.set(date, forKey: "pauseUntil")
        updateMonitoring()
    }

    func resume() {
        pauseUntil = nil
        defaults.removeObject(forKey: "pauseUntil")
        updateMonitoring()
    }

    func expirePause(now: Date = Date()) {
        if let pauseUntil, pauseUntil <= now { resume() }
    }

    func setExcluded(_ excluded: Bool, id: String, name: String) {
        guard !id.isEmpty, id != Bundle.main.bundleIdentifier else { return }
        exclusions[id] = excluded ? name : nil
        defaults.set(exclusions, forKey: "excludedApplications")
        if excluded {
            monitor.interrupt()
            overlay.cancelActions()
        }
    }

    func setLoginEnabled(_ enabled: Bool) async {
        guard !updatingLogin else { return }
        loginError = nil
        loginStatus = loginItem.status
        // A pending request should direct the user to System Settings, never register twice.
        guard enabled != loginRequested else { return }
        updatingLogin = true
        defer {
            updatingLogin = false
            loginStatus = loginItem.status
        }
        do {
            if enabled { try loginItem.register() }
            else { try await loginItem.unregister() }
        } catch {
            loginError = "无法更改登录启动。请将 Pickly 安装到“应用程序”，并检查系统设置中的登录项。"
        }
    }
}
