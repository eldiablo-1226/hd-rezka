import SwiftUI
import Alamofire

/// The movie or series page, on the iPhone and the iPad. improvement (Details redesign, contract «Два режима одной
/// страницы»): a header of facts over two halves, «Смотреть» and «О фильме» (DetailsPanels.swift), one at a time under
/// a pinned segment in a compact width and side by side in a regular one, with the system navigation bar. 1.6.0 had a
/// blurred hero with a white Play and glass buttons on the phone, and a separate poster-and-icons page on the iPad.
struct DetailsViewComponent: View {
    var id: String
    /// improvement: «Продолжить» (Home's row, «Досмотреть») opens the page on its «Смотреть» half. Playback starts
    /// only from that half's button: a quality sheet popping up over a page just opened was a surprise.
    var opensOnWatch = false
    /// The card that opened the page, shown while it loads (nil for deep links and the continue row).
    var preview: MovieSimple? = nil
    /// critique r3: the «Обновления сериалов» row's episode and voice acting, the page's first choice.
    var target: EpisodeTarget? = nil
    @EnvironmentObject var detailsNetwork: MovieDetailsParser
    @AppStorage("mirror") var settingStore: String = DefaultSettings.mirror
    @AppStorage("remoteVersion") var remoteVersion: String = ""
    @AppStorage("hasPremium") var hasPremium: String = ""
    @AppStorage("preferOriginalTitle") var preferOriginalTitle: Bool = false
    @State var bookmarks: [Bookmark: Bool] = [:]
    /// improvement: the page's marks are taken once; 1.6.0 reset them to the loaded page on every appearance, so after
    /// a visit to a cast member the button said «В закладки» again and the next tap removed the film on the site.
    @State var bookmarksLoaded = false
    /// improvement: the trailer is asked for once per page; `.task` ran on every return to the page (from a person, a
    /// list) and posted gettrailervideo.php again each time. A failed request is asked again on the next return.
    @State private var trailerRequested = false
    @State var isPresentedScheduleSheet = false
    @State var isPresentedDownloadSheet = false
    @State var isPresentedBookmarksSheet = false
    @State var isPresentedPersonInfoView = false
    @State var isPresentedList = false
    @State var video: String = ""
    @State var coverData: CoverData? = nil
    /// When the player last opened: its saves since then name the episode it ended on.
    @State private var playerOpenedAt: Date? = nil
    /// When the player last closed, until the next save: the player writes its last position as it closes, after the
    /// page is back (DetailsWatchPanel), so the page follows a save made after the close too, once.
    @State private var playerClosedAt: Date? = nil
    @State var trailer: String? = nil
    @State var personId: String = ""
    @State var listData = MovieList(id: "", name: "", moviePosition: 0)
    @State var loadFailure: PageLoadFailure? = nil
    /// improvement (critique r1): bumped by «Повторить» under the slow-site notice; an answer to an earlier attempt is
    /// dropped.
    @State var loadAttempt = 0
    #if os(macOS)
    /// The window's actions: a poster's right-click asks this page to play, bookmark or download.
    @Environment(\.windowActions) private var windowActions
    /// The Mac's play: the choice and, from «Смотреть ▾», its quality, carried by the sheet's item so the sheet reads
    /// them as they were asked.
    struct MacPlay: Identifiable {
        let choice: PlaybackChoice
        let quality: String?
        let id = UUID()
    }

    @State private var macPlay: MacPlay? = nil
    #else
    /// improvement: one-tap playback (QuickPlaySheet).
    @State var quickPlay: PlaybackChoice? = nil
    #endif
    /// The half a compact width shows, picked once per page by DetailsMode.initial.
    @State var mode: DetailsMode? = nil
    /// The title moves into the navigation bar once the header has scrolled away.
    @State var isTitleInBar = false
    /// The segment is pinned under the bar and the page slides under it: its ground shows.
    @State private var isSegmentPinned = false
    @StateObject var selection = PlaybackSelection()
    @Environment(\.horizontalSizeClass) var sizeClass
    @Environment(\.accessibilityReduceMotion) var reduceMotion

