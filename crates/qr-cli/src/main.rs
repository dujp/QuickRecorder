use qr_core::protocol::Command;
use qr_core::{
    detect_host_arch, RecordingConfig, RecordingTarget, RectArea, Request, Response, VideoCodec,
};
use serde_json::json;
use std::io::{self, BufRead, Write};
use std::path::PathBuf;
use std::time::Duration;

fn main() {
    let args: Vec<String> = std::env::args().skip(1).collect();
    if args.is_empty() || matches!(args[0].as_str(), "-h" | "--help" | "help") {
        print_usage();
        return;
    }

    let result = match args[0].as_str() {
        "arch-info" => cmd_arch_info(),
        "permissions" => cmd_permissions(args.iter().any(|a| a == "--request")),
        "list" => cmd_list(args.get(1).map(String::as_str).unwrap_or("displays")),
        "config" => cmd_config(),
        "record" => cmd_record(&args[1..]),
        "serve" => cmd_serve(),
        other => Err(format!("unknown subcommand '{other}'. Run `qr-rs --help`.")),
    };

    if let Err(err) = result {
        eprintln!("error: {err}");
        std::process::exit(1);
    }
}

fn print_usage() {
    println!(
        "QuickRecorder RS (qr-rs) v{}\n\
         Universal macOS Screen Recorder Engine (Intel x86_64 & Apple Silicon arm64)\n\n\
         USAGE:\n\
           qr-rs arch-info                       Show host CPU architecture & codec capabilities\n\
           qr-rs permissions [--request]         Check (or request) macOS capture permissions\n\
           qr-rs list <displays|windows|apps|audio>\n\
           qr-rs config                          Print active config JSON\n\
           qr-rs record [OPTIONS]                Start CLI recording (Ctrl+C or --duration to stop)\n\
           qr-rs serve                           Start JSON-line stdio IPC daemon\n\n\
         RECORD OPTIONS:\n\
           --display <id>                        Record display (default: main display)\n\
           --window <id>                         Record single window by CGWindowID\n\
           --app <bundle_id>                     Record all windows of an application\n\
           --area <x,y,w,h>                      Record rectangular screen area\n\
           --audio                               Record system audio only (.m4a)\n\
           --codec <h264|hevc|hevc_alpha|prores422|prores4444>\n\
           --fps <10..120>                       Target frame rate (default: 60)\n\
           --duration <seconds>                  Auto-stop after N seconds\n\
           --output <path>                       Explicit output file path\n\
           --mic                                 Also capture microphone (macOS 15+)\n\
           --no-audio                            Disable system audio capture\n\
           --no-cursor                           Hide mouse cursor\n",
        env!("CARGO_PKG_VERSION")
    );
}

fn print_json<T: serde::Serialize>(val: &T) -> Result<(), String> {
    let s = serde_json::to_string_pretty(val).map_err(|e| e.to_string())?;
    println!("{s}");
    Ok(())
}

fn cmd_arch_info() -> Result<(), String> {
    print_json(&detect_host_arch())
}

fn cmd_permissions(request: bool) -> Result<(), String> {
    let perms = if request {
        qr_capture::request_permissions()
    } else {
        qr_capture::check_permissions()
    }
    .map_err(|e| e.to_string())?;
    print_json(&perms)
}

fn cmd_list(kind: &str) -> Result<(), String> {
    match kind {
        "displays" => print_json(&qr_capture::list_displays().map_err(|e| e.to_string())?),
        "windows" => print_json(&qr_capture::list_windows().map_err(|e| e.to_string())?),
        "apps" => print_json(&qr_capture::list_apps().map_err(|e| e.to_string())?),
        "audio" => print_json(&qr_capture::list_audio_devices().map_err(|e| e.to_string())?),
        other => Err(format!("unknown list kind '{other}' (expected displays|windows|apps|audio)")),
    }
}

fn cmd_config() -> Result<(), String> {
    let cfg = RecordingConfig::load_or_default(&RecordingConfig::config_file_path());
    print_json(&cfg)
}

fn parse_codec(s: &str) -> Result<VideoCodec, String> {
    match s.to_lowercase().as_str() {
        "h264" => Ok(VideoCodec::H264),
        "hevc" | "h265" => Ok(VideoCodec::Hevc),
        "hevc_alpha" | "hevc-alpha" => Ok(VideoCodec::HevcAlpha),
        "prores422" | "prores" => Ok(VideoCodec::ProRes422),
        "prores4444" => Ok(VideoCodec::ProRes4444),
        _ => Err(format!("unsupported codec '{s}'")),
    }
}

