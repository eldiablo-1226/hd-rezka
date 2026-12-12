import XCTest
import SwiftUI
@testable import HDrezka

/// The title page's comments (1.6.1's CommentsView). The fixture keeps the site's markup of 2026-12-10, its unclosed list items
/// included; the names and the texts are made up.
final class CommentsTests: XCTestCase {
    private func fixture() throws -> String {
        try String(contentsOf: URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .appendingPathComponent("Fixtures/comments-page.json"), encoding: .utf8)
    }

    private func comments() throws -> [Comment] {
        try CommentsParser.parse(fixture(), mirror: "mirror.test")
    }

    /// What a passage reads, without its styles.
    private func plain(_ passages: [Comment.Passage]) -> [String] {
        passages.map {
            switch $0 {
            case .text(let text): String(text.characters)
            case .spoiler(let text): "[" + String(text.characters) + "]"
            }
        }
    }

    // MARK: - Parsing

    func testEachCommentIsReadOnceInThePagesOrder() throws {
        let comments = try comments()
        XCTAssertEqual(comments.map(\.id), ["101", "102", "103", "104", "105"])
        XCTAssertEqual(comments.map(\.depth), [0, 1, 2, 0, 0], "a reply keeps its place in the thread")
        XCTAssertEqual(comments.map(\.author), ["Зритель А", "Администрация", "Зритель Б", "Зритель В", "Зритель Г"])
        XCTAssertEqual(comments.map(\.date).prefix(2), ["сегодня, 00:49", "8 декабря 2026 22:18"])
    }

    func testLikesAndWhoMayGiveThem() throws {
        let comments = try comments()
        XCTAssertEqual(comments.map(\.likes), [3, 4, 0, 0, 0])
        XCTAssertEqual(comments.map(\.isLiked), [false, true, false, false, false], "`disabled` is the account's own like")
        XCTAssertEqual(comments.map(\.isOwn), [false, false, true, false, false], "`self-disabled` is the account's own comment")
        XCTAssertEqual(comments.map(\.isAdmin), [false, true, false, false, false])
    }

    func testThePlaceholderAvatarIsNoPhoto() throws {
        XCTAssertEqual(try comments().map(\.photo?.lastPathComponent), [nil, nil, "example.jpg", nil, nil])
    }

    func testSpoilersAreKeptApartFromTheText() throws {
        let comments = try comments()
        XCTAssertEqual(plain(comments[2].body), ["До спойлера", "[герой уходит]", ". После", "[и возвращается]"])
        XCTAssertEqual(plain(comments[3].body), ["[Только спойлер]"], "the site's «спойлер» caption is not the text")
    }

