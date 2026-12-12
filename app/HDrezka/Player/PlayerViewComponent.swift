import SwiftUI
import AVKit
import MediaPlayer

#if os(iOS)
/// The iOS player: AVPlayerViewController. The Mac's is in PlayerViewComponentMac.swift; both share the Coordinator.
struct PlayerViewComponent: UIViewControllerRepresentable {
    var url: String
    var subtitles: [MovieSubtitles]
    var name: String
    var voiceActing: String
    var poster: String
    var progressKey: String?
    var autoplay: AutoplayContext?
    var localFileURL: URL?
    var source: PlaybackSource? = nil
    var onClose: (() -> Void)? = nil
    /// The site's default subtitle language for this video (`MovieVideo.defaultSubtitle`).
    var defaultSubtitle: String? = nil

    func makeCoordinator() -> Coordinator {
        Coordinator(progressKey: progressKey, name: name, subtitle: voiceActing, poster: poster, autoplay: autoplay,
                    source: source, onClose: onClose,
                    subtitleLanguage: Self.subtitleToSelect(subtitles: subtitles, siteDefault: defaultSubtitle))
    }

    func makeUIViewController(context: Context) -> AVPlayerViewController {
        let player = makePlayer()
        let controller = AVPlayerViewController()
        controller.player = player

        controller.allowsPictureInPicturePlayback = true
        controller.canStartPictureInPictureAutomaticallyFromInline = true
        controller.updatesNowPlayingInfoCenter = false
        controller.exitsFullScreenWhenPlaybackEnds = autoplay?.followingEpisode == nil
        controller.delegate = context.coordinator

        do {
            try AVAudioSession.sharedInstance().setCategory(.playback)
            try AVAudioSession.sharedInstance().setActive(true)
        } catch {
            print("Error initializing audio: \(error)")
        }
        context.coordinator.attach(player: player, host: controller)
        PlayerOrientation.lock()
        player.play()
        return controller
    }

    func updateUIViewController(_ uiViewController: AVPlayerViewController, context: Context) {}

    static func dismantleUIViewController(_ uiViewController: AVPlayerViewController, coordinator: Coordinator) {
        coordinator.persistAndDetach()
        PlayerOrientation.unlock()
    }
}

extension AVPlayerViewController: PlayerHost {
    func setExitsFullScreenWhenPlaybackEnds(_ exits: Bool) {
        exitsFullScreenWhenPlaybackEnds = exits
    }

    @discardableResult
    func presentPlaybackFailure(title: String, retry: (() -> Void)?, close: @escaping () -> Void) -> Bool {
        guard UIApplication.shared.applicationState != .background,
              var top = viewIfLoaded?.window?.windowScene?.keyWindow?.rootViewController else { return false }
        while let next = top.presentedViewController { top = next }
        if top is UIAlertController { return true }  // one is already up
        let alert = UIAlertController(title: title, message: nil, preferredStyle: .alert)
        if let retry { alert.addAction(UIAlertAction(title: String(localized: "key_retry"), style: .default) { _ in retry() }) }
        alert.addAction(UIAlertAction(title: String(localized: "key_close"), style: .cancel) { _ in close() })
        top.present(alert, animated: true)
        return true
    }
}

extension PlayerViewComponent.Coordinator: AVPlayerViewControllerDelegate {
    func playerViewControllerWillStartPictureInPicture(_ playerViewController: AVPlayerViewController) {
        isPictureInPictureActive = true
    }

    func playerViewControllerDidStopPictureInPicture(_ playerViewController: AVPlayerViewController) {
        isPictureInPictureActive = false
        presentPendingFailure()
    }
}
#endif

/// improvement: what the shared Coordinator needs from the platform's player view (AVPlayerViewController on iOS,
/// AVPlayerView on the Mac).
protocol PlayerHost: AnyObject {
    var player: AVPlayer? { get set }
    /// Whether the player leaves full screen when the item ends; false while another episode follows.
    func setExitsFullScreenWhenPlaybackEnds(_ exits: Bool)
    /// improvement: the stream could not play. `title` is the alert's text. `retry` is nil when nothing can be asked again (a downloaded file).
    /// false when nothing could show the alert now (no window: Picture in Picture, the app in the background).
    @discardableResult
    func presentPlaybackFailure(title: String, retry: (() -> Void)?, close: @escaping () -> Void) -> Bool
}

