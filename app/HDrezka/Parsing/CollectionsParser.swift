import Foundation
import SwiftSoup

class CollectionsParser: ObservableObject {
    @Published var collections: [Collection] = []
    @Published var moviesInCollections: [MovieSimple] = []
    /// The collections on the page `parseCollections` read last, whether or not the list had them already.
    private(set) var lastPageCount = 0
    /// improvement: the films on the collection page `parseMoviesInCollection` read last, whether or not the grid had
    /// them already; a page with none (a failure, a page past the end) doesn't count as loaded (PageCursor).
    private(set) var lastMoviesPageCount = 0

    /// One page of a collection with the "watching" filter, appended to `moviesInCollections`.
    // shortcut: only this method is known to be main-actor isolated (it hops at entry); whether the whole
    // class was @MainActor like AccountParser is not visible in the binary.
    @MainActor
    func getWatchingNowMoviesInCollection(collectionId: String, page: Int) async throws -> [MovieSimple] {
        let html = try await CollectionsNetwork().getMoviesInCollectionFiltered(id: collectionId, page: page, filter: "watching")
        return try parseMoviesInCollection(html)
    }

    /// Collections list page, appended to `collections`.
    func parseCollections(_ html: String) throws -> [Collection] {
        let items = try SwiftSoup.parse(html).select("div.b-content__collections_item")
        lastPageCount = items.size()
        for item in items {
            let url = try item.attr("data-url")
            // "https://<mirror>/collections/<slug>/" -> "https://<mirror>/<slug>" -> "<slug>"
            let parts = String(url.replacingOccurrences(of: "collections/", with: "").dropLast(1))
                .components(separatedBy: "/")
            // improvement: a card without its address, name, cover or count is skipped; 1.6.0 trapped on it.
            guard parts.count > 3, let name = item.getName(),
                  let poster = try? item.getElementsByTag("img").first()?.attr("src"),
                  let count = item.getCountOfMovies() else { continue }
            let id = parts[3]
            // improvement: a page loaded again (the tab reappearing, a refresh race) adds nothing twice.
            if !collections.contains(where: { $0.id == id }) {
                collections.append(Collection(id: id, name: name, poster: poster, count: count))
            }
        }
        return collections
    }

    /// One collection page, appended to `moviesInCollections`; the id is the card's `data-url`.
    func parseMoviesInCollection(_ html: String) throws -> [MovieSimple] {
        let items = try SwiftSoup.parse(html).select("div.b-content__inline_item")
        lastMoviesPageCount = items.size()
        for item in items {
            let id = try item.attr("data-url")
            // improvement: a film without its title, details or poster is skipped; 1.6.0 trapped on it.
            guard let name = item.getMovieTitle(),
                  let details = item.getMovieDetails()?.replacingOccurrences(of: name + " ", with: ""),
                  let poster = item.getMoviePoster() else { continue }
            // improvement: a page loaded again (a retry, a reappearance) adds nothing twice.
            guard !moviesInCollections.contains(where: { $0.id == id }) else { continue }
            moviesInCollections.append(MovieSimple(id: id, name: name, details: details, poster: poster))
        }
        return moviesInCollections
    }
}

private extension Element {
    func getName() -> String? {
        try? getElementsByClass("title-layer").first()?.getElementsByTag("a").first()?.text()
    }

    func getCountOfMovies() -> Int? {
        (try? getElementsByClass("num hd-tooltip").first()?.text()).flatMap { Int($0) }
    }

    func getMovieTitle() -> String? {
        try? getElementsByClass("b-content__inline_item-link").first()?.getElementsByTag("a").first()?.text()
    }

    /// The whole link block ("<title> <year, country, genre>"): the block itself is the first "div".
    /// shortcut: name guessed — the compiler merged it into getMovieTitle(), only the tag differs.
    func getMovieDetails() -> String? {
        try? getElementsByClass("b-content__inline_item-link").first()?.getElementsByTag("div").first()?.text()
    }

    func getMoviePoster() -> String? {
        try? getElementsByClass("b-content__inline_item-cover").first()?.getElementsByTag("a").first()?
            .getElementsByTag("img").first()?.attr("src")
    }
}
