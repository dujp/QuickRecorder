use std::env;
use std::path::PathBuf;
use std::process::Command;

fn main() {
    let target_os = env::var("CARGO_CFG_TARGET_OS").unwrap_or_default();
    if target_os != "macos" {
        return;
    }

    let target_arch = env::var("CARGO_CFG_TARGET_ARCH").unwrap_or_default();
    let clang_arch = match target_arch.as_str() {
        "aarch64" => "arm64",
        "x86_64" => "x86_64",
        other => other,
    };

    let out_dir = PathBuf::from(env::var("OUT_DIR").expect("OUT_DIR not set"));
    let obj_path = out_dir.join("bridge.o");
    let lib_path = out_dir.join("libqr_bridge.a");
    let mod_cache = out_dir.join("module-cache");

    println!("cargo:rerun-if-changed=native/bridge.h");
    println!("cargo:rerun-if-changed=native/bridge.m");

    let status = Command::new("xcrun")
        .args([
            "clang",
            "-arch",
            clang_arch,
            "-mmacosx-version-min=12.3",
            "-fobjc-arc",
            "-fmodules",
        ])
        .arg(format!("-fmodules-cache-path={}", mod_cache.display()))
        .args([
            "-O2",
            "-Wall",
            "-Wextra",
            "-Wno-unused-parameter",
            "-Wno-deprecated-declarations",
            "-c",
            "native/bridge.m",
            "-I",
            "native",
            "-o",
        ])
        .arg(&obj_path)
        .status()
        .expect("failed to invoke xcrun clang");
    assert!(status.success(), "clang failed to compile native/bridge.m");

    let status = Command::new("xcrun")
        .args(["ar", "rcs"])
        .arg(&lib_path)
        .arg(&obj_path)
        .status()
        .expect("failed to invoke xcrun ar");
    assert!(status.success(), "ar failed to create libqr_bridge.a");

    println!("cargo:rustc-link-search=native={}", out_dir.display());
    println!("cargo:rustc-link-lib=static=qr_bridge");

    // Rust invokes the linker with -nodefaultlibs, so link clang_rt.osx for @available() checks.
    if let Ok(output) = Command::new("xcrun")
        .args(["clang", "--print-resource-dir"])
        .output()
    {
        if output.status.success() {
            let res_dir = String::from_utf8_lossy(&output.stdout).trim().to_string();
            let darwin_lib_dir = PathBuf::from(res_dir).join("lib").join("darwin");
            if darwin_lib_dir.join("libclang_rt.osx.a").exists() {
                println!("cargo:rustc-link-search=native={}", darwin_lib_dir.display());
                println!("cargo:rustc-link-lib=static=clang_rt.osx");
            }
        }
    }

    for fw in [
        "Foundation",
        "AppKit",
        "CoreGraphics",
        "CoreMedia",
        "CoreVideo",
        "CoreAudio",
        "AVFoundation",
        "VideoToolbox",
        "ScreenCaptureKit",
    ] {
        println!("cargo:rustc-link-lib=framework={fw}");
    }
}
