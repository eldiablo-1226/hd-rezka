#if os(macOS)
import SwiftUI

/// improvement: the Mac's window is a sidebar, as in Music and the TV app: the catalogue and search, then the account's
/// library as a section of its own, each place with its own navigation. The iPad's tab bar sat in the title bar, where
/// a Mac window keeps its title, and the library was two levels down in Profile. Settings are the app's Settings window
/// (⌘,). macOS 14 keeps ContentViewIpad's split view.
@available(macOS 15, *)
struct ContentViewMac: View {
    @Binding var tab: AppTab
    @Binding var links: TabLinks
    @AppStorage("isLoggedIn") private var isLoggedIn = false
    /// Home's own Network, kept for the window's life, as on the iPad, and «Досмотреть»'s parser, which Profile's link
    /// hands its page: made here, not in the place's builder, which runs again with every change of the sidebar.
    @StateObject private var homeNetwork = Network()
    @StateObject private var watchLaterParser = AccountParser()
    /// ⌘R, ⌘F, a poster's right-click and the sidebar's moves, for this window only.
    @StateObject private var actions = WindowActions()

    var body: some View {
        TabView(selection: $tab) {
            Tab("Home", systemImage: "house", value: AppTab.home) {
                HomeViewIpad(isPresented: $links.home.isPresented, id: $links.home.id)
                    .environmentObject(homeNetwork)
                    .environment(\.macPlace, .home)
            }
            Tab("key_catalog", systemImage: "square.grid.2x2", value: AppTab.catalog) {
                CollectionsViewIpad(isPresented: $links.catalog.isPresented, id: $links.catalog.id)
                    .environment(\.macPlace, .catalog)
            }
            Tab("Search", systemImage: "magnifyingglass", value: AppTab.search) {
                SearchView(isPresented: $links.search.isPresented, id: $links.search.id)
                    .environment(\.macPlace, .search)
            }
            Tab("key_profile", systemImage: "person.crop.circle", value: AppTab.profile) {
                ProfileView(isPresentedDetail: $links.profile.isPresented, id: $links.profile.id)
                    .environment(\.macPlace, .profile)
            }
            TabSection("key_library") {
                // The site's lists need the account; the files on this Mac don't.
                Tab("key_watch_later", systemImage: "clock", value: AppTab.watchLater) {
                    LibraryStack(link: $links.watchLater) {
                        WatchLaterView().environmentObject(watchLaterParser)
                    }
                    .environment(\.macPlace, .watchLater)
                }
                .hidden(!isLoggedIn)
                Tab("key_bookmarks", systemImage: "bookmark", value: AppTab.bookmarks) {
                    LibraryStack(link: $links.bookmarks) {
                        BookmarksView()
                    }
                    .environment(\.macPlace, .bookmarks)
                }
                .hidden(!isLoggedIn)
                // «Обновления сериалов» didn't fit the sidebar; the page keeps the full title.
                Tab("key_updates", systemImage: "bell", value: AppTab.updates) {
                    LibraryStack(link: $links.updates) {
                        SeriesUpdateView()
                    }
                    .environment(\.macPlace, .updates)
                }
                .hidden(!isLoggedIn)
                Tab("Downloads", systemImage: "arrow.down.circle", value: AppTab.downloads) {
                    LibraryStack(link: $links.downloads) {
                        DownloadsView()
                    }
                    .environment(\.macPlace, .downloads)
                }
            }
        }
        .tabViewStyle(.sidebarAdaptable)
        .frame(minWidth: 900, minHeight: 600)
        .environment(\.windowActions, actions)
        // The «Перейти» menu (MacCommands) switches places through this, and ⌘R and ⌘F reach this window's places.
        .focusedSceneValue(\.selectedTab, $tab)
        .focusedSceneValue(\.windowActions, actions)
        // A poster's right-click (only at a place's root): its film opens there, and the page does what was asked.
        .onReceive(actions.openFilm) { request in
            links.open(request.id, in: tab)
        }
        // A place the sidebar comes back to after a while loads again (reloadWhenStale).
        .onChange(of: tab) { _, place in
            actions.lastPlaceShown = (place, Date())
            actions.placeShown.send(place)
        }
        .onChange(of: isLoggedIn) { _, signedIn in
            // A signed-out window doesn't stay on a list that just left the sidebar.
            if !signedIn, [.watchLater, .bookmarks, .updates].contains(tab) {
                tab = .profile
            }
        }
    }
}

/// A library place of the sidebar: its own navigation, and the title an hdr:// link opens while it is on screen.
@available(macOS 15, *)
private struct LibraryStack<Content: View>: View {
    @Binding var link: TabLinks.Link
    @ViewBuilder var content: Content

    var body: some View {
        NavigationStack {
            content
                .navigationDestination(isPresented: $link.isPresented) {
                    DetailsView(id: link.id)
                }
        }
    }
}
#endif