extension PlayerViewComponent {
    /// The file's player, or the stream's with its subtitles, tagged with the title, voice acting and poster.
    func makePlayer() -> AVPlayer {
        let player: AVPlayer
        if let localFileURL {
            player = AVPlayer(playerItem: AVPlayerItem(url: localFileURL))
            player.preventsDisplaySleepDuringVideoPlayback = true
        } else {
            player = CustomAVPlayer(m3u8: URL(string: "\(url):hls:manifest.m3u8")!, subtitles: subtitles,
                                  selected: Self.subtitleToSelect(subtitles: subtitles, siteDefault: defaultSubtitle))!
        }

        // The title, voice acting and poster the system's player shows; AVPlayerItem has no external metadata on the Mac.
        #if os(iOS)
        let titleItem = AVMutableMetadataItem()
        titleItem.identifier = .commonIdentifierTitle
        titleItem.value = name as NSString
        titleItem.extendedLanguageTag = "und"
        let subtitleItem = AVMutableMetadataItem()
        subtitleItem.identifier = .iTunesMetadataTrackSubTitle
        subtitleItem.value = voiceActing as NSString
        let artworkItem = AVMutableMetadataItem()
        setupArtworkMetadata(artworkItem)
        player.currentItem?.externalMetadata = [titleItem, subtitleItem, artworkItem]
        #endif
        player.currentItem?.isAudioSpatializationAllowed = false
        return player
    }

    /// The subtitle language to turn on: the viewer's last pick ("" when they turned subtitles off), else the site's
    /// default for this title, mapped to the playlist's tags (the site's "ua" is "uk" there); nil leaves them off.
    nonisolated static func subtitleLanguage(available: [String], remembered: String?, siteDefault: String?) -> String? {
        if let remembered { return remembered.isEmpty ? nil : (available.contains(remembered) ? remembered : nil) }
        guard let siteDefault else { return nil }
        let tag = siteDefault == "ua" ? "uk" : siteDefault
        return available.contains(tag) ? tag : nil
    }

    /// Prototype, off until the owner sets `rememberSubtitles`: `subtitleLanguage` over this video's tracks and the stored pick.
    nonisolated static func subtitleToSelect(subtitles: [MovieSubtitles], siteDefault: String?) -> String? {
        guard UserDefaults.standard.bool(forKey: "rememberSubtitles") else { return nil }
        return subtitleLanguage(available: subtitles.map { $0.lang.replacingOccurrences(of: "ua", with: "uk") },
                                remembered: UserDefaults.standard.string(forKey: "subtitleLanguage"), siteDefault: siteDefault)
    }

    enum FailureAction: Equatable { case refresh, alert(canRetry: Bool) }

    /// improvement: the first failure of an online item asks for fresh links by itself (an expired link, a network
    /// switch); after that, or for a file, the viewer decides.
    nonisolated static func failureAction(hasSource: Bool, autoRefreshUsed: Bool) -> FailureAction {
        guard hasSource else { return .alert(canRetry: false) }
        return autoRefreshUsed ? .alert(canRetry: true) : .refresh
    }

    /// The quality the viewer was watching, else the best playable one below it: plan 002's lock rule, then
    /// `preferred(name:)`, as autoplay picks it.
    nonisolated static func refreshedQuality(in video: MovieVideo, named name: String, hasPremium: Bool) -> Quality? {
        video.getAvailableQualities().playable(hasPremium: hasPremium).preferred(name: name)
    }

    /// Progress key of a series episode: `movieId|translatorId|seasonId|episodeId` (the callers' `CoverData.progressKey` uses the same format).
    nonisolated static func progressKey(movieId: String, translatorId: String, seasonId: String, episodeId: String) -> String {
        movieId + "|" + translatorId + "|" + seasonId + "|" + episodeId
    }

    /// The saved time to seek to: only past 5 s and, when the duration is finite, more than 10 s before the end (0x100080c50).
    nonisolated static func restorePosition(saved: Double?, duration: Double) -> Double? {
        guard let saved, saved > 5, !duration.isFinite || duration - 10 > saved else { return nil }
        return saved
    }

    /// What the player stores at `seconds`: 0 where it wouldn't resume from (the first 5 s, the last 10 s).
    /// improvement: a title closed at its end stored its whole length, and the page and «Досмотреть» offered to resume
    /// there («с 1:39:55») while the player started from 0:00.
    nonisolated static func positionToSave(_ seconds: Double, duration: Double) -> Double {
        restorePosition(saved: seconds, duration: duration) ?? 0
    }

    /// Fills `item` with the poster (JPEG data, tagged PNG as in the original) once it is downloaded.
    private func setupArtworkMetadata(_ item: AVMutableMetadataItem) {
        guard let url = URL(string: poster) else { return }
        URLSession.shared.dataTask(with: url) { data, _, error in
            if let error {
                print("Error downloading image: \(error)")
                return
            }
            guard let data, let image = PlatformImage(data: data), let jpeg = image.platformJPEGData else { return }
            DispatchQueue.main.async {
                item.identifier = .commonIdentifierArtwork
                item.value = jpeg as NSData
                item.dataType = kCMMetadataBaseDataType_PNG as String
                item.extendedLanguageTag = "und"
            }
        }.resume()
    }

