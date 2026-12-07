import AppKit
import SwiftUI

/// System › Sound: apps playing audio, each with level, mute, equalizer and output.
struct SoundDetail: View {
    @State private var mixer = AppAudioMixer.shared

    var body: some View {
        VerticalScroll {
            VStack(alignment: .leading, spacing: 9) {
                HStack(spacing: 6) {
                    Image(systemName: "hifispeaker.fill")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.5))
                    Text(mixer.defaultDevice?.name ?? String(localized: "No output device"))
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.55))
                        .lineLimit(1)
                    Spacer()
                    if mixer.hasChanges {
                        Button { mixer.resetAll() } label: {
                            Text("Reset All")
                                .font(.system(size: 9.5, weight: .bold))
                                .foregroundStyle(.white.opacity(0.7))
                                .padding(.horizontal, 7)
                                .frame(height: 17)
                                .background(Capsule().fill(.white.opacity(0.08)))
                        }
                        .buttonStyle(.plain)
                    }
                }

                if mixer.permissionDenied {
                    HStack(spacing: 6) {
                        Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                        Text("Allow System Audio Recording to adjust app volumes")
                            .foregroundStyle(.white.opacity(0.7))
                        Spacer(minLength: 4)
                        PillButton(title: String(localized: "Open Settings"), tint: .white, text: .black) { mixer.openPrivacySettings() }
                    }
                    .font(.system(size: 10.5, weight: .medium))
                }

                ForEach(mixer.apps) { app in
                    AppAudioRow(app: app, setting: mixer.setting(for: app.id))
                }

                if mixer.apps.isEmpty {
                    Text("No apps are playing audio")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.white.opacity(0.45))
                        .frame(maxWidth: .infinity, minHeight: 80)
                }
            }
        }
        .onAppear { mixer.setVisible(true) }
        .onDisappear { mixer.setVisible(false) }
    }
}

private struct AppAudioRow: View {
    let app: AppAudioMixer.App
    let setting: AppAudioMixer.Setting
    private let mixer = AppAudioMixer.shared

    var body: some View {
        HStack(spacing: 8) {
            AppAudioIcon(app: app)
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 5) {
                    Text(app.name)
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(.white.opacity(app.playing ? 0.92 : 0.55))
                        .lineLimit(1)
                    if app.playing {
                        Image(systemName: "waveform")
                            .font(.system(size: 8.5, weight: .bold))
                            .foregroundStyle(.purple.mix(with: .white, by: 0.35))
                            .symbolEffect(.variableColor.iterative, isActive: !PreviewRenderer.isRendering)
                    }
                    ForEach(tags, id: \.self) { tag in
                        Text(tag)
                            .font(.system(size: 8.5, weight: .bold))
                            .foregroundStyle(.white.opacity(0.6))
                            .padding(.horizontal, 5)
                            .frame(height: 14)
                            .background(Capsule().fill(.white.opacity(0.09)))
                            .lineLimit(1)
                    }
                    Spacer(minLength: 0)
                }
                HStack(spacing: 7) {
                    Button { mixer.toggleMute(app) } label: {
                        Image(systemName: setting.muted || setting.volume < 0.01 ? "speaker.slash.fill" : "speaker.wave.2.fill")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(setting.muted ? Color.red.mix(with: .white, by: 0.25) : .white.opacity(0.6))
                            .frame(width: 16, height: 14)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help(setting.muted ? String(localized: "Unmute") : String(localized: "Mute"))
                    VolumeBar(level: setting.muted ? 0 : setting.volume, dimmed: setting.muted) { mixer.setVolume($0, for: app) }
                    Text(setting.muted ? String(localized: "Muted") : String(localized: "\(Int((setting.volume * 100).rounded()))%"))
                        .font(.system(size: 10.5, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(.white.opacity(0.8))
                        .frame(width: 40, alignment: .trailing)
                    MenuButton { menu() }
                }
            }
        }
        .padding(.vertical, 2)
    }

    private var tags: [String] {
        var tags: [String] = []
        if setting.eq != .flat { tags.append(setting.eq.title) }
        if let uid = setting.outputUID, let device = mixer.devices.first(where: { $0.id == uid }) { tags.append(device.name) }
        return tags
    }

    private func menu() -> NSMenu {
        let menu = NSMenu()
        menu.addItem(.sectionHeader(title: String(localized: "Output")))
        menu.addItem(ClosureMenuItem(title: mixer.defaultDevice.map { String(localized: "System Default (\($0.name))") } ?? String(localized: "System Default"),
                                     checked: setting.outputUID == nil) { mixer.setOutput(nil, for: app) })
        for device in mixer.devices {
            menu.addItem(ClosureMenuItem(title: device.name, checked: setting.outputUID == device.id) {
                mixer.setOutput(device.id, for: app)
            })
        }
        menu.addItem(.separator())
        menu.addItem(.sectionHeader(title: String(localized: "Equalizer")))
        for eq in AppAudioMixer.EQ.allCases {
            menu.addItem(ClosureMenuItem(title: eq.title, checked: setting.eq == eq) { mixer.setEQ(eq, for: app) })
        }
        if !setting.isDefault {
            menu.addItem(.separator())
            menu.addItem(ClosureMenuItem(title: String(localized: "Reset"), checked: false) { mixer.reset(app) })
        }
        return menu
    }
}

private struct AppAudioIcon: View {
    let app: AppAudioMixer.App