    private static let scrollSpace = "detailsPage"

    // 0x1000431c0: a spinner that loads the page, then the first parsed movie.
    var body: some View {
        if let detail = detailsNetwork.movieDetailed.first {
            page(detail)
                .navigationDestination(isPresented: $isPresentedPersonInfoView) {
                    PersonView(id: personId, isPresentedMoreSheet: .constant(false))
                }
                .navigationDestination(isPresented: $isPresentedList) {
                    MovieListView(id: listData.id, name: listData.name, movieId: id, isPresentedMoreSheet: .constant(false))
                }
                .onAppear { pageDidLoad(detail) }
                .task(priority: .userInitiated) { loadTrailer() }
        } else if let loadFailure {
            // Back to the orb, whose onAppear loads the page again; the system bar has the way back.
            PageLoadFailedView(failure: loadFailure) { self.loadFailure = nil }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .micaBackground()
                #if os(macOS)
                .onAppear { dropPendingFilm() }
                #endif
        } else {
            DetailsLoadingView(preview: preview, glowAnchor: glowAnchor, retry: { loadAttempt += 1 })
                .onAppear {
                    loadPage()
                }
                #if os(macOS)
                // Left before it loaded; «Повторить» swaps this view too, but the same page goes on waiting.
                .onDisappear { [attempt = loadAttempt] in
                    if attempt == loadAttempt, detailsNetwork.movieDetailed.isEmpty { dropPendingFilm() }
                }
                #endif
                // A new attempt is a new wait: onAppear asks again, and the notice and its timer start over.
                .id(loadAttempt)
        }
    }

    /// The original title when that setting is on and the page has one.
    static func title(_ detail: MovieDetailed, preferOriginal: Bool) -> String {
        preferOriginal ? detail.nameOriginal ?? detail.nameRussian : detail.nameRussian
    }

    static func canPlay(_ detail: MovieDetailed) -> Bool {
        !detail.comingSoon && detail.availability == .AVAILABLE_ON_REZKA
    }

    /// improvement: a 2xx answer without the movie block or its title is not a movie page; `parseMovieDetails` would
    /// throw on it too, this only skips the two attempts.
    static func isMoviePage(_ html: String) -> Bool {
        html.contains("b-content__main") && html.contains("b-post__title")
    }

    /// improvement: `id` is the absolute page URL with the host of the mirror it was listed on (ijobs.app for hdr://
    /// links); the page is requested from the current mirror, so a retry after a mirror change reaches the new one.
    static func pageURL(_ id: String, mirror: String) -> String {
        guard var components = URLComponents(string: id), components.host != nil else { return id }
        components.host = mirror
        return components.string ?? id
    }

    static func isBookmarked(_ bookmarks: [Bookmark: Bool]) -> Bool {
        bookmarks.values.contains(true)
    }

    // MARK: Network

    /// closure #2 in body.getter (0x10004f004): the movie page itself (`id` is its full URL), only the app headers.
    private func loadPage() {
        let attempt = loadAttempt
        siteSession.request(Self.pageURL(id, mirror: settingStore), method: .get, headers: ["X-Hdrezka-Ios-App": "1", "X-Hdrezka-Ios-App-Version": remoteVersion])
            .responseString { response in
                Task { @MainActor in
                    guard attempt == loadAttempt else { return }
                    // improvement: no body, a non-2xx answer or a page without the movie block end in the retry state
                    // instead of the endless spinner (a blocked mirror often answers 200 with its own page).
                    guard let html = response.value, (200..<300).contains(response.response?.statusCode ?? 0),
                          Self.isMoviePage(html) else {
                        loadFailure = Network.listingFailure(html: response.value, error: response.error, statusCode: response.response?.statusCode)
                        return
                    }
                    // improvement: a movie page the parser can't read says so, without blaming the mirror.
                    if (try? detailsNetwork.parseMovieDetails(html: html, movieId: id)) == nil,
                       (try? detailsNetwork.parseMovieDetails(html: html, movieId: id)) == nil {
                        loadFailure = .unparsable
                    }
                }
            }
    }

