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

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    weak var state: RecorderState?
    private var statusItem: NSStatusItem?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.image = NSImage(systemSymbolName: "record.circle", accessibilityDescription: "QuickRecorder RS")
        let menu = NSMenu()
        menu.delegate = self
        item.menu = menu
        self.statusItem = item
        MainActor.assumeIsolated {
            rebuildMenu(menu)
        }
    }

    func menuWillOpen(_ menu: NSMenu) {
        MainActor.assumeIsolated {
            rebuildMenu(menu)
        }
    }

    @MainActor
    private func rebuildMenu(_ menu: NSMenu) {
        menu.removeAllItems()
        let showItem = NSMenuItem(title: "Show QuickRecorder RS", action: #selector(showMainWindow), keyEquivalent: "")
        showItem.target = self
        menu.addItem(showItem)
        menu.addItem(NSMenuItem.separator())

        let phase = state?.status.phase ?? "idle"
        if phase == "recording" || phase == "paused" {
            let pauseItem = NSMenuItem(
                title: phase == "paused" ? "Resume Recording" : "Pause Recording",
                action: #selector(togglePause),
                keyEquivalent: ""
            )
            pauseItem.target = self
            menu.addItem(pauseItem)

            let muteItem = NSMenuItem(
                title: (state?.status.isMicMuted == true) ? "Unmute Microphone" : "Mute Microphone",
                action: #selector(toggleMicMute),
                keyEquivalent: ""
            )
            muteItem.target = self
            menu.addItem(muteItem)

            let stopItem = NSMenuItem(title: "Stop Recording", action: #selector(stopRecording), keyEquivalent: "")
            stopItem.target = self
            menu.addItem(stopItem)
            menu.addItem(NSMenuItem.separator())
        }

        let quitItem = NSMenuItem(title: "Quit QuickRecorder RS", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        menu.addItem(quitItem)
    }

    func applicationWillTerminate(_ notification: Notification) {
        state?.shutdown()
    }

    @objc private func showMainWindow() {
        NSApp.activate(ignoringOtherApps: true)
        NSApp.windows.first?.makeKeyAndOrderFront(nil)
    }

    @objc private func togglePause() {
        guard let state = state else { return }
        Task { @MainActor in await state.togglePause() }
    }

    @objc private func toggleMicMute() {
        guard let state = state else { return }
        Task { @MainActor in await state.toggleMicMute() }
    }

    @objc private func stopRecording() {
        guard let state = state else { return }
        Task { @MainActor in await state.stopRecording() }
    }
}
