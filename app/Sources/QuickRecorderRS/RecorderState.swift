import AppKit
import Foundation
import SwiftUI

@MainActor
final class RecorderState: ObservableObject {
    let client = EngineClient()

    @Published var tab: CaptureTab = .display
    @Published var archInfo: ArchInfo?
    @Published var permissions = PermissionStatus(screenRecording: false, microphone: false, camera: false)
    @Published var displays: [DisplayInfo] = []
    @Published var windows: [WindowInfo] = []
    @Published var apps: [AppInfo] = []
    @Published var audioDevices: [AudioDeviceInfo] = []

    @Published var selectedDisplayId: UInt32 = 0
    @Published var selectedWindowId: UInt32 = 0
    @Published var selectedBundleId: String = ""
    @Published var selectedArea: CGRect?

    @Published var config: RecordingConfig?
    @Published var status: RecordingStatus = .idle
    @Published var lastError: String?
    @Published var showSettings = false
    @Published var isBusy = false
    @Published var showFloatingBar: Bool = UserDefaults.standard.object(forKey: "showFloatingBar") as? Bool ?? true {
        didSet {
            UserDefaults.standard.set(showFloatingBar, forKey: "showFloatingBar")
        }
    }

    var onStatusChange: ((RecordingStatus) -> Void)?

    private var pollTimer: Timer?

    func bootstrap() {
        Task {
            await refreshAll()
        }
        startPolling()
    }

    func shutdown() {
        pollTimer?.invalidate()
        pollTimer = nil
        client.shutdown()
    }

    private func startPolling() {
        pollTimer?.invalidate()
        pollTimer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self = self else { return }
                if self.status.phase == "recording" || self.status.phase == "paused" {
                    await self.refreshStatus()
                }
            }
        }
    }

    func refreshAll() async {
        do {
            async let arch = client.call(op: "arch-info", as: ArchInfo.self)
            async let perms = client.call(op: "permissions", as: PermissionStatus.self)
            async let cfg = client.call(op: "get-config", as: RecordingConfig.self)
            async let disps = client.call(op: "list-displays", as: [DisplayInfo].self)
            async let wins = client.call(op: "list-windows", as: [WindowInfo].self)
            async let appList = client.call(op: "list-apps", as: [AppInfo].self)
            async let mics = client.call(op: "list-audio-devices", as: [AudioDeviceInfo].self)

            self.archInfo = try await arch
            self.permissions = try await perms
            self.config = try await cfg
            self.displays = try await disps
            self.windows = try await wins
            self.apps = try await appList
            self.audioDevices = try await mics

            if selectedDisplayId == 0 {
                selectedDisplayId = displays.first(where: { $0.isMain })?.displayId ?? displays.first?.displayId ?? 0
            }
            if selectedWindowId == 0 {
                selectedWindowId = windows.first?.windowId ?? 0
            }
            if selectedBundleId.isEmpty {
                selectedBundleId = apps.first?.bundleId ?? ""
            }
            await refreshStatus()
        } catch {
            lastError = error.localizedDescription
        }
    }

    func refreshSources() async {
        do {
            self.displays = try await client.call(op: "list-displays", as: [DisplayInfo].self)
            self.windows = try await client.call(op: "list-windows", as: [WindowInfo].self)
            self.apps = try await client.call(op: "list-apps", as: [AppInfo].self)
            self.permissions = try await client.call(op: "permissions", as: PermissionStatus.self)
        } catch {
            lastError = error.localizedDescription
        }
    }

    func requestPermissions() async {
        do {
            self.permissions = try await client.call(op: "request-permissions", as: PermissionStatus.self)
            if !permissions.screenRecording,
               let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture") {
                NSWorkspace.shared.open(url)
            }
        } catch {
            lastError = error.localizedDescription
        }
    }

    func refreshStatus() async {
        if let st = try? await client.call(op: "status", as: RecordingStatus.self) {
            self.status = st
            onStatusChange?(st)
            if st.phase == "idle" {
                FloatingControlBarController.shared.hide()
            }
        }
    }

    func saveConfig() async {
        guard let cfg = config else { return }
        do {
            let encoded = try JSONEncoder().encode(cfg)
            let obj = try JSONSerialization.jsonObject(with: encoded)
            self.config = try await client.call(op: "save-config", payload: obj, as: RecordingConfig.self)
        } catch {
            lastError = error.localizedDescription
        }
    }

    func startRecording() async {
        guard !isBusy else { return }
        isBusy = true
        lastError = nil
        defer { isBusy = false }

        let target: [String: Any]
        switch tab {
        case .display:
            target = ["type": "display", "display_id": selectedDisplayId]
        case .window:
            guard selectedWindowId != 0 else {
                lastError = "Please select a window to record."
                return
            }
            target = ["type": "window", "window_id": selectedWindowId]
        case .app:
            guard !selectedBundleId.isEmpty else {
                lastError = "Please select an application to record."
                return
            }
            target = ["type": "application", "display_id": selectedDisplayId, "bundle_id": selectedBundleId]
        case .area:
            guard let rect = selectedArea else {
                AreaSelectorController.shared.beginSelection { [weak self] picked in
                    Task { @MainActor [weak self] in
                        guard let self = self else { return }
                        if let r = picked {
                            self.selectedArea = r
                            await self.startRecording()
                        }
                    }
                }
                return
            }
            target = [
                "type": "area",
                "display_id": selectedDisplayId,
                "rect": ["x": rect.origin.x, "y": rect.origin.y, "width": rect.size.width, "height": rect.size.height],
            ]
        case .audio:
            target = ["type": "audio_only", "display_id": selectedDisplayId]
        }

        var payload: [String: Any] = ["target": target]
        if let cfg = config,
           let encoded = try? JSONEncoder().encode(cfg),
           let obj = try? JSONSerialization.jsonObject(with: encoded) {
            payload["config"] = obj
        }

        do {
            self.status = try await client.call(op: "start-recording", payload: payload, as: RecordingStatus.self)
            onStatusChange?(self.status)
            if showFloatingBar {
                FloatingControlBarController.shared.show(state: self)
                NSApp.windows.first(where: { $0.title == "QuickRecorder RS" })?.orderOut(nil)
            }
        } catch {
            lastError = error.localizedDescription
        }
    }

    func togglePause() async {
        let op = status.phase == "paused" ? "resume-recording" : "pause-recording"
        do {
            self.status = try await client.call(op: op, as: RecordingStatus.self)
            onStatusChange?(self.status)
        } catch {
            lastError = error.localizedDescription
        }
    }

    func toggleMicMute() async {
        let nextMuted = !status.isMicMuted
        do {
            self.status = try await client.call(
                op: "set-mic-muted",
                payload: ["muted": nextMuted],
                as: RecordingStatus.self
            )
            onStatusChange?(self.status)
        } catch {
            lastError = error.localizedDescription
        }
    }

    func stopRecording() async {
        do {
            self.status = try await client.call(op: "stop-recording", as: RecordingStatus.self)
            FloatingControlBarController.shared.hide()
            onStatusChange?(self.status)
            NSApp.activate(ignoringOtherApps: true)
            NSApp.windows.first(where: { $0.title == "QuickRecorder RS" })?.makeKeyAndOrderFront(nil)
            if let path = status.outputPath {
                NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: path)])
            }
        } catch {
            lastError = error.localizedDescription
        }
    }

    func openOutputDir() {
        Task {
            _ = try? await client.call(op: "open-output-dir", as: [String: String].self)
        }
    }
}
