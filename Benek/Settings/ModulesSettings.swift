import SwiftUI

/// Settings › Modules: turn tabs on/off and reorder them by dragging; choose the quick actions in the top bar.
struct ModulesSettings: View {
    @Bindable private var settings = AppSettings.shared

    var body: some View {
        Form {
            Section {
                ModuleRow(tab: .home, on: .constant(true))
                    .moveDisabled(true)
                    .settingsAnchor("modules.tabs")
                ForEach(NotchTab.ordered.filter(\.isRemovable)) { tab in
                    ModuleRow(tab: tab, on: Binding { tab.isEnabled } set: { tab.setEnabled($0) })
                        .settingsAnchor("module.\(tab.rawValue)")
                        .contextMenu {
                            Button("Move Up") { step(tab, -1) }
                            Button("Move Down") { step(tab, 1) }
                        }
                }
                .onMove { NotchTab.move(from: $0, to: $1) }
            } header: {
                Text("Tabs")
            } footer: {
                Text("Drag to reorder. A module you turn off doesn’t appear in the notch and doesn’t run in the background; you can turn it back on anytime. You can also right-click a tab in the open notch to move it or turn it off.")
            }

            Section {
                ForEach(QuickAction.allCases.filter(\.isAvailable)) { action in
                    Toggle(isOn: Binding { action.isPinned } set: { _ in action.togglePinned() }) {
                        Label(action.title, systemImage: action.symbol)
                    }
                    .settingsAnchor("header.\(action.rawValue)")
                }
            } header: {
                Text("Top bar buttons")
            } footer: {
                Text("The ones you select appear right in the open notch’s top bar. All of them are also in the panel that opens with the grid button in the top bar, where you can pin one with the pin in its corner.")
            }
        }
    }

    /// One position up/down, including closed tabs.
    private func step(_ tab: NotchTab, _ offset: Int) {
        var list = NotchTab.ordered.filter(\.isRemovable)
        guard let index = list.firstIndex(of: tab), list.indices.contains(index + offset) else { return }
        list.swapAt(index, index + offset)
        settings.tabOrder = list.map(\.rawValue)
    }
}

private struct ModuleRow: View {
    let tab: NotchTab
    @Binding var on: Bool

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "line.3.horizontal")
                .foregroundStyle(.tertiary)
                .opacity(tab.isRemovable ? 1 : 0)
            Image(systemName: tab.symbol)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 22, height: 22)
                .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(Color.accentColor.gradient))
                .opacity(on ? 1 : 0.4)
            VStack(alignment: .leading, spacing: 1) {
                Text(tab.title)
                Text(tab.summary).font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            if tab.isRemovable {
                Toggle("", isOn: $on).labelsHidden().toggleStyle(.switch).controlSize(.small)
            } else {
                Text("Always").font(.caption).foregroundStyle(.secondary)
            }
        }
    }
}
