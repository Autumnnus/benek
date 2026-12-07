import AppKit
import SwiftUI

extension SettingsRouter {
    var results: [SettingsSearchResult] { SettingsSearch.search(query) }

    /// Results with the page filter applied, in on-screen order (for keyboard navigation).
    var visibleResults: [SettingsSearchResult] {
        let filtered = results.filter { scope == nil || $0.entry.page == scope }
        guard let best = filtered.first else { return [] }
        return [best] + SettingsSearchResultsView.groups(Array(filtered.dropFirst())).flatMap(\.results)
    }

    func open(_ entry: SettingsEntry) {
        SettingsRecents.record(entry.id)
        // If the setting it depends on is off, the row is not visible on the page; show it.
        var target = entry.anchor
        if let parent = entry.parent.flatMap(SettingsIndex.entry), let toggle = parent.toggle, !toggle.wrappedValue { target = parent.anchor }
        query = ""
        scope = nil
        selection = 0
        page = entry.page
        endSearch += 1
        flash(target)
    }

    func openSelected() {
        let list = visibleResults
        guard list.indices.contains(selection) else { return }
        open(list[selection].entry)
    }

    /// Scroll to the found row and blink it twice.
    func flash(_ id: String) {
        flashTask?.cancel()
        highlight = id
        highlightOn = false
        flashTask = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(250))
            for (on, wait) in [(true, 550), (false, 220), (true, 1500)] {
                guard !Task.isCancelled else { return }
                withAnimation(.easeInOut(duration: 0.22)) { self.highlightOn = on }
                try? await Task.sleep(for: .milliseconds(wait))
            }
            withAnimation(.easeOut(duration: 0.6)) { self.highlightOn = false }
            try? await Task.sleep(for: .milliseconds(650))
            if !Task.isCancelled { self.highlight = nil }
        }
    }
}

// MARK: - Anchor

extension View {
    /// So it can be found in search: the page scrolls to this row and highlights it.
    func settingsAnchor(_ id: String) -> some View { modifier(SettingsAnchor(id: id)) }
}

private struct SettingsAnchor: ViewModifier {
    let id: String
    @State private var router = SettingsRouter.shared

    func body(content: Content) -> some View {
        let on = router.highlight == id && router.highlightOn
        content
            .id(id)
            .background {
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(Color.accentColor.opacity(on ? 0.16 : 0))
                    .padding(.horizontal, -8)
                    .padding(.vertical, -4)
            }
            .overlay {
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .strokeBorder(Color.accentColor.opacity(on ? 0.85 : 0), lineWidth: 1.5)
                    .padding(.horizontal, -8)
                    .padding(.vertical, -4)
                    .allowsHitTesting(false)
            }
    }
}

// MARK: - Results

struct SettingsSearchResultsView: View {
    @Bindable private var router = SettingsRouter.shared
    @State private var keyMonitor: Any?
    @State private var recents = SettingsRecents.ids

    struct PageGroup: Identifiable {
        let page: SettingsPage
        let results: [SettingsSearchResult]
        var id: SettingsPage { page }
    }

    /// Pages are ordered by their best result.
    static func groups(_ results: [SettingsSearchResult]) -> [PageGroup] {
        var order: [SettingsPage] = []
        var buckets: [SettingsPage: [SettingsSearchResult]] = [:]
        for result in results {
            if buckets[result.entry.page] == nil { order.append(result.entry.page) }
            buckets[result.entry.page, default: []].append(result)
        }
        return order.map { PageGroup(page: $0, results: buckets[$0]!) }
    }

