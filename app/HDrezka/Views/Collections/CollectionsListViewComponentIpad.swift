import Alamofire
import SwiftUI

/// iPad «Каталог» tab: the site's header menu, then its collections, paged (PageCursor); the card of the last loaded
/// collection loads the next page.
struct CollectionsListViewComponentIpad: View {
    // Top-aligned: a one-line name keeps its count right under it, and the covers of a row stay level.
    var columns: [GridItem] = [GridItem(.adaptive(minimum: CollectionsListViewComponentIpad.minimumColumn), spacing: 16,
                                        alignment: .top)]
    #if os(macOS)
    /// improvement: the card's own width (170). A 160 pt column cut its card, and the first one spilled over the window's
    /// edge, where the scroll view clipped it.
    static let minimumColumn: CGFloat = 170
    #else
    static let minimumColumn: CGFloat = 160
    #endif
    @Binding var isPresented: Bool
    @Binding var id: String
    @EnvironmentObject var collectionsParser: CollectionsParser
    @State var loadFailure: PageLoadFailure? = nil
    /// improvement: the next page, one at a time, a failed one again (`PageCursor`); 1.6.0 loaded page 1 only.
    @State private var cursor = PageCursor()
    /// improvement: bumped by pull to refresh; a page requested before it is dropped when it arrives.
    @State var generation = 0

    var body: some View {
        NavigationStack {
            ScrollView(showsIndicators: false) {
                // improvement: the site's menu stays usable when the collections fail; it needs no request.
                CatalogMenu()
                CollectionsHeader()
                Group {
                    // improvement: a failed first page offers Retry instead of endless skeletons.
                    if let loadFailure {
                        PageLoadFailedView(failure: loadFailure) {
                            self.loadFailure = nil
                            loadNext(retrying: true)
                        }
                    } else {
                        LazyVGrid(columns: columns) {
                            ForEach(Array(collectionsParser.collections.enumerated()), id: \.element.id) { index, collection in
                                CardLink(id: collection.id) {
                                    CollectionsMovieListViewComponentIpad(name: collection.name, id: collection.id)
                                } label: {
                                    CollectionsCardViewComponentIpad(collection: collection)
                                        .onAppear {
                                            if collection == collectionsParser.collections.last { loadNext() }
                                        }
                                }
                                .cascade(index)
                            }
                            // improvement: shimmer cards until the first page arrives (1.6.0 showed an empty screen).
                            if collectionsParser.collections.isEmpty {
                                ForEach(0..<8, id: \.self) { _ in
                                    CollectionsCardViewComponentIpad(collection: .placeholder)
                                        .redacted(reason: .placeholder)
                                        .accessibilityHidden(true)
                                }
                            }
                        }
                        // The skeletons fade as the first page's cards rise into their places.
                        .animation(DesignTokens.Motion.smooth, value: collectionsParser.collections.isEmpty)
                        // improvement: a later page that failed says so; Retry asks for it again.
                        if cursor.failed && !collectionsParser.collections.isEmpty {
                            Button("key_retry") { loadNext(retrying: true) }
                                .secondaryButtonStyle()
                                .tint(.primary)
                                .padding(.vertical)
                        }
                    }
                }
                .navigationTitle("key_catalog")
            }
            // Margins inside the scroll view: padded outside it, its scroll edge under the bar stopped 16 pt short of the
            // screen's sides, a seam over the Mica.
            .contentMargins(.horizontal, DesignTokens.space16, for: .scrollContent)
            .micaBackground()
            // improvement: pull to refresh reloads the first page (also from the error state).
            .placeRefreshable { await refresh() }
            .navigationDestination(isPresented: $isPresented) {
                DetailsView(id: id)
            }
        }
        // The first page, also when the tab comes back after it failed; the list pages on from its last card.
        .onAppear { if collectionsParser.collections.isEmpty { loadNext(retrying: true) } }
    }

    /// improvement: pull to refresh. Page 1 replaces the list when it brings collections; until then, and when it
    /// fails, the list stays (with a notice). Paging restarts from page 1.
    private func refresh() async {
        generation += 1
        let current = generation
        let replaced = await CollectionsListViewComponent.firstPage(replacing: collectionsParser) != nil
        guard current == generation else { return }
        // A page asked for while the refresh was on its way took this generation: drop it too, the count starts over below.
        generation += 1
        // Answers on their way were dropped (generation); the count goes on from what the list holds.
        cursor = PageCursor(loaded: replaced ? 1 : cursor.loaded)
        if replaced {
            loadFailure = nil
        } else if collectionsParser.collections.isEmpty {
            loadNext(retrying: true)
        } else {
            presentFailure("key_refresh_failed")
        }
    }

    private func loadNext(retrying: Bool = false) {
        if let page = retrying ? cursor.retry() : cursor.next() { Task { await load(page: page) } }
    }

    /// Appends `page`. improvement: with nothing loaded yet, an error or an answer without collections shows Retry
    /// (1.6.0 dropped the error and left the screen empty).
    private func load(page: Int) async {
        var failure = PageLoadFailure.other
        var items = 0, isEnd = false
        let current = generation
        do {
            let html = try await CollectionsNetwork().getCollections(page: page)
            guard current == generation else { return }
            _ = try collectionsParser.parseCollections(html)
            items = collectionsParser.lastPageCount
        } catch {
            guard current == generation else { return }
            failure = PageLoadFailure(error: error, statusCode: nil)
            // The site's 404 past the last page ends the list.
            isEnd = page > 1 && (error as? AFError)?.responseCode == 404
        }
        cursor.finish(page: page, items: items, isEnd: isEnd)
        // Cleared as soon as a later load (onAppear, Retry) brings collections, so the error never covers a list.
        loadFailure = collectionsParser.collections.isEmpty ? failure : nil
    }
}