    /// closure #6 in closure #1 (0x10004e7e0): the YouTube id of the trailer, if the site has one.
    private func loadTrailer() {
        guard !trailerRequested else { return }
        trailerRequested = true
        siteSession.request("https://\(settingStore)/engine/ajax/gettrailervideo.php", method: .post,
                   parameters: ["id": id.getMovieId()], encoder: URLEncodedFormParameterEncoder.default,
                   headers: ["X-Hdrezka-Ios-App": "1", "X-Hdrezka-Ios-App-Version": remoteVersion])
            .responseString { response in
                if case .success(let value) = response.result {
                    DispatchQueue.main.async {
                        trailer = try? detailsNetwork.parseTrailerId(response: value)
                    }
                } else {
                    DispatchQueue.main.async { trailerRequested = false }
                }
            }
    }

    // MARK: Page

    private func page(_ detail: MovieDetailed) -> some View {
        let title = Self.title(detail, preferOriginal: preferOriginalTitle)
        return GeometryReader { proxy in
            ScrollView(.vertical) {
                Group {
                    if sizeClass == .regular {
                        sideBySide(detail, title: title, width: proxy.size.width)
                    } else {
                        segmented(detail, title: title)
                    }
                }
                // Nothing inside may widen the page past the screen (a one-line chip at a large text size did).
                .frame(width: proxy.size.width)
                // The card's poster while there is one: the glow the page zoomed in with stays the same.
                .background(alignment: .top) {
                    PosterGlow(poster: preview?.poster ?? detail.poster, anchor: glowAnchor, scrollSpace: Self.scrollSpace)
                }
            }
            .coordinateSpace(name: Self.scrollSpace)
            .micaBackground()
            // Only the compact page has the segment: a width turned regular while it was pinned leaves the flag behind.
            .barEdgeEffectHidden(isSegmentPinned && sizeClass != .regular)
        }
        // A regular width (iPad) keeps the bar's centre for its tab bar: a title there would get a row of its own. The
        // Mac's tabs are its sidebar, so the window is titled with the page, as Music and the TV app title theirs.
        .navigationTitle(sizeClass == .regular && Platform.idiom != .mac ? "" : title)
        .inlineNavigationTitle()
        .toolbar {
            if sizeClass != .regular {
                ToolbarItem(placement: .principal) {
                    Text(title)
                        .font(.headline)
                        .lineLimit(1)
                        .opacity(isTitleInBar ? 1 : 0)
                        .accessibilityHidden(!isTitleInBar)
                }
            }
            ToolbarItem(placement: .trailingAction) {
                ShareButton(filmId: id)
            }
        }
        #if os(macOS)
        // The Mac plays in this sheet (QuickPlaySheet); closing it ends the film.
        .sheet(item: $macPlay, onDismiss: playbackEnded) { play in
            QuickPlaySheet(id: id, choice: play.choice, video: $video, coverData: $coverData, title: title,
                           poster: detail.hPoster, qualityOverride: play.quality, seasons: selection.seasons)
                .environmentObject(MovieDetailsService())
        }
        #else
        .sheet(item: $quickPlay) { choice in
            QuickPlaySheet(id: id, choice: choice, video: $video, coverData: $coverData, seasons: selection.seasons)
                .environmentObject(MovieDetailsService())
        }
        #endif
        .sheet(isPresented: $isPresentedDownloadSheet) {
            // improvement: the seasons of the voice acting the page has chosen; the marked one's seasons came with another
            // voice acting's choice, and a season that voice acting lacks could be picked.
            // (Without a choice the sheet starts on the marked voice acting, whose seasons are the page's.)
            DownloadParamsSheet(id: id, name: title, poster: detail.hPoster, voiceActing: detail.voiceActing,
                                seasons: selection.choice == nil ? detail.seasons : selection.seasons, initial: selection.choice)
                .environmentObject(MovieDetailsService())
                // improvement: half height first; the sheet's four pickers and its button fit there.
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
                .acrylicSheetBackground()
                // «Закрыть»: the sheet stays open over the downloads it started, where «Отмена» would read as stopping one.
                // Four pickers, the button and the copy row, with room for the rows of what it starts.
                .macSheet(exit: "key_close", height: 460)
        }
        .sheet(isPresented: $isPresentedBookmarksSheet) {
            BookmarksSelectionListViewComponent(bookmarks: $bookmarks, filmId: id, title: title, onSignedIn: reloadAfterSignIn)
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
                .acrylicSheetBackground()
                // About ten categories before the list scrolls; at 580 two of them sat over 430 pt of nothing.
                .macSheet(exit: nil, height: 400)
        }
        .sheet(isPresented: $isPresentedScheduleSheet) {
            scheduleSheet(detail)
                .acrylicSheetBackground()
                .macSheet(exit: nil)
        }
        .onReceive(PlaybackProgressStore.shared.objectWillChange) {
            // Only saves made after the close: another title's player (a page pushed over this one) saves nothing here.
            guard let closed = playerClosedAt, coverData == nil else { return }
            playerClosedAt = nil
            followPlayer(since: closed)
        }
        #if os(macOS)
        .onChange(of: coverData?.id) { _, started in
            if started != nil { playerOpenedAt = Date() }
        }
        #else
        .playerCover(item: $coverData, onDismiss: {
            followPlayer()
            playerClosedAt = Date()
        }) { data in
            PlayerViewComponent(url: data.body, subtitles: data.subtitles, name: title,
                                voiceActing: data.actingName, poster: detail.hPoster,
                                progressKey: data.progressKey, autoplay: data.autoplay, localFileURL: nil,
                                source: data.source, onClose: { coverData = nil },
                                defaultSubtitle: data.defaultSubtitle)
                .modifier(PlayerSafeArea())
                .persistentSystemOverlays(.hidden)
                .onAppear { playerOpenedAt = Date() }
        }
        #endif
    }

