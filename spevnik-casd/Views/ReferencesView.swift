import SwiftUI

/// Action for jumping to a (possibly cross-songbook) song. Installed by
/// `MainView` on the song pager, consumed by reference links in the detail.
private struct OpenSongRefKey: EnvironmentKey {
    static let defaultValue: (SongRef) -> Void = { _ in }
}

extension EnvironmentValues {
    var openSongRef: (SongRef) -> Void {
        get { self[OpenSongRefKey.self] }
        set { self[OpenSongRefKey.self] = newValue }
    }
}

/// Sheet listing a song's cross-references (language versions, old/new
/// songbook numbers, melody relations). Tapping one navigates to the target.
struct ReferencesView: View {

    let title: String
    let references: [ReferencesStore.DisplayReference]

    @Environment(\.openSongRef) private var openSongRef
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List(references) { reference in
                row(reference)
            }
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Hotovo") { dismiss() }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    @ViewBuilder
    private func row(_ reference: ReferencesStore.DisplayReference) -> some View {
        Button {
            dismiss()
            openSongRef(reference.target)
        } label: {
            HStack(spacing: 12) {
                Image(systemName: icon(for: reference.kind))
                    .foregroundStyle(.secondary)
                    .frame(width: 24)
                VStack(alignment: .leading, spacing: 2) {
                    Text(reference.label)
                        .foregroundStyle(.primary)
                    Text(targetDescription(reference.target))
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.caption)
                    .foregroundStyle(.tertiary)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func icon(for kind: ReferencesStore.DisplayReference.Kind) -> String {
        switch kind {
        case .languageVersion: return "character.bubble"
        case .otherSongbook: return "book.closed"
        case .melody: return "music.note"
        }
    }

    private func targetDescription(_ target: SongRef) -> String {
        let bookTitle = Songbook(rawValue: target.songbook)?.title ?? target.songbook
        return "\(bookTitle) \(target.number)"
    }
}