    var body: some View {
        Group {
            if !PreviewRenderer.isRendering, let icon = NSRunningApplication(processIdentifier: app.pid)?.icon {
                Image(nsImage: icon).resizable()
            } else {
                RoundedRectangle(cornerRadius: 6).fill(.white.opacity(0.12))
                    .overlay(Text(app.name.prefix(1)).font(.system(size: 12, weight: .bold)).foregroundStyle(.white.opacity(0.7)))
                    .padding(2)
            }
        }
        .frame(width: 28, height: 28)
        .opacity(app.playing ? 1 : 0.6)
    }
}

/// 0–150%; a thin line at the 100% mark.
private struct VolumeBar: View {
    let level: Double
    let dimmed: Bool
    let set: (Double) -> Void

    var body: some View {
        GeometryReader { proxy in
            let fraction = level / AppAudioMixer.maxVolume
            let unity = proxy.size.width / AppAudioMixer.maxVolume
            Capsule().fill(.white.opacity(0.1))
                .overlay(alignment: .leading) {
                    Capsule()
                        .fill(LinearGradient(colors: [.purple.opacity(0.7), .purple.mix(with: .white, by: 0.4)],
                                             startPoint: .leading, endPoint: .trailing))
                        .frame(width: max(8, proxy.size.width * fraction))
                        .opacity(dimmed ? 0.3 : 1)
                }
                .overlay(alignment: .leading) {
                    Rectangle().fill(.white.opacity(0.35)).frame(width: 1, height: 12).offset(x: unity)
                }
                .contentShape(Rectangle())
                .gesture(DragGesture(minimumDistance: 0).onChanged { value in
                    var volume = min(max(value.location.x / proxy.size.width, 0), 1) * AppAudioMixer.maxVolume
                    // Snap to 100%.
                    if abs(volume - 1) < 0.04 { volume = 1 }
                    set(volume)
                })
        }
        .frame(height: 8)
        .animation(.easeOut(duration: 0.12), value: level)
    }
}

/// Small button that opens an NSMenu on click (more reliable than SwiftUI Menu in the panel).
private struct MenuButton: View {
    let menu: () -> NSMenu
    @State private var hovering = false

    var body: some View {
        Button {
            menu().popUp(positioning: nil, at: NSEvent.mouseLocation, in: nil)
        } label: {
            Image(systemName: "slider.horizontal.3")
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(.white.opacity(hovering ? 0.9 : 0.55))
                .frame(width: 20, height: 16)
                .background(RoundedRectangle(cornerRadius: 5).fill(.white.opacity(hovering ? 0.12 : 0.06)))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .help("Output device and equalizer")
    }
}

/// Menu item with a closure: the target object stays attached to the item via `representedObject`.
private func ClosureMenuItem(title: String, checked: Bool, handler: @escaping () -> Void) -> NSMenuItem {
    let action = MenuAction(handler)
    let item = NSMenuItem(title: title, action: #selector(MenuAction.run), keyEquivalent: "")
    item.target = action
    item.representedObject = action
    item.state = checked ? .on : .off
    return item
}

private final class MenuAction: NSObject {
    private let handler: () -> Void

    init(_ handler: @escaping () -> Void) {
        self.handler = handler
    }

    @objc func run() { handler() }
}
