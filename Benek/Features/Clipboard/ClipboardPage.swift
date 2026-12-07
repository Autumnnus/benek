import SwiftUI

/// Clipboard tab: search and filters on the left, copied items on the right. Clicking copies again.
struct ClipboardPage: View {
    private enum Filter: CaseIterable {
        case all, pinned, smart, media

        var title: String {
            switch self {
            case .all: String(localized: "All")
            case .pinned: String(localized: "Pinned")
            case .smart: String(localized: "Links")
            case .media: String(localized: "Media")
            }
        }

        var symbol: String {
            switch self {
            case .all: "doc.on.clipboard.fill"
            case .pinned: "pin.fill"
            case .smart: "link"
            case .media: "photo.on.rectangle"
            }
        }

        func matches(_ item: ClipItem) -> Bool {
            switch self {
            case .all: true
            case .pinned: item.pinned
            case .smart: item.smart?.hasAction == true
            case .media: item.kind != .text
            }
        }
    }

    @State private var history = ClipboardHistory.shared
    @State private var filter: Filter = .all
    @State private var query = ""

    private var visible: [ClipItem] {
        let base = history.items.filter(filter.matches)
        let needle = query.trimmingCharacters(in: .whitespaces)
        guard !needle.isEmpty else { return base }
        return base.filter { $0.preview.localizedCaseInsensitiveContains(needle) }
    }

    var body: some View {
        HStack(spacing: 12) {
            VStack(spacing: 2) {
                SearchField(text: $query)
                    .padding(.bottom, 3)
                ForEach(Filter.allCases, id: \.self) { option in
                    SidebarRow(symbol: option.symbol, title: option.title,
                               count: history.items.filter(option.matches).count,
                               selected: filter == option) { filter = option }
                }
                Spacer(minLength: 0)
                Button {
                    withAnimation(.spring(response: 0.3, dampingFraction: 0.85)) { history.clear() }
                } label: {
                    Label("Clear", systemImage: "xmark.circle.fill")
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.5))
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 6)
                        .frame(height: 18)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("Delete unpinned items")
            }
            .frame(width: 138)

            Rectangle().fill(.white.opacity(0.08)).frame(width: 1).padding(.vertical, 4)

            if visible.isEmpty {
                VStack(spacing: 6) {
                    Image(systemName: "doc.on.clipboard")
                        .font(.system(size: 20))
                        .foregroundStyle(.white.opacity(0.3))
                    Text(history.items.isEmpty ? "Nothing copied yet" : "No matches")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.5))
                    if history.items.isEmpty {
                        Text("Things you copy collect here. Click one to copy it again.")
                            .font(.system(size: 10.5))
                            .foregroundStyle(.white.opacity(0.35))
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                VerticalScroll {
                    LazyVStack(spacing: 4) {
                        ForEach(visible) { item in
                            ClipRow(item: item, copied: history.lastCopiedID == item.id)
                                .transition(.blurFade)
                        }
                    }
                    .animation(.spring(response: 0.32, dampingFraction: 0.86), value: visible.map(\.id))
                }
                .frame(maxWidth: .infinity)
            }
        }
    }
}

private struct SearchField: View {
    @Binding var text: String

    var body: some View {
        HStack(spacing: 5) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(.white.opacity(0.45))
            if PreviewRenderer.isRendering {
                Text("Search").foregroundStyle(.white.opacity(0.35))
                    .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                TextField("Search", text: $text)
                    .textFieldStyle(.plain)
                    .foregroundStyle(.white)
            }
        }
        .font(.system(size: 11))
        .padding(.horizontal, 7)
        .frame(height: 22)
        .background(RoundedRectangle(cornerRadius: 7).fill(.white.opacity(0.08)))
    }
}

private struct SidebarRow: View {
    let symbol: String
    let title: String
    let count: Int
    let selected: Bool
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 7) {
                Image(systemName: symbol)
                    .font(.system(size: 10, weight: .semibold))
                    .frame(width: 16)
                Text(title).lineLimit(1)
                Spacer(minLength: 2)
                Text("\(count)")
                    .font(.system(size: 9.5, weight: .bold, design: .rounded))
                    .foregroundStyle(.white.opacity(0.5))
            }
            .font(.system(size: 11, weight: .semibold))
            .foregroundStyle(selected ? .white : .white.opacity(hovering ? 0.85 : 0.6))
            .padding(.horizontal, 6)
            .frame(height: 22)
            .background(RoundedRectangle(cornerRadius: 7).fill(.white.opacity(selected ? 0.14 : (hovering ? 0.07 : 0))))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
    }
}

