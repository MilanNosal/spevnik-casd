import SwiftUI

struct SongsView: View {
    let songs: [Song]

    /// Number of the currently visible song. The caller sets it before
    /// navigating here; swiping updates it back through the binding.
    @Binding var currentNumber: Int?

    var body: some View {
        ScrollView(.horizontal) {
            LazyHStack(spacing: 0) {
                ForEach(songs, id: \.number) { song in
                    SongView(song: song)
                        .containerRelativeFrame(.horizontal)
                }
            }
            .scrollTargetLayout()
        }
        .scrollTargetBehavior(.paging)
        .scrollPosition(id: $currentNumber)
        .scrollIndicators(.hidden)
        .toolbar {
            ToolbarItem(placement: .principal) {
                if let song = songs.first(where: { $0.number == currentNumber }) {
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
