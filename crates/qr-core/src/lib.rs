pub mod arch;
pub mod config;
pub mod model;
pub mod naming;
pub mod protocol;

pub use arch::{detect_host_arch, ArchInfo, CpuArch};
pub use config::{
    AudioFormat, CaptureMode, CaptureQuality, ContainerFormat, RecordingConfig,
    RecordingTarget, RectArea, VideoCodec,
};
pub use model::{
    AppInfo, AudioDeviceInfo, DisplayInfo, PermissionStatus, RecordingPhase, RecordingStatus,
    WindowInfo,
};
pub use naming::{build_output_path, sanitize_filename};
pub use protocol::{Request, Response, ResponseError, PROTOCOL_VERSION};

#[derive(Debug, thiserror::Error)]
pub enum QrError {
    #[error("permission denied: {0}")]
    PermissionDenied(String),
    #[error("invalid target: {0}")]
    InvalidTarget(String),
    #[error("capture error: {0}")]
    Capture(String),
    #[error("already recording")]
    AlreadyRecording,
    #[error("not recording")]
    NotRecording,
    #[error("io error: {0}")]
    Io(#[from] std::io::Error),
    #[error("serialization error: {0}")]
    Serde(#[from] serde_json::Error),
}
