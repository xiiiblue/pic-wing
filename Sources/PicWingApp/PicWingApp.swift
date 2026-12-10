import AppKit
import PicWingCore
import SwiftUI

@main
struct PicWingApp: App {
    @NSApplicationDelegateAdaptor(PicWingAppDelegate.self) private var appDelegate

    var body: some Scene {
        Settings {
            SettingsView()
                .environmentObject(AppState.shared)
        }
        .commands {
            CommandGroup(after: .appSettings) {
                Button("打开上传面板") { appDelegate.openUploadPanel() }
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
