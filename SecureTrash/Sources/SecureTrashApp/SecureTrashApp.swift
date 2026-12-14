import AppKit
import SwiftUI

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    let store = TrashStore()

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        store.updateDockAppearance()
        store.applyWindowLevel()
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        NSApp.activate(ignoringOtherApps: true)
        reopenMainWindowIfNeeded()
        store.handleIncomingURLs(urls)
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !flag {
            reopenMainWindowIfNeeded()
        }
        return true
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }

    private func reopenMainWindowIfNeeded() {
        for window in NSApp.windows where window.title == "SecureTrash" || window.identifier?.rawValue.hasPrefix("main-trash-window") == true {
            window.makeKeyAndOrderFront(nil)
            store.applyWindowLevel()
            return
        }
    }
}

@main
struct SecureTrashApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    var body: some Scene {
        Window("SecureTrash", id: "main-trash-window") {
            ContentView(store: appDelegate.store)
        }
        .defaultSize(width: 430, height: 500)
        .windowResizability(.contentMinSize)
        .commands {
            CommandGroup(replacing: .newItem) {}
        }

        Settings {
            SettingsView(store: appDelegate.store)
        }
    }
}
