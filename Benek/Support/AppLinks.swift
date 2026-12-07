import Foundation

/// Links the app exposes to the outside. If the repository address changes, only this file changes.
nonisolated enum AppLinks {
    static let repository = URL(string: "https://github.com/Autumnnus/benek")!
    static let releases = URL(string: "https://github.com/Autumnnus/benek/releases/latest")!
    static let newIssue = URL(string: "https://github.com/Autumnnus/benek/issues/new")!
    static let license = URL(string: "https://github.com/Autumnnus/benek/blob/main/LICENSE")!
    /// Donation page. The page does not exist until the GitHub Sponsors application is approved; until then it stays nil and
    /// the app shows no donation link. Once approved: write the `sponsorPage` value here
    /// (also remove the FUNDING.yml line in .gitattributes and add the support section to the README).
    static let sponsor: URL? = nil
    static let sponsorPage = URL(string: "https://github.com/sponsors/Autumnnus")
    /// The latest published release's tag is read from here (update check).
    static let latestRelease = URL(string: "https://api.github.com/repos/Autumnnus/benek/releases/latest")!
}
