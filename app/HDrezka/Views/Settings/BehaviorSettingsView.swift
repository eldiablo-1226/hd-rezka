import SwiftUI
#if os(macOS)
import AppKit
#endif

/// Behavior page: download destination and background session (locked while downloads run),
/// share menu type, startup page, watch history (0x1000e3658).
struct BehaviorSettingsView: View {
    @Binding var backgroundUrlSession: Bool
    @Binding var saveHistory: Bool
    @Binding var shareMenuVariation: ShareMenuVariation
    @Binding var startupPageVariation: StartupPageVariation
    @Binding var downloadDestination: DownloadDestination
    @EnvironmentObject var downloadManager: DownloadManager
    /// Off by default: the daily check is a request to GitHub (see UpdateCheck).
    @AppStorage("checkForUpdates") private var checkForUpdates: Bool = false

    var body: some View {
        // improvement: no NavigationStack of its own; the screen is pushed onto Profile's stack.
        Group {
            VStack {
                Form {
                    Section(header: Label("key_downloads_settings_footer", systemImage: "square.and.arrow.down"),
                            footer: downloadsFooter) {
                        Picker("key_download_destination", selection: destinationSelection) {
                            ForEach(DownloadDestination.available) { destination in
                                Text(destination.displayName)
                                    .tag(destination)
                            }
                        }
                        .disabled(downloadManager.hasActiveDownloads)
                        #if os(macOS)
                        MacDownloadsFolderRow()
                        #endif
                        // improvement: the Mac has no background session, so no switch for it.
                        #if os(iOS)
                        Toggle(isOn: $backgroundUrlSession) {
                            Text("key_background_url_session")
                        }
                        .disabled(downloadManager.hasActiveDownloads)
                        #endif
                    }
                    Section(header: Label("key_share_menu_header", systemImage: "square.and.arrow.up"),
                            footer: Text("key_shareMenuVariation+description")) {
                        Picker("key_shareMenuVariation", selection: $shareMenuVariation) {
                            Text("key_shareMenuVariation+selectOption")
                                .tag(ShareMenuVariation.selectOption)
                            Text("key_share+with+url")
                                .tag(ShareMenuVariation.url)
                            Text("key_share+with+universal+link")
                                .tag(ShareMenuVariation.universalLink)
                        }
                    }
                    Section(header: Label("key_startup_page", systemImage: "square.grid.2x2"),
                            footer: Text("key_startup_page_footer")) {
                        Picker("key_startup_page", selection: $startupPageVariation) {
                            Text("Now watching")
                                .tag(StartupPageVariation.watching)
                            Text("key_last_releases")
                                .tag(StartupPageVariation.last)
                            Text("key_popular")
                                .tag(StartupPageVariation.popular)
                            Text("key_comingsoon")
                                .tag(StartupPageVariation.soon)
                        }
                    }
                    Section(header: Label("key_section.history", systemImage: "clock"),
                            footer: Text("key_section.history.footer")) {
                        Toggle(isOn: $saveHistory) {
                            Text("key_save_history")
                        }
                    }
                    Section(header: Label("key_update_check_header", systemImage: "arrow.down.app"),
                            footer: Text("key_update_check_footer")) {
                        Toggle(isOn: $checkForUpdates) {
                            Text("key_update_check")
                        }
                    }
                }
                .micaBackground(grouped: true)
            }
            .navigationTitle("key_behavior")
        }
    }

    /// improvement: a `.gallery` saved on the Mac shows as «Приложение», the destination it gets there, and not as an
    /// empty choice. On iOS every destination is offered and the binding is the setting itself.
    private var destinationSelection: Binding<DownloadDestination> {
        Binding(get: { downloadDestination.effective }, set: { downloadDestination = $0 })
    }

    /// The background session's caveat; the Mac has neither the session nor TrollStore.
    @ViewBuilder private var downloadsFooter: some View {
        #if os(iOS)
        Text("key_background_url_session+description")
        #endif
    }
}

#if os(macOS)
/// improvement: the folder «Файлы» saves to on the Mac, chosen with an open panel; Downloads until one is chosen.
private struct MacDownloadsFolderRow: View {
    @EnvironmentObject var downloadManager: DownloadManager
    @AppStorage("macFilesFolder") private var folder: String = ""

    var body: some View {
        LabeledContent("key_downloads_folder") {
            HStack {
                Text(folder.isEmpty ? Self.downloadsName : URL(fileURLWithPath: folder).lastPathComponent)
                    .foregroundStyle(.secondary)
                Button("key_choose_folder") {
                    let panel = NSOpenPanel()
                    panel.canChooseDirectories = true
                    panel.canChooseFiles = false
                    panel.canCreateDirectories = true
                    if panel.runModal() == .OK, let url = panel.url { folder = url.path }
                }
                .disabled(downloadManager.hasActiveDownloads)
            }
        }
    }

    private static var downloadsName: String {
        (try? FileManager.default.url(for: .downloadsDirectory, in: .userDomainMask, appropriateFor: nil, create: false))?
            .lastPathComponent ?? "Downloads"
    }
}
#endif
