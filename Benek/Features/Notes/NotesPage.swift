import SwiftUI

/// Notes tab: incomplete reminders on the left, a quick note saved to Apple Notes on the right.
struct NotesPage: View {
    var body: some View {
        HStack(spacing: 12) {
            RemindersColumn()
                .frame(maxWidth: .infinity)
            Rectangle().fill(.white.opacity(0.08)).frame(width: 1).padding(.vertical, 4)
            QuickNoteColumn()
                .frame(maxWidth: .infinity)
        }
    }
}

// MARK: - Reminders

private struct RemindersColumn: View {
    @State private var reminders = RemindersService.shared
    @State private var newTitle = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ColumnHeader(symbol: "checklist", title: String(localized: "Reminders"),
                         count: reminders.hasAccess ? reminders.items.count : nil) {
                HeaderLink(symbol: "arrow.up.forward.app", help: String(localized: "Open Reminders")) { reminders.openApp() }
            }
            if reminders.hasAccess {
                InputCapsule(placeholder: String(localized: "New reminder"), text: $newTitle, symbol: "plus") {
                    reminders.add(newTitle)
                    newTitle = ""
                }
                if reminders.items.isEmpty {
                    Placeholder(symbol: "checkmark.circle", title: String(localized: "All Done"),
                                detail: String(localized: "No incomplete reminders."))
                } else {
                    VerticalScroll {
                        LazyVStack(spacing: 2) {
                            ForEach(reminders.items) { item in
                                ReminderRow(item: item, done: reminders.completing.contains(item.id))
                                    .transition(.blurFade)
                            }
                        }
                    }
                }
            } else {
                Placeholder(symbol: "checklist", title: String(localized: "No Access to Reminders"),
                            detail: String(localized: "Allow access to see and check off your lists here.")) {
                    Button(reminders.status == .notDetermined ? "Allow" : "Open Settings") {
                        if reminders.status == .notDetermined {
                            reminders.requestAccess()
                        } else if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Reminders") {
                            NSWorkspace.shared.open(url)
                        }
                    }
                    .buttonStyle(PillButtonStyle())
                }
            }
        }
        .frame(maxHeight: .infinity, alignment: .top)
    }
}

private struct ReminderRow: View {
    let item: ReminderItem
    let done: Bool
    @State private var hovering = false

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 7) {
            Button {
                Haptics.tap()
                withAnimation(.easeOut(duration: 0.2)) { RemindersService.shared.complete(item) }
            } label: {
                Image(systemName: done ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 13))
                    .foregroundStyle(item.color.opacity(done ? 1 : 0.9))
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(done)
            .help("Mark as completed")

            VStack(alignment: .leading, spacing: 1) {
                Text(item.title)
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(.white.opacity(done ? 0.4 : 0.9))
                    .strikethrough(done, color: .white.opacity(0.4))
                    .lineLimit(hovering ? 3 : 1)
                if let due = dueText {
                    Text(due)
                        .font(.system(size: 9.5, weight: .medium))
                        .foregroundStyle(item.isOverdue ? Color.red.opacity(0.9) : .white.opacity(0.45))
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            if hovering {
                Text(item.listName)
                    .font(.system(size: 9.5, weight: .semibold))
                    .foregroundStyle(item.color.opacity(0.9))
                    .lineLimit(1)
            }
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 4)
        .background(RoundedRectangle(cornerRadius: 8).fill(.white.opacity(hovering ? 0.07 : 0)))
        .onHover { hovering = $0 }
        .animation(.easeOut(duration: 0.15), value: hovering)
    }

    private var dueText: String? {
        guard let due = item.due else { return nil }
        let calendar = Calendar.current
        let day: String
        if calendar.isDateInToday(due) {
            day = String(localized: "Today")
        } else if calendar.isDateInTomorrow(due) {
            day = String(localized: "Tomorrow")
        } else if calendar.isDateInYesterday(due) {
            day = String(localized: "Yesterday")
        } else {
            day = due.formatted(.dateTime.day().month(.abbreviated))
        }
        return item.hasTime ? "\(day) \(due.formatted(date: .omitted, time: .shortened))" : day
    }
}

// MARK: - Quick note

