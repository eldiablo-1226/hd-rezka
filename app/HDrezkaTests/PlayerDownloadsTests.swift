import XCTest
import AVFoundation
import AVKit
import CoreData
@testable import HDrezka

final class PlayerDownloadsTests: XCTestCase {
    private let subtitles = [
        MovieSubtitles(name: "Русский", link: "https://cdn.example/sub_ru.vtt", lang: "ru"),
        MovieSubtitles(name: "Українська", link: "https://cdn.example/sub_ua.vtt", lang: "ua"),
    ]
    private let manifest = URL(string: "https://s.example/a/b/720.mp4:hls:manifest.m3u8?t=1")!

    // MARK: - HLS playlists

    func testAPlaylistAnswerWithAnErrorStatusFails() {
        let url = URL(string: "https://cdn.example/x.m3u8")!
        let response = HTTPURLResponse(url: url, statusCode: 403, httpVersion: nil, headerFields: nil)
        let result = CustomAVAssetResourceLoaderDelegate.playlistData(data: Data("<html>403</html>".utf8), response: response, error: nil)
        guard case .failure = result else { return XCTFail("a 403 page is not a playlist") }
    }

    func testAPlaylistAnswerIsItsData() throws {
        let url = URL(string: "https://cdn.example/x.m3u8")!
        let response = HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)
        let data = Data("#EXTM3U".utf8)
        let result = CustomAVAssetResourceLoaderDelegate.playlistData(data: data, response: response, error: nil)
        XCTAssertEqual(try result.get(), data)
    }

    func testANetworkErrorOrNoDataFails() {
        let url = URL(string: "https://cdn.example/x.m3u8")!
        let ok = HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)
        guard case .failure = CustomAVAssetResourceLoaderDelegate.playlistData(data: nil, response: nil, error: URLError(.notConnectedToInternet)) else {
            return XCTFail("an error fails")
        }
        guard case .failure = CustomAVAssetResourceLoaderDelegate.playlistData(data: nil, response: ok, error: nil) else {
            return XCTFail("no data fails")
        }
    }

    func testMainPlaylistWithSubtitles() {
        let loader = CustomAVAssetResourceLoaderDelegate(m3u8: manifest, subtitles: subtitles)
        XCTAssertEqual(loader.getMainm3u8(), """
        #EXTM3U
        #EXT-X-MEDIA:TYPE=SUBTITLES,GROUP-ID="subs",NAME="Русский",DEFAULT=NO,AUTOSELECT=NO,FORCED=NO,URI="subtitlesm3u8://ru",LANGUAGE="ru"
        #EXT-X-MEDIA:TYPE=SUBTITLES,GROUP-ID="subs",NAME="Українська",DEFAULT=NO,AUTOSELECT=NO,FORCED=NO,URI="subtitlesm3u8://ua",LANGUAGE="uk"
        #EXT-X-STREAM-INF:BANDWIDTH=1280000,SUBTITLES="subs",CLOSED-CAPTIONS=NONE
        fragmentsm3u8://foo
        """)
    }

    func testMainPlaylistTurnsOnTheSelectedTrack() {
        let loader = CustomAVAssetResourceLoaderDelegate(m3u8: manifest, subtitles: subtitles, selected: "uk")
        XCTAssertEqual(loader.getMainm3u8(), """
        #EXTM3U
        #EXT-X-MEDIA:TYPE=SUBTITLES,GROUP-ID="subs",NAME="Русский",DEFAULT=NO,AUTOSELECT=NO,FORCED=NO,URI="subtitlesm3u8://ru",LANGUAGE="ru"
        #EXT-X-MEDIA:TYPE=SUBTITLES,GROUP-ID="subs",NAME="Українська",DEFAULT=YES,AUTOSELECT=YES,FORCED=NO,URI="subtitlesm3u8://ua",LANGUAGE="uk"
        #EXT-X-STREAM-INF:BANDWIDTH=1280000,SUBTITLES="subs",CLOSED-CAPTIONS=NONE
        fragmentsm3u8://foo
        """)
        XCTAssertTrue(CustomAVAssetResourceLoaderDelegate(m3u8: manifest, subtitles: subtitles, selected: "ru").getMainm3u8()
            .contains("DEFAULT=YES,AUTOSELECT=YES,FORCED=NO,URI=\"subtitlesm3u8://ru\""))
    }

    func testARememberedSubtitleBeatsTheSiteDefault() {
        XCTAssertEqual(PlayerViewComponent.subtitleLanguage(available: ["ru", "en"], remembered: "en", siteDefault: "ru"), "en")
    }

    func testRememberedOffKeepsSubtitlesOff() {
        XCTAssertNil(PlayerViewComponent.subtitleLanguage(available: ["ru", "en"], remembered: "", siteDefault: "ru"))
    }

    func testARememberedLanguageTheTitleLacksStaysOff() {
        XCTAssertNil(PlayerViewComponent.subtitleLanguage(available: ["ru"], remembered: "en", siteDefault: "ru"))
    }

    func testTheSiteDefaultUaIsUkInThePlaylist() {
        XCTAssertEqual(PlayerViewComponent.subtitleLanguage(available: ["ru", "uk"], remembered: nil, siteDefault: "ua"), "uk")
    }

    func testNoMemoryAndNoSiteDefaultLeavesSubtitlesOff() {
        XCTAssertNil(PlayerViewComponent.subtitleLanguage(available: ["ru"], remembered: nil, siteDefault: nil))
    }

    func testPrecedingGoesBackIntoThePreviousSeason() throws {
        let f = autoplayFixture([2, 1])
        let before = try XCTUnwrap(f.context(1, 0, true).preceding)
        XCTAssertEqual(before.season.id, "1")
        XCTAssertEqual(before.episode, f.seasons[0].episodes[1])
    }

    func testPrecedingStaysInTheSeasonMidway() throws {
        let f = autoplayFixture([2, 2])
        let before = try XCTUnwrap(f.context(1, 1, true).preceding)
        XCTAssertEqual(before.season.id, "2")
        XCTAssertEqual(before.episode, f.seasons[1].episodes[0])
    }

    func testNothingPrecedesTheFirstEpisodeOfTheFirstSeason() {
        XCTAssertNil(autoplayFixture([2, 1]).context(0, 0, true).preceding)
    }

    func testMainPlaylistWithoutSubtitles() {
        let loader = CustomAVAssetResourceLoaderDelegate(m3u8: manifest, subtitles: [])
        XCTAssertEqual(loader.getMainm3u8(), "#EXTM3U\n#EXT-X-STREAM-INF:BANDWIDTH=1280000,CLOSED-CAPTIONS=NONE\nfragmentsm3u8://foo")
    }

    func testSubtitlePlaylist() {
        let loader = CustomAVAssetResourceLoaderDelegate(m3u8: manifest, subtitles: subtitles)
        XCTAssertEqual(loader.getSubtitlem3u8WithDuration(125.5, subtitle: subtitles[0]), """
        #EXTM3U
        #EXT-X-VERSION:3
        #EXT-X-MEDIA-SEQUENCE:1
        #EXT-X-PLAYLIST-TYPE:VOD
        #EXT-X-ALLOW-CACHE:NO
        #EXT-X-TARGETDURATION:125
        #EXTINF:125.500, no desc
        https://cdn.example/sub_ru.vtt
        #EXT-X-ENDLIST
        """)
    }

    func testProcessPlaylistSumsExtinfAndMakesSegmentsAbsolute() {
        let loader = CustomAVAssetResourceLoaderDelegate(m3u8: manifest, subtitles: [])
        let source = "#EXTM3U\n#EXT-X-TARGETDURATION:10\n#EXTINF:10.000,\nseg-1.ts\n#EXTINF:4.5,\nseg-2.ts\n#EXTINF:3.0,title\nseg-3.ts\n#EXT-X-ENDLIST"
        loader.processPlaylistWithData(Data(source.utf8))
        // "3.0,title" minus its last char is not a number, so the original counts it as 0.
        XCTAssertEqual(loader.playlistDuration, 14.5, accuracy: 0.0001)
        XCTAssertEqual(loader.m3u8String, "#EXTM3U\n#EXT-X-TARGETDURATION:10\n#EXTINF:10.000,\nhttps://s.example/a/b/seg-1.ts\n#EXTINF:4.5,\nhttps://s.example/a/b/seg-2.ts\n#EXTINF:3.0,title\nhttps://s.example/a/b/seg-3.ts\n#EXT-X-ENDLIST")
    }

    func testProcessPlaylistOnRealManifest() throws {
        // Real answer (after its 302) to the 360p link of video-film-205.json + ":hls:manifest.m3u8", fetched 2026-11-10.
        let source = try String(contentsOf: fixtureURL("hls-film-205-360p.m3u8"), encoding: .utf8)
        let folder = "https://stream.voidboost.one/57284fffdd282471fa65d7bb7106e774:2026111107:dTBOZTRadXltMGpEb3ZTbmtpQ0c5b2VwaWpOUkFkc1N2QmVxU2Z6c054NVNZRDdpTFVUUEdkeGcwTURQK0JIcm1PN2t1eHR0ZW5QZm5hOHdZMVFEdkE9PQ==/2/6/0/2/9/5/"
        let loader = CustomAVAssetResourceLoaderDelegate(m3u8: URL(string: folder + "i3exf.mp4:hls:manifest.m3u8")!, subtitles: subtitles)
        loader.processPlaylistWithData(Data(source.utf8))
        XCTAssertEqual(source.components(separatedBy: "#EXTINF:").count - 1, 1426)
        XCTAssertEqual(loader.playlistDuration, 1425 * 6 + 3.419, accuracy: 0.0005)
        // Every segment line ("./i3exf.mp4:hls:seg-N-v1-a1.ts") gets the manifest folder; tags and the trailing "" stay.
        let expected = source.components(separatedBy: "\n")
            .map { $0.isEmpty || $0.hasPrefix("#") ? $0 : folder + $0 }
            .joined(separator: "\n")
        XCTAssertEqual(loader.m3u8String, expected)
        XCTAssertTrue(loader.getSubtitlem3u8WithDuration(loader.playlistDuration, subtitle: subtitles[0])
            .contains("#EXT-X-TARGETDURATION:8553\n#EXTINF:8553.419, no desc\n"))
    }

    func testProcessPlaylistEdgeCases() {
        let loader = CustomAVAssetResourceLoaderDelegate(m3u8: manifest, subtitles: [])
        // The original prefixes absolute segment URLs too.
        loader.processPlaylistWithData(Data("#EXTM3U\n#EXTINF:4.0,\nhttps://cdn.example/seg-1.ts".utf8))
        XCTAssertEqual(loader.m3u8String, "#EXTM3U\n#EXTINF:4.0,\nhttps://s.example/a/b/https://cdn.example/seg-1.ts")
        XCTAssertEqual(loader.playlistDuration, 4)
        // An #EXTINF on the last line is kept and ends the loop before its duration is added (the sum restarts at 0).
        loader.processPlaylistWithData(Data("#EXTM3U\n#EXTINF:5.0,".utf8))
        XCTAssertEqual(loader.m3u8String, "#EXTM3U\n#EXTINF:5.0,")
        XCTAssertEqual(loader.playlistDuration, 0)
    }

    func testReplaceURLWithSchemeAndPlayerAsset() throws {
        let player = try XCTUnwrap(CustomAVPlayer(m3u8: manifest, subtitles: subtitles))
        XCTAssertEqual(player.replaceURLWithScheme("mainm3u8", url: manifest)?.absoluteString,
                       "mainm3u8://s.example/a/b/720.mp4:hls:manifest.m3u8?t=1")
        XCTAssertNil(player.replaceURLWithScheme("mainm3u8", url: URL(string: "relative")!))
        XCTAssertEqual((player.currentItem?.asset as? AVURLAsset)?.url.scheme, "mainm3u8")
    }

    // MARK: - Player decisions

    func testFollowingEpisode() {
        let episodes = (1...3).map { MovieEpisode(id: "\($0)", name: "Серия \($0)", isSelected: false, url: nil) }
        let season = MovieSeason(id: "1", name: "Сезон 1", episodes: episodes, isSelected: true, url: nil)
        let voiceActing = MovieVoiceActing(id: "56", name: "Дубляж", translatorId: "56", isCamrip: "0", isAds: "0",
                                           isDirector: "0", isSelected: true, isPremium: false, url: nil)
        func context(_ current: MovieEpisode) -> AutoplayContext {
            AutoplayContext(movieId: "46000", voiceActing: voiceActing, season: season, currentEpisode: current, qualityName: "720p")
        }
        XCTAssertEqual(context(episodes[0]).followingEpisode, episodes[1])
        XCTAssertNil(context(episodes[2]).followingEpisode)
        XCTAssertNil(context(MovieEpisode(id: "9", name: "Серия 9", isSelected: false, url: nil)).followingEpisode)
    }

    private func autoplayFixture(_ counts: [Int]) -> (seasons: [MovieSeason], context: (Int, Int, Bool) -> AutoplayContext) {
        let seasons = counts.enumerated().map { index, count in
            MovieSeason(id: "\(index + 1)", name: "Сезон \(index + 1)",
                        episodes: (0..<count).map { MovieEpisode(id: "\($0 + 1)", name: "Серия \($0 + 1)", isSelected: false, url: nil) },
                        isSelected: false, url: nil)
        }
        let voiceActing = MovieVoiceActing(id: "56", name: "Дубляж", translatorId: "56", isCamrip: "0", isAds: "0",
                                           isDirector: "0", isSelected: true, isPremium: false, url: nil)
        return (seasons, { season, episode, withSeasons in
            AutoplayContext(movieId: "46000", voiceActing: voiceActing, season: seasons[season], currentEpisode: seasons[season].episodes[episode],
                            qualityName: "720p", seasons: withSeasons ? seasons : [])
        })
    }

    func testAutoplayGoesOnIntoTheNextSeason() throws {
        let f = autoplayFixture([2, 1])
        let next = try XCTUnwrap(f.context(0, 1, true).following)
        XCTAssertEqual(next.season.id, "2")
        XCTAssertEqual(next.episode, f.seasons[1].episodes[0])
    }

    func testAutoplayStaysInTheSeasonMidway() throws {
        let f = autoplayFixture([2, 1])
        let next = try XCTUnwrap(f.context(0, 0, true).following)
        XCTAssertEqual(next.season.id, "1")
        XCTAssertEqual(next.episode, f.seasons[0].episodes[1])
    }

    func testAutoplayEndsAfterTheLastSeason() {
        XCTAssertNil(autoplayFixture([2, 1]).context(1, 0, true).following)
    }

    func testAutoplaySkipsASeasonWithoutEpisodes() throws {
        let f = autoplayFixture([2, 0, 1])
        let next = try XCTUnwrap(f.context(0, 1, true).following)
        XCTAssertEqual(next.season.id, "3")
        XCTAssertEqual(next.episode, f.seasons[2].episodes[0])
    }

    func testAutoplayWithoutTheSeasonListStaysInTheSeason() {
        XCTAssertNil(autoplayFixture([2, 1]).context(0, 1, false).following)
    }

    func testRestorePosition() {
        XCTAssertNil(PlayerViewComponent.restorePosition(saved: nil, duration: 100))
        XCTAssertNil(PlayerViewComponent.restorePosition(saved: 5, duration: 100))
        XCTAssertEqual(PlayerViewComponent.restorePosition(saved: 5.5, duration: 100), 5.5)
        XCTAssertNil(PlayerViewComponent.restorePosition(saved: 90, duration: 100))
        XCTAssertEqual(PlayerViewComponent.restorePosition(saved: 89.5, duration: 100), 89.5)
        XCTAssertEqual(PlayerViewComponent.restorePosition(saved: 90, duration: CMTime.indefinite.seconds), 90)
        XCTAssertEqual(PlayerViewComponent.restorePosition(saved: 90, duration: .infinity), 90)
    }

    func testProgressKeyFormat() {
        XCTAssertEqual(PlayerViewComponent.progressKey(movieId: "46000", translatorId: "56", seasonId: "2", episodeId: "7"), "46000|56|2|7")
    }

    func testTheFirstFailureOfAStreamRefreshesItsLinks() {
        XCTAssertEqual(PlayerViewComponent.failureAction(hasSource: true, autoRefreshUsed: false), .refresh)
    }

    func testASecondFailureAsksTheViewer() {
        XCTAssertEqual(PlayerViewComponent.failureAction(hasSource: true, autoRefreshUsed: true), .alert(canRetry: true))
    }

    func testAFailedFileCannotBeAskedAgain() {
        XCTAssertEqual(PlayerViewComponent.failureAction(hasSource: false, autoRefreshUsed: false), .alert(canRetry: false))
    }

    func testARefreshKeepsTheQualityOrTheBestPlayableBelowIt() {
        func video(_ q360: String?, _ q720: String?, _ q1080: String?, ultra: String? = nil, premium: Set<String> = []) -> MovieVideo {
            MovieVideo(name: "", _360p: q360, _480p: nil, _720p: q720, _1080p: q1080, _1080pUltra: ultra, _1440p: nil, _2160p: nil,
                       subtitles: [], position: 0, premiumQualities: premium)
        }
        let all = video("a", "b", "c")
        XCTAssertEqual(PlayerViewComponent.refreshedQuality(in: all, named: "720p", hasPremium: false)?.name, "720p")
        let low = video("a", "b", nil)
        XCTAssertEqual(PlayerViewComponent.refreshedQuality(in: low, named: "1080p", hasPremium: false)?.name, "720p")
        let ultra = video(nil, "b", "c", ultra: "d", premium: ["1080p Ultra"])
        XCTAssertEqual(PlayerViewComponent.refreshedQuality(in: ultra, named: "1080p Ultra", hasPremium: false)?.name, "1080p")
        XCTAssertEqual(PlayerViewComponent.refreshedQuality(in: ultra, named: "1080p Ultra", hasPremium: true)?.name, "1080p Ultra")
    }

    /// An item whose status only the test changes, reported through KVO on the calling thread as AVFoundation may do.
    private final class StatusItem: AVPlayerItem {
        nonisolated(unsafe) private var reportedStatus: AVPlayerItem.Status = .unknown
        override var status: AVPlayerItem.Status { reportedStatus }

        nonisolated func becomeReady() {
            willChangeValue(forKey: "status")
            reportedStatus = .readyToPlay
            didChangeValue(forKey: "status")
        }
    }

    /// Shows `item` without handing it to AVFoundation and records where each seek runs.
    private final class SeekSpyPlayer: AVPlayer {
        private let item: AVPlayerItem
        var seeks: [(seconds: Double, onMain: Bool)] = []

        init(item: AVPlayerItem) {
            self.item = item
            super.init()
        }

        override var currentItem: AVPlayerItem? { item }

        override func seek(to time: CMTime, toleranceBefore: CMTime, toleranceAfter: CMTime) {
            seeks.append((time.seconds, Thread.isMainThread))
        }
    }

    /// Records what closing the player does to it.
    private final class PauseSpyPlayer: AVPlayer {
        var pauses = 0
        var emptied = false
        override func pause() { pauses += 1; super.pause() }
        override func replaceCurrentItem(with item: AVPlayerItem?) {
            if item == nil { emptied = true }
            super.replaceCurrentItem(with: item)
        }
    }

    /// Closing the player stops the film: on the Mac, AVPlayerView, Now Playing or Picture in Picture could still hold
    /// the player, and it went on playing behind the closed sheet.
    func testClosingThePlayerStopsTheFilm() {
        let player = PauseSpyPlayer()
        let coordinator = PlayerViewComponent.Coordinator(progressKey: nil, name: "Movie", subtitle: "", poster: "", autoplay: nil)
        coordinator.attach(player: player, host: StubPlayerHost())
        coordinator.persistAndDetach()
        XCTAssertEqual(player.pauses, 1)
        XCTAssertTrue(player.emptied)
    }

    /// Picture in Picture goes on when its player view closes.
    func testClosingThePlayerKeepsPictureInPicturePlaying() {
        let player = PauseSpyPlayer()
        let coordinator = PlayerViewComponent.Coordinator(progressKey: nil, name: "Movie", subtitle: "", poster: "", autoplay: nil)
        coordinator.attach(player: player, host: StubPlayerHost())
        coordinator.isPictureInPictureActive = true
        coordinator.persistAndDetach()
        XCTAssertEqual(player.pauses, 0)
        XCTAssertFalse(player.emptied)
    }

    /// F9: the restore reads viewContext and sets didRestore, so it must run on main even when the status arrives elsewhere.
    @MainActor
    func testProgressRestoreRunsOnMainWhenStatusArrivesOffMain() {
        let key = "test|\(UUID().uuidString)"
        PlaybackProgressStore.shared.save(time: 42, forKey: key)
        defer { deleteTestProgress() }
        let item = StatusItem(url: FileManager.default.temporaryDirectory.appendingPathComponent("missing.mp4"))
        let player = SeekSpyPlayer(item: item)
        let coordinator = PlayerViewComponent.Coordinator(progressKey: key, name: "Movie", subtitle: "", poster: "", autoplay: nil)
        coordinator.attach(player: player, host: StubPlayerHost())
        defer { coordinator.persistAndDetach() }

        let reported = expectation(description: "status reported off main")
        DispatchQueue.global().async {
            item.becomeReady()
            reported.fulfill()
        }
        wait(for: [reported], timeout: 5)
        drainMainQueue()
        XCTAssertEqual(player.seeks.map(\.seconds), [42])
        XCTAssertEqual(player.seeks.map(\.onMain), [true])
    }

    /// An item that reports `.failed` through KVO on the calling thread, as AVFoundation may do.
    private final class FailingItem: AVPlayerItem {
        nonisolated(unsafe) private var reportedStatus: AVPlayerItem.Status = .unknown
        override var status: AVPlayerItem.Status { reportedStatus }

        nonisolated func fail() {
            willChangeValue(forKey: "status")
            reportedStatus = .failed
            didChangeValue(forKey: "status")
        }
    }

    private func reportFailure(of item: FailingItem) {
        let reported = expectation(description: "failure reported off main")
        DispatchQueue.global().async {
            item.fail()
            reported.fulfill()
        }
        wait(for: [reported], timeout: 5)
    }

    private var sampleSource: PlaybackSource {
        let voiceActing = MovieVoiceActing(id: "56", name: "Дубляж", translatorId: "56", isCamrip: "0", isAds: "0",
                                           isDirector: "0", isSelected: true, isPremium: false, url: nil)
        return PlaybackSource(movieId: "46000", voiceActing: voiceActing, season: nil, episode: nil, qualityName: "720p")
    }

    @MainActor
    func testAFailedStreamAsksOnceThenShowsTheAlert() {
        let key = "test|\(UUID().uuidString)"
        defer { deleteTestProgress() }
        let item = FailingItem(url: FileManager.default.temporaryDirectory.appendingPathComponent("missing.mp4"))
        let player = SeekSpyPlayer(item: item)
        let host = StubPlayerHost()
        let alerted = expectation(description: "alert shown")
        host.onFailure = { alerted.fulfill() }
        var loads = 0
        let coordinator = PlayerViewComponent.Coordinator(progressKey: key, name: "Movie", subtitle: "", poster: "", autoplay: nil,
                                                          source: sampleSource, loadVideo: { _, _, _, _ in
            loads += 1
            throw URLError(.notConnectedToInternet)
        })
        coordinator.attach(player: player, host: host)
        defer { coordinator.persistAndDetach() }

        reportFailure(of: item)
        wait(for: [alerted], timeout: 5)
        XCTAssertEqual(loads, 1)
        XCTAssertEqual(host.failures, [true])

        reportFailure(of: item)
        drainMainQueue()
        XCTAssertEqual(host.failures, [true])
    }

    @MainActor
    func testAFailedFileShowsTheAlertWithoutAsking() {
        let item = FailingItem(url: FileManager.default.temporaryDirectory.appendingPathComponent("missing.mp4"))
        let player = SeekSpyPlayer(item: item)
        let host = StubPlayerHost()
        let alerted = expectation(description: "alert shown")
        host.onFailure = { alerted.fulfill() }
        let coordinator = PlayerViewComponent.Coordinator(progressKey: nil, name: "Movie", subtitle: "", poster: "", autoplay: nil,
                                                          source: nil, loadVideo: { _, _, _, _ in
            XCTFail("a file has nothing to ask for")
            throw URLError(.badURL)
        })
        coordinator.attach(player: player, host: host)
        defer { coordinator.persistAndDetach() }

        reportFailure(of: item)
        wait(for: [alerted], timeout: 5)
        XCTAssertEqual(host.failures, [false])
    }

    @MainActor
    func testAnAlertThatCouldNotShowWaitsForTheForeground() {
        let item = FailingItem(url: FileManager.default.temporaryDirectory.appendingPathComponent("missing.mp4"))
        let player = SeekSpyPlayer(item: item)
        let host = StubPlayerHost()
        host.presents = false
        let alerted = expectation(description: "alert attempted")
        host.onFailure = { alerted.fulfill() }
        let coordinator = PlayerViewComponent.Coordinator(progressKey: nil, name: "Movie", subtitle: "", poster: "", autoplay: nil)
        coordinator.attach(player: player, host: host)
        defer { coordinator.persistAndDetach() }

        reportFailure(of: item)
        wait(for: [alerted], timeout: 5)
        host.onFailure = nil
        host.presents = true
        coordinator.presentPendingFailure()
        XCTAssertEqual(host.failures, [false, false])
        coordinator.presentPendingFailure()
        XCTAssertEqual(host.failures, [false, false])
    }

    // MARK: - Download

    func testDownloadDestinationIdIsRawValue() {
        XCTAssertEqual(DownloadDestination.allCases.map(\.id), ["app", "gallery", "files"])
    }

    func testLocalURLOnlyForCompletedAppDownloadOnDisk() throws {
        let manager = DownloadManager.shared
        let completed = makeDownload(state: .completed, destination: .app)
        let file = Platform.applicationSupportDirectory
            .appendingPathComponent("Downloads", isDirectory: true).appendingPathComponent(completed.fileName)
        XCTAssertNil(manager.localURL(for: completed))
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("x".utf8).write(to: file)
        defer { try? FileManager.default.removeItem(at: file) }
        XCTAssertEqual(manager.localURL(for: completed), file)
        var paused = completed
        paused.state = .paused
        XCTAssertNil(manager.localURL(for: paused))
        var files = completed
        files.destination = .files
        XCTAssertNil(manager.localURL(for: files))
    }

    func testForceQuitResumeData() {
        let data = Data([1, 2, 3])
        func cancelled(_ userInfo: [String: Any]) -> NSError {
            NSError(domain: NSURLErrorDomain, code: NSURLErrorCancelled, userInfo: userInfo)
        }
        XCTAssertEqual(DownloadManager.forceQuitResumeData(cancelled([NSURLSessionDownloadTaskResumeData: data,
            NSURLErrorBackgroundTaskCancelledReasonKey: NSURLErrorCancelledReasonUserForceQuitApplication])), data)
        XCTAssertNil(DownloadManager.forceQuitResumeData(cancelled([NSURLSessionDownloadTaskResumeData: data,
            NSURLErrorBackgroundTaskCancelledReasonKey: NSURLErrorCancelledReasonBackgroundUpdatesDisabled])))
        // pause()/delete() cancel without a reason key.
        XCTAssertNil(DownloadManager.forceQuitResumeData(cancelled([NSURLSessionDownloadTaskResumeData: data])))
        XCTAssertNil(DownloadManager.forceQuitResumeData(cancelled([NSURLSessionDownloadTaskResumeData: Data(),
            NSURLErrorBackgroundTaskCancelledReasonKey: NSURLErrorCancelledReasonUserForceQuitApplication])))
    }

    // MARK: - Delegate callbacks on the session queue (F8)

    /// Progress, then a failure, arrive on the session queue while main is busy. Once main catches up the 2 s throttle
    /// entry must be gone; the original cleared it off main, before the pending progress block set it again.
    func testFailureClearsProgressThrottleAfterPendingProgress() {
        let manager = DownloadManager.shared
        let id = UUID()
        let task = idleTask(for: id)
        let delivered = DispatchSemaphore(value: 0)
        DispatchQueue.global().async {
            manager.urlSession(URLSession.shared, downloadTask: task, didWriteData: 1, totalBytesWritten: 1, totalBytesExpectedToWrite: 10)
            manager.urlSession(URLSession.shared, task: task, didCompleteWithError: URLError(.networkConnectionLost))
            delivered.signal()
        }
        delivered.wait()
        drainMainQueue()
        XCTAssertNil(manager.lastProgressPersist[id])
    }

    /// download() inserts its entry with main.async; a task can finish before that block runs. The finished file must
    /// still be kept: the original read `downloads` on the session queue, missed the entry and dropped the file.
    func testFinishedFileIsKeptWhileItsEntryIsStillPendingOnMain() throws {
        let manager = DownloadManager.shared
        let download = makeDownload(state: .downloading, destination: .app)
        let location = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try Data("video".utf8).write(to: location)
        let saved = Platform.applicationSupportDirectory
            .appendingPathComponent("Downloads", isDirectory: true).appendingPathComponent(download.fileName)
        defer {
            try? FileManager.default.removeItem(at: location)
            manager.delete(download)
            drainMainQueue()
        }
        let task = idleTask(for: download.id)
        DispatchQueue.main.async { manager.downloads.insert(download, at: 0) }
        let finished = expectation(description: "delegate returned")
        DispatchQueue.global().async {
            manager.urlSession(URLSession.shared, downloadTask: task, didFinishDownloadingTo: location)
            finished.fulfill()
        }
        Thread.sleep(forTimeInterval: 0.3) // main is busy while the session queue handles the finished task
        wait(for: [finished], timeout: 5)
        drainMainQueue()
        XCTAssertTrue(FileManager.default.fileExists(atPath: saved.path))
        XCTAssertEqual(manager.downloads.first { $0.id == download.id }?.state, .completed)
    }

    // MARK: - downloads.json (F10)

    func testMetadataKeepsDecodableEntriesAndBacksUpTheRawFile() throws {
        let good = makeDownload(destination: .files)
        let raw = "[" + String(decoding: try JSONEncoder().encode(good), as: UTF8.self) + "," + storedJSON + #",{"id":"broken"}]"#
        let url = try metadataFile(raw)
        let loaded = DownloadManager.loadMetadata(from: url)
        XCTAssertEqual(loaded.downloads.map(\.id.uuidString), [good.id.uuidString, "E621E1F8-C36C-495A-93FC-0C247A3E6E5F"])
        XCTAssertFalse(loaded.intact, "launch must not overwrite a file that lost entries")
        XCTAssertEqual(try String(contentsOf: url.appendingPathExtension("bak"), encoding: .utf8), raw)
        XCTAssertEqual(try String(contentsOf: url, encoding: .utf8), raw)
    }

    func testUndecodableMetadataIsBackedUpAndNotIntact() throws {
        let url = try metadataFile("{not json")
        let loaded = DownloadManager.loadMetadata(from: url)
        XCTAssertEqual(loaded.downloads, [])
        XCTAssertFalse(loaded.intact)
        XCTAssertEqual(try String(contentsOf: url.appendingPathExtension("bak"), encoding: .utf8), "{not json")
    }

    func testIntactOrMissingMetadataNeedsNoBackup() throws {
        let downloads = [makeDownload(), makeDownload(destination: .gallery)]
        let url = try metadataFile(String(decoding: try JSONEncoder().encode(downloads), as: UTF8.self))
        let loaded = DownloadManager.loadMetadata(from: url)
        XCTAssertEqual(loaded.downloads, downloads)
        XCTAssertTrue(loaded.intact)
        XCTAssertFalse(FileManager.default.fileExists(atPath: url.appendingPathExtension("bak").path))
        // First launch: no file yet, nothing to protect.
        let missing = DownloadManager.loadMetadata(from: url.deletingLastPathComponent().appendingPathComponent("none.json"))
        XCTAssertEqual(missing.downloads, [])
        XCTAssertTrue(missing.intact)
    }

    private let storedJSON = """
    {"id":"E621E1F8-C36C-495A-93FC-0C247A3E6E5F","title":"Movie","subtitle":"S1E2","poster":"p","quality":"720p","sourceURL":"https://x/y.mp4","fileName":"E621E1F8-C36C-495A-93FC-0C247A3E6E5F.mp4","state":"completed","createdAt":0,"receivedBytes":10,"totalBytes":20}
    """

    func testDownloadDecodesStoredJSONWithoutDestination() throws {
        let download = try JSONDecoder().decode(Download.self, from: Data(storedJSON.utf8))
        XCTAssertEqual(download.destination, .app)
        XCTAssertEqual(download.state, .completed)
        XCTAssertEqual(download.id.uuidString, "E621E1F8-C36C-495A-93FC-0C247A3E6E5F")
        XCTAssertEqual(download.createdAt, Date(timeIntervalSinceReferenceDate: 0))
        XCTAssertEqual(download.receivedBytes, 10)
    }

    func testDownloadMissingRequiredKeyThrows() {
        let json = storedJSON.replacingOccurrences(of: "\"title\":\"Movie\",", with: "")
        XCTAssertThrowsError(try JSONDecoder().decode(Download.self, from: Data(json.utf8)))
    }

    func testDownloadRoundTrip() throws {
        let original = makeDownload(destination: .files)
        let decoded = try JSONDecoder().decode(Download.self, from: JSONEncoder().encode(original))
        XCTAssertEqual(decoded, original)
        let keys = try JSONSerialization.jsonObject(with: JSONEncoder().encode(original)) as? [String: Any]
        XCTAssertEqual(keys.map { Set($0.keys) }, ["id", "title", "subtitle", "poster", "quality", "sourceURL", "fileName", "state", "createdAt", "destination", "receivedBytes", "totalBytes"])
    }

    func testDisplayName() {
        XCTAssertEqual(makeDownload(title: "Movie", subtitle: "S1E2").displayName, "Movie — S1E2")
        XCTAssertEqual(makeDownload(title: "Movie", subtitle: "").displayName, "Movie")
    }

    func testFractionCompleted() {
        XCTAssertEqual(makeDownload(state: .downloading, received: 50, total: 100).fractionCompleted, 0.5)
        XCTAssertEqual(makeDownload(state: .downloading, received: 150, total: 100).fractionCompleted, 1)
        XCTAssertEqual(makeDownload(state: .downloading, received: 0, total: 0).fractionCompleted, 0)
        XCTAssertEqual(makeDownload(state: .completed, received: 0, total: 0).fractionCompleted, 1)
    }

    func testSuggestedFileName() {
        let manager = DownloadManager.shared
        XCTAssertEqual(manager.suggestedFileName(for: makeDownload(title: "Movie: Part/1", subtitle: "S1E2", quality: "1080p")),
                       "Movie  Part 1 — S1E2 [1080p].mp4")
        let unnamed = makeDownload(title: "", subtitle: "", quality: "720p")
        XCTAssertEqual(manager.suggestedFileName(for: unnamed), "\(unnamed.id.uuidString) [720p].mp4")
    }

    // MARK: - Downloads that know their title (plan 005)

    func testAnOldEntryDecodesWithoutItsTitleAndRequest() throws {
        let download = try JSONDecoder().decode(Download.self, from: Data(storedJSON.utf8))
        XCTAssertNil(download.pageId)
        XCTAssertNil(download.progressKey)
        XCTAssertNil(download.request)
    }

    func testADownloadKeepsItsTitleAndRequestThroughTheFile() throws {
        let request = VideoRequest(params: ["id": "205", "translator_id": "56", "action": "get_movie"], pageURL: nil)
        let original = makeDownload(pageId: "https://a.example/films/x/205-name.html", progressKey: "k|56|0|0", request: request)
        let data = try JSONEncoder().encode(original)
        XCTAssertEqual(try JSONDecoder().decode(Download.self, from: data), original)
        let keys = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any]).keys
        XCTAssertTrue(["pageId", "progressKey", "request"].allSatisfy(keys.contains))
    }

    @MainActor
    func testAFreshLinkKeepsTheDownloadsQuality() async {
        let manager = DownloadManager.shared
        let original = manager.loadVideo
        defer { manager.loadVideo = original }
        let asked = ActorBox<VideoRequest>()
        let fresh = video(["360p": "https://fresh.example/360.mp4", "720p": "https://fresh.example/720.mp4"])
        manager.loadVideo = { request in await asked.set(request); return fresh }
        let request = VideoRequest(params: ["id": "205"], pageURL: nil)
        let quality = await manager.freshQuality(for: makeDownload(quality: "720p", request: request))
        XCTAssertEqual(quality?.name, "720p")
        XCTAssertEqual(quality?.url, "https://fresh.example/720.mp4")
        let got = await asked.value
        XCTAssertEqual(got, request)
    }

    @MainActor
    func testAFreshLinkTakesTheBestBelowAMissingQuality() async {
        let manager = DownloadManager.shared
        let original = manager.loadVideo
        defer { manager.loadVideo = original }
        let fresh = video(["360p": "https://fresh.example/360.mp4", "720p": "https://fresh.example/720.mp4"])
        manager.loadVideo = { _ in fresh }
        let quality = await manager.freshQuality(for: makeDownload(quality: "1080p", request: VideoRequest(params: [:], pageURL: nil)))
        XCTAssertEqual(quality?.name, "720p")
        XCTAssertEqual(quality?.url, "https://fresh.example/720.mp4")
    }

    func testAFreshLinkNeverPicksALockedQuality() {
        let both = video(["720p": "https://f/720.mp4", "1080p Ultra": "https://f/ultra.mp4"], premium: ["1080p Ultra"])
        XCTAssertEqual(DownloadManager.link(named: "1080p Ultra", in: both, hasPremium: false)?.name, "720p")
        XCTAssertEqual(DownloadManager.link(named: "1080p Ultra", in: both, hasPremium: true)?.name, "1080p Ultra")
    }

    @MainActor
    func testNoFreshLinkWithoutARequestOrAnAnswer() async {
        let manager = DownloadManager.shared
        let original = manager.loadVideo
        defer { manager.loadVideo = original }
        manager.loadVideo = { _ in self.video(["720p": "https://f/720.mp4"]) }
        let withoutRequest = await manager.freshQuality(for: makeDownload())
        XCTAssertNil(withoutRequest)
        manager.loadVideo = { _ in throw URLError(.notConnectedToInternet) }
        let failed = await manager.freshQuality(for: makeDownload(request: VideoRequest(params: [:], pageURL: nil)))
        XCTAssertNil(failed)
    }

    func testProgressReachesTheListAtMostTwiceASecond() {
        let manager = DownloadManager.shared
        let download = makeDownload(total: 100)
        manager.downloads.insert(download, at: 0)
        defer {
            manager.delete(download)
            drainMainQueue()
        }
        let task = idleTask(for: download.id)
        func deliver(_ written: Int64) {
            let delivered = DispatchSemaphore(value: 0)
            DispatchQueue.global().async {
                manager.urlSession(URLSession.shared, downloadTask: task, didWriteData: written, totalBytesWritten: written, totalBytesExpectedToWrite: 100)
                delivered.signal()
            }
            delivered.wait()
            drainMainQueue()
        }
        let twice = DispatchSemaphore(value: 0)
        DispatchQueue.global().async {
            manager.urlSession(URLSession.shared, downloadTask: task, didWriteData: 10, totalBytesWritten: 10, totalBytesExpectedToWrite: 100)
            manager.urlSession(URLSession.shared, downloadTask: task, didWriteData: 10, totalBytesWritten: 20, totalBytesExpectedToWrite: 100)
            twice.signal()
        }
        twice.wait()
        drainMainQueue()
        XCTAssertEqual(manager.downloads.first { $0.id == download.id }?.receivedBytes, 10)
        deliver(100)
        XCTAssertEqual(manager.downloads.first { $0.id == download.id }?.receivedBytes, 100)
    }

    func testPausingWhileTheLinkIsOnItsWayStopsIt() {
        let manager = DownloadManager.shared
        let download = makeDownload(state: .downloading)
        manager.downloads.insert(download, at: 0)
        defer {
            manager.delete(download)
            drainMainQueue()
        }
        manager.pause(download)
        drainMainQueue()
        XCTAssertEqual(manager.downloads.first { $0.id == download.id }?.state, .paused)
    }

    func testTheSheetFindsATitlesDownloadsOnAnyMirror() {
        let id = "https://b.example/films/x/205-name-latest.html"
        let sameTitle = makeDownload(title: "Other name", pageId: "https://a.example/films/x/205-name.html")
        XCTAssertTrue(DownloadParamsSheet.isDownload(sameTitle, of: id, named: "Name"))
        XCTAssertTrue(DownloadParamsSheet.isDownload(makeDownload(title: "Name"), of: id, named: "Name"))
        XCTAssertFalse(DownloadParamsSheet.isDownload(makeDownload(title: "Another"), of: id, named: "Name"))
    }

    func testADownloadUsesThePlayersProgressKey() {
        let id = "https://x.example/series/drama/46000-name.html"
        let acting = MovieVoiceActing(id: id, name: "Studio", translatorId: "56", isCamrip: "", isAds: "", isDirector: "",
                                      isSelected: true, isPremium: false, url: nil)
        let episode = MovieEpisode(id: "7", name: "7", isSelected: true, url: nil)
        let season = MovieSeason(id: "2", name: "2", episodes: [episode], isSelected: true, url: nil)
        let identity = DownloadParamsSheet.downloadIdentity(id: id, choice: PlaybackChoice(acting: acting, season: season, episode: episode))
        XCTAssertEqual(identity.progressKey, "https://x.example/series/drama/46000-name.html|56|2|7")
        XCTAssertEqual(identity.request.params, ["id": "46000", "translator_id": "56", "season": "2", "episode": "7", "action": "get_stream"])
        XCTAssertNil(identity.request.pageURL)
    }

    // MARK: - «Скачать сезон» (1.6.1)

    private let seriesPage = "https://a.example/series/drama/46000-name.html"

    private func seasonPlan(episodes: ClosedRange<Int> = 1...3) -> SeasonDownloadPlan {
        let acting = MovieVoiceActing(id: "", name: "Studio", translatorId: "56", isCamrip: "", isAds: "", isDirector: "",
                                      isSelected: true, isPremium: false, url: nil)
        let list = episodes.map { MovieEpisode(id: "\($0)", name: "Серия \($0)", isSelected: false, url: nil) }
        return SeasonDownloadPlan(voiceActing: acting, season: MovieSeason(id: "2", name: "Сезон 2", episodes: [], isSelected: true, url: nil),
                                  remaining: list, qualityName: "720p")
    }

    private func startSeason(_ plan: SeasonDownloadPlan, page: String? = nil) {
        DownloadManager.shared.startNextEpisode(of: plan, title: "Series", poster: "https://p/poster.jpg", destination: .app,
                                                pageId: page ?? seriesPage)
    }

    /// The test's downloads, newest first; the site never answers, so nothing is fetched.
    private func withOfflineSeason(_ body: (DownloadManager) throws -> Void) rethrows {
        let manager = DownloadManager.shared
        let original = manager.loadVideo
        let before = Set(manager.downloads.map(\.id))
        manager.loadVideo = { _ in throw URLError(.notConnectedToInternet) }
        defer {
            manager.loadVideo = original
            manager.downloads.filter { !before.contains($0.id) }.forEach(manager.delete)
            drainMainQueue()
        }
        try body(manager)
    }

    private func waitForState(_ state: DownloadState, of id: UUID, file: StaticString = #filePath, line: UInt = #line) {
        let manager = DownloadManager.shared
        let reached = expectation(for: NSPredicate { _, _ in manager.downloads.first { $0.id == id }?.state == state }, evaluatedWith: nil)
        wait(for: [reached], timeout: 5)
    }

    /// 1.6.1 asks for a link only when an episode's turn comes, and stops without a word when it doesn't get one. Here the
    /// episode stays in the list as failed, with the rest of the season, so «Продолжить» goes on.
    func testASeasonStartsWithItsFirstEpisodeAndKeepsTheRest() throws {
        try withOfflineSeason { manager in
            startSeason(seasonPlan())
            let first = try XCTUnwrap(manager.downloads.first)
            XCTAssertEqual(first.subtitle, "S2 E1 [Studio]")
            XCTAssertEqual(first.state, .downloading, "the link is on its way")
            XCTAssertEqual(first.request?.params, ["id": "46000", "translator_id": "56", "season": "2", "episode": "1", "action": "get_stream"])
            XCTAssertEqual(first.progressKey, seriesPage + "|56|2|1")
            XCTAssertEqual(first.seasonPlan?.remaining.map(\.id), ["2", "3"])
            waitForState(.failed, of: first.id)
            XCTAssertEqual(manager.downloads.first { $0.id == first.id }?.seasonPlan?.remaining.map(\.id), ["2", "3"])
        }
    }

    func testAFinishedEpisodeStartsTheNextOne() throws {
        try withOfflineSeason { manager in
            startSeason(seasonPlan())
            let first = try XCTUnwrap(manager.downloads.first)
            waitForState(.failed, of: first.id)
            let location = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
            try Data("video".utf8).write(to: location)
            let task = idleTask(for: first.id)
            let finished = expectation(description: "delegate returned")
            DispatchQueue.global().async {
                manager.urlSession(URLSession.shared, downloadTask: task, didFinishDownloadingTo: location)
                finished.fulfill()
            }
            wait(for: [finished], timeout: 5)
            drainMainQueue()
            XCTAssertEqual(manager.downloads.first { $0.id == first.id }?.state, .completed)
            XCTAssertNil(manager.downloads.first { $0.id == first.id }?.seasonPlan, "the rest goes on with the next episode")
            let second = try XCTUnwrap(manager.downloads.first)
            XCTAssertEqual(second.subtitle, "S2 E2 [Studio]")
            XCTAssertEqual(second.title, "Series")
            XCTAssertEqual(second.quality, "720p", "the quality picked for the season, not what the last episode had")
            XCTAssertEqual(second.seasonPlan?.remaining.map(\.id), ["3"])
            waitForState(.failed, of: second.id)
        }
    }

    func testASeasonSkipsEpisodesAlreadyInTheList() throws {
        try withOfflineSeason { manager in
            startSeason(seasonPlan(episodes: 1...1))
            let first = try XCTUnwrap(manager.downloads.first)
            XCTAssertNil(first.seasonPlan, "the last episode keeps no plan")
            waitForState(.failed, of: first.id)
            // The same title on another mirror.
            let mirror = "https://b.example/series/drama/46000-name-latest.html"
            XCTAssertEqual(manager.missingEpisodes(of: seasonPlan(), pageId: mirror).map(\.id), ["2", "3"])
            XCTAssertFalse(manager.canDownloadSeason(seasonPlan(episodes: 1...1), pageId: mirror), "nothing left to download")
            let count = manager.downloads.count
            startSeason(seasonPlan(episodes: 1...1), page: mirror)
            XCTAssertEqual(manager.downloads.count, count)
            XCTAssertEqual(manager.missingEpisodes(of: seasonPlan(), pageId: "https://a.example/series/drama/7-other.html").count, 3)
        }
    }

    /// The button stays in the open sheet, so a second tap would start a second chain beside the first.
    func testASeasonOnItsWayCannotBeStartedAgainUntilItFails() throws {
        try withOfflineSeason { manager in
            XCTAssertTrue(manager.canDownloadSeason(seasonPlan(), pageId: seriesPage))
            startSeason(seasonPlan())
            let first = try XCTUnwrap(manager.downloads.first)
            XCTAssertFalse(manager.canDownloadSeason(seasonPlan(), pageId: seriesPage))
            // The same title opened on another mirror, where the site marks another voice acting.
            let mirror = "https://b.example/series/drama/46000-name-latest.html"
            let again = SeasonDownloadPlan(voiceActing: MovieVoiceActing(id: mirror, name: "Studio", translatorId: "56", isCamrip: "", isAds: "",
                                                                         isDirector: "", isSelected: false, isPremium: false, url: nil),
                                           season: seasonPlan().season, remaining: seasonPlan().remaining, qualityName: "720p")
            XCTAssertFalse(manager.canDownloadSeason(again, pageId: mirror))
            waitForState(.failed, of: first.id)
            XCTAssertTrue(manager.canDownloadSeason(seasonPlan(), pageId: seriesPage), "the way past an episode without a link")
        }
    }

    /// One studio can stand in the list twice, with and without cuts; the flags tell them apart.
    func testAnotherVersionOfTheVoiceActingIsAnotherSeason() throws {
        try withOfflineSeason { manager in
            startSeason(seasonPlan(episodes: 1...1))
            waitForState(.failed, of: try XCTUnwrap(manager.downloads.first).id)
            var plan = seasonPlan(episodes: 1...1)
            plan = SeasonDownloadPlan(voiceActing: MovieVoiceActing(id: "", name: "Studio (18+)", translatorId: "56", isCamrip: "", isAds: "",
                                                                    isDirector: "1", isSelected: false, isPremium: false, url: nil),
                                      season: plan.season, remaining: plan.remaining, qualityName: plan.qualityName)
            XCTAssertEqual(manager.missingEpisodes(of: plan, pageId: seriesPage).count, 1)
        }
    }

    func testAnUnreadablePlanCostsTheSeasonNotTheFilm() throws {
        var json = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(makeDownload())) as? [String: Any])
        json["seasonPlan"] = ["voiceActing": "?"]
        let download = try JSONDecoder().decode(Download.self, from: JSONSerialization.data(withJSONObject: json))
        XCTAssertEqual(download.title, "Movie")
        XCTAssertNil(download.seasonPlan)
    }

    func testTheSeasonsRestSurvivesTheFile() throws {
        var download = makeDownload()
        download.seasonPlan = seasonPlan()
        let decoded = try JSONDecoder().decode(Download.self, from: JSONEncoder().encode(download))
        XCTAssertEqual(decoded.seasonPlan, seasonPlan())
        XCTAssertNil(try JSONDecoder().decode(Download.self, from: Data(storedJSON.utf8)).seasonPlan, "an entry saved before it")
    }

    // MARK: - PlaybackProgressStore

    func testProgressModelMatchesOriginalStore() throws {
        let container = PlaybackProgressStore.shared.container
        let entity = try XCTUnwrap(container.managedObjectModel.entitiesByName["PlaybackProgress"])
        XCTAssertEqual(entity.managedObjectClassName, "NSManagedObject")
        let attributes = entity.attributesByName
        XCTAssertEqual(Set(attributes.keys), ["key", "time", "updatedAt"])
        XCTAssertEqual(attributes["key"]?.attributeType, .stringAttributeType)
        XCTAssertEqual(attributes["time"]?.attributeType, .doubleAttributeType)
        XCTAssertEqual(attributes["time"]?.defaultValue as? Double, 0)
        XCTAssertEqual(attributes["updatedAt"]?.attributeType, .dateAttributeType)
        XCTAssertFalse(attributes.values.contains { $0.isOptional })
        let appSupport = Platform.applicationSupportDirectory
        // The store actually loaded (load errors are only printed).
        let loaded = try XCTUnwrap(container.persistentStoreCoordinator.persistentStores.first)
        XCTAssertEqual(loaded.type, NSSQLiteStoreType)
        XCTAssertEqual(loaded.url, appSupport.appendingPathComponent("PlaybackProgress.sqlite"))
    }

    func testProgressSaveLoadRoundTrip() {
        let store = PlaybackProgressStore.shared
        let context = store.container.viewContext
        let key = "test|\(UUID().uuidString)"
        defer { deleteTestProgress() }
        XCTAssertNil(store.time(forKey: key))
        store.save(time: 42.5, forKey: key)
        context.reset() // drop pending changes: the read must come from PlaybackProgress.sqlite
        XCTAssertEqual(store.time(forKey: key), 42.5)
        store.save(time: 50, forKey: key)
        context.reset()
        XCTAssertEqual(store.time(forKey: key), 50)
    }

    // MARK: - Helpers

    private func fixtureURL(_ name: String) -> URL {
        URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("Fixtures/" + name)
    }

    /// Removes every `test|…` progress row, including rows left in the host app's store by earlier runs.
    private func deleteTestProgress() {
        let context = PlaybackProgressStore.shared.container.viewContext
        let request = NSFetchRequest<NSManagedObject>(entityName: "PlaybackProgress")
        request.predicate = NSPredicate(format: "key BEGINSWITH %@", "test|")
        (try? context.fetch(request))?.forEach(context.delete)
        try? context.save()
    }

    /// Runs every block already queued on main.
    private func drainMainQueue() {
        let drained = expectation(description: "main queue drained")
        DispatchQueue.main.async { drained.fulfill() }
        wait(for: [drained], timeout: 5)
    }

    /// A task that is never resumed; like the real ones it carries the download id.
    private func idleTask(for id: UUID) -> URLSessionDownloadTask {
        let task = URLSession.shared.downloadTask(with: URL(string: "https://example.invalid/movie.mp4")!)
        task.taskDescription = id.uuidString
        return task
    }

    /// `contents` as downloads.json in a fresh temporary folder, removed after the test.
    private func metadataFile(_ contents: String) throws -> URL {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: folder) }
        let url = folder.appendingPathComponent("downloads.json")
        try Data(contents.utf8).write(to: url)
        return url
    }

    private func makeDownload(title: String = "Movie", subtitle: String = "S1E2", quality: String = "720p",
                              state: DownloadState = .downloading, destination: DownloadDestination = .app,
                              received: Int64 = 0, total: Int64 = 0,
                              pageId: String? = nil, progressKey: String? = nil, request: VideoRequest? = nil) -> Download {
        let id = UUID()
        return Download(id: id, title: title, subtitle: subtitle, poster: "https://p/poster.jpg", quality: quality,
                        sourceURL: "https://x/y.mp4", fileName: id.uuidString + ".mp4", state: state,
                        createdAt: Date(timeIntervalSinceReferenceDate: 1000), destination: destination,
                        receivedBytes: received, totalBytes: total, pageId: pageId, progressKey: progressKey, request: request)
    }

    private func video(_ links: [String: String], premium: Set<String> = []) -> MovieVideo {
        MovieVideo(name: "", _360p: links["360p"], _480p: nil, _720p: links["720p"], _1080p: nil,
                   _1080pUltra: links["1080p Ultra"], _1440p: nil, _2160p: nil, subtitles: nil, position: 0,
                   premiumQualities: premium)
    }
}

private actor ActorBox<T: Sendable> {
    private(set) var value: T?
    func set(_ new: T) { value = new }
}
