import Alamofire
import SwiftUI

/// iPhone grid of one collection, "watching" filter, paged (PageCursor).
/// improvement: skeleton cards while it loads, then the films, an empty state or the failure with Retry (1.6.0 showed a
/// blank page until the answer and kept it on a failure).
struct CollectionsMovieListViewComponent: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    var id: String
    var name: String
    /// improvement: owned here. The list built it in its body, so a redraw (its next page arriving) handed this page a
    /// new, empty parser, and the films vanished behind «Похоже, тут ничего нет».
    @StateObject private var collectionsParser = CollectionsParser()
    @State private var phase: CollectionLoadPhase = .loading
    @State private var cursor = PageCursor()

    var body: some View {
        NavigationStack {
            ScrollView(showsIndicators: false) {
                if collectionsParser.moviesInCollections.isEmpty && phase == .loading {
                    SlowLoadNotice()
                }
                LazyVGrid(columns: [GridItem(.adaptive(minimum: TitleCardComponent.columnMinimum(typeSize, phone: 110)), spacing: 10)]) {
                    ForEach(Array(collectionsParser.moviesInCollections.enumerated()), id: \.element.id) { index, movie in
                        CardLink(id: movie.id) {
                            DetailsView(id: movie.id, preview: movie)
                        } label: {
                            TitleCardComponent(model: movie)
                                .onAppear {
                                    if movie == collectionsParser.moviesInCollections.last { loadNext() }
                                }
                        }
                        .cascade(index)
                    }
                    if collectionsParser.moviesInCollections.isEmpty && phase == .loading {
                        ForEach(0..<12, id: \.self) { _ in
                            TitleCardComponent(model: .placeholder)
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
            .navigationTitle(name)
        }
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

/// Where a collection's grid is; only an empty grid shows the failure, a reload keeps the films on screen.
enum CollectionLoadPhase: Equatable {
    case loading, loaded
    case failed(PageLoadFailure)
}

/// improvement: one page of a collection's films into `parser`, as `PageCursor.finish` takes it; 1.6.0 loaded
/// page 1 only. `failure` is nil when the page loaded.
@MainActor
func loadCollectionPage(_ page: Int, collectionId: String, into parser: CollectionsParser) async
    -> (items: Int, isEnd: Bool, failure: PageLoadFailure?) {
    do {
        _ = try await parser.getWatchingNowMoviesInCollection(collectionId: collectionId, page: page)
        return (parser.lastMoviesPageCount, false, nil)
    } catch {
        // The site's 404 past the last page ends the list (CollectionsListViewComponent.load).
        return (0, page > 1 && (error as? AFError)?.responseCode == 404, PageLoadFailure(error: error, statusCode: nil))
    }
}

/// The overlay of an empty collection grid: the failure with Retry, or «Похоже, тут ничего нет».
struct CollectionLoadState: View {
    var phase: CollectionLoadPhase
    var retry: () -> Void

    var body: some View {
        switch phase {
        case .loading:
            EmptyView()
        case .failed(let failure):
            PageLoadFailedView(failure: failure, retry: retry)
        case .loaded:
            ContentUnavailableView("key_nothing+here", systemImage: "film")
        }
    }
}