    /// Compact width: the header, then one half under a segment that stays pinned below the navigation bar.
    private func segmented(_ detail: MovieDetailed, title: String) -> some View {
        LazyVStack(alignment: .leading, spacing: 0, pinnedViews: [.sectionHeaders]) {
            header(detail, title: title, isRegular: false)
                .padding(.horizontal)
                .padding(.top, DesignTokens.space8)
                .padding(.bottom, DesignTokens.space16)
            Section {
                Group {
                    switch mode ?? .about {
                    case .watch:
                        watchPanel(detail)
                            .padding(.horizontal)
                    case .about:
                        aboutPanel(detail)
                    }
                }
                .transition(.opacity)
                .padding(.top, DesignTokens.space16)
                .padding(.bottom, DesignTokens.space24 * 2)
            } header: {
                modePicker(isSeries: PlaybackChoice.isSeries(detail))
            }
        }
    }

    /// Regular width: the header across, then «Смотреть» beside «О фильме».
    private func sideBySide(_ detail: MovieDetailed, title: String, width: CGFloat) -> some View {
        #if os(macOS)
        // improvement: on the Mac the header heads the left column, over «Смотреть», and «О фильме» starts at the top
        // beside it. Across the window the header left its top right empty, a quarter of the first screen.
        HStack(alignment: .top, spacing: DesignTokens.space24 + DesignTokens.space8) {
            VStack(alignment: .leading, spacing: DesignTokens.space24 + DesignTokens.space8) {
                header(detail, title: title, isRegular: true)
                watchPanel(detail)
            }
            .frame(width: min(420, max(320, width * 0.4)))
            aboutPanel(detail)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.leading, 28)
        .padding(.trailing, 12)
        .padding(.vertical, DesignTokens.space24)
        #else
        VStack(alignment: .leading, spacing: DesignTokens.space24 + DesignTokens.space8) {
            header(detail, title: title, isRegular: true)
                .padding(.horizontal, 28)
            HStack(alignment: .top, spacing: DesignTokens.space24 + DesignTokens.space8) {
                watchPanel(detail)
                    .frame(width: min(420, max(320, width * 0.4)))
                // Its sections pad themselves, so their rows can scroll to the edge.
                aboutPanel(detail)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.leading, 28)
            .padding(.trailing, 12)
        }
        .padding(.vertical, DesignTokens.space24)
        #endif
    }

