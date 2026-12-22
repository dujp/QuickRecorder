import AppKit
import SwiftUI

@MainActor
final class FloatingControlBarController {
    static let shared = FloatingControlBarController()

    private var panel: NSPanel?
    private let posXKey = "floatingBarPosX"
    private let posYKey = "floatingBarPosY"
    private var moveObserver: NSObjectProtocol?

    func show(state: RecorderState) {
        if let existing = panel {
            existing.orderFrontRegardless()
            return
        }

        let contentView = FloatingControlBarView(state: state) { [weak self] in
            self?.hide()
        }
        let hosting = NSHostingView(rootView: contentView)
        let size = NSSize(width: 310, height: 46)
        hosting.frame = NSRect(origin: .zero, size: size)

        let p = NSPanel(
            contentRect: NSRect(origin: initialOrigin(for: size), size: size),
            styleMask: [.nonactivatingPanel, .borderless],
            backing: .buffered,
            defer: false
        )
        p.isFloatingPanel = true
        p.level = .floating
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        // Exclude the floating control bar from screen recordings.
        p.sharingType = .none
        p.isOpaque = false
        p.backgroundColor = .clear
        p.hasShadow = true
        p.isMovableByWindowBackground = true
        p.hidesOnDeactivate = false
        p.contentView = hosting

        moveObserver = NotificationCenter.default.addObserver(
            forName: NSWindow.didMoveNotification,
            object: p,
            queue: .main
        ) { [weak self, weak p] _ in
            guard let self = self, let frame = p?.frame else { return }
            UserDefaults.standard.set(Double(frame.origin.x), forKey: self.posXKey)
            UserDefaults.standard.set(Double(frame.origin.y), forKey: self.posYKey)
        }

        p.orderFrontRegardless()
        self.panel = p
    }

    func hide() {
        if let obs = moveObserver {
            NotificationCenter.default.removeObserver(obs)
            moveObserver = nil
        }
        panel?.orderOut(nil)
        panel = nil
    }

    var isVisible: Bool {
        panel?.isVisible ?? false
    }

    private func initialOrigin(for size: NSSize) -> NSPoint {
        let defaults = UserDefaults.standard
        if defaults.object(forKey: posXKey) != nil, defaults.object(forKey: posYKey) != nil {
            let x = defaults.double(forKey: posXKey)
            let y = defaults.double(forKey: posYKey)
            return NSPoint(x: x, y: y)
        }
        if let visible = NSScreen.main?.visibleFrame {
            return NSPoint(
                x: visible.midX - size.width / 2,
                y: visible.minY + 36
            )
        }
        return NSPoint(x: 400, y: 60)
    }
}

private struct VisualEffectPill: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let v = NSVisualEffectView()
        v.material = .hudWindow
        v.blendingMode = .behindWindow
        v.state = .active
        v.wantsLayer = true
        v.layer?.cornerRadius = 23
        v.layer?.masksToBounds = true
        return v
    }

    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {}
}

private struct FloatingControlBarView: View {
    @ObservedObject var state: RecorderState
    let onClose: () -> Void

    private var isPaused: Bool {
        state.status.phase == "paused"
    }

    var body: some View {
        HStack(spacing: 10) {
            Circle()
                .fill(isPaused ? Color.orange : Color.red)
                .frame(width: 10, height: 10)

            Text(formatDuration(state.status.elapsedSeconds))
                .font(.system(size: 14, weight: .semibold, design: .monospaced))
                .foregroundColor(.primary)
                .frame(minWidth: 48, alignment: .leading)

            Divider()
                .frame(height: 18)

            Button {
                Task { await state.togglePause() }
            } label: {
                Image(systemName: isPaused ? "play.fill" : "pause.fill")
                    .font(.system(size: 13, weight: .semibold))
                    .frame(width: 24, height: 24)
            }
            .buttonStyle(.borderless)
            .help(isPaused ? "Resume Recording" : "Pause Recording")

            if state.config?.captureMicrophone == true {
                Button {
                    Task { await state.toggleMicMute() }
                } label: {
                    Image(systemName: state.status.isMicMuted ? "mic.slash.fill" : "mic.fill")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundColor(state.status.isMicMuted ? .orange : .primary)
                        .frame(width: 24, height: 24)
                }
                .buttonStyle(.borderless)
                .help(state.status.isMicMuted ? "Unmute Microphone" : "Mute Microphone")
            }

            Button {
                Task { await state.stopRecording() }
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "stop.fill")
                        .font(.system(size: 11, weight: .bold))
                    Text("Stop")
                        .font(.system(size: 12, weight: .semibold))
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(Color.red)
                .foregroundColor(.white)
                .cornerRadius(12)
            }
            .buttonStyle(.plain)
            .help("Stop Recording")

            Button(action: onClose) {
                Image(systemName: "xmark")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundColor(.secondary)
                    .frame(width: 20, height: 20)
            }
            .buttonStyle(.borderless)
            .help("Hide floating bar (menu bar timer remains active)")
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .frame(height: 46)
        .background(VisualEffectPill())
        .overlay(
            RoundedRectangle(cornerRadius: 23)
                .stroke(Color.white.opacity(0.22), lineWidth: 1)
        )
    }
}