    var body: some View {
        Group {
            if router.query.trimmingCharacters(in: .whitespaces).isEmpty {
                SearchHome(recents: recents, search: { router.query = $0 }, clear: { SettingsRecents.clear(); recents = [] })
            } else if router.results.isEmpty {
                NoResults(query: router.query) { router.query = $0 }
            } else {
                results
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(nsColor: .windowBackgroundColor))
        .onAppear { installKeys(); recents = SettingsRecents.ids }
        .onDisappear { removeKeys() }
        .onChange(of: router.query) { router.selection = 0 }
        .onChange(of: router.scope) { router.selection = 0 }
    }

    private var results: some View {
        let all = router.results
        let filtered = all.filter { router.scope == nil || $0.entry.page == router.scope }
        let flat = router.visibleResults
        return ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    header(all: all, shown: filtered.count)
                    if let best = filtered.first {
                        BestMatchCard(result: best, selected: router.selection == 0) { router.open(best.entry) }
                            .id(best.id)
                    }
                    ForEach(Self.groups(Array(filtered.dropFirst()))) { group in
                        VStack(alignment: .leading, spacing: 6) {
                            PageHeader(page: group.page, count: group.results.count)
                            VStack(spacing: 0) {
                                ForEach(Array(group.results.enumerated()), id: \.element.id) { index, result in
                                    if index > 0 { Divider().padding(.leading, 50) }
                                    ResultRow(result: result, selected: flat.firstIndex { $0.id == result.id } == router.selection) {
                                        router.open(result.entry)
                                    }
                                    .id(result.id)
                                }
                            }
                            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(.background.secondary))
                            .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(.separator.opacity(0.6), lineWidth: 0.5))
                        }
                    }
                    KeyHints().padding(.top, 2)
                }
                .padding(.horizontal, 22)
                .padding(.vertical, 18)
            }
            .onChange(of: router.selection) { _, index in
                guard flat.indices.contains(index) else { return }
                withAnimation(.easeOut(duration: 0.15)) { proxy.scrollTo(flat[index].id, anchor: .center) }
            }
        }
    }

    private func header(all: [SettingsSearchResult], shown: Int) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Text("“\(router.query.trimmingCharacters(in: .whitespaces))”")
                    .font(.title2.weight(.semibold))
                    .lineLimit(1)
                Text("\(all.count) results")
                    .font(.title3)
                    .foregroundStyle(.secondary)
                Spacer()
            }
            let pages = Self.groups(all)
            if pages.count > 1 {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ScopeChip(title: String(localized: "All"), symbol: nil, tint: .accentColor, count: all.count, selected: router.scope == nil) {
                            router.scope = nil
                        }
                        ForEach(pages) { group in
                            ScopeChip(title: group.page.title, symbol: group.page.symbol, tint: group.page.tint,
                                      count: group.results.count, selected: router.scope == group.page) {
                                router.scope = router.scope == group.page ? nil : group.page
                            }
                        }
                    }
                }
            }
        }
    }

    // MARK: Keyboard

    /// While the search field has focus, ↑↓ moves between results; ↩ opens via `onSubmit(of: .search)`.
    private func installKeys() {
        guard keyMonitor == nil else { return }
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            let router = SettingsRouter.shared
            guard event.window?.contentViewController is NSHostingController<SettingsView> else { return event }
            // esc: the system clears the field first; pressing it again when empty leaves the search.
            if event.keyCode == 53, router.query.isEmpty {
                router.endSearch += 1
                return nil
            }
            guard !router.query.isEmpty else { return event }
            let count = router.visibleResults.count
            switch event.keyCode {
            case 125: // ↓
                if count > 0 { router.selection = min(router.selection + 1, count - 1) }
                return nil
            case 126: // ↑
                router.selection = max(router.selection - 1, 0)
                return nil
            case 48 where count > 0: // ⇥: change the page filter
                let pages = Self.groups(router.results).map(\.page)
                let order: [SettingsPage?] = [nil] + pages
                let index = order.firstIndex(of: router.scope) ?? 0
                let step = event.modifierFlags.contains(.shift) ? -1 : 1
                router.scope = order[(index + step + order.count) % order.count]
                return nil
            default:
                return event
            }
        }
    }

    private func removeKeys() {
        if let keyMonitor { NSEvent.removeMonitor(keyMonitor) }
        keyMonitor = nil
    }
}

// MARK: - Parts

