import SwiftUI

/// Notifications tab: apps on the left, on the right the notifications of the selected app (or all).
struct NotificationsPage: View {
    let vm: NotchViewModel
    @State private var mirror = NotificationMirror.shared
        /// nil: all apps.
    @State private var selectedApp: String?

    var body: some View {
        Group {
            if !mirror.hasAccess {
                AccessPrompt()
            } else if mirror.history.isEmpty {
                EmptyNotifications()
            } else {
                content
            }
        }
        .onAppear { mirror.markRead() }
        .onChange(of: mirror.history.count) { mirror.markRead() }
    }

    private var content: some View {
        let groups = mirror.groups
        let visible = groups.first { $0.bundleID == selectedApp }?.items ?? mirror.history
        return HStack(spacing: 12) {
            VStack(spacing: 2) {
                VerticalScroll {
                    VStack(spacing: 2) {
                        AppFilterRow(bundleID: nil, count: mirror.history.count, selected: selectedApp == nil) {
                            selectedApp = nil
                        }
                        ForEach(groups) { group in
                            AppFilterRow(bundleID: group.bundleID, count: group.items.count,
                                         selected: selectedApp == group.bundleID) {
                                selectedApp = group.bundleID
                            }
                            .contextMenu {
                                Button("Clear Notifications from This App") {
                                    mirror.dismissApp(group.bundleID)
                                    selectedApp = nil
                                }
                                Button("Mute This App") {
                                    mirror.mute(group.bundleID)
                                    selectedApp = nil
                                }
                            }
                        }
                    }
                }
                Button {
                    withAnimation(.spring(response: 0.3, dampingFraction: 0.85)) { mirror.clearAll() }
                    selectedApp = nil
                } label: {
                    Label("Clear All", systemImage: "xmark.circle.fill")
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.5))
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 6)
                        .frame(height: 20)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            .frame(width: 138)

            Rectangle().fill(.white.opacity(0.08)).frame(width: 1).padding(.vertical, 4)

            VerticalScroll {
                LazyVStack(spacing: 4) {
                    if let notice = mirror.replyNotice {
                        Label(notice, systemImage: "paperplane.fill")
                            .font(.system(size: 10.5, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.75))
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .transition(.blurFade)
                    }
                    ForEach(visible) { item in
                        NotificationRow(item: item, showsIcon: selectedApp == nil, vm: vm)
                            .transition(.blurFade.combined(with: .move(edge: .trailing)))
                    }
                }
                .animation(.spring(response: 0.32, dampingFraction: 0.86), value: visible.map(\.id))
            }
            .frame(maxWidth: .infinity)
        }
        .onChange(of: groups.map(\.bundleID)) { _, ids in
            if let selectedApp, !ids.contains(selectedApp) { self.selectedApp = nil }
        }
    }
}

/// ImageRenderer cannot draw ScrollView content; use a plain stack in the preview.
struct VerticalScroll<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        if PreviewRenderer.isRendering {
            VStack(spacing: 0) { content }
                .frame(minHeight: 0, maxHeight: .infinity, alignment: .top)
                .clipped()
        } else {
            ScrollView(.vertical, showsIndicators: false) { content }
        }
    }
}

private struct AppFilterRow: View {
    let bundleID: String?
    let count: Int
    let selected: Bool
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 7) {
                if let bundleID {
                    AppIcon(bundleID: bundleID, size: 16)
                    Text(NotificationMirror.Item(id: 0, bundleID: bundleID, title: "", body: "").appName)
                        .lineLimit(1)
                } else {
                    Image(systemName: "bell.fill")
                        .font(.system(size: 10, weight: .semibold))
                        .frame(width: 16, height: 16)
                    Text("All")
                }
                Spacer(minLength: 2)
                Text(verbatim: "\(count)")
                    .font(.system(size: 9.5, weight: .bold, design: .rounded))
                    .foregroundStyle(.white.opacity(0.5))
            }
            .font(.system(size: 11, weight: .semibold))
            .foregroundStyle(selected ? .white : .white.opacity(hovering ? 0.85 : 0.6))
            .padding(.horizontal, 6)
            .frame(height: 24)
            .background(RoundedRectangle(cornerRadius: 7).fill(.white.opacity(selected ? 0.14 : (hovering ? 0.07 : 0))))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
    }
}