    class Coordinator: NSObject {
        typealias VideoLoader = (MovieVoiceActing, MovieSeason?, MovieEpisode?, String) async throws -> MovieVideo
        static let liveVideoLoader: VideoLoader = { try await MovieDetailsService().getMovieVideo(voiceActing: $0, season: $1, episode: $2, id: $3) }

        private var progressKey: String?
        private let movieName: String
        private var subtitle: String
        private let posterUrl: String
        private var autoplay: AutoplayContext?
        private var source: PlaybackSource?
        private let onClose: (() -> Void)?
        private let loadVideo: VideoLoader
        private var player: AVPlayer?
        private weak var controller: PlayerHost?
        private var timeObserver: Any?
        private var statusObservation: NSKeyValueObservation?
        private var rateObservation: NSKeyValueObservation?
        private var selectionObserver: NSObjectProtocol?
        private var defaultRateObservation: NSKeyValueObservation?
        /// The subtitle language ("" = off) the current item last showed; a selection change to the same value is not the viewer's.
        private var lastSeenSubtitle: String
        private var endObserver: NSObjectProtocol?
        private var failObserver: NSObjectProtocol?
        private var autoRefreshUsed = false
        private weak var failedItem: AVPlayerItem?
        /// The title and retry of a failure alert that could not be shown yet.
        private var pendingFailure: (title: String, retry: (() -> Void)?)?
        private var backgroundObserver: NSObjectProtocol?
        private var foregroundObserver: NSObjectProtocol?
        private var terminateObserver: NSObjectProtocol?
        private var didRestore = false
        private var isAdvancing = false
        /// The history save of an autoplayed episode, sent once it is ready to play.
        private var pendingHistorySave: (acting: MovieVoiceActing, season: MovieSeason, episode: MovieEpisode)?
        var isPictureInPictureActive = false
        private var artworkImage: PlatformImage?
        private var manualNowPlayingActive = false
        private var trackCommandsActive = false

        init(progressKey: String?, name: String, subtitle: String, poster: String, autoplay: AutoplayContext?,
             source: PlaybackSource? = nil, onClose: (() -> Void)? = nil, subtitleLanguage: String? = nil,
             loadVideo: @escaping VideoLoader = Coordinator.liveVideoLoader) {
            self.progressKey = progressKey
            movieName = name
            self.subtitle = subtitle
            posterUrl = poster
            self.autoplay = autoplay
            self.source = source
            self.onClose = onClose
            self.loadVideo = loadVideo
            lastSeenSubtitle = subtitleLanguage ?? ""
            super.init()
        }

        deinit {
            persistAndDetach()
        }

        func attach(player: AVPlayer, host: PlayerHost) {
            self.player = player
            controller = host
            rememberSpeed(of: player)
            attachItemObservers(item: player.currentItem)
            installTimeObserver()
            installLifecycleObservers()
            loadArtwork()
            beginManualNowPlaying()
        }

        func persistAndDetach() {
            persistPosition()
            if let timeObserver {
                player?.removeTimeObserver(timeObserver)
                self.timeObserver = nil
            }
            statusObservation?.invalidate()
            statusObservation = nil
            rateObservation?.invalidate()
            rateObservation = nil
            defaultRateObservation?.invalidate()
            defaultRateObservation = nil
            for observer in [endObserver, failObserver, selectionObserver, backgroundObserver, foregroundObserver, terminateObserver].compactMap({ $0 }) {
                NotificationCenter.default.removeObserver(observer)
            }
            endObserver = nil
            failObserver = nil
            selectionObserver = nil
            pendingFailure = nil
            pendingHistorySave = nil
            backgroundObserver = nil
            foregroundObserver = nil
            terminateObserver = nil
            endManualNowPlaying()
            MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
            #if os(macOS)
            MPNowPlayingInfoCenter.default().playbackState = .stopped
            #endif
            // improvement: closing the player stops the film. Nothing paused it, and on the Mac AVPlayerView, Now Playing
            // or Picture in Picture could still hold it, so it went on playing behind the closed sheet. PiP keeps playing.
            if !isPictureInPictureActive {
                player?.pause()
                player?.replaceCurrentItem(with: nil)
            }
            player = nil
            controller = nil
        }

        // MARK: Progress

        /// Saves where the viewer is, once the saved position has been restored (else it would overwrite it with 0).
        func persistPosition() {
            guard let progressKey, let player, didRestore else { return }
            let seconds = player.currentTime().seconds
            if seconds.isFinite, seconds > 0 {
                let duration = player.currentItem?.duration.seconds ?? .nan
                PlaybackProgressStore.shared.save(time: PlayerViewComponent.positionToSave(seconds, duration: duration),
                                                  forKey: progressKey)
            }
        }

