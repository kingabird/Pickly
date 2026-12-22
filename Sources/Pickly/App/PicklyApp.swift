import SwiftUI

@main
struct PicklyApp: App {
    @StateObject private var controller: PicklyController
    private let showWelcome: Bool

    init() {
        let controller = PicklyController()
        _controller = StateObject(wrappedValue: controller)
        showWelcome = !UserDefaults.standard.bool(forKey: "welcomeShown")
        controller.start()
    }

    var body: some Scene {
        MenuBarExtra {
            PicklyMenu(controller: controller)
        } label: {
            Image(nsImage: PicklyIcon.menuBar)
                .renderingMode(.template)
                .opacity(controller.isPaused ? 0.5 : 1)
                .accessibilityLabel(controller.isPaused ? "Pickly 已暂停" : "Pickly")
        }
        .menuBarExtraStyle(.menu)

        Settings {
            SettingsCenter(controller: controller)
        }
        .windowResizability(.contentSize)

        Window("欢迎使用 Pickly", id: "welcome") {
            WelcomeView(controller: controller)
        }
        .windowResizability(.contentSize)
        .restorationBehavior(.disabled)
        .defaultLaunchBehavior(showWelcome ? .presented : .suppressed)
        .defaultPosition(.center)
    }
}

struct PicklyMenu: View {
    @ObservedObject var controller: PicklyController
    @Environment(\.openSettings) private var openSettings

    var body: some View {
        if #available(macOS 27.3, *), controller.controlAccess == .limited,
           let app = NSWorkspace.shared.frontmostApplication, let id = app.bundleIdentifier,
           let name = app.localizedName, controller.allows(id), !ControlPermission.canControl(id) {
            Button("请求访问「\(name)」…") {
                guard app.isActive, controller.allows(id), !ControlPermission.canControl(id) else { return }
                ControlPermission.requestControl(of: id)
            }
        }
        if controller.controlAccess != .full {
            Button(controller.accessibilityGranted ? "管理划词权限…" : "打开权限设置…") {
                controller.openPermissionSettings()
            }
        }
        if controller.isPaused {
            Text(controller.pauseDescription)
            Button("恢复划词") { controller.resume() }
        } else {
            Menu("暂停划词") {
                Button("暂停 5 分钟") { controller.pause(until: Date().addingTimeInterval(300)) }
                Button("暂停 1 小时") { controller.pause(until: Date().addingTimeInterval(3600)) }
                Button("暂停至手动恢复") { controller.pause(until: .distantFuture) }
            }
        }
        Divider()
        Button("设置…") {
            NSApp.activate(ignoringOtherApps: true)
            openSettings()
        }.keyboardShortcut(",", modifiers: .command)
        Divider()
        Button("退出 Pickly") { NSApplication.shared.terminate(nil) }
            .keyboardShortcut("q", modifiers: .command)
    }
}
