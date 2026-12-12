import SwiftUI

/// iPhone grid of full search results (`network.search`).
struct SearchGridComponent: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    @EnvironmentObject var network: Network
    /// improvement: asked when the last card shows; the results page on.
    var loadMore: () -> Void = {}

    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: TitleCardComponent.columnMinimum(typeSize, phone: 110)), spacing: 10)]) {
            ForEach(Array(network.search.enumerated()), id: \.element.id) { index, movie in
                CardLink(id: movie.id) {
                    DetailsView(id: movie.id, preview: movie)
                } label: {
                    TitleCardComponent(model: movie)
                        .onAppear { if movie == network.search.last { loadMore() } }
                }
                .cascade(index)
            }
        }
        .padding()
    }
}
