import Foundation

/// Version of the bundled songbook data (the `spevnik-*.json` resources as a
/// whole). Bump by hand whenever any bundled data changes — the app re-seeds
/// the store when this differs from the last seeded version. The stored
/// default is 0, so fresh installs and installs predating data versioning
/// seed once. Version 2 introduced the ZH and PS songbooks.
let songBookDataVersion = 2

enum SongParsingError: Error {
    case missingResource(Songbook)
}

/// Throws instead of returning nil so a broken bundled archive surfaces the
/// underlying `DecodingError` — it names the offending record and key, which
/// matters now that three hand-edited JSON files ship with the app.
func parseSongs(for book: Songbook) throws -> [SongStub] {
    guard let url = Bundle.main.url(forResource: book.resourceName, withExtension: "json") else {
        throw SongParsingError.missingResource(book)
    }
    let data = try Data(contentsOf: url)
    return try JSONDecoder().decode([SongStub].self, from: data)
}

struct SongStub: Codable {
    var number: Int
    var title: String
    var verses: [VerseStub]
    var sheets: [String]
    var tags: [String]

    init(number: Int, title: String, verses: [VerseStub], sheets: [String] = [], tags: [String] = []) {
        self.number = number
        self.title = title
        self.verses = verses
        self.sheets = sheets
        self.tags = tags
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.number = try container.decode(Int.self, forKey: .number)
        self.title = try container.decode(String.self, forKey: .title)
        self.verses = try container.decode([VerseStub].self, forKey: .verses)
        // `sheets` and `tags` were added later; tolerate archives that predate them.
        self.sheets = try container.decodeIfPresent([String].self, forKey: .sheets) ?? []
        self.tags = try container.decodeIfPresent([String].self, forKey: .tags) ?? []
    }

    func songTextDiacriticsInsensitive() -> String {
        let songText = verses.map({ $0.lines.joined(separator: " ") }).joined(separator: "\n")
        let fullSong = "\(number) \(title)\n\(songText)"
        return fullSong.folding(options: .diacriticInsensitive, locale: Locale.current).uppercased()
    }
}

struct VerseStub: Codable {
    var number: String
    var lines: [String]
    
    init(number: String, lines: [String]) {
        self.number = number
        self.lines = lines
    }
}
