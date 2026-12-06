import Foundation
import SwiftData

/// Portable backup of the user's personal data, exported/imported as a JSON
/// file. The container is generic: each kind of personal data is an optional
/// section, so backups from versions that lack (or add) a section still import.
/// Today the only section is the user's own tags.
///
/// A tag spanning several songbooks is stored as one entry per (name, songbook)
/// pair; import merges entries by name, so cross-book tags survive the round
/// trip. Entries for songbooks this app version doesn't know are silently
/// skipped.
struct ProfileBackup: Codable {
    var version: Int
    var exportedAt: Date

    // MARK: Sections (all optional — absent sections are simply not imported)

    var userTags: [TagBackup]?

    struct TagBackup: Codable {
        var songbook: String
        var name: String
        var songNumbers: [Int]
    }

    static let currentVersion = 1
    static let knownSongbooks = Set(Songbook.allCases.map(\.rawValue))

    enum ImportMode {
        case merge
        case replace
    }
}

enum ProfileBackupError: LocalizedError {
    case unsupportedVersion(Int)
    case unreadable

    var errorDescription: String? {
        switch self {
        case .unsupportedVersion:
            return "Záloha pochádza z novšej verzie aplikácie. Aktualizujte aplikáciu a skúste to znova."
        case .unreadable:
            return "Súbor sa nepodarilo načítať. Skontrolujte, že ide o zálohu z tejto aplikácie."
        }
    }
}

extension ProfileBackup {

    // MARK: - Export

    @MainActor
    static func exportData(from context: ModelContext) throws -> Data {
        let tags = try context.fetch(FetchDescriptor<UserTag>(sortBy: [SortDescriptor(\.name)]))
        var entries: [TagBackup] = []
        for tag in tags {
            // Union in legacy pre-migration assignments (implicitly SH): if the
            // user exports before the seed migrated them (or seeding keeps
            // failing), songRefs alone would produce an empty backup whose
            // replace-import would wipe the real data. After migration
            // `songNumbers` is empty and this is a no-op.
            let refs = Set(tag.songRefs)
                .union(tag.songNumbers.map { SongRef(songbook: Songbook.sh.rawValue, number: $0) })
            let byBook = Dictionary(grouping: refs, by: \.songbook)
            if byBook.isEmpty {
                // Keep empty tags so their names survive the round trip.
                entries.append(TagBackup(songbook: Songbook.sh.rawValue, name: tag.name, songNumbers: []))
            } else {
                for book in byBook.keys.sorted() {
                    entries.append(TagBackup(songbook: book,
                                             name: tag.name,
                                             songNumbers: byBook[book]!.map(\.number).sorted()))
                }
            }
        }
        let backup = ProfileBackup(
            version: currentVersion,
            exportedAt: Date(),
            userTags: entries
        )
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try encoder.encode(backup)
    }

    static func suggestedFileName(for date: Date = Date()) -> String {
        let formatter = DateFormatter()
        // Fixed locale and calendar so the filename date stays Gregorian with
        // Latin digits regardless of the device's region settings.
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.dateFormat = "yyyy-MM-dd"
        return "spevnik-zaloha-\(formatter.string(from: date))"
    }

    // MARK: - Import

    /// Reads the picked backup file off the main thread with file coordination,
    /// so a not-yet-downloaded iCloud Drive item gets fetched instead of
    /// failing, and a slow provider can't block the UI.
    static func read(from url: URL) async throws -> Data {
        try await Task.detached(priority: .userInitiated) {
            let accessing = url.startAccessingSecurityScopedResource()
            defer { if accessing { url.stopAccessingSecurityScopedResource() } }

            var coordinationError: NSError?
            var readError: Error?
            var data: Data?
            NSFileCoordinator().coordinate(readingItemAt: url, options: [], error: &coordinationError) { actualURL in
                do {
                    data = try Data(contentsOf: actualURL)
                } catch {
                    readError = error
                }
            }
            if let coordinationError { throw coordinationError }
            if let readError { throw readError }
            guard let data else { throw CocoaError(.fileReadUnknown) }
            return data
        }.value
    }

