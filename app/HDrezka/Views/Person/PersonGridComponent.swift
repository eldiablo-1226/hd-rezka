import SwiftUI

/// All titles of one career block ("more" from PesonHorizontalGrid).
struct PersonGridComponent: View {
    var movies: [MovieSimple]
    var title: LocalizedStringKey
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        ScrollView {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: TitleCardComponent.columnMinimum(typeSize)), spacing: 10)]) {
                ForEach(Array(movies.enumerated()), id: \.element.id) { index, movie in
                    CardLink(id: movie.id) {
                        DetailsView(id: movie.id, preview: movie)
                    } label: {
                        TitleCardComponent(model: movie)
                    }
                    .filmLinkMenu(movie.id)
                    .cascade(index)
                }
            }
            .padding()
            .navigationTitle(title)
            .largeNavigationTitle()
        }
        .micaBackground()
    }
}
