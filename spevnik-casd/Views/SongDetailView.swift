import SwiftUI
import SwiftData

/// Detail of a single song: the lyrics with tag chips, the toolbar title and
/// the overflow menu (sheets, cross-references). Reference links swap the
/// displayed song in place via the `openSongRef` environment action.
struct SongDetailView: View {

    let song: Song

    @Environment(SheetStore.self) private var sheetStore
    @Environment(ReferencesStore.self) private var referencesStore
    @Environment(\.modelContext) private var modelContext

    @State private var isShowingSheets = false
    @State private var isShowingReferences = false

    private var hasSheets: Bool {
        song.sheets.contains { sheetStore.imageURL(for: $0) != nil }
    }

    /// The song's cross-references, restricted to targets that actually exist
    /// in the store (data drift can't produce a dead link). Reading the
    /// store's observable properties here also refreshes the menu when the
    /// index loads or seeding finishes.
    private var references: [ReferencesStore.DisplayReference] {
        _ = referencesStore.storeGeneration
        return referencesStore.references(for: song.ref).filter { targetExists($0.target) }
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
        SongView(song: song)
            .toolbar {
                ToolbarItem(placement: .principal) {
                    HStack(alignment: .center, spacing: 12) {
                        Text("\(song.formattedNumber())").bold().monospaced().opacity(0.8)
                        Text(song.title)
                            .fontWeight(.semibold)
                            .lineLimit(1)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }

                ToolbarItem(placement: .topBarTrailing) {
                    let references = references
                    if hasSheets || !references.isEmpty {
                        Menu {
                            if hasSheets {
                                Button {
                                    isShowingSheets = true
                                } label: {
                                    Label("Zobraziť noty", systemImage: "music.note.list")
                                }
                            }
                            if !references.isEmpty {
                                Button {
                                    isShowingReferences = true
                                } label: {
                                    Label("Súvisiace piesne", systemImage: "link")
                                }
                            }
                        } label: {
                            Image(systemName: "ellipsis.circle")
                        }
                    }
                }
            }
            .navigationBarTitleDisplayMode(.inline)
            .fullScreenCover(isPresented: $isShowingSheets) {
                SheetMusicView(title: song.title, sheetNames: song.sheets)
            }
            .sheet(isPresented: $isShowingReferences) {
                ReferencesView(title: song.title, references: references)
            }
    }
}

extension Song {
    func formattedNumber() -> String {
        String(format: "%3d", number)
    }
}