private struct ClipRow: View {
    let item: ClipItem
    let copied: Bool
    @State private var hovering = false
    private let history = ClipboardHistory.shared

    var body: some View {
        HStack(spacing: 8) {
            leading
            Text(item.preview)
                .font(.system(size: 11, design: item.smart == nil && looksLikeCode ? .monospaced : .default))
                .foregroundStyle(.white.opacity(0.85))
                .lineLimit(hovering ? 4 : 2)
                .frame(maxWidth: .infinity, alignment: .leading)
            trailing
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 10).fill(.white.opacity(hovering ? 0.1 : 0.06)))
        .overlay {
            if copied {
                RoundedRectangle(cornerRadius: 10)
                    .fill(.black.opacity(0.55))
                    .overlay(Label("Copied", systemImage: "checkmark.circle.fill")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.white))
                    .transition(.opacity)
            }
        }
        .contentShape(Rectangle())
        .onTapGesture {
            Haptics.tap()
            withAnimation(.easeOut(duration: 0.15)) { history.copy(item) }
        }
        .onHover { hovering = $0 }
        .animation(.easeOut(duration: 0.15), value: hovering)
        .animation(.easeOut(duration: 0.2), value: copied)
        .contextMenu {
            Button("Copy") { history.copy(item) }
            if let smart = item.smart, smart.hasAction {
                Button(smart.actionTitle) { smart.perform() }
            }
            Button(item.pinned ? "Unpin" : "Pin") { history.togglePin(item) }
            Divider()
            Button("Delete") { history.delete(item) }
        }
    }

    private var looksLikeCode: Bool {
        let text = item.text ?? ""
        return text.contains("{") || text.contains(";") || text.contains("=>") || text.hasPrefix("$ ")
    }

    @ViewBuilder
    private var leading: some View {
        if item.kind == .image, let image = history.image(for: item) {
            Image(nsImage: image)
                .resizable()
                .aspectRatio(contentMode: .fill)
                .frame(width: 34, height: 26)
                .clipShape(RoundedRectangle(cornerRadius: 5))
        } else if case .color(let color) = item.smart {
            Circle()
                .fill(Color(nsColor: color))
                .overlay(Circle().strokeBorder(.white.opacity(0.25), lineWidth: 1))
                .frame(width: 20, height: 20)
        } else if let source = item.sourceBundleID {
            AppIcon(bundleID: source, size: 20)
        } else {
            Image(systemName: item.kind == .files ? "doc.fill" : "text.alignleft")
                .font(.system(size: 11))
                .foregroundStyle(.white.opacity(0.6))
                .frame(width: 20, height: 20)
        }
    }

    @ViewBuilder
    private var trailing: some View {
        if hovering {
            HStack(spacing: 4) {
                if let smart = item.smart, smart.hasAction {
                    RowButton(symbol: smart.symbol, help: smart.actionTitle) { smart.perform() }
                }
                RowButton(symbol: item.pinned ? "pin.slash.fill" : "pin.fill",
                          help: item.pinned ? String(localized: "Unpin") : String(localized: "Pin")) { history.togglePin(item) }
                RowButton(symbol: "trash.fill", help: String(localized: "Delete")) {
                    withAnimation(.spring(response: 0.3, dampingFraction: 0.85)) { history.delete(item) }
                }
            }
        } else {
            HStack(spacing: 4) {
                if item.pinned {
                    Image(systemName: "pin.fill")
                        .font(.system(size: 8.5))
                        .foregroundStyle(.orange.opacity(0.9))
                }
                Text(item.date, format: .relative(presentation: .numeric, unitsStyle: .narrow))
                    .font(.system(size: 9.5, weight: .medium))
                    .foregroundStyle(.white.opacity(0.4))
                    .lineLimit(1)
            }
        }
    }
}

private struct RowButton: View {
    let symbol: String
    let help: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 9, weight: .bold))
                .foregroundStyle(.white.opacity(0.8))
                .frame(width: 20, height: 20)
                .background(Circle().fill(.white.opacity(0.14)))
        }
        .buttonStyle(.plain)
        .help(help)
    }
}
