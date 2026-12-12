import SwiftUI
import Combine
#if os(macOS)
import AppKit
#endif

/// improvement: one name per screen modifier for both platforms. On iOS each wrapper calls exactly the modifier the
/// screens used before, or does nothing where the Mac alone needed something. On the Mac the bar-title, capitalisation
/// and keyboard wrappers do nothing (the Mac has no such settings); the sheet, link, menu, form, hover and tooltip
/// wrappers give the Mac its own controls.
extension View {
    /// A small title in the bar, as on a pushed page or a sheet.
    func inlineNavigationTitle() -> some View {
        #if os(iOS)
        navigationBarTitleDisplayMode(.inline)
        #else
        self
        #endif
    }

    /// A large title over the content, as on a tab's root.
    func largeNavigationTitle() -> some View {
        #if os(iOS)
        navigationBarTitleDisplayMode(.large)
        #else
        self
        #endif
    }

    /// Logins, addresses and mirror hosts are typed as they are.
    func noAutocapitalization() -> some View {
        #if os(iOS)
        textInputAutocapitalization(.never)
        #else
        self
        #endif
    }

    func emailKeyboard() -> some View {
        #if os(iOS)
        keyboardType(.emailAddress)
        #else
        self
        #endif
    }

    /// Latin letters and digits only, for a host name.
    func asciiKeyboard() -> some View {
        #if os(iOS)
        keyboardType(.asciiCapable)
        #else
        self
        #endif
    }

    /// improvement: `feedback` on an iPhone when `trigger` changes and `condition` holds (DesignTokens.Haptics). The
    /// Mac's trackpad has no feedback for these moments, so it gets none.
    func haptic<T: Equatable>(_ feedback: SensoryFeedback, trigger: T,
                              condition: @escaping (T, T) -> Bool = { _, _ in true }) -> some View {
        #if os(iOS)
        sensoryFeedback(feedback, trigger: trigger, condition: condition)
        #else
        self
        #endif
    }

    /// The pointer's highlight over a row or a button (iPad with a trackpad, the Mac): Fluent's reveal (RevealHighlight).
    /// A card lifts through its style instead (CardButtonStyle).
    func highlightHoverEffect() -> some View {
        modifier(RevealHighlight())
    }

    /// A title card's menu on the Mac's right click: the film's site link, copied or opened in the browser. Where the card
    /// sits at a sidebar place's root (`offersActions`), «Смотреть», «В закладки…» and «Скачать…» first: the place opens
    /// the film and its page does what its buttons do (WindowActions). Deeper, opening it would drop the pages pushed
    /// above the place's root, so only the link is offered there.
    func filmLinkMenu(_ filmURL: String, offersActions: Bool = false) -> some View {
        #if os(macOS)
        modifier(FilmLinkMenu(filmURL: filmURL, offersActions: offersActions))
        #else
        self
        #endif
    }

