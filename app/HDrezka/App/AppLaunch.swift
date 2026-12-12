import Foundation
import Nuke
import UserNotifications

/// improvement: the launch setup both platforms' delegates run (AppDelegate.swift on iOS, AppDelegateMac.swift on the Mac).
func configureAppLaunch(notificationDelegate: UNUserNotificationCenterDelegate) {
    DefaultSettings.register()  // improvement: one default per settings key (DefaultSettings.values)
    UNUserNotificationCenter.current().delegate = notificationDelegate
    // improvement (critique r1): a poster gives up after `siteTimeout` without data, like the site's pages. Nuke waited
    // 60 s, and its six loading slots held a stalled poster, so the page's poster stayed a grey fill.
    let images = DataLoader.defaultConfiguration
    images.timeoutIntervalForRequest = siteTimeout
    ImagePipeline.shared = ImagePipeline(configuration: .init(dataLoader: DataLoader(configuration: images)))
}