        /// Restores the saved position once the item is ready (only past 5 s and more than 10 s before the end)
        /// and watches for the end of playback.
        private func attachItemObservers(item: AVPlayerItem?) {
            statusObservation?.invalidate()
            statusObservation = nil
            if let endObserver {
                NotificationCenter.default.removeObserver(endObserver)
                self.endObserver = nil
            }
            if let failObserver {
                NotificationCenter.default.removeObserver(failObserver)
                self.failObserver = nil
            }
            if let selectionObserver {
                NotificationCenter.default.removeObserver(selectionObserver)
                self.selectionObserver = nil
            }
            guard let item else { return }
            observeSubtitleChoice(of: item)
            didRestore = progressKey == nil
            statusObservation = item.observe(\.status, options: [.initial, .new]) { [weak self] item, _ in
                // The status may arrive on an AVFoundation queue; viewContext and didRestore belong to main.
                // An item replaced by autoplay or a refresh in the meantime is skipped.
                DispatchQueue.main.async {
                    guard let self, item === self.player?.currentItem else { return }
                    switch item.status {
                    case .readyToPlay where !self.didRestore:
                        if let progressKey = self.progressKey,
                           let saved = PlayerViewComponent.restorePosition(saved: PlaybackProgressStore.shared.time(forKey: progressKey),
                                                                           duration: item.duration.seconds) {
                            self.player?.seek(to: CMTime(seconds: saved, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero)
                        }
                        self.didRestore = true
                        self.saveHistoryIfPending()
                    case .failed:
                        self.handleFailure(of: item)
                    default:
                        break
                    }
                }
            }
            failObserver = NotificationCenter.default.addObserver(forName: NSNotification.Name("AVPlayerItemFailedToPlayToEndTimeNotification"), object: item, queue: .main) { [weak self] _ in
                self?.handleFailure(of: item)
            }
            endObserver = NotificationCenter.default.addObserver(forName: NSNotification.Name("AVPlayerItemDidPlayToEndTimeNotification"), object: item, queue: .main) { [weak self] _ in
                self?.handlePlaybackEnded()
            }
        }

        /// Prototype (flag `rememberSubtitles`): stores the language the viewer picks in the system menu under
        /// "subtitleLanguage" ("" for off). Only streams: a file has no tracks of ours.
        private func observeSubtitleChoice(of item: AVPlayerItem) {
            guard source != nil, UserDefaults.standard.bool(forKey: "rememberSubtitles") else { return }
            selectionObserver = NotificationCenter.default.addObserver(forName: AVPlayerItem.mediaSelectionDidChangeNotification, object: item, queue: .main) { [weak self] _ in
                Task { [weak self] in
                    guard let group = try? await item.asset.loadMediaSelectionGroup(for: .legible) else { return }
                    let tag = item.currentMediaSelection.selectedMediaOption(in: group)?.extendedLanguageTag ?? ""
                    await MainActor.run {
                        guard let self, tag != self.lastSeenSubtitle else { return }
                        self.lastSeenSubtitle = tag
                        UserDefaults.standard.set(tag, forKey: "subtitleLanguage")
                    }
                }
            }
        }

        /// Prototype (flag `rememberSpeed`): `player.play()` starts at `defaultRate`, so the stored speed goes there, and the
        /// speed picked in the system menu is stored under "playbackRate". Whether the menu changes `defaultRate` (and not
        /// only `rate`) needs a device.
        private func rememberSpeed(of player: AVPlayer) {
            defaultRateObservation?.invalidate()
            defaultRateObservation = nil
            guard UserDefaults.standard.bool(forKey: "rememberSpeed") else { return }
            if let stored = UserDefaults.standard.object(forKey: "playbackRate") as? Float, stored > 0 { player.defaultRate = stored }
            defaultRateObservation = player.observe(\.defaultRate, options: [.new]) { _, change in
                if let rate = change.newValue, rate > 0 { UserDefaults.standard.set(rate, forKey: "playbackRate") }
            }
        }

        private func installTimeObserver() {
            guard let player else { return }
            timeObserver = player.addPeriodicTimeObserver(forInterval: CMTime(seconds: 5, preferredTimescale: 600), queue: .main) { [weak self] time in
                guard let self else { return }
                if self.manualNowPlayingActive {
                    self.updateNowPlayingElapsedTime()
                }
                guard self.didRestore, let progressKey = self.progressKey else { return }
                let seconds = time.seconds
                if seconds.isFinite, seconds > 0 {
                    let duration = self.player?.currentItem?.duration.seconds ?? .nan
                    PlaybackProgressStore.shared.save(time: PlayerViewComponent.positionToSave(seconds, duration: duration),
                                                      forKey: progressKey)
                }
            }
        }

        /// Detaches the player from the controller in background so audio keeps playing (unless PiP/AirPlay).
        /// iOS only: a Mac app keeps its window's player when another app is in front. improvement: on the Mac the position
        /// is saved when the app quits, which tears the window down without dismantling the player.
        private func installLifecycleObservers() {
            #if os(iOS)
            if backgroundObserver == nil {
                backgroundObserver = NotificationCenter.default.addObserver(forName: UIApplication.didEnterBackgroundNotification, object: nil, queue: .main) { [weak self] _ in
                    guard let self, let controller = self.controller else { return }
                    if !self.isPictureInPictureActive, !(self.player?.isExternalPlaybackActive ?? false) {
                        controller.player = nil
                    }
                }
            }
            if foregroundObserver == nil {
                foregroundObserver = NotificationCenter.default.addObserver(forName: UIApplication.willEnterForegroundNotification, object: nil, queue: .main) { [weak self] _ in
                    guard let self else { return }
                    if let controller = self.controller, controller.player == nil {
                        controller.player = self.player
                    }
                    self.presentPendingFailure()
                }
            }
            #else
            if terminateObserver == nil {
                terminateObserver = NotificationCenter.default.addObserver(forName: NSApplication.willTerminateNotification, object: nil, queue: .main) { [weak self] _ in
                    self?.persistPosition()
                }
            }
            #endif
        }

        // MARK: Now Playing

        private func loadArtwork() {
            guard let url = URL(string: posterUrl) else { return }
            URLSession.shared.dataTask(with: url) { [weak self] data, _, _ in
                guard let data, let image = PlatformImage(data: data) else { return }
                DispatchQueue.main.async {
                    self?.artworkImage = image
                    self?.updateNowPlayingInfo()
                }
            }.resume()
        }

        private func beginManualNowPlaying() {
            guard !manualNowPlayingActive else { return }
            manualNowPlayingActive = true
            observeRate()
            updateNowPlayingInfo()

            let center = MPRemoteCommandCenter.shared()
            for command in [center.playCommand, center.pauseCommand, center.togglePlayPauseCommand,
                            center.skipForwardCommand, center.skipBackwardCommand, center.changePlaybackPositionCommand] {
                command.isEnabled = true
            }
            center.playCommand.addTarget { [weak self] _ in
                guard let self, let player = self.player else { return .commandFailed }
                #if os(iOS)
                try? AVAudioSession.sharedInstance().setActive(true)
                #endif
                player.play()
                self.updateNowPlayingElapsedTime()
                return .success
            }
            center.pauseCommand.addTarget { [weak self] _ in
                guard let self, let player = self.player else { return .commandFailed }
                player.pause()
                self.updateNowPlayingElapsedTime()
                return .success
            }
            center.togglePlayPauseCommand.addTarget { [weak self] _ in
                guard let self, let player = self.player else { return .commandFailed }
                if player.rate == 0 {
                    #if os(iOS)
                    try? AVAudioSession.sharedInstance().setActive(true)
                    #endif
                    player.play()
                } else {
                    player.pause()
                }
                self.updateNowPlayingElapsedTime()
                return .success
            }
            center.skipForwardCommand.preferredIntervals = [15]
            center.skipForwardCommand.addTarget { [weak self] _ in
                self?.skip(by: +) ?? .commandFailed
            }
            center.skipBackwardCommand.preferredIntervals = [15]
            center.skipBackwardCommand.addTarget { [weak self] _ in
                self?.skip(by: -) ?? .commandFailed
            }
            beginTrackCommands()
            center.changePlaybackPositionCommand.addTarget { [weak self] event in
                guard let self, let player = self.player,
                      let event = event as? MPChangePlaybackPositionCommandEvent else { return .commandFailed }
                player.seek(to: CMTime(seconds: event.positionTime, preferredTimescale: 600)) { [weak self] _ in
                    self?.updateNowPlayingElapsedTime()
                }
                return .success
            }
        }

        /// Prototype (flag `lockScreenEpisodes`, series with autoplay only): the next and previous episode on the Lock Screen,
        /// Control Center and headphones. Their buttons show only while an episode exists in that direction.
        private func beginTrackCommands() {
            guard autoplay != nil, UserDefaults.standard.bool(forKey: "lockScreenEpisodes") else { return }
            trackCommandsActive = true
            let center = MPRemoteCommandCenter.shared()
            center.nextTrackCommand.addTarget { [weak self] _ in
                guard let self, self.autoplay?.following != nil else { return .noSuchContent }
                self.advance(\.following, endedCurrent: false)
                return .success
            }
            center.previousTrackCommand.addTarget { [weak self] _ in
                guard let self, self.autoplay?.preceding != nil else { return .noSuchContent }
                self.advance(\.preceding, endedCurrent: false)
                return .success
            }
            updateTrackCommands()
        }

        private func updateTrackCommands() {
            guard trackCommandsActive else { return }
            let center = MPRemoteCommandCenter.shared()
            center.nextTrackCommand.isEnabled = autoplay?.following != nil
            center.previousTrackCommand.isEnabled = autoplay?.preceding != nil
        }

        /// Seeks 15 s forward (`+`) or back (`-`); the binary shares one closure body for both commands.
        private func skip(by step: (CMTime, CMTime) -> CMTime) -> MPRemoteCommandHandlerStatus {
            guard let player else { return .commandFailed }
            player.seek(to: step(player.currentTime(), CMTime(seconds: 15, preferredTimescale: 600))) { [weak self] _ in
                self?.updateNowPlayingElapsedTime()
            }
            return .success
        }

        private func observeRate() {
            rateObservation?.invalidate()
            rateObservation = player?.observe(\.rate, options: [.new]) { [weak self] _, _ in
                self?.updateNowPlayingElapsedTime()
            }
        }

        private func endManualNowPlaying() {
            guard manualNowPlayingActive else { return }
            manualNowPlayingActive = false
            rateObservation?.invalidate()
            rateObservation = nil
            let center = MPRemoteCommandCenter.shared()
            for command in [center.playCommand, center.pauseCommand, center.togglePlayPauseCommand,
                            center.skipForwardCommand, center.skipBackwardCommand, center.changePlaybackPositionCommand] {
                command.removeTarget(nil)
            }
            if trackCommandsActive {
                trackCommandsActive = false
                for command in [center.nextTrackCommand, center.previousTrackCommand] {
                    command.isEnabled = false
                    command.removeTarget(nil)
                }
            }
        }

        private func updateNowPlayingInfo() {
            var info: [String: Any] = [:]
            info[MPMediaItemPropertyTitle] = movieName
            if !subtitle.isEmpty {
                info[MPMediaItemPropertyArtist] = subtitle
            }
            setPlaybackTimes(in: &info)
            if let artworkImage {
                info[MPMediaItemPropertyArtwork] = MPMediaItemArtwork(boundsSize: artworkImage.size) { _ in artworkImage }
            }
            MPNowPlayingInfoCenter.default().nowPlayingInfo = info
            updatePlaybackState()
        }

        /// The Mac shows Now Playing in Control Centre only with a playback state; iOS reads it from the rate.
        private func updatePlaybackState() {
            #if os(macOS)
            MPNowPlayingInfoCenter.default().playbackState = (player?.rate ?? 0) == 0 ? .paused : .playing
            #endif
        }

        private func updateNowPlayingElapsedTime() {
            guard var info = MPNowPlayingInfoCenter.default().nowPlayingInfo else {
                updateNowPlayingInfo()
                return
            }
            setPlaybackTimes(in: &info)
            MPNowPlayingInfoCenter.default().nowPlayingInfo = info
            updatePlaybackState()
        }

        private func setPlaybackTimes(in info: inout [String: Any]) {
            if let duration = player?.currentItem?.duration.seconds, duration.isFinite, duration > 0 {
                info[MPMediaItemPropertyPlaybackDuration] = duration
            }
            info[MPNowPlayingInfoPropertyElapsedPlaybackTime] = player?.currentTime().seconds ?? 0
            info[MPNowPlayingInfoPropertyPlaybackRate] = player?.rate ?? 0
        }

        // MARK: Failure

        /// improvement: a stream that fails (an expired link, a refused playlist, a lost network) first asks the site for
        /// fresh links once and continues from the saved position; after that the viewer decides. 1.6.0 showed the
        /// system's failure glyph and nothing else.
        private func handleFailure(of item: AVPlayerItem) {
            guard failedItem !== item else { return }  // one item reports its failure twice (status and notification)
            failedItem = item
            switch PlayerViewComponent.failureAction(hasSource: source != nil, autoRefreshUsed: autoRefreshUsed) {
            case .refresh:
                autoRefreshUsed = true
                refresh()
            case .alert(let canRetry):
                showFailure(canRetry: canRetry)
            }
        }

        func showFailure(canRetry: Bool) {
            showFailure(title: String(localized: "key_playback_failed"), retry: canRetry ? { [weak self] in self?.refresh() } : nil)
        }

        func showFailure(title: String, retry: (() -> Void)?) {
            pendingFailure = (title, retry)
            presentPendingFailure()
        }

        /// Shows the alert that could not be shown before (Picture in Picture, the app in the background).
        func presentPendingFailure() {
            guard let failure = pendingFailure, let controller else { return }
            let shown = controller.presentPlaybackFailure(title: failure.title, retry: failure.retry,
                                                          close: { [weak self] in self?.onClose?() })
            if shown { pendingFailure = nil }
        }

        /// Asks for fresh links for the same voice acting, episode and quality, and plays them from the saved position.
        private func refresh() {
            guard let source else {
                showFailure(canRetry: false)
                return
            }
            persistPosition()  // the new item's restore seeks back here
            let hasPremium = !(UserDefaults.standard.string(forKey: "hasPremium") ?? "").isEmpty
            Task { [weak self] in
                guard let self else { return }
                do {
                    let video = try await self.loadVideo(source.voiceActing, source.season, source.episode, source.movieId)
                    await MainActor.run {
                        guard self.controller != nil else { return }  // closed meanwhile
                        guard let quality = PlayerViewComponent.refreshedQuality(in: video, named: source.qualityName, hasPremium: hasPremium),
                              self.replacePlayer(url: quality.url, subtitles: video.subtitles ?? [], defaultSubtitle: video.defaultSubtitle,
                                                 subtitle: self.subtitle, progressKey: self.progressKey)
                        else { return self.showFailure(canRetry: true) }
                    }
                } catch {
                    await MainActor.run { if self.controller != nil { self.showFailure(canRetry: true) } }
                }
            }
        }

        // MARK: Autoplay

        private func handlePlaybackEnded() {
            advance(\.following, endedCurrent: true)
        }

        /// Starts the episode `pick` names (`following`, or `preceding` from the Lock Screen). `endedCurrent`: the current
        /// one was watched to its end, so it restarts from 0; a skipped one keeps its position.
        private func advance(_ pick: KeyPath<AutoplayContext, (season: MovieSeason, episode: MovieEpisode)?>, endedCurrent: Bool) {
            guard let autoplay, let next = autoplay[keyPath: pick], !isAdvancing else { return }
            isAdvancing = true
            if endedCurrent {
                if let progressKey { PlaybackProgressStore.shared.save(time: 0, forKey: progressKey) }
            } else {
                persistPosition()
            }
            Task { [weak self] in
                guard let self else { return }
                do {
                    let video = try await self.loadVideo(autoplay.voiceActing, next.season, next.episode, autoplay.movieId)
                    let hasPremium = !(UserDefaults.standard.string(forKey: "hasPremium") ?? "").isEmpty
                    guard let quality = video.getAvailableQualities().playable(hasPremium: hasPremium)
                        .preferred(name: autoplay.qualityName) else {
                        await MainActor.run { self.failToAdvance(pick, endedCurrent: endedCurrent) }
                        return
                    }
                    let nextKey = PlayerViewComponent.progressKey(movieId: autoplay.movieId, translatorId: autoplay.voiceActing.translatorId,
                                                                  seasonId: next.season.id, episodeId: next.episode.id)
                    let context = AutoplayContext(movieId: autoplay.movieId, voiceActing: autoplay.voiceActing, season: next.season,
                                                  currentEpisode: next.episode, qualityName: quality.name, seasons: autoplay.seasons)
                    await MainActor.run {
                        self.swapToNext(url: quality.url, subtitles: video.subtitles ?? [], defaultSubtitle: video.defaultSubtitle, episode: next.episode,
                                        voiceActing: autoplay.voiceActing, progressKey: nextKey, autoplay: context)
                    }
                } catch {
                    await MainActor.run { self.failToAdvance(pick, endedCurrent: endedCurrent) }
                }
            }
        }

        private func saveHistoryIfPending() {
            guard let save = pendingHistorySave else { return }
            pendingHistorySave = nil
            if UserDefaults.standard.bool(forKey: "isLoggedIn"), UserDefaults.standard.bool(forKey: "saveHistory") {
                Task { _ = try? await AccountService().saveWatchingState(voiceActing: save.acting, season: save.season, episode: save.episode) }
            }
        }

        /// improvement: the next episode could not start (no quality came back, or the link request failed); 1.6.0 stayed
        /// on the last frame in silence.
        private func failToAdvance(_ pick: KeyPath<AutoplayContext, (season: MovieSeason, episode: MovieEpisode)?>, endedCurrent: Bool) {
            isAdvancing = false
            showFailure(title: String(localized: "key_next_episode_failed"), retry: { [weak self] in self?.advance(pick, endedCurrent: endedCurrent) })
        }

        private func swapToNext(url: String, subtitles: [MovieSubtitles], defaultSubtitle: String?, episode: MovieEpisode, voiceActing: MovieVoiceActing, progressKey: String, autoplay: AutoplayContext) {
            let newSubtitle = voiceActing.name.isEmpty ? episode.name : voiceActing.name + ", " + episode.name
            guard replacePlayer(url: url, subtitles: subtitles, defaultSubtitle: defaultSubtitle, subtitle: newSubtitle, progressKey: progressKey) else {
                isAdvancing = false
                return
            }
            pendingHistorySave = (voiceActing, autoplay.season, episode)
            controller?.setExitsFullScreenWhenPlaybackEnds(autoplay.followingEpisode == nil)
            self.autoplay = autoplay
            updateTrackCommands()
            autoRefreshUsed = false
            self.source = PlaybackSource(movieId: autoplay.movieId, voiceActing: voiceActing, season: autoplay.season,
                                         episode: episode, qualityName: autoplay.qualityName)
            isAdvancing = false
        }

        /// Replaces the playing item with a new stream, keeping the Now Playing and progress tracking attached.
        /// False, changing nothing, when there is no controller or the player cannot be made.
        private func replacePlayer(url: String, subtitles: [MovieSubtitles], defaultSubtitle: String?, subtitle newSubtitle: String,
                                   progressKey newKey: String?) -> Bool {
            let selected = PlayerViewComponent.subtitleToSelect(subtitles: subtitles, siteDefault: defaultSubtitle)
            guard let controller,
                  let newPlayer = CustomAVPlayer(m3u8: URL(string: "\(url):hls:manifest.m3u8")!, subtitles: subtitles, selected: selected) else {
                return false
            }
            if let timeObserver {
                player?.removeTimeObserver(timeObserver)
                self.timeObserver = nil
            }
            player?.pause()
            player?.replaceCurrentItem(with: nil)

            #if os(iOS)
            let titleItem = AVMutableMetadataItem()
            titleItem.identifier = .commonIdentifierTitle
            titleItem.value = movieName as NSString
            titleItem.extendedLanguageTag = "und"
            let subtitleItem = AVMutableMetadataItem()
            subtitleItem.identifier = .iTunesMetadataTrackSubTitle
            subtitleItem.value = newSubtitle as NSString
            var metadata: [AVMetadataItem] = [titleItem, subtitleItem]
            // The original looks for the artwork only after clearing the old item, so this never finds it.
            if let artwork = player?.currentItem?.externalMetadata.first(where: { $0.identifier == .commonIdentifierArtwork }) {
                metadata.append(artwork)
            }
            newPlayer.currentItem?.externalMetadata = metadata
            #endif
            newPlayer.currentItem?.isAudioSpatializationAllowed = false

            controller.player = newPlayer
            progressKey = newKey
            player = newPlayer
            subtitle = newSubtitle
            lastSeenSubtitle = selected ?? ""
            rememberSpeed(of: newPlayer)
            attachItemObservers(item: newPlayer.currentItem)
            installTimeObserver()
            if manualNowPlayingActive {
                observeRate()
                updateNowPlayingInfo()
            }
            newPlayer.play()
            return true
        }
    }
}

extension AutoplayContext {
    /// improvement: the episode that follows `currentEpisode`: the next one in its season, else, after the season's last
    /// episode, the first episode of the next season that has any. nil after the last one (1.6.0 stopped at every season's end).
    var following: (season: MovieSeason, episode: MovieEpisode)? {
        if let index = season.episodes.firstIndex(of: currentEpisode), index + 1 < season.episodes.count {
            return (season, season.episodes[index + 1])
        }
        guard season.episodes.last == currentEpisode,
              let seasonIndex = seasons.firstIndex(where: { $0.id == season.id }) else { return nil }
        for next in seasons[(seasonIndex + 1)...] {
            if let first = next.episodes.first { return (next, first) }
        }
        return nil
    }