    /// The search field takes the cursor when the place opens and on «Найти» (⌘F). improvement: on the Mac it waited
    /// for a click. iOS keeps its field as it was: there the keyboard would rise over the page.
    @ViewBuilder
    func focusesSearchOnMac() -> some View {
        #if os(macOS)
        if #available(macOS 15, *) {
            modifier(MacSearchFocus())
        } else {
            self
        }
        #else
        self
        #endif
    }

    /// The tooltip of an icon-only control on the Mac. On iOS `help` becomes a VoiceOver hint repeating the label.
    func macHelp(_ text: LocalizedStringKey) -> some View {
        #if os(macOS)
        help(Text(text))
        #else
        self
        #endif
    }

    /// A text link («Все», «Подробнее», «Показать»): the accent's word, as iOS draws a link outside a list.
    /// improvement: the Mac drew each as a grey push button.
    func textLinkStyle() -> some View {
        #if os(macOS)
        buttonStyle(.plain)
            .foregroundStyle(Color.accentColor)
        #else
        self
        #endif
    }

    /// A menu drawn as its own label (the listing's name and chevron). improvement: the Mac boxed it in an empty
    /// pull-down button with a second arrow.
    func labelMenuStyle() -> some View {
        #if os(macOS)
        menuStyle(.button)
            .buttonStyle(.plain)
            .menuIndicator(.hidden)
        #else
        self
        #endif
    }

    /// A menu whose label draws its own chevrons (season, episode). improvement: the Mac's pull-down button added its
    /// own arrow beside them.
    func menuLabelHasChevron() -> some View {
        #if os(macOS)
        menuIndicator(.hidden)
        #else
        self
        #endif
    }

    /// A sign-in or sign-up form. improvement: on the Mac a grouped form of a dialog's width, wherever it opens; it was
    /// two columns of bare fields across the whole window.
    func accountFormStyle() -> some View {
        #if os(macOS)
        formStyle(.grouped)
            .frame(maxWidth: 480)
            .frame(maxWidth: .infinity)
        #else
        self
        #endif
    }

    /// A form's one action. improvement: on the Mac the default button, which Return presses, in the accent's fill
    /// (white on the dark theme's ember is 3:1).
    func defaultActionButton() -> some View {
        #if os(macOS)
        keyboardShortcut(.defaultAction)
            .tint(Color("AccentFill"))
        #else
        self
        #endif
    }

    /// A sheet's content. improvement: a Mac sheet ignores detents and sizes itself to its content, so a list in it
    /// collapsed to nothing and a form was cut off; it has no swipe to close either. On the Mac the sheet gets a
    /// window's size (`height`, shorter for a short form), grouped forms, the toasts (the window's own are under the
    /// sheet), Esc, and `exit` («Отмена»; nil when the sheet shows its own way out). On iOS it does nothing.
    func macSheet(exit: LocalizedStringKey? = "key_cancel", height: CGFloat = 580) -> some View {
        #if os(macOS)
        modifier(MacSheet(exit: exit, height: height))
        #else
        self
        #endif
    }

    /// A button that is a whole row of a form or list (a quality, a category, a mirror), as iOS draws it.
    /// improvement: the Mac drew each as a grey push button inside its row.
    func rowButtonStyle() -> some View {
        #if os(macOS)
        buttonStyle(.plain)
            .contentShape(Rectangle())
        #else
        self
        #endif
    }

    /// The player over everything: a full-screen cover on iOS, a sheet over the window's content on the Mac.
    func playerCover<Item: Identifiable, Content: View>(item: Binding<Item?>, onDismiss: (() -> Void)? = nil,
                                                       @ViewBuilder content: @escaping (Item) -> Content) -> some View {
        #if os(iOS)
        fullScreenCover(item: item, onDismiss: onDismiss, content: content)
        #else
        sheet(item: item, onDismiss: onDismiss) { value in
            // improvement: as large as the window's content, not 800×450; the player's own button fills the screen.
            // A sheet, not the page's place in the window: the sidebar keeps a hidden place's player alive and playing.
            WindowSizedSheet { content(value) }
                // improvement: a Mac sheet has no swipe to close: a button, and Esc, close the player.
                .macPlayerClose(autoHides: true) { item.wrappedValue = nil }
        }
        #endif
    }

    /// Pull to refresh, as before. improvement: on the Mac «Обновить» (⌘R) as well, while the place is on screen; a Mac
    /// has no pull, so its places could only be reloaded by quitting.
    func placeRefreshable(_ action: @escaping @MainActor @Sendable () async -> Void) -> some View {
        #if os(macOS)
        refreshable(action: action)
            .modifier(MacRefreshCommand(action: action))
        #else
        refreshable(action: action)
        #endif
    }

    /// «Обновить» (⌘R) on the Mac, for a place iOS builds again each time it is opened and so gives no pull.
    func refreshCommand(_ action: @escaping @MainActor @Sendable () async -> Void) -> some View {
        #if os(macOS)
        modifier(MacRefreshCommand(action: action))
        #else
        self
        #endif
    }

    /// improvement: a place of the Mac's sidebar lives as long as its window, so coming back to it after
    /// `PlaceFreshness.lifetime` loads it again («Обновления» showed the morning's list all day). iOS builds the page
    /// again each time it is opened.
    func reloadWhenStale(_ action: @escaping @MainActor @Sendable () async -> Void) -> some View {
        #if os(macOS)
        modifier(StaleReload(action: action))
        #else
        self
        #endif
    }

    #if os(macOS)
    /// As large as the window's content (WindowSizedSheet): the player's sheets.
    func windowSizedSheet() -> some View {
        WindowSizedSheet { self }
    }

    /// «Закрыть» (and Esc) over a player. improvement: while the film plays it goes with AVPlayerView's own controls,
    /// after a few still seconds, and comes back with the pointer; it sat over the picture for the whole film.
    func macPlayerClose(autoHides: Bool, _ close: @escaping () -> Void) -> some View {
        modifier(MacPlayerClose(autoHides: autoHides, close: close))
    }
    #endif

    /// A page of rows. improvement: on the Mac a centred column of about 720 pt; across the window a row's value sat a
    /// thousand points from its name.
    func readableColumn() -> some View {
        #if os(macOS)
        modifier(ReadableColumn())
        #else
        self
        #endif
    }
}

