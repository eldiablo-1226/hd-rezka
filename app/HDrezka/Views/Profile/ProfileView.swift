import SwiftUI

/// Profile tab: login/register when logged out, otherwise the premium card and the account sections; the toolbar holds
/// settings (0x1000f7c78). improvement: logout moved to the end of Settings, so the first toolbar slot is no longer an
/// unlabeled destructive action. critique r2: «Загрузки» is a row of the list, signed in or not, as the library in
/// Music and Podcasts has one; it was an unlabelled arrow in the bar's far corner, beside the gear.
struct ProfileView: View {
    @AppStorage("isLoggedIn") var isLoggedIn: Bool = false
    @AppStorage("sessionExpired") var sessionExpired: Bool = false
    @AppStorage("hasPremium") var hasPremium: String = ""
    @AppStorage("mirror") var settingStore: String = DefaultSettings.mirror
    @AppStorage("remoteVersion") var remoteVersion: String = ""
    @AppStorage("hideNotch") var isHidingNotch: Bool = false
    @AppStorage("useInfuse") var useInfuse: Bool = false
    @AppStorage("showVotesCount") var showVotesCount: Bool = false
    @AppStorage("shareMenuVariation") var shareMenuVariation: ShareMenuVariation = .url
    @AppStorage("startupPageVariation") var startupPageVariation: StartupPageVariation = .watching
    @AppStorage("background_url_session") var backgroundUrlSession: Bool = true
    @AppStorage("autoplayNextEpisode") var autoplayNextEpisode: Bool = true
    @AppStorage("preferredQuality") var preferredQuality: PlayerQualityPreference = .ask
    @AppStorage("saveHistory") var saveHistory: Bool = true
    @AppStorage("preferOriginalTitle") var preferOriginalTitle: Bool = false
    @AppStorage("downloadDestination") var downloadDestination: DownloadDestination = .app
    @Binding var isPresentedDetail: Bool
    @Binding var id: String
    @EnvironmentObject var downloadManager: DownloadManager
    @State private var isPresentingLogin = false
    @State private var isPresentingRegister = false
    #if os(macOS)
    @State private var isConfirmingLogout = false
    #endif

    var body: some View {
        NavigationStack {
            sections {
                if isLoggedIn {
                    accountSections
                } else {
                    loginPrompt
                }
                #if os(macOS)
                if Self.listsLibrary {
                    downloadsSection
                }
                if isLoggedIn {
                    logoutSection
                }
                #else
                downloadsSection
                #endif
            }
            .navigationTitle("key_profile")
            .toolbar {
                ToolbarItem(placement: .trailingAction) {
                    #if os(macOS)
                    // improvement: the Mac's settings are the app's Settings window (⌘,), not a page pushed here.
                    SettingsLink {
                        Label("key_settings", systemImage: "gear")
                            .labelStyle(.iconOnly)
                    }
                    .help(Text("key_settings"))
                    #else
                    // improvement: a named icon (VoiceOver read the symbol's name).
                    NavigationLink(destination:
                        SettingsView(
                            settingStore: $settingStore,
                            remoteVersion: $remoteVersion,
                            isHidingNotch: $isHidingNotch,
                            useInfuse: $useInfuse,
                            showVotesCount: $showVotesCount,
                            shareMenuVariation: $shareMenuVariation,
                            startupPageVariation: $startupPageVariation,
                            backgroundUrlSession: $backgroundUrlSession,
                            autoplayNextEpisode: $autoplayNextEpisode,
                            preferredQuality: $preferredQuality,
                            saveHistory: $saveHistory,
                            preferOriginalTitle: $preferOriginalTitle,
                            downloadDestination: $downloadDestination)) {
                        Label("key_settings", systemImage: "gear")
                            .labelStyle(.iconOnly)
                    }
                    #endif
                }
            }
            .navigationDestination(isPresented: $isPresentingLogin) {
                LogInView(accountService: AccountService())
            }
            .navigationDestination(isPresented: $isPresentingRegister) {
                RegisterView()
            }
            .navigationDestination(isPresented: $isPresentedDetail) {
                DetailsView(id: id)
            }
        }
    }

