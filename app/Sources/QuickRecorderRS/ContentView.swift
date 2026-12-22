import SwiftUI

struct ContentView: View {
    @ObservedObject var state: RecorderState

    private let displayColumns = [GridItem(.adaptive(minimum: 185, maximum: 260), spacing: 12)]
    private let windowColumns = [GridItem(.adaptive(minimum: 170, maximum: 220), spacing: 12)]
    private let appColumns = [GridItem(.adaptive(minimum: 112, maximum: 140), spacing: 10)]

    var body: some View {
        VStack(spacing: 12) {
            headerBar

            if !state.permissions.screenRecording {
                permissionBanner
            }

            if state.status.phase == "recording" || state.status.phase == "paused" {
                activeRecordingCard
                Spacer(minLength: 0)
            } else {
                modePicker
                visualSourceGrid
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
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

            footerControls
        }
        .padding(16)
        .frame(minWidth: 600, minHeight: 490)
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
            .help("Refresh thumbnails, windows and apps")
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
        HStack(spacing: 8) {
            Image(systemName: "lock.shield")
                .foregroundColor(.orange)
            VStack(alignment: .leading, spacing: 1) {
                Text("Screen Recording permission required for live thumbnails & recording.")
                    .font(.caption.weight(.medium))
                Text("After enabling in System Settings, quit & reopen QuickRecorder RS (if rebuilt, remove old entry with − first).")
                    .font(.system(size: 10))
                    .foregroundColor(.secondary)
            }
            Spacer()
            Button("Open Settings") {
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
                    HStack(spacing: 6) {
                        Image(systemName: tab.symbol)
                            .font(.system(size: 13))
                        Text(tab.rawValue)
                            .font(.caption.weight(.medium))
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
    private var visualSourceGrid: some View {
        Group {
            switch state.tab {
            case .display:
                ScrollView {
                    LazyVGrid(columns: displayColumns, spacing: 12) {
                        ForEach(state.displays) { d in
                            displayCard(d)
                        }
                    }
                    .padding(10)
                }
            case .window:
                if state.windows.isEmpty {
                    emptyPlaceholder(icon: "macwindow", text: "No visible windows found. Click refresh or grant permission.")
                } else {
                    ScrollView {
                        LazyVGrid(columns: windowColumns, spacing: 12) {
                            ForEach(state.windows) { w in
                                windowCard(w)
                            }
                        }
                        .padding(10)
                    }
                }
            case .app:
                if state.apps.isEmpty {
                    emptyPlaceholder(icon: "square.grid.2x2", text: "No running applications detected.")
                } else {
                    ScrollView {
                        LazyVGrid(columns: appColumns, spacing: 10) {
                            ForEach(state.apps) { a in
                                appCard(a)
                            }
                        }
                        .padding(10)
                    }
                }
            case .area:
                VStack(spacing: 14) {
                    Image(systemName: "crop")
                        .font(.system(size: 40))
                        .foregroundColor(.accentColor)
                    if let r = state.selectedArea {
                        Text("Selected Area: \(Int(r.width)) × \(Int(r.height)) px")
                            .font(.headline)
                        Text("Origin: (\(Int(r.origin.x)), \(Int(r.origin.y)))")
                            .font(.caption)
                            .foregroundColor(.secondary)
                    } else {
                        Text("Drag anywhere on your screen to capture a custom region.")
                            .font(.callout)
                            .foregroundColor(.secondary)
                    }
                    Button {
                        AreaSelectorController.shared.beginSelection { rect in
                            if let rect = rect {
                                state.selectedArea = rect
                            }
                        }
                    } label: {
                        Label(state.selectedArea == nil ? "Select Screen Area" : "Reselect Area",
                              systemImage: "viewfinder")
                    }
                    .controlSize(.large)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            case .audio:
                VStack(spacing: 14) {
                    Image(systemName: "waveform.circle.fill")
                        .font(.system(size: 46))
                        .foregroundColor(.accentColor)
                    Text("System Audio Recording (.m4a)")
                        .font(.headline)
                    Text("Driver-free loopback via ScreenCaptureKit. Optionally include your microphone below.")
                        .font(.caption)
                        .foregroundColor(.secondary)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 28)
                    if !state.displays.isEmpty {
                        Picker("Source Display", selection: $state.selectedDisplayId) {
                            ForEach(state.displays) { d in
                                Text(d.name).tag(d.displayId)
                            }
                        }
                        .frame(maxWidth: 260)
                    }
                    if !state.audioDevices.isEmpty {
                        Picker("Microphone", selection: Binding(
                            get: { state.config?.microphoneDeviceId ?? state.audioDevices.first?.id ?? "" },
                            set: { state.config?.microphoneDeviceId = $0; Task { await state.saveConfig() } }
                        )) {
                            ForEach(state.audioDevices) { dev in
                                Text("\(dev.name)\(dev.isDefault ? " (Default)" : "")").tag(dev.id)
                            }
                        }
                        .frame(maxWidth: 260)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .background(Color.secondary.opacity(0.05))
        .cornerRadius(12)
    }

    private func displayCard(_ d: DisplayInfo) -> some View {
        let selected = state.selectedDisplayId == d.displayId
        return Button {
            state.selectedDisplayId = d.displayId
        } label: {
            VStack(alignment: .leading, spacing: 6) {
                ZStack(alignment: .topTrailing) {
                    if let img = d.thumbnailImage {
                        Image(nsImage: img)
                            .resizable()
                            .aspectRatio(16/10, contentMode: .fill)
                            .frame(height: 112)
                            .clipped()
                    } else {
                        ZStack {
                            Color.secondary.opacity(0.14)
                            Image(systemName: "display")
                                .font(.system(size: 30))
                                .foregroundColor(.secondary)
                        }
                        .frame(height: 112)
                    }
                    if d.isMain {
                        Text("MAIN")
                            .font(.system(size: 9, weight: .bold))
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Color.accentColor)
                            .foregroundColor(.white)
                            .cornerRadius(4)
                            .padding(6)
                    }
                }
                .cornerRadius(8)

                VStack(alignment: .leading, spacing: 1) {
                    Text(d.name)
                        .font(.caption.weight(.semibold))
                        .lineLimit(1)
                    Text("\(d.width)×\(d.height) @ \(Int(d.scaleFactor))×")
                        .font(.caption2)
                        .foregroundColor(.secondary)
                }
                .padding(.horizontal, 2)
            }
            .padding(8)
            .background(selected ? Color.accentColor.opacity(0.14) : Color(NSColor.controlBackgroundColor))
            .overlay(
                RoundedRectangle(cornerRadius: 10)
                    .stroke(selected ? Color.accentColor : Color.secondary.opacity(0.18), lineWidth: selected ? 2 : 1)
            )
            .cornerRadius(10)
        }
        .buttonStyle(.plain)
    }

    private func windowCard(_ w: WindowInfo) -> some View {
        let selected = state.selectedWindowId == w.windowId
        return Button {
            state.selectedWindowId = w.windowId
        } label: {
            VStack(alignment: .leading, spacing: 6) {
                ZStack(alignment: .bottomTrailing) {
                    if let img = w.thumbnailImage {
                        Image(nsImage: img)
                            .resizable()
                            .aspectRatio(16/10, contentMode: .fill)
                            .frame(height: 98)
                            .clipped()
                    } else {
                        ZStack {
                            Color.secondary.opacity(0.14)
                            if let icon = w.iconImage {
                                Image(nsImage: icon)
                                    .resizable()
                                    .aspectRatio(contentMode: .fit)
                                    .frame(width: 42, height: 42)
                            } else {
                                Image(systemName: "macwindow")
                                    .font(.system(size: 28))
                                    .foregroundColor(.secondary)
                            }
                        }
                        .frame(height: 98)
                    }
                    if let icon = w.iconImage, w.thumbnailImage != nil {
                        Image(nsImage: icon)
                            .resizable()
                            .frame(width: 22, height: 22)
                            .cornerRadius(5)
                            .shadow(radius: 2)
                            .padding(5)
                    }
                }
                .cornerRadius(7)

                VStack(alignment: .leading, spacing: 1) {
                    Text(w.title)
                        .font(.caption.weight(.semibold))
                        .lineLimit(1)
                    Text("\(w.appName) · \(Int(w.width))×\(Int(w.height))")
                        .font(.caption2)
                        .foregroundColor(.secondary)
                        .lineLimit(1)
                }
            }
            .padding(8)
            .background(selected ? Color.accentColor.opacity(0.14) : Color(NSColor.controlBackgroundColor))
            .overlay(
                RoundedRectangle(cornerRadius: 10)
                    .stroke(selected ? Color.accentColor : Color.secondary.opacity(0.18), lineWidth: selected ? 2 : 1)
            )
            .cornerRadius(10)
        }
        .buttonStyle(.plain)
    }

    private func appCard(_ a: AppInfo) -> some View {
        let selected = state.selectedBundleId == a.bundleId
        return Button {
            state.selectedBundleId = a.bundleId
        } label: {
            VStack(spacing: 6) {
                if let icon = a.iconImage {
                    Image(nsImage: icon)
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .frame(width: 48, height: 48)
                } else {
                    Image(systemName: "app.fill")
                        .font(.system(size: 40))
                        .foregroundColor(.secondary)
                        .frame(width: 48, height: 48)
                }
                Text(a.name)
                    .font(.caption.weight(.medium))
                    .lineLimit(1)
                Text(a.windowCount == 1 ? "1 window" : "\(a.windowCount) windows")
                    .font(.system(size: 10))
                    .foregroundColor(.secondary)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 10)
            .padding(.horizontal, 6)
            .background(selected ? Color.accentColor.opacity(0.14) : Color(NSColor.controlBackgroundColor))
            .overlay(
                RoundedRectangle(cornerRadius: 10)
                    .stroke(selected ? Color.accentColor : Color.secondary.opacity(0.18), lineWidth: selected ? 2 : 1)
            )
            .cornerRadius(10)
        }
        .buttonStyle(.plain)
    }

    private func emptyPlaceholder(icon: String, text: String) -> some View {
        VStack(spacing: 10) {
            Image(systemName: icon)
                .font(.system(size: 32))
                .foregroundColor(.secondary)
            Text(text)
                .font(.caption)
                .foregroundColor(.secondary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var quickToggles: some View {
        HStack(spacing: 18) {
            if let cfg = state.config {
                Toggle("System Audio", isOn: Binding(
                    get: { cfg.captureSystemAudio },
                    set: { state.config?.captureSystemAudio = $0; Task { await state.saveConfig() } }
                ))
                Toggle("Microphone", isOn: Binding(
                    get: { cfg.captureMicrophone },
                    set: { state.config?.captureMicrophone = $0; Task { await state.saveConfig() } }
                ))
                Toggle("Cursor", isOn: Binding(
                    get: { cfg.captureCursor },
                    set: { state.config?.captureCursor = $0; Task { await state.saveConfig() } }
                ))
            }
            Spacer()
            if state.status.freeDiskBytes > 0 {
                Text("Free: \(formatBytes(state.status.freeDiskBytes))")
                    .font(.caption2)
                    .foregroundColor(.secondary)
            }
        }
        .font(.caption)
        .toggleStyle(.checkbox)
    }

    private var activeRecordingCard: some View {
        VStack(spacing: 14) {
            HStack(spacing: 8) {
                Circle()
                    .fill(state.status.phase == "paused" ? Color.orange : Color.red)
                    .frame(width: 10, height: 10)
                Text(state.status.phase == "paused" ? "PAUSED" : "RECORDING")
                    .font(.caption.weight(.semibold))
                    .foregroundColor(state.status.phase == "paused" ? .orange : .red)
                Spacer()
                Text(formatDuration(state.status.elapsedSeconds))
                    .font(.system(size: 32, weight: .semibold, design: .monospaced))
            }
            HStack(spacing: 16) {
                Label("\(state.status.frameCount) frames", systemImage: "film")
                Label(formatBytes(state.status.bytesWritten), systemImage: "internaldrive")
                if state.status.freeDiskBytes > 0 {
                    Label("Free \(formatBytes(state.status.freeDiskBytes))", systemImage: "externaldrive")
                }
                Spacer()
                if let codec = state.status.codec {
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

            if state.config?.captureMicrophone == true {
                HStack {
                    Button {
                        Task { await state.toggleMicMute() }
                    } label: {
                        Label(
                            state.status.isMicMuted ? "Unmute Microphone" : "Mute Microphone",
                            systemImage: state.status.isMicMuted ? "mic.slash.fill" : "mic.fill"
                        )
                    }
                    .tint(state.status.isMicMuted ? .orange : .accentColor)
                    Spacer()
                }
            }
        }
        .padding(18)
        .background(Color.red.opacity(0.08))
        .cornerRadius(12)
    }

    private var footerControls: some View {
        HStack {
            if let cfg = state.config {
                Text("\(cfg.codec.uppercased()) · \(cfg.fps) fps · \(cfg.container.uppercased()) · Crash-safe fragments")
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
                        .frame(minWidth: 150)
                }
                .buttonStyle(.borderedProminent)
                .tint(.red)
                .disabled(state.isBusy)
            }
        }
    }
}