/// The query's matching letters are bold and colored.
private func highlighted(_ title: String, _ ranges: [Range<Int>]) -> AttributedString {
    var text = AttributedString()
    let characters = Array(title)
    var index = 0
    for range in ranges where range.lowerBound >= index && range.upperBound <= characters.count {
        if range.lowerBound > index { text += AttributedString(String(characters[index..<range.lowerBound])) }
        var match = AttributedString(String(characters[range]))
        match.foregroundColor = .accentColor
        match.font = .body.weight(.bold)
        text += match
        index = range.upperBound
    }
    if index < characters.count { text += AttributedString(String(characters[index...])) }
    return text
}

private struct EntryIcon: View {
    let entry: SettingsEntry
    var size: CGFloat = 28

    var body: some View {
        Image(systemName: entry.symbol)
            .font(.system(size: size * 0.46, weight: .semibold))
            .foregroundStyle(.white)
            .frame(width: size, height: size)
            .background(RoundedRectangle(cornerRadius: size * 0.27, style: .continuous).fill(entry.page.tint.gradient))
    }
}

/// The control on the right: on/off switch, current value or arrow.
private struct EntryAccessory: View {
    let entry: SettingsEntry
    let hovering: Bool

    var body: some View {
        HStack(spacing: 8) {
            if let toggle = entry.toggle {
                Toggle("", isOn: toggle)
                    .labelsHidden()
                    .toggleStyle(.switch)
                    .controlSize(.small)
                    .help(toggle.wrappedValue ? String(localized: "Turn Off") : String(localized: "Turn On"))
            } else if let value = entry.value?() {
                Text(value)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(Capsule().fill(.quaternary))
            }
            Image(systemName: "arrow.right.circle.fill")
                .font(.system(size: 15))
                .foregroundStyle(hovering ? Color.accentColor : Color.secondary.opacity(0.45))
        }
    }
}

private struct ParentNote: View {
    let entry: SettingsEntry

    var body: some View {
        if let parent = entry.parent.flatMap(SettingsIndex.entry), let toggle = parent.toggle, !toggle.wrappedValue {
            HStack(spacing: 4) {
                Image(systemName: "info.circle")
                Text("Visible when “\(parent.title)” is on")
                Button("Turn On") { toggle.wrappedValue = true }
                    .buttonStyle(.link)
            }
            .font(.caption)
            .foregroundStyle(.orange)
        }
    }
}

private struct BestMatchCard: View {
    let result: SettingsSearchResult
    let selected: Bool
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        let entry = result.entry
        VStack(alignment: .leading, spacing: 6) {
            (result.isFuzzy ? Text("DID YOU MEAN THIS?") : Text("BEST MATCH"))
                .font(.caption2.weight(.bold))
                .tracking(0.6)
                .foregroundStyle(entry.page.tint)
            HStack(alignment: .center, spacing: 14) {
                EntryIcon(entry: entry, size: 44)
                VStack(alignment: .leading, spacing: 3) {
                    Text(highlighted(entry.title, result.highlights))
                        .font(.title3.weight(.medium))
                        .lineLimit(2)
                    Label(entry.breadcrumb, systemImage: entry.page.symbol)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .labelStyle(BreadcrumbLabelStyle())
                    if let detail = entry.detail {
                        Text(detail).font(.callout).foregroundStyle(.secondary).lineLimit(2)
                    }
                    ParentNote(entry: entry)
                }
                Spacer(minLength: 8)
                EntryAccessory(entry: entry, hovering: hovering || selected)
            }
        }
        .padding(16)
        .background {
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(LinearGradient(colors: [entry.page.tint.opacity(0.16), entry.page.tint.opacity(0.04)],
                                     startPoint: .topLeading, endPoint: .bottomTrailing))
        }
        .overlay {
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(selected ? Color.accentColor : entry.page.tint.opacity(0.3), lineWidth: selected ? 2 : 1)
        }
        .contentShape(RoundedRectangle(cornerRadius: 14))
        .onTapGesture(perform: action)
        .onHover { hovering = $0 }
        .help("Go to Setting")
    }
}

