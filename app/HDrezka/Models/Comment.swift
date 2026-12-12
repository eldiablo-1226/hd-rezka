import Foundation

/// One comment of a title's page. 1.6.1 keeps replies inside the comment they answer; here the page's own order with a
/// depth, which a list shows as it is.
struct Comment: Identifiable, Equatable {
    /// A stretch of the text; the site folds a spoiler under its own caption.
    enum Passage: Equatable {
        case text(AttributedString)
        case spoiler(AttributedString)
    }

    let id: String
    let author: String
    let date: String
    /// nil for the site's placeholder.
    let photo: URL?
    let body: [Passage]
    /// 0 for a comment, 1 for a reply to it, and so on.
    let depth: Int
    let isAdmin: Bool
    /// The account's own comment, which the site lets nobody like from that account.
    let isOwn: Bool
    var likes: Int
    var isLiked: Bool
}

/// A complaint's reason; the raw value is the site's `issue_id` (script.673.js, `#ps-report-issues-comment`), not the one
/// of a complaint about a video.
enum CommentReportReason: Int, CaseIterable, Identifiable {
    case obscene = 1
    case insulting = 2
    case flood = 3
    case spoiler = 4
    case other = 0

    var id: Self { self }

    /// The site asks for at least three letters with «Другое» and for nothing with the rest.
    func accepts(_ text: String) -> Bool {
        self != .other || text.trimmingCharacters(in: .whitespacesAndNewlines).count >= 3
    }
}
