use qr_core::{
    build_output_path, detect_host_arch, AppInfo, AudioDeviceInfo, CaptureMode, DisplayInfo,
    PermissionStatus, QrError, RecordingConfig, RecordingStatus, RecordingTarget, WindowInfo,
};
use serde_json::json;
use std::ffi::{CStr, CString};
use std::os::raw::c_char;
use std::path::PathBuf;

#[cfg(target_os = "macos")]
extern "C" {
    fn qr_free_string(ptr: *mut c_char);
    fn qr_check_permissions_json() -> *mut c_char;
    fn qr_request_permissions_json() -> *mut c_char;
    fn qr_list_displays_json() -> *mut c_char;
    fn qr_list_windows_json() -> *mut c_char;
    fn qr_list_apps_json() -> *mut c_char;
    fn qr_list_audio_devices_json() -> *mut c_char;
    fn qr_start_recording(params_json: *const c_char) -> *mut c_char;
    fn qr_pause_recording() -> *mut c_char;
    fn qr_resume_recording() -> *mut c_char;
    fn qr_set_mic_muted(muted: i32);
    fn qr_stop_recording_json() -> *mut c_char;
    fn qr_get_status_json() -> *mut c_char;
}

#[cfg(target_os = "macos")]
fn take_c_string(ptr: *mut c_char) -> String {
    if ptr.is_null() {
        return String::new();
    }
    let s = unsafe { CStr::from_ptr(ptr) }.to_string_lossy().into_owned();
    unsafe { qr_free_string(ptr) };
    s
}

#[cfg(target_os = "macos")]
fn take_opt_error(ptr: *mut c_char) -> Option<String> {
    if ptr.is_null() {
        return None;
    }
    Some(take_c_string(ptr))
}

pub fn check_permissions() -> Result<PermissionStatus, QrError> {
    #[cfg(target_os = "macos")]
    {
        let raw = take_c_string(unsafe { qr_check_permissions_json() });
        Ok(serde_json::from_str(&raw)?)
    }
    #[cfg(not(target_os = "macos"))]
    {
        Ok(PermissionStatus {
            screen_recording: false,
            microphone: false,
            camera: false,
        })
    }
}

pub fn request_permissions() -> Result<PermissionStatus, QrError> {
    #[cfg(target_os = "macos")]
    {
        let raw = take_c_string(unsafe { qr_request_permissions_json() });
        Ok(serde_json::from_str(&raw)?)
    }
    #[cfg(not(target_os = "macos"))]
    {
        Err(QrError::Capture("macOS only".into()))
    }
}

pub fn list_displays() -> Result<Vec<DisplayInfo>, QrError> {
    #[cfg(target_os = "macos")]
    {
        let raw = take_c_string(unsafe { qr_list_displays_json() });
        Ok(serde_json::from_str(&raw)?)
    }
    #[cfg(not(target_os = "macos"))]
    {
        Ok(vec![])
    }
}

pub fn list_windows() -> Result<Vec<WindowInfo>, QrError> {
    #[cfg(target_os = "macos")]
    {
        let raw = take_c_string(unsafe { qr_list_windows_json() });
        Ok(serde_json::from_str(&raw)?)
    }
    #[cfg(not(target_os = "macos"))]
    {
        Ok(vec![])
    }
}

pub fn list_apps() -> Result<Vec<AppInfo>, QrError> {
    #[cfg(target_os = "macos")]
    {
        let raw = take_c_string(unsafe { qr_list_apps_json() });
        Ok(serde_json::from_str(&raw)?)
    }
    #[cfg(not(target_os = "macos"))]
    {
        Ok(vec![])
    }
}

pub fn list_audio_devices() -> Result<Vec<AudioDeviceInfo>, QrError> {
    #[cfg(target_os = "macos")]
    {
        let raw = take_c_string(unsafe { qr_list_audio_devices_json() });
        Ok(serde_json::from_str(&raw)?)
    }
    #[cfg(not(target_os = "macos"))]
    {
        Ok(vec![])
    }
}

