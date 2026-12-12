import Foundation

/// 1.6.1's comments of a title: its pages, the likes and the complaints.
struct CommentsService {
    var network = AccountNetwork()

    /// A like's answer: the new count and whether the account's like is in it.
    struct Like: Equatable {
        let count: Int
        let isLiked: Bool
    }

    /// One page of the title's comments, newest first; empty past the last page.
    func page(_ page: Int, of filmId: String) async throws -> [Comment] {
        let answer = try await network.send(network.request("/ajax/get_comments/", .get, [
            "news_id": filmId.getMovieId(), "cstart": String(page), "type": "0", "comment_id": "0", "skin": "hdrezka",
            "t": String(format: "%.0f", Date().timeIntervalSince1970),
        ]))
        return try CommentsParser.parse(answer, mirror: network.settingStore)
    }

    /// Likes the comment, or takes the like back. GET, as the site's script sends it (1.6.1 sends a POST).
    func toggleLike(_ commentId: String) async throws -> Like {
        let json = try accepted(await network.send(network.request("/engine/ajax/comments_like.php", .get, ["id": commentId])))
        guard let count = (json["count"] as? Int) ?? (json["count"] as? String).flatMap(Int.init) else {
            throw PageParseError(missing: "count")
        }
        return Like(count: count, isLiked: json["type"] as? String != "minus")
    }

    func report(_ commentId: String, reason: CommentReportReason, text: String) async throws {
        _ = try accepted(await network.send(network.request("/engine/ajax/complaint.php", .post, [
            "id": commentId, "issue_id": String(reason.rawValue), "text": text, "action": "comments",
        ])))
    }

    /// The site's JSON when it says `success: true`; its reason otherwise.
    private func accepted(_ answer: String) throws -> [String: Any] {
        if let message = answer.siteRefusalMessage() { throw VideoRefusal(message: message) }
        guard let json = (try? JSONSerialization.jsonObject(with: Data(answer.utf8))) as? [String: Any],
              json["success"] as? Bool == true else { throw SiteRefusal() }
        return json
    }
}