fn parse_area(s: &str) -> Result<RectArea, String> {
    let parts: Vec<&str> = s.split(',').collect();
    if parts.len() != 4 {
        return Err("expected --area x,y,w,h".into());
    }
    let vals: Result<Vec<f64>, _> = parts.iter().map(|p| p.trim().parse::<f64>()).collect();
    let v = vals.map_err(|_| "invalid numeric value in --area".to_string())?;
    Ok(RectArea {
        x: v[0],
        y: v[1],
        width: v[2],
        height: v[3],
    })
}

fn cmd_record(args: &[String]) -> Result<(), String> {
    let mut cfg = RecordingConfig::load_or_default(&RecordingConfig::config_file_path());
    let displays = qr_capture::list_displays().map_err(|e| e.to_string())?;
    let default_display = displays
        .iter()
        .find(|d| d.is_main)
        .or_else(|| displays.first())
        .map(|d| d.display_id)
        .unwrap_or(0);

    let mut target = RecordingTarget::Display {
        display_id: default_display,
    };
    let mut duration: Option<u64> = None;
    let mut output_path: Option<PathBuf> = None;

    let mut i = 0;
    while i < args.len() {
        match args[i].as_str() {
            "--display" => {
                let id = args.get(i + 1).ok_or("--display requires a value")?.parse::<u32>().map_err(|_| "invalid display id")?;
                target = RecordingTarget::Display { display_id: id };
                i += 2;
            }
            "--window" => {
                let id = args.get(i + 1).ok_or("--window requires a value")?.parse::<u32>().map_err(|_| "invalid window id")?;
                target = RecordingTarget::Window { window_id: id };
                i += 2;
            }
            "--app" => {
                let bundle_id = args.get(i + 1).ok_or("--app requires a bundle_id")?.clone();
                target = RecordingTarget::Application {
                    display_id: default_display,
                    bundle_id,
                };
                i += 2;
            }
            "--area" => {
                let rect = parse_area(args.get(i + 1).ok_or("--area requires x,y,w,h")?)?;
                target = RecordingTarget::Area {
                    display_id: default_display,
                    rect,
                };
                i += 2;
            }
            "--audio" => {
                target = RecordingTarget::AudioOnly {
                    display_id: default_display,
                };
                i += 1;
            }
            "--codec" => {
                let c = args.get(i + 1).ok_or("--codec requires a value")?;
                cfg.codec = parse_codec(c)?;
                i += 2;
            }
            "--fps" => {
                cfg.fps = args.get(i + 1).ok_or("--fps requires a value")?.parse::<u32>().map_err(|_| "invalid fps")?;
                i += 2;
            }
            "--duration" => {
                duration = Some(args.get(i + 1).ok_or("--duration requires seconds")?.parse::<u64>().map_err(|_| "invalid duration")?);
                i += 2;
            }
            "--output" => {
                output_path = Some(PathBuf::from(args.get(i + 1).ok_or("--output requires a path")?));
                i += 2;
            }
            "--mic" => {
                cfg.capture_microphone = true;
                i += 1;
            }
            "--no-audio" => {
                cfg.capture_system_audio = false;
                i += 1;
            }
            "--no-cursor" => {
                cfg.capture_cursor = false;
                i += 1;
            }
            other => return Err(format!("unknown record flag '{other}'")),
        }
    }

    let status = qr_capture::start_recording(&target, &cfg, output_path)
        .map_err(|e| e.to_string())?;
    eprintln!(
        "Recording started -> {}",
        status.output_path.as_deref().unwrap_or("(unknown)")
    );

    if let Some(secs) = duration {
        std::thread::sleep(Duration::from_secs(secs));
    } else {
        eprintln!("Press Enter to stop recording...");
        let mut line = String::new();
        let _ = io::stdin().read_line(&mut line);
    }

    let final_status = qr_capture::stop_recording().map_err(|e| e.to_string())?;
    print_json(&final_status)
}