pub fn start_recording(
    target: &RecordingTarget,
    config: &RecordingConfig,
    explicit_output: Option<PathBuf>,
) -> Result<RecordingStatus, QrError> {
    #[cfg(target_os = "macos")]
    {
        let cfg = config.clone().normalized();
        let mode = match target {
            RecordingTarget::Display { .. } => CaptureMode::Display,
            RecordingTarget::Window { .. } => CaptureMode::Window,
            RecordingTarget::Application { .. } => CaptureMode::Application,
            RecordingTarget::Area { .. } => CaptureMode::Area,
            RecordingTarget::AudioOnly { .. } => CaptureMode::AudioOnly,
        };
        let tag = match target {
            RecordingTarget::Display { display_id } => Some(format!("Display{display_id}")),
            RecordingTarget::Window { window_id } => Some(format!("Win{window_id}")),
            RecordingTarget::Application { bundle_id, .. } => {
                bundle_id.split('.').last().map(ToString::to_string)
            }
            RecordingTarget::Area { .. } => Some("Area".to_string()),
            RecordingTarget::AudioOnly { .. } => Some("Audio".to_string()),
        };

        let out_path = explicit_output.unwrap_or_else(|| build_output_path(&cfg, mode, tag.as_deref()));
        let arch = detect_host_arch();
        let est_bitrate = cfg.quality.bitrate_bps(1920, 1080, cfg.fps, cfg.codec, arch.arch);

        let params = json!({
            "target": target,
            "output_path": out_path.to_string_lossy(),
            "codec": cfg.codec.as_str(),
            "container": cfg.container.extension(),
            "fps": cfg.fps,
            "scale_factor": cfg.scale_factor,
            "bitrate_bps": est_bitrate,
            "capture_cursor": cfg.capture_cursor,
            "capture_system_audio": cfg.capture_system_audio,
            "capture_microphone": cfg.capture_microphone,
            "microphone_device_id": cfg.microphone_device_id,
            "hide_self": cfg.hide_self,
            "include_menu_bar": cfg.include_menu_bar,
        });

        let c_params = CString::new(params.to_string())
            .map_err(|e| QrError::Capture(format!("invalid json string: {e}")))?;
        if let Some(err) = take_opt_error(unsafe { qr_start_recording(c_params.as_ptr()) }) {
            return Err(QrError::Capture(err));
        }
        status()
    }
    #[cfg(not(target_os = "macos"))]
    {
        let _ = (target, config, explicit_output);
        Err(QrError::Capture("macOS only".into()))
    }
}

pub fn pause_recording() -> Result<RecordingStatus, QrError> {
    #[cfg(target_os = "macos")]
    {
        if let Some(err) = take_opt_error(unsafe { qr_pause_recording() }) {
            return Err(QrError::Capture(err));
        }
        status()
    }
    #[cfg(not(target_os = "macos"))]
    {
        Err(QrError::Capture("macOS only".into()))
    }
}

pub fn resume_recording() -> Result<RecordingStatus, QrError> {
    #[cfg(target_os = "macos")]
    {
        if let Some(err) = take_opt_error(unsafe { qr_resume_recording() }) {
            return Err(QrError::Capture(err));
        }
        status()
    }
    #[cfg(not(target_os = "macos"))]
    {
        Err(QrError::Capture("macOS only".into()))
    }
}

pub fn set_mic_muted(muted: bool) -> Result<RecordingStatus, QrError> {
    #[cfg(target_os = "macos")]
    {
        unsafe { qr_set_mic_muted(if muted { 1 } else { 0 }) };
        status()
    }
    #[cfg(not(target_os = "macos"))]
    {
        let _ = muted;
        Ok(RecordingStatus::default())
    }
}

pub fn stop_recording() -> Result<RecordingStatus, QrError> {
    #[cfg(target_os = "macos")]
    {
        let raw = take_c_string(unsafe { qr_stop_recording_json() });
        Ok(serde_json::from_str(&raw)?)
    }
    #[cfg(not(target_os = "macos"))]
    {
        Ok(RecordingStatus::default())
    }
}

pub fn status() -> Result<RecordingStatus, QrError> {
    #[cfg(target_os = "macos")]
    {
        let raw = take_c_string(unsafe { qr_get_status_json() });
        Ok(serde_json::from_str(&raw)?)
    }
    #[cfg(not(target_os = "macos"))]
    {
        Ok(RecordingStatus::default())
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn lists_displays_and_checks_permissions() {
        let perms = check_permissions().unwrap();
        let _ = perms.screen_recording;
        let displays = list_displays().unwrap();
        #[cfg(target_os = "macos")]
        assert!(!displays.is_empty());
        let st = status().unwrap();
        assert_eq!(st.phase, qr_core::RecordingPhase::Idle);
    }
}
