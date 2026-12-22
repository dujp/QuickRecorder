#ifndef QR_BRIDGE_H
#define QR_BRIDGE_H

#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

/// Frees a UTF-8 JSON string returned by any qr_* function.
void qr_free_string(char *ptr);

/// Returns JSON: {"screen_recording":bool,"microphone":bool,"camera":bool}
char *qr_check_permissions_json(void);

/// Requests screen recording & microphone permissions, then returns updated status JSON.
char *qr_request_permissions_json(void);

/// Returns JSON array of DisplayInfo objects.
char *qr_list_displays_json(void);

/// Returns JSON array of WindowInfo objects.
char *qr_list_windows_json(void);

/// Returns JSON array of AppInfo objects.
char *qr_list_apps_json(void);

/// Returns JSON array of AudioDeviceInfo objects.
char *qr_list_audio_devices_json(void);

/// Starts a recording session with JSON parameters.
/// Returns NULL on success, or a heap-allocated error message string on failure.
char *qr_start_recording(const char *params_json);

/// Pauses the active recording session. Returns NULL on success or error message.
char *qr_pause_recording(void);

/// Resumes the paused recording session. Returns NULL on success or error message.
char *qr_resume_recording(void);

/// Mutes or unmutes microphone capture during an active recording (PR #220).
void qr_set_mic_muted(int muted);

/// Stops the active recording session and finalizes the output file.
/// Returns JSON RecordingStatus.
char *qr_stop_recording_json(void);

/// Returns JSON RecordingStatus for the current session.
char *qr_get_status_json(void);

#ifdef __cplusplus
}
#endif

#endif // QR_BRIDGE_H
