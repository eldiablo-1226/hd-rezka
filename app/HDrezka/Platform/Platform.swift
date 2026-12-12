import SwiftUI
#if os(iOS)
import UIKit
#else
import AppKit
#endif

/// improvement: the one place that asks the operating system what device this is and talks to its services
/// (pasteboard, accessibility, images, system colours). Screens go through it instead of UIKit, so the macOS build
/// differs here and not in every view.
enum Platform {
    enum Idiom: Equatable {
        case phone
        case pad
        case mac
    }

    static var idiom: Idiom {
        #if os(iOS)
        switch UIDevice.current.userInterfaceIdiom {
        case .phone: return .phone
        case .mac: return .mac
        default: return .pad
        }
        #else
        return .mac
        #endif
    }

    /// The iPhone layout: tab bar, full-screen player, single-column lists. iPad and Mac share the wide one.
    static var usesCompactLayout: Bool { idiom == .phone }

    /// The app's own Application Support folder. iOS gives every app its own container; an unsandboxed Mac app shares
    /// ~/Library/Application Support with every other app, so its files go in a folder named by its bundle ID (the
    /// Debug build's `.dev` ID keeps the tests away from the installed app's downloads and progress).
    static var applicationSupportDirectory: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        #if os(iOS)
        return base
        #else
        return base.appendingPathComponent(Bundle.main.bundleIdentifier ?? "me.keet.HDRezka", isDirectory: true)
        #endif
    }

    static func copy(_ text: String) {
        #if os(iOS)
        UIPasteboard.general.string = text
        #else
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        #endif
    }

    #if os(iOS)
    static var isVoiceOverRunning: Bool { UIAccessibility.isVoiceOverRunning }

    static var isReduceMotionEnabled: Bool { UIAccessibility.isReduceMotionEnabled }
    #else
    static var isVoiceOverRunning: Bool { NSWorkspace.shared.isVoiceOverEnabled }

    static var isReduceMotionEnabled: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }
    #endif

    /// improvement: VoiceOver reads a change that appears away from its focus, such as a footer or a slow-site line.
    /// Only while VoiceOver runs: nobody else hears it, and under XCTest the post stalled the main thread for minutes.
    @MainActor
    static func announce(_ text: String) {
        guard isVoiceOverRunning else { return }
        #if os(iOS)
        UIAccessibility.post(notification: .announcement, argument: text)
        #else
        guard let window = NSApp.mainWindow ?? NSApp.keyWindow else { return }
        NSAccessibility.post(element: window, notification: .announcementRequested,
                             userInfo: [.announcement: text, .priority: NSAccessibilityPriorityLevel.high.rawValue])
        #endif
    }
}

#if os(iOS)
typealias PlatformImage = UIImage

extension PlatformImage {
    /// Best-quality JPEG, as the original sent for the Now Playing artwork.
    var platformJPEGData: Data? { jpegData(compressionQuality: 1) }

    var platformCGImage: CGImage? { cgImage }
}

extension Color {
    static var platformBackground: Color { Color(uiColor: .systemBackground) }
    static var platformSecondaryBackground: Color { Color(uiColor: .secondarySystemBackground) }
    static var platformGroupedBackground: Color { Color(uiColor: .systemGroupedBackground) }
}
#else
typealias PlatformImage = NSImage

extension PlatformImage {
    /// Best-quality JPEG, as the iOS build sends for the Now Playing artwork.
    var platformJPEGData: Data? {
        guard let tiff = tiffRepresentation, let bitmap = NSBitmapImageRep(data: tiff) else { return nil }
        return bitmap.representation(using: .jpeg, properties: [.compressionFactor: 1.0])
    }

    var platformCGImage: CGImage? { cgImage(forProposedRect: nil, context: nil, hints: nil) }
}

extension Color {
    static var platformBackground: Color { Color(nsColor: .windowBackgroundColor) }
    static var platformSecondaryBackground: Color { Color(nsColor: .controlBackgroundColor) }
    static var platformGroupedBackground: Color { Color(nsColor: .windowBackgroundColor) }
}
#endif
