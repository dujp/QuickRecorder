use crate::config::VideoCodec;
use serde::{Deserialize, Serialize};
use std::ffi::{CStr, CString};

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum CpuArch {
    X86_64,
    Arm64,
    Unknown,
}

impl CpuArch {
    pub fn label(self) -> &'static str {
        match self {
            CpuArch::X86_64 => "Intel (x86_64)",
            CpuArch::Arm64 => "Apple Silicon (arm64)",
            CpuArch::Unknown => "Unknown",
        }
    }

    pub fn is_apple_silicon(self) -> bool {
        matches!(self, CpuArch::Arm64)
    }
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct ArchInfo {
    pub arch: CpuArch,
    pub arch_label: String,
    pub cpu_brand: String,
    pub os_version: String,
    pub logical_cores: u32,
    pub is_rosetta: bool,
    pub preferred_codec: VideoCodec,
    pub supports_hardware_hevc_alpha: bool,
    pub supports_prores_hardware: bool,
    pub supports_presenter_overlay: bool,
    pub supported_codecs: Vec<VideoCodec>,
}

pub fn detect_host_arch() -> ArchInfo {
    let compile_arch = if cfg!(target_arch = "aarch64") {
        CpuArch::Arm64
    } else if cfg!(target_arch = "x86_64") {
        CpuArch::X86_64
    } else {
        CpuArch::Unknown
    };

    let cpu_brand = sysctl_string("machdep.cpu.brand_string")
        .unwrap_or_else(|| compile_arch.label().to_string());
    let os_version = sysctl_string("kern.osproductversion").unwrap_or_else(|| "unknown".into());
    let logical_cores = sysctl_i32("hw.logicalcpu").unwrap_or(1).max(1) as u32;
    let is_rosetta = sysctl_i32("sysctl.proc_translated").unwrap_or(0) == 1;

    let effective_arch = if is_rosetta {
        CpuArch::Arm64
    } else {
        compile_arch
    };

    let major_os = os_version
        .split('.')
        .next()
        .and_then(|s| s.parse::<u32>().ok())
        .unwrap_or(0);

    let is_apple_silicon = effective_arch.is_apple_silicon();
    let supports_hardware_hevc_alpha = is_apple_silicon;
    let supports_prores_hardware = is_apple_silicon;
    let supports_presenter_overlay = major_os >= 14;

    let supported_codecs = if is_apple_silicon {
        vec![
            VideoCodec::H264,
            VideoCodec::Hevc,
            VideoCodec::HevcAlpha,
            VideoCodec::ProRes422,
            VideoCodec::ProRes4444,
        ]
    } else {
        // Intel Macs reliably support H.264 and HEVC via VideoToolbox/software fallback.
        // ProRes is supported in software; HEVC with Alpha is slower on Intel so placed last.
        vec![
            VideoCodec::H264,
            VideoCodec::Hevc,
            VideoCodec::ProRes422,
            VideoCodec::HevcAlpha,
        ]
    };

    let preferred_codec = if is_apple_silicon {
        VideoCodec::Hevc
    } else {
        VideoCodec::H264
    };

    ArchInfo {
        arch: effective_arch,
        arch_label: effective_arch.label().to_string(),
        cpu_brand,
        os_version,
        logical_cores,
        is_rosetta,
        preferred_codec,
        supports_hardware_hevc_alpha,
        supports_prores_hardware,
        supports_presenter_overlay,
        supported_codecs,
    }
}

#[cfg(target_os = "macos")]
fn sysctl_string(name: &str) -> Option<String> {
    let cname = CString::new(name).ok()?;
    let mut size: usize = 0;
    let ret = unsafe {
        libc::sysctlbyname(
            cname.as_ptr(),
            std::ptr::null_mut(),
            &mut size,
            std::ptr::null_mut(),
            0,
        )
    };
    if ret != 0 || size == 0 {
        return None;
    }
    let mut buf = vec![0u8; size];
    let ret = unsafe {
        libc::sysctlbyname(
            cname.as_ptr(),
            buf.as_mut_ptr() as *mut libc::c_void,
            &mut size,
            std::ptr::null_mut(),
            0,
        )
    };
    if ret != 0 {
        return None;
    }
    let cstr = unsafe { CStr::from_ptr(buf.as_ptr() as *const libc::c_char) };
    Some(cstr.to_string_lossy().trim().to_string())
}

#[cfg(not(target_os = "macos"))]
fn sysctl_string(_name: &str) -> Option<String> {
    None
}

#[cfg(target_os = "macos")]
fn sysctl_i32(name: &str) -> Option<i32> {
    let cname = CString::new(name).ok()?;
    let mut value: i32 = 0;
    let mut size = std::mem::size_of::<i32>();
    let ret = unsafe {
        libc::sysctlbyname(
            cname.as_ptr(),
            &mut value as *mut i32 as *mut libc::c_void,
            &mut size,
            std::ptr::null_mut(),
            0,
        )
    };
    if ret != 0 {
        None
    } else {
        Some(value)
    }
}

#[cfg(not(target_os = "macos"))]
fn sysctl_i32(_name: &str) -> Option<i32> {
    None
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn detects_arch_and_supported_codecs() {
        let info = detect_host_arch();
        assert!(info.logical_cores >= 1);
        assert!(!info.supported_codecs.is_empty());
        assert!(info.supported_codecs.contains(&VideoCodec::H264));
        assert!(info.supported_codecs.contains(&VideoCodec::Hevc));
    }
}
