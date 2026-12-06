import Foundation
import SwiftData
import os

private let logger = Logger(subsystem: Bundle.main.identifier, category: "SongBookSeeder")

/// Seeds the bundled songbooks into the SwiftData store. Runs only when
/// `songBookDataVersion` differs from the last seeded version; updates songs
/// in place by (songbook, number), removes songs that disappeared from the
/// bundled data (pruning their refs from user tags), and rebuilds the per-book
/// `BuiltInTag` catalogs. User tags themselves are never overwritten.
enum SongBookSeeder {

    @MainActor
    static func seed(into context: ModelContext) async throws {
        // Parse the bundled archives off the main actor — ~2.6 MB of JSON
        // across three books would otherwise freeze the UI behind the spinner.
        // Only the ModelContext work below runs on main.
        let parsed = try await Task.detached(priority: .userInitiated) {
            try Songbook.allCases.map { ($0, try parseSongs(for: $0)) }
        }.value

        try migrateLegacySingleBookData(in: context)

        for (book, songs) in parsed {
            try seed(book: book, songs: songs, in: context)
        }

        cleanupOrphanedVerses(in: context)

        // Persist before the caller records the seeded data version — relying
        // on a later autosave would let a crash in between mark a store as
        // seeded that never got the data (and skip the legacy migration until
        // the next hand-bumped version).
        try context.save()
    }

    /// Removes `SongVerse` rows no song points to. In-place song updates
    /// replace the verses array, and the relationship's delete rule doesn't
    /// cover removal-by-replacement, so without this sweep every re-seed would
    /// leak the previous verses (and historic re-seeds already have).
    @MainActor
    private static func cleanupOrphanedVerses(in context: ModelContext) {
        var songsFetch = FetchDescriptor<Song>()
        songsFetch.includePendingChanges = true
        var versesFetch = FetchDescriptor<SongVerse>()
        versesFetch.includePendingChanges = true
        guard let songs = try? context.fetch(songsFetch),
              let verses = try? context.fetch(versesFetch) else {
            return
        }
        let referenced = Set(songs.flatMap { $0.verses.map(\.persistentModelID) })
        for verse in verses where !referenced.contains(verse.persistentModelID) {
            context.delete(verse)
        }
    }

    /// One-time fixups for stores written before the multi-songbook model:
    /// songs and built-in tags get their implicit SH songbook, and user tags
    /// move from plain SH numbers (`songNumbers`) to `songRefs`.
    ///
    /// Fetch failures must propagate: swallowing one would let the seed finish
    /// and advance the data version, permanently skipping this migration —
    /// silently stranding user data in the legacy fields.
    @MainActor
    private static func migrateLegacySingleBookData(in context: ModelContext) throws {
        let sh = Songbook.sh.rawValue
        for song in try context.fetch(FetchDescriptor<Song>()) where song.songbook.isEmpty {
            song.songbook = sh
        }
        for tag in try context.fetch(FetchDescriptor<BuiltInTag>()) where tag.songbook.isEmpty {
            tag.songbook = sh
        }
        for tag in try context.fetch(FetchDescriptor<UserTag>()) where !tag.songNumbers.isEmpty {
            let migrated = tag.songNumbers.map { SongRef(songbook: sh, number: $0) }
            tag.songRefs = Array(Set(tag.songRefs).union(migrated)).sorted { ($0.songbook, $0.number) < ($1.songbook, $1.number) }
            tag.songNumbers = []
        }
    }

    @MainActor
    private static func seed(book: Songbook, songs: [SongStub], in context: ModelContext) throws {
        let raw = book.rawValue
        var descriptor = FetchDescriptor<Song>(
            predicate: #Predicate<Song> { $0.songbook == raw },
            sortBy: [SortDescriptor<Song>(\.number)]
        )
        descriptor.includePendingChanges = true
        let existing = try context.fetch(descriptor)

        let byNumber = Dictionary(existing.map { ($0.number, $0) }, uniquingKeysWith: { a, _ in a })
        let incomingNumbers = Set(songs.map(\.number))

        for stub in songs {
            if let current = byNumber[stub.number] {
                current.update(from: stub)
            } else {
                context.insert(Song(from: stub, in: book))
            }
        }

        // Remove songs no longer present in the bundled archive, and prune
        // their refs from user tags so no orphaned references linger.
        let removedNumbers = Set(existing.map(\.number)).subtracting(incomingNumbers)
        for current in existing where removedNumbers.contains(current.number) {
            context.delete(current)
        }
        if !removedNumbers.isEmpty {
            let removedRefs = Set(removedNumbers.map { SongRef(songbook: raw, number: $0) })
            let userTags = try context.fetch(FetchDescriptor<UserTag>())
            for tag in userTags where tag.songRefs.contains(where: removedRefs.contains) {
                tag.songRefs.removeAll(where: removedRefs.contains)
            }
        }

        reconcileBuiltInTags(for: book, from: songs, in: context)
    }

    /// Rebuilds the book's `BuiltInTag` catalog to match the distinct set of
    /// tags in its bundled songs, so the filter UI can list built-in tags
    /// without scanning every song.
    @MainActor
    private static func reconcileBuiltInTags(for book: Songbook, from songs: [SongStub], in context: ModelContext) {
        let raw = book.rawValue
        let incomingNames = Set(songs.flatMap(\.tags))

        let existing = ((try? context.fetch(FetchDescriptor<BuiltInTag>())) ?? [])
            .filter { $0.songbook == raw }
        let existingNames = Set(existing.map(\.name))

        for tag in existing where !incomingNames.contains(tag.name) {
            context.delete(tag)
        }
        for name in incomingNames where !existingNames.contains(name) {
            context.insert(BuiltInTag(songbook: raw, name: name))
        }
    }
}

extension Song {
    convenience init(from songStub: SongStub, in book: Songbook) {
        var verses: [SongVerse] = []
        for (index, verseStub) in songStub.verses.enumerated() {
            verses.append(SongVerse(orderIndex: index, number: verseStub.number, lines: verseStub.lines))
        }
        self.init(songbook: book.rawValue,
                  number: songStub.number,
                  title: songStub.title,
                  verses: verses,
                  searchableCacheString: songStub.songTextDiacriticsInsensitive(),
                  sheets: songStub.sheets,
                  builtInTags: songStub.tags)
    }

    func update(from songStub: SongStub) {
        var verses: [SongVerse] = []
        for (index, verseStub) in songStub.verses.enumerated() {
            verses.append(SongVerse(orderIndex: index, number: verseStub.number, lines: verseStub.lines))
        }
        self.title = songStub.title
        self.verses = verses
        self.searchableCacheString = songStub.songTextDiacriticsInsensitive()
        self.sheets = songStub.sheets
        self.builtInTags = songStub.tags
        // Note: user tags live on `UserTag.songRefs` and are never touched
        // here, so user data survives re-seed.
    }
}
