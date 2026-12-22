import SwiftUI

struct SettingsView: View {
    @ObservedObject var state: RecorderState
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("Settings")
                    .font(.title3.weight(.semibold))
                Spacer()
                Button("Done") {
                    Task {
                        await state.saveConfig()
                        dismiss()
                    }
                }
            }

            if let cfg = state.config {
                Form {
                    Picker("Video Codec", selection: Binding(
                        get: { cfg.codec },
                        set: { state.config?.codec = $0 }
                    )) {
                        Text("H.264 (Best Intel & Universal)").tag("h264")
                        Text("HEVC (H.265)").tag("hevc")
                        Text("HEVC with Alpha (MOV)").tag("hevc_alpha")
                        Text("Apple ProRes 422 (MOV)").tag("prores422")
                        if state.archInfo?.supportsProresHardware == true {
                            Text("Apple ProRes 4444 (MOV)").tag("prores4444")
                        }
                    }

                    Picker("Container", selection: Binding(
                        get: { cfg.container },
                        set: { state.config?.container = $0 }
                    )) {
                        Text("MOV (QuickTime)").tag("mov")
                        Text("MP4").tag("mp4")
                    }

                    Picker("Frame Rate", selection: Binding(
                        get: { cfg.fps },
                        set: { state.config?.fps = $0 }
                    )) {
                        Text("30 fps").tag(30)
                        Text("60 fps").tag(60)
                        Text("120 fps (ProMotion)").tag(120)
                    }

                    Picker("Quality", selection: Binding(
                        get: { cfg.quality },
                        set: { state.config?.quality = $0 }
                    )) {
                        Text("High").tag("high")
                        Text("Medium").tag("medium")
                        Text("Low").tag("low")
                    }

                    Toggle("Hide QuickRecorder Window", isOn: Binding(
                        get: { cfg.hideSelf },
                        set: { state.config?.hideSelf = $0 }
                    ))

                    Toggle("Include Menu Bar", isOn: Binding(
                        get: { cfg.includeMenuBar },
                        set: { state.config?.includeMenuBar = $0 }
                    ))

                    Toggle("Show Floating Control Bar While Recording", isOn: $state.showFloatingBar)

                    TextField("Output Folder", text: Binding(
                        get: { cfg.outputDir },
                        set: { state.config?.outputDir = $0 }
                    ))
                }
            }

            if let arch = state.archInfo {
                Divider()
                VStack(alignment: .leading, spacing: 2) {
                    Text("Engine: Rust + ScreenCaptureKit (\(arch.archLabel))")
                        .font(.caption.weight(.medium))
                    Text("CPU: \(arch.cpuBrand) (\(arch.logicalCores) cores)")
                        .font(.caption2)
                        .foregroundColor(.secondary)
                    Text("Preferred Codec: \(arch.preferredCodec.uppercased()) · Hardware HEVC Alpha: \(arch.supportsHardwareHevcAlpha ? "Yes" : "Software")")
                        .font(.caption2)
                        .foregroundColor(.secondary)
                }
            }
        }
        .padding(18)
        .frame(width: 440)
    }
}
