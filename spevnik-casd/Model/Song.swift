import SwiftData

@Model
final class Song: Hashable {
    /// Raw value of `Songbook`. The default must stay a literal — SwiftData's
    /// lightweight migration fills existing rows reliably only from literal
    /// defaults — and defaults to SH so stores predating the multi-songbook
    /// model migrate in place.
    /// Uniqueness of (songbook, number) is enforced by the seeder's upsert, not
    /// by a constraint — keeps migrations lightweight and CloudKit possible.
    var songbook: String = "SH"
    var number: Int
    var title: String

    /// Cascade so deleting a song removes its verses; replaced verses from
    /// in-place updates are swept by the seeder's orphan cleanup.
    @Relationship(deleteRule: .cascade)
    var verses: [SongVerse]
    var searchableCacheString: String
    var sheets: [String] = []

    /// Built-in tags, re-seeded from the bundled JSON. Safe to overwrite on update.
    var builtInTags: [String] = []

    init(songbook: String, number: Int, title: String, verses: [SongVerse], searchableCacheString: String, sheets: [String] = [], builtInTags: [String] = []) {
        self.songbook = songbook
        self.number = number
        self.title = title
        self.verses = verses
        self.searchableCacheString = searchableCacheString
        self.sheets = sheets
        self.builtInTags = builtInTags
    }

    var ref: SongRef {
        SongRef(songbook: songbook, number: number)
    }

    func hash(into hasher: inout Hasher) {
        hasher.combine(songbook)
        hasher.combine(number)
    }

    /// Whether this song carries the given built-in tag. User-tag membership lives
    /// on `UserTag.songRefs` and is resolved by the caller.
    func matchesBuiltIn(_ name: String) -> Bool {
        builtInTags.contains(name)
    }
}
