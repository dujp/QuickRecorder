import AppKit
import SwiftUI

@main
struct QuickRecorderRSApp: App {
    @StateObject private var state = RecorderState()
    @NSApplicationDelegateAdaptor(AppDelegate.self) var appDelegate

    var body: some Scene {
        WindowGroup("QuickRecorder RS") {
            ContentView(state: state)
                .onAppear {
                    appDelegate.state = state
                    state.bootstrap()
                }
        }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    weak var state: RecorderState?
    private var statusItem: NSStatusItem?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.image = NSImage(systemSymbolName: "record.circle", accessibilityDescription: "QuickRecorder RS")
        let menu = NSMenu()
        menu.addItem(NSMenuItem(title: "Show QuickRecorder RS", action: #selector(showMainWindow), keyEquivalent: ""))
        menu.addItem(NSMenuItem.separator())
        menu.addItem(NSMenuItem(title: "Quit", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))
        item.menu = menu
        self.statusItem = item
    }

    func applicationWillTerminate(_ notification: Notification) {
        state?.shutdown()
    }

    @objc private func showMainWindow() {
        NSApp.activate(ignoringOtherApps: true)
        NSApp.windows.first?.makeKeyAndOrderFront(nil)
    }
}
