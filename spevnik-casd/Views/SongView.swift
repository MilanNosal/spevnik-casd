import SwiftUI
import SwiftData

struct SongView: View {

    @AppStorage("org.valesoft.casd.breakingLines") private var showLineBreaks = true

    @Query(sort: \UserTag.name) private var allUserTags: [UserTag]

    var song: Song

    @State private var isShowingTagEditor = false

    private var sortedVerses: [SongVerse] {
        song.verses.sorted(by: { $0.orderIndex < $1.orderIndex })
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
                            .padding(.trailing, 16)
                    }
                }

                tagsSection
                    .padding(.top, 20)
                    .padding(.horizontal, 12)

                Spacer()
            }
            .padding(EdgeInsets(top: 12, leading: 4, bottom: 12, trailing: 4))
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .contentShape(Rectangle())
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .contentShape(Rectangle())
        .sheet(isPresented: $isShowingTagEditor) {
            SongTagEditorView(song: song)
        }
    }

    // MARK: - Tags

    /// Names of the user's own tags this song belongs to.
    private var assignedUserTagNames: [String] {
        allUserTags.filter { $0.contains(song.ref) }.map(\.name)
    }

    /// The song's tags as chips flowing under the text — built-in themes first
    /// (muted), then the user's own, ending with a pill that opens the editor.
    private var tagsSection: some View {
        HFlow(horizontalSpacing: 8, verticalSpacing: 8) {
            ForEach(song.builtInTags.sorted(), id: \.self) { name in
                tagChip(name, isBuiltIn: true)
            }
            ForEach(assignedUserTagNames, id: \.self) { name in
                tagChip(name, isBuiltIn: false)
            }
            Button {
                isShowingTagEditor = true
            } label: {
                Image(systemName: "plus")
                    .font(.footnote.bold())
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(.quaternary, in: Capsule())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Upraviť témy")
        }
    }

    private func tagChip(_ name: String, isBuiltIn: Bool) -> some View {
        HStack(spacing: 4) {
            Image(systemName: isBuiltIn ? "tag.fill" : "tag")
                .font(.caption2)
            Text(name)
        }
        .font(.footnote)
        .foregroundStyle(isBuiltIn ? AnyShapeStyle(.secondary) : AnyShapeStyle(.primary))
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .background(.quaternary, in: Capsule())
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
