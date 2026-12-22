use crate::arch::CpuArch;
use serde::{Deserialize, Serialize};
use std::fs;
use std::path::{Path, PathBuf};

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum CaptureMode {
    Display,
    Window,
    Application,
    Area,
    AudioOnly,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum VideoCodec {
    H264,
    Hevc,
    HevcAlpha,
    #[serde(rename = "prores422")]
    ProRes422,
    #[serde(rename = "prores4444")]
    ProRes4444,
}

impl VideoCodec {
    pub fn as_str(self) -> &'static str {
        match self {
            VideoCodec::H264 => "h264",
            VideoCodec::Hevc => "hevc",
            VideoCodec::HevcAlpha => "hevc_alpha",
            VideoCodec::ProRes422 => "prores422",
            VideoCodec::ProRes4444 => "prores4444",
        }
    }

    pub fn requires_mov(self) -> bool {
        matches!(
            self,
            VideoCodec::HevcAlpha | VideoCodec::ProRes422 | VideoCodec::ProRes4444
        )
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum AudioFormat {
    Aac,
    Alac,
    Wav,
    Flac,
}

impl AudioFormat {
    pub fn extension(self) -> &'static str {
        match self {
            AudioFormat::Aac => "m4a",
            AudioFormat::Alac => "m4a",
            AudioFormat::Wav => "wav",
            AudioFormat::Flac => "flac",
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum ContainerFormat {
    Mov,
    Mp4,
}

impl ContainerFormat {
    pub fn extension(self) -> &'static str {
        match self {
            ContainerFormat::Mov => "mov",
            ContainerFormat::Mp4 => "mp4",
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum CaptureQuality {
    High,
    Medium,
    Low,
}

impl CaptureQuality {
    /// Returns target bits per pixel per second factor calibrated for VideoToolbox.
    pub fn bitrate_bps(self, width: u32, height: u32, fps: u32, codec: VideoCodec, arch: CpuArch) -> u64 {
        let pixels = (width.max(640) as u64) * (height.max(360) as u64);
        let base_bpp = match self {
            CaptureQuality::High => 0.14,
            CaptureQuality::Medium => 0.08,
            CaptureQuality::Low => 0.045,
        };
        let codec_factor = match codec {
            VideoCodec::H264 => 1.0,
            VideoCodec::Hevc => 0.65,
            VideoCodec::HevcAlpha => 0.85,
            VideoCodec::ProRes422 | VideoCodec::ProRes4444 => 2.5,
        };
        // Slight headroom on Intel where hardware encoder efficiency is slightly lower than M-series.
        let arch_factor = if arch.is_apple_silicon() { 1.0 } else { 1.15 };
        let bps = (pixels as f64) * (fps.clamp(1, 120) as f64) * base_bpp * codec_factor * arch_factor;
        (bps as u64).clamp(1_500_000, 120_000_000)
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Serialize, Deserialize)]
pub struct RectArea {
    pub x: f64,
    pub y: f64,
    pub width: f64,
    pub height: f64,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(tag = "type", rename_all = "snake_case")]
pub enum RecordingTarget {
    Display { display_id: u32 },
    Window { window_id: u32 },
    Application { display_id: u32, bundle_id: String },
    Area { display_id: u32, rect: RectArea },
    AudioOnly { display_id: u32 },
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(default)]
pub struct RecordingConfig {
    pub output_dir: PathBuf,
    pub filename_prefix: String,
    pub container: ContainerFormat,
    pub codec: VideoCodec,
    pub audio_format: AudioFormat,
    pub quality: CaptureQuality,
    pub fps: u32,
    pub scale_factor: f64,
    pub capture_cursor: bool,
    pub capture_system_audio: bool,
    pub capture_microphone: bool,
    pub microphone_device_id: Option<String>,
    pub merge_mic_to_main_track: bool,
    pub hide_self: bool,
    pub exclude_desktop_files: bool,
    pub include_menu_bar: bool,
    pub countdown_seconds: u32,
    pub auto_stop_seconds: u32,
    pub background_hex: Option<String>,
}

impl Default for RecordingConfig {
    fn default() -> Self {
        let arch = crate::arch::detect_host_arch();
        let default_dir = default_output_dir();
        Self {
            output_dir: default_dir,
            filename_prefix: "QuickRecorder".to_string(),
            container: ContainerFormat::Mov,
            codec: arch.preferred_codec,
            audio_format: AudioFormat::Aac,
            quality: CaptureQuality::High,
            fps: 60,
            scale_factor: 1.0,
            capture_cursor: true,
            capture_system_audio: true,
            capture_microphone: false,
            microphone_device_id: None,
            merge_mic_to_main_track: true,
            hide_self: true,
            exclude_desktop_files: false,
            include_menu_bar: true,
            countdown_seconds: 0,
            auto_stop_seconds: 0,
            background_hex: None,
        }
    }
}

impl RecordingConfig {
    pub fn normalized(mut self) -> Self {
        self.fps = self.fps.clamp(10, 120);
        self.scale_factor = self.scale_factor.clamp(0.25, 2.0);
        self.countdown_seconds = self.countdown_seconds.min(60);
        if self.codec.requires_mov() {
            self.container = ContainerFormat::Mov;
        }
        if self.filename_prefix.trim().is_empty() {
            self.filename_prefix = "QuickRecorder".to_string();
        }
        self
    }

    pub fn effective_extension(&self, mode: CaptureMode) -> &'static str {
        if mode == CaptureMode::AudioOnly {
            self.audio_format.extension()
        } else if self.codec.requires_mov() {
            "mov"
        } else {
            self.container.extension()
        }
    }

    pub fn config_file_path() -> PathBuf {
        let home = std::env::var_os("HOME")
            .map(PathBuf::from)
            .unwrap_or_else(|| PathBuf::from("."));
        home.join("Library")
            .join("Application Support")
            .join("QuickRecorderRS")
            .join("config.json")
    }

    pub fn load_or_default(path: &Path) -> Self {
        fs::read_to_string(path)
            .ok()
            .and_then(|raw| serde_json::from_str::<RecordingConfig>(&raw).ok())
            .map(Self::normalized)
            .unwrap_or_default()
    }

    pub fn save(&self, path: &Path) -> std::io::Result<()> {
        if let Some(parent) = path.parent() {
            fs::create_dir_all(parent)?;
        }
        let json = serde_json::to_string_pretty(&self.clone().normalized())
            .map_err(|e| std::io::Error::new(std::io::ErrorKind::InvalidData, e))?;
        fs::write(path, json)
    }
}

pub fn default_output_dir() -> PathBuf {
    let home = std::env::var_os("HOME")
        .map(PathBuf::from)
        .unwrap_or_else(|| PathBuf::from("."));
    let movies = home.join("Movies").join("QuickRecorderRS");
    if movies.exists() || home.join("Movies").exists() {
        movies
    } else {
        home.join("Desktop")
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn normalizes_hevc_alpha_to_mov() {
        let mut cfg = RecordingConfig::default();
        cfg.container = ContainerFormat::Mp4;
        cfg.codec = VideoCodec::HevcAlpha;
        let norm = cfg.normalized();
        assert_eq!(norm.container, ContainerFormat::Mov);
        assert_eq!(norm.effective_extension(CaptureMode::Display), "mov");
    }

    #[test]
    fn bitrate_scales_with_resolution_and_arch() {
        let arm_bps = CaptureQuality::High.bitrate_bps(1920, 1080, 60, VideoCodec::Hevc, CpuArch::Arm64);
        let intel_bps = CaptureQuality::High.bitrate_bps(1920, 1080, 60, VideoCodec::Hevc, CpuArch::X86_64);
        assert!(arm_bps > 0);
        assert!(intel_bps >= arm_bps);
    }

    #[test]
    fn config_roundtrip_persistence() {
        let dir = tempfile::tempdir().unwrap();
        let path = dir.path().join("config.json");
        let mut cfg = RecordingConfig::default();
        cfg.fps = 30;
        cfg.capture_microphone = true;
        cfg.save(&path).unwrap();
        let loaded = RecordingConfig::load_or_default(&path);
        assert_eq!(loaded.fps, 30);
        assert!(loaded.capture_microphone);
    }
}
