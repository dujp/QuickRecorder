use crate::config::{CaptureMode, RecordingConfig};
use std::path::PathBuf;
use time::macros::format_description;
use time::OffsetDateTime;

pub fn sanitize_filename(input: &str) -> String {
    let cleaned: String = input
        .chars()
        .map(|c| match c {
            '/' | '\\' | ':' | '*' | '?' | '"' | '<' | '>' | '|' => '_',
            c if c.is_control() => '_',
            other => other,
        })
        .collect();
    let trimmed = cleaned.trim().trim_matches('.');
    if trimmed.is_empty() {
        "QuickRecorder".to_string()
    } else {
        trimmed.chars().take(64).collect()
    }
}

pub fn build_output_path(
    config: &RecordingConfig,
    mode: CaptureMode,
    tag: Option<&str>,
) -> PathBuf {
    let now = OffsetDateTime::now_local().unwrap_or_else(|_| OffsetDateTime::now_utc());
    let fmt = format_description!("[year]-[month]-[day]_[hour]-[minute]-[second]");
    let stamp = now.format(&fmt).unwrap_or_else(|_| "recording".to_string());

    let prefix = sanitize_filename(&config.filename_prefix);
    let ext = config.effective_extension(mode);
    let name = match tag.map(sanitize_filename).filter(|s| !s.is_empty()) {
        Some(t) => format!("{prefix}_{t}_{stamp}.{ext}"),
        None => format!("{prefix}_{stamp}.{ext}"),
    };
    let mut candidate = config.output_dir.join(name);

    if candidate.exists() {
        let mut idx = 1u32;
        loop {
            let suffixed = match tag.map(sanitize_filename).filter(|s| !s.is_empty()) {
                Some(t) => format!("{prefix}_{t}_{stamp}_{idx}.{ext}"),
                None => format!("{prefix}_{stamp}_{idx}.{ext}"),
            };
            let next = config.output_dir.join(suffixed);
            if !next.exists() {
                candidate = next;
                break;
            }
            idx += 1;
        }
    }
    candidate
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn sanitizes_unsafe_chars() {
        assert_eq!(sanitize_filename("My:Screen/Cap*1"), "My_Screen_Cap_1");
        assert_eq!(sanitize_filename("   ...  "), "QuickRecorder");
    }

    #[test]
    fn builds_valid_output_path() {
        let dir = tempfile::tempdir().unwrap();
        let mut cfg = RecordingConfig::default();
        cfg.output_dir = dir.path().to_path_buf();
        let p = build_output_path(&cfg, CaptureMode::Display, Some("Main"));
        assert!(p.starts_with(dir.path()));
        let fname = p.file_name().unwrap().to_string_lossy();
        assert!(fname.starts_with("QuickRecorder_Main_"));
    }
}