#if os(macOS)
/// How long a sidebar place's content counts as fresh.
enum PlaceFreshness {
    static let lifetime: TimeInterval = 15 * 60

    static func isStale(since shown: Date, now: Date) -> Bool {
        now.timeIntervalSince(shown) >= lifetime
    }
}

/// What a poster's right-click asks of its film's page.
enum FilmAction {
    case watch, bookmark, download
}

/// improvement: one window's commands for its places: «Обновить» (⌘R) and «Найти» (⌘F) from the menu bar (MacCommands,
/// through the focused scene), a poster's right-click, and the sidebar's moves. Per window, so a second window (⌘N)
/// doesn't act on the first one's, and events, so a window opened later replays none of them.
@MainActor
final class WindowActions: ObservableObject {
    struct FilmRequest {
        let id: String
        let action: FilmAction
        let date = Date()

        /// A page that never loaded leaves its request behind; opening the film later mustn't act on it then. Longer
        /// than a slow site's page.
        var isFresh: Bool { Date().timeIntervalSince(date) < 90 }
    }

    let refresh = PassthroughSubject<Void, Never>()
    let findSearch = PassthroughSubject<Void, Never>()
    let openFilm = PassthroughSubject<FilmRequest, Never>()
    let placeShown = PassthroughSubject<AppTab, Never>()
    /// The sidebar's last move, for a place that appears after the event went by (reloadWhenStale).
    var lastPlaceShown: (place: AppTab, date: Date)?
    /// The request a page not yet loaded takes when it is.
    var pendingFilm: FilmRequest?
}

private struct WindowActionsEnvironmentKey: EnvironmentKey {
    static let defaultValue: WindowActions? = nil
}

private struct MacPlaceEnvironmentKey: EnvironmentKey {
    static let defaultValue: AppTab? = nil
}

extension EnvironmentValues {
    /// The window's actions; nil outside ContentViewMac (macOS 14's window).
    var windowActions: WindowActions? {
        get { self[WindowActionsEnvironmentKey.self] }
        set { self[WindowActionsEnvironmentKey.self] = newValue }
    }

    /// The sidebar place a view belongs to.
    var macPlace: AppTab? {
        get { self[MacPlaceEnvironmentKey.self] }
        set { self[MacPlaceEnvironmentKey.self] = newValue }
    }
}

private struct FilmLinkMenu: ViewModifier {
    var filmURL: String
    var offersActions: Bool
    @Environment(\.windowActions) private var actions

    func body(content: Content) -> some View {
        content.contextMenu {
            if offersActions, let actions {
                Button("key_watch", systemImage: "play.fill") { open(.watch, in: actions) }
                Button("key_bookmark_ellipsis", systemImage: "bookmark") { open(.bookmark, in: actions) }
                Button("key_download_ellipsis", systemImage: "arrow.down.circle") { open(.download, in: actions) }
                Divider()
            }
            Button("key_copy_link", systemImage: "link") {
                Platform.copy(ShareButton.siteLink(filmURL))
                presentSuccess("key_copied")
            }
            Button("key_open_in_browser", systemImage: "safari") {
                if let url = URL(string: ShareButton.siteLink(filmURL)) {
                    NSWorkspace.shared.open(url)
                }
            }
        }
    }

