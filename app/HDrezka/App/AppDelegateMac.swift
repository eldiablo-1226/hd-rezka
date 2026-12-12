#if os(macOS)
import AppKit
import UserNotifications

/// improvement: the Mac app's delegate. It does what AppDelegate does on iOS at launch; the Mac has no background
/// URLSession to hand back to.
class AppDelegate: NSObject, NSApplicationDelegate, UNUserNotificationCenterDelegate {

    func applicationDidFinishLaunching(_ notification: Notification) {
        configureAppLaunch(notificationDelegate: self)
    }

    /// Closing the last window quits, as in other Mac players built around one window. improvement: not while a film
    /// downloads; the Mac's downloads live only as long as the app, and the Dock icon brings the window back.
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        !DownloadManager.shared.hasActiveDownloads
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        Self.terminateReply(hasActiveDownloads: DownloadManager.shared.hasActiveDownloads,
                            confirm: Self.confirmQuitWhileDownloading)
    }

    /// improvement: ⌘Q while a film downloads asks first; the download ends with the app and starts over next time.
    static func terminateReply(hasActiveDownloads: Bool, confirm: () -> Bool) -> NSApplication.TerminateReply {
        guard hasActiveDownloads else { return .terminateNow }
        return confirm() ? .terminateNow : .terminateCancel
    }

    private static func confirmQuitWhileDownloading() -> Bool {
        let alert = NSAlert()
        alert.messageText = String(localized: "key_quit_while_downloading")
        alert.informativeText = String(localized: "key_quit_while_downloading_detail")
        alert.addButton(withTitle: String(localized: "key_quit"))
        alert.addButton(withTitle: String(localized: "key_cancel"))
        return alert.runModal() == .alertFirstButtonReturn
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification, withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.banner, .list, .sound, .badge])
    }
}
#endif