    /// The episode before `currentEpisode`: the previous one in its season, else the last episode of the nearest earlier
    /// season that has any. nil before the first one.
    var preceding: (season: MovieSeason, episode: MovieEpisode)? {
        if let index = season.episodes.firstIndex(of: currentEpisode), index > 0 {
            return (season, season.episodes[index - 1])
        }
        guard season.episodes.first == currentEpisode,
              let seasonIndex = seasons.firstIndex(where: { $0.id == season.id }) else { return nil }
        for earlier in seasons[..<seasonIndex].reversed() {
            if let last = earlier.episodes.last { return (earlier, last) }
        }
        return nil
    }

    /// The episode `following` names, for the callers that need only the episode.
    var followingEpisode: MovieEpisode? { following?.episode }
}

/// improvement: the «Безопасная зона» switch (Профиль → Плеер): on, the video keeps clear of the notch or Dynamic Island
/// behind black bars, as the switch's picture shows; off, it fills the screen. 1.6.0 stored the switch and read it nowhere.
struct PlayerSafeArea: ViewModifier {
    @AppStorage("hideNotch") private var hidesNotch = false

    func body(content: Content) -> some View {
        content
            .ignoresSafeArea(.all, edges: hidesNotch ? .vertical : .all)
            .background(Color.black.ignoresSafeArea())
    }
}
