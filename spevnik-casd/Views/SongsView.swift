import SwiftUI

struct SongsView: View {
    let songs: [Song]

    /// The currently visible song. The caller sets it before navigating here;
    /// swiping updates it back through the binding. Identity carries the
    /// songbook too, so a cross-book jump to the same number (every SH↔ZH
    /// link) gets a fresh page instead of inheriting the old song's state.
    @Binding var currentRef: SongRef?

    var body: some View {
        ScrollView(.horizontal) {
            LazyHStack(spacing: 0) {
                ForEach(songs, id: \.ref) { song in
                    SongView(song: song)
                        .containerRelativeFrame(.horizontal)
                }
            }
            .scrollTargetLayout()
        }
        .scrollTargetBehavior(.paging)
        .scrollPosition(id: $currentRef)
        .scrollIndicators(.hidden)
        .toolbar {
            ToolbarItem(placement: .principal) {
                if let song = songs.first(where: { $0.ref == currentRef }) {
                    HStack(alignment: .center, spacing: 12) {
                        Text("\(song.formattedNumber())").bold().monospaced().opacity(0.8)
                        Text(song.title)
                            .fontWeight(.semibold)
                            .lineLimit(1)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
            }
        }
        .navigationBarTitleDisplayMode(.inline)
    }
}

extension Song {
    func formattedNumber() -> String {
        String(format: "%3d", number)
    }
}