    /// The page's sections: a list on iOS; on the Mac a grouped form, as System Settings shows an account.
    @ViewBuilder
    private func sections<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        #if os(macOS)
        Form { content() }
            .formStyle(.grouped)
            .readableColumn()
            .micaBackground(grouped: true)
        #else
        List { content() }
        .micaBackground(grouped: true)
        #endif
    }

    // Files on this device need no account.
    private var downloadsSection: some View {
        Section {
            NavigationLink(destination: DownloadsView()) {
                LabeledContent {
                    downloadsValue
                } label: {
                    Label("Downloads", systemImage: "arrow.down.circle")
                }
            }
        }
    }

    #if os(macOS)
    /// The account's lists and «Загрузки» as rows; from macOS 15 they are the sidebar's «Медиатека» instead.
    private static var listsLibrary: Bool {
        if #available(macOS 15, *) { return false }
        return true
    }

    /// The Mac's Settings window holds the app's pages, not the account: the account and its logout stay here, a row
    /// with its button at the end, as System Settings shows an account. A lone logout button looked like a stray one.
    private var logoutSection: some View {
        Section {
            LabeledContent {
                Button("key_logout", role: .destructive) {
                    isConfirmingLogout = true
                }
                .confirmationDialog("key_logout_description", isPresented: $isConfirmingLogout,
                                    titleVisibility: .visible) {
                    Button("key_logout", role: .destructive) {
                        // AccountNetwork.logout drops the session cookies, then sends GET /logout with them.
                        Task {
                            try? await AccountService().logout()
                        }
                        isLoggedIn = false
                    }
                }
            } label: {
                if sessionExpired {
                    Label("key_account", systemImage: "person.crop.circle")
                } else {
                    Label("key_signed_in", systemImage: "person.crop.circle.badge.checkmark")
                }
            }
        }
    }
    #endif

    /// How many files are ready to watch, and the system spinner while one is on its way.
    private var downloadsValue: some View {
        let ready = downloadManager.downloads.filter { $0.state == .completed }.count
        return HStack(spacing: DesignTokens.space8) {
            if downloadManager.hasActiveDownloads {
                ProgressView()
            }
            Text(ready, format: .number)
                .monospacedDigit()
        }
    }

    /// improvement: a system list. 1.6.0 drew a grey card per section, each with a line of description the people
    /// who use this app don't need.
    @ViewBuilder
    private var accountSections: some View {
        if sessionExpired {
            sessionExpiredSection
        }
        if let status = PremiumStatus(raw: hasPremium) {
            Section {
                PremiumCard(status: status)
            }
        }
        #if os(macOS)
        if Self.listsLibrary {
            librarySection
        }
        #else
        librarySection
        #endif
    }

    /// improvement: the site answers this account as a guest (an expired session, or another mirror's): Profile says so
    /// and offers «Войти снова». It said «Вход выполнен» over lists that came back empty.
    private var sessionExpiredSection: some View {
        Section {
            Button("key_sign_in_again") {
                isPresentingLogin = true
            }
        } header: {
            Text("key_session_expired")
        } footer: {
            Text("key_session_expired_hint")
        }
    }

    private var librarySection: some View {
        Section {
            NavigationLink(destination: WatchLaterView().environmentObject(AccountParser())) {
                Label("key_watch_later", systemImage: "clock")
            }
            NavigationLink(destination: BookmarksView().environmentObject(AccountParser())) {
                Label("key_bookmarks", systemImage: "bookmark")
            }
            NavigationLink(destination: SeriesUpdateView()) {
                // improvement: a plain bell; bell.badge drew a "new" dot whether or not a series had new episodes.
                Label("key_series_updates", systemImage: "bell")
            }
        }
    }

    /// improvement: a row of the list over «Загрузки», so it scrolls instead of truncating at accessibility sizes. Buttons
    /// that push, not links: in a list row each styled button keeps its own tap.
    private var loginPrompt: some View {
        Section {
            VStack(spacing: DesignTokens.space8) {
                Text("key_not_logged_in")
                    .font(.title)
                    .bold()
                Text("key_login_description")
                    .multilineTextAlignment(.center)
                    .padding(.bottom, DesignTokens.space8)
                // improvement: system buttons; 1.6.0 drew its own rounded rectangle behind accent text.
                Button {
                    isPresentingLogin = true
                } label: {
                    Text("login")
                        .frame(maxWidth: 280)
                }
                .primaryButtonStyle()
                // The fill, not the tint: white on the dark-mode tint is about 3:1.
                .tint(Color("AccentFill"))
                .controlSize(.large)
                Text("Or")
                    .foregroundStyle(.secondary)
                Button {
                    isPresentingRegister = true
                } label: {
                    Text("key_register")
                        .frame(maxWidth: 280)
                }
                .secondaryButtonStyle()
                .tint(.primary)
                .controlSize(.large)
            }
            // The bordered styles before iOS 26; glass is a capsule there.
            .buttonBorderShape(.roundedRectangle(radius: DesignTokens.radiusButton))
            .frame(maxWidth: .infinity)
            .listRowBackground(Color.clear)
        }
    }
}
