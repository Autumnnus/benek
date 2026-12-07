import Foundation

/// Sample content for preview renders (`--render-previews`, onboarding images, README and site shots).
/// Not localized on purpose: it is fake data, not UI text. Turkish renders get Turkish samples so the
/// Turkish screenshots look natural; every other language gets the English sample.
enum PreviewSample {
    static var isTurkish: Bool { Locale.preferredLanguages.first?.hasPrefix("tr") == true }

    static func text(_ english: String, tr turkish: String) -> String {
        isTurkish ? turkish : english
    }
}
