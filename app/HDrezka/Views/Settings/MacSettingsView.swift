#if os(macOS)
import SwiftUI

/// improvement: the Mac's Settings window (⌘, or HDrezka ▸ Настройки…), a pane per page as Mac apps keep theirs. On iOS
/// the same pages are pushed from Profile's gear (SettingsView); logout lives in Profile on the Mac.
struct MacSettingsView: View {
    @AppStorage("hideNotch") private var isHidingNotch: Bool = false
    @AppStorage("useInfuse") private var useInfuse: Bool = false
    @AppStorage("showVotesCount") private var showVotesCount: Bool = false
    @AppStorage("shareMenuVariation") private var shareMenuVariation: ShareMenuVariation = .url
    @AppStorage("startupPageVariation") private var startupPageVariation: StartupPageVariation = .watching
    @AppStorage("background_url_session") private var backgroundUrlSession: Bool = true
    @AppStorage("autoplayNextEpisode") private var autoplayNextEpisode: Bool = true
    @AppStorage("preferredQuality") private var preferredQuality: PlayerQualityPreference = .ask
    @AppStorage("saveHistory") private var saveHistory: Bool = true
    @AppStorage("preferOriginalTitle") private var preferOriginalTitle: Bool = false
    @AppStorage("downloadDestination") private var downloadDestination: DownloadDestination = .app

    var body: some View {
        // improvement: each pane its own height, as Mac settings windows grow and shrink between panes; one 540×520 left
        // «Внешний вид» mostly empty and made «Зеркало сайта» scroll.
        TabView {
            AppearanceSettingsView(showVotesCount: $showVotesCount, preferOriginalTitle: $preferOriginalTitle)
                .frame(width: 540, height: 280)
                .tabItem { Label("key_appearance", systemImage: "paintbrush.pointed") }
            PlayerSettingsView(hideNotch: $isHidingNotch, useInfuse: $useInfuse,
                               autoplayNextEpisode: $autoplayNextEpisode, preferredQuality: $preferredQuality)
                .frame(width: 540, height: 360)
                .tabItem { Label("key_player", systemImage: "play.rectangle") }
            BehaviorSettingsView(backgroundUrlSession: $backgroundUrlSession, saveHistory: $saveHistory,
                                 shareMenuVariation: $shareMenuVariation, startupPageVariation: $startupPageVariation,
                                 downloadDestination: $downloadDestination)
                .frame(width: 540, height: 540)
                .tabItem { Label("key_behavior", systemImage: "slider.horizontal.3") }
            MirrorSettingsView()
                .frame(width: 540, height: 640)
                .tabItem { Label("key_mirror", systemImage: "network") }
            LicensesView()
                .frame(width: 540, height: 640)
                .tabItem { Label("key_licenses", systemImage: "doc.text") }
        }
        .formStyle(.grouped)
    }
}
#endif
