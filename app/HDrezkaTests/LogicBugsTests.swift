import XCTest
import AVKit
import CoreData
@testable import HDrezka

/// Logic bugs found by the whole-app hunt of 2026-11-13. Each test names the symptom a user saw.
@MainActor
final class LogicBugsTests: XCTestCase {
    nonisolated override func setUp() {
        super.setUp()
        keepHostAccountDefaults()
    }

    private func fixture(_ name: String) throws -> String {
        try String(contentsOf: URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .appendingPathComponent("Fixtures/\(name)"), encoding: .utf8)
    }

    private func acting(_ id: String, _ name: String, selected: Bool = false) -> MovieVoiceActing {
        MovieVoiceActing(id: "page", name: name, translatorId: id, isCamrip: "0", isAds: "0", isDirector: "0",
                         isSelected: selected, isPremium: false, url: nil)
    }

    private func episode(_ id: String) -> MovieEpisode {
        MovieEpisode(id: id, name: id, isSelected: false, url: nil)
    }

    private func season(_ id: String, selected: Bool = false, _ episodes: [MovieEpisode]) -> MovieSeason {
        MovieSeason(id: id, name: id, episodes: episodes, isSelected: selected, url: nil)
    }

    private func drainMainQueue() {
        let drained = expectation(description: "main queue drained")
        DispatchQueue.main.async { drained.fulfill() }
        wait(for: [drained], timeout: 5)
    }

    private var downloadsDirectory: URL {
        Platform.applicationSupportDirectory
            .appendingPathComponent("Downloads", isDirectory: true)
    }

    /// Removes the rows of a test title, under its old full-address keys and its post-number keys.
    private func deleteProgress(post: Int) {
        let context = PlaybackProgressStore.shared.container.viewContext
        let request = NSFetchRequest<NSManagedObject>(entityName: "PlaybackProgress")
        request.predicate = NSPredicate(format: "key CONTAINS %@", "\(post)")
        (try? context.fetch(request))?.forEach(context.delete)
        try? context.save()
    }

    // MARK: - Qualities

    /// The site sends a guest the literal link "null" for a quality that needs an account (1080p of film 205): it was
    /// offered, preselected for download and auto-played by a «1080p» preference, and nothing played.
    func testAQualityTheSiteLocksIsNotOffered() throws {
        let qualities = try fixture("video-film-205.json").getMovieVideo().getAvailableQualities()
        XCTAssertEqual(qualities.map(\.name), ["360p", "480p", "720p", "1080p Ultra"])
        XCTAssertEqual(qualities.preferred(name: "1080p")?.name, "720p")
    }

    // MARK: - Quick search

    /// «1984» lost the year: the title was cut out of the whole line, not just its start.
    func testASuggestionKeepsTheYearWhenTheTitleIsANumber() throws {
        let html = #"<div class="b-search__live_section"><ul class="b-search__section_list"><li><a href="https://ijobs.app/films/drama/1-1984.html"><span class="enty">1984</span> (Nineteen Eighty-Four, 1984)<span class="rating"><i>7.20</i></span></a></li></ul></div>"#
        let result = try XCTUnwrap(Network().parseQuickSearch(html: html).first)
        XCTAssertEqual(result.name, "1984")
        XCTAssertEqual(result.originalTitle, "Nineteen Eighty-Four")
        XCTAssertEqual(result.kindAndYear, "Фильм · 1984")
    }

    // MARK: - Facts

    /// A page without «Страна» read «Драма · 2012 · nil»: "nil" is the parser's placeholder, not a country.
    func testAMissingCountryIsNotShownAsNil() {
        let detail = MovieDetailed(id: "", nameRussian: "Фильм", nameOriginal: nil, poster: "", hPoster: "", duration: "nil",
                                   description: "", releaseDate: "21 марта 2012 года", country: "nil", ageRestriction: "16+",
                                   imdbRating: nil, kpRating: nil, genres: [MovieGenre(id: "g", name: "Драма")], lists: nil,
                                   collections: nil, schedule: nil, franchise: nil, producer: nil, actors: nil, ytTrailerLink: nil,
                                   ytTrailerPreview: nil, availability: .AVAILABLE_ON_REZKA, comingSoon: false, voiceActing: nil,
                                   singleVoiceActingName: nil, voiceActingRating: nil, seasons: nil, video: nil, bookmarks: [:],
                                   commentsCount: 0)
        XCTAssertEqual(detail.factsLine, "Драма · 2012")
    }

    // MARK: - Sign-up

    /// The site's own form sends `data` through jQuery's serialize(), and quick_register.php reads it like PHP's
    /// parse_str. Unescaped, «p&s=1+2%» arrived as «p» and «neo+hd@…» as «neo hd@…».
    func testSignUpSendsSpecialCharactersAsTyped() {
        let fields = Self.parseStr(AccountService.signUpData(email: "neo+hd@matrix.io", username: "neo", password: "p&s=1+2%"))
        XCTAssertEqual(fields["password1"], "p&s=1+2%")
        XCTAssertEqual(fields["email"], "neo+hd@matrix.io")
        XCTAssertEqual(fields["name"], "neo")
        XCTAssertEqual(fields["do"], "register")
    }

