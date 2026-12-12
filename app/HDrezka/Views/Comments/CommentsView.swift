import SwiftUI

/// The comments of a title, newest first, replies under what they answer (1.6.1's CommentsView; a system list here).
struct CommentsView: View {
    var filmId: String
    var service = CommentsService()
    @AppStorage("isLoggedIn") private var isLoggedIn = false
    /// Signed in once, but not on this mirror any more.
    @AppStorage("sessionExpired") private var sessionExpired = false
    @State private var comments: [Comment] = []
    @State private var cursor = PageCursor()
    /// Bumped by `reload`: a page asked for before it is not this list's any more.
    @State private var generation = 0
    @State private var failure: PageLoadFailure?
    /// The comment whose like is on its way.
    @State private var liking: Comment.ID?
    @State private var likeRefusal: String?
    @State private var isLikeRefused = false
    @State private var reported: Comment?
    @State private var isPresentingLogin = false
    @State private var didSignIn = false

    var body: some View {
        List {
            ForEach(comments) { comment in
                CommentRow(comment: comment, isLiking: liking == comment.id,
                           like: { like(comment) }, report: { reported = comment })
                    .onAppear {
                        if comment.id == comments.last?.id { loadNext() }
                    }
                    // A plain list's rows lie on the page's Mica; their own white drew strips across it.
                    .listRowBackground(Color.clear)
            }
            if !comments.isEmpty {
                if cursor.failed {
                    Button("key_retry") { loadNext(retrying: true) }
                        .frame(maxWidth: .infinity)
                        .listRowBackground(Color.clear)
                } else if cursor.isLoading {
                    ProgressView()
                        .frame(maxWidth: .infinity)
                        .listRowBackground(Color.clear)
                }
            }
        }
        .listStyle(.plain)
        .readableColumn()
        .micaBackground()
        .overlay {
            if comments.isEmpty { emptyState }
        }
        .navigationTitle("key_comments")
        .inlineNavigationTitle()
        .onLoad { loadNext() }
        .alert("key_comment_like_failed", isPresented: $isLikeRefused, presenting: likeRefusal) { _ in
        } message: { Text(verbatim: $0) }
        .sheet(item: $reported) { comment in
            CommentReportSheet(comment: comment, service: service)
                .presentationDetents([.medium, .large])
                .acrylicSheetBackground()
                .macSheet(exit: nil, height: 400)
        }
        .sheet(isPresented: $isPresentingLogin, onDismiss: {
            if didSignIn {
                didSignIn = false
                reload()
            }
        }) {
            NavigationStack {
                LogInView(accountService: AccountService(), onLoggedIn: { didSignIn = true })
            }
            .presentationDetents([.medium])
            .presentationDragIndicator(.visible)
            .acrylicSheetBackground()
            .macSheet(height: 340)
        }
    }

    @ViewBuilder
    private var emptyState: some View {
        if let failure {
            PageLoadFailedView(failure: failure) { loadNext(retrying: true) }
        } else if cursor.reachedEnd {
            ContentUnavailableView("key_comments_empty", systemImage: "bubble.left.and.bubble.right")
        } else {
            VStack(spacing: DesignTokens.space16) {
                LoadingOrb()
                SlowLoadNotice()
            }
        }
    }

    /// Signed in from here: the likes are the account's now.
    private func reload() {
        generation += 1
        comments = []
        cursor = PageCursor()
        loadNext()
    }

    private func loadNext(retrying: Bool = false) {
        guard let page = retrying ? cursor.retry() : cursor.next() else { return }
        failure = nil
        let asked = generation
        Task {
            do {
                let loaded = try await service.page(page, of: filmId)
                guard asked == generation else { return }
                // A comment written meanwhile moves the last of one page to the top of the next.
                let known = Set(comments.map(\.id))
                comments += loaded.filter { !known.contains($0.id) }
                cursor.finish(page: page, items: loaded.count, isEnd: true)
            } catch {
                guard asked == generation else { return }
                failure = PageLoadFailure(error: error, statusCode: nil)
                cursor.finish(page: page, items: 0, isEnd: false)
            }
        }
    }

    private func like(_ comment: Comment) {
        guard isLoggedIn, !sessionExpired else {
            isPresentingLogin = true
            return
        }
        guard liking == nil else { return }
        liking = comment.id
        Task {
            defer { liking = nil }
            do {
                let answer = try await service.toggleLike(comment.id)
                guard let index = comments.firstIndex(where: { $0.id == comment.id }) else { return }
                comments[index].likes = answer.count
                comments[index].isLiked = answer.isLiked
            } catch let refusal as VideoRefusal {
                likeRefusal = refusal.message
                isLikeRefused = true
            } catch {
                presentFailure("key_comment_like_failed")
            }
        }
    }
}

