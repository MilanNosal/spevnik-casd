import SwiftData

/// Deduplicated catalog of built-in tag names, reconciled from the bundled JSON
/// during the song re-seed. Lets the filter UI list all built-in tags without
/// flat-mapping every song on each render. Per-song membership still lives in
/// `Song.builtInTags`.
@Model
final class BuiltInTag {
    /// Raw value of `Songbook`; tags are scoped per book (names and language
    /// differ between hymnals). Literal default — see `Song.songbook`.
    /// Uniqueness of (songbook, name) is kept by the seeder's reconcile pass,
    /// not by a constraint.
    var songbook: String = "SH"
    var name: String

    init(songbook: String, name: String) {
        self.songbook = songbook
        self.name = name
    }
}