    /// PHP's parse_str: pairs split on "&", "+" is a space, %XX decoded.
    private static func parseStr(_ query: String) -> [String: String] {
        var fields: [String: String] = [:]
        for pair in query.split(separator: "&") {
            let parts = pair.split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false)
            func decode(_ part: Substring) -> String {
                let spaced = part.replacingOccurrences(of: "+", with: " ")
                return spaced.removingPercentEncoding ?? spaced
            }
            fields[decode(parts[0])] = parts.count > 1 ? decode(parts[1]) : ""
        }
        return fields
    }

    // MARK: - «Досмотреть»

    /// Coming back to the list while its last load was still on its way showed every title twice: the parser added each
    /// answer to the one before.
    func testReadingTheWatchLaterPageTwiceListsItOnce() throws {
        let parser = AccountParser()
        let html = try fixture("catalog-account-watch-later.html")
        let first = try parser.parseWatchingLaterMovies(html: html)
        let second = try parser.parseWatchingLaterMovies(html: html)
        XCTAssertFalse(first.isEmpty)
        XCTAssertEqual(second.map(\.id), first.map(\.id))
    }

    // MARK: - Playback positions

    /// A position saved on a page opened from Home («…/<post>-y.html» on one mirror) was missing on the same title opened
    /// from «Досмотреть» («…-latest.html») or after a mirror change: no «с 15:00», and playback started from 0.
    func testAPositionIsFoundFromAnyAddressOfTheTitle() {
        let post = Int.random(in: 900_000_000...999_999_999)
        let store = PlaybackProgressStore.shared
        defer { deleteProgress(post: post) }
        store.save(time: 900, forKey: "https://a.test/series/drama/\(post)-y-2025.html|111|1|3")
        let other = "https://b.test/series/drama/\(post)-y-2025-latest.html"
        XCTAssertEqual(store.time(forKey: other + "|111|1|3"), 900)
        XCTAssertTrue(store.hasProgress(forTitle: other))
        XCTAssertEqual(store.latestTime(forTitle: other, season: "1", episode: "3"), 900)
        XCTAssertNil(store.time(forKey: "https://a.test/series/drama/1\(post)-y-2025.html|111|1|3"), "another title")
    }

    /// Rows saved under a page address before this fix move to the title's post number; where two addresses of one
    /// episode meet, the newest position stays.
    func testOldAddressKeysMoveToThePostNumberKeepingTheNewest() throws {
        let post = Int.random(in: 900_000_000...999_999_999)
        let store = PlaybackProgressStore.shared
        let context = store.container.viewContext
        defer { deleteProgress(post: post) }
        func insert(_ key: String, _ time: Double, secondsAgo: Double) {
            let row = NSManagedObject(entity: store.container.managedObjectModel.entitiesByName["PlaybackProgress"]!,
                                      insertInto: context)
            row.setValue(key, forKey: "key")
            row.setValue(time, forKey: "time")
            row.setValue(Date(timeIntervalSinceNow: -secondsAgo), forKey: "updatedAt")
        }
        insert("https://a.test/series/drama/\(post)-y.html|111|1|3", 100, secondsAgo: 100)
        insert("https://b.test/series/drama/\(post)-y-latest.html|111|1|3", 200, secondsAgo: 10)
        insert("https://a.test/series/drama/\(post)-y.html|111|1|4", 300, secondsAgo: 50)
        try context.save()
        store.migrateAddressKeys()
        let request = NSFetchRequest<NSManagedObject>(entityName: "PlaybackProgress")
        request.predicate = NSPredicate(format: "key CONTAINS %@", "\(post)")
        let rows = try context.fetch(request)
        XCTAssertEqual(Set(rows.compactMap { $0.value(forKey: "key") as? String }), ["\(post)|111|1|3", "\(post)|111|1|4"])
        XCTAssertEqual(store.time(forKey: "\(post)|111|1|3"), 200)
        XCTAssertEqual(store.time(forKey: "\(post)|111|1|4"), 300)
    }

    /// After autoplay went on from S1E1 to S1E3, the page still offered S1E1 from 0:00. The page follows the episode the
    /// player saved last, and only one saved while it was open: a play that never started leaves the page as it was.
    func testThePageFollowsTheEpisodeThePlayerEndedOn() {
        let post = Int.random(in: 900_000_000...999_999_999)
        let id = "https://a.test/series/drama/\(post)-y.html"
        let store = PlaybackProgressStore.shared
        defer { deleteProgress(post: post) }
        store.save(time: 600, forKey: id + "|111|1|2")
        let opened = Date()
        XCTAssertNil(store.latestEpisode(forTitle: id, translatorId: "111", since: opened), "nothing played since it opened")
        store.save(time: 0, forKey: id + "|111|1|1")
        store.save(time: 42, forKey: id + "|111|1|3")
        let last = store.latestEpisode(forTitle: id, translatorId: "111", since: opened)
        XCTAssertEqual(last?.season, "1")
        XCTAssertEqual(last?.episode, "3")
        XCTAssertNil(store.latestEpisode(forTitle: id, translatorId: "222", since: opened), "another voice acting")
    }

    /// A film closed at its end stored about its whole length. The page and «Досмотреть» then offered «с 1:39:55», and
    /// the player, which never resumes in the last 10 s, started from 0:00.
    func testClosingThePlayerAtTheEndLeavesNoResumePoint() {
        XCTAssertEqual(closePlayer(at: 5995, of: 6000), 0)
        XCTAssertFalse(PlaybackChoice(acting: acting("1", "A"), season: nil, episode: nil).isResume(0))
    }

    func testClosingThePlayerMidwayKeepsThePosition() {
        XCTAssertEqual(closePlayer(at: 3000, of: 6000), 3000)
    }

    /// Plays `item` at `seconds`, closes the player and returns what it saved.
    private func closePlayer(at seconds: Double, of duration: Double) -> Double? {
        let key = "test|\(UUID().uuidString)"
        defer {
            let context = PlaybackProgressStore.shared.container.viewContext
            let request = NSFetchRequest<NSManagedObject>(entityName: "PlaybackProgress")
            request.predicate = NSPredicate(format: "key == %@", key)
            (try? context.fetch(request))?.forEach(context.delete)
            try? context.save()
        }
        let item = TimedItem(duration: duration)
        let player = TimedPlayer(item: item, at: seconds)
        let coordinator = PlayerViewComponent.Coordinator(progressKey: key, name: "Movie", subtitle: "", poster: "", autoplay: nil)
        coordinator.attach(player: player, host: StubPlayerHost())
        item.becomeReady()
        drainMainQueue()
        coordinator.persistAndDetach()
        return PlaybackProgressStore.shared.time(forKey: key)
    }

    // MARK: - Downloads

    /// A download cut off by the network (-1005) lost what it had: Resume started again from byte 0.
    func testAFailedDownloadKeepsWhatItDownloaded() {
        let id = UUID()
        let resume = downloadsDirectory.appendingPathComponent(id.uuidString + ".resume")
        defer { try? FileManager.default.removeItem(at: resume) }
        let task = URLSession.shared.downloadTask(with: URL(string: "https://example.invalid/movie.mp4")!)
        task.taskDescription = id.uuidString
        let error = NSError(domain: NSURLErrorDomain, code: NSURLErrorNetworkConnectionLost,
                            userInfo: [NSURLSessionDownloadTaskResumeData: Data([1, 2, 3])])
        let delivered = expectation(description: "delegate returned")
        DispatchQueue.global().async {
            DownloadManager.shared.urlSession(URLSession.shared, task: task, didCompleteWithError: error)
            delivered.fulfill()
        }
        wait(for: [delivered], timeout: 5)
        drainMainQueue()
        XCTAssertEqual(try? Data(contentsOf: resume), Data([1, 2, 3]))
    }

    /// An expired link answers 403 with a page; URLSession hands that page over as a finished download, and it was saved
    /// as the film, marked downloaded.
    func testAnErrorPageIsNotSavedAsTheDownload() throws {
        let manager = DownloadManager.shared
        let id = UUID()
        let download = Download(id: id, title: "Movie", subtitle: "S1E2", poster: "", quality: "720p",
                                sourceURL: "https://x/y.mp4", fileName: id.uuidString + ".mp4", state: .downloading,
                                createdAt: Date(), destination: .app, receivedBytes: 0, totalBytes: 0)
        let location = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try Data("<html>403 Forbidden</html>".utf8).write(to: location)
        let saved = downloadsDirectory.appendingPathComponent(download.fileName)
        defer {
            try? FileManager.default.removeItem(at: location)
            manager.delete(download)
            drainMainQueue()
        }
        manager.downloads.insert(download, at: 0)
        let task = AnsweredTask(id: id, status: 403)
        let finished = expectation(description: "delegate returned")
        DispatchQueue.global().async {
            manager.urlSession(URLSession.shared, downloadTask: task, didFinishDownloadingTo: location)
            finished.fulfill()
        }
        wait(for: [finished], timeout: 5)
        drainMainQueue()
        XCTAssertFalse(FileManager.default.fileExists(atPath: saved.path))
        XCTAssertEqual(manager.downloads.first { $0.id == id }?.state, .failed)
    }

    /// A Wi-Fi login page or a CDN page answers 200 with HTML: it is not the film either.
    func testAnHTMLPageIsNotSavedAsTheDownload() throws {
        let manager = DownloadManager.shared
        let id = UUID()
        let download = Download(id: id, title: "Movie", subtitle: "", poster: "", quality: "720p", sourceURL: "https://x/y.mp4",
                                fileName: id.uuidString + ".mp4", state: .downloading, createdAt: Date(), destination: .app,
                                receivedBytes: 0, totalBytes: 0)
        let location = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try Data("<html>Войдите в сеть Wi-Fi</html>".utf8).write(to: location)
        let saved = downloadsDirectory.appendingPathComponent(download.fileName)
        defer {
            try? FileManager.default.removeItem(at: location)
            manager.delete(download)
            drainMainQueue()
        }
        manager.downloads.insert(download, at: 0)
        let task = AnsweredTask(id: id, status: 200, contentType: "text/html; charset=utf-8")
        let finished = expectation(description: "delegate returned")
        DispatchQueue.global().async {
            manager.urlSession(URLSession.shared, downloadTask: task, didFinishDownloadingTo: location)
            finished.fulfill()
        }
        wait(for: [finished], timeout: 5)
        drainMainQueue()
        XCTAssertFalse(FileManager.default.fileExists(atPath: saved.path))
        XCTAssertEqual(manager.downloads.first { $0.id == id }?.state, .failed)
    }

    #if os(iOS)  // the iPhone layout
    /// `UIApplication.shared.delegate` is SwiftUI's own delegate, not AppDelegate (checked in this host on 2026-11-13), so
    /// the handler AppDelegate kept for background downloads was never found and never called.
    func testBackgroundDownloadsTellTheSystemTheyAreDone() {
        let called = expectation(description: "completion handler called")
        AppDelegate().application(UIApplication.shared, handleEventsForBackgroundURLSession: "test") { called.fulfill() }
        DownloadManager.shared.urlSessionDidFinishEvents(forBackgroundURLSession: URLSession.shared)
        wait(for: [called], timeout: 5)
    }
    #endif

    // MARK: - Sign-out

    /// Offline, or on another mirror, «Выйти» cleared only the flag: the session cookie stayed, and every request was
    /// still signed in.
    func testSigningOutForgetsTheSessionWhenTheSiteIsUnreachable() async throws {
        let network = OfflineAccountNetwork()
        let storage = network.cookieStorage
        let cookie = try XCTUnwrap(HTTPCookie(properties: [.domain: "mirror.test", .path: "/", .name: "dle_user_id", .value: "1",
                                                           .expires: Date().addingTimeInterval(3600)]))
        storage.setCookie(cookie)
        defer { storage.deleteCookie(cookie) }
        try? await AccountService().logout(network: network)
        XCTAssertEqual(storage.cookies(for: URL(string: "https://mirror.test/")!)?.count ?? 0, 0)
    }

    /// The cookies stayed until GET /logout answered (up to 30 s on a mirror that hangs): a sign-in in that time was
    /// wiped when they went, and an app killed meanwhile kept them. They go at once; the request carries the old session
    /// as a header, so the site ends it too, and nothing it answers touches the cookie store.
    func testSigningOutDropsTheSessionBeforeAskingTheSite() async throws {
        let network = WatchingAccountNetwork()
        let storage = network.cookieStorage
        let cookie = try XCTUnwrap(HTTPCookie(properties: [.domain: "mirror.test", .path: "/", .name: "dle_user_id", .value: "7",
                                                           .expires: Date().addingTimeInterval(3600)]))
        storage.setCookie(cookie)
        defer { storage.deleteCookie(cookie) }
        try? await AccountService().logout(network: network)
        let sent = try XCTUnwrap(network.logoutRequest)
        XCTAssertEqual(network.cookiesWhenSent, 0, "the store was already empty when the request went")
        XCTAssertFalse(sent.httpShouldHandleCookies)
        XCTAssertEqual(sent.value(forHTTPHeaderField: "Cookie"), "dle_user_id=7")
    }

    /// The sign-out tests run inside the host app: they empty a store of their own, never the app's real session.
    func testSigningOutInTestsLeavesTheSharedCookieStoreAlone() async throws {
        let shared = HTTPCookieStorage.shared
        let sentinel = try XCTUnwrap(HTTPCookie(properties: [.domain: "sentinel.test", .path: "/", .name: "sentinel",
                                                             .value: "1", .expires: Date().addingTimeInterval(3600)]))
        shared.setCookie(sentinel)
        defer { shared.deleteCookie(sentinel) }
        try? await AccountService().logout(network: OfflineAccountNetwork())
        _ = try? await WatchingAccountNetwork().logout()
        XCTAssertEqual(shared.cookies(for: URL(string: "https://sentinel.test/")!)?.count, 1)
    }

    // MARK: - The page's choice

    /// Signing in from the bookmark sheet reloaded the page with the account's marks, but «Смотреть» kept the guest's.
    func testAResetLetsThePageTakeTheAccountsChoice() {
        let guest = acting("1", "LostFilm", selected: true)
        let studio = acting("111", "HDrezka Studio", selected: true)
        let selection = PlaybackSelection()
        selection.configure(actings: [guest], seasons: nil, initial: PlaybackChoice(acting: guest, season: nil, episode: nil)) { _ in nil }
        selection.reset()
        selection.configure(actings: [guest, studio], seasons: nil,
                            initial: PlaybackChoice(acting: studio, season: nil, episode: nil)) { _ in nil }
        XCTAssertEqual(selection.choice?.acting, studio)
    }

    /// The site marks a season tab that has no episodes yet: the page had no voice acting, and no season could play.
    func testAMarkedSeasonWithoutEpisodesStillLetsAnotherSeasonPlay() {
        let only = acting("111", "HDrezka Studio", selected: true)
        let seasons = [season("1", selected: true, []), season("2", [episode("1")])]
        let selection = PlaybackSelection()
        selection.configure(actings: [only], seasons: seasons,
                            initial: PlaybackChoice.default(voiceActing: [only], seasons: seasons)) { _ in nil }
        selection.select(season: seasons[1])
        XCTAssertEqual(selection.choice?.acting, only)
        XCTAssertEqual(selection.choice?.episode?.id, "1")
    }

    /// Picking the season on screen again from its menu jumped back to its first episode.
    func testPickingTheSameSeasonAgainKeepsTheEpisode() {
        let only = acting("111", "HDrezka Studio", selected: true)
        let second = season("2", selected: true, [episode("1"), episode("7")])
        let selection = PlaybackSelection()
        selection.configure(actings: [only], seasons: [second],
                            initial: PlaybackChoice(acting: only, season: second, episode: second.episodes[0])) { _ in nil }
        selection.select(episode: second.episodes[1])
        selection.select(season: second)
        XCTAssertEqual(selection.episode?.id, "7")
    }

    // MARK: - Lists

    /// A «Входит в списки» list asked for page 1 twice (its loading view appeared twice) and showed every title twice.
    func testAListShowsATitleOnceWhenAPageArrivesTwice() {
        func movie(_ id: String) -> MovieSimple { MovieSimple(id: id, name: id, details: "", poster: "") }
        XCTAssertEqual(MovieListView.merged([movie("a"), movie("b")], [movie("b"), movie("c")]).map(\.id), ["a", "b", "c"])
    }
}

