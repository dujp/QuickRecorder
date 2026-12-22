use crate::config::{RecordingConfig, RecordingTarget};
use serde::{Deserialize, Serialize};
use serde_json::Value;

pub const PROTOCOL_VERSION: u32 = 1;

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct Request {
    pub id: String,
    #[serde(flatten)]
    pub command: Command,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(tag = "op", content = "payload", rename_all = "kebab-case")]
pub enum Command {
    Ping,
    ArchInfo,
    Permissions,
    RequestPermissions,
    ListDisplays,
    ListWindows,
    ListApps,
    ListAudioDevices,
    GetConfig,
    SaveConfig(RecordingConfig),
    StartRecording {
        target: RecordingTarget,
        #[serde(default)]
        config: Option<RecordingConfig>,
        #[serde(default)]
        output_path: Option<String>,
    },
    PauseRecording,
    ResumeRecording,
    StopRecording,
    SetMicMuted {
        muted: bool,
    },
    Status,
    OpenOutputDir,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct Response {
    pub id: String,
    pub ok: bool,
    pub protocol_version: u32,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub data: Option<Value>,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub error: Option<ResponseError>,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct ResponseError {
    pub code: String,
    pub message: String,
}

impl Response {
    pub fn ok<T: Serialize>(id: impl Into<String>, value: &T) -> Self {
        Self {
            id: id.into(),
            ok: true,
            protocol_version: PROTOCOL_VERSION,
            data: serde_json::to_value(value).ok(),
            error: None,
        }
    }

    pub fn err(id: impl Into<String>, code: impl Into<String>, message: impl Into<String>) -> Self {
        Self {
            id: id.into(),
            ok: false,
            protocol_version: PROTOCOL_VERSION,
            data: None,
            error: Some(ResponseError {
                code: code.into(),
                message: message.into(),
            }),
        }
    }
}