private struct BreadcrumbLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 4) {
            configuration.icon.font(.caption)
            configuration.title
        }
    }
}

private struct ResultRow: View {
    let result: SettingsSearchResult
    let selected: Bool
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        let entry = result.entry
        HStack(spacing: 12) {
            EntryIcon(entry: entry)
            VStack(alignment: .leading, spacing: 2) {
                Text(highlighted(entry.title, result.highlights))
                    .lineLimit(1)
                Text(entry.detail ?? entry.section)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                ParentNote(entry: entry)
            }
            Spacer(minLength: 8)
            EntryAccessory(entry: entry, hovering: hovering || selected)
        }
        .padding(.horizontal, 11)
        .padding(.vertical, 8)
        .background {
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(selected ? Color.accentColor.opacity(0.16) : (hovering ? Color.primary.opacity(0.05) : .clear))
                .padding(3)
        }
        .contentShape(Rectangle())
        .onTapGesture(perform: action)
        .onHover { hovering = $0 }
    }
}

private struct PageHeader: View {
    let page: SettingsPage
    let count: Int

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: page.symbol).foregroundStyle(page.tint)
            Text(page.title).fontWeight(.semibold)
            Text("\(count)").foregroundStyle(.tertiary)
        }
        .font(.subheadline)
        .padding(.leading, 4)
    }
}

private struct ScopeChip: View {
    let title: String
    let symbol: String?
    let tint: Color
    let count: Int
    let selected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                if let symbol { Image(systemName: symbol).font(.caption) }
                Text(title)
                Text("\(count)")
                    .font(.caption.weight(.semibold).monospacedDigit())
                    .padding(.horizontal, 5)
                    .background(Capsule().fill(selected ? .white.opacity(0.25) : Color.primary.opacity(0.08)))
            }
            .font(.callout)
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .foregroundStyle(selected ? .white : .primary)
            .background(Capsule().fill(selected ? AnyShapeStyle(tint.gradient) : AnyShapeStyle(Color.primary.opacity(0.06))))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
    }
}

private struct KeyHints: View {
    var body: some View {
        HStack(spacing: 14) {
            hint("↑↓", String(localized: "select"))
            hint("↩", String(localized: "go to setting"))
            hint("⇥", String(localized: "filter by page"))
            hint("esc", String(localized: "close search"))
        }
        .font(.caption)
        .foregroundStyle(.secondary)
        .frame(maxWidth: .infinity)
    }

    private func hint(_ key: String, _ text: String) -> some View {
        HStack(spacing: 4) {
            Text(key)
                .font(.caption.weight(.semibold).monospaced())
                .padding(.horizontal, 5)
                .padding(.vertical, 1)
                .background(RoundedRectangle(cornerRadius: 4).fill(Color.primary.opacity(0.08)))
            Text(text)
        }
    }
}

/// When the search field is empty: recently opened and suggestions.
private struct SearchHome: View {
    let recents: [String]
    let search: (String) -> Void
    let clear: () -> Void

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Search settings").font(.title2.weight(.semibold))
                    Text("Type what you want to do: “battery”, “hide notifications”, “shortcut”… Small typos are fine.")
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                let entries = recents.compactMap(SettingsIndex.entry)
                if !entries.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text("Recently opened").font(.headline)
                            Spacer()
                            Button("Clear", action: clear)
                                .buttonStyle(.link)
                                .font(.callout)
                        }
                        VStack(spacing: 0) {
                            ForEach(Array(entries.enumerated()), id: \.element.id) { index, entry in
                                if index > 0 { Divider().padding(.leading, 50) }
                                ResultRow(result: SettingsSearchResult(entry: entry, score: 0, highlights: [], isFuzzy: false), selected: false) {
                                    SettingsRouter.shared.open(entry)
                                }
                            }
                        }
                        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(.background.secondary))
                        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(.separator.opacity(0.6), lineWidth: 0.5))
                    }
                }
                VStack(alignment: .leading, spacing: 8) {
                    Text("Popular searches").font(.headline)
                    FlowChips(items: SettingsIndex.popular, action: search)
                }
                VStack(alignment: .leading, spacing: 8) {
                    Text("Browse pages").font(.headline)
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 8)], spacing: 8) {
                        ForEach(SettingsPage.allCases) { page in
                            let count = SettingsIndex.all.filter { $0.page == page }.count
                            Button {
                                SettingsRouter.shared.query = ""
                                SettingsRouter.shared.page = page
                                SettingsRouter.shared.endSearch += 1
                            } label: {
                                HStack(spacing: 8) {
                                    Image(systemName: page.symbol)
                                        .font(.system(size: 11, weight: .semibold))
                                        .foregroundStyle(.white)
                                        .frame(width: 22, height: 22)
                                        .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(page.tint.gradient))
                                    VStack(alignment: .leading, spacing: 0) {
                                        Text(page.title).lineLimit(1).minimumScaleFactor(0.85)
                                        Text("\(count) settings").font(.caption).foregroundStyle(.secondary)
                                    }
                                    Spacer(minLength: 0)
                                }
                                .padding(8)
                                .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(.background.secondary))
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
            .padding(22)
        }
    }
}