/// Answers the player's links can't be read from. They trapped the app; now they give no qualities, which the sheets
/// show as an error with Retry.
final class UnreadableAnswersTests: XCTestCase {
    override func setUp() {
        super.setUp()
        keepHostAccountDefaults()
    }

    /// get_cdn_series refuses with `success: false` (no `url`).
    func testARefusalGivesNoQualities() {
        XCTAssertEqual(#"{"success":false,"message":"Время сессии истекло"}"#.getMovieVideo().getAvailableQualities(), [])
    }

    func testAnAnswerWithoutLinksGivesNoQualities() {
        XCTAssertEqual(#"{"success":true,"url":false}"#.getMovieVideo().getAvailableQualities(), [])
    }

    /// A voice acting or episode with its own address GETs a page; the archived pages carry `{"url":false` and no
    /// `{"id":`, and a 403 or block page carries neither.
    func testAPageWithoutThePlayerGivesNoQualities() throws {
        let page = try String(contentsOf: URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .appendingPathComponent("Fixtures/details-film-hunger-games.html"), encoding: .utf8)
        XCTAssertEqual(page.getMovieVideo().getAvailableQualities(), [])
        XCTAssertEqual("<html><body><h1>403 Forbidden</h1></body></html>".getMovieVideo().getAvailableQualities(), [])
    }

    func testAStreamItemWithoutItsLinkIsSkipped() {
        XCTAssertEqual(#"{"url":"[720p]https://s.test/720.mp4,[1080p]"}"#.getMovieVideo().getAvailableQualities(),
                       [Quality(name: "720p", url: "https://s.test/720.mp4")])
    }

    /// The version feed is the Android app's; a number or null in it trapped the app on every return to the foreground.
    func testTheVersionFeedMayCarryOtherValues() throws {
        XCTAssertEqual(try HeaderUpdater.version(fromUpdates: #"{"code":45,"version":"2.2.5","newFeatures":null}"#), "2.2.5")
        XCTAssertThrowsError(try HeaderUpdater.version(fromUpdates: #"{"code":"45"}"#))
        XCTAssertThrowsError(try HeaderUpdater.version(fromUpdates: #"["2.2.5"]"#))
    }
}

/// An item with a duration and a status only the test changes.
private final class TimedItem: AVPlayerItem {
    private let fixedDuration: CMTime
    nonisolated(unsafe) private var reportedStatus: AVPlayerItem.Status = .unknown

    init(duration: Double) {
        fixedDuration = CMTime(seconds: duration, preferredTimescale: 600)
        super.init(asset: AVURLAsset(url: FileManager.default.temporaryDirectory.appendingPathComponent("missing.mp4")),
                   automaticallyLoadedAssetKeys: nil)
    }

    override var duration: CMTime { fixedDuration }
    override var status: AVPlayerItem.Status { reportedStatus }

    func becomeReady() {
        willChangeValue(forKey: "status")
        reportedStatus = .readyToPlay
        didChangeValue(forKey: "status")
    }
}

/// Shows `item` at a fixed time without handing it to AVFoundation.
private final class TimedPlayer: AVPlayer {
    private let item: AVPlayerItem
    private let time: Double

    init(item: AVPlayerItem, at time: Double) {
        self.item = item
        self.time = time
        super.init()
    }

    override var currentItem: AVPlayerItem? { item }
    override func currentTime() -> CMTime { CMTime(seconds: time, preferredTimescale: 600) }
}

/// A finished download task with the server's answer.
private final class AnsweredTask: URLSessionDownloadTask {
    private let id: UUID
    private let answer: URLResponse?

    init(id: UUID, status: Int, contentType: String? = nil) {
        self.id = id
        answer = HTTPURLResponse(url: URL(string: "https://x/y.mp4")!, statusCode: status, httpVersion: nil,
                                 headerFields: contentType.map { ["Content-Type": $0] })
        super.init()
    }

    override var response: URLResponse? { answer }
    override var taskDescription: String? {
        get { id.uuidString }
        set {}
    }
}

private final class OfflineAccountNetwork: AccountNetwork {
    let cookies = MemoryCookieStorage()
    override var cookieStorage: HTTPCookieStorage { cookies }
    override var settingStore: String { get { "mirror.test" } set {} }
    override func send(_ request: URLRequest) async throws -> String { throw URLError(.notConnectedToInternet) }
}

/// The listing grids (Home, «Каталог») ask Network for the page after the last one in the list.
@MainActor
final class ListingPagingTests: XCTestCase {
    nonisolated override func setUp() {
        super.setUp()
        keepHostAccountDefaults()
    }

    private func listing() throws -> String {
        try String(contentsOf: URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .appendingPathComponent("Fixtures/catalog-listing.html"), encoding: .utf8)
    }

    /// Pages 1–3 on screen and a pull to refresh that failed: the list stays, so the next page is 4. The grid's own
    /// counter had been set back by the refresh: it asked for page 2, added nothing, and the list stalled.
    func testAFailedRefreshGoesOnAfterTheLastPageShown() throws {
        let network = Network()
        for page in 1...3 { network.finishMoviesRequest(html: try listing(), page: page) }
        network.beginRefresh()
        network.finishMoviesRequest(html: nil, page: 1)
        XCTAssertEqual(network.nextPage, 4)
    }

    /// Page 3 timed out: it is asked for again. The grid had counted it and asked for page 4 next, so page 3's titles
    /// never showed.
    func testAFailedPageIsAskedForAgain() throws {
        let network = Network()
        for page in 1...2 { network.finishMoviesRequest(html: try listing(), page: page) }
        network.finishMoviesRequest(html: nil, page: 3)
        XCTAssertEqual(network.nextPage, 3)
    }

    /// Page 3 answered 502 with an HTML body (or a block page with 200): no titles, so it is asked for again too.
    func testAnErrorPageWithABodyIsAskedForAgain() throws {
        let network = Network()
        for page in 1...2 { network.finishMoviesRequest(html: try listing(), page: page) }
        network.finishMoviesRequest(html: "<html><body><h1>502 Bad Gateway</h1></body></html>", page: 3)
        XCTAssertEqual(network.nextPage, 3)
    }

    /// A later page that failed showed nothing at the end of the list: now the grid shows «Повторить» there until a page
    /// arrives. The site's own 404 past the last page is the list's end, not a failure.
    func testAFailedLaterPageOffersRetryButTheEndDoesNot() throws {
        let network = Network()
        for page in 1...2 { network.finishMoviesRequest(html: try listing(), page: page) }
        network.finishMoviesRequest(html: nil, page: 3)
        XCTAssertTrue(network.pageFailed)
        network.finishMoviesRequest(html: try listing(), page: 3)
        XCTAssertFalse(network.pageFailed)
        network.moviesLoadFailure = .notFound
        network.finishMoviesRequest(html: #"<div id="topnav-menu"></div>"#, page: 4)
        XCTAssertFalse(network.pageFailed)
    }

    /// Past its last page the site answers 404 with its own page: the listing ends there and stops asking (it asked for
    /// that page again each time the end scrolled into view). A refresh that replaces the list starts it over.
    func testAListingRemembersItsEnd() throws {
        let network = Network()
        for page in 1...2 { network.finishMoviesRequest(html: try listing(), page: page) }
        network.moviesLoadFailure = .notFound
        network.finishMoviesRequest(html: #"<div id="topnav-menu"></div>"#, page: 3)
        XCTAssertTrue(network.reachedEnd)
        network.beginRefresh()
        network.finishMoviesRequest(html: try listing(), page: 1)
        XCTAssertFalse(network.reachedEnd)
    }

    func testARefreshThatArrivedGoesOnFromPageTwo() throws {
        let network = Network()
        for page in 1...3 { network.finishMoviesRequest(html: try listing(), page: page) }
        network.beginRefresh()
        network.finishMoviesRequest(html: try listing(), page: 1)
        XCTAssertEqual(network.nextPage, 2)
    }

    /// Another listing empties the list first; its failed first page and the Retry start again from page 1.
    func testAnotherListingStartsOverEvenAfterAFailure() throws {
        let network = Network()
        for page in 1...3 { network.finishMoviesRequest(html: try listing(), page: page) }
        network.movies.removeAll()
        network.beginRefresh()
        network.finishMoviesRequest(html: nil, page: 1)
        XCTAssertEqual(network.nextPage, 1)
        network.finishMoviesRequest(html: try listing(), page: 1)
        XCTAssertEqual(network.nextPage, 2)
    }
}

/// The rest of the hunt's list: Photos, the category order, the premium badge, and paging of the lists a view loads itself.
@MainActor
final class RemainingBugsTests: XCTestCase {
    nonisolated override func setUp() {
        super.setUp()
        keepHostAccountDefaults()
    }

    private func drainMainQueue() {
        let drained = expectation(description: "main queue drained")
        DispatchQueue.main.async { drained.fulfill() }
        wait(for: [drained], timeout: 5)
    }

    /// Photos refused the film (no access, no room): it was deleted, after the whole download. It stays in the app's
    /// downloads instead, playable there.
    func testSavingToPhotosFailingKeepsTheFilmInTheApp() throws {
        let manager = DownloadManager.shared
        let original = manager.saveToPhotos
        manager.saveToPhotos = { _ in throw CocoaError(.fileWriteNoPermission) }
        defer { manager.saveToPhotos = original }
        let id = UUID()
        let download = Download(id: id, title: "Movie", subtitle: "", poster: "", quality: "720p", sourceURL: "https://x/y.mp4",
                                fileName: id.uuidString + ".mp4", state: .downloading, createdAt: Date(), destination: .gallery,
                                receivedBytes: 0, totalBytes: 0)
        let location = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try Data("video".utf8).write(to: location)
        let kept = Platform.applicationSupportDirectory
            .appendingPathComponent("Downloads", isDirectory: true).appendingPathComponent(download.fileName)
        defer {
            try? FileManager.default.removeItem(at: location)
            manager.delete(download)
            drainMainQueue()
        }
        manager.downloads.insert(download, at: 0)
        let task = URLSession.shared.downloadTask(with: URL(string: "https://example.invalid/movie.mp4")!)
        task.taskDescription = id.uuidString
        let finished = expectation(description: "delegate returned")
        DispatchQueue.global().async {
            manager.urlSession(URLSession.shared, downloadTask: task, didFinishDownloadingTo: location)
            finished.fulfill()
        }
        wait(for: [finished], timeout: 5)
        drainMainQueue()
        XCTAssertTrue(FileManager.default.fileExists(atPath: kept.path))
        let entry = try XCTUnwrap(manager.downloads.first { $0.id == id })
        XCTAssertEqual(entry.destination, .app)
        XCTAssertEqual(entry.state, .completed)
        XCTAssertEqual(manager.localURL(for: entry)?.lastPathComponent, download.fileName)
    }

    /// The site refused a new order: the whole old list came back, with a category deleted meanwhile and the old name of
    /// one renamed meanwhile, and without one created meanwhile. Only the old order comes back.
    func testAFailedReorderKeepsTheChangesMadeMeanwhile() {
        let a = Bookmark(id: 1, name: "A"), b = Bookmark(id: 2, name: "B"), c = Bookmark(id: 3, name: "C"), x = Bookmark(id: 4, name: "X")
        let current = [b, Bookmark(id: 1, name: "A2"), c, Bookmark(id: 5, name: "New")]
        XCTAssertEqual(BookmarksView.restoringOrder(of: [a, b, c, x], in: current),
                       [Bookmark(id: 1, name: "A2"), b, c, Bookmark(id: 5, name: "New")])
    }

    /// A 403, 5xx or block page instead of the listing read as "no premium": premium voice actings locked until the next
    /// good page. Only the site's own page (its header menu) can say the badge is gone.
    func testAnErrorPageKeepsThePremiumBadge() throws {
        let defaults = UserDefaults.standard
        let saved = defaults.string(forKey: "hasPremium")
        defer { defaults.set(saved, forKey: "hasPremium") }
        defaults.set("осталось 12 дней", forKey: "hasPremium")
        Network().finishMoviesRequest(html: "<html><body><h1>403 Forbidden</h1></body></html>", page: 2)
        XCTAssertEqual(defaults.string(forKey: "hasPremium"), "осталось 12 дней")
    }

    /// The collections list counts a page's items the way the parser finds them, not by matching the markup's text.
    func testTheCollectionsParserCountsThePageItRead() throws {
        let html = try String(contentsOf: URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .appendingPathComponent("Fixtures/catalog-collections.html"), encoding: .utf8)
        let parser = CollectionsParser()
        _ = try parser.parseCollections(html)
        XCTAssertEqual(parser.lastPageCount, 36)
        _ = try parser.parseCollections(html)
        XCTAssertEqual(parser.lastPageCount, 36, "the page's own items, though the list already had them")
    }

    func testTheCollectionsParserCountsTheFilmsOfThePageItRead() throws {
        let html = try String(contentsOf: URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .appendingPathComponent("Fixtures/catalog-collection.html"), encoding: .utf8)
        let parser = CollectionsParser()
        _ = try parser.parseMoviesInCollection(html)
        XCTAssertEqual(parser.lastMoviesPageCount, 4)
        _ = try parser.parseMoviesInCollection(html)
        XCTAssertEqual(parser.lastMoviesPageCount, 4, "the page's own films, though the grid already had them")
        XCTAssertEqual(parser.moviesInCollections.count, 4)
    }

    // MARK: PageCursor («Входит в списки», «Подборки»)

    /// Page 3 failed: no automatic request while the Retry row shows, and Retry asks for page 3 again. The lists counted
    /// pages on each trigger, so page 3 was skipped.
    func testAFailedPageIsAskedForAgain() {
        var cursor = PageCursor()
        for page in 1...2 {
            XCTAssertEqual(cursor.next(), page)
            cursor.finish(page: page, items: 36, isEnd: false)
        }
        XCTAssertEqual(cursor.next(), 3)
        cursor.finish(page: 3, items: 0, isEnd: false)
        XCTAssertTrue(cursor.failed)
        XCTAssertNil(cursor.next())
        XCTAssertEqual(cursor.retry(), 3)
        XCTAssertFalse(cursor.failed)
    }

    func testOnePageAtATime() {
        var cursor = PageCursor()
        XCTAssertEqual(cursor.next(), 1)
        XCTAssertNil(cursor.next(), "page 1 is on its way")
        cursor.finish(page: 1, items: 10, isEnd: false)
        XCTAssertEqual(cursor.next(), 2)
    }

    /// Past its last page the site answers 404 with its own page: the list ends there, with no Retry.
    func testA404PastTheLastPageEndsTheList() {
        var cursor = PageCursor()
        _ = cursor.next()
        cursor.finish(page: 1, items: 10, isEnd: false)
        _ = cursor.next()
        cursor.finish(page: 2, items: 0, isEnd: true)
        XCTAssertFalse(cursor.failed)
        XCTAssertTrue(cursor.reachedEnd)
        XCTAssertNil(cursor.next())
    }
}

/// Records the /logout request and how many cookies the store still held for its host when it went.
private final class WatchingAccountNetwork: AccountNetwork {
    let cookies = MemoryCookieStorage()
    override var cookieStorage: HTTPCookieStorage { cookies }
    var logoutRequest: URLRequest?
    var cookiesWhenSent = -1
    override var settingStore: String { get { "mirror.test" } set {} }
    override func send(_ request: URLRequest) async throws -> String {
        logoutRequest = request
        cookiesWhenSent = cookieStorage.cookies(for: URL(string: "https://mirror.test/")!)?.count ?? 0
        return ""
    }
}

/// Cards and rows the list parsers can't read. They trapped the app (one odd card took Home down); now they are skipped
/// and the rest of the page shows.
@MainActor
final class UnreadableCardsTests: XCTestCase {
    nonisolated override func setUp() {
        super.setUp()
        keepHostAccountDefaults()
    }

    // Synthetic, with no `#topnav-menu`: `Network.parse` then leaves the stored premium badge alone.
    private let good = #"<div class="b-content__inline_item" data-url="https://s.test/films/drama/1-a.html"><div class="b-content__inline_item-cover"><a href="https://s.test/films/drama/1-a.html"><img src="https://s.test/1.jpg"></a></div><div class="b-content__inline_item-link"><a href="https://s.test/films/drama/1-a.html">Фильм 1</a><div>2024, США, Драмы</div></div></div>"#
    private let noPoster = #"<div class="b-content__inline_item" data-url="https://s.test/films/drama/2-b.html"><div class="b-content__inline_item-cover"><a href="https://s.test/films/drama/2-b.html"></a></div><div class="b-content__inline_item-link"><a href="https://s.test/films/drama/2-b.html">Фильм 2</a><div>2024, США, Драмы</div></div></div>"#
    private let noLink = #"<div class="b-content__inline_item" data-url="https://s.test/films/drama/3-c.html"><div class="b-content__inline_item-cover"><a href="https://s.test/films/drama/3-c.html"><img src="https://s.test/3.jpg"></a></div></div>"#

    private func fixture(_ name: String) throws -> String {
        try String(contentsOf: URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .appendingPathComponent("Fixtures/\(name)"), encoding: .utf8)
    }

    func testAListingCardWithoutAPosterOrALinkIsSkipped() throws {
        let page = "<html><body>" + good + noPoster + noLink + "</body></html>"
        XCTAssertEqual(try Network().parse(html: page).map(\.name), ["Фильм 1"])
        XCTAssertEqual(try Network().parseSearch(html: page).map(\.name), ["Фильм 1"])
    }

    func testASuggestionWithoutItsNameOrLinkIsSkipped() throws {
        let row = #"<li><a href="https://s.test/films/fiction/1-a.html"><span class="enty">Фильм 1</span> (Film 1, 2024)</a></li>"#
        let noName = #"<li><a href="https://s.test/films/fiction/2-b.html">Фильм 2 (Film 2, 2024)</a></li>"#
        let noAnchor = "<li>Фильм 3 (Film 3, 2024)</li>"
        let html = #"<div class="b-search__live_section"><ul class="b-search__section_list">"# + row + noName + noAnchor + "</ul></div>"
        XCTAssertEqual(try Network().parseQuickSearch(html: html).map(\.name), ["Фильм 1"])
    }

    func testACollectionWithoutItsCountOrAddressIsSkipped() throws {
        func card(url: String, count: String) -> String {
            #"<div class="b-content__collections_item" data-url="\#(url)"> <img class="cover" src="https://s.test/c.jpg"> "#
                + count + #" <div class="title-layer"> <a href="\#(url)" class="title">Подборка 1</a> </div></div>"#
        }
        let count = #"<div class="num hd-tooltip">60</div>"#
        let html = "<html><body>" + card(url: "https://s.test/collections/1-a/", count: count)
            + card(url: "https://s.test/collections/2-b/", count: "")
            + card(url: "weird", count: count) + "</body></html>"
        XCTAssertEqual(try CollectionsParser().parseCollections(html).map(\.name), ["Подборка 1"])
        XCTAssertEqual(try CollectionsParser().parseMoviesInCollection("<html><body>" + good + noPoster + "</body></html>")
            .map(\.name), ["Фильм 1"])
    }

    func testAPersonCardWithoutItsLinkBlockIsSkipped() throws {
        var html = try fixture("catalog-person.html")
        let range = try XCTUnwrap(html.range(of: #"<div class="b-content__inline_item-link">"#))
        html.replaceSubrange(range, with: #"<div class="broken">"#)
        let person = try PeopleParser().parse(html: html)
        let total = [person.actorMovies, person.directorMovies, person.producerMovies, person.screenwriterMovies]
            .reduce(0) { $0 + ($1?.count ?? 0) }
        XCTAssertEqual(total, 91, "92 cards, one of them without its link block")
    }

    func testAWatchLaterRowWithoutItsRemoveLinkIsSkipped() throws {
        let header = #"<div class="b-videosaves__list_item b-videosaves__list_header"><div class="td date">Дата</div><div class="td title">Название</div><div class="td info">Информация</div></div>"#
        let view = ##"<div class="td view"><a class="i-sprt delete" data-id="111" href="#"></a></div>"##
        let row = #"<div class="b-videosaves__list_item" id="videosave-111"><div class="td date">10 ноября 2026</div><div class="td title"><a href="https://s.test/films/drama/1-a.html">Фильм 1</a> <small>(Film 1, 2025)</small></div><div class="td info">Фильм</div>"# + view + "</div>"
        let noRemove = row.replacingOccurrences(of: view, with: "")
        let html = #"<html><body><div class="b-videosaves__list">"# + header + row + noRemove + "</div></body></html>"
        XCTAssertEqual(try AccountParser().parseWatchingLaterMovies(html: html).map(\.dataId), ["111"])
    }

    func testABookmarkCategoryWithoutANumericIdIsSkipped() throws {
        let html = ["cat-12", "nodash", "cat-x"].map {
            #"<div class="b-favorites_content__cats_list_item" id="\#($0)"><span class="name">Категория</span></div>"#
        }.joined()
        XCTAssertEqual(try AccountParser().parseBookmarks(html: "<html><body>" + html + "</body></html>").map(\.id), [12])
    }
}
