import Foundation

/// The hymnals the app ships with. Raw values match the `songbook` identifiers
/// used in the bundled data (`references.json`, profile backups).
enum Songbook: String, CaseIterable, Identifiable, Codable {
    case sh = "SH"
    case zh = "ZH"
    case ps = "PS"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .sh: return "Spievajme Hospodinovi"
        case .zh: return "Zpívejme Hospodinu"
        case .ps: return "Písně Sionské"
        }
    }

    /// Bundled JSON resource (without extension) holding this book's songs.
    var resourceName: String {
        switch self {
        case .sh: return "spevnik-sh"
        case .zh: return "spevnik-zh"
        case .ps: return "spevnik-ps"
        }
    }
}

/// Stable cross-songbook identity of a song: which book and which number.
struct SongRef: Codable, Hashable {
    var songbook: String
    var number: Int

    init(songbook: String, number: Int) {
        self.songbook = songbook
        self.number = number
    }

    init(_ book: Songbook, _ number: Int) {
        self.init(songbook: book.rawValue, number: number)
    }
}