private struct NoResults: View {
    let query: String
    let search: (String) -> Void

    var body: some View {
        VStack(spacing: 14) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 38, weight: .light))
                .foregroundStyle(.tertiary)
            Text("No results for “\(query.trimmingCharacters(in: .whitespaces))”")
                .font(.title3.weight(.semibold))
            let suggestions = SettingsSearch.suggestions(for: query)
            if !suggestions.isEmpty {
                VStack(spacing: 8) {
                    Text("Did you mean:").foregroundStyle(.secondary)
                    FlowChips(items: suggestions, action: search)
                }
            }
            VStack(spacing: 8) {
                Text("Or try one of these:").foregroundStyle(.secondary)
                FlowChips(items: Array(SettingsIndex.popular.prefix(5)), action: search)
            }
            .padding(.top, 6)
        }
        .padding(30)
        .frame(maxWidth: 460)
    }
}

private struct FlowChips: View {
    let items: [String]
    let action: (String) -> Void

    var body: some View {
        FlowLayout(spacing: 6) {
            ForEach(items, id: \.self) { item in
                Button { action(item) } label: {
                    Text(item)
                        .font(.callout)
                        .padding(.horizontal, 11)
                        .padding(.vertical, 5)
                        .background(Capsule().fill(Color.accentColor.opacity(0.12)))
                        .foregroundStyle(Color.accentColor)
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
            }
        }
    }
}

/// Lays chips out as many as fit on a row, then wraps to the next.
private struct FlowLayout: Layout {
    var spacing: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let rows = arrange(width: proposal.width ?? .infinity, subviews)
        let width = rows.map { $0.width }.max() ?? 0
        let height = rows.map(\.height).reduce(0, +) + CGFloat(max(rows.count - 1, 0)) * spacing
        return CGSize(width: width, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = bounds.minY
        for row in arrange(width: bounds.width, subviews) {
            var x = bounds.minX
            for index in row.indices {
                let size = subviews[index].sizeThatFits(.unspecified)
                subviews[index].place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
                x += size.width + spacing
            }
            y += row.height + spacing
        }
    }

    private struct Row {
        var indices: [Int] = []
        var width: CGFloat = 0
        var height: CGFloat = 0
    }

    private func arrange(width: CGFloat, _ subviews: Subviews) -> [Row] {
        var rows: [Row] = [Row()]
        for index in subviews.indices {
            let size = subviews[index].sizeThatFits(.unspecified)
            if !rows[rows.count - 1].indices.isEmpty, rows[rows.count - 1].width + spacing + size.width > width {
                rows.append(Row())
            }
            var row = rows[rows.count - 1]
            row.width += (row.indices.isEmpty ? 0 : spacing) + size.width
            row.height = max(row.height, size.height)
            row.indices.append(index)
            rows[rows.count - 1] = row
        }
        return rows
    }
}
