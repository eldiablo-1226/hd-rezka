import XCTest
import SwiftUI
#if os(iOS)
import UIKit
#else
import AppKit
#endif
@testable import HDrezka

/// The platform layer (`Platform/`): what device the app thinks it runs on, and the download destinations it offers.
final class PlatformSupportTests: XCTestCase {
    // MARK: - Device

    #if os(iOS)
    func testIdiomFollowsTheSimulatorsDevice() {
        switch UIDevice.current.userInterfaceIdiom {
        case .phone:
            XCTAssertEqual(Platform.idiom, .phone)
            XCTAssertTrue(Platform.usesCompactLayout, "iPhone keeps the tab bar and the full-screen player")
        case .pad:
            XCTAssertEqual(Platform.idiom, .pad)
            XCTAssertFalse(Platform.usesCompactLayout, "iPad keeps the sidebar and the in-page player")
        default:
            XCTFail("tests run on an iPhone or iPad simulator")
        }
    }

    /// 1.6.1's «Принудительный поворот»: UIKit asks the app's delegate, so the lock has to answer there.
    @MainActor
    func testTheOpenPlayerAllowsLandscapeOnlyOnAnIPhone() {
        let delegate = AppDelegate()
        func allowed() -> UIInterfaceOrientationMask { delegate.application(.shared, supportedInterfaceOrientationsFor: nil) }
        let usual = allowed()
        XCTAssertTrue(usual.contains(.portrait))
        PlayerOrientation.lock(isForced: false)
        XCTAssertEqual(allowed(), usual, "switched off, the player keeps the system's orientation")
        PlayerOrientation.lock(isForced: true)
        XCTAssertEqual(allowed(), Platform.idiom == .phone ? .landscape : usual)
        PlayerOrientation.unlock()
        XCTAssertEqual(allowed(), usual, "closing the player gives the rotation back")
    }
    #else
    func testTheMacTakesTheWideLayout() {
        XCTAssertEqual(Platform.idiom, .mac)
        XCTAssertFalse(Platform.usesCompactLayout, "the Mac keeps the sidebar and the in-page player, as the iPad")
    }

    /// «Всегда русский»: an English Mac gets the Russian strings, as the site's content is Russian; a Ukrainian system
    /// keeps Ukrainian. With no localization for the system's languages the app takes its development region.
    func testTheMacBuildIsRussianOnAnEnglishSystem() {
        XCTAssertEqual(Bundle.main.developmentLocalization, "ru")
        XCTAssertFalse(Bundle.main.localizations.contains("en"), "an English Mac would get the English strings")
        XCTAssertTrue(Bundle.main.localizations.contains("uk"))
    }

    /// Each place of the sidebar keeps its own hdr:// link (ContentViewMac), the library's places too.
    func testEachSidebarPlaceOpensItsOwnLink() {
        let places: [AppTab] = [.home, .catalog, .profile, .search, .watchLater, .bookmarks, .updates, .downloads]
        for place in places {
            var links = TabLinks()
            links.open("https://ijobs.app/films/x/1-y.html", in: place)
            XCTAssertEqual(places.filter { links[keyPath: $0.link].isPresented }, [place])
        }
    }

    /// Closing the window quits the app, but not while a film downloads: the Mac's downloads end with the app.
    @MainActor
    func testClosingTheWindowKeepsTheAppWhileAFilmDownloads() throws {
        let manager = DownloadManager.shared
        let delegate = AppDelegate()
        try XCTSkipIf(manager.hasActiveDownloads, "a download of the app's own is running")
        XCTAssertTrue(delegate.applicationShouldTerminateAfterLastWindowClosed(.shared))
        let download = makeDownload(destination: .app)
        manager.downloads.insert(download, at: 0)
        defer { manager.downloads.removeAll { $0.id == download.id } }
        XCTAssertFalse(delegate.applicationShouldTerminateAfterLastWindowClosed(.shared))
    }

    /// A place of the Mac's sidebar lives as long as its window: back after 15 minutes, it loads again.
    func testAPlaceReloadsAfterFifteenMinutes() {
        let shown = Date(timeIntervalSince1970: 1_000_000)
        XCTAssertFalse(PlaceFreshness.isStale(since: shown, now: shown.addingTimeInterval(14 * 60)))
        XCTAssertTrue(PlaceFreshness.isStale(since: shown, now: shown.addingTimeInterval(15 * 60)))
        XCTAssertFalse(PlaceFreshness.isStale(since: shown, now: shown), "just shown")
    }