    /// The middle of the header's poster, where the page's glow is brightest: 180 pt wide at 28, 24 on a regular width,
    /// 96 pt at 16, 8 on a phone (DetailsHeaderBlock.posterWidth; near enough at other text sizes for a soft glow).
    private var glowAnchor: CGPoint {
        sizeClass == .regular
            ? CGPoint(x: 28 + 90, y: DesignTokens.space24 + 135)
            : CGPoint(x: DesignTokens.space16 + 48, y: DesignTokens.space8 + 72)
    }

    private func header(_ detail: MovieDetailed, title: String, isRegular: Bool) -> some View {
        DetailsHeaderBlock(detail: detail, title: title, isRegular: isRegular)
            .onGeometryChange(for: Bool.self) { proxy in
                proxy.frame(in: .named(Self.scrollSpace)).maxY < 48
            } action: { scrolledAway in
                isTitleInBar = scrolledAway
            }
    }

    private func modePicker(isSeries: Bool) -> some View {
        Picker("key_mode_picker", selection: Binding(get: { mode ?? .about }, set: { newMode in
            withAnimation(DesignTokens.Motion.animation(DesignTokens.Motion.snappy, reduceMotion: reduceMotion)) { mode = newMode }
        })) {
            Text(DetailsMode.watch.title(isSeries: isSeries)).tag(DetailsMode.watch)
            Text(DetailsMode.about.title(isSeries: isSeries)).tag(DetailsMode.about)
        }
        .pickerStyle(.segmented)
        .haptic(DesignTokens.Haptics.choice, trigger: mode, condition: DesignTokens.Haptics.isNewChoice)
        .padding(.horizontal)
        .padding(.vertical, DesignTokens.space8)
        // improvement (Fluent): pinned below the bar with the page sliding under it, the segment lies on one pane of thin
        // acrylic with the bar (BarAcrylic); at rest it lies on the page's glow with no band across it. The pane comes and
        // goes at once, in the frame the system's edge under the bar goes and comes: faded in, it left the header sharp
        // under the bar for a moment, and faded out it slid down over the header.
        .background { BarAcrylic().opacity(isSegmentPinned ? 1 : 0) }
        .onGeometryChange(for: Bool.self) { proxy in
            proxy.frame(in: .named(Self.scrollSpace)).minY < 1
        } action: { pinned in
            isSegmentPinned = pinned
        }
    }

    private func watchPanel(_ detail: MovieDetailed) -> some View {
        #if os(macOS)
        DetailsWatchPanel(detail: detail, selection: selection, resumeSeconds: resumeSeconds,
                          isBookmarked: Self.isBookmarked(bookmarks), play: { macPlay = MacPlay(choice: $0, quality: nil) },
                          download: { isPresentedDownloadSheet = true }, bookmark: { isPresentedBookmarksSheet = true },
                          playIn: { macPlay = MacPlay(choice: $0, quality: $1) })
        #else
        DetailsWatchPanel(detail: detail, selection: selection, resumeSeconds: resumeSeconds,
                          isBookmarked: Self.isBookmarked(bookmarks), play: { quickPlay = $0 },
                          download: { isPresentedDownloadSheet = true }, bookmark: { isPresentedBookmarksSheet = true })
        #endif
    }

