import SwiftUI

/// improvement: a page of the site's catalogue (a genre, «Лучшие», Новинки, Анонсы, a studio's collection) as Home's
/// grid, with its skeletons, paging, Retry and pull to refresh: a Network of its own pages through the page's path.
struct CatalogListingView: View {
    let title: String
    /// What a «Лучшие» listing was narrowed to («Драмы · 2026»).
    var subtitle: String?
    /// Whether the listing offers the site's sort filter (Home's menu); «Лучшие» and studios don't.
    let filtersBySort: Bool
    @StateObject private var network: Network
    @State private var page = 0
    /// The site's own order for a listing is its "last" filter, so it is the default.
    @State private var variation = StartupPageVariation.last

    init(title: String, subtitle: String? = nil, path: String, sorts: Bool = true) {
        self.title = title
        self.subtitle = subtitle
        filtersBySort = sorts
        _network = StateObject(wrappedValue: Network(listingPath: path))
    }

    /// Empty for the default order, so an unfiltered listing asks for exactly the URL it always did.
    private var filter: String {
        filtersBySort && variation != .last ? HomeView.filter(for: variation) : ""
    }

    var body: some View {
        ScrollView {
            if let subtitle {
                Text(subtitle)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal)
            }
            if filtersBySort {
                HomeView.listingMenu($variation)
                    .padding(.horizontal)
            }
            if !Platform.usesCompactLayout {
                TitleGridComponentIpad(columns: [GridItem(.adaptive(minimum: 160), spacing: 16)], page: $page)
            } else {
                TitleGridComponent(page: $page)
            }
        }
        .micaBackground()
        .navigationTitle(title)
        .environmentObject(network)
        .placeRefreshable {
            HomeView.refresh(network, page: $page, filter: filter)
            await network.nextPageArrival()
        }
        .refreshFailureNotice(network)
        // As on Home: page 1 is fetched through onChange.
        .onLoad { page = 1 }
        .onChange(of: page) { _, page in
            Task { try await network.fetchMovies(page: page, filter: filter) }
        }
        .onChange(of: variation) {
            network.movies.removeAll()
            HomeView.refresh(network, page: $page, filter: filter)
        }
    }
}
