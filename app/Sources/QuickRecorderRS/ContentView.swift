import SwiftUI

struct ContentView: View {
    @ObservedObject var state: RecorderState

    var body: some View {
        VStack(spacing: 14) {
            headerBar

            if !state.permissions.screenRecording {
                permissionBanner
            }

            if state.status.phase == "recording" || state.status.phase == "paused" {
                activeRecordingCard
            } else {
                modePicker
                targetPicker
                quickToggles
            }

            if let err = state.lastError {
                HStack(spacing: 6) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundColor(.orange)
                    Text(err)
                        .font(.caption)
                        .lineLimit(2)
                    Spacer()
                    Button("Dismiss") { state.lastError = nil }
                        .buttonStyle(.borderless)
                        .font(.caption)
                }
                .padding(8)
                .background(Color.orange.opacity(0.12))
                .cornerRadius(8)
            }

            Spacer(minLength: 0)
            footerControls
        }
        .padding(16)
        .frame(width: 460, height: 390)
        .sheet(isPresented: $state.showSettings) {
            SettingsView(state: state)
        }
    }

    private var headerBar: some View {
        HStack {
            HStack(spacing: 8) {
                Image(systemName: "record.circle.fill")
                    .font(.title2)
                    .foregroundColor(.red)
                VStack(alignment: .leading, spacing: 1) {
                    Text("QuickRecorder RS")
                        .font(.headline)
                    if let arch = state.archInfo {
                        Text("\(arch.archLabel) · macOS \(arch.osVersion)")
                            .font(.caption2)
                            .foregroundColor(.secondary)
                    }
                }
            }
            Spacer()
            Button {
                Task { await state.refreshSources() }
            } label: {
                Image(systemName: "arrow.clockwise")
            }
            .help("Refresh displays and windows")
            Button {
                state.openOutputDir()
            } label: {
                Image(systemName: "folder")
            }
            .help("Open output folder")
            Button {
                state.showSettings = true
            } label: {
                Image(systemName: "gearshape")
            }
            .help("Settings")
        }
    }

    private var permissionBanner: some View {
        HStack {
            Image(systemName: "lock.shield")
                .foregroundColor(.orange)
            Text("Screen Recording permission is required.")
                .font(.caption)
            Spacer()
            Button("Grant") {
                Task { await state.requestPermissions() }
            }
            .controlSize(.small)
        }
        .padding(8)
        .background(Color.orange.opacity(0.12))
        .cornerRadius(8)
    }

    private var modePicker: some View {
        HStack(spacing: 6) {
            ForEach(CaptureTab.allCases) { tab in
                Button {
                    state.tab = tab
                } label: {
                    VStack(spacing: 4) {
                        Image(systemName: tab.symbol)
                            .font(.system(size: 16))
                        Text(tab.rawValue)
                            .font(.caption2)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
                    .background(state.tab == tab ? Color.accentColor.opacity(0.18) : Color.secondary.opacity(0.08))
                    .overlay(
                        RoundedRectangle(cornerRadius: 8)
                            .stroke(state.tab == tab ? Color.accentColor : Color.clear, lineWidth: 1.5)
                    )
                    .cornerRadius(8)
                }
                .buttonStyle(.plain)
            }
        }
    }

    @ViewBuilder
    private var targetPicker: some View {
        VStack(alignment: .leading, spacing: 6) {
            switch state.tab {
            case .display, .audio:
                Text("Display")
                    .font(.caption)
                    .foregroundColor(.secondary)
                Picker("Display", selection: $state.selectedDisplayId) {
                    ForEach(state.displays) { d in
                        Text("\(d.name) (\(d.width)×\(d.height))\(d.isMain ? " · Main" : "")")
                            .tag(d.displayId)
                    }
                }
                .labelsHidden()
            case .window:
                Text("Window")
                    .font(.caption)
                    .foregroundColor(.secondary)
                Picker("Window", selection: $state.selectedWindowId) {
                    ForEach(state.windows) { w in
                        Text("\(w.appName) — \(w.title)")
                            .tag(w.windowId)
                    }
                }
                .labelsHidden()
            case .app:
                Text("Application")
                    .font(.caption)
                    .foregroundColor(.secondary)
                Picker("Application", selection: $state.selectedBundleId) {
                    ForEach(state.apps) { a in
                        Text(a.name).tag(a.bundleId)
                    }
                }
                .labelsHidden()
            case .area:
                HStack {
                    if let r = state.selectedArea {
                        Text("Area: \(Int(r.width))×\(Int(r.height)) at (\(Int(r.origin.x)), \(Int(r.origin.y)))")
                            .font(.callout)
                    } else {
                        Text("No area selected yet.")
                            .font(.callout)
                            .foregroundColor(.secondary)
                    }
                    Spacer()
                    Button("Select Area") {
                        AreaSelectorController.shared.beginSelection { rect in
                            if let rect = rect {
                                state.selectedArea = rect
                            }
                        }
                    }
                }
                .padding(.vertical, 4)
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.secondary.opacity(0.06))
        .cornerRadius(10)
    }

    private var quickToggles: some View {
        HStack(spacing: 16) {
            if let cfg = state.config {
                Toggle("System Audio", isOn: Binding(
                    get: { cfg.captureSystemAudio },
                    set: { state.config?.captureSystemAudio = $0; Task { await state.saveConfig() } }
                ))
                Toggle("Mic", isOn: Binding(
                    get: { cfg.captureMicrophone },
                    set: { state.config?.captureMicrophone = $0; Task { await state.saveConfig() } }
                ))
                Toggle("Cursor", isOn: Binding(
                    get: { cfg.captureCursor },
                    set: { state.config?.captureCursor = $0; Task { await state.saveConfig() } }
                ))
            }
        }
        .font(.caption)
        .toggleStyle(.checkbox)
    }

    private var activeRecordingCard: some View {
        VStack(spacing: 12) {
            HStack(spacing: 8) {
                Circle()
                    .fill(state.status.phase == "paused" ? Color.orange : Color.red)
                    .frame(width: 10, height: 10)
                Text(state.status.phase == "paused" ? "PAUSED" : "RECORDING")
                    .font(.caption.weight(.semibold))
                    .foregroundColor(state.status.phase == "paused" ? .orange : .red)
                Spacer()
                Text(formatDuration(state.status.elapsedSeconds))
                    .font(.system(size: 28, weight: .semibold, design: .monospaced))
            }
            HStack {
                Label("\(state.status.frameCount) frames", systemImage: "film")
                Spacer()
                Label(formatBytes(state.status.bytesWritten), systemImage: "internaldrive")
                if let codec = state.status.codec {
                    Spacer()
                    Text(codec.uppercased())
                        .font(.caption2.weight(.medium))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Color.secondary.opacity(0.15))
                        .cornerRadius(4)
                }
            }
            .font(.caption)
            .foregroundColor(.secondary)
        }
        .padding(16)
        .background(Color.red.opacity(0.08))
        .cornerRadius(12)
    }

    private var footerControls: some View {
        HStack {
            if let cfg = state.config {
                Text("\(cfg.codec.uppercased()) · \(cfg.fps) fps · \(cfg.container.uppercased())")
                    .font(.caption2)
                    .foregroundColor(.secondary)
            }
            Spacer()
            if state.status.phase == "recording" || state.status.phase == "paused" {
                Button {
                    Task { await state.togglePause() }
                } label: {
                    Label(state.status.phase == "paused" ? "Resume" : "Pause",
                          systemImage: state.status.phase == "paused" ? "play.fill" : "pause.fill")
                }
                Button {
                    Task { await state.stopRecording() }
                } label: {
                    Label("Stop", systemImage: "stop.fill")
                }
                .buttonStyle(.borderedProminent)
                .tint(.red)
            } else {
                Button {
                    Task { await state.startRecording() }
                } label: {
                    Label("Start Recording", systemImage: "record.circle")
                        .frame(minWidth: 140)
                }
                .buttonStyle(.borderedProminent)
                .tint(.red)
                .disabled(state.isBusy)
            }
        }
    }
}
