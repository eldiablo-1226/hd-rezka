import SwiftUI

@main
struct HDRezkaApp: App {
    #if os(iOS)
    @UIApplicationDelegateAdaptor(AppDelegate.self) var delegate
    #else
    @NSApplicationDelegateAdaptor(AppDelegate.self) var delegate
    #endif
    @StateObject private var downloadManager = DownloadManager.shared
    var network = Network()

    /// 0x1000fe7ac. improvement (critique r1): an hdr:// link opens its title in the tab on screen (ContentView); 1.6.0's
    /// onOpenURL (0x1000feaa0) set an isPresented/id shared by every tab.
    var body: some Scene {
        WindowGroup {
            #if os(macOS)
            ContentView()
                .environmentObject(network)
                .environmentObject(downloadManager)
                .noticeOverlay()
                // improvement: an hdr:// link goes to the window already open (ContentView's onOpenURL), not a new one.
                .handlesExternalEvents(preferring: ["*"], allowing: ["*"])
            #else
            ContentView()
                .environmentObject(network)
                .environmentObject(downloadManager)
            #endif
        }
        #if os(macOS)
        .handlesExternalEvents(matching: ["*"])
        // improvement: a window the catalogue's grid and a page's two columns fit in; it opened at 900×450.
        .defaultSize(width: 1280, height: 820)
        .windowResizability(.contentMinSize)
        // improvement: «Перейти» in the menu bar, ⌘1… for the sidebar's places and ⌘F for search.
        .commands { MacCommands() }
        #endif
        #if os(macOS)
        // improvement: the Mac's settings are a Settings window (⌘,), a pane per page; on iOS Profile pushes them.
        Settings {
            MacSettingsView()
                .environmentObject(downloadManager)
        }
        #endif
    }

    /// "hdr://films/x/1-y" (ShareButton.universalLink) -> "https://ijobs.app/films/x/1-y.html"; nil for anything else.
    /// The host is hard-coded in the binary, not the mirror setting.
    /// improvement: only a title's address opens, the shape ShareButton shares: a section of the site's menu, a genre and
    /// a slug, each of letters, digits, "-" or "_", with no query or fragment. The page is requested with the session
    /// cookies, and the account's own actions are GET requests, so another path could act on the account. 1.6.0 opened
    /// whatever followed "hdr://".
    static func filmURL(fromDeepLink url: URL) -> String? {
        let link = url.description.replacingOccurrences(of: "hdr://", with: "")
        let parts = link.split(separator: "/", omittingEmptySubsequences: false)
        let allowed = { (c: Character) in c.isASCII && (c.isLetter || c.isNumber || c == "-" || c == "_") }
        guard url.scheme == "hdr", url.query() == nil, url.fragment() == nil, url.user() == nil, url.port == nil,
              parts.count == 3, SiteMenu.sections.contains(where: { $0.id == String(parts[0]) }),
              parts.allSatisfy({ !$0.isEmpty && $0.allSatisfy(allowed) }) else { return nil }
        return "https://ijobs.app/" + link + ".html"
    }
}
