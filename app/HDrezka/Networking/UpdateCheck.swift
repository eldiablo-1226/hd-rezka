import Foundation

/// improvement: tells a sideloaded install that a newer published build exists. It talks to GitHub only (never the
/// site's session), at most once a day, and sends no identifier: just `Accept` and `User-Agent: HDrezka`. Off unless
/// the user turns on `checkForUpdates`. The build number comes from the Info.plist key `HDrezkaCIBuild`, not from the
/// bundle versions, which the default User-Agent carries and which must stay 1.6.0 (570).
enum UpdateCheck {
    static let latestURL = URL(string: "https://api.github.com/repos/eldiablo-1226/hd-rezka/releases/latest")!

    /// The CI run number stamped into this build; 0 for a local build.
    static var installedBuild: Int {
        Int(Bundle.main.object(forInfoDictionaryKey: "HDrezkaCIBuild") as? String ?? "") ?? 0
    }

    /// `v1.6.0-ci.9` -> 9: the release naming of `.github/workflows/release-ipa.yml`; change both together.
    static func ciBuild(fromTag tag: String) -> Int? {
        guard let range = tag.range(of: "-ci.") else { return nil }
        return Int(tag[range.upperBound...])
    }

    /// Reads `tag_name` and `html_url` from the releases/latest answer; any other shape throws, like `HeaderUpdater`.
    static func release(fromLatest response: String) throws -> (tag: String, url: URL) {
        guard let json = try? JSONSerialization.jsonObject(with: Data(response.utf8)) as? [String: Any],
              let tag = json["tag_name"] as? String,
              let page = json["html_url"] as? String,
              let url = URL(string: page) else { throw URLError(.cannotParseResponse) }
        return (tag, url)
    }

    /// A local build (installed 0) never nags.
    static func isNewer(latest: Int, installed: Int) -> Bool {
        installed > 0 && latest > installed
    }

    /// At most one request a day.
    static func isDue(lastCheck: Date?, now: Date) -> Bool {
        guard let lastCheck else { return true }
        return now.timeIntervalSince(lastCheck) > 24 * 3600
    }

    /// A plain GET with an ephemeral session: no cookies, no site headers.
    static func fetchLatest() async throws -> (tag: String, url: URL) {
        var request = URLRequest(url: latestURL, timeoutInterval: 15)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("HDrezka", forHTTPHeaderField: "User-Agent")
        let (data, _) = try await URLSession(configuration: .ephemeral).data(for: request)
        return try release(fromLatest: String(decoding: data, as: UTF8.self))
    }

    /// Runs only when the switch is on (a missing key is off) and a day has passed; a failed check shows nothing.
    static func checkIfDue() async {
        let defaults = UserDefaults.standard
        guard defaults.bool(forKey: "checkForUpdates"),
              isDue(lastCheck: defaults.object(forKey: "updateCheckLastDate") as? Date, now: Date()),
              let latest = try? await fetchLatest() else { return }
        defaults.set(Date(), forKey: "updateCheckLastDate")
        if let build = ciBuild(fromTag: latest.tag), isNewer(latest: build, installed: installedBuild) {
            defaults.set(latest.url.absoluteString, forKey: "updateAvailableURL")
        } else {
            defaults.removeObject(forKey: "updateAvailableURL")
        }
    }
}
