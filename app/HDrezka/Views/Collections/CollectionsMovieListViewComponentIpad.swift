import SwiftUI

/// iPad grid of one collection, "watching" filter, paged (PageCursor, no own NavigationStack).
/// improvement: skeleton cards, an empty state and the failure with Retry, as on the phone.
struct CollectionsMovieListViewComponentIpad: View {
    var columns: [GridItem] = [GridItem(.adaptive(minimum: 160), spacing: 16)]
    /// improvement: owned here, as on the phone; the list's redraw handed it a new, empty parser.
    @StateObject private var collectionsParser = CollectionsParser()
    var name: String
    var id: String
    @State private var phase: CollectionLoadPhase = .loading
    @State private var cursor = PageCursor()

    var body: some View {
        ScrollView(showsIndicators: false) {
            if collectionsParser.moviesInCollections.isEmpty && phase == .loading {
                SlowLoadNotice()
            }
            LazyVGrid(columns: columns) {
                ForEach(Array(collectionsParser.moviesInCollections.enumerated()), id: \.element.id) { index, movie in
                    CardLink(id: movie.id) {
                        DetailsView(id: movie.id, preview: movie)
                    } label: {
                        TitleCardComponentIpad(model: movie)
                            .onAppear {
                                if movie == collectionsParser.moviesInCollections.last { loadNext() }
                            }
                    }
                    .filmLinkMenu(movie.id)
                    .cascade(index)
                }
                if collectionsParser.moviesInCollections.isEmpty && phase == .loading {
                    ForEach(0..<12, id: \.self) { _ in
                        TitleCardComponentIpad(model: .placeholder)
                            .redacted(reason: .placeholder)
                            .accessibilityHidden(true)
                    }
                }
            }
            .animation(DesignTokens.Motion.smooth, value: collectionsParser.moviesInCollections.isEmpty)
            // improvement: a later page that failed says so; Retry asks for it again.
            if cursor.failed && !collectionsParser.moviesInCollections.isEmpty {
                Button("key_retry") { loadNext(retrying: true) }
                    .secondaryButtonStyle()
                    .tint(.primary)
                    .padding(.vertical)
            }
        }
        .navigationTitle(name)
        // Margins inside the scroll view: padded outside it, its scroll edge under the bar stopped 16 pt short of the
        // screen's sides, a seam over the Mica.
        .contentMargins(.horizontal, DesignTokens.space16, for: .scrollContent)
        .micaBackground()
        .overlay {
            if collectionsParser.moviesInCollections.isEmpty {
                CollectionLoadState(phase: phase) { loadNext(retrying: true) }
            }
        }
        .onLoad { loadNext(retrying: true) }
    }

    private func loadNext(retrying: Bool = false) {
        if let page = retrying ? cursor.retry() : cursor.next() { Task { await load(page: page) } }
    }

    private func load(page: Int) async {
        if collectionsParser.moviesInCollections.isEmpty { phase = .loading }
        let result = await loadCollectionPage(page, collectionId: id, into: collectionsParser)
        cursor.finish(page: page, items: result.items, isEnd: result.isEnd)
        // Only an empty grid shows the failure; a later page that failed gets the Retry row.
        phase = result.failure.map { collectionsParser.moviesInCollections.isEmpty ? .failed($0) : .loaded } ?? .loaded
    }
}
