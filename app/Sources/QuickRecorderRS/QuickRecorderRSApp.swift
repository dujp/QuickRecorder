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
                    appDelegate.attach(state: state)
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
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        let menu = NSMenu()
        menu.delegate = self
        item.menu = menu
        self.statusItem = item
        MainActor.assumeIsolated {
            updateStatusItem(for: .idle)
            rebuildMenu(menu)
        }
    }

    @MainActor
    func attach(state: RecorderState) {
        self.state = state
        state.onStatusChange = { [weak self] status in
            self?.updateStatusItem(for: status)
        }
        updateStatusItem(for: state.status)
    }

    @MainActor
    private func updateStatusItem(for status: RecordingStatus) {
        guard let button = statusItem?.button else { return }
        switch status.phase {
        case "recording":
            let img = NSImage(systemSymbolName: "record.circle.fill", accessibilityDescription: "Recording")
            let cfg = NSImage.SymbolConfiguration(paletteColors: [.systemRed])
            button.image = img?.withSymbolConfiguration(cfg)
            button.title = " \(formatDuration(status.elapsedSeconds))"
            button.font = NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .semibold)
            button.imagePosition = .imageLeading
        case "paused":
            let img = NSImage(systemSymbolName: "pause.circle.fill", accessibilityDescription: "Paused")
            let cfg = NSImage.SymbolConfiguration(paletteColors: [.systemOrange])
            button.image = img?.withSymbolConfiguration(cfg)
            button.title = " \(formatDuration(status.elapsedSeconds))"
            button.font = NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .semibold)
            button.imagePosition = .imageLeading
        default:
            let img = NSImage(systemSymbolName: "record.circle", accessibilityDescription: "QuickRecorder RS")
            img?.isTemplate = true
            button.image = img
            button.title = ""
            button.imagePosition = .imageOnly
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
            let statusLine = NSMenuItem(
                title: (phase == "paused" ? "Paused · " : "Recording · ") + formatDuration(state?.status.elapsedSeconds ?? 0),
                action: nil,
                keyEquivalent: ""
            )
            statusLine.isEnabled = false
            menu.addItem(statusLine)

            let pauseItem = NSMenuItem(
                title: phase == "paused" ? "Resume Recording" : "Pause Recording",
                action: #selector(togglePause),
                keyEquivalent: ""
            )
            pauseItem.target = self
            menu.addItem(pauseItem)

            if state?.config?.captureMicrophone == true {
                let muteItem = NSMenuItem(
                    title: (state?.status.isMicMuted == true) ? "Unmute Microphone" : "Mute Microphone",
                    action: #selector(toggleMicMute),
                    keyEquivalent: ""
                )
                muteItem.target = self
                menu.addItem(muteItem)
            }

            let barItem = NSMenuItem(
                title: FloatingControlBarController.shared.isVisible ? "Hide Floating Bar" : "Show Floating Bar",
                action: #selector(toggleFloatingBar),
                keyEquivalent: ""
            )
            barItem.target = self
            menu.addItem(barItem)

            let stopItem = NSMenuItem(title: "Stop Recording", action: #selector(stopRecording), keyEquivalent: "")
            stopItem.target = self
            menu.addItem(stopItem)
            menu.addItem(NSMenuItem.separator())
        }

        let openItem = NSMenuItem(title: "Open Output Folder", action: #selector(openOutputDir), keyEquivalent: "")
        openItem.target = self
        menu.addItem(openItem)

        let quitItem = NSMenuItem(title: "Quit QuickRecorder RS", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        menu.addItem(quitItem)
    }

    func applicationDidBecomeActive(_ notification: Notification) {
        guard let state = state else { return }
        Task { @MainActor in
            await state.refreshSources()
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        MainActor.assumeIsolated {
            FloatingControlBarController.shared.hide()
        }
        state?.shutdown()
    }

    @objc private func showMainWindow() {
        NSApp.activate(ignoringOtherApps: true)
        NSApp.windows.first(where: { $0.title == "QuickRecorder RS" })?.makeKeyAndOrderFront(nil)
    }

    @objc private func toggleFloatingBar() {
        guard let state = state else { return }
        MainActor.assumeIsolated {
            if FloatingControlBarController.shared.isVisible {
                FloatingControlBarController.shared.hide()
            } else {
                FloatingControlBarController.shared.show(state: state)
            }
        }
    }

    @objc private func openOutputDir() {
        guard let state = state else { return }
        Task { @MainActor in state.openOutputDir() }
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
