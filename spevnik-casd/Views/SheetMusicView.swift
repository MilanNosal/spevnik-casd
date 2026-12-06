import SwiftUI

struct SheetMusicView: View {

    let title: String
    let sheetNames: [String]

    @Environment(SheetStore.self) private var sheetStore
    @Environment(\.dismiss) private var dismiss

    private var availableURLs: [URL] {
        sheetNames.compactMap { sheetStore.imageURL(for: $0) }
    }

    @State private var currentPage: Int?

    var body: some View {
        NavigationStack {
            Group {
                let urls = availableURLs
                if urls.isEmpty {
                    ContentUnavailableView("Noty nie sú k dispozícii",
                                           systemImage: "music.note.list")
                } else {
                    // Paged ScrollView instead of TabView(.page): the TabView's
                    // transition is easily interrupted mid-swipe (e.g. by the
                    // async image loads changing state), stalling between pages.
                    ScrollView(.horizontal) {
                        HStack(spacing: 0) {
                            ForEach(Array(urls.enumerated()), id: \.offset) { index, url in
                                // Full-size pages: with only the width fixed, the
                                // page is as tall as the fitted image and the
                                // scroll view clips a zoomed image at the content
                                // ratio instead of the screen edges. Each page is
                                // clipped to its own bounds — the scroll view only
                                // clips the whole strip, so a zoomed image would
                                // otherwise overlap the neighboring page.
                                ZoomableImage(url: url, isCurrent: index == (currentPage ?? 0))
                                    .containerRelativeFrame([.horizontal, .vertical])
                                    .clipped()
                                    .id(index)
                            }
                        }
                        .scrollTargetLayout()
                    }
                    .scrollTargetBehavior(.paging)
                    .scrollPosition(id: $currentPage)
                    .scrollIndicators(.hidden)
                    .overlay(alignment: .bottom) {
                        if urls.count > 1 {
                            pageDots(count: urls.count)
                        }
                    }
                    .background(Color.black.opacity(0.02))
                }
            }
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Hotovo") { dismiss() }
                }
            }
        }
    }

    private func pageDots(count: Int) -> some View {
        HStack(spacing: 8) {
            ForEach(0..<count, id: \.self) { index in
                Circle()
                    .fill(index == (currentPage ?? 0) ? Color.primary : Color.secondary.opacity(0.35))
                    .frame(width: 7, height: 7)
            }
        }
        .padding(.vertical, 6)
        .padding(.horizontal, 10)
        .background(.thinMaterial, in: Capsule())
        .padding(.bottom, 8)
    }
}

/// A single sheet image that can be pinch-zoomed and panned.
private struct ZoomableImage: View {

    let url: URL

    /// Whether this page is the one the pager rests on. When it stops being
    /// current, the zoom resets — a lingering transform would keep overflowing
    /// (and hit-testing) into the neighboring page.
    let isCurrent: Bool

    @State private var image: UIImage?
    @State private var didFail = false

    @State private var scale: CGFloat = 1
    @State private var lastScale: CGFloat = 1
    @State private var offset: CGSize = .zero
    @State private var lastOffset: CGSize = .zero

    var body: some View {
        Group {
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFit()
                    .scaleEffect(scale)
                    .offset(offset)
                    // Always-on pinch to zoom in from the unzoomed state. (A
                    // two-finger gesture, so it doesn't compete with paging.)
                    .gesture(magnification)
                    // While zoomed, pan with priority over the pager — but
                    // combined *simultaneously* with magnification: a pinch
                    // almost always also translates, and a bare high-priority
                    // drag would win recognition and turn pinching back out
                    // into panning. Unzoomed, `.subviews` masks this out so an
                    // always-on drag can't stall the page swipe.
                    .highPriorityGesture(
                        pan.simultaneously(with: magnification),
                        including: scale > 1 ? .all : .subviews
                    )
                    .onTapGesture(count: 2) {
                        withAnimation {
                            if scale > 1 { scale = 1; lastScale = 1; resetPan() }
                            else { scale = 2.5; lastScale = 2.5 }
                        }
                    }
            } else if didFail {
                ContentUnavailableView("Obrázok sa nepodarilo načítať",
                                       systemImage: "exclamationmark.triangle")
            } else {
                ProgressView()
            }
        }
        .onChange(of: isCurrent) {
            if !isCurrent && scale > 1 {
                scale = 1
                lastScale = 1
                resetPan()
            }
        }
        // Load and decode off the main actor. `.task(id:)` re-runs when the page's
        // URL changes and cancels the prior load as the pager reuses the view.
        .task(id: url) {
            image = nil
            didFail = false
            let loaded = await Self.loadImage(at: url)
            guard !Task.isCancelled else { return }
            if let loaded { image = loaded } else { didFail = true }
        }
    }

    /// Loads and fully decodes the image off the main thread. `UIImage(contentsOfFile:)`
    /// defers decoding to first draw, so we force it here by re-drawing into a
    /// bitmap. (Using `preparingForDisplay()` instead routes through an ImageIO
    /// path that logs a benign "-17102 decompressing image -- possibly corrupt"
    /// for some of these PNGs; redrawing decodes cleanly without the noise.)
    private static func loadImage(at url: URL) async -> UIImage? {
        await Task.detached(priority: .userInitiated) {
            guard let image = UIImage(contentsOfFile: url.path) else { return nil }
            let format = UIGraphicsImageRendererFormat.preferred()
            format.scale = image.scale
            format.opaque = false
            let renderer = UIGraphicsImageRenderer(size: image.size, format: format)
            return renderer.image { _ in
                image.draw(at: .zero)
            }
        }.value
    }

    private var magnification: some Gesture {
        MagnificationGesture()
            .onChanged { value in
                scale = min(max(lastScale * value, 1), 5)
            }
            .onEnded { _ in
                lastScale = scale
                if scale <= 1 { withAnimation { resetPan() } }
            }
    }

    private var pan: some Gesture {
        DragGesture()
            .onChanged { value in
                offset = CGSize(width: lastOffset.width + value.translation.width,
                                height: lastOffset.height + value.translation.height)
            }
            .onEnded { _ in lastOffset = offset }
    }

    private func resetPan() {
        offset = .zero
        lastOffset = .zero
    }
}
