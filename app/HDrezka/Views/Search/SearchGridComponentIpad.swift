import SwiftUI

/// iPad grid of full search results (`network.search`).
struct SearchGridComponentIpad: View {
    var columns: [GridItem] = [GridItem(.adaptive(minimum: 150), spacing: 16)]
    @EnvironmentObject var network: Network
    /// improvement: asked when the last card shows; the results page on.
    var loadMore: () -> Void = {}

    var body: some View {
        LazyVGrid(columns: columns) {
            ForEach(Array(network.search.enumerated()), id: \.element.id) { index, movie in
                CardLink(id: movie.id) {
                    DetailsView(id: movie.id, preview: movie)
                } label: {
                    TitleCardComponentIpad(model: movie)
                        .onAppear { if movie == network.search.last { loadMore() } }
                }
                .filmLinkMenu(movie.id, offersActions: true)
                .cascade(index)
            }
        }
        .padding()
    }
}
