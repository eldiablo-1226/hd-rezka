import Foundation
import SwiftUI
#if os(iOS)
import Photos
#endif
import UserNotifications

/// Downloads with a default or background URLSession. Metadata lives in
/// Application Support/Downloads/downloads.json (written on `storageQueue`); `.app` files sit next to it,
/// `.gallery` goes to the Photos album "HDrezka", `.files` to Documents (visible in Files).
/// improvement: on the Mac there is no Photos saving and no background session; downloads use the default session,
/// `.gallery` is handled as `.app` and `.files` goes to the user's Downloads folder.
class DownloadManager: NSObject, ObservableObject, URLSessionDownloadDelegate {
    static let shared = DownloadManager()

    @Published var downloads: [Download] = []
    @AppStorage("background_url_session") private var useBackgroundSession: Bool = true
    private let notification = UNUserNotificationCenter.current()
    private let fileManager = FileManager.default
    private lazy var defaultSession = URLSession(configuration: .default, delegate: self, delegateQueue: nil)
    #if os(iOS)
    private lazy var backgroundSession: URLSession = {
        let configuration = URLSessionConfiguration.background(withIdentifier: "\(Bundle.main.bundleIdentifier ?? "me.keet.HDRezka").background")
        configuration.isDiscretionary = false
        configuration.sessionSendsLaunchEvents = true
        return URLSession(configuration: configuration, delegate: self, delegateQueue: nil)
    }()
    #endif
    private var tasks: [UUID: URLSessionDownloadTask] = [:]
    private let tasksLock = NSLock()
    private let storageQueue = DispatchQueue(label: "me.keet.HDRezka.downloads.storage")
    private(set) var lastProgressPersist: [UUID: Date] = [:]  // main thread only, like `downloads`
    private(set) var lastProgressPublish: [UUID: Date] = [:]  // main thread only