private struct QuickNoteColumn: View {
    @State private var note = QuickNote.shared
    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ColumnHeader(symbol: "note.text", title: String(localized: "Quick Note"), count: nil) {
                HeaderLink(symbol: "arrow.up.forward.app", help: String(localized: "Open Notes")) { note.openNotes() }
            }
            ZStack(alignment: .topLeading) {
                if PreviewRenderer.isRendering {
                    Text(note.draft)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                } else {
                    TextEditor(text: $note.draft)
                        .scrollContentBackground(.hidden)
                        .scrollIndicators(.never)
                        .focused($focused)
                }
                if note.draft.isEmpty {
                    Text("Write anything… The first line becomes the title.")
                        .foregroundStyle(.white.opacity(0.3))
                        .padding(.leading, 5)
                        .allowsHitTesting(false)
                }
            }
            .font(.system(size: 11.5))
            .foregroundStyle(.white.opacity(0.9))
            .padding(6)
            .frame(maxHeight: .infinity)
            .background(RoundedRectangle(cornerRadius: 10).fill(.white.opacity(0.06)))
            .contentShape(Rectangle())
            .onTapGesture { focused = true }

            HStack(spacing: 6) {
                footer
                    .frame(maxWidth: .infinity, alignment: .leading)
                Button {
                    note.save()
                } label: {
                    Label(note.isSaving ? "Saving…" : "Save to Notes", systemImage: "square.and.arrow.down")
                }
                .buttonStyle(PillButtonStyle(prominent: true))
                .keyboardShortcut(.return, modifiers: .command)
                .disabled(note.draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || note.isSaving)
                .help("Save to Notes (⌘⏎)")
            }
        }
        .frame(maxHeight: .infinity, alignment: .top)
    }

    @ViewBuilder
    private var footer: some View {
        Group {
            if let notice = note.notice {
                Text(notice)
                    .foregroundStyle(.white.opacity(0.7))
                    .transition(.blurFade)
            } else if let last = note.recent.first {
                Text("Last: \(last.title) · \(last.date.formatted(.relative(presentation: .named)))")
                    .foregroundStyle(.white.opacity(0.4))
            }
        }
        .font(.system(size: 9.5, weight: .medium))
        .lineLimit(1)
        .animation(.easeOut(duration: 0.2), value: note.notice)
    }
}

// MARK: - Shared parts

private struct ColumnHeader<Trailing: View>: View {
    let symbol: String
    let title: String
    let count: Int?
    @ViewBuilder let trailing: Trailing

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: symbol)
                .font(.system(size: 10.5, weight: .semibold))
            Text(title)
                .font(.system(size: 11.5, weight: .semibold))
            if let count {
                Text("\(count)")
                    .font(.system(size: 9.5, weight: .bold, design: .rounded))
                    .foregroundStyle(.white.opacity(0.5))
            }
            Spacer(minLength: 0)
            trailing
        }
        .foregroundStyle(.white.opacity(0.85))
        .frame(height: 18)
    }
}

private struct HeaderLink: View {
    let symbol: String
    let help: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(.white.opacity(0.5))
                .frame(width: 18, height: 18)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(help)
    }
}

private struct InputCapsule: View {
    let placeholder: String
    @Binding var text: String
    let symbol: String
    let submit: () -> Void

    var body: some View {
        HStack(spacing: 5) {
            Image(systemName: symbol)
                .font(.system(size: 10, weight: .bold))
                .foregroundStyle(.white.opacity(0.45))
            if PreviewRenderer.isRendering {
                Text(placeholder).foregroundStyle(.white.opacity(0.35))
                    .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                TextField(placeholder, text: $text)
                    .textFieldStyle(.plain)
                    .foregroundStyle(.white)
                    .onSubmit(submit)
            }
        }
        .font(.system(size: 11))
        .padding(.horizontal, 7)
        .frame(height: 22)
        .background(RoundedRectangle(cornerRadius: 7).fill(.white.opacity(0.08)))
    }
}

private struct Placeholder<Action: View>: View {
    let symbol: String
    let title: String
    let detail: String
    @ViewBuilder let action: Action

    var body: some View {
        VStack(spacing: 5) {
            Image(systemName: symbol)
                .font(.system(size: 18))
                .foregroundStyle(.white.opacity(0.3))
            Text(title)
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundStyle(.white.opacity(0.55))
            Text(detail)
                .font(.system(size: 10.5))
                .foregroundStyle(.white.opacity(0.35))
                .multilineTextAlignment(.center)
            action
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

extension Placeholder where Action == EmptyView {
    init(symbol: String, title: String, detail: String) {
        self.init(symbol: symbol, title: title, detail: detail) { EmptyView() }
    }
}

private struct PillButtonStyle: ButtonStyle {
    var prominent = false
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 10.5, weight: .semibold))
            .foregroundStyle(.white.opacity(isEnabled ? 0.95 : 0.4))
            .padding(.horizontal, 9)
            .frame(height: 22)
            .background(Capsule().fill(prominent && isEnabled ? Color.accentColor.opacity(0.85) : .white.opacity(0.12)))
            .opacity(configuration.isPressed ? 0.7 : 1)
    }
}