private struct NotificationRow: View {
    let item: NotificationMirror.Item
    let showsIcon: Bool
    let vm: NotchViewModel
    @State private var hovering = false
    @State private var copied = false
    @State private var mirror = NotificationMirror.shared

    private var canReply: Bool { mirror.replyable.contains(item.id) }
    private var isReplying: Bool { mirror.replyingTo == item.id }

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            if showsIcon {
                AppIcon(bundleID: item.bundleID, size: 22)
                    .padding(.top, 1)
            }
            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 6) {
                    Text(item.title)
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                        .textSelection(.enabled)
                    Spacer(minLength: 4)
                    if hovering {
                        Button(action: copyText) {
                            Image(systemName: copied ? "checkmark" : "doc.on.doc")
                                .font(.system(size: 8.5, weight: .bold))
                                .foregroundStyle(copied ? Color.green : .white.opacity(0.85))
                                .contentTransition(.symbolEffect(.replace))
                                .frame(width: 16, height: 16)
                                .background(Circle().fill(.white.opacity(0.14)))
                        }
                        .buttonStyle(.plain)
                        .help("Copy Text")
                    }
                    if hovering && canReply && !isReplying {
                        Button {
                            withAnimation(.spring(response: 0.3, dampingFraction: 0.85)) { mirror.beginReply(item) }
                        } label: {
                            Image(systemName: "arrowshape.turn.up.left.fill")
                                .font(.system(size: 8.5, weight: .bold))
                                .foregroundStyle(.white.opacity(0.85))
                                .frame(width: 16, height: 16)
                                .background(Circle().fill(.white.opacity(0.14)))
                        }
                        .buttonStyle(.plain)
                        .help("Reply")
                    }
                    if hovering {
                        Button {
                            withAnimation(.spring(response: 0.3, dampingFraction: 0.85)) {
                                NotificationMirror.shared.dismiss(item)
                            }
                        } label: {
                            Image(systemName: "xmark")
                                .font(.system(size: 8.5, weight: .bold))
                                .foregroundStyle(.white.opacity(0.7))
                                .frame(width: 16, height: 16)
                                .background(Circle().fill(.white.opacity(0.14)))
                        }
                        .buttonStyle(.plain)
                        .help("Remove")
                    } else {
                        Text(item.date, format: .relative(presentation: .numeric, unitsStyle: .narrow))
                            .font(.system(size: 9.5, weight: .medium))
                            .foregroundStyle(.white.opacity(0.4))
                            .lineLimit(1)
                    }
                }
                .frame(height: 16)
                if !item.subtitle.isEmpty {
                    Text(item.subtitle)
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(.white.opacity(0.75))
                        .lineLimit(1)
                        .textSelection(.enabled)
                }
                if !item.body.isEmpty {
                    Text(item.body)
                        .font(.system(size: 10.5))
                        .foregroundStyle(.white.opacity(0.6))
                        .lineLimit(hovering ? 6 : 2)
                        .fixedSize(horizontal: false, vertical: true)
                        .textSelection(.enabled)
                }
                let code = CodeDetector.code(for: item)
                if code != nil || !NotificationAction.actions(for: item).isEmpty {
                    HStack(spacing: 4) {
                        if let code {
                            CodeCopyButton(code: code, copied: mirror.autoCopiedID == item.id, compact: true)
                        }
                        NotificationActionChips(item: item, compact: true)
                    }
                    .padding(.top, 3)
                }
                if isReplying {
                    ReplyField(item: item, vm: vm)
                        .padding(.top, 4)
                        .transition(.blurFade)
                }
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 10).fill(.white.opacity(hovering ? 0.1 : 0.06)))
        .contentShape(Rectangle())
        .onTapGesture { if !isReplying { NotificationMirror.shared.open(item) } }
        .onHover { hovering = $0 }
        .animation(.easeOut(duration: 0.15), value: hovering)
        .contextMenu {
            if canReply {
                Button("Reply") { mirror.beginReply(item) }
            }
            Button("Open \(item.appName)") { NotificationMirror.shared.open(item) }
            Button("Copy Text", action: copyText)
            if let code = CodeDetector.code(for: item) {
                Button("Copy Code (\(code))") { SecureCopy.copy(code, concealed: true) }
            }
            ForEach(NotificationAction.actions(for: item), id: \.self) { action in
                Button(action.help) { action.perform(title: item.title) }
            }
            Divider()
            Button("Remove") { NotificationMirror.shared.dismiss(item) }
            Button("Mute Notifications from \(item.appName)") { NotificationMirror.shared.mute(item.bundleID) }
        }
    }
}