    private func aboutPanel(_ detail: MovieDetailed) -> some View {
        DetailsAboutPanel(filmId: id, detail: detail, trailer: trailer, openPerson: openPerson, openList: openList,
                          openSchedule: { isPresentedScheduleSheet = true })
    }

    // MARK: Actions

    private func pageDidLoad(_ detail: MovieDetailed) {
        if !bookmarksLoaded {
            bookmarks = detail.bookmarks
            bookmarksLoaded = true
        }
        PosterCache.shared.store(detail.poster, for: id)
        let initial = PlaybackChoice.default(for: detail, hasPremium: !hasPremium.isEmpty)
        selection.configure(actings: detail.voiceActing, seasons: detail.seasons, initial: initial) { [id] acting in
            try await MovieDetailsService().getSeriesSeasons(movieId: id, voiceActing: acting)
        }
        #if os(macOS)
        if let request = windowActions?.pendingFilm, request.id == id {
            windowActions?.pendingFilm = nil
            if request.isFresh { perform(request.action, choice: initial, detail: detail) }
        }
        #endif
        if mode == nil {
            // Once per page, like the half: back from a person, the user's own choice stays.
            if let target { selection.open(target) }
            // Progress on this device, or the account's «Досмотреть» (the site's own `active` voice acting is set on
            // guest pages too, so it can't tell a watched title from a new one).
            let isWatching = PlaybackProgressStore.shared.hasProgress(forTitle: id) || ContinueWatchingCache.contains(id)
            mode = DetailsMode.initial(canPlay: Self.canPlay(detail), opensOnWatch: opensOnWatch, hasProgress: isWatching)
        }
    }

    #if os(macOS)
    /// A right-click's request for this film, when its page failed or was left before loading: opening the film later
    /// mustn't act on it then.
    private func dropPendingFilm() {
        if windowActions?.pendingFilm?.id == id { windowActions?.pendingFilm = nil }
    }

    /// The one sheet closed: the page follows what the player saved, as after the iPhone's full-screen player.
    private func playbackEnded() {
        guard coverData != nil else { return }
        coverData = nil
        followPlayer()
        playerClosedAt = Date()
    }

    /// A poster's right-click: «Смотреть» plays what the page's button would; «В закладки…» and «Скачать…» open their
    /// sheets. What the page can't do (a film that can't be played or downloaded) is left alone.
    private func perform(_ action: FilmAction, choice: PlaybackChoice?, detail: MovieDetailed) {
        switch action {
        case .watch:
            if Self.canPlay(detail), let choice { macPlay = MacPlay(choice: choice, quality: nil) }
        case .bookmark:
            isPresentedBookmarksSheet = true
        case .download:
            if !detail.comingSoon && detail.availability == .AVAILABLE_ON_REZKA { isPresentedDownloadSheet = true }
        }
    }
    #endif

    /// After a sign-in from the bookmark sheet: the page again, now with the account's categories, voice acting and
    /// episode (`reset`: the guest's choice stayed on «Смотреть»).
    private func reloadAfterSignIn() {
        isPresentedBookmarksSheet = false
        bookmarksLoaded = false
        selection.reset()
        detailsNetwork.movieDetailed.removeAll()
    }

    /// improvement: autoplay moves on inside the player; when it closes, «Смотреть» moves to the episode it saved last.
    /// 1.6.0 kept the episode it started with, whose position autoplay had set back to 0. Nothing saved since it opened
    /// (a stream that never started) leaves the choice as it was.
    private func followPlayer(since start: Date? = nil) {
        guard let since = start ?? playerOpenedAt, selection.isSeries, let acting = selection.acting,
              let last = PlaybackProgressStore.shared.latestEpisode(forTitle: id, translatorId: acting.translatorId,
                                                                    since: since) else { return }
        selection.open(EpisodeTarget(season: last.season, episode: last.episode, voice: nil))
    }