    private func open(_ action: FilmAction, in actions: WindowActions) {
        let request = WindowActions.FilmRequest(id: filmURL, action: action)
        actions.pendingFilm = request
        actions.openFilm.send(request)
    }
}

@available(macOS 15, *)
private struct MacSearchFocus: ViewModifier {
    @FocusState private var isFocused: Bool
    @Environment(\.windowActions) private var actions

    func body(content: Content) -> some View {
        content
            .searchFocused($isFocused)
            .onAppear { isFocused = true }
            .onReceive(actions?.findSearch.eraseToAnyPublisher() ?? Empty().eraseToAnyPublisher()) { isFocused = true }
    }
}

/// Answers «Обновить» while its place is on screen; a place under a pushed page or in another sidebar place sits it out.
private struct MacRefreshCommand: ViewModifier {
    var action: @MainActor @Sendable () async -> Void
    @State private var isShown = false
    /// ⌘R held down repeats; one load at a time.
    @State private var isRefreshing = false
    @Environment(\.windowActions) private var actions

    func body(content: Content) -> some View {
        content
            .onAppear { isShown = true }
            .onDisappear { isShown = false }
            .onReceive(actions?.refresh.eraseToAnyPublisher() ?? Empty().eraseToAnyPublisher()) {
                guard isShown, !isRefreshing else { return }
                isRefreshing = true
                Task {
                    await action()
                    isRefreshing = false
                }
            }
    }
}

private struct MacPlayerClose: ViewModifier {
    var autoHides: Bool
    var close: () -> Void
    @State private var isShown = true
    /// Pointer moves and clicks, counted by the event monitor; each one shows the button and restarts the wait.
    @State private var activity = 0
    @State private var monitor: Any?
    /// VoiceOver can't see a button gone with the pointer: it stays.
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver

    private var hides: Bool { autoHides && !voiceOver }

    func body(content: Content) -> some View {
        content
            .overlay(alignment: .topLeading) {
                Button(action: close) {
                    Label("key_close", systemImage: "xmark")
                }
                // Hidden, it still answers Esc.
                .keyboardShortcut(.cancelAction)
                .controlSize(.large)
                .padding(12)
                .opacity(isShown || !hides ? 1 : 0)
                .allowsHitTesting(isShown || !hides)
            }
            .onAppear {
                // The pointer over AVPlayerView reaches the app as events, not as SwiftUI hovers. The monitor's copy of
                // this modifier is the one from now, so it only counts; the task below reads the current state.
                guard monitor == nil else { return }
                monitor = NSEvent.addLocalMonitorForEvents(matching: [.mouseMoved, .leftMouseDown]) { event in
                    activity += 1
                    return event
                }
            }
            .onDisappear {
                if let monitor { NSEvent.removeMonitor(monitor) }
                monitor = nil
            }
            // Again on every move, and when the film starts (the list gives way to the picture).
            .task(id: "\(activity)-\(hides)") {
                if !isShown { withAnimation(DesignTokens.Motion.snappy) { isShown = true } }
                guard hides else { return }
                try? await Task.sleep(for: .seconds(3))
                guard !Task.isCancelled else { return }
                withAnimation(DesignTokens.Motion.smooth) { isShown = false }
            }
    }
}

/// Loads a place again when the sidebar comes back to it after `PlaceFreshness.lifetime`; its own first load stays its
/// own. Back from a pushed page is not coming back: the place keeps its pages and its scroll.
private struct StaleReload: ViewModifier {
    var action: @MainActor @Sendable () async -> Void
    @State private var loadedAt: Date?
    /// Under a pushed page the place keeps what it shows: Back must find its pages and scroll.
    @State private var isShown = false
    @Environment(\.windowActions) private var actions
    @Environment(\.macPlace) private var place

