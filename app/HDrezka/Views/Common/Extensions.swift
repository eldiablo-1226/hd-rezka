import SwiftUI
#if os(iOS)
import UIKit
#endif

/// Runs `action` on the first `onAppear` only (0x1000dfa10).
struct ViewDidLoadModifier: ViewModifier {
    @State private var didLoad = false
    private let action: (() -> Void)?

    init(perform action: (() -> Void)? = nil) {
        self.action = action
    }

    func body(content: Content) -> some View {
        content.onAppear {
            if didLoad == false {
                didLoad = true
                action?()
            }
        }
    }
}

extension View {
    func onLoad(perform action: (() -> Void)? = nil) -> some View {
        modifier(ViewDidLoadModifier(perform: action))
    }

    /// improvement: the one primary action in Liquid Glass on iOS 26 and later (the user's choice, 2026-11-11);
    /// `.borderedProminent` before it.
    func primaryButtonStyle() -> some View {
        modifier(ActionButtonStyle(isProminent: true))
    }

    /// Secondary actions and chips: clear Liquid Glass on iOS 26 and later, `.bordered` before it.
    func secondaryButtonStyle() -> some View {
        modifier(ActionButtonStyle(isProminent: false))
    }
}

/// Glass is a capsule, like the system's bars and segments around it. At accessibility sizes labels wrap to several
/// lines and a capsule turns into a tall pill whose ends cut into the text, so it becomes a rounded rectangle there.
/// This inner shape wins over the call site's, which stays for the bordered styles. Tint comes from the call site.
private struct ActionButtonStyle: ViewModifier {
    var isProminent: Bool
    @Environment(\.dynamicTypeSize) private var typeSize

    @ViewBuilder
    func body(content: Content) -> some View {
        if #available(iOS 26.0, macOS 26.0, *) {
            let shape: ButtonBorderShape = typeSize.isAccessibilitySize
                ? .roundedRectangle(radius: DesignTokens.radiusButton) : .capsule
            if isProminent {
                #if os(macOS)
                // improvement: the Mac's prominent glass brightened the ember fill to about 4.4:1 under white; bordered
                // prominent draws Ember Fill as it is (about 4.8:1), as the Mac's own default buttons do.
                content.buttonStyle(.borderedProminent).buttonBorderShape(shape)
                #else
                content.buttonStyle(.glassProminent).buttonBorderShape(shape)
                #endif
            } else {
                #if os(macOS)
                // improvement: the Mac fills tinted glass with its tint, so the secondary buttons' `.primary` tint drew
                // a white capsule in dark mode and a black one in light; the Mac's secondary action is a bordered one.
                content.buttonStyle(.bordered).buttonBorderShape(shape)
                #else
                content.buttonStyle(.glass).buttonBorderShape(shape)
                #endif
            }
        } else if isProminent {
            content.buttonStyle(.borderedProminent)
        } else {
            content.buttonStyle(.bordered)
        }
    }
}

#if os(iOS)
extension UINavigationController {
    /// Drops the pop-gesture delegate so the swipe back works with a hidden navigation bar,
    /// except on iOS 17.0–17.4 (0x1000e006c).
    override open func viewDidLoad() {
        super.viewDidLoad()
        if SystemVersion().os.majorVersion == 17 {
            if SystemVersion().os.minorVersion >= 5 {
                interactivePopGestureRecognizer?.delegate = nil
            }
        } else {
            interactivePopGestureRecognizer?.delegate = nil
        }
    }
}
#endif
