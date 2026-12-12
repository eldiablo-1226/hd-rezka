import SwiftUI

/// improvement: spacing and corner radii on an 8pt grid, shared by the iPhone views and their iPad twins.
/// Only values that views use live here; add a token when a second view needs the same number.
enum DesignTokens {
    static let space4: CGFloat = 4
    static let space8: CGFloat = 8
    static let space16: CGFloat = 16
    static let space24: CGFloat = 24

    /// Concentric with `radiusPoster` at a `space4` inset.
    static let radiusBadge: CGFloat = 4
    static let radiusPoster: CGFloat = 8
    static let radiusButton: CGFloat = 12

    /// The least height of a control's label or a tappable row: a fingertip's 44 pt on iOS. improvement: on the Mac a
    /// pointer's 22 pt, which a bordered button's bezel brings to about 28; at 44 the page's buttons stood 52–56 pt tall.
    #if os(macOS)
    static let minTarget: CGFloat = 22
    #else
    static let minTarget: CGFloat = 44
    #endif

    /// improvement (Fluent, the owner's choice of 2026-12-12): motion. Springs and one decelerating curve, never linear
    /// or the stock ease: a quick start and a long, soft stop. Only transform and opacity are animated (Fluent.swift).
    enum Motion {
        /// A control that changes state: a segment, a list that opens, a toast.
        static let snappy = Animation.snappy(duration: 0.3)
        /// Content that moves, grows or fades in: a longer settle.
        static let smooth = Animation.smooth(duration: 0.45)
        /// A finger on a card: it sinks at once and comes back on the spring's tail.
        static let press = Animation.spring(response: 0.22, dampingFraction: 0.82)
        /// The pointer's lift and glow.
        static let hover = Animation.spring(response: 0.32, dampingFraction: 0.78)
        /// Fluent's decelerate curve, cubic-bezier(0.16, 1, 0.3, 1): the cascade's rise.
        static let decelerate = Animation.timingCurve(0.16, 1, 0.3, 1, duration: 0.5)
        /// A skeleton's shimmer, the same curve looping.
        static let shimmer = Animation.timingCurve(0.16, 1, 0.3, 1, duration: 1.75).repeatForever(autoreverses: false)

        static let pressScale: CGFloat = 0.98
        static let hoverScale: CGFloat = 1.015
        static let hoverLift: CGFloat = -2
        /// How far a card rises as it appears.
        static let rise: CGFloat = 10
        /// The gap between two cards of a cascade, and how many cards it spans: about a phone's first screen.
        static let cascadeStep = 0.03
        static let cascadeLength = 12
        /// The share of the scroll a page's glow travels.
        static let parallax: CGFloat = 0.5

        /// No animation under Reduce Motion: the change happens at once.
        static func animation(_ animation: Animation, reduceMotion: Bool) -> Animation? {
            reduceMotion ? nil : animation
        }

        /// A list's rows coming and going, a form's line appearing: `smooth`, or none under Reduce Motion, read when the
        /// change happens (outside a view's body, where the environment isn't at hand).
        static var contentChange: Animation? {
            animation(smooth, reduceMotion: Platform.isReduceMotionEnabled)
        }

        /// The card at `index` starts this long after the first; nil past the cascade, where a card just appears.
        static func cascadeDelay(_ index: Int) -> Double? {
            (0..<cascadeLength).contains(index) ? Double(index) * cascadeStep : nil
        }

        /// How far down the glow moves when the page has `scrolled` up, so it travels at `parallax` of the content's
        /// speed. Pulled down past the top, it stays with the header.
        static func parallaxOffset(scrolled: CGFloat) -> CGFloat {
            max(0, scrolled) * parallax
        }
    }

    /// improvement (the owner's ask of 2026-12-12): what a touch feels like on an iPhone, at a few moments only and only
    /// for what the user did; the page setting itself up stays quiet. A toast's own haptic (presentSuccess,
    /// presentFailure) isn't doubled. The Mac has none of these (`haptic`).
    enum Haptics {
        /// A card under the finger: a light tap as it sinks.
        static let press = SensoryFeedback.impact(weight: .light)
        /// A choice made: the page's half, a voice acting, a season, an episode, a quality.
        static let choice = SensoryFeedback.selection
        /// A change the site took (a bookmark's mark).
        static let saved = SensoryFeedback.success
        /// A change the site refused or never answered.
        static let refused = SensoryFeedback.error

        /// The finger going down, not lifting.
        static func isPressDown(from wasPressed: Bool, to isPressed: Bool) -> Bool {
            !wasPressed && isPressed
        }

        /// A choice the user changed: not the first, which the page sets as it opens, and not the same one again.
        static func isNewChoice<Value: Equatable>(from old: Value?, to new: Value?) -> Bool {
            old != nil && new != nil && old != new
        }
    }

    /// improvement (Fluent): depth. Two shadows under a card, a tight contact one and a soft ambient one, as Fluent's
    /// shadow4 and shadow16; dark grounds need them darker to be seen.
    enum Elevation {
        struct Shadow {
            let opacity: Double
            let radius: CGFloat
            let y: CGFloat
        }

        static let rest = [Shadow(opacity: 0.12, radius: 1, y: 0), Shadow(opacity: 0.14, radius: 2, y: 2)]
        /// Under the pointer.
        static let raised = [Shadow(opacity: 0.12, radius: 1, y: 0), Shadow(opacity: 0.16, radius: 8, y: 8)]

        static func shadowStrength(_ scheme: ColorScheme) -> Double {
            scheme == .dark ? 2 : 1
        }

        /// The 1 pt edge of a lit surface: brighter at the top where the light falls, darker at the bottom. Raised,
        /// its top catches more light.
        static func edge(_ scheme: ColorScheme, raised: Bool) -> LinearGradient {
            let top: Color = scheme == .dark ? .white.opacity(raised ? 0.3 : 0.16) : .white.opacity(raised ? 0.7 : 0.45)
            let bottom: Color = scheme == .dark ? .white.opacity(0.03) : .black.opacity(0.12)
            return LinearGradient(colors: [top, bottom], startPoint: .top, endPoint: .bottom)
        }
    }

    /// improvement (Fluent): materials. Mica is the window's opaque ground with the ember mixed in; acrylic is the
    /// system's blur under a layer of the ground's colour and a fine grain; the reveal is the glow under the pointer.
    enum Surface {
        /// The ember in Mica, at the top and the bottom of the window.
        static func mica(_ scheme: ColorScheme) -> (top: Double, bottom: Double) {
            scheme == .dark ? (0.07, 0.02) : (0.04, 0.012)
        }

        /// The ground's colour over the acrylic's blur: what's under it shows as shapes and colour, not as text.
        static let acrylicTint = 0.6
        /// The ground's colour over a pinned bar's thinner blur (BarAcrylic): less than a sheet's, so it reads as glass.
        static let barTint = 0.35
        static let noise = 0.025
        static let revealGlow = 0.08
        static let revealEdge = 0.35
        /// The page's glow at its brightest, by ground.
        static func glow(_ scheme: ColorScheme) -> Double {
            scheme == .dark ? 0.32 : 0.28
        }
    }
}
