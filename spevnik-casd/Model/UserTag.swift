import SwiftData

/// A user-defined tag. Self-contained: it references songs by their stable
/// `number` rather than a SwiftData relationship, so it is fully decoupled from
/// the destructively re-seeded `Song` store and survives re-seeds.
///
/// Being self-contained (name + song numbers, trivially Codable) also makes it
/// ready to mirror to iCloud via `NSUbiquitousKeyValueStore` later. That path
/// keeps the SwiftData store local-only, so the unique-name constraint is fine.
@Model
final class UserTag {
    /// The tag's identity. The SwiftData store is local-only (the planned
    /// iCloud mirror goes through `NSUbiquitousKeyValueStore`), so the unique
    /// constraint is fine to keep.
    @Attribute(.unique)
    var name: String

    /// Songs across all songbooks. One tag can span books; filtering per book
    /// happens at the call site.
    var songRefs: [SongRef] = []

    /// Deprecated: pre-multi-songbook storage (implicitly SH). Migrated into
    /// `songRefs` by the seeder on first launch after the upgrade; kept so the
    /// schema change stays a lightweight migration.
    var songNumbers: [Int] = []

    init(name: String, songRefs: [SongRef] = []) {
        self.name = name
        self.songRefs = songRefs
    }

    func contains(_ ref: SongRef) -> Bool {
        songRefs.contains(ref)
    }
}

/// Distinguishes the two tag namespaces. A built-in "Advent" and a user "Advent"
/// are different tags.
enum TagKind: Hashable {
    case builtIn
    case user
}

/// Stable identity for a tag across both namespaces, used for filter selection
/// and list rows. Names can collide between kinds, so identity is kind + name.
struct TagID: Hashable, Identifiable {
    let kind: TagKind
    let name: String

    var id: String { "\(kind)::\(name)" }
}
