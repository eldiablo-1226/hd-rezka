#if os(macOS)
import SwiftUI
import AVKit

/// improvement: the Mac player, AVPlayerView with its own controls and Picture in Picture. Progress, Now Playing and
/// the next episode go through the Coordinator shared with iOS (PlayerViewComponent.swift).
struct PlayerViewComponent: NSViewRepresentable {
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

    func makeNSView(context: Context) -> AVPlayerView {
        let player = makePlayer()
        let view = AVPlayerView()
        view.player = player
        view.controlsStyle = .floating
        view.allowsPictureInPicturePlayback = true
        view.showsFullScreenToggleButton = true
        view.updatesNowPlayingInfoCenter = false
        view.pictureInPictureDelegate = context.coordinator
        context.coordinator.attach(player: player, host: view)
        player.play()
        return view
    }

    func updateNSView(_ nsView: AVPlayerView, context: Context) {}

    static func dismantleNSView(_ nsView: AVPlayerView, coordinator: Coordinator) {
        coordinator.persistAndDetach()
    }
}

extension AVPlayerView: PlayerHost {
    /// AVPlayerView has no such setting: its full screen stays until the viewer leaves it.
    func setExitsFullScreenWhenPlaybackEnds(_ exits: Bool) {}

    @discardableResult
    func presentPlaybackFailure(title: String, retry: (() -> Void)?, close: @escaping () -> Void) -> Bool {
        guard let window else { return false }
        let alert = NSAlert()
        alert.messageText = title
        if retry != nil { alert.addButton(withTitle: String(localized: "key_retry")) }
        alert.addButton(withTitle: String(localized: "key_close"))
        alert.beginSheetModal(for: window) { response in
            if retry != nil, response == .alertFirstButtonReturn { retry?() } else { close() }
        }
        return true
    }
}

extension PlayerViewComponent.Coordinator: AVPlayerViewPictureInPictureDelegate {
    func playerViewWillStartPicture(inPicture playerView: AVPlayerView) {
        isPictureInPictureActive = true
    }

    func playerViewDidStopPicture(inPicture playerView: AVPlayerView) {
        isPictureInPictureActive = false
        presentPendingFailure()
    }
}
#endif