struct CommentRow: View {
    var comment: Comment
    var isLiking = false
    var like: () -> Void = {}
    var report: () -> Void = {}
    @Environment(\.dynamicTypeSize) private var typeSize
    @ScaledMetric(relativeTo: .subheadline) private var avatarSize: CGFloat = 32

    var body: some View {
        VStack(alignment: .leading, spacing: DesignTokens.space8) {
            header
            ForEach(Array(comment.body.enumerated()), id: \.offset) { _, passage in
                switch passage {
                case .text(let text): Text(text)
                case .spoiler(let text): SpoilerText(text: text)
                }
            }
            actions
        }
        .padding(.leading, Self.indent(depth: comment.depth, isAccessibilitySize: typeSize.isAccessibilitySize))
        .frame(maxWidth: .infinity, alignment: .leading)
        // The whole width: the list starts the line at the row's first text, under the name.
        .alignmentGuide(.listRowSeparatorLeading) { $0[.leading] }
    }

    /// A reply's step to the right. The fifth answer in a row and the ones after it stay in one column, and large text gets
    /// one small step, so the words keep their width.
    static func indent(depth: Int, isAccessibilitySize: Bool) -> CGFloat {
        isAccessibilitySize ? CGFloat(min(depth, 1)) * DesignTokens.space8 : CGFloat(min(depth, 4)) * DesignTokens.space16
    }

    private var header: some View {
        HStack(spacing: DesignTokens.space8) {
            AsyncImage(url: comment.photo) { image in
                image.resizable().scaledToFill()
            } placeholder: {
                Image(systemName: "person.crop.circle.fill")
                    .resizable()
                    .foregroundStyle(.quaternary)
            }
            .frame(width: avatarSize, height: avatarSize)
            .clipShape(Circle())
            .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: DesignTokens.space4) {
                    Text(verbatim: comment.author)
                        .font(.subheadline.weight(.semibold))
                    if comment.isAdmin {
                        Image(systemName: "checkmark.seal.fill")
                            .font(.caption)
                            .foregroundStyle(Color.accentColor)
                    }
                }
                Text(verbatim: comment.date)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text(verbatim: spokenHeader))
        }
    }

    /// "Ответ, Имя, Администрация сайта, 8 декабря 2026 22:18": on screen the indent and the seal say two of them.
    private var spokenHeader: String {
        [comment.depth > 0 ? String(localized: "key_comment_reply") : nil, comment.author,
         comment.isAdmin ? String(localized: "key_comment_admin") : nil, comment.date]
            .compactMap { $0 }.joined(separator: ", ")
    }

    private var actions: some View {
        HStack {
            Button(action: like) {
                // Not a Label: a list sets its icon in the accent and far from the number.
                HStack(spacing: DesignTokens.space4) {
                    Image(systemName: comment.isLiked ? "hand.thumbsup.fill" : "hand.thumbsup")
                    Text(verbatim: String(comment.likes))
                        .monospacedDigit()
                }
                .foregroundStyle(comment.isLiked ? Color.accentColor : Color.secondary)
                .frame(minWidth: DesignTokens.minTarget, minHeight: DesignTokens.minTarget, alignment: .leading)
                .contentShape(Rectangle())
            }
            .disabled(comment.isOwn || isLiking)
            .accessibilityLabel(Text("key_comment_like \(comment.likes)"))
            .accessibilityAddTraits(comment.isLiked ? [.isSelected] : [])
            Spacer()
            Menu {
                Button(action: report) {
                    Label("key_report", systemImage: "exclamationmark.bubble")
                }
            } label: {
                Image(systemName: "ellipsis")
                    .frame(width: DesignTokens.minTarget, height: DesignTokens.minTarget)
                    .contentShape(Rectangle())
            }
            .tint(.secondary)
            .accessibilityLabel(Text("key_comment_actions"))
        }
        .font(.subheadline)
        // Two controls in one row of the list: each takes its own tap.
        .buttonStyle(.borderless)
    }
}

/// A spoiler behind its own button, as the site folds it. 1.6.1 draws moving dust over the words.
private struct SpoilerText: View {
    let text: AttributedString
    @State private var isShown = false

    var body: some View {
        if isShown {
            Text(text)
        } else {
            Button {
                isShown = true
            } label: {
                HStack(spacing: DesignTokens.space4) {
                    Image(systemName: "eye.slash")
                        .accessibilityHidden(true)
                    Text("key_comment_spoiler")
                }
                .font(.subheadline)
                .frame(minHeight: DesignTokens.minTarget)
                .contentShape(Rectangle())
            }
            .buttonStyle(.borderless)
        }
    }
}
