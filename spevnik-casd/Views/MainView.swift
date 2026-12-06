import SwiftUI
import SwiftData

struct MainView: View {

    @Environment(\.colorScheme) private var colorScheme
    
    @Query(FetchDescriptor<Song>(predicate: nil,
                                 sortBy: [SortDescriptor<Song>(\.number)]),
           animation: .spring(duration: 0.25))
    private var songs: [Song]

    @Query(sort: \UserTag.name)
    private var userTags: [UserTag]

    @Query(sort: \BuiltInTag.name)
    private var builtInTags: [BuiltInTag]

    /// Live selection of this window's songbook. Scene-local, so two iPad
    /// windows can show different books side by side; empty until the scene
    /// picks a book, falling back to the last book used anywhere.
    @SceneStorage("selectedSongbook") private var sceneSongbookRaw: String = ""

    /// Last book selected in any window — the default for new scenes (and the
    /// "remember my book" behavior across launches).
    @AppStorage("org.valesoft.casd.selectedSongbook") private var lastUsedSongbookRaw: String = Songbook.sh.rawValue

    @State private var isShowingSongDetail = false
    @State private var isShowingSettings = false
    @State private var isShowingFilter = false
    @State private var searchText = ""
    @State private var selectedTags: Set<TagID> = []
    @State private var currentSongRef: SongRef?

    private var selectedSongbook: Songbook {
        let raw = sceneSongbookRaw.isEmpty ? lastUsedSongbookRaw : sceneSongbookRaw
        return Songbook(rawValue: raw) ?? .sh
    }

    private var songbookSelection: Binding<String> {
        Binding(
            get: { selectedSongbook.rawValue },
            set: { select(bookRaw: $0) }
        )
    }

    private func select(bookRaw: String) {
        guard bookRaw != selectedSongbook.rawValue else { return }
        sceneSongbookRaw = bookRaw
        lastUsedSongbookRaw = bookRaw
        searchText = ""
    }

    /// Built-in tag names from the current book's precomputed catalog.
    /// Filtered by the normalized raw value, so a corrupt stored selection
    /// falls back to SH consistently with the displayed title.
    private var builtInTagNames: [String] {
        let book = selectedSongbook.rawValue
        return builtInTags.filter { $0.songbook == book }.map(\.name)
    }

    private var userTagNames: [String] {
        userTags.map(\.name)
    }

    /// Selected tags that still correspond to an available tag. Guards against a
    /// stale selection (e.g. a built-in tag removed by a re-seed) silently
    /// filtering the list down to nothing.
    private var activeTags: Set<TagID> {
        let available: Set<TagID> =
            Set(builtInTagNames.map { TagID(kind: .builtIn, name: $0) })
            .union(userTagNames.map { TagID(kind: .user, name: $0) })
        return selectedTags.intersection(available)
    }

    private var filteredSongs: [Song] {
        let book = selectedSongbook.rawValue
        var result = songs.filter { $0.songbook == book }

        let query = searchText
            .folding(options: .diacriticInsensitive, locale: Locale.current)
            .uppercased()
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if !query.isEmpty {
            result = result.filter { $0.searchableCacheString.contains(query) }
        }

        let tags = activeTags
        if !tags.isEmpty {
            // Resolve the required tags once, up front, so the per-song filter is
            // pure set/array membership: built-in names to match, and user-tag
            // song-number sets for O(1) membership instead of scanning arrays.
            let requiredBuiltIn = tags.filter { $0.kind == .builtIn }.map(\.name)
            let requiredUserSets: [Set<Int>] = tags
                .filter { $0.kind == .user }
                .map { tag in
                    userTags.first { $0.name == tag.name }
                        .map { userTag in
                            Set(userTag.songRefs.filter { $0.songbook == book }.map(\.number))
                        } ?? []
                }

            result = result.filter { song in
                requiredBuiltIn.allSatisfy(song.matchesBuiltIn)
                    && requiredUserSets.allSatisfy { $0.contains(song.number) }
            }
        }

        return result
    }