    func body(content: Content) -> some View {
        content
            .onDisappear { isShown = false }
            .onAppear {
                isShown = true
                guard loadedAt != nil else {
                    loadedAt = Date()
                    return
                }
                // Shown by the sidebar just now, whether or not this place heard the event (a hidden tab may not).
                if let last = actions?.lastPlaceShown, last.place == place, Date().timeIntervalSince(last.date) < 1 {
                    reloadIfStale()
                }
            }
            .onReceive(actions?.placeShown.eraseToAnyPublisher() ?? Empty().eraseToAnyPublisher()) { shown in
                if shown == place, isShown { reloadIfStale() }
            }
    }

    /// Both ways may fire for one move; the first resets the clock, so the second finds the place fresh.
    private func reloadIfStale() {
        let now = Date()
        guard let loadedAt, PlaceFreshness.isStale(since: loadedAt, now: now) else { return }
        self.loadedAt = now
        Task { await action() }
    }
}

/// A sheet the size of its window's content, read once when it opens: from the main window, since the quality sheet it
/// follows may still be key, and a later read can find no window at all while the app is in the background.
private struct WindowSizedSheet<Content: View>: View {
    @ViewBuilder var content: Content
    /// In the background there is no main window; the frontmost of the app's own windows stands in, since the fitted
    /// sheet takes this size as it is.
    @State private var area = (NSApp.mainWindow ?? NSApp.orderedWindows.first { $0.sheetParent == nil && $0.isVisible })?
        .contentLayoutRect.size ?? CGSize(width: 1280, height: 760)

    var body: some View {
        let sized = content
            .frame(minWidth: 800, idealWidth: max(800, area.width), minHeight: 450, idealHeight: max(450, area.height))
        if #available(macOS 15, *) {
            // The sheet's own sizing proposed a form's width (an 800 × 728 player in a 1280 × 820 window); fitted takes
            // the ideal size above, the window's.
            sized.presentationSizing(.fitted)
        } else {
            sized
        }
    }
}

/// The rows in a centred column by the scroll view's margins, not its width: a narrower scroll view drew the toolbar's
/// scroll edge as a band over the column only, and the margins beside it didn't scroll.
private struct ReadableColumn: ViewModifier {
    @State private var width: CGFloat = 0

    func body(content: Content) -> some View {
        content
            .contentMargins(.horizontal, max(0, (width - 720) / 2), for: .scrollContent)
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
    }
}

private struct MacSheet: ViewModifier {
    var exit: LocalizedStringKey?
    var height: CGFloat
    @Environment(\.dismiss) private var dismiss

    func body(content: Content) -> some View {
        content
            .formStyle(.grouped)
            .frame(minWidth: 480, idealWidth: 540, minHeight: min(420, height), idealHeight: height)
            .toolbar {
                if let exit {
                    ToolbarItem(placement: .cancellationAction) {
                        Button(exit) { dismiss() }
                    }
                }
            }
            // Esc closes a sheet whose own way out is «Готово», as it closes the others through their «Отмена».
            .background {
                Button("key_close") { dismiss() }
                    .keyboardShortcut(.cancelAction)
                    .opacity(0)
                    .accessibilityHidden(true)
            }
            .noticeOverlay()
    }
}
#endif

extension SearchFieldPlacement {
    /// A search field that is always shown: under the bar's title on iOS, in the toolbar on the Mac.
    static var alwaysShown: SearchFieldPlacement {
        #if os(iOS)
        .navigationBarDrawer(displayMode: .always)
        #else
        .toolbar
        #endif
    }
}

extension ToolbarItemPlacement {
    /// The trailing end of the navigation bar.
    static var trailingAction: ToolbarItemPlacement {
        #if os(iOS)
        .topBarTrailing
        #else
        .primaryAction
        #endif
    }

    /// «Готово» of a sheet that only shows something: the bar's trailing end on iOS, the sheet's default button at its
    /// foot on the Mac (a Mac sheet has no bar for `.primaryAction`).
    static var sheetDone: ToolbarItemPlacement {
        #if os(iOS)
        .topBarTrailing
        #else
        .confirmationAction
        #endif
    }
}

/// «Править» for a list that reorders. The Mac has no edit mode: its rows are dragged straight away.
struct ListEditButton: View {
    var body: some View {
        #if os(iOS)
        EditButton()
        #else
        EmptyView()
        #endif
    }
}