    private override init() {
        super.init()
        #if os(iOS)
        saveToPhotos = { [unowned self] in try self.saveVideoToPhotos($0) }
        #else
        saveToPhotos = { _ in throw CocoaError(.featureUnsupported) }  // no Photos here: the film stays in the app
        #endif
        filesDirectory = { [unowned self] in
            #if os(iOS)
            try self.fileManager.url(for: .documentDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
            #else
            try Self.macFilesFolder(stored: UserDefaults.standard.string(forKey: "macFilesFolder") ?? "", fileManager: self.fileManager)
            #endif
        }
        loadVideo = { request in
            let service = MovieDetailsService()
            if let page = request.pageURL {
                let mirror = UserDefaults.standard.string(forKey: "mirror") ?? DefaultSettings.mirror
                let url = await MainActor.run { DetailsViewComponent.pageURL(page, mirror: mirror) }
                return try await service.getMovieVideo(url: url).getMovieVideo()
            }
            return try await service.getMovieVideo(params: request.params).getMovieVideo()
        }
        let saved = Self.loadMetadata(from: downloadsDirectory().appendingPathComponent("downloads.json"))
        downloads = saved.downloads
        reconcileOnLaunch(save: saved.intact)
    }

    /// The saved downloads, decoded one entry at a time so a bad entry costs only itself. When the file or an
    /// entry cannot be read, the raw file is copied to downloads.json.bak and `intact` is false: launch must
    /// not overwrite it with what was left.
    static func loadMetadata(from url: URL) -> (downloads: [Download], intact: Bool) {
        guard let data = try? Data(contentsOf: url) else { return ([], !FileManager.default.fileExists(atPath: url.path)) }
        let entries = try? JSONDecoder().decode([DecodedEntry].self, from: data)
        let downloads = entries?.compactMap(\.download) ?? []
        if entries?.count == downloads.count { return (downloads, true) }
        try? data.write(to: url.appendingPathExtension("bak"), options: .atomic)
        return (downloads, false)
    }

    /// One array element of downloads.json; nil when it is not a valid `Download`.
    private struct DecodedEntry: Decodable {
        let download: Download?
        init(from decoder: Decoder) throws { download = try? Download(from: decoder) }
    }

    var hasActiveDownloads: Bool {
        downloads.contains { $0.state == .downloading }
    }

    #if os(iOS)
    private var session: URLSession { useBackgroundSession ? backgroundSession : defaultSession }
    #else
    private var session: URLSession { defaultSession }
    #endif

    /// Starts a new download (inlined into callers in the binary; name/labels recovered from closure symbols).
    func download(title: String, subtitle: String, poster: String, quality: String, url: URL, destination: DownloadDestination,
                  pageId: String? = nil, progressKey: String? = nil, request: VideoRequest? = nil) {
        let destination = destination.effective
        requestAccess(for: destination)
        let id = UUID()
        let download = Download(id: id, title: title, subtitle: subtitle, poster: poster, quality: quality,
                                sourceURL: url.absoluteString, fileName: id.uuidString + ".mp4", state: .downloading,
                                createdAt: Date(), destination: destination, receivedBytes: 0, totalBytes: 0,
                                pageId: pageId, progressKey: progressKey, request: request)
        let task = session.downloadTask(with: url)
        task.taskDescription = download.id.uuidString
        setTask(task, for: download.id)
        DispatchQueue.main.async {
            self.downloads.insert(download, at: 0)
            self.saveMetadata()
        }
        task.resume()
    }

    /// 1.6.1's «Скачать сезон»: the plan's episodes that aren't in the list yet, one after another.
    func downloadSeason(_ plan: SeasonDownloadPlan, title: String, poster: String, destination: DownloadDestination, pageId: String) {
        requestAccess(for: destination.effective)
        startNextEpisode(of: plan, title: title, poster: poster, destination: destination.effective, pageId: pageId)
    }

    /// The plan's episodes with no entry in the list. Compared by the request's fields, which hold the title's number and
    /// the voice acting's flags and are the same on every mirror.
    func missingEpisodes(of plan: SeasonDownloadPlan, pageId: String) -> [MovieEpisode] {
        let known = Set(downloads.compactMap(\.request?.params))
        return plan.remaining.filter { !known.contains(requestFields(of: $0, in: plan, pageId: pageId)) }
    }

    private func requestFields(of episode: MovieEpisode, in plan: SeasonDownloadPlan, pageId: String) -> [String: String] {
        MovieDetailsService.videoParams(voiceActing: plan.voiceActing, season: plan.season, episode: episode, id: pageId)
    }

    /// Whether «Скачать сезон» has something to do: an episode is missing and the season isn't on its way already. A
    /// failed episode doesn't count as on its way, so the season can go on past one whose link never comes.
    func canDownloadSeason(_ plan: SeasonDownloadPlan, pageId: String) -> Bool {
        let season = Set(plan.remaining.map { requestFields(of: $0, in: plan, pageId: pageId) })
        let isOnItsWay = downloads.contains {
            $0.seasonPlan != nil && ($0.state == .downloading || $0.state == .paused)
                && $0.request.map { season.contains($0.params) } == true
        }
        return !isOnItsWay && !missingEpisodes(of: plan, pageId: pageId).isEmpty
    }

    /// Adds the plan's next missing episode, with the rest of the plan on it, and starts it as Resume does: by asking the
    /// site for its link. improvement: an episode whose link didn't come stays in the list as failed, with a
    /// notification, and Resume goes on with the season; 1.6.1 dropped the rest of it without a word. Deleting the
    /// episode on its way calls off the rest. On main, like `downloads`.
    func startNextEpisode(of plan: SeasonDownloadPlan, title: String, poster: String, destination: DownloadDestination, pageId: String) {
        let missing = missingEpisodes(of: plan, pageId: pageId)
        guard let episode = missing.first else { return }
        var rest = plan
        rest.remaining = Array(missing.dropFirst())
        let identity = DownloadParamsSheet.downloadIdentity(
            id: pageId, choice: PlaybackChoice(acting: plan.voiceActing, season: plan.season, episode: episode))
        let id = UUID()
        let download = Download(id: id, title: title,
                                subtitle: DownloadParamsSheet.downloadSubtitle(seasons: [plan.season], season: plan.season,
                                                                               episode: episode, acting: plan.voiceActing),
                                poster: poster, quality: plan.qualityName, sourceURL: "", fileName: id.uuidString + ".mp4",
                                state: .downloading, createdAt: Date(), destination: destination, receivedBytes: 0, totalBytes: 0,
                                pageId: identity.pageId, progressKey: identity.progressKey, request: identity.request,
                                seasonPlan: rest.remaining.isEmpty ? nil : rest)
        downloads.insert(download, at: 0)
        keepAwake(until: resume(download))
    }

    /// The last episode may have finished with the app asleep: it stays awake until the next one's link is here and its
    /// task is handed to the background session. shortcut: the system treats a transfer started in the background as
    /// discretionary and may hold it until Wi-Fi or power; a season goes on at full speed while the app is open.
    private func keepAwake(until start: Task<Void, Never>?) {
        #if os(iOS)
        guard let start else { return }
        MainActor.assumeIsolated {
            var activity = UIBackgroundTaskIdentifier.invalid
            let end = {
                UIApplication.shared.endBackgroundTask(activity)
                activity = .invalid
            }
            activity = UIApplication.shared.beginBackgroundTask(expirationHandler: end)
            Task { @MainActor in
                await start.value
                end()
            }
        }
        #endif
    }

    /// Notifications, and Photos when the file goes there.
    private func requestAccess(for destination: DownloadDestination) {
        requestAuthorization()
        #if os(iOS)
        if destination == .gallery, PHPhotoLibrary.authorizationStatus(for: .addOnly) == .notDetermined {
            PHPhotoLibrary.requestAuthorization(for: .addOnly) { _ in }
        }
        #endif
    }

    func requestAuthorization() {
        notification.getNotificationSettings { settings in
            guard settings.authorizationStatus != .authorized, settings.authorizationStatus != .provisional else { return }
            self.notification.requestAuthorization(options: [.alert, .badge, .sound]) { _, _ in }
        }
    }

    func delete(_ download: Download) {
        task(for: download.id)?.cancel()
        setTask(nil, for: download.id)
        try? fileManager.removeItem(at: downloadsDirectory().appendingPathComponent(download.fileName))
        try? fileManager.removeItem(at: resumeDataURL(for: download.id))
        DispatchQueue.main.async {
            self.downloads.removeAll { $0.id == download.id }
            self.saveMetadata()
        }
    }

    func pause(_ download: Download) {
        // No task yet: `resume` is still asking the site for a fresh link; it starts nothing once the state is paused.
        guard let task = task(for: download.id) else { setState(.paused, for: download.id); return }
        task.cancel(byProducingResumeData: { [weak self] data in
            guard let self else { return }
            if let data {
                try? data.write(to: self.resumeDataURL(for: download.id))
            }
            self.setTask(nil, for: download.id)
            DispatchQueue.main.async { self.setState(.paused, for: download.id) }
        })
    }

    /// The returned task ends when the download runs or has failed to get a link; nil when it went on from its resume data.
    @discardableResult
    func resume(_ download: Download) -> Task<Void, Never>? {
        guard task(for: download.id) == nil else { return nil }
        let resumeURL = resumeDataURL(for: download.id)
        if let data = try? Data(contentsOf: resumeURL), !data.isEmpty {
            let task = session.downloadTask(withResumeData: data)
            try? fileManager.removeItem(at: resumeURL)
            task.taskDescription = download.id.uuidString
            setTask(task, for: download.id)
            setState(.downloading, for: download.id)
            task.resume()
            return nil
        }
        // improvement: no resume data means the stored link may have expired; ask the site for a fresh one first.
        setState(.downloading, for: download.id)
        return Task {
            let fresh = await self.freshQuality(for: download)
            await MainActor.run {
                // Deleted, paused or started again while the link was on its way.
                guard let index = self.downloads.firstIndex(where: { $0.id == download.id }),
                      self.downloads[index].state == .downloading, self.task(for: download.id) == nil else { return }
                if let fresh {
                    self.downloads[index].sourceURL = fresh.url
                    self.downloads[index].quality = fresh.name
                    self.downloads[index].receivedBytes = 0
                }
                guard let url = URL(string: self.downloads[index].sourceURL) else {
                    // A season's episode that got no link: said like any other failed download.
                    self.setState(.failed, for: download.id)
                    self.notificate(String(localized: "Download failed"), download.id.uuidString,
                                    download.displayName + " " + String(localized: "failed to download"))
                    return
                }
                let task = self.session.downloadTask(with: url)
                task.taskDescription = download.id.uuidString
                self.setTask(task, for: download.id)
                self.saveMetadata()
                task.resume()
            }
        }
    }

    /// Asks the site for this download's links again; the quality it was started in, else the best playable one below it.
    /// nil without a request, when the site doesn't answer or when nothing playable is left: the stored link is then tried.
    func freshQuality(for download: Download) async -> Quality? {
        guard let request = download.request, let video = try? await loadVideo(request) else { return nil }
        let hasPremium = !(UserDefaults.standard.string(forKey: "hasPremium") ?? "").isEmpty
        return Self.link(named: download.quality, in: video, hasPremium: hasPremium)
    }

    /// The quality the download was started in, else the best playable one below it; a premium quality the account
    /// can't play is never picked (`playable(hasPremium:)`).
    static func link(named quality: String, in video: MovieVideo, hasPremium: Bool) -> Quality? {
        let available = video.getAvailableQualities().playable(hasPremium: hasPremium)
        return available.first { $0.name == quality } ?? available.preferred(name: quality)
    }

    /// Asks the site for links; a test puts a stand-in here. Set in `init`.
    var loadVideo: (VideoRequest) async throws -> MovieVideo = { _ in throw URLError(.unsupportedURL) }

    func localURL(for download: Download) -> URL? {
        guard download.state == .completed, download.destination.effective == .app else { return nil }
        let url = downloadsDirectory().appendingPathComponent(download.fileName)
        return fileManager.fileExists(atPath: url.path) ? url : nil
    }

    #if os(macOS)
    /// improvement: the folder «Файлы» saves to on the Mac: the one chosen in Settings while it is there, else Downloads.
    /// The app isn't sandboxed, so a plain path is enough (a sandboxed app would need a security-scoped bookmark).
    static func macFilesFolder(stored: String, fileManager: FileManager) throws -> URL {
        var isDirectory: ObjCBool = false
        if !stored.isEmpty, fileManager.fileExists(atPath: stored, isDirectory: &isDirectory), isDirectory.boolValue {
            return URL(fileURLWithPath: stored, isDirectory: true)
        }
        return try fileManager.url(for: .downloadsDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
    }

    /// improvement: the finished film's file for «Показать в Finder»: in the app's downloads, or where «Файлы» saved it.
    func revealURL(for download: Download) -> URL? {
        guard download.state == .completed else { return nil }
        if let local = localURL(for: download) { return local }
        guard download.destination.effective == .files, let path = download.savedPath,
              fileManager.fileExists(atPath: path) else { return nil }
        return URL(fileURLWithPath: path)
    }
    #endif

    // MARK: - URLSessionDownloadDelegate

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didWriteData bytesWritten: Int64, totalBytesWritten: Int64, totalBytesExpectedToWrite: Int64) {
        guard let id = downloadTask.taskDescription.flatMap(UUID.init(uuidString:)) else { return }
        DispatchQueue.main.async {
            let now = Date()
            // improvement: every publish redraws every screen that shows downloads; twice a second is enough, the last value always goes through.
            let isLast = totalBytesExpectedToWrite > 0 && totalBytesWritten >= totalBytesExpectedToWrite
            if !isLast, let published = self.lastProgressPublish[id], now.timeIntervalSince(published) < 0.5 { return }
            self.lastProgressPublish[id] = now
            if let index = self.downloads.firstIndex(where: { $0.id == id }) {
                self.downloads[index].receivedBytes = totalBytesWritten
                self.downloads[index].totalBytes = totalBytesExpectedToWrite
            }
            if let last = self.lastProgressPersist[id], now.timeIntervalSince(last) < 2 { return }
            self.lastProgressPersist[id] = now
            self.saveMetadata()
        }
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {
        // `location` is deleted once this returns, so the entry is looked up right now, on main where `downloads` lives.
        guard let id = downloadTask.taskDescription.flatMap(UUID.init(uuidString:)),
              let download = DispatchQueue.main.sync(execute: { downloads.first(where: { $0.id == id }) }) else { return }
        var failure: Error?
        var destination = download.destination
        var saved: URL?
        // improvement: an error page is not the film. An expired link answers 403 with a page, which URLSession hands over
        // as a finished download; 1.6.0 saved it as the film and announced it downloaded.
        if let status = (downloadTask.response as? HTTPURLResponse)?.statusCode, !(200..<300).contains(status) {
            failure = NSError(domain: NSURLErrorDomain, code: NSURLErrorBadServerResponse,
                              userInfo: [NSLocalizedDescriptionKey: HTTPURLResponse.localizedString(forStatusCode: status)])
        } else if downloadTask.response?.mimeType == "text/html" {
            // A Wi-Fi login page or a CDN's page answers 200 with HTML.
            failure = NSError(domain: NSURLErrorDomain, code: NSURLErrorBadServerResponse)
        } else {
            do {
                (destination, saved) = try persistDownloadedFile(at: location, for: download)
            } catch {
                failure = error
            }
        }
        setTask(nil, for: id)
        try? fileManager.removeItem(at: resumeDataURL(for: id))
        DispatchQueue.main.async {
            self.lastProgressPersist[id] = nil
            self.lastProgressPublish[id] = nil
            guard let index = self.downloads.firstIndex(where: { $0.id == id }) else {
                // Deleted while the file was being saved (Photos takes a while): no row points at it any more.
                if failure == nil, destination == .app {
                    try? self.fileManager.removeItem(at: self.downloadsDirectory().appendingPathComponent(download.fileName))
                }
                return
            }
            self.downloads[index].destination = destination
            self.downloads[index].savedPath = saved?.path
            // «Скачать сезон»: the rest of the season moves on to its next episode; a failed one keeps it for Resume.
            let season = failure == nil ? self.downloads[index].seasonPlan : nil
            if season != nil { self.downloads[index].seasonPlan = nil }
            self.setState(failure == nil ? .completed : .failed, for: id)
            if let season, let pageId = download.pageId {
                self.startNextEpisode(of: season, title: download.title, poster: download.poster,
                                      destination: download.destination, pageId: pageId)
            }
        }
        if failure == nil, destination != download.destination.effective {
            let kept = download.destination.effective == .files ? String(localized: "key_download_kept_in_app_files")
                                                                : String(localized: "key_download_kept_in_app")
            notificate(String(localized: "Download successfully"), id.uuidString, download.displayName + "\n" + kept)
        } else if let failure {
            notificate(String(localized: "Download failed"), id.uuidString,
                       download.displayName + " " + String(localized: "failed to download") + "\n" + failure.localizedDescription)
        } else {
            notificate(String(localized: "Download successfully"), id.uuidString,
                       download.displayName + " " + String(localized: "downloaded"))
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        guard let error, let id = task.taskDescription.flatMap(UUID.init(uuidString:)) else { return }
        let nsError = error as NSError
        if nsError.domain == NSURLErrorDomain, nsError.code == NSURLErrorCancelled {
            // Only a task killed with the app (force quit) keeps its resume data; pause/delete are handled at the call site.
            guard let resumeData = Self.forceQuitResumeData(nsError) else { return }
            try? resumeData.write(to: resumeDataURL(for: id))
            setTask(nil, for: id)
            DispatchQueue.main.async { self.setState(.paused, for: id) }
            return
        }
        // improvement: a task cut off by the network keeps what it downloaded, and Resume goes on from there; 1.6.0
        // dropped it and started again from byte 0.
        if let resumeData = nsError.userInfo[NSURLSessionDownloadTaskResumeData] as? Data, !resumeData.isEmpty {
            try? resumeData.write(to: resumeDataURL(for: id))
        }
        setTask(nil, for: id)
        // `downloads` and `lastProgressPersist` are only touched on main.
        DispatchQueue.main.async {
            let name = self.downloads.first(where: { $0.id == id })?.displayName ?? ""
            self.lastProgressPersist[id] = nil
            self.lastProgressPublish[id] = nil
            self.setState(.failed, for: id)
            self.notificate(String(localized: "Download failed"), id.uuidString,
                            name + " " + String(localized: "failed to download") + "\n" + error.localizedDescription)
        }
    }

    #if os(iOS)
    /// The system's handler for a background session's events (AppDelegate hands it over). improvement: kept here;
    /// 1.6.0 kept it on AppDelegate and looked for it through `UIApplication.shared.delegate`, which in a SwiftUI app is
    /// SwiftUI's own delegate, so the system was never told the events were handled.
    var backgroundCompletionHandler: (() -> Void)?

    func urlSessionDidFinishEvents(forBackgroundURLSession session: URLSession) {
        DispatchQueue.main.async {
            self.backgroundCompletionHandler?()
            self.backgroundCompletionHandler = nil
        }
    }
    #endif

    /// Non-empty resume data of a cancelled task, only when the cancel reason is a user force quit (0x1000b5df4).
    static func forceQuitResumeData(_ error: NSError) -> Data? {
        guard let resumeData = error.userInfo[NSURLSessionDownloadTaskResumeData] as? Data, !resumeData.isEmpty,
              let reason = error.userInfo[NSURLErrorBackgroundTaskCancelledReasonKey] as? Int,
              reason == NSURLErrorCancelledReasonUserForceQuitApplication else { return nil }
        return resumeData
    }

    // MARK: - Private

    /// Re-attaches tasks that survived in the background session; downloads that were running
    /// but have no task become paused (resume data on disk) or failed. Saved unless the metadata was damaged.
    private func reconcileOnLaunch(save: Bool) {
        #if os(iOS)
        let launchSession = backgroundSession
        #else
        let launchSession = defaultSession
        #endif
        // Only what was running when the app quit: a season's next episode may join the list before this answer and has
        // no task until its link comes.
        let running = Set(downloads.filter { $0.state == .downloading }.map(\.id))
        launchSession.getAllTasks { [weak self] sessionTasks in
            guard let self else { return }
            var activeIDs = Set<UUID>()
            for case let task as URLSessionDownloadTask in sessionTasks {
                guard let id = task.taskDescription.flatMap(UUID.init(uuidString:)) else { continue }
                self.setTask(task, for: id)
                activeIDs.insert(id)
            }
            DispatchQueue.main.async {
                for index in self.downloads.indices where self.downloads[index].state == .downloading
                    && running.contains(self.downloads[index].id) && !activeIDs.contains(self.downloads[index].id) {
                    let hasResumeData = self.fileManager.fileExists(atPath: self.resumeDataURL(for: self.downloads[index].id).path)
                    self.downloads[index].state = hasResumeData ? .paused : .failed
                }
                // improvement: a finished film whose file is gone reads as failed, not as one to play that does nothing.
                for index in self.downloads.indices where self.downloads[index].state == .completed
                    && self.downloads[index].destination.effective == .app
                    && !self.fileManager.fileExists(atPath: self.downloadsDirectory().appendingPathComponent(self.downloads[index].fileName).path) {
                    self.downloads[index].state = .failed
                }
                if save {
                    self.saveMetadata()
                }
            }
        }
    }

    private func task(for id: UUID) -> URLSessionDownloadTask? {
        tasksLock.lock()
        defer { tasksLock.unlock() }
        return tasks[id]
    }

    private func setTask(_ task: URLSessionDownloadTask?, for id: UUID) {
        tasksLock.lock()
        tasks[id] = task
        tasksLock.unlock()
    }

    private func setState(_ state: DownloadState, for id: UUID) {
        guard let index = downloads.firstIndex(where: { $0.id == id }) else { return }
        downloads[index].state = state
        saveMetadata()
    }

    private func notificate(_ title: String, _ identifier: String, _ subtitle: String?) {
        notification.getNotificationSettings { settings in
            guard settings.authorizationStatus == .authorized || settings.authorizationStatus == .provisional else { return }
            let content = UNMutableNotificationContent()
            content.title = title
            if let subtitle, !subtitle.isEmpty {
                content.subtitle = subtitle
            }
            content.sound = .default
            self.notification.add(UNNotificationRequest(identifier: identifier, content: content, trigger: nil), withCompletionHandler: nil)
        }
    }

    private func downloadsDirectory() -> URL {
        let url = Platform.applicationSupportDirectory.appendingPathComponent("Downloads", isDirectory: true)
        try? fileManager.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    private func resumeDataURL(for id: UUID) -> URL {
        downloadsDirectory().appendingPathComponent(id.uuidString + ".resume")
    }

    private func saveMetadata() {
        let snapshot = downloads
        storageQueue.async {
            guard let data = try? JSONEncoder().encode(snapshot) else { return }
            try? data.write(to: self.downloadsDirectory().appendingPathComponent("downloads.json"), options: .atomic)
        }
    }

    /// Saves a finished video to Photos; a test puts a stand-in here. Set in `init`: two sessions' delegate queues could
    /// race to set up a lazy one.
    var saveToPhotos: (URL) throws -> Void = { _ in }

    /// The folder `.files` saves to: Documents (visible in Files) on iOS, the user's Downloads on the Mac. A test puts a
    /// stand-in here.
    var filesDirectory: () throws -> URL = { FileManager.default.temporaryDirectory }

    /// Where the file ended up: `download.destination`, or `.app` when Photos (or, on the Mac, the Downloads folder)
    /// refused it and it was kept here.
    private func persistDownloadedFile(at location: URL, for download: Download) throws -> (destination: DownloadDestination, savedURL: URL?) {
        switch download.destination.effective {
        case .app:
            let destination = downloadsDirectory().appendingPathComponent(download.fileName)
            try? fileManager.removeItem(at: destination)
            try fileManager.moveItem(at: location, to: destination)
            return (.app, nil)
        case .gallery:
            let temporary = fileManager.temporaryDirectory.appendingPathComponent(download.id.uuidString + ".mp4")
            try? fileManager.removeItem(at: temporary)
            try fileManager.moveItem(at: location, to: temporary)
            defer { try? fileManager.removeItem(at: temporary) }  // gone once kept; never left behind in tmp
            do {
                try saveToPhotos(temporary)
                return (.gallery, nil)
            } catch {
                // improvement: Photos refused it (no access, no room); the film stays in the app's downloads. 1.6.0
                // deleted it, after the whole download.
                let kept = downloadsDirectory().appendingPathComponent(download.fileName)
                try? fileManager.removeItem(at: kept)
                try fileManager.moveItem(at: temporary, to: kept)
                return (.app, nil)
            }
        case .files:
            #if os(iOS)
            // improvement: a file already in Documents under the film's name (an earlier download, a remake with the same
            // title, the user's own file) stays, and the film takes the next free name, as on the Mac; this replaced it.
            let destination = Self.freeURL(in: try filesDirectory(), for: suggestedFileName(for: download),
                                           fileManager: fileManager)
            try fileManager.moveItem(at: location, to: destination)
            return (.files, nil)
            #else
            // improvement: the Downloads folder refused the film (gone, no access, no room); it stays in the app's
            // downloads, as when Photos refuses it on iOS.
            do {
                // improvement: the folder is the user's own, so a file already there under the film's name stays and
                // the film takes the next free name, as Finder names a copy; the iOS branch replaced it.
                let destination = Self.freeURL(in: try filesDirectory(), for: suggestedFileName(for: download),
                                               fileManager: fileManager)
                try fileManager.moveItem(at: location, to: destination)
                return (.files, destination)
            } catch {
                let kept = downloadsDirectory().appendingPathComponent(download.fileName)
                try? fileManager.removeItem(at: kept)
                try fileManager.moveItem(at: location, to: kept)
                return (.app, nil)
            }
            #endif
        }
    }

    /// "Name.mp4", else "Name 2.mp4", "Name 3.mp4"…: the first name in the folder that no file has.
    static func freeURL(in folder: URL, for fileName: String, fileManager: FileManager) -> URL {
        let name = fileName as NSString
        var candidate = folder.appendingPathComponent(fileName)
        var number = 2
        while fileManager.fileExists(atPath: candidate.path) {
            candidate = folder.appendingPathComponent("\(name.deletingPathExtension) \(number).\(name.pathExtension)")
            number += 1
        }
        return candidate
    }

    /// "<display name without /\:?%*|"<>> [<quality>].mp4", the UUID when there is no name.
    func suggestedFileName(for download: Download) -> String {
        let base = download.displayName.isEmpty ? download.id.uuidString : download.displayName
        let cleaned = base.components(separatedBy: CharacterSet(charactersIn: "/\\:?%*|\"<>")).joined(separator: " ")
        return cleaned + " [" + download.quality + "].mp4"
    }

    #if os(iOS)
    private func fetchAlbum(named name: String) -> PHAssetCollection? {
        let options = PHFetchOptions()
        options.predicate = NSPredicate(format: "title = %@", name)
        return PHAssetCollection.fetchAssetCollections(with: .album, subtype: .any, options: options).firstObject
    }

    /// Into the «HDrezka» album, else straight into the library. improvement: the add-only access the app asks for
    /// can't find or make an album, and a save that didn't happen throws; 1.6.0 reported both as saved.
    private func saveVideoToPhotos(_ videoURL: URL) throws {
        if (try? saveVideoToAlbum(videoURL: videoURL, albumName: "HDrezka")) != nil { return }
        try saveVideo(videoURL: videoURL, to: nil)
    }

    private func saveVideoToAlbum(videoURL: URL, albumName: String) throws {
        if let album = fetchAlbum(named: albumName) {
            try saveVideo(videoURL: videoURL, to: album)
            return
        }
        var placeholder: PHObjectPlaceholder?
        try PHPhotoLibrary.shared().performChangesAndWait {
            placeholder = PHAssetCollectionChangeRequest.creationRequestForAssetCollection(withTitle: albumName).placeholderForCreatedAssetCollection
        }
        guard let placeholder,
              let album = PHAssetCollection.fetchAssetCollections(withLocalIdentifiers: [placeholder.localIdentifier], options: nil).firstObject
        else { throw CocoaError(.fileWriteUnknown) }
        try saveVideo(videoURL: videoURL, to: album)
    }

    private func saveVideo(videoURL: URL, to album: PHAssetCollection?) throws {
        var created = false
        try PHPhotoLibrary.shared().performChangesAndWait {
            guard let asset = PHAssetChangeRequest.creationRequestForAssetFromVideo(atFileURL: videoURL)?.placeholderForCreatedAsset
            else { return }
            created = true
            if let album, let albumRequest = PHAssetCollectionChangeRequest(for: album) {
                albumRequest.addAssets([asset] as NSArray)
            }
        }
        guard created else { throw CocoaError(.fileReadUnknown) }
    }
    #endif
}