    /// ⌘Q while a film downloads asks first, and «Отмена» keeps the app; with nothing downloading it just quits.
    func testQuittingWhileAFilmDownloadsAsksFirst() {
        XCTAssertEqual(AppDelegate.terminateReply(hasActiveDownloads: false, confirm: {
            XCTFail("asked with nothing downloading")
            return false
        }), .terminateNow)
        XCTAssertEqual(AppDelegate.terminateReply(hasActiveDownloads: true, confirm: { false }), .terminateCancel)
        XCTAssertEqual(AppDelegate.terminateReply(hasActiveDownloads: true, confirm: { true }), .terminateNow)
    }

    /// «Смотреть ▾»: the arrow is as tall as «Смотреть» beside it, lists the qualities and plays the one picked.
    /// SwiftUI's Menu kept the Mac's fixed bezel, 21 pt beside the 48 pt button.
    @MainActor
    func testTheQualityArrowIsAsTallAsItsRowAndPlaysThePickedQuality() throws {
        var picked: String?
        let row = HStack(spacing: 8) {
            Color.clear.frame(width: 200, height: 48)
            QualityPullDown(qualities: ["1080p", "720p"]) { picked = $0 }
                .frame(width: 44)
        }
        .fixedSize(horizontal: false, vertical: true)
        let host = HostedView(row, size: CGSize(width: 300, height: 120))
        defer { host.close() }
        let button = try XCTUnwrap(Self.popUpButton(in: host.view))
        XCTAssertEqual(button.frame.height, 48, accuracy: 1)
        XCTAssertEqual(button.bezelStyle, .flexiblePush)
        XCTAssertEqual(Array(button.itemTitles.dropFirst()), ["1080p", "720p"], "a pull-down's first item is its face")
        button.menu?.performActionForItem(at: 2)
        XCTAssertEqual(picked, "720p")

        // Off while the page has nothing to play (no choice yet, seasons loading).
        let off = HostedView(QualityPullDown(qualities: ["1080p"]) { _ in }.frame(width: 44).disabled(true),
                             size: CGSize(width: 100, height: 60))
        defer { off.close() }
        XCTAssertEqual(Self.popUpButton(in: off.view)?.isEnabled, false)
    }

    private static func popUpButton(in view: NSView) -> NSPopUpButton? {
        if let button = view as? NSPopUpButton { return button }
        return view.subviews.lazy.compactMap { popUpButton(in: $0) }.first
    }
    #endif

    @MainActor
    func testAnnounceIsSilentWithoutVoiceOver() {
        // Under XCTest VoiceOver is off, and a post stalled the main thread for minutes; announce must skip it.
        XCTAssertFalse(Platform.isVoiceOverRunning)
        let start = Date()
        Platform.announce("Скопировано")
        XCTAssertLessThan(Date().timeIntervalSince(start), 1)
    }

    // The simulator's pasteboard only: on the Mac the test would replace what the owner copied.
    #if os(iOS)
    func testCopyPutsTheTextOnThePasteboard() {
        let text = "https://cdn.example/\(UUID().uuidString).mp4"
        Platform.copy(text)
        XCTAssertEqual(UIPasteboard.general.string, text)
    }
    #endif

