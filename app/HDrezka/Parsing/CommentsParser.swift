import Foundation
import SwiftUI
import SwiftSoup

/// The answer of /ajax/get_comments/: `{"comments": "<ol class=\"comments-tree-list\">…", "navigation": …}`.
enum CommentsParser {
    /// The page's comments in its order, replies after what they answer; empty past the last page. `mirror` completes
    /// the links that name no site.
    static func parse(_ answer: String, mirror: String) throws -> [Comment] {
        guard let json = (try? JSONSerialization.jsonObject(with: Data(answer.utf8))) as? [String: Any],
              let html = json["comments"] as? String else { throw PageParseError(missing: "comments") }
        return try SwiftSoup.parse(html).select("li.comments-tree-item").compactMap { try comment($0, mirror: mirror) }
    }

    private static func comment(_ item: Element, mirror: String) throws -> Comment? {
        let id = try item.attr("data-id")
        // Its own block, not the replies, which the site nests in the same list item.
        guard let block = try item.select("div[id=comment-id-\(id)]").first() else { return nil }
        let like = try block.select(".b-comment__like_it").first()
        let photo = try block.select(".ava img").first()?.attr("src") ?? ""
        return Comment(
            id: id,
            author: try block.select(".name").first()?.text() ?? "",
            date: (try block.select(".date").first()?.text() ?? "").replacingOccurrences(of: "оставлен ", with: ""),
            photo: photo.contains("/templates/") ? nil : URL(string: photo),
            body: try block.select(".text").first().map { try passages(in: $0, mirror: mirror) } ?? [],
            depth: Int(try item.attr("data-indent")) ?? 0,
            isAdmin: try block.select(".b-comment").first()?.hasClass("b-comment__admin") ?? false,
            isOwn: like?.hasClass("self-disabled") ?? false,
            likes: Int(try like?.attr("data-likes_num") ?? "") ?? 0,
            isLiked: like?.hasClass("disabled") ?? false)
    }

    // MARK: - Text

    private static func passages(in text: Element, mirror: String) throws -> [Comment.Passage] {
        var passages: [Comment.Passage] = []
        var run = AttributedString()
        func flush() {
            let text = trimmed(run)
            if !text.characters.isEmpty { passages.append(.text(text)) }
            run = AttributedString()
        }
        /// Quotes and paragraphs stand on lines of their own.
        func breakLine() {
            if let last = run.characters.last, last != "\n" { run += AttributedString("\n") }
        }
        func walk(_ node: Node, _ style: AttributeContainer, isHidden: Bool) throws {
            // The space between two blocks is not text.
            if let node = node as? TextNode, !node.isBlank() || run.characters.last.map({ $0 != "\n" }) == true {
                run += AttributedString(node.text(), attributes: style)
            }
            guard let element = node as? Element else { return }
            if element.hasClass("title_spoiler") { return }
            // A spoiler inside a spoiler stays in the outer one.
            if element.hasClass("text_spoiler") && !isHidden {
                flush()
                for child in element.getChildNodes() { try walk(child, style, isHidden: true) }
                let hidden = trimmed(run)
                run = AttributedString()
                if !hidden.characters.isEmpty { passages.append(.spoiler(hidden)) }
                return
            }
            var style = style
            let isBlock = ["div", "p", "blockquote"].contains(element.tagName())
            if isBlock { breakLine() }
            switch element.tagName() {
            case "br":
                run += AttributedString("\n")
            case "b", "strong":
                style.inlinePresentationIntent = (style.inlinePresentationIntent ?? []).union(.stronglyEmphasized)
            case "i", "em":
                style.inlinePresentationIntent = (style.inlinePresentationIntent ?? []).union(.emphasized)
            case "s", "strike", "del":
                style.inlinePresentationIntent = (style.inlinePresentationIntent ?? []).union(.strikethrough)
            case "u":
                style.swiftUI.underlineStyle = .single
            case "a":
                style.link = webLink(try element.attr("href"), mirror: mirror) ?? style.link
            default:
                break
            }
            for child in element.getChildNodes() { try walk(child, style, isHidden: isHidden) }
            if isBlock { breakLine() }
        }
        try walk(text, AttributeContainer(), isHidden: false)
        flush()
        return passages
    }

    /// A stranger wrote it, so only a web address becomes a link.
    private static func webLink(_ href: String, mirror: String) -> URL? {
        guard let url = URL(string: href, relativeTo: URL(string: "https://\(mirror)"))?.absoluteURL,
              ["http", "https"].contains(url.scheme?.lowercased()) else { return nil }
        return url
    }

    private static func trimmed(_ text: AttributedString) -> AttributedString {
        var text = text
        while let first = text.characters.first, first.isWhitespace { text.characters.removeFirst() }
        while let last = text.characters.last, last.isWhitespace { text.characters.removeLast() }
        return text
    }
}
