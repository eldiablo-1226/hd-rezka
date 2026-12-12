#if os(macOS)
import SwiftUI

/// The window's selected sidebar place, for the menu bar.
struct SelectedTabKey: FocusedValueKey {
    typealias Value = Binding<AppTab>
}

/// The window's actions (WindowActions), so ⌘R and ⌘F reach the window in front only.
struct WindowActionsKey: FocusedValueKey {
    typealias Value = WindowActions
}

extension FocusedValues {
    var selectedTab: Binding<AppTab>? {
        get { self[SelectedTabKey.self] }
        set { self[SelectedTabKey.self] = newValue }
    }

    var windowActions: WindowActions? {
        get { self[WindowActionsKey.self] }
        set { self[WindowActionsKey.self] = newValue }
    }
}

/// improvement: the menu bar goes where the sidebar goes, with the keys Mac apps use (⌘1–⌘8 for places, ⌘F to find).
/// Without a window in front the items are off; macOS 14, whose window has no sidebar (ContentViewIpad), has no menu.
struct MacCommands: Commands {
    @FocusedBinding(\.selectedTab) private var tab: AppTab?
    @FocusedValue(\.windowActions) private var actions: WindowActions?
    /// The library's places are in the sidebar only while signed in.
    @AppStorage("isLoggedIn") private var isLoggedIn = false

    var body: some Commands {
        if Self.hasSidebar {
            // improvement: ⌘1–⌘8 in the sidebar's order; ⌘3 opened «Профиль», the fourth place, and the library had none.
            CommandMenu("key_go") {
                place("Home", .home, key: "1")
                place("key_catalog", .catalog, key: "2")
                place("Search", .search, key: "3")
                place("key_profile", .profile, key: "4")
                Divider()
                place("key_watch_later", .watchLater, key: "5", needsAccount: true)
                place("key_bookmarks", .bookmarks, key: "6", needsAccount: true)
                place("key_updates", .updates, key: "7", needsAccount: true)
                place("Downloads", .downloads, key: "8")
                Divider()
                // «Найти» opens the search place with the cursor in its field.
                Button("key_find") {
                    tab = .search
                    actions?.findSearch.send()
                }
                .keyboardShortcut("f")
                .disabled(tab == nil)
            }
            // improvement: «Обновить» for the place on screen, which a Mac can't pull.
            CommandGroup(after: .toolbar) {
                Button("key_refresh") {
                    actions?.refresh.send()
                }
                .keyboardShortcut("r")
                .disabled(actions == nil)
            }
        }
    }

    /// ContentViewMac's sidebar. A Bool, not `if #available`: the builder's availability branch needs macOS 14.5.
    private static var hasSidebar: Bool {
        if #available(macOS 15, *) { return true }
        return false
    }

    private func place(_ title: LocalizedStringKey, _ value: AppTab, key: KeyEquivalent,
                       needsAccount: Bool = false) -> some View {
        Button(title) { tab = value }
            .keyboardShortcut(key)
            .disabled(tab == nil || (needsAccount && !isLoggedIn))
    }
}
#endif