    func testASpoilerInsideASpoilerStaysHiddenAndAQuoteStandsApart() throws {
        func parse(_ text: String) throws -> [String] {
            let html = "<li class=\"comments-tree-item\" data-id=\"1\" data-indent=\"0\"><div id=\"comment-id-1\"><div class=\"text\"><div>\(text)</div></div></div></li>"
            let answer = try JSONSerialization.data(withJSONObject: ["comments": html])
            return plain(try XCTUnwrap(CommentsParser.parse(String(decoding: answer, as: UTF8.self), mirror: "mirror.test").first).body)
        }
        XCTAssertEqual(try parse(#"<div class="text_spoiler">Он <div class="title_spoiler">спойлер</div><div class="text_spoiler">жив</div></div>!"#),
                       ["[Он \nжив]", "!"])
        XCTAssertEqual(try parse(#"<div class="quote">Чужие слова</div>Ответ"#), ["Чужие слова\nОтвет"])
        XCTAssertEqual(try parse("<p>Один</p> <p>Два</p>"), ["Один\nДва"], "the space between two blocks is not a line")
    }

    func testTheTextKeepsLineBreaksStylesAndWebLinksOnly() throws {
        guard case .text(let text) = try XCTUnwrap(try comments().first?.body.first) else { return XCTFail("text") }
        XCTAssertEqual(String(text.characters), "Первая строка & важное\nТрейлер смотреть, фильм и кнопка")
        let bold = text.runs.filter { $0.inlinePresentationIntent == .stronglyEmphasized }.map { String(text[$0.range].characters) }
        XCTAssertEqual(bold, ["важное"])
        // A comment is a stranger's text: only web addresses open.
        XCTAssertEqual(text.runs.compactMap(\.link).map(\.absoluteString), ["https://youtu.be/abc", "https://mirror.test/films/1-x.html"])
    }

    func testAnAnswerThatIsNotTheSitesJSONFails() {
        XCTAssertThrowsError(try CommentsParser.parse("Hacking attempt! :#4", mirror: "mirror.test"))
        XCTAssertEqual(try CommentsParser.parse(#"{"navigation":"","comments":"","last_update_id":0}"#, mirror: "mirror.test"), [],
                       "past the last page the site answers with no comments")
    }

    // MARK: - Requests

    func testThePageRequest() async throws {
        let network = SpyCommentsNetwork(answer: try fixture())
        let page = try await CommentsService(network: network).page(2, of: "https://a.example/series/thriller/646-name-2008.html")
        XCTAssertEqual(page.count, 5)
        let request = try XCTUnwrap(network.sent.first)
        let url = try XCTUnwrap(request.url.flatMap { URLComponents(url: $0, resolvingAgainstBaseURL: false) })
        XCTAssertEqual(request.httpMethod, "GET")
        XCTAssertEqual(url.host, "mirror.test")
        XCTAssertEqual(url.path, "/ajax/get_comments/")
        var query = Dictionary(uniqueKeysWithValues: (url.queryItems ?? []).map { ($0.name, $0.value) })
        XCTAssertNotNil(query.removeValue(forKey: "t") ?? nil)
        XCTAssertEqual(query, ["news_id": "646", "cstart": "2", "type": "0", "comment_id": "0", "skin": "hdrezka"])
    }

    func testALikeIsSentAsTheSiteSendsItAndFollowsItsAnswer() async throws {
        let network = SpyCommentsNetwork(answer: #"{"success":true,"count":5,"type":"plus"}"#)
        let service = CommentsService(network: network)
        let liked = try await service.toggleLike("101")
        XCTAssertEqual(liked, CommentsService.Like(count: 5, isLiked: true))
        XCTAssertEqual(network.sent.first?.url?.absoluteString, "https://mirror.test/engine/ajax/comments_like.php?id=101")
        XCTAssertEqual(network.sent.first?.httpMethod, "GET")
        network.answer = #"{"success":true,"count":"4","type":"minus"}"#
        let taken = try await service.toggleLike("101")
        XCTAssertEqual(taken, CommentsService.Like(count: 4, isLiked: false), "the second tap takes the like back")
    }

    func testARefusedLikeSaysWhy() async {
        let service = CommentsService(network: SpyCommentsNetwork(answer: #"{"success":false,"message":"Нужно <b>войти</b>"}"#))
        do {
            _ = try await service.toggleLike("101")
            XCTFail("a refusal is not a like")
        } catch {
            XCTAssertEqual((error as? VideoRefusal)?.message, "Нужно войти")
        }
    }

    func testAReportCarriesTheSitesIssueNumber() async throws {
        let network = SpyCommentsNetwork(answer: #"{"success":true}"#)
        try await CommentsService(network: network).report("101", reason: .other, text: "Реклама & ссылки")
        let request = try XCTUnwrap(network.sent.first)
        XCTAssertEqual(request.httpMethod, "POST")
        XCTAssertEqual(request.url?.absoluteString, "https://mirror.test/engine/ajax/complaint.php")
        let body = try XCTUnwrap(request.httpBody.flatMap { String(data: $0, encoding: .utf8) })
        let fields = Dictionary(uniqueKeysWithValues: try XCTUnwrap(URLComponents(string: "?" + body)?.queryItems).map { ($0.name, $0.value) })
        XCTAssertEqual(fields, ["id": "101", "issue_id": "0", "text": "Реклама & ссылки", "action": "comments"])
        // script.673.js, `#ps-report-issues-comment`.
        XCTAssertEqual(CommentReportReason.allCases.map(\.rawValue), [1, 2, 3, 4, 0])
    }

    func testAReportTheSiteDidNotTakeFails() async {
        for answer in [#"{"success":false,"message":"Уже отправлено"}"#, "<html>block page</html>"] {
            do {
                try await CommentsService(network: SpyCommentsNetwork(answer: answer)).report("101", reason: .flood, text: "")
                XCTFail("not sent: \(answer)")
            } catch {}
        }
    }

    func testOnlyAnotherReasonNeedsWords() {
        XCTAssertTrue(CommentReportReason.spoiler.accepts(""))
        XCTAssertFalse(CommentReportReason.other.accepts(" ab "), "the site wants at least three letters")
        XCTAssertTrue(CommentReportReason.other.accepts("abc"))
    }

    // MARK: - Screen

    #if os(iOS)  // reads the accessibility tree
    @MainActor
    func testTheScreenShowsTheLoadedCommentsAndKeepsSpoilersShut() async throws {
        let wasOn = try setAccessibilityAutomation(true)
        defer { _ = try? setAccessibilityAutomation(wasOn) }
        let network = SpyCommentsNetwork(answer: try fixture())
        let hosted = HostedView(NavigationStack {
            CommentsView(filmId: "https://a.example/films/x/646-name.html", service: CommentsService(network: network))
        })
        defer { hosted.close() }
        var labels: [String] = []
        for _ in 0..<50 where !labels.contains("Зритель А, сегодня, 00:49") {
            try await Task.sleep(nanoseconds: 100_000_000)
            hosted.layout()
            labels = accessibilityLabels(in: hosted.view)
        }
        XCTAssertTrue(labels.contains("Зритель А, сегодня, 00:49"), "\(labels)")
        let reply = [NSLocalizedString("key_comment_reply", comment: ""), "Администрация",
                     NSLocalizedString("key_comment_admin", comment: ""), "8 декабря 2026 22:18"].joined(separator: ", ")
        XCTAssertTrue(labels.contains(reply), "\(labels)")
        XCTAssertTrue(labels.contains(NSLocalizedString("key_comment_spoiler", comment: "")), "\(labels)")
        XCTAssertFalse(labels.contains { $0.contains("уходит") }, "the spoiler's words wait for the tap")
        XCTAssertEqual(network.sent.first.flatMap { URLComponents(url: $0.url!, resolvingAgainstBaseURL: false)?.queryItems }?
            .first { $0.name == "cstart" }?.value, "1")
    }
    #endif
}

private final class SpyCommentsNetwork: AccountNetwork {
    var sent: [URLRequest] = []
    var answer: String
    init(answer: String) { self.answer = answer }
    override var settingStore: String { get { "mirror.test" } set {} }
    override var remoteVersion: String { get { "9.9.9-test" } set {} }
    override func send(_ request: URLRequest) async throws -> String { sent.append(request); return answer }
}
