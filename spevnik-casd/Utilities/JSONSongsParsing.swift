import Foundation

/// Version of the bundled songbook data (`spevnik-sh.json`). Bump by hand
/// whenever the bundled data changes — the app re-seeds the store when this
/// differs from the last seeded version. Starts at 1; the stored default is 0,
/// so fresh installs and installs predating data versioning seed once.
let songBookDataVersion = 1

func parseSongsFromArchive() -> [SongStub]? {
    guard let url = Bundle.main.url(forResource: "spevnik-sh", withExtension: "json"),
          let data = try? Data(contentsOf: url),
          let songs = try? JSONDecoder().decode([SongStub].self, from: data) else {
        return nil
    }
    return songs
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
