import SwiftUI

/// TitleGridComponent with iPad cards, which lift under the pointer (CardButtonStyle) (0x100079dfc…0x10007ab78).
struct TitleGridComponentIpad: View {
    var columns: [GridItem] = [GridItem(.adaptive(minimum: 100), spacing: 10)]
    /// At a sidebar place's root (Home), a card's right-click also plays, bookmarks and downloads.
    var offersFilmActions = false
    @EnvironmentObject var network: Network
    @Binding var page: Int
    @State var startPaging: Bool = false

    var body: some View {
        // improvement: a failed first page offers Retry instead of endless skeletons; outside the grid, so it isn't a cell.
        if network.movies.isEmpty && network.moviesLoadFailed {
            PageLoadFailedView(failure: network.moviesLoadFailure) { network.retryMovies() }
                .padding()
        } else {
            if network.movies.isEmpty {
                SlowLoadNotice()
                    .padding(.horizontal)
            }
            LazyVGrid(columns: columns) {
                ForEach(Array(network.movies.enumerated()), id: \.element.id) { index, movie in
                    CardLink(id: movie.id) {
                        DetailsView(id: movie.id, preview: movie)
                    } label: {
                        TitleCardComponentIpad(model: movie)
                    }
                    .filmLinkMenu(movie.id, offersActions: offersFilmActions)
                    .cascade(index)
                }
                // improvement: shimmer cards until the first page arrives (1.6.0 showed an empty screen).
                if network.movies.isEmpty {
                    ForEach(0..<12, id: \.self) { _ in
                        TitleCardComponentIpad(model: .placeholder)
                            .redacted(reason: .placeholder)
                            .accessibilityHidden(true)
                    }
                }
                // improvement: no paging cell under the skeletons, or a Retry would also request the next page.
                if startPaging && !network.movies.isEmpty && !network.pageFailed && !network.reachedEnd {
                    // improvement: Network asks for the page after the last one it has, one at a time (`fetchNextPage`).
                    Color.clear.onAppear { network.fetchNextPage() }
                }
            }
            // The skeletons fade as the first page's cards rise into their places.
            .animation(DesignTokens.Motion.smooth, value: network.movies.isEmpty)
            .padding()
            .onAppear {
                DispatchQueue.main.asyncAfter(deadline: .now() + 3) {
                    Task { startPaging = true }
                }
            }
            // improvement: a later page that failed says so under the grid; Retry asks for it again.
            if network.pageFailed && !network.movies.isEmpty {
                Button("key_retry") { network.retryNextPage() }
                    .secondaryButtonStyle()
                    .tint(.primary)
                    .padding(.bottom)
            }
        }
    }
}
