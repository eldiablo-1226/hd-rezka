import Foundation

enum DownloadDestination: String, CaseIterable, Codable, Identifiable {
    case app
    case gallery
    case files

    var id: String { rawValue }

    /// improvement: the destinations this platform can save to, in the picker's order. iOS offers all three; the Mac has
    /// no Photos to save to.
    static var available: [DownloadDestination] {
        #if os(iOS)
        allCases
        #else
        [.app, .files]
        #endif
    }

    /// What this platform does with the destination: itself where it is offered, `.app` otherwise. A `.gallery` saved
    /// in the settings or in downloads.json stays as it is and is handled as `.app` on the Mac.
    var effective: DownloadDestination {
        Self.available.contains(self) ? self : .app
    }

    var displayName: String {
        switch self {
        case .app: return String(localized: "key_download_destination_app")
        case .gallery: return String(localized: "key_download_destination_gallery")
        case .files: return String(localized: "key_download_destination_files")
        }
    }
}

enum DownloadState: String, Codable {
    case downloading
    case paused
    case completed
    case failed
}

/// improvement: how to ask the site for this file's links again: the form fields of the download sheet's request
/// (`MovieDetailsService.videoParams`), or the page it read instead (`MovieDetailsService.pageURL`), which wins as in
/// `getMovieVideo(voiceActing:season:episode:id:)`. 1.6.0 kept only the link, which expires.
struct VideoRequest: Codable, Hashable {
    var params: [String: String]
    var pageURL: String?
}

/// 1.6.1's «Скачать сезон»: what is still to come after the episode that carries it. The episodes go one at a time, each with
/// a link asked for when its turn comes, since links expire.
struct SeasonDownloadPlan: Codable, Hashable {
    let voiceActing: MovieVoiceActing
    /// Its own `episodes` are left empty: `remaining` has the ones that count.
    let season: MovieSeason
    var remaining: [MovieEpisode]
    /// The quality picked in the sheet; an episode without it takes the best below it.
    let qualityName: String
}

struct Download: Codable, Hashable, Identifiable {
    let id: UUID
    var title: String
    var subtitle: String
    var poster: String
    var quality: String
    var sourceURL: String
    var fileName: String
    var state: DownloadState
    var createdAt: Date
    var destination: DownloadDestination
    var receivedBytes: Int64
    var totalBytes: Int64
    var pageId: String? = nil
    var progressKey: String? = nil
    var request: VideoRequest? = nil
    /// improvement: where «Файлы» put the film on the Mac (its folder takes the next free name), for «Показать в Finder»; nil elsewhere and for entries saved before it.
    var savedPath: String? = nil
    var seasonPlan: SeasonDownloadPlan? = nil

    private enum CodingKeys: CodingKey {
        case id, title, subtitle, poster, quality, sourceURL, fileName, state, createdAt, destination, receivedBytes, totalBytes, pageId, progressKey, request, savedPath, seasonPlan
    }

    var displayName: String { subtitle.isEmpty ? title : title + " — " + subtitle }

    var fractionCompleted: Double {
        guard totalBytes > 0 else { return state == .completed ? 1 : 0 }
        return min(Double(receivedBytes) / Double(totalBytes), 1)
    }
}

// In an extension so the memberwise init survives. Only `destination` is optional
// (entries saved before it existed decode as `.app`); `encode(to:)` stays synthesized.
extension Download {
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(UUID.self, forKey: .id)
        title = try container.decode(String.self, forKey: .title)
        subtitle = try container.decode(String.self, forKey: .subtitle)
        poster = try container.decode(String.self, forKey: .poster)
        quality = try container.decode(String.self, forKey: .quality)
        sourceURL = try container.decode(String.self, forKey: .sourceURL)
        fileName = try container.decode(String.self, forKey: .fileName)
        state = try container.decode(DownloadState.self, forKey: .state)
        createdAt = try container.decode(Date.self, forKey: .createdAt)
        destination = try container.decodeIfPresent(DownloadDestination.self, forKey: .destination) ?? .app
        receivedBytes = try container.decode(Int64.self, forKey: .receivedBytes)
        totalBytes = try container.decode(Int64.self, forKey: .totalBytes)
        pageId = try container.decodeIfPresent(String.self, forKey: .pageId)
        progressKey = try container.decodeIfPresent(String.self, forKey: .progressKey)
        request = try container.decodeIfPresent(VideoRequest.self, forKey: .request)
        savedPath = try container.decodeIfPresent(String.self, forKey: .savedPath)
        // A plan this version can't read costs the rest of the season, not the film.
        seasonPlan = try? container.decodeIfPresent(SeasonDownloadPlan.self, forKey: .seasonPlan)
    }
}
