import SwiftUI
import SwiftData

struct SongView: View {

    @AppStorage("org.valesoft.casd.breakingLines") private var showLineBreaks = true

    @Environment(SheetStore.self) private var sheetStore
    @Environment(ReferencesStore.self) private var referencesStore
    @Environment(\.modelContext) private var modelContext

    var song: Song

    @State private var isShowingSheets = false
    @State private var isShowingTagEditor = false
    @State private var isShowingReferences = false

    /// Cached per page: computing this in `body` would rerun a SwiftData
    /// fetch per reference on every evaluation while swiping.
    @State private var references: [ReferencesStore.DisplayReference] = []

    private var sortedVerses: [SongVerse] {
        song.verses.sorted(by: { $0.orderIndex < $1.orderIndex })
    }

    private var hasSheets: Bool {
        song.sheets.contains { sheetStore.imageURL(for: $0) != nil }
    }

    /// Keeps only references whose target actually exists in the store, so
    /// data drift (e.g. a song added to one book only) can't produce a dead
    /// link — the implicit SH↔ZH pairing is an unchecked data invariant.
    private func refreshReferences() {
        references = referencesStore.references(for: song.ref).filter { targetExists($0.target) }
    }

    private func targetExists(_ ref: SongRef) -> Bool {
        let book = ref.songbook
        let number = ref.number
        let descriptor = FetchDescriptor<Song>(
            predicate: #Predicate<Song> { $0.songbook == book && $0.number == number }
        )
        return ((try? modelContext.fetchCount(descriptor)) ?? 0) > 0
    }

    var body: some View {
        ScrollView(.vertical, showsIndicators: false) {
            VStack(alignment: .leading, spacing: 12) {
                if sortedVerses.isEmpty {
                    // A handful of Písně Sionské entries exist in the hymnal's
                    // index but have no digitized text.
                    ContentUnavailableView("Text piesne nie je k dispozícii",
                                           systemImage: "doc.plaintext")
                        .padding(.top, 60)
                } else {
                    ForEach(sortedVerses, id: \.orderIndex) { verse in
                        verseView(verse)
                    }
                }

                Spacer()
            }
            .padding(EdgeInsets(top: 12, leading: 4, bottom: 12, trailing: 4))
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .contentShape(Rectangle())
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .contentShape(Rectangle())
        .overlay(alignment: .bottomTrailing) {
            VStack(spacing: 12) {
                tagButton
                if hasSheets {
                    sheetButton
                }
                if !references.isEmpty {
                    referencesButton
                }
            }
            .padding(EdgeInsets(top: 0, leading: 0, bottom: 20, trailing: 16))
        }
        .fullScreenCover(isPresented: $isShowingSheets) {
            SheetMusicView(title: song.title, sheetNames: song.sheets)
        }
        .sheet(isPresented: $isShowingTagEditor) {
            SongTagEditorView(song: song)
        }
        .sheet(isPresented: $isShowingReferences) {
            ReferencesView(title: song.title, references: references)
        }
        .task(id: song.ref) {
            refreshReferences()
        }
        .onChange(of: referencesStore.isLoaded) {
            // The index loads in the background at launch; pages shown before
            // it finished need a recompute.
            refreshReferences()
        }
        .onChange(of: referencesStore.storeGeneration) {
            // Seeding finished after this page validated its targets — links
            // to the freshly seeded books were filtered out and need a retry.
            refreshReferences()
        }
    }

    private var tagButton: some View {
        Button {
            isShowingTagEditor = true
        } label: {
            Image(systemName: "tag")
                .font(.title2)
                .padding(14)
                .background(.thinMaterial, in: Circle())
        }
        .accessibilityLabel("Upraviť témy")
    }

    private var sheetButton: some View {
        Button {
            isShowingSheets = true
        } label: {
            Image(systemName: "music.note.list")
                .font(.title2)
                .padding(14)
                .background(.thinMaterial, in: Circle())
        }
        .accessibilityLabel("Zobraziť noty")
    }

    private var referencesButton: some View {
        Button {
            isShowingReferences = true
        } label: {
            Image(systemName: "link")
                .font(.title2)
                .padding(14)
                .background(.thinMaterial, in: Circle())
        }
        .accessibilityLabel("Súvisiace piesne")
    }
    
    @ViewBuilder
    private func verseView(_ verse: SongVerse) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Text(verse.formattedNumber())
                .bold()
                .monospaced()
                .opacity(0.8)
            
            Text(verse.lines.joined(separator: showLineBreaks ? "\n" : " / "))
                .fixedSize(horizontal: false, vertical: true)
                .lineLimit(nil)
        }
    }
}

extension SongVerse {
    func formattedNumber() -> String {
        String(repeating: " ", count: max(0, 3 - number.count)) + number // padded
    }
}