    private func resumeSeconds(_ choice: PlaybackChoice) -> Double? {
        PlaybackProgressStore.shared.time(forKey: QualitySelectionSheet.progressKey(
            id: id, acting: choice.acting, season: choice.season, episode: choice.episode))
    }

    private func openPerson(_ person: PersonSimple) {
        personId = person.id
        isPresentedPersonInfoView = true
    }

    private func openList(_ list: MovieList) {
        listData = list
        isPresentedList = true
    }

    // closure #2 in closure #2 in closure #1 (0x10004d2d8): the whole schedule.
    @ViewBuilder
    private func scheduleSheet(_ detail: MovieDetailed) -> some View {
        if let schedule = detail.schedule {
            NavigationStack {
                ScrollView(.vertical) {
                    VStack(alignment: .leading) {
                        ForEach(schedule) { group in
                            Text(group.name)
                                .font(.title3.bold())
                                .padding(.vertical, 10)
                            ForEach(group.items) { item in
                                SeasonRowView(title: item.title, russianEpisodeName: item.russianEpisodeName, releaseDate: item.releaseDate)
                            }
                        }
                    }
                    .padding()
                }
                .navigationTitle("schedule")
                .inlineNavigationTitle()
                .toolbar {
                    // improvement: buttons instead of onTapGesture on a bare image (VoiceOver, ≥44pt hit area).
                    ToolbarItem(placement: .sheetDone) {
                        Button("done") {
                            isPresentedScheduleSheet = false
                        }
                    }
                }
            }
            .presentationDragIndicator(.visible)
        }
    }
}

/// improvement: while the page loads, the card that was tapped stays in view: its poster and title sit where the page's
/// header will be, over the loading orb in the middle of the space left. 1.6.0 showed a spinner at a fixed 0.5 on a blank
/// page. Without a card (a deep link, the continue row) only the orb shows, in the middle of the screen.
private struct DetailsLoadingView: View {
    var preview: MovieSimple?
    /// Where the page's poster will be: the card's glow starts there, still (the loaded page's glow takes over).
    var glowAnchor: CGPoint
    var retry: () -> Void
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let isRegular = sizeClass == .regular
        VStack(alignment: .leading, spacing: DesignTokens.space24) {
            if let preview {
                header(preview, isRegular: isRegular)
                    .padding(.horizontal, isRegular ? 28 : DesignTokens.space16)
            }
            VStack(spacing: DesignTokens.space8) {
                LoadingOrb()
                SlowLoadNotice(retry: retry)
            }
            .padding(.horizontal, DesignTokens.space16)
            // All the height under the header (the whole screen without a card), with the orb in its middle.
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .padding(.top, isRegular ? DesignTokens.space24 : DesignTokens.space8)
        .background(alignment: .top) {
            if let preview { PosterGlow(poster: preview.poster, anchor: glowAnchor) }
        }
        .micaBackground()
    }

    /// The loaded page's header (DetailsHeaderBlock) with what the card knows: poster, title and «год, страна, жанр».
    private func header(_ preview: MovieSimple, isRegular: Bool) -> some View {
        let posterWidth = DetailsHeaderBlock.posterWidth(typeSize, isRegular: isRegular)
        let layout = DetailsHeaderBlock.layout(typeSize)
        return layout {
            WatchLaterPoster(url: preview.poster, width: posterWidth)
            VStack(alignment: .leading, spacing: DesignTokens.space4) {
                Text(preview.name)
                    .font(isRegular ? .largeTitle.bold() : .title2.bold())
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)
                if DetailsHeaderBlock.factsPlacement(typeSize, isRegular: isRegular) != .about {
                    Text(preview.details)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}
