import Foundation
import Observation

/// Cross-songbook references from the bundled `references.json`, indexed for
/// display in the song detail. The file stores each logical link once; this
/// store derives the opposite directions and the implicit SH↔ZH pairing
/// (the Slovak and Czech hymnal always share song numbers).
@Observable
@MainActor
final class ReferencesStore {

    /// A reference as shown in the UI: a label and the target song.
    struct DisplayReference: Identifiable {
        enum Kind {
            /// The same hymn in the other-language hymnal (SH↔ZH, or a PS
            /// language twin).
            case languageVersion
            /// The same hymn under its number in the old (PS) / new (SH/ZH)
            /// hymnal.
            case otherSongbook
            /// Melody relation within PS.
            case melody
        }

        var kind: Kind
        var label: String
        var target: SongRef

        var id: String { "\(label)-\(target.songbook)-\(target.number)" }
    }

    private var index: [SongRef: [DisplayReference]] = [:]

    /// Flips once the background index build finishes, so views that cached
    /// their references before that can recompute.
    private(set) var isLoaded = false

    /// Bumped when the song store's content changes (e.g. seeding finished).
    /// Views that validated reference targets against the store observe this
    /// to recompute — a page opened mid-seed would otherwise keep links to
    /// not-yet-seeded books filtered out forever.
    private(set) var storeGeneration = 0

    func noteStoreChanged() {
        storeGeneration += 1
    }

    init() {
        // Build the index eagerly off the main actor: the getter is called
        // from view bodies, where mutating observed state is undefined
        // behavior, and the first-use JSON parse would hitch the main thread.
        Task { [weak self] in
            let built = await Task.detached(priority: .utility) { Self.buildIndex() }.value
            self?.index = built
            self?.isLoaded = true
        }
    }

    func references(for ref: SongRef) -> [DisplayReference] {
        var result = index[ref] ?? []
        // Implicit SH↔ZH pairing: same number in the other hymnal.
        if ref.songbook == Songbook.sh.rawValue {
            result.insert(DisplayReference(kind: .languageVersion,
                                           label: "Česká verzia",
                                           target: SongRef(.zh, ref.number)), at: 0)
        } else if ref.songbook == Songbook.zh.rawValue {
            result.insert(DisplayReference(kind: .languageVersion,
                                           label: "Slovenská verzia",
                                           target: SongRef(.sh, ref.number)), at: 0)
        }
        return result
    }

    // MARK: - Loading

    /// Highest references.json format version this build understands.
    private nonisolated static let supportedFileVersion = 1

    private struct ReferencesFile: Codable {
        var version: Int
        var references: [Record]

        struct Record: Codable {
            var type: String
            var fromBook: String
            var fromNumber: Int
            var toBook: String
            var toNumber: Int
        }
    }

    private nonisolated static func buildIndex() -> [SongRef: [DisplayReference]] {
        guard let url = Bundle.main.url(forResource: "references", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let file = try? JSONDecoder().decode(ReferencesFile.self, from: data),
              file.version <= supportedFileVersion else {
            return [:]
        }

        var index: [SongRef: [DisplayReference]] = [:]
        func add(_ ref: SongRef, _ display: DisplayReference) {
            index[ref, default: []].append(display)
        }

        for record in file.references {
            let from = SongRef(songbook: record.fromBook, number: record.fromNumber)
            let to = SongRef(songbook: record.toBook, number: record.toNumber)
            switch record.type {
            case "newSongbook":
                // from = PS song, to = the same hymn's number in SH (≡ ZH).
                // The ZH twin below is fabricated from the SH number, so a
                // record pointing anywhere else would index wrong links.
                guard to.songbook == Songbook.sh.rawValue else { continue }
                add(from, DisplayReference(kind: .otherSongbook, label: "Nový spevník (SK)", target: to))
                add(from, DisplayReference(kind: .otherSongbook, label: "Nový spevník (CZ)",
                                           target: SongRef(.zh, to.number)))
                let display = DisplayReference(kind: .otherSongbook, label: "Starý spevník", target: from)
                add(to, display)
                add(SongRef(.zh, to.number), display)
            case "melody":
                // Directed: `from` is sung to the melody of `to`.
                add(from, DisplayReference(kind: .melody, label: "Spieva sa na melódiu", target: to))
                add(to, DisplayReference(kind: .melody, label: "Rovnakú melódiu má", target: from))
            case "slovakVersion":
                // from = Czech version, to = its Slovak twin (both PS).
                add(from, DisplayReference(kind: .languageVersion, label: "Slovenská verzia", target: to))
                add(to, DisplayReference(kind: .languageVersion, label: "Česká verzia", target: from))
            default:
                continue // unknown type from a newer data file — ignore
            }
        }
        return index
    }
}