extension NotificationRow {
    fileprivate func copyText() {
        SecureCopy.copy([item.title, item.subtitle, item.body].filter { !$0.isEmpty }.joined(separator: "\n"), concealed: false)
        withAnimation(.spring(response: 0.25, dampingFraction: 0.8)) { copied = true }
        Task {
            try? await Task.sleep(for: .seconds(1.5))
            withAnimation(.easeOut(duration: 0.2)) { copied = false }
        }
    }
}

/// Inline reply field. The notch panel becomes the key window; the notch does not close while typing.
private struct ReplyField: View {
    let item: NotificationMirror.Item
    let vm: NotchViewModel
    @State private var text = ""
    @FocusState private var focused: Bool

    var body: some View {
        HStack(spacing: 6) {
            if PreviewRenderer.isRendering {
                Text("Write a reply…")
                    .font(.system(size: 11))
                    .foregroundStyle(.white.opacity(0.35))
                    .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                TextField("Write a reply…", text: $text)
                    .textFieldStyle(.plain)
                    .font(.system(size: 11))
                    .foregroundStyle(.white)
                    .focused($focused)
                    .onSubmit(send)
                    .onExitCommand { NotificationMirror.shared.cancelReply() }
            }
            Button(action: send) {
                Image(systemName: "arrow.up.circle.fill")
                    .font(.system(size: 15))
                    .foregroundStyle(text.isEmpty ? .white.opacity(0.3) : Color.accentColor)
            }
            .buttonStyle(.plain)
            .disabled(text.isEmpty)
            .help("Send (⏎)")
            Button { NotificationMirror.shared.cancelReply() } label: {
                Image(systemName: "xmark.circle.fill")
                    .font(.system(size: 13))
                    .foregroundStyle(.white.opacity(0.4))
            }
            .buttonStyle(.plain)
            .help("Cancel (esc)")
        }
        .padding(.leading, 9)
        .padding(.trailing, 4)
        .frame(height: 24)
        .background(Capsule().fill(.white.opacity(0.1)))
        .onAppear {
            vm.interactionLocks += 1
                        // The bubble switching to reply mode gives focus to Notification Center; take it back.
            Task {
                try? await Task.sleep(for: .milliseconds(250))
                NSApp.windows.first { $0 is NotchPanel && $0.isVisible && $0.frame.contains(NSEvent.mouseLocation) }?.makeKey()
                focused = true
            }
        }
        .onDisappear {
            vm.interactionLocks = max(0, vm.interactionLocks - 1)
            if NotificationMirror.shared.replyingTo == item.id { NotificationMirror.shared.cancelReply() }
        }
    }

    private func send() {
        NotificationMirror.shared.sendReply(text, to: item)
    }
}

struct AppIcon: View {
    let bundleID: String
    let size: CGFloat

    var body: some View {
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) {
            Image(nsImage: NSWorkspace.shared.icon(forFile: url.path))
                .resizable()
                .frame(width: size, height: size)
        } else {
            Image(systemName: "app.badge.fill")
                .font(.system(size: size * 0.6))
                .foregroundStyle(.white.opacity(0.7))
                .frame(width: size, height: size)
        }
    }
}

private struct AccessPrompt: View {
    var body: some View {
        VStack(spacing: 8) {
            Image(systemName: "bell.badge.slash.fill")
                .font(.system(size: 22))
                .foregroundStyle(.white.opacity(0.5))
            Text("Full Disk Access is needed to read notifications")
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundStyle(.white.opacity(0.85))
            Button("Open System Settings") { FocusMonitor.shared.openFullDiskAccessSettings() }
                .buttonStyle(.plain)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.white)
                .padding(.horizontal, 10)
                .frame(height: 22)
                .background(Capsule().fill(.white.opacity(0.14)))
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

private struct EmptyNotifications: View {
    var body: some View {
        VStack(spacing: 6) {
            Image(systemName: "bell.fill")
                .font(.system(size: 20))
                .foregroundStyle(.white.opacity(0.3))
            Text("No notifications")
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundStyle(.white.opacity(0.5))
            Text("New notifications collect here as they arrive.")
                .font(.system(size: 10.5))
                .foregroundStyle(.white.opacity(0.35))
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
