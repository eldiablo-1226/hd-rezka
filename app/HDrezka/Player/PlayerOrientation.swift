#if os(iOS)
import UIKit

/// 1.6.1's «Принудительный поворот»: while the player is open, an iPhone's window allows landscape only and turns with the
/// notch to the left, the rotation lock or not. Closing the player gives the rotation back. An iPad's player already
/// fills a wide window.
@MainActor
enum PlayerOrientation {
    /// What AppDelegate answers UIKit while the player is open; nil otherwise.
    private(set) static var lockedMask: UIInterfaceOrientationMask?

    static var supported: UIInterfaceOrientationMask {
        lockedMask ?? (Platform.idiom == .phone ? .allButUpsideDown : .all)
    }

    static func lock(isForced: Bool = UserDefaults.standard.bool(forKey: "forcePlayerLandscape")) {
        guard isForced, Platform.idiom == .phone, lockedMask == nil else { return }
        lockedMask = .landscape
        updateSupported()
        scene?.requestGeometryUpdate(.iOS(interfaceOrientations: .landscapeRight))
    }

    static func unlock() {
        guard lockedMask != nil else { return }
        lockedMask = nil
        // No turn asked for: the system takes the way the phone is held, so a phone on its side stays in landscape.
        updateSupported()
    }

    private static var scene: UIWindowScene? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        return scenes.first { $0.activationState == .foregroundActive } ?? scenes.first
    }

    private static func updateSupported() {
        scene?.windows.forEach { $0.rootViewController?.setNeedsUpdateOfSupportedInterfaceOrientations() }
    }
}
#endif
