import PicWingCore
import AppKit
import SwiftUI

@MainActor
final class SettingsWindowController: NSObject, NSWindowDelegate {
    static let shared = SettingsWindowController()

    private var window: NSWindow?
    private weak var state: AppState?

    private override init() {
        super.init()
    }

    func show(section: SettingsSection? = nil, appState: AppState) {
        state = appState
        appState.syncLoginItem()
        appState.refreshStoredSecrets()
        if let section {
            appState.selectedSettingsSection = section
        }

        if let existing = window {
            existing.makeKeyAndOrderFront(nil)
            NSApplication.shared.activate(ignoringOtherApps: true)
            return
        }

        let rootView = SettingsView()
            .environmentObject(appState)
        let hostingController = NSHostingController(rootView: rootView)

        let newWindow = NSWindow(contentViewController: hostingController)
        newWindow.title = L("PicWing 设置")
        newWindow.styleMask = [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView]
        newWindow.titlebarAppearsTransparent = true
        newWindow.titleVisibility = .hidden
        newWindow.isMovableByWindowBackground = true
        newWindow.setContentSize(NSSize(width: 920, height: 630))
        newWindow.minSize = NSSize(width: 760, height: 520)
        newWindow.center()
        if !appState.isDevelopment { newWindow.setFrameAutosaveName("PicWingSettingsWindowV2") }
        newWindow.isReleasedWhenClosed = false
        newWindow.delegate = self

        self.window = newWindow
        newWindow.makeKeyAndOrderFront(nil)
        NSApplication.shared.activate(ignoringOtherApps: true)
    }

    func windowWillClose(_ notification: Notification) {
        state?.flushPreferences()
    }
}