    var body: some View {
        // Evaluate the filter once per render so every consumer below (the empty
        // check, the list, and the pager) works off one consistent snapshot.
        let filtered = filteredSongs
        VStack {
            if songs.isEmpty {
                ProgressView()
                    .scaleEffect(1.3)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
            } else if filtered.isEmpty {
                if activeTags.isEmpty {
                    ContentUnavailableView.search(text: searchText)
                } else {
                    // A tag filter can legitimately match nothing in the
                    // current book (tags span songbooks) — explain it and
                    // offer a way out instead of a search-style empty state.
                    ContentUnavailableView {
                        Label("Žiadne piesne", systemImage: "line.3.horizontal.decrease.circle")
                    } description: {
                        Text("Zvoleným témam nezodpovedá v tomto spevníku žiadna pieseň.")
                    } actions: {
                        Button("Zrušiť filter") { selectedTags = [] }
                            .buttonStyle(.borderedProminent)
                    }
                }
            } else {
                ScrollView {
                    LazyVStack {
                        ForEach(filtered) { song in
                            row(song: song)
                        }
                    }
                    .padding(EdgeInsets(top: 12, leading: 0, bottom: 12, trailing: 0))
                }
            }
        }
        .searchable(text: $searchText, placement: .navigationBarDrawer(displayMode: .automatic), prompt: "Hľadať")
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                Button {
                    isShowingSettings = true
                } label: {
                    Image(systemName: "gearshape.fill")
                        .renderingMode(.template)
                        .resizable()
                        .frame(width: 24, height: 24)
                }
                .frame(width: 44, height: 44)
                .tint(colorScheme == .dark ? Color.white : Color.black)
            }
            
            ToolbarItem(placement: .principal) {
                Menu {
                    Picker("Spevník", selection: songbookSelection) {
                        ForEach(Songbook.allCases) { book in
                            Text(book.title).tag(book.rawValue)
                        }
                    }
                } label: {
                    HStack(spacing: 4) {
                        Text(selectedSongbook.title)
                            .bold()
                            .lineLimit(1)
                        Image(systemName: "chevron.down")
                            .font(.caption2.bold())
                    }
                }
                .tint(colorScheme == .dark ? Color.white : Color.black)
            }

            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    isShowingFilter = true
                } label: {
                    Image(systemName: activeTags.isEmpty
                          ? "line.3.horizontal.decrease.circle"
                          : "line.3.horizontal.decrease.circle.fill")
                        .renderingMode(.template)
                        .resizable()
                        .frame(width: 24, height: 24)
                }
                .frame(width: 44, height: 44)
                .tint(activeTags.isEmpty
                      ? (colorScheme == .dark ? Color.white : Color.black)
                      : Color.green)
            }
        }
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            // Snapshot the scene's book once. Without this the empty-scene
            // fallback to `lastUsedSongbookRaw` stays live, and a window whose
            // picker was never touched would keep following book switches made
            // in other windows.
            if sceneSongbookRaw.isEmpty {
                sceneSongbookRaw = lastUsedSongbookRaw
            }
        }
        .sheet(isPresented: $isShowingFilter) {
            TagFilterView(builtInTags: builtInTagNames,
                          userTags: userTagNames,
                          selectedTags: $selectedTags)
        }
        .background {
            navigationLinks(filtered)
        }
    }

    @ViewBuilder
    private func navigationLinks(_ filtered: [Song]) -> some View {
        Spacer()
            .navigationDestination(isPresented: $isShowingSettings, destination: {
                SettingsView()
            })
            .navigationDestination(isPresented: $isShowingSongDetail, destination: {
                SongsView(songs: filtered, currentRef: $currentSongRef)
                    .environment(\.openSongRef, openSong)
            })
    }

    /// Jumps to a (possibly cross-songbook) song — used by reference links in
    /// the song detail.
    private func openSong(_ ref: SongRef) {
        select(bookRaw: ref.songbook)
        // Reference jumps always land unfiltered: the search can't match the
        // target, and a user-tag filter spans songbooks, so either could hide
        // the destination song.
        searchText = ""
        selectedTags = []
        // Assign the scroll target in a follow-up transaction: swapping the
        // lazy pager's whole content and setting scrollPosition in one update
        // can reset the position before the target page is laid out.
        Task { @MainActor in
            currentSongRef = ref
        }
    }

    @ViewBuilder
    private func row(song: Song) -> some View {
        Button {
            currentSongRef = song.ref
            isShowingSongDetail = true
        } label: {
            HStack(alignment: .center, spacing: 12) {
                Text("\(song.formattedNumber())").bold().monospaced().opacity(0.8)
                    .layoutPriority(1)
                
                Text(song.title)
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(EdgeInsets(top: 4, leading: 12, bottom: 4, trailing: 8))
        }
        .tint(colorScheme == .dark ? Color.white : Color.black)
    }
}
