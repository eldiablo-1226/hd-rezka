import XCTest
import SwiftUI
import AVFoundation
@testable import HDrezka
#if os(iOS)
import UIKit
typealias TestPlatformView = UIView
#else
import AppKit
typealias TestPlatformView = NSView
#endif

/// improvement: the one way the tests put a SwiftUI view in a window, on iOS (UIHostingController in a UIWindow) and
/// on the Mac (NSHostingController in an NSWindow). The default size is the 402×874 pt iPhone the layout tests measure.
@MainActor
final class HostedView {
    #if os(iOS)
    private let window: UIWindow
    private let host: UIViewController
    #else
    private let window: NSWindow
    private let host: NSViewController
    #endif

    /// The hosting controller's view, the root to read accessibility elements from.
    var view: TestPlatformView { host.view }

    init(_ content: some View, size: CGSize = CGSize(width: 402, height: 874)) {
        #if os(iOS)
        host = UIHostingController(rootView: content)
        window = UIWindow(frame: CGRect(origin: .zero, size: size))
        window.rootViewController = host
        window.makeKeyAndVisible()
        #else
        host = NSHostingController(rootView: content)
        window = NSWindow(contentRect: CGRect(origin: .zero, size: size), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentViewController = host
        window.setContentSize(size)
        window.orderBack(nil)
        #endif
        layout()
    }

    func layout() {
        #if os(iOS)
        host.view.layoutIfNeeded()
        #else
        host.view.layoutSubtreeIfNeeded()
        #endif
    }

    func close() {
        #if os(iOS)
        window.isHidden = true
        #else
        window.close()
        #endif
    }
}

/// The height a SwiftUI view asks for at `width`, as its hosting controller measures it.
@MainActor
func fittingHeight(of content: some View, width: CGFloat) -> CGFloat {
    let size = CGSize(width: width, height: .greatestFiniteMagnitude)
    #if os(iOS)
    return UIHostingController(rootView: content).sizeThatFits(in: size).height
    #else
    return NSHostingController(rootView: content).sizeThatFits(in: size).height
    #endif
}

/// Whether SF Symbols has `name` on this system.
func systemSymbolExists(_ name: String) -> Bool {
    #if os(iOS)
    UIImage(systemName: name) != nil
    #else
    NSImage(systemSymbolName: name, accessibilityDescription: nil) != nil
    #endif
}

/// A player view for the shared Coordinator (PlayerViewComponent) without one on screen, on either platform.
final class StubPlayerHost: PlayerHost {
    var player: AVPlayer?
    func setExitsFullScreenWhenPlaybackEnds(_ exits: Bool) {}

    /// Whether each alert asked for offered «Повторить»; `onFailure` lets a test wait for one.
    var failures: [Bool] = []
    var onFailure: (() -> Void)?
    var presents = true
    func presentPlaybackFailure(title: String, retry: (() -> Void)?, close: @escaping () -> Void) -> Bool {
        failures.append(retry != nil)
        onFailure?()
        return presents
    }
}

/// A cookie store of a test's own: `AccountNetwork.logout` empties the store it's given, and the shared one holds the host
/// app's real session. shortcut: `removeCookies(since:)` removes all, as logout passes `.distantPast`.
final class MemoryCookieStorage: HTTPCookieStorage {
    private var stored: [HTTPCookie] = []
    override var cookies: [HTTPCookie]? { stored }
    override func setCookie(_ cookie: HTTPCookie) {
        stored.removeAll { $0.name == cookie.name && $0.domain == cookie.domain && $0.path == cookie.path }
        stored.append(cookie)
    }
    override func deleteCookie(_ cookie: HTTPCookie) { stored.removeAll { $0 === cookie } }
    override func cookies(for url: URL) -> [HTTPCookie]? {
        guard let host = url.host else { return [] }
        return stored.filter { cookie in
            let domain = cookie.domain.hasPrefix(".") ? String(cookie.domain.dropFirst()) : cookie.domain
            return host == domain || host.hasSuffix("." + domain)
        }
    }
    override func removeCookies(since date: Date) { stored.removeAll() }
}

extension XCTestCase {
    /// Puts the host app's account flags back after the test: fixture pages go through `checkPremium`, which writes
    /// "hasPremium" and "sessionExpired", and `AccountService.logout` clears «Досмотреть». The tests run inside the app.
    func keepHostAccountDefaults() {
        let defaults = UserDefaults.standard
        let kept = ["hasPremium", "sessionExpired", "isLoggedIn", "continueWatchingCache"].map { ($0, defaults.object(forKey: $0)) }
        addTeardownBlock {
            for (key, value) in kept {
                if let value { defaults.set(value, forKey: key) } else { defaults.removeObject(forKey: key) }
            }
        }
    }
}
