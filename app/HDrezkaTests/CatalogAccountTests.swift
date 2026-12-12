import XCTest
import Combine
import SwiftSoup
@testable import HDrezka

/// Listings, search, collections, people, account and the version header (area a2).
/// Public pages are live captures from ijobs.app (2026-11-10); `catalog-account-*` fixtures are
/// synthetic because those pages need a session.
final class CatalogAccountTests: XCTestCase {
    override func setUp() {
        super.setUp()
        keepHostAccountDefaults()
    }

    private func fixture(_ name: String) throws -> String {
        try String(contentsOf: URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .appendingPathComponent("Fixtures/\(name)"), encoding: .utf8)
    }

    // MARK: - Listings and search

    @MainActor
    func testMoviesURLUsesStartPageOnlyForFirstPageOfLast() {
        let network = Network()
        let host = "https://\(network.settingStore)"
        XCTAssertEqual(network.moviesURL(page: 1, filter: "last"), "\(host)/?filter=last")
        XCTAssertEqual(network.moviesURL(page: 2, filter: "last"), "\(host)/page/2/?filter=last")
        XCTAssertEqual(network.moviesURL(page: 1, filter: "popular"), "\(host)/page/1/?filter=popular")
    }

    @MainActor
    func testListingPageAppendsToMovies() throws {
        let network = Network()
        let html = try fixture("catalog-listing.html")
        let movies = try network.parse(html: html)
        XCTAssertEqual(movies.count, 36)
        XCTAssertEqual(movies.first, MovieSimple(
            id: "https://ijobs.app/films/drama/93758-otmschenie-moe-1984.html",
            name: "Отмщение моё",
            details: "1984, США, Драмы",
            poster: "https://static.hdrezka.ac/i/2026/11/9/rc5f861c18d82hd25c99o.jpg",
            entity: "Фильм"))
        XCTAssertEqual(movies.last?.id, "https://ijobs.app/films/documentary/93721-kriki-i-shepot-1988.html")
        // The cover badge: type for every card, progress only where the site shows one.
        XCTAssertNil(movies[0].info)
        XCTAssertEqual(movies[8].entity, "Сериал")
        XCTAssertEqual(movies[8].info, "Завершен (все серии)")
        XCTAssertEqual(movies[26].entity, "Мультфильм")
        XCTAssertEqual(movies[26].info, "2 сезон, 26 серия")
        XCTAssertEqual(network.movies, movies)
        XCTAssertEqual(try network.parse(html: html).count, 36,
                       "parsing appends, but (improvement) a film already listed is not added twice")
        XCTAssertTrue(network.search.isEmpty)
    }

    // improvement: a finished listing request reports failure so Home can offer Retry instead of endless skeletons.
    @MainActor
    func testMoviesLoadFailedFlag() throws {
        let network = Network()
        network.finishMoviesRequest(html: nil)
        XCTAssertTrue(network.moviesLoadFailed, "no body")
        network.finishMoviesRequest(html: "<html><body><h1>403 Forbidden</h1></body></html>")
        XCTAssertTrue(network.moviesLoadFailed, "a page without cards leaves the list empty")
        network.finishMoviesRequest(html: try fixture("catalog-listing.html"))
        XCTAssertFalse(network.moviesLoadFailed)
        XCTAssertEqual(network.movies.count, 36)
        network.finishMoviesRequest(html: nil)
        XCTAssertTrue(network.moviesLoadFailed, "a later page fails too; the grid shows the error only while empty")
        XCTAssertEqual(network.movies.count, 36)
    }

    /// improvement: receivePage passes the arrived page on, so a failed request reaches Home's Retry.
    @MainActor
    func testArrivedPageWithoutBodySetsLoadFailed() {
        let network = Network()
        let failed = expectation(description: "the failure flag is published")
        let subscription = network.$moviesLoadFailed.dropFirst().sink { if $0 { failed.fulfill() } }
        network.receivePage(nil)
        wait(for: [failed], timeout: 5)
        subscription.cancel()
    }

    /// fetchMovies hands the arrived page to receivePage. SwiftUI (and Nuke 12.9's LazyImage) must see every change on main.
    @MainActor
    func testArrivedListingPageIsPublishedOnMainThread() throws {
        let network = Network()
        let published = expectation(description: "the whole page is published")
        var onMain: [Bool] = []
        let subscription = network.$movies.dropFirst().sink { movies in
            onMain.append(Thread.isMainThread)
            if movies.count == 36 { published.fulfill() }
        }
        network.receivePage(try fixture("catalog-listing.html"))
        wait(for: [published], timeout: 5)
        subscription.cancel()
        XCTAssertEqual(onMain, Array(repeating: true, count: 36))
    }