    static func decode(_ data: Data) throws -> ProfileBackup {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard let backup = try? decoder.decode(ProfileBackup.self, from: data) else {
            throw ProfileBackupError.unreadable
        }
        guard backup.version <= currentVersion else {
            throw ProfileBackupError.unsupportedVersion(backup.version)
        }
        return backup
    }

    /// Applies every section of the backup to the store. `merge` adds to what
    /// is there and never deletes anything; `replace` first removes the user's
    /// existing data covered by the backup's sections.
    @MainActor
    func apply(mode: ImportMode, in context: ModelContext) throws -> ImportSummary {
        // Commit whatever is pending in the shared context first (tag edits are
        // made without an explicit save), so the rollback below can only ever
        // discard this import's own changes.
        try context.save()

        var summary = ImportSummary()
        do {
            if userTags != nil {
                summary.importedTags = try applyUserTags(mode: mode, in: context)
            }
            try context.save()
        } catch {
            // Discard the half-applied import (deletes/inserts pending in the
            // main context), so a later autosave can't persist a failed import.
            context.rollback()
            throw error
        }
        return summary
    }

    struct ImportSummary {
        var importedTags = 0
    }

    // MARK: User tags section

    /// Tags from this backup for songbooks this app knows, with empty names
    /// dropped and entries merged by name across books. Numbers are not yet
    /// validated against the store — that needs a context, see `applyUserTags`.
    var sanitizedTags: [(name: String, refs: [SongRef])] {
        var byName: [String: Set<SongRef>] = [:]
        var order: [String] = []
        for tag in userTags ?? [] where Self.knownSongbooks.contains(tag.songbook) {
            let name = tag.name.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !name.isEmpty else { continue }
            if byName[name] == nil { order.append(name) }
            byName[name, default: []].formUnion(tag.songNumbers.map { SongRef(songbook: tag.songbook, number: $0) })
        }
        return order.map { (name: $0, refs: Self.sorted(byName[$0]!)) }
    }

    private static func sorted(_ refs: some Collection<SongRef>) -> [SongRef] {
        refs.sorted { ($0.songbook, $0.number) < ($1.songbook, $1.number) }
    }

    @MainActor
    private func applyUserTags(mode: ImportMode, in context: ModelContext) throws -> Int {
        // Valid song numbers per book, to drop refs to songs that don't exist.
        var validByBook: [String: Set<Int>] = [:]
        for song in try context.fetch(FetchDescriptor<Song>()) {
            validByBook[song.songbook, default: []].insert(song.number)
        }
        let incoming: [(name: String, refs: [SongRef])] = sanitizedTags.map { tag in
            (tag.name, tag.refs.filter { validByBook[$0.songbook]?.contains($0.number) == true })
        }

        let existing = try context.fetch(FetchDescriptor<UserTag>())
        let byName = Dictionary(existing.map { ($0.name, $0) }, uniquingKeysWith: { a, _ in a })
        switch mode {
        case .replace:
            // Update same-named tags in place and delete only the absent ones.
            // Deleting and re-inserting the same unique name in one pending
            // transaction is order-dependent (the upsert can land on the row
            // being deleted) and could drop the imported tag.
            let incomingNames = Set(incoming.map(\.name))
            for tag in existing where !incomingNames.contains(tag.name) {
                context.delete(tag)
            }
            for tag in incoming {
                if let current = byName[tag.name] {
                    current.songRefs = tag.refs
                    // Clear legacy pre-migration numbers too: export and the
                    // seed migration union them back in, which would resurrect
                    // assignments the user explicitly replaced.
                    current.songNumbers = []
                } else {
                    context.insert(UserTag(name: tag.name, songRefs: tag.refs))
                }
            }
        case .merge:
            for tag in incoming {
                if let current = byName[tag.name] {
                    current.songRefs = Self.sorted(Set(current.songRefs).union(tag.refs))
                } else {
                    context.insert(UserTag(name: tag.name, songRefs: tag.refs))
                }
            }
        }
        return incoming.count
    }
}
