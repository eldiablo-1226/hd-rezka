import Foundation
import SwiftSoup

extension String {
    /// "https://<mirror>/films/comedy/93744-name-2026.html" -> "93744".
    func getMovieId() -> String {
        String(components(separatedBy: "/").last?.components(separatedBy: "-").first ?? "")
    }

    /// Reads the player JSON: a get_cdn_series answer ({"url": ...}) or a details page whose
    /// initCDN*Events(...) call carries {"id":"cdnplayer","streams": ...}. With the X-Hdrezka-Ios-App
    /// headers the site sends plain "[360p]https://….mp4,[720p]…" lists, so nothing is decoded here.
    /// improvement: an answer without links (a refusal `{"success":false}`, `"url":false`, a page without the player JSON,
    /// a 403 or block page) gives no qualities, which the sheets show with Retry; 1.6.0 trapped on every one of them.
    func getMovieVideo() -> MovieVideo {
        let json = (try? JSONSerialization.jsonObject(with: Data(utf8), options: .fragmentsAllowed)) as? [String: Any]
            ?? pagePlayerJSON() ?? [:]
        let streams = json["url"] as? String ?? json["streams"] as? String ?? ""

        var links: [String: String] = [:]
        var premium: Set<String> = []
        do {
            for item in streams.split(separator: ",") {
                // A label may be HTML, e.g. <span class="pjs-prem-quality">1080p Ultra<img ...></span>.
                let parts = item.replacingOccurrences(of: "[", with: "").trimmingCharacters(in: .whitespaces).split(separator: "]")
                guard parts.count > 1 else { continue }  // a label without its link
                let label = try SwiftSoup.parse(String(parts[0]))
                let name = try label.text()
                links[name] = String(parts[1])
                if try !label.select(".pjs-prem-quality").isEmpty() { premium.insert(name) }
            }
        } catch {
            print("error in getMovieVideo")
            return MovieVideo(name: "", _360p: "", _480p: "", _720p: "", _1080p: "", _1080pUltra: "", _1440p: "", _2160p: "",
                              subtitles: nil, position: 0)
        }

        var subtitles: [MovieSubtitles] = []
        if let subtitle = json["subtitle"] as? String, let languages = json["subtitle_lns"] as? [String: Any] {
            subtitles = subtitle.split(separator: ",").compactMap { item in
                let parts = item.split(separator: "]")
                guard parts.count > 1 else { return nil }  // no "]" means no link; the original trapped here
                let name = String(parts[0]).replacingOccurrences(of: "[", with: "")
                let link = String(parts[1])
                guard let lang = languages[name] as? String else { return nil }
                return MovieSubtitles(name: name, link: link, lang: lang)
            }
        }

        let siteDefault = (json["subtitle_def"] as? String).flatMap { def in subtitles.contains { $0.lang == def } ? def : nil }
        return MovieVideo(name: "", _360p: links["360p"], _480p: links["480p"], _720p: links["720p"], _1080p: links["1080p"],
                          _1080pUltra: links["1080p Ultra"], _1440p: links["2K"], _2160p: links["4K"], subtitles: subtitles, position: 0,
                          premiumQualities: premium, defaultSubtitle: siteDefault)
    }

    /// The player JSON inside a details page: from `{"id":` through the `}` of the closing `});`.
    private func pagePlayerJSON() -> [String: Any]? {
        guard let start = range(of: "{\"id\":"), let end = range(of: "});", range: start.lowerBound..<endIndex) else { return nil }
        let object = self[start.lowerBound...end.lowerBound]
        return (try? JSONSerialization.jsonObject(with: Data(object.utf8), options: .fragmentsAllowed)) as? [String: Any]
    }

    /// `success` of an ajax JSON answer; false when it is not JSON or has no Bool `success`.
    func isSuccess() -> Bool {
        guard let data = data(using: .utf8),
              let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { return false }
        return json["success"] as? Bool ?? false
    }

    /// improvement: the site's reason in a refusal (`{"success":false,"message":"…"}`), tags stripped; nil for any other
    /// answer or an empty message.
    func siteRefusalMessage() -> String? {
        guard let json = (try? JSONSerialization.jsonObject(with: Data(utf8))) as? [String: Any],
              json["success"] as? Bool == false, let message = json["message"] as? String else { return nil }
        let text = ((try? SwiftSoup.parse(message).text()) ?? message).trimmingCharacters(in: .whitespacesAndNewlines)
        return text.isEmpty ? nil : text
    }

    /// "https://<mirror>/films/x.html" -> "films/x.html"; strings not starting with "http" stay as they are.
    func removeMirror() -> String {
        starts(with: "http") ? split(separator: "/").dropFirst(2).joined(separator: "/") : self
    }

    /// The site's post number («93813» in ".../93813-zakon-alisii-2026.html»): the same on every mirror and with or
    /// without the "-latest" the site adds to some addresses. The address without its mirror when there is no number.
    var titleKey: String {
        let post = getMovieId()
        return !post.isEmpty && post.allSatisfy(\.isNumber) ? post : removeMirror()
    }

    /// Vote counts: "(9 715)" -> "9,7K", "(503 278)" -> "503K". The decimal is the first digit of the
    /// remainder, as in the binary (1 043 261 -> "1,4M").
    func toShortNumber() -> String {
        let number = Int(replacingOccurrences(of: "[\\D\\s]", with: "", options: .regularExpression)) ?? 0
        switch number {
        case 10_000_000...100_000_000: return "\(number / 1_000_000)M"
        case 1_000_000...10_000_000: return "\(number / 1_000_000),\(String(number % 1_000_000).first!)M"
        case 10_000...1_000_000: return "\(number / 1000)K"
        case 1000...10_000: return "\(number / 1000),\(String(number % 1000).first!)K"
        default: return String(number)
        }
    }
}

extension MovieVideo {
    /// improvement: no empty link, and not the literal "null" the site gives a guest for a quality that needs an account
    /// (1080p of film 205): 1.6.0 offered it, preselected it for download and auto-played it, and nothing played.
    func getAvailableQualities() -> [Quality] {
        [("360p", _360p), ("480p", _480p), ("720p", _720p), ("1080p", _1080p), ("1080p Ultra", _1080pUltra), ("2K", _1440p), ("4K", _2160p)]
            .compactMap { name, url in url.flatMap { $0.isEmpty || $0 == "null" ? nil : Quality(name: name, url: $0, isPremium: premiumQualities.contains(name)) } }
    }
}

extension Array where Element == Quality {
    /// The quality named `name` (the "preferredQuality" setting), else the best one below it, else the lowest.
    /// improvement (critique r1): never above it, so «Смотреть» can say «до 1080p» before the episode's list is known;
    /// 1.6.0 took the highest one when the named one was missing. The site's lists start at 360p, so the lowest one is
    /// above the setting only for a list without the setting's own step or any below it.
    func preferred(name: String) -> Quality? {
        let ranks = PlayerQualityPreference.allCases.map(\.rawValue)
        guard let limit = ranks.firstIndex(of: name) else { return last }
        return last { ranks.firstIndex(of: $0.name).map { $0 <= limit } ?? false } ?? first
    }

    /// improvement: the qualities this account can play. Without a subscription a quality the site marks premium is left
    /// out, as a premium voice acting is locked: its link isn't the film for such an account (film 205's points into
    /// another folder), and 1.6.0 offered it, preselected it for download and auto-played it.
    func playable(hasPremium: Bool) -> [Quality] {
        hasPremium ? self : filter { !$0.isPremium }
    }
}