fn cmd_serve() -> Result<(), String> {
    let stdin = io::stdin();
    let stdout = io::stdout();
    let mut out = stdout.lock();

    for line in stdin.lock().lines() {
        let line = line.map_err(|e| e.to_string())?;
        let trimmed = line.trim();
        if trimmed.is_empty() {
            continue;
        }
        let resp = match serde_json::from_str::<Request>(trimmed) {
            Ok(req) => handle_request(req),
            Err(err) => Response::err("unknown", "invalid_request", err.to_string()),
        };
        let encoded = serde_json::to_string(&resp).map_err(|e| e.to_string())?;
        writeln!(out, "{encoded}").map_err(|e| e.to_string())?;
        out.flush().map_err(|e| e.to_string())?;
    }
    Ok(())
}

fn handle_request(req: Request) -> Response {
    let id = req.id;
    let cfg_path = RecordingConfig::config_file_path();

    match req.command {
        Command::Ping => Response::ok(
            id,
            &json!({
                "engine": "qr-rs",
                "version": env!("CARGO_PKG_VERSION"),
                "arch": detect_host_arch().arch,
            }),
        ),
        Command::ArchInfo => Response::ok(id, &detect_host_arch()),
        Command::Permissions => match qr_capture::check_permissions() {
            Ok(p) => Response::ok(id, &p),
            Err(e) => Response::err(id, "permission_error", e.to_string()),
        },
        Command::RequestPermissions => match qr_capture::request_permissions() {
            Ok(p) => Response::ok(id, &p),
            Err(e) => Response::err(id, "permission_error", e.to_string()),
        },
        Command::ListDisplays => match qr_capture::list_displays() {
            Ok(v) => Response::ok(id, &v),
            Err(e) => Response::err(id, "list_error", e.to_string()),
        },
        Command::ListWindows => match qr_capture::list_windows() {
            Ok(v) => Response::ok(id, &v),
            Err(e) => Response::err(id, "list_error", e.to_string()),
        },
        Command::ListApps => match qr_capture::list_apps() {
            Ok(v) => Response::ok(id, &v),
            Err(e) => Response::err(id, "list_error", e.to_string()),
        },
        Command::ListAudioDevices => match qr_capture::list_audio_devices() {
            Ok(v) => Response::ok(id, &v),
            Err(e) => Response::err(id, "list_error", e.to_string()),
        },
        Command::GetConfig => Response::ok(id, &RecordingConfig::load_or_default(&cfg_path)),
        Command::SaveConfig(cfg) => match cfg.save(&cfg_path) {
            Ok(()) => Response::ok(id, &cfg.normalized()),
            Err(e) => Response::err(id, "io_error", e.to_string()),
        },
        Command::StartRecording {
            target,
            config,
            output_path,
        } => {
            let cfg = config.unwrap_or_else(|| RecordingConfig::load_or_default(&cfg_path));
            let explicit = output_path.map(PathBuf::from);
            match qr_capture::start_recording(&target, &cfg, explicit) {
                Ok(st) => Response::ok(id, &st),
                Err(e) => Response::err(id, "capture_error", e.to_string()),
            }
        }
        Command::PauseRecording => match qr_capture::pause_recording() {
            Ok(st) => Response::ok(id, &st),
            Err(e) => Response::err(id, "capture_error", e.to_string()),
        },
        Command::ResumeRecording => match qr_capture::resume_recording() {
            Ok(st) => Response::ok(id, &st),
            Err(e) => Response::err(id, "capture_error", e.to_string()),
        },
        Command::StopRecording => match qr_capture::stop_recording() {
            Ok(st) => Response::ok(id, &st),
            Err(e) => Response::err(id, "capture_error", e.to_string()),
        },
        Command::SetMicMuted { muted } => match qr_capture::set_mic_muted(muted) {
            Ok(st) => Response::ok(id, &st),
            Err(e) => Response::err(id, "capture_error", e.to_string()),
        },
        Command::Status => match qr_capture::status() {
            Ok(st) => Response::ok(id, &st),
            Err(e) => Response::err(id, "status_error", e.to_string()),
        },
        Command::OpenOutputDir => {
            let cfg = RecordingConfig::load_or_default(&cfg_path);
            let _ = std::fs::create_dir_all(&cfg.output_dir);
            let _ = std::process::Command::new("open").arg(&cfg.output_dir).status();
            Response::ok(id, &json!({ "opened": cfg.output_dir.to_string_lossy() }))
        }
    }
}
