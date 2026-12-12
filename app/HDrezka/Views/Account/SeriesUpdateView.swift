import SwiftUI

/// Followed-series updates grouped by day (body 0x1000170c0, load 0x100018538…).
/// improvement: a system list with a section per day and the screen's title (1.6.0: untitled grey cards, and a lone
/// circle symbol when there was nothing).
struct SeriesUpdateView: View {
    @State var updatesGroup: [SeriesUpdateGroup]? = nil
    /// improvement: a failed request is an error with Retry, not "nothing here" (1.6.0 showed an empty list).
    @State var loadFailure: PageLoadFailure? = nil

    var body: some View {
        content
            // Every state on the screen's Mica, not only the list.
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .micaBackground(grouped: true)
            .navigationTitle("key_series_updates")
            .refreshCommand { await load() }
            .reloadWhenStale { await load() }
    }

    @ViewBuilder
    private var content: some View {
        if let updatesGroup {
            if !updatesGroup.isEmpty {
                List {
                    ForEach(updatesGroup) { group in
                        Section(group.date.trimmingCharacters(in: .whitespaces)) {
                            // By position: two episodes of one series on one day share the series' id.
                            ForEach(group.releasedEpisodes.indices, id: \.self) { index in
                                let episode = group.releasedEpisodes[index]
                                // critique r3 (the TV app opens a new episode on it): «Смотреть», with the row's
                                // episode and voice acting as the choice.
                                NavigationLink {
                                    DetailsView(id: episode.id, opensOnWatch: true, target: episode.target)
                                } label: {
                                    SeriesUpdateCardView(episode: episode)
                                        .highlightHoverEffect()
                                }
                                .filmLinkMenu(episode.id)
                            }
                        }
                    }
                }
            } else {
                ContentUnavailableView("key_nothing+here", systemImage: "bell")
            }
        } else if let loadFailure {
            // Back to the orb, whose task loads the updates again.
            PageLoadFailedView(failure: loadFailure) { self.loadFailure = nil }
        } else {
            LoadingOrb()
                .task(priority: .userInitiated) { await load() }
        }
    }

    /// The first load fills the page or shows why it couldn't; a later one (⌘R, or back after a while on the Mac) keeps
    /// the list until the answer and says only if it failed.
    private func load() async {
        do {
            let groups = try await AccountService().getSeriesUpdates()
            withAnimation(DesignTokens.Motion.contentChange) {
                updatesGroup = groups
                loadFailure = nil
            }
        } catch {
            if updatesGroup == nil {
                withAnimation(DesignTokens.Motion.contentChange) { loadFailure = PageLoadFailure(error: error, statusCode: nil) }
            } else {
                presentFailure("key_refresh_failed")
            }
        }
    }
}
