import AppKit
import PicWingCore
import SwiftUI

@main
enum Launcher {
    @MainActor
    static func main() {
        if CommandLine.arguments.contains("--help") {
            print("PicWing \(AppVersion.full)")
            print("  --demo              " + L("演示模式使用模拟图床和独立剪贴板。"))
            print("  --system-clipboard  " + L("开发版可显式启用系统剪贴板。"))
            return
        }
        PicWingApp.main()
    }
}

struct PicWingApp: App {
    @NSApplicationDelegateAdaptor(PicWingAppDelegate.self) private var appDelegate

    var body: some Scene {
        Settings {
            SettingsView()
                .environmentObject(AppState.shared)
        }
        .commands {
            CommandGroup(after: .appSettings) {
                Button(L("打开上传面板")) { appDelegate.openUploadPanel() }
            }
        }
    }
}

final class PicWingAppDelegate: NSObject, NSApplicationDelegate {
    private var statusBarController: StatusBarController?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApplication.shared.setActivationPolicy(.accessory)
        let appState = AppState.shared
        statusBarController = StatusBarController(appState: appState)
        appState.start()
    }

    func applicationWillTerminate(_ notification: Notification) {
        AppState.shared.stop()
    }

    @MainActor
    func openUploadPanel() {
        statusBarController?.showPopover()
    }
}
