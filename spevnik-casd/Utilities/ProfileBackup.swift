import Foundation
import SwiftData

/// Portable backup of the user's personal data, exported/imported as a JSON
/// file. The container is generic: each kind of personal data is an optional
/// section, so backups from versions that lack (or add) a section still import.
/// Today the only section is the user's own tags.
///
/// Each tag carries a `songbook` identifier so the format survives the planned
/// multi-songbook model: today everything is "SH", and an import silently skips
/// tags for songbooks this app version doesn't know.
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
    static let currentSongbook = "SH"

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
        let backup = ProfileBackup(
            version: currentVersion,
            exportedAt: Date(),
            userTags: tags.map {
                TagBackup(songbook: currentSongbook, name: $0.name, songNumbers: $0.songNumbers.sorted())
            }
        )
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try encoder.encode(backup)
    }

    static func suggestedFileName(for date: Date = Date()) -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd"
        return "spevnik-zaloha-\(formatter.string(from: date))"
    }

    // MARK: - Import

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

    /// Tags from this backup that apply to the current songbook, with empty
    /// names dropped and duplicate names merged. Numbers are not yet validated
    /// against the store — that needs a context, see `applyUserTags`.
    var sanitizedTags: [TagBackup] {
        var byName: [String: [Int]] = [:]
        var order: [String] = []
        for tag in userTags ?? [] where tag.songbook == Self.currentSongbook {
            let name = tag.name.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !name.isEmpty else { continue }
            if byName[name] == nil { order.append(name) }
            byName[name, default: []].append(contentsOf: tag.songNumbers)
        }
        return order.map { TagBackup(songbook: Self.currentSongbook, name: $0, songNumbers: Array(Set(byName[$0]!)).sorted()) }
    }

    @MainActor
    private func applyUserTags(mode: ImportMode, in context: ModelContext) throws -> Int {
        let validNumbers = Set(try context.fetch(FetchDescriptor<Song>()).map(\.number))
        let incoming = sanitizedTags.map {
            TagBackup(songbook: $0.songbook, name: $0.name, songNumbers: $0.songNumbers.filter(validNumbers.contains))
        }

        let existing = try context.fetch(FetchDescriptor<UserTag>())
        switch mode {
        case .replace:
            for tag in existing { context.delete(tag) }
            for tag in incoming { context.insert(UserTag(name: tag.name, songNumbers: tag.songNumbers)) }
        case .merge:
            let byName = Dictionary(existing.map { ($0.name, $0) }, uniquingKeysWith: { a, _ in a })
            for tag in incoming {
                if let current = byName[tag.name] {
                    current.songNumbers = Array(Set(current.songNumbers).union(tag.songNumbers)).sorted()
                } else {
                    context.insert(UserTag(name: tag.name, songNumbers: tag.songNumbers))
                }
            }
        }
        return incoming.count
    }
}
