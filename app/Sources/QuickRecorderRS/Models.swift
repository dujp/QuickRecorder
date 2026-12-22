import Foundation

struct ArchInfo: Codable, Equatable {
    let arch: String
    let archLabel: String
    let cpuBrand: String
    let osVersion: String
    let logicalCores: Int
    let isRosetta: Bool
    let preferredCodec: String
    let supportsHardwareHevcAlpha: Bool
    let supportsProresHardware: Bool
    let supportsPresenterOverlay: Bool
    let supportedCodecs: [String]

    enum CodingKeys: String, CodingKey {
        case arch
        case archLabel = "arch_label"
        case cpuBrand = "cpu_brand"
        case osVersion = "os_version"
        case logicalCores = "logical_cores"
        case isRosetta = "is_rosetta"
        case preferredCodec = "preferred_codec"
        case supportsHardwareHevcAlpha = "supports_hardware_hevc_alpha"
        case supportsProresHardware = "supports_prores_hardware"
        case supportsPresenterOverlay = "supports_presenter_overlay"
        case supportedCodecs = "supported_codecs"
    }
}

struct PermissionStatus: Codable, Equatable {
    let screenRecording: Bool
    let microphone: Bool
    let camera: Bool

    enum CodingKeys: String, CodingKey {
        case screenRecording = "screen_recording"
        case microphone
        case camera
    }
}

struct DisplayInfo: Codable, Identifiable, Hashable {
    var id: UInt32 { displayId }
    let displayId: UInt32
    let name: String
    let width: UInt32
    let height: UInt32
    let x: Double
    let y: Double
    let isMain: Bool
    let scaleFactor: Double

    enum CodingKeys: String, CodingKey {
        case displayId = "display_id"
        case name, width, height, x, y
        case isMain = "is_main"
        case scaleFactor = "scale_factor"
    }
}

struct WindowInfo: Codable, Identifiable, Hashable {
    var id: UInt32 { windowId }
    let windowId: UInt32
    let title: String
    let appName: String
    let bundleId: String
    let pid: Int32
    let x: Double
    let y: Double
    let width: Double
    let height: Double
    let isOnScreen: Bool

    enum CodingKeys: String, CodingKey {
        case windowId = "window_id"
        case title
        case appName = "app_name"
        case bundleId = "bundle_id"
        case pid, x, y, width, height
        case isOnScreen = "is_on_screen"
    }
}

struct AppInfo: Codable, Identifiable, Hashable {
    var id: String { bundleId }
    let bundleId: String
    let name: String
    let pid: Int32

    enum CodingKeys: String, CodingKey {
        case bundleId = "bundle_id"
        case name, pid
    }
}

struct AudioDeviceInfo: Codable, Identifiable, Hashable {
    let id: String
    let name: String
    let isDefault: Bool
    let isInput: Bool

    enum CodingKeys: String, CodingKey {
        case id, name
        case isDefault = "is_default"
        case isInput = "is_input"
    }
}

struct RecordingConfig: Codable, Equatable {
    var outputDir: String
    var filenamePrefix: String
    var container: String
    var codec: String
    var audioFormat: String
    var quality: String
    var fps: Int
    var scaleFactor: Double
    var captureCursor: Bool
    var captureSystemAudio: Bool
    var captureMicrophone: Bool
    var microphoneDeviceId: String?
    var mergeMicToMainTrack: Bool
    var hideSelf: Bool
    var excludeDesktopFiles: Bool
    var includeMenuBar: Bool
    var countdownSeconds: Int
    var autoStopSeconds: Int
    var backgroundHex: String?

    enum CodingKeys: String, CodingKey {
        case outputDir = "output_dir"
        case filenamePrefix = "filename_prefix"
        case container, codec
        case audioFormat = "audio_format"
        case quality, fps
        case scaleFactor = "scale_factor"
        case captureCursor = "capture_cursor"
        case captureSystemAudio = "capture_system_audio"
        case captureMicrophone = "capture_microphone"
        case microphoneDeviceId = "microphone_device_id"
        case mergeMicToMainTrack = "merge_mic_to_main_track"
        case hideSelf = "hide_self"
        case excludeDesktopFiles = "exclude_desktop_files"
        case includeMenuBar = "include_menu_bar"
        case countdownSeconds = "countdown_seconds"
        case autoStopSeconds = "auto_stop_seconds"
        case backgroundHex = "background_hex"
    }
}

struct RecordingStatus: Codable, Equatable {
    let phase: String
    let elapsedSeconds: Double
    let outputPath: String?
    let frameCount: UInt64
    let audioSampleCount: UInt64
    let bytesWritten: UInt64
    let width: UInt32
    let height: UInt32
    let codec: String?
    let lastError: String?

    static let idle = RecordingStatus(
        phase: "idle",
        elapsedSeconds: 0,
        outputPath: nil,
        frameCount: 0,
        audioSampleCount: 0,
        bytesWritten: 0,
        width: 0,
        height: 0,
        codec: nil,
        lastError: nil
    )

    enum CodingKeys: String, CodingKey {
        case phase
        case elapsedSeconds = "elapsed_seconds"
        case outputPath = "output_path"
        case frameCount = "frame_count"
        case audioSampleCount = "audio_sample_count"
        case bytesWritten = "bytes_written"
        case width, height, codec
        case lastError = "last_error"
    }
}

enum CaptureTab: String, CaseIterable, Identifiable {
    case display = "Screen"
    case window = "Window"
    case app = "App"
    case area = "Area"
    case audio = "Audio"

    var id: String { rawValue }
    var symbol: String {
        switch self {
        case .display: return "display"
        case .window: return "macwindow"
        case .app: return "square.grid.2x2"
        case .area: return "crop"
        case .audio: return "waveform"
        }
    }
}

func formatDuration(_ seconds: Double) -> String {
    let total = max(0, Int(seconds))
    let h = total / 3600
    let m = (total % 3600) / 60
    let s = total % 60
    if h > 0 {
        return String(format: "%02d:%02d:%02d", h, m, s)
    }
    return String(format: "%02d:%02d", m, s)
}

func formatBytes(_ bytes: UInt64) -> String {
    let fmt = ByteCountFormatter()
    fmt.allowedUnits = [.useKB, .useMB, .useGB]
    fmt.countStyle = .file
    return fmt.string(fromByteCount: Int64(bytes))
}
