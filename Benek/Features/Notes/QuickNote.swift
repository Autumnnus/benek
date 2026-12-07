import AppKit
import Observation

/// A quick note written in the notch; saved to Apple Notes via AppleScript. The draft is kept until it is saved.
@Observable
final class QuickNote {
    static let shared = QuickNote()

    struct SavedNote: Codable, Identifiable, Equatable {
        var id = UUID()
        let title: String
        let date: Date
    }

    var draft: String = UserDefaults.standard.string(forKey: "quickNoteDraft") ?? "" {
        didSet { if !isPreview { UserDefaults.standard.set(draft, forKey: "quickNoteDraft") } }
    }
    @ObservationIgnored private var isPreview = false
    private(set) var isSaving = false
    /// Short status message after saving.
    private(set) var notice: String?
    /// Latest notes saved from here (title and date only).
    private(set) var recent: [SavedNote] = {
        guard let data = UserDefaults.standard.data(forKey: "quickNoteRecent") else { return [] }
        return (try? JSONDecoder().decode([SavedNote].self, from: data)) ?? []
    }()

    /// Preview; does not touch the user's real draft.
    func loadPreview() {
        isPreview = true
        draft = PreviewSample.text("Meeting notes\nTry the new tab layout, collect feedback on Friday.", tr: "Toplantı notları\nYeni sekme düzenini dene, geri bildirimleri cuma topla.")
        recent = [SavedNote(title: PreviewSample.text("Shopping list", tr: "Alışveriş listesi"), date: .now.addingTimeInterval(-3600))]
    }

    private nonisolated static let scriptQueue = DispatchQueue(label: "\(AppIdentity.bundleID).notes")

    var title: String {
        draft.split(separator: "\n", omittingEmptySubsequences: true).first.map(String.init)?
            .trimmingCharacters(in: .whitespaces) ?? ""
    }

    func save() {
        let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !isSaving else { return }
        isSaving = true
        let title = self.title
        Task {
            let error = await Self.createNote(html: Self.html(from: text))
            isSaving = false
            if let error {
                show(error == -1743
                     ? String(localized: "Notes access needed: System Settings › Privacy & Security › Automation")
                     : String(localized: "Couldn’t save (\(error)). Your draft is kept."))
                return
            }
            draft = ""
            recent.insert(SavedNote(title: title, date: .now), at: 0)
            recent = Array(recent.prefix(5))
            UserDefaults.standard.set(try? JSONEncoder().encode(recent), forKey: "quickNoteRecent")
            show(String(localized: "Saved to Notes"))
        }
    }

    func openNotes() {
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.Notes") {
            NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
        }
    }

    private func show(_ text: String) {
        notice = text
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(4))
            if self?.notice == text { self?.notice = nil }
        }
    }

    /// Notes takes the body as HTML; the first line becomes the note's title.
    private static func html(from text: String) -> String {
        text.components(separatedBy: "\n").map { line in
            let escaped = line
                .replacingOccurrences(of: "&", with: "&amp;")
                .replacingOccurrences(of: "<", with: "&lt;")
                .replacingOccurrences(of: ">", with: "&gt;")
            return escaped.isEmpty ? "<div><br></div>" : "<div>\(escaped)</div>"
        }.joined()
    }

    /// Returns an error code (nil: success). Writes to the default account's default folder.
    private nonisolated static func createNote(html: String) async -> Int? {
        let body = html.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"")
        let source = """
            tell application id "com.apple.Notes"
                make new note at (default folder of default account) with properties {body:"\(body)"}
            end tell
            """
        return await withCheckedContinuation { continuation in
            scriptQueue.async {
                var error: NSDictionary?
                NSAppleScript(source: source)?.executeAndReturnError(&error)
                continuation.resume(returning: error.map { ($0[NSAppleScript.errorNumber] as? Int) ?? -1 })
            }
        }
    }
}