    func testJPEGFromAnImage() throws {
        #if os(iOS)
        let image = UIGraphicsImageRenderer(size: CGSize(width: 4, height: 4)).image { context in
            UIColor.red.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 4, height: 4))
        }
        #else
        let image = NSImage(size: CGSize(width: 4, height: 4), flipped: false) { rect in
            NSColor.red.setFill()
            rect.fill()
            return true
        }
        #endif
        let jpeg = try XCTUnwrap(image.platformJPEGData)
        XCTAssertEqual(Array(jpeg.prefix(2)), [0xFF, 0xD8], "JPEG starts with SOI")
        XCTAssertNotNil(PlatformImage(data: jpeg))
    }

    #if os(iOS)
    func testApplicationSupportIsTheContainersOwn() {
        XCTAssertEqual(Platform.applicationSupportDirectory,
                       FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0])
    }
    #else
    /// The Mac's Application Support is shared by every app: the app's files live in a folder of its own, and the
    /// tests' host (Debug) is not the installed app.
    func testApplicationSupportIsTheDebugBuildsOwnFolderOnTheMac() {
        XCTAssertEqual(Platform.applicationSupportDirectory.lastPathComponent, "me.keet.HDRezka.dev")
    }
    #endif

    // MARK: - Test hosting

    @MainActor
    func testAViewIsHostedInAWindowAndMeasured() {
        let host = HostedView(Text("Смотреть").padding(), size: CGSize(width: 300, height: 200))
        defer { host.close() }
        XCTAssertEqual(host.view.bounds.width, 300, accuracy: 1)
        XCTAssertGreaterThan(fittingHeight(of: Text("Смотреть").padding(), width: 300), 20)
    }

    // MARK: - Download destinations

    #if os(iOS)
    func testAllThreeDestinationsOnIOS() {
        XCTAssertEqual(DownloadDestination.available, [.app, .gallery, .files])
        for destination in DownloadDestination.allCases {
            XCTAssertEqual(destination.effective, destination)
        }
    }
    #else
    func testTheMacOffersTheAppAndTheDownloadsFolder() {
        XCTAssertEqual(DownloadDestination.available, [.app, .files])
        XCTAssertEqual(DownloadDestination.gallery.effective, .app, "no Photos on the Mac")
        XCTAssertEqual(DownloadDestination.files.effective, .files)
    }

    /// A «Галерея» entry read on the Mac stays in the list and plays from the app's downloads.
    @MainActor
    func testAStoredGalleryEntryIsKeptAndPlaysFromTheApp() throws {
        let id = UUID()
        let json = """
        [{"id":"\(id.uuidString)","title":"Movie","subtitle":"","poster":"p","quality":"720p","sourceURL":"https://x/y.mp4","fileName":"\(id.uuidString).mp4","state":"completed","createdAt":0,"destination":"gallery","receivedBytes":10,"totalBytes":10}]
        """
        let loaded = DownloadManager.loadMetadata(from: try metadataFile(json))
        XCTAssertTrue(loaded.intact)
        let entry = try XCTUnwrap(loaded.downloads.first)
        XCTAssertEqual(entry.destination.effective, .app)
        let manager = DownloadManager.shared
        let file = appDownloadsFolder.appendingPathComponent(entry.fileName)
        try FileManager.default.createDirectory(at: appDownloadsFolder, withIntermediateDirectories: true)
        try Data("video".utf8).write(to: file)
        defer {
            manager.delete(entry)
            drainMainQueue()
        }
        XCTAssertEqual(manager.localURL(for: entry)?.lastPathComponent, entry.fileName)
    }

    /// The Downloads folder refused the film: it stays in the app's downloads, marked «Приложение» and playable there.
    @MainActor
    func testTheDownloadsFolderFailingKeepsTheFilmInTheApp() throws {
        let manager = DownloadManager.shared
        let original = manager.filesDirectory
        manager.filesDirectory = { throw CocoaError(.fileWriteNoPermission) }
        defer { manager.filesDirectory = original }
        let download = makeDownload(destination: .files)
        let entry = try finish(download)
        XCTAssertTrue(FileManager.default.fileExists(atPath: appDownloadsFolder.appendingPathComponent(download.fileName).path))
        XCTAssertEqual(entry.destination, .app)
        XCTAssertEqual(entry.state, .completed)
        XCTAssertEqual(manager.localURL(for: entry)?.lastPathComponent, download.fileName)
    }

    /// «Показать в Finder» finds the file «Файлы» saved under the next free name.
    @MainActor
    func testAFilmSavedToFilesCanBeShownInFinder() throws {
        let manager = DownloadManager.shared
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: folder) }
        try Data("their own film".utf8).write(to: folder.appendingPathComponent("Movie — S1E2 [720p].mp4"))
        let original = manager.filesDirectory
        manager.filesDirectory = { folder }
        defer { manager.filesDirectory = original }
        let entry = try finish(makeDownload(destination: .files))
        XCTAssertTrue(try XCTUnwrap(entry.savedPath).hasSuffix("Movie — S1E2 [720p] 2.mp4"))
        XCTAssertEqual(manager.revealURL(for: entry)?.lastPathComponent, "Movie — S1E2 [720p] 2.mp4")
    }

    func testTheChosenFolderIsUsedWhileItIsThere() throws {
        let fm = FileManager.default
        let folder = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try fm.createDirectory(at: folder, withIntermediateDirectories: true)
        addTeardownBlock { try? fm.removeItem(at: folder) }
        let downloads = try fm.url(for: .downloadsDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
        XCTAssertEqual(try DownloadManager.macFilesFolder(stored: folder.path, fileManager: fm).path, folder.path)
        XCTAssertEqual(try DownloadManager.macFilesFolder(stored: folder.appendingPathComponent("gone").path, fileManager: fm).path,
                       downloads.path)
        XCTAssertEqual(try DownloadManager.macFilesFolder(stored: "", fileManager: fm).path, downloads.path)
    }
    #endif

    /// «Файлы» writes into a folder the user also uses (Documents on iOS, Downloads on the Mac): a file already there
    /// under the film's name stays, and the film takes the next free name, as Finder names a copy.
    @MainActor
    func testFilesKeepsTheUsersFileWithTheSameName() throws {
        let manager = DownloadManager.shared
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: folder) }
        let theirs = folder.appendingPathComponent("Movie — S1E2 [720p].mp4")
        try Data("their own film".utf8).write(to: theirs)
        let original = manager.filesDirectory
        manager.filesDirectory = { folder }
        defer { manager.filesDirectory = original }
        let entry = try finish(makeDownload(destination: .files))
        XCTAssertEqual(try String(contentsOf: theirs, encoding: .utf8), "their own film")
        XCTAssertEqual(try String(contentsOf: folder.appendingPathComponent("Movie — S1E2 [720p] 2.mp4"), encoding: .utf8),
                       "video")
        XCTAssertEqual(entry.destination, .files)
    }

    /// «Файлы» puts the film in the folder (Documents on iOS, the user's Downloads on the Mac) under its readable name.
    @MainActor
    func testFilesPutsTheFilmInTheFolderUnderItsName() throws {
        let manager = DownloadManager.shared
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: folder) }
        let original = manager.filesDirectory
        manager.filesDirectory = { folder }
        defer { manager.filesDirectory = original }
        let download = makeDownload(destination: .files)
        let entry = try finish(download)
        XCTAssertEqual(try String(contentsOf: folder.appendingPathComponent("Movie — S1E2 [720p].mp4"), encoding: .utf8), "video")
        XCTAssertEqual(entry.destination, .files)
        XCTAssertEqual(entry.state, .completed)
    }

    // MARK: - Notices

    /// A second toast replaces the first and stays its own full time; then it goes away by itself.
    @MainActor
    func testASecondNoticeReplacesTheFirst() async throws {
        let center = NoticeCenter(duration: .milliseconds(500))
        center.show("Скопировано", kind: .success)
        try await Task.sleep(for: .milliseconds(300))
        center.show("Загрузка начата", kind: .success)
        XCTAssertEqual(center.current?.text, "Загрузка начата")
        try await Task.sleep(for: .milliseconds(300))  // the first one's time is up, not the second's
        XCTAssertEqual(center.current?.text, "Загрузка начата")
        let deadline = Date().addingTimeInterval(3)
        while center.current != nil, Date() < deadline {
            try await Task.sleep(for: .milliseconds(50))
        }
        XCTAssertNil(center.current, "the toast goes away by itself")
    }

    func testStoredEntryWithEachDestinationIsRead() throws {
        for destination in DownloadDestination.allCases {
            let json = """
            [{"id":"E621E1F8-C36C-495A-93FC-0C247A3E6E5F","title":"Movie","subtitle":"S1E2","poster":"p","quality":"720p","sourceURL":"https://x/y.mp4","fileName":"E621E1F8-C36C-495A-93FC-0C247A3E6E5F.mp4","state":"completed","createdAt":0,"destination":"\(destination.rawValue)","receivedBytes":10,"totalBytes":20}]
            """
            let loaded = DownloadManager.loadMetadata(from: try metadataFile(json))
            XCTAssertTrue(loaded.intact, "\(destination)")
            XCTAssertEqual(loaded.downloads.map(\.title), ["Movie"], "\(destination)")
            XCTAssertEqual(loaded.downloads.first?.destination, destination)
        }
    }

    private var appDownloadsFolder: URL {
        Platform.applicationSupportDirectory.appendingPathComponent("Downloads", isDirectory: true)
    }

    private func makeDownload(destination: DownloadDestination) -> Download {
        let id = UUID()
        return Download(id: id, title: "Movie", subtitle: "S1E2", poster: "", quality: "720p", sourceURL: "https://x/y.mp4",
                        fileName: id.uuidString + ".mp4", state: .downloading, createdAt: Date(), destination: destination,
                        receivedBytes: 0, totalBytes: 0)
    }

    private func drainMainQueue() {
        let drained = expectation(description: "main queue drained")
        DispatchQueue.main.async { drained.fulfill() }
        wait(for: [drained], timeout: 5)
    }

    /// Hands a finished file to the manager, as the session does on its own queue, and returns the entry after.
    @MainActor
    private func finish(_ download: Download) throws -> Download {
        let manager = DownloadManager.shared
        let location = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try Data("video".utf8).write(to: location)
        addTeardownBlock { @MainActor in
            try? FileManager.default.removeItem(at: location)
            manager.delete(download)
            // The row goes on main: wait for it, or the run ends first and leaves «Movie» in the app's «Загрузки».
            self.drainMainQueue()
        }
        manager.downloads.insert(download, at: 0)
        let task = URLSession.shared.downloadTask(with: URL(string: "https://example.invalid/movie.mp4")!)
        task.taskDescription = download.id.uuidString
        let finished = expectation(description: "delegate returned")
        DispatchQueue.global().async {
            manager.urlSession(URLSession.shared, downloadTask: task, didFinishDownloadingTo: location)
            finished.fulfill()
        }
        wait(for: [finished], timeout: 5)
        drainMainQueue()
        return try XCTUnwrap(manager.downloads.first { $0.id == download.id })
    }

    private func metadataFile(_ contents: String) throws -> URL {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: folder) }
        let url = folder.appendingPathComponent("downloads.json")
        try Data(contents.utf8).write(to: url)
        return url
    }
}
