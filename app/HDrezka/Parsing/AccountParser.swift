import Foundation
import SwiftSoup

/// improvement: the site answered an account page as to a guest (an expired session, or another mirror's). The lists
/// read that page as empty («Категорий пока нет»), and the account seemed to have lost them; now it is «Нужен вход».
struct SignedOutPage: Error {}

extension Document {
    /// The login form (the `#login-popup` after the page's footer), which the site draws for a guest only: a signed-in
    /// account's pages, the start page included, have none. A signed-in account with nothing in a list gets the same
    /// page without it, so an empty list alone proves nothing.
    func hasGuestLoginForm() -> Bool {
        (try? !select("input[name=login_name]").isEmpty()) ?? false
    }
}

/// Main-actor isolated as in the binary: its init and methods run after a hop to the main actor.
@MainActor
class AccountParser: ObservableObject {
    @Published var watchingLaterMovies: [MovieWatchLater] = []
    @Published var seriesUpdates: [SeriesUpdateGroup] = []

    /// Start-page sidebar -> one group per day that has followed (`.tracked`) series, appended to `seriesUpdates`.
    func parseSeriesUpdates(html: String) throws -> [SeriesUpdateGroup] {
        let document = try SwiftSoup.parse(html)
        let before = seriesUpdates.count
        try document.select("div.b-seriesupdate__block").forEach { block in
            let date = try block.select("div.b-seriesupdate__block_date").text()
                .replacingOccurrences(of: "развернуть", with: "")
            var releasedEpisodes: [SeriesUpdateItem] = []
            for item in try block.select("li.b-seriesupdate__block_list_item.tracked") {
                let id = try "https://ijobs.app" + item.select("a.b-seriesupdate__block_list_link").attr("href")
                let seriesName = try item.select("a.b-seriesupdate__block_list_link").text()
                let season = try item.select("span.season").text()
                let cell = try item.select("span.cell.cell-2")
                let releasedEpisode = try cell.text().replacingOccurrences(of: cell.select("i").text(), with: "")
                let chosenVoiceActing = try item.select("span.cell.cell-2").select("i").text()
                releasedEpisodes.append(SeriesUpdateItem(id: id, seriesName: seriesName, season: season,
                                                         releasedEpisode: releasedEpisode,
                                                         chosenVoiceActing: chosenVoiceActing))
            }
            if !releasedEpisodes.isEmpty {
                seriesUpdates.append(SeriesUpdateGroup(date: date, releasedEpisodes: releasedEpisodes))
            }
        }
        // A guest's start page lists every series but follows none.
        if seriesUpdates.count == before, document.hasGuestLoginForm() { throw SignedOutPage() }
        return seriesUpdates
    }

    /// "Continue watching" page, appended to `watchingLaterMovies`.
    func parseWatchingLaterMovies() async throws -> [MovieWatchLater] {
        let html = try await AccountNetwork().getWatchingLaterMovies()
        return try parseWatchingLaterMovies(html: html)
    }

    /// The HTML half of `parseWatchingLaterMovies()` (inline in the original). improvement: each answer replaces the
    /// list; 1.6.0 appended it, so two loads in flight at once (back to the list before the last one answered) showed
    /// every title twice.
    func parseWatchingLaterMovies(html: String) throws -> [MovieWatchLater] {
        var watchingLaterMovies: [MovieWatchLater] = []
        let document = try SwiftSoup.parse(html)
        for item in try document.getWatchingLaterMovies() {
            // improvement: a row without its title, info cell or remove link is skipped; 1.6.0 trapped on it.
            guard let id = item.getId(), let title = try? item.getElementsByClass("td title").first(),
                  let info = try? item.getElementsByClass("td info").first(),
                  let dataId = try? item.select("a.i-sprt.delete").first()?.attr("data-id") else { continue }
            let name = try title.getElementsByTag("a").text()
            let details = try title.getElementsByTag("small").text()
            let watchingInfo = try info.text()
                .replacingOccurrences(of: info.getElementsByTag("span").first()?.text() ?? "", with: "")
            let date = try item.getElementsByClass("td date").text()
            let buttonText = try item.getButtonText()
            watchingLaterMovies.append(MovieWatchLater(id: id, name: name, details: details, watchingInfo: watchingInfo,
                                                       date: date, buttonText: buttonText, dataId: dataId))
        }
        if watchingLaterMovies.isEmpty, document.hasGuestLoginForm() { throw SignedOutPage() }
        self.watchingLaterMovies = watchingLaterMovies
        return watchingLaterMovies
    }

    /// Answer of quick_register.php: success is a script that reloads the page (or an empty script).
    func checkRegistration(html: String) throws -> Bool {
        guard let script = try SwiftSoup.parse(html).select("script").first() else { return false }
        let code = try script.html()
        return code.contains("location") || code.isEmpty
    }

    /// Bookmark categories; the id is the number after the last "-" of the element id.
    func parseBookmarks(html: String) throws -> [Bookmark] {
        let document = try SwiftSoup.parse(html)
        let bookmarks = try document.select("div.b-favorites_content__cats_list_item").compactMap { element -> Bookmark? in
            // improvement: a category whose element id doesn't end in "-<number>" is skipped; 1.6.0 trapped on it.
            guard let dash = element.id().lastIndex(of: "-"),
                  let id = Int(element.id()[element.id().index(after: dash)...]) else { return nil }
            return try Bookmark(id: id, name: element.select("span.name").text())
        }
        if bookmarks.isEmpty, document.hasGuestLoginForm() { throw SignedOutPage() }
        return bookmarks
    }

    /// Answer of registration.php: the name / e-mail is free when it contains `span.string-ok`.
    /// shortcut: name guessed — the original method was inlined into AccountService.checkEmail/checkUsername
    /// (it runs on this main-actor parser there) and its symbol stripped.
    func checkAvailability(html: String) throws -> Bool {
        try !SwiftSoup.parse(html).select("span.string-ok").isEmpty()
    }
}

private extension Document {
    /// The first list item is the table header.
    func getWatchingLaterMovies() throws -> [Element] {
        let items = try select("div.b-videosaves__list_item")
        if items.isEmpty() {
            return items.array()
        }
        var array = items.array()
        array.removeFirst()
        return array
    }
}

private extension Element {
    /// "Watch next episode" link text of the info cell, nil when there is none.
    func getButtonText() throws -> String? {
        guard let spans = try getElementsByClass("td info").first()?.getElementsByTag("span"),
              !spans.array().isEmpty else { return nil }
        return try spans.text()
    }

    func getId() -> String? {
        try? getElementsByClass("td title").first()?.getElementsByTag("a").first()?.attr("href")
    }
}
