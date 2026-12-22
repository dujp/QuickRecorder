use serde::{Deserialize, Serialize};

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct DisplayInfo {
    pub display_id: u32,
    pub name: String,
    pub width: u32,
    pub height: u32,
    pub x: f64,
    pub y: f64,
    pub is_main: bool,
    pub scale_factor: f64,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub thumbnail_b64: Option<String>,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct WindowInfo {
    pub window_id: u32,
    pub title: String,
    pub app_name: String,
    pub bundle_id: String,
    pub pid: i32,
    pub x: f64,
    pub y: f64,
    pub width: f64,
    pub height: f64,
    pub is_on_screen: bool,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub thumbnail_b64: Option<String>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub icon_b64: Option<String>,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct AppInfo {
    pub bundle_id: String,
    pub name: String,
    pub pid: i32,
    #[serde(default)]
    pub window_count: u32,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub icon_b64: Option<String>,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct AudioDeviceInfo {
    pub id: String,
    pub name: String,
    pub is_default: bool,
    pub is_input: bool,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct PermissionStatus {
    pub screen_recording: bool,
    pub microphone: bool,
    pub camera: bool,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum RecordingPhase {
    Idle,
    Recording,
    Paused,
    Finalizing,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct RecordingStatus {
    pub phase: RecordingPhase,
    pub elapsed_seconds: f64,
    pub output_path: Option<String>,
    pub frame_count: u64,
    pub audio_sample_count: u64,
    pub bytes_written: u64,
    pub width: u32,
    pub height: u32,
    pub codec: Option<String>,
    pub last_error: Option<String>,
    #[serde(default)]
    pub is_mic_muted: bool,
    #[serde(default)]
    pub free_disk_bytes: u64,
}

impl Default for RecordingStatus {
    fn default() -> Self {
        Self {
            phase: RecordingPhase::Idle,
            elapsed_seconds: 0.0,
            output_path: None,
            frame_count: 0,
            audio_sample_count: 0,
            bytes_written: 0,
            width: 0,
            height: 0,
            codec: None,
            last_error: None,
            is_mic_muted: false,
            free_disk_bytes: 0,
        }
    }
}