    @MainActor
    func testSearchAndBookmarkPagesUseTheirOwnLists() throws {
        let network = Network()
        let search = try network.parseSearch(html: fixture("catalog-search.html"))
        XCTAssertEqual(search.count, 9)
        XCTAssertEqual(search.first?.name, "Матрица")
        XCTAssertEqual(search.first?.details, "1999, США, Фантастика")
        XCTAssertEqual(network.search, search)

        // A category page is a signed-in page: the guest fixture without its login form.
        let category = try fixture("catalog-listing.html").replacingOccurrences(of: #"name="login_name""#, with: #"name="nickname""#)
        let bookmarks = try network.parseBookmarks(html: category)
        XCTAssertEqual(bookmarks.count, 36)
        XCTAssertEqual(network.bookmarks, bookmarks)
        XCTAssertTrue(network.movies.isEmpty)
    }

    @MainActor
    func testQuickSearch() throws {
        let network = Network()
        let results = try network.parseQuickSearch(html: fixture("catalog-quick-search.html"))
        XCTAssertEqual(results.count, 5)
        XCTAssertEqual(results.first?.id, "https://ijobs.app/films/fiction/981-matrica-1999-latest.html")
        XCTAssertEqual(results.first?.name, "Матрица")
        XCTAssertEqual(results.first?.details, " (The Matrix, 1999)")
        XCTAssertEqual(results.last?.name, "Армитаж: Полиматрица")
        XCTAssertEqual(network.quickSearch.count, 5)
    }

    /// critique r2: a suggestion row reads like the TV app's, «Сериал · 2024» under the title; the site's brackets held
    /// the original title, its word for the type (only for what isn't a film) and the year. Live answers of 2026-11-13.
    @MainActor
    func testSuggestionNamesTheOriginalTitleTheKindAndTheYear() throws {
        let network = Network()
        let matrix = try XCTUnwrap(network.parseQuickSearch(html: fixture("catalog-quick-search.html")).first)
        XCTAssertEqual(matrix.originalTitle, "The Matrix")
        XCTAssertEqual(matrix.kindAndYear, "Фильм · 1999")
        let armitage = network.quickSearch[3]
        XCTAssertEqual(armitage.originalTitle, "Armitage: Dual Matrix")
        XCTAssertEqual(armitage.kindAndYear, "Аниме · 2002")

        func result(_ path: String, _ details: String) -> SearchResult {
            SearchResult(id: "https://ijobs.app/\(path)", name: "Название", details: details)
        }
        let prophecy = result("series/fiction/74658-dyuna-prorochestvo-2024.html", " (Dune: Prophecy, сериал, 2024 - ...)")
        XCTAssertEqual(prophecy.originalTitle, "Dune: Prophecy")
        XCTAssertEqual(prophecy.kindAndYear, "Сериал · 2024 - ...")
        let rick = result("cartoons/comedy/2136-rik-i-morti-2013-latest.html", " (Rick and Morty, мультфильм, 2013 - ...)")
        XCTAssertEqual(rick.originalTitle, "Rick and Morty")
        XCTAssertEqual(rick.kindAndYear, "Мультфильм · 2013 - ...")
        let robots = result("cartoons/fiction/30558-lyubov-smert-i-roboty-2019.html", " (Love, Death & Robots, мультфильм, 2019 - ...)")
        XCTAssertEqual(robots.originalTitle, "Love, Death & Robots", "a comma inside the original title stays")
        // A Russian title has no original one.
        let brothers = result("series/melodrama/18039-bratya-2009.html", " (сериал, 2009)")
        XCTAssertNil(brothers.originalTitle)
        XCTAssertEqual(brothers.kindAndYear, "Сериал · 2009")
        let kitchen = result("films/comedy/24205-kuhnya-poslednyaya-bitva-2017-latest.html", " (2017)")
        XCTAssertNil(kitchen.originalTitle)
        XCTAssertEqual(kitchen.kindAndYear, "Фильм · 2017")
        XCTAssertEqual(result("films/fiction/1-x.html", " (1917, 2019)").originalTitle, "1917", "a number is a year only last")
    }

    /// critique r2: the site's «ничего не найдено» comes in the live-search block and is an empty answer; a page without
    /// that block (a block page served with 200) is a failure, not an empty screen that reads as «the site has none».
    @MainActor
    func testQuickSearchTellsNothingFoundFromAPageThatIsNotTheAnswer() throws {
        let network = Network()
        XCTAssertEqual(SearchView.receiveSuggestions(try fixture("catalog-quick-search.html"), into: network), .loaded)
        XCTAssertEqual(network.quickSearch.count, 5)
        let notFound = """
            <div class="b-search__live_section">
                <div class="b-search__results_notfound">Нам не удалось ничего найти. Может стоит изменить поисковый запрос?</div>
            </div>
            """
        XCTAssertEqual(SearchView.receiveSuggestions(notFound, into: network), .loaded)
        XCTAssertTrue(network.quickSearch.isEmpty, "the earlier rows go")
        XCTAssertEqual(SearchView.receiveSuggestions("<html><body>Доступ ограничен</body></html>", into: network),
                       .failed(.other))
        XCTAssertTrue(network.quickSearch.isEmpty)
    }

    /// The full results the same way: the site's own page (its header menu) with no cards is «nothing found».
    @MainActor
    func testFullSearchTellsNothingFoundFromAPageThatIsNotTheSite() throws {
        let network = Network()
        XCTAssertEqual(SearchResultsView.receive(try fixture("catalog-search.html"), into: network), .loaded)
        XCTAssertEqual(network.search.count, 9)
        let notFound = """
            <html><body><ul id="topnav-menu"><li>Фильмы</li></ul>
            <div class="b-info__message">Нам не удалось ничего найти. Нет ли грамматических ошибок в запросе?</div></body></html>
            """
        XCTAssertEqual(SearchResultsView.receive(notFound, into: network), .loaded)
        XCTAssertTrue(network.search.isEmpty, "the earlier results go")
        XCTAssertEqual(SearchResultsView.receive("<html><body>Доступ ограничен</body></html>", into: network), .failed(.other))
    }

    func testFullSearchAsksForALaterPage() throws {
        let request = try SearchView.Request.full(mirror: "ijobs.app", query: "matrix", version: "2.2.5", page: 2).asURLRequest()
        let items = try XCTUnwrap(URLComponents(url: XCTUnwrap(request.url), resolvingAgainstBaseURL: false)?.queryItems)
        XCTAssertEqual(Set(items.map { "\($0.name)=\($0.value ?? "")" }),
                       ["do=search", "subaction=search", "q=matrix", "page=2"])
    }

    @MainActor
    func testALaterSearchPageAppendsWithoutDuplicates() throws {
        let network = Network()
        XCTAssertEqual(SearchResultsView.receive(try fixture("catalog-search.html"), into: network), .loaded)
        XCTAssertEqual(network.search.count, 9)
        let more = SearchResultsView.receiveMore(try fixture("catalog-search.html"), into: network)
        XCTAssertEqual(more.items, 9)
        XCTAssertFalse(more.isEnd)
        XCTAssertEqual(network.search.count, 9)
    }

    @MainActor
    func testASearchPagePastTheEndEndsTheResults() throws {
        let network = Network()
        let notFound = """
            <html><body><ul id="topnav-menu"><li>Фильмы</li></ul>
            <div class="b-info__message">Нам не удалось ничего найти.</div></body></html>
            """
        let end = SearchResultsView.receiveMore(notFound, into: network)
        XCTAssertEqual(end.items, 0)
        XCTAssertTrue(end.isEnd)
        let failure = SearchResultsView.receiveMore("<html><body>Доступ ограничен</body></html>", into: network)
        XCTAssertEqual(failure.items, 0)
        XCTAssertFalse(failure.isEnd, "a block page is a failure, so Retry shows")
    }

    // MARK: - Collections

    func testCollections() throws {
        let parser = CollectionsParser()
        let collections = try parser.parseCollections(fixture("catalog-collections.html"))
        XCTAssertEqual(collections.count, 36)
        XCTAssertEqual(collections.first, HDrezka.Collection(
            id: "4768-filmy-xyz-films",
            name: "Фильмы XYZ Films",
            poster: "https://static.hdrezka.ac/i/2026/11/8/w90b417f7ed19xh81x99m.jpg",
            count: 60))
        XCTAssertEqual(collections.last?.id, "2527-serial-po-komiksam-dark-horse-comics")
        XCTAssertEqual(collections.last?.count, 4)
        XCTAssertEqual(parser.collections, collections)
    }

    func testMoviesInCollection() throws {
        let parser = CollectionsParser()
        let movies = try parser.parseMoviesInCollection(fixture("catalog-collection.html"))
        XCTAssertEqual(movies.count, 4)
        XCTAssertEqual(movies.first, MovieSimple(
            id: "https://ijobs.app/films/action/28802-noch-idet-za-nami-2018.html",
            name: "Ночь идёт за нами",
            details: "2018, Индонезия, Боевики",
            poster: "https://static.hdrezka.ac/i/2022/11/28/ebc55d7bfe763th56s19t.jpg"))
        XCTAssertEqual(parser.moviesInCollections, movies)
    }

    // MARK: - People

    func testPersonPage() throws {
        let person = try PeopleParser().parse(html: fixture("catalog-person.html"))
        XCTAssertEqual(person.nameRu, "Вуди Харрельсон")
        XCTAssertEqual(person.nameOrig, "Woody Harrelson")
        XCTAssertEqual(person.photo, "https://static.hdrezka.ac/i/2016/3/10/ed2d8059fab33uo27z17l.jpg")
        XCTAssertEqual(person.career, "актер, режиссер, сценарист, продюсер")
        XCTAssertEqual(person.birthDate, "23 июля, 1961 (65 лет)")
        XCTAssertEqual(person.birthPlace, "Мидленд, Техас, США")
        XCTAssertEqual(person.height, "1.77 м")
        XCTAssertNil(person.deathDate)
        XCTAssertNil(person.deathPlace)
        XCTAssertEqual(person.actorMovies?.count, 87, "6 visible cards + 81 `.is_hidden` ones")
        XCTAssertEqual(person.actorMovies?.first, MovieSimple(
            id: "https://ijobs.app/series/detective/1201-nastoyaschiy-detektiv-2014-latest.html",
            name: "Настоящий детектив",
            details: "2014 - ..., США, Детективы",
            poster: "https://static.hdrezka.ac/i/2023/12/5/jf06c6b07d50cns61n71a.jpg"))
        XCTAssertEqual(person.directorMovies?.count, 1)
        XCTAssertEqual(person.screenwriterMovies?.count, 1)
        XCTAssertEqual(person.producerMovies?.count, 3)
        XCTAssertNil(person.operatorMovies)
        XCTAssertNil(person.editorMovies)
        XCTAssertNil(person.artistMovies)
    }

    // MARK: - Account pages (synthetic HTML from the parser selectors)

    @MainActor
    func testSeriesUpdatesKeepOnlyDaysWithTrackedSeries() throws {
        let parser = AccountParser()
        let groups = try parser.parseSeriesUpdates(html: fixture("catalog-account-series-updates.html"))
        XCTAssertEqual(groups.map(\.date), ["Сегодня (10 ноября 2026)", "8 ноября 2026 "])
        XCTAssertEqual(groups.first?.releasedEpisodes.count, 1)
        let item = try XCTUnwrap(groups.first?.releasedEpisodes.first)
        XCTAssertEqual(item.id, "https://ijobs.app/cartoons/adventures/93653-malysh-karlhen-2026.html")
        XCTAssertEqual(item.seriesName, "Малыш Карлхен")
        XCTAssertEqual(item.season, "(1 сезон)")
        XCTAssertEqual(item.releasedEpisode, "15 серия ")
        XCTAssertEqual(item.chosenVoiceActing, "(Дубляж)")
        XCTAssertEqual(groups.last?.releasedEpisodes.map(\.seriesName), ["Гарри Поттер: Волшебники выпечки", "Благодетель"])
        XCTAssertEqual(groups.last?.releasedEpisodes.map(\.chosenVoiceActing), ["Субтитры", "Субтитры"])
        XCTAssertEqual(parser.seriesUpdates.count, 2)
    }

    /// A list row says «15 серия (1 сезон)» over «Дубляж», from the site's "15 серия ", "(1 сезон)" and "(Дубляж)".
    func testSeriesUpdateRowTidiesTheSitesText() {
        let item = SeriesUpdateItem(id: "x", seriesName: "Малыш Карлхен", season: "(1 сезон)",
                                    releasedEpisode: "15 серия ", chosenVoiceActing: "(Дубляж)")
        XCTAssertEqual(SeriesUpdateCardView.episodeLine(item), "15 серия (1 сезон)")
        XCTAssertEqual(SeriesUpdateCardView.voiceName("(Дубляж)"), "Дубляж")
        XCTAssertEqual(SeriesUpdateCardView.voiceName("Субтитры"), "Субтитры")
        XCTAssertEqual(SeriesUpdateCardView.voiceName("(FanVoxUA (Украинский))"), "FanVoxUA (Украинский)",
                       "only the brackets the site wraps the name in")
        XCTAssertNil(SeriesUpdateCardView.voiceName(" "))
    }

    /// critique r3: a row opens its page on the episode it announces: "(1 сезон)" and "10 серия " are the page's season
    /// and episode ids, "(Coldfilm)" names the voice acting.
    func testSeriesUpdateRowNamesTheEpisodeItsPageOpensOn() {
        func item(_ season: String, _ episode: String, _ voice: String) -> SeriesUpdateItem {
            SeriesUpdateItem(id: "x", seriesName: "Сериал Б", season: season, releasedEpisode: episode,
                             chosenVoiceActing: voice)
        }
        XCTAssertEqual(item("(1 сезон)", "10 серия ", "(Coldfilm)").target,
                       EpisodeTarget(season: "1", episode: "10", voice: "Coldfilm"))
        XCTAssertEqual(item("(3 сезон)", "6 серия", "").target, EpisodeTarget(season: "3", episode: "6", voice: nil))
        XCTAssertNil(item("", "6 серия", "(Дубляж)").target, "no season to find the episode in")
    }

    @MainActor
    func testWatchLaterDropsHeaderRow() throws {
        let parser = AccountParser()
        let movies = try parser.parseWatchingLaterMovies(html: fixture("catalog-account-watch-later.html"))
        XCTAssertEqual(movies, [
            MovieWatchLater(id: "https://ijobs.app/series/drama/80085-blagodetel-2025-latest.html", name: "Благодетель",
                            details: "(Benefactor, 2025)", watchingInfo: "2 сезон 3 серия (Субтитры) ",
                            date: "10 ноября 2026", buttonText: "Смотреть 4 серию", dataId: "111"),
            MovieWatchLater(id: "https://ijobs.app/films/drama/93758-otmschenie-moe-1984.html", name: "Отмщение моё",
                            details: "(Vengeance Is Mine, 1984)", watchingInfo: "Фильм",
                            date: "9 ноября 2026", buttonText: nil, dataId: "222"),
        ])
        XCTAssertEqual(parser.watchingLaterMovies, movies)
    }

    @MainActor
    func testBookmarkCategories() throws {
        let bookmarks = try AccountParser().parseBookmarks(html: fixture("catalog-account-bookmarks.html"))
        XCTAssertEqual(bookmarks, [Bookmark(id: 12, name: "Избранное"), Bookmark(id: 345, name: "Смотреть позже")])
    }

    @MainActor
    func testRegistrationAnswers() throws {
        let parser = AccountParser()
        XCTAssertTrue(try parser.checkRegistration(html: "<script>location.reload();</script>"))
        XCTAssertTrue(try parser.checkRegistration(html: "<script></script>"))
        XCTAssertFalse(try parser.checkRegistration(html: "<script>alert('Ошибка');</script>"))
        XCTAssertFalse(try parser.checkRegistration(html: "<div class=\"error\">Ошибка</div>"))
        XCTAssertTrue(try parser.checkAvailability(html: "<span class=\"string-ok\">Имя свободно</span>"))
        XCTAssertFalse(try parser.checkAvailability(html: "<span class=\"string-error\">Имя занято</span>"))
    }

    // MARK: - Version header

    func testHeaderVersionComesFromAndroidUpdateFeed() throws {
        XCTAssertEqual(try HeaderUpdater.version(fromUpdates: fixture("catalog-updates.json")), "2.2.5")
    }

    // MARK: - Requests (captured by overriding `send`, nothing goes to the network; mirror/version pinned by the spies)

    func testAccountRequests() async throws {
        let network = SpyAccountNetwork()
        let host = "https://\(network.settingStore)"
        let version = network.remoteVersion

        _ = try await network.checkRegistration(["name": "neo"])
        try check(network.sent.last, "POST", "\(host)/engine/ajax/registration.php", version: version,
                  contentType: alamofireFormType, body: "name=neo")
        _ = try await network.getBookmarks()
        try check(network.sent.last, "GET", "\(host)/favorites", version: version)
        _ = try await network.getBookmarksByCategory(id: 7, page: 2)
        try check(network.sent.last, "GET", "\(host)/favorites/7/page/2", version: version, contentType: nil)
        _ = try await network.getLoginResponse(["login_name": "neo"])
        try check(network.sent.last, "POST", "\(host)/ajax/login/", version: version, body: "login_name=neo")
        _ = try await network.getSeriesUpdates()
        try check(network.sent.last, "GET", host, version: version)
        _ = try await network.getSignUpResponse(["data": "a=b"])
        try check(network.sent.last, "POST", "\(host)/engine/ajax/quick_register.php", version: version,
                  contentType: alamofireFormType, body: "data=a%3Db")
        _ = try await network.getWatchingLaterMovies()
        try check(network.sent.last, "GET", "\(host)/continue/", version: version)
        _ = try await network.logout()
        try check(network.sent.last, "GET", "\(host)/logout", version: version)
        _ = try await network.performBookmarksAction(["action": "add_cat"])
        try check(network.sent.last, "POST", "\(host)/ajax/favorites/", version: version, body: "action=add_cat")
        _ = try await network.removeWatchingItem(["id": "5"])
        try check(network.sent.last, "GET", "\(host)/engine/ajax/cdn_saves_remove.php?id=5", version: version)
        _ = try await network.reorderBookmarks(["cats[]": ["3", "1"]])
        try check(network.sent.last, "POST", "\(host)/ajax/favorites/", version: version, body: "cats%5B%5D=3&cats%5B%5D=1")

        _ = try await network.sendWatching(["post_id": "205"])
        let url = try XCTUnwrap(network.sent.last?.url?.absoluteString)
        XCTAssertNotNil(url.range(of: #"^\#(host)/ajax/send_save/\?t=\d{10}&post_id=205$"#, options: .regularExpression), url)
        XCTAssertEqual(network.sent.last?.httpMethod, "GET")
        XCTAssertEqual(network.sent.last?.value(forHTTPHeaderField: "Content-Type"), formType)
        XCTAssertEqual(network.sent.count, 12)
    }

    func testCollectionsAndPeopleRequests() async throws {
        let collections = SpyCollectionsNetwork()
        let host = "https://\(collections.settingStore)"
        _ = try await collections.getCollections(page: 3)
        try check(collections.sent.last, "GET", "\(host)/collections/page/3", version: collections.remoteVersion)
        _ = try await collections.getMoviesInCollectionFiltered(id: "4768-filmy-xyz-films", page: 2, filter: "watching")
        try check(collections.sent.last, "GET", "\(host)/collections/4768-filmy-xyz-films/page/2/?filter=watching",
                  version: collections.remoteVersion)

        let people = SpyPeopleNetwork()
        _ = try await people.getPersonDetails(id: "4176-vudi-harrelson")
        try check(people.sent.last, "GET", "https://\(people.settingStore)/person/4176-vudi-harrelson",
                  version: people.remoteVersion, contentType: nil)
    }

    // MARK: - Form fields built by AccountService

    func testWatchingStateParams() {
        let acting = MovieVoiceActing(id: "https://ijobs.app/films/fiction/205-golodnye-igry-2012.html", name: "Дубляж",
                                      translatorId: "56", isCamrip: "0", isAds: "0", isDirector: "0",
                                      isSelected: true, isPremium: false, url: nil)
        XCTAssertEqual(AccountService.watchingStateParams(voiceActing: acting, season: nil, episode: nil),
                       ["post_id": "205", "translator_id": "56", "season": "0", "episode": "0", "current_time": "1"])
        let season = MovieSeason(id: "2", name: "Сезон 2", episodes: [], isSelected: true, url: nil)
        let episode = MovieEpisode(id: "7", name: "Серия 7", isSelected: true, url: nil)
        let params = AccountService.watchingStateParams(voiceActing: acting, season: season, episode: episode)
        XCTAssertEqual(params["season"], "2")
        XCTAssertEqual(params["episode"], "7")
    }

    func testSignUpDataIsAnUnescapedFormString() {
        let data = AccountService.signUpData(email: "neo@matrix.io", username: "neo", password: "zion")
        XCTAssertEqual(Set(data.components(separatedBy: "&")), [
            "email=neo@matrix.io", "prevent_autofill_name=", "name=neo", "prevent_autofill_password1=",
            "password1=zion", "rules=1", "submit_reg=submit_reg", "do=register",
        ])
    }

    func testReorderParamsKeepCategoryOrder() {
        XCTAssertEqual(AccountService.reorderParams([Bookmark(id: 3, name: "b"), Bookmark(id: 1, name: "a")]),
                       ["action": ["sort_cats"], "cats[]": ["3", "1"]])
    }

    // MARK: - Answers read by AccountService and PeopleRepository

    func testLoginReadsTheSuccessFlag() throws {
        XCTAssertTrue(try AccountService.loginSucceeded(#"{"success":true}"#))
        XCTAssertFalse(try AccountService.loginSucceeded(#"{"success":false,"message":"Неверный пароль"}"#),
                       "mixed value types: the answer is read as [String: Any]")
        XCTAssertThrowsError(try AccountService.loginSucceeded("<html></html>"))
        for answer in ["[]", #"{"message":"x"}"#, #"{"success":"yes"}"#] {
            XCTAssertThrowsError(try AccountService.loginSucceeded(answer), answer) {
                XCTAssertEqual(($0 as? URLError)?.code, .cannotParseResponse)
            }
        }
    }

    func testCreatedCategoryNeedsANumericId() throws {
        XCTAssertEqual(try AccountService.createdCategory(#"{"success":true,"id":42}"#, name: "Мультики"),
                       Bookmark(id: 42, name: "Мультики"))
        XCTAssertNil(try AccountService.createdCategory(#"{"success":false,"message":"Ошибка"}"#, name: "x"))
        XCTAssertNil(try AccountService.createdCategory(#"{"success":true,"id":"42"}"#, name: "x"),
                     "`as? Int` as in the binary: a string id gives nil")
    }

    /// The movie page's cast row passes the href as parsed: an absolute URL on the mirror the page came from.
    func testPersonSlugDropsPrefixAndEverySlash() {
        XCTAssertEqual(PeopleRepository.slug("https://ijobs.app/person/4176-vudi-harrelson/"), "4176-vudi-harrelson")
        XCTAssertEqual(PeopleRepository.slug("https://hdrezka.ag/person/4176-vudi-harrelson/"), "4176-vudi-harrelson")
        XCTAssertEqual(PeopleRepository.slug("person/4176-vudi-harrelson/"), "4176-vudi-harrelson")
        XCTAssertEqual(PeopleRepository.slug("4176-vudi-harrelson"), "4176-vudi-harrelson")
        XCTAssertEqual(PeopleRepository.slug("/person/4176-vudi-harrelson/"), "4176-vudi-harrelson")
    }

    // MARK: - Premium badge on login and logout (the original only read it from the next listing page)

    func testLoginReadsPremiumFromTheStartPageAtOnce() async throws {
        keepPremiumDefault("")
        let network = SpyAccountNetwork()
        network.answer = { request in
            request.url?.absoluteString.hasSuffix("/ajax/login/") == true
                ? #"{"success":true}"#
                : #"<div class="b-tophead-premuser"><a href="/payments/">Premium <b>осталось 12 дней</b></a></div>"#
        }
        let loggedIn = try await AccountService().login(username: "neo", password: "pw", network: network)
        XCTAssertEqual(loggedIn, .signedIn)
        XCTAssertEqual(UserDefaults.standard.string(forKey: "hasPremium"), "осталось 12 дней")
        try check(network.sent.last, "GET", "https://\(network.settingStore)", version: network.remoteVersion)
    }

    func testFailedLoginDoesNotLoadTheStartPage() async throws {
        keepPremiumDefault("")
        let network = SpyAccountNetwork()
        network.answer = { _ in #"{"success":false}"# }
        let loggedIn = try await AccountService().login(username: "neo", password: "wrong", network: network)
        XCTAssertEqual(loggedIn, .refused(nil))
        XCTAssertEqual(network.sent.count, 1)
        XCTAssertEqual(UserDefaults.standard.string(forKey: "hasPremium"), "")
    }

    func testARefusedLoginCarriesTheSitesReason() async throws {
        keepPremiumDefault("")
        let network = SpyAccountNetwork()
        network.answer = { _ in #"{"success":false,"message":"Неверный логин или пароль"}"# }
        let loggedIn = try await AccountService().login(username: "neo", password: "wrong", network: network)
        XCTAssertEqual(loggedIn, .refused("Неверный логин или пароль"))
        XCTAssertEqual(network.sent.count, 1)
    }

    func testLogoutForgetsPremium() async throws {
        keepPremiumDefault("осталось 12 дней")
        let network = SpyAccountNetwork()
        try await AccountService().logout(network: network)
        XCTAssertEqual(UserDefaults.standard.string(forKey: "hasPremium"), "")
        try check(network.sent.last, "GET", "https://\(network.settingStore)/logout", version: network.remoteVersion)
    }

    /// The sign-out tests run inside the host app: they empty a store of their own, never the app's real session.
    func testSpySignOutLeavesTheSharedCookieStoreAlone() async throws {
        let shared = HTTPCookieStorage.shared
        let sentinel = try XCTUnwrap(HTTPCookie(properties: [.domain: "sentinel.test", .path: "/", .name: "sentinel",
                                                             .value: "1", .expires: Date().addingTimeInterval(3600)]))
        shared.setCookie(sentinel)
        defer { shared.deleteCookie(sentinel) }
        try? await AccountService().logout(network: SpyAccountNetwork())
        _ = try? await SpyAccountNetwork().logout()
        XCTAssertEqual(shared.cookies(for: URL(string: "https://sentinel.test/")!)?.count, 1)
    }

    // MARK: - A session the site no longer knows

    /// The site answers an expired session (or another mirror's) with a guest page: the account's lists say «Нужен вход»
    /// with «Войти», not «Категорий пока нет» or an empty list.
    @MainActor
    func testAGuestAnswerToAnAccountListIsSignedOutNotEmpty() throws {
        let guest = try fixture("catalog-listing.html")  // a guest page: the header's login form is on it
        let parser = AccountParser()
        XCTAssertThrowsError(try parser.parseBookmarks(html: guest)) { XCTAssertTrue($0 is SignedOutPage, "\($0)") }
        XCTAssertThrowsError(try parser.parseWatchingLaterMovies(html: guest)) { XCTAssertTrue($0 is SignedOutPage, "\($0)") }
        XCTAssertThrowsError(try parser.parseSeriesUpdates(html: guest)) { XCTAssertTrue($0 is SignedOutPage, "\($0)") }
        XCTAssertEqual(PageLoadFailure(error: SignedOutPage(), statusCode: nil), .needsLogin)
    }

    /// A bookmark category answered as to a guest is «Нужен вход», whatever cards the page carries: a guest's page is the
    /// site's, not the account's category.
    @MainActor
    func testAGuestAnswerToABookmarkCategoryIsSignedOut() throws {
        let network = Network()
        XCTAssertThrowsError(try network.parseBookmarks(html: fixture("catalog-listing.html"))) {
            XCTAssertTrue($0 is SignedOutPage, "\($0)")
        }
        XCTAssertTrue(network.bookmarks.isEmpty, "a guest page's cards are not the category's")
    }

    /// A signed-in account with nothing in a list keeps its empty state: no login form, no «Нужен вход».
    @MainActor
    func testAnEmptyListOfASignedInAccountStaysEmpty() throws {
        let page = #"<html><body><div id="topnav-menu"></div><div class="b-favorites_content"></div></body></html>"#
        let parser = AccountParser()
        XCTAssertEqual(try parser.parseBookmarks(html: page), [])
        XCTAssertEqual(try parser.parseWatchingLaterMovies(html: page), [])
        XCTAssertTrue(try parser.parseSeriesUpdates(html: page).isEmpty)
    }

    /// A site page with the guest login form while the app counts itself signed in: the session is gone, and Profile
    /// says so. A page without the form clears it, and a guest is never "expired".
    func testAGuestSitePageMarksTheSessionExpired() throws {
        let defaults = UserDefaults.standard
        let kept = ["isLoggedIn", "sessionExpired", "hasPremium"].map { ($0, defaults.object(forKey: $0)) }
        defer {
            for (key, value) in kept {
                if let value { defaults.set(value, forKey: key) } else { defaults.removeObject(forKey: key) }
            }
        }
        let guest = try fixture("catalog-listing.html")
        let signedIn = guest.replacingOccurrences(of: #"name="login_name""#, with: #"name="nickname""#)
        defaults.set(true, forKey: "isLoggedIn")
        _ = try SwiftSoup.parse(guest).checkPremium()
        XCTAssertTrue(defaults.bool(forKey: "sessionExpired"))
        _ = try SwiftSoup.parse(signedIn).checkPremium()
        XCTAssertFalse(defaults.bool(forKey: "sessionExpired"))
        defaults.set(false, forKey: "isLoggedIn")
        _ = try SwiftSoup.parse(guest).checkPremium()
        XCTAssertFalse(defaults.bool(forKey: "sessionExpired"), "a guest is not an expired session")
    }

    // MARK: - Helpers

    /// Sets the host app's "hasPremium" for this test and restores the real value afterwards.
    private func keepPremiumDefault(_ value: String) {
        let saved = UserDefaults.standard.string(forKey: "hasPremium")
        addTeardownBlock { UserDefaults.standard.set(saved, forKey: "hasPremium") }
        UserDefaults.standard.set(value, forKey: "hasPremium")
    }

    private static let formType = "application/x-www-form-urlencoded; charset=UTF-8"
    private var formType: String { Self.formType }
    /// Added by URLEncodedFormParameterEncoder when the request has no Content-Type of its own.
    private let alamofireFormType = "application/x-www-form-urlencoded; charset=utf-8"

    /// `contentType: nil` means the request must not carry a Content-Type header.
    private func check(_ request: URLRequest?, _ method: String, _ url: String, version: String,
                       contentType: String? = CatalogAccountTests.formType, body: String? = nil,
                       file: StaticString = #filePath, line: UInt = #line) throws {
        let request = try XCTUnwrap(request, file: file, line: line)
        XCTAssertEqual(request.httpMethod, method, file: file, line: line)
        XCTAssertEqual(request.url?.absoluteString, url, file: file, line: line)
        XCTAssertEqual(request.value(forHTTPHeaderField: "X-Hdrezka-Ios-App"), "1", file: file, line: line)
        XCTAssertEqual(request.value(forHTTPHeaderField: "X-Hdrezka-Ios-App-Version"), version, file: file, line: line)
        XCTAssertEqual(request.value(forHTTPHeaderField: "Content-Type"), contentType, file: file, line: line)
        XCTAssertEqual(request.httpBody.map { String(decoding: $0, as: UTF8.self) }, body, file: file, line: line)
    }
}

// The spies pin mirror and version: the host app can write the real AppStorage keys mid-test
// (HomeView stores HeaderUpdater.updateHeader() whenever the scene turns active, 0x1000ecb5c).
private final class SpyAccountNetwork: AccountNetwork {
    let cookies = MemoryCookieStorage()
    override var cookieStorage: HTTPCookieStorage { cookies }
    var sent: [URLRequest] = []
    var answer: (URLRequest) -> String = { _ in "" }
    override var settingStore: String { get { "mirror.test" } set {} }
    override var remoteVersion: String { get { "9.9.9-test" } set {} }
    override func send(_ request: URLRequest) async throws -> String { sent.append(request); return answer(request) }
}

private final class SpyCollectionsNetwork: CollectionsNetwork {
    var sent: [URLRequest] = []
    override var settingStore: String { get { "mirror.test" } set {} }
    override var remoteVersion: String { get { "9.9.9-test" } set {} }
    override func send(_ request: URLRequest) async throws -> String { sent.append(request); return "" }
}

private final class SpyPeopleNetwork: PeopleNetwork {
    var sent: [URLRequest] = []
    override var settingStore: String { get { "mirror.test" } set {} }
    override var remoteVersion: String { get { "9.9.9-test" } set {} }
    override func send(_ request: URLRequest) async throws -> String { sent.append(request); return "" }
}
