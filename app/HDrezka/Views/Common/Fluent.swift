import SwiftUI

// improvement (Fluent, the owner's choice of 2026-12-12): depth, light and motion in the manner of Windows 11's Fluent
// Design over the system's own controls, which stay system. Mica grounds, acrylic layers, lit card edges over layered
// shadows, the pointer's reveal, cards that answer the finger and the pointer, a zoom from a card into its page, a
// cascade as a listing arrives. The numbers are DesignTokens' Motion, Elevation and Surface. Everything that moves moves
// by transform or opacity, and Reduce Motion stills it.

// MARK: Mica

/// The window's ground: the system background with the ember mixed in, barely, most at the top. Opaque, so text keeps
/// its contrast; it only warms the page.
struct MicaBackground: View {
    var grouped = false
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let tint = DesignTokens.Surface.mica(scheme)
        (grouped ? Color.platformGroupedBackground : Color.platformBackground)
            .overlay {
                LinearGradient(colors: [Color.accentColor.opacity(tint.top), Color.accentColor.opacity(tint.bottom)],
                               startPoint: .top, endPoint: .bottom)
            }
            .ignoresSafeArea()
            .accessibilityHidden(true)
    }
}

// MARK: Acrylic

/// A layer over other content: the system's blur (which Reduce Transparency makes opaque), the ground's colour over it
/// at `acrylicTint`, and the grain.
struct AcrylicBackground: View {
    var ground = Color.platformGroupedBackground

    var body: some View {
        Rectangle()
            .fill(.regularMaterial)
            .overlay(ground.opacity(DesignTokens.Surface.acrylicTint))
            .overlay(NoiseTexture())
            .accessibilityHidden(true)
    }
}

/// improvement (Fluent, the owner's note of 2026-12-12): the ground of a bar pinned under the navigation bar, the title
/// page's «Смотреть | О фильме». The sheets' acrylic read there as a flat grey strip with hard edges between the bar's
/// glass and the page. This one is a thinner blur under less of the ground's colour, reaches up under the bar and the
/// status bar so the two read as one pane (`barEdgeEffectHidden`), and fades out below the segment instead of ending in
/// an edge. It takes no touches.
struct BarAcrylic: View {
    /// Past the top of the screen.
    private static let reach: CGFloat = 200
    private static let fade = DesignTokens.space16

    var body: some View {
        Rectangle()
            .fill(.thinMaterial)
            .overlay(Color.platformBackground.opacity(DesignTokens.Surface.barTint))
            .overlay(NoiseTexture())
            .mask {
                VStack(spacing: 0) {
                    Rectangle()
                    LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom)
                        .frame(height: Self.fade)
                }
            }
            .padding(.top, -Self.reach)
            .padding(.bottom, -Self.fade)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

extension View {
    /// The system's edge under the navigation bar hidden while `hidden`, on iOS 26 and later: a pinned bar's BarAcrylic
    /// is the bar's glass then. Over it the system's edge ended in a line just above the segment. Before iOS 26 the bar
    /// draws its own ground.
    func barEdgeEffectHidden(_ hidden: Bool) -> some View {
        modifier(BarEdgeEffect(hidden: hidden))
    }
}

private struct BarEdgeEffect: ViewModifier {
    var hidden: Bool

    func body(content: Content) -> some View {
        #if os(iOS)
        if #available(iOS 26, *) {
            content.scrollEdgeEffectHidden(hidden, for: .top)
        } else {
            content
        }
        #else
        content
        #endif
    }
}

/// The acrylic's grain: grey dots at `noise` opacity, one per pixel.
struct NoiseTexture: View {
    @Environment(\.displayScale) private var displayScale

    var body: some View {
        if let tile = Self.tile {
            Image(decorative: tile, scale: displayScale)
                .resizable(resizingMode: .tile)
                .opacity(DesignTokens.Surface.noise)
                .allowsHitTesting(false)
        }
    }

    /// 128 × 128 grey levels from a fixed seed (SplitMix64), so every surface has the same grain; made once.
    static let tile: CGImage? = {
        let side = 128
        var state: UInt64 = 0x2545_F491_4F6C_DD1D
        let pixels = (0..<side * side).map { _ -> UInt8 in
            state &+= 0x9E37_79B9_7F4A_7C15
            var z = state
            z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
            z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
            return UInt8(truncatingIfNeeded: z ^ (z >> 31))
        }
        guard let provider = CGDataProvider(data: Data(pixels) as CFData) else { return nil }
        return CGImage(width: side, height: side, bitsPerComponent: 8, bitsPerPixel: 8, bytesPerRow: side,
                       space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.none.rawValue),
                       provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent)
    }()
}

extension View {
    /// The page's ground is Mica. A list or a form lays its rows on it instead of its own grey, so its sections stand
    /// out from the ground by their shade alone. In an acrylic sheet (the sign-in form) the acrylic stays the ground.
    func micaBackground(grouped: Bool = false) -> some View {
        modifier(MicaGround(grouped: grouped))
    }

    /// improvement (Fluent): a sheet is acrylic, the page showing through it blurred under its rows. It was opaque from
    /// 2026-11-11, when the iOS 26 glass let the ember «Смотреть» through as an orange band; the acrylic's ground softens
    /// that band to a warm glow (the owner's choice, 2026-12-12). A list or form in it drops its own ground for it.
    func acrylicSheetBackground() -> some View {
        environment(\.isOnAcrylic, true)
            .scrollContentBackground(.hidden)
            .presentationBackground { AcrylicBackground() }
    }

    /// A card's depth: two shadows under `shape` and its lit edge. Raised (the pointer over its card, CardButtonStyle),
    /// the deeper shadows and the brighter edge fade in over the resting ones, by opacity alone.
    func elevation<S: InsettableShape>(_ shape: S, raised: Bool? = nil) -> some View {
        modifier(Elevation(shape: shape, raised: raised))
    }

    /// A poster's depth (`elevation` in the poster's rounded rectangle).
    func posterElevation() -> some View {
        elevation(RoundedRectangle(cornerRadius: DesignTokens.radiusPoster, style: .continuous))
    }
}

private struct MicaGround: ViewModifier {
    var grouped: Bool
    @Environment(\.isOnAcrylic) private var isOnAcrylic

    func body(content: Content) -> some View {
        content
            .scrollContentBackground(.hidden)
            .background {
                if !isOnAcrylic { MicaBackground(grouped: grouped) }
            }
    }
}

private struct OnAcrylicKey: EnvironmentKey {
    static let defaultValue = false
}

extension EnvironmentValues {
    /// Inside an acrylic sheet, whose acrylic is the ground of what it shows.
    var isOnAcrylic: Bool {
        get { self[OnAcrylicKey.self] }
        set { self[OnAcrylicKey.self] = newValue }
    }
}

// MARK: Elevation

/// What a card's style tells the card inside it, so its poster can rise with it.
struct CardHighlight: Equatable {
    var isHovered = false
    var isPressed = false

    /// Under the pointer and not pressed: pressing sets a card down again.
    var isRaised: Bool { isHovered && !isPressed }
}

private struct CardHighlightKey: EnvironmentKey {
    static let defaultValue = CardHighlight()
}

extension EnvironmentValues {
    var cardHighlight: CardHighlight {
        get { self[CardHighlightKey.self] }
        set { self[CardHighlightKey.self] = newValue }
    }
}

private struct Elevation<S: InsettableShape>: ViewModifier {
    var shape: S
    var raised: Bool?
    @Environment(\.cardHighlight) private var highlight
    @Environment(\.colorScheme) private var scheme

    func body(content: Content) -> some View {
        let isRaised = raised ?? highlight.isRaised
        content
            .overlay {
                ZStack {
                    shape.strokeBorder(DesignTokens.Elevation.edge(scheme, raised: false), lineWidth: 1)
                    // Built only while raised, so a phone's cards (no pointer) carry one stroke and one shadow pair.
                    if isRaised {
                        shape.strokeBorder(DesignTokens.Elevation.edge(scheme, raised: true), lineWidth: 1)
                            .transition(.opacity)
                    }
                }
                .allowsHitTesting(false)
            }
            .background {
                ZStack {
                    shadows(DesignTokens.Elevation.rest)
                    if isRaised {
                        shadows(DesignTokens.Elevation.raised)
                            .transition(.opacity)
                    }
                }
                // Only the shadow outside the shape: the fill that casts it would show under a see-through card (a
                // skeleton's fill, the toast's acrylic, which then had nothing to blur).
                .mask { Rectangle().inset(by: -32).subtracting(shape) }
                .allowsHitTesting(false)
            }
            .animation(DesignTokens.Motion.hover, value: isRaised)
    }

    /// One shape per shadow, so the second doesn't shade the first.
    private func shadows(_ layers: [DesignTokens.Elevation.Shadow]) -> some View {
        let strength = DesignTokens.Elevation.shadowStrength(scheme)
        return ZStack {
            ForEach(layers.indices, id: \.self) { index in
                let layer = layers[index]
                shape.fill(Color.black)
                    .shadow(color: .black.opacity(layer.opacity * strength), radius: layer.radius, y: layer.y)
            }
        }
    }
}

// MARK: Cards

/// improvement (Fluent): a poster card answers the pointer and the finger. Under the pointer it rises 2 pt, grows to
/// 1.015 and casts the raised shadow; pressed, it sinks to 0.98, and an iPhone taps the finger lightly as it goes down.
/// Only scale, offset and opacity move. Under Reduce Motion it stays where it is and dims while pressed. The iPad's
/// system lift and the Mac's 1.03 zoom gave way to it.
struct CardButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        CardButton(configuration: configuration)
    }

    static func scale(isPressed: Bool, isHovered: Bool, reduceMotion: Bool) -> CGFloat {
        guard !reduceMotion else { return 1 }
        if isPressed { return DesignTokens.Motion.pressScale }
        return isHovered ? DesignTokens.Motion.hoverScale : 1
    }

    static func lift(isPressed: Bool, isHovered: Bool, reduceMotion: Bool) -> CGFloat {
        !reduceMotion && isHovered && !isPressed ? DesignTokens.Motion.hoverLift : 0
    }
}

private struct CardButton: View {
    let configuration: ButtonStyleConfiguration
    @State private var isHovered = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let isPressed = configuration.isPressed
        configuration.label
            .environment(\.cardHighlight, CardHighlight(isHovered: isHovered, isPressed: isPressed))
            .scaleEffect(CardButtonStyle.scale(isPressed: isPressed, isHovered: isHovered, reduceMotion: reduceMotion))
            .offset(y: CardButtonStyle.lift(isPressed: isPressed, isHovered: isHovered, reduceMotion: reduceMotion))
            .opacity(reduceMotion && isPressed ? 0.7 : 1)
            .animation(isPressed ? DesignTokens.Motion.press : DesignTokens.Motion.hover, value: isPressed)
            .animation(DesignTokens.Motion.hover, value: isHovered)
            .onHover { isHovered = $0 }
            .haptic(DesignTokens.Haptics.press, trigger: isPressed, condition: DesignTokens.Haptics.isPressDown)
    }
}

// MARK: Connected animation

/// improvement (Fluent's connected animation, done the system's way): a card opens its page by zooming into it,
/// and Back, the edge swipe or a pull down at the page's top shrinks the page into the card again, on iOS 18 and later.
/// A grid's card leaves its poster and title in the page's corner while the page loads (DetailsLoadingView), so the card
/// seems to become the page. iOS 17 and the Mac (which has no zoom) push the page as before, and so does Reduce Motion.
/// The card answers the finger and the pointer (CardButtonStyle).
struct CardLink<Destination: View, Label: View>: View {
    var id: String
    @ViewBuilder var destination: Destination
    @ViewBuilder var label: Label
    @Namespace private var zoom

    var body: some View {
        NavigationLink {
            destination.modifier(ZoomDestination(id: id, namespace: zoom))
        } label: {
            label.modifier(ZoomSource(id: id, namespace: zoom))
        }
        .buttonStyle(CardButtonStyle())
    }
}

private struct ZoomSource: ViewModifier {
    var id: String
    var namespace: Namespace.ID

    func body(content: Content) -> some View {
        #if os(iOS)
        if #available(iOS 18, *) {
            content.matchedTransitionSource(id: id, in: namespace) { source in
                source.clipShape(RoundedRectangle(cornerRadius: DesignTokens.radiusPoster, style: .continuous))
            }
        } else {
            content
        }
        #else
        content
        #endif
    }
}

private struct ZoomDestination: ViewModifier {
    var id: String
    var namespace: Namespace.ID
    /// Read once, as the page is made: switching Reduce Motion while the page shows would change its structure, and the
    /// page would load again and drop its sheets and player.
    @State private var zooms = !Platform.isReduceMotionEnabled

    func body(content: Content) -> some View {
        #if os(iOS)
        if #available(iOS 18, *) {
            if zooms {
                content.navigationTransition(.zoom(sourceID: id, in: namespace))
            } else {
                content
            }
        } else {
            content
        }
        #else
        content
        #endif
    }
}

// MARK: Cascade

extension View {
    /// improvement (Fluent): as a listing arrives in its grid, the cards of the first screen rise 10 pt into place one
    /// after another, 30 ms apart (`DesignTokens.Motion.cascadeDelay`). It is the cards' insertion that moves, so a card
    /// the grid only draws when it scrolls into view, one that comes with a later page and a grid shown again just
    /// appear. A card goes with a plain fade, and Reduce Motion leaves the fade alone.
    func cascade(_ index: Int) -> some View {
        modifier(Cascade(index: index))
    }
}

/// An insertion, not a state of the card: a lazy grid drops the state of the cells it scrolls away, and cards with
/// their own "shown" flag rose again each time they came back into view.
private struct Cascade: ViewModifier {
    var index: Int
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content.transition(.asymmetric(insertion: insertion, removal: .opacity))
    }

    private var insertion: AnyTransition {
        guard !reduceMotion, let delay = DesignTokens.Motion.cascadeDelay(index) else { return .opacity }
        return AnyTransition.opacity.combined(with: .offset(y: DesignTokens.Motion.rise))
            .animation(DesignTokens.Motion.decelerate.delay(delay))
    }
}

// MARK: Reveal

/// improvement (Fluent's reveal highlight): under the pointer (a Mac, an iPad with a trackpad) a row lights up where the
/// pointer is: a soft glow on its ground and a brighter edge near it, both following it, fading in and out with it. The
/// iPad's system highlight and the Mac's plain ground (2026-11-17) gave way to it.
struct RevealHighlight: ViewModifier {
    var cornerRadius = DesignTokens.radiusButton
    @State private var location = CGPoint.zero
    @State private var isHovering = false

    func body(content: Content) -> some View {
        content
            .background {
                // Built only under the pointer: a phone's rows never carry the gradients.
                if isHovering {
                    GeometryReader { proxy in
                        let center = Self.center(location, in: proxy.size)
                        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                        ZStack {
                            shape.fill(RadialGradient(colors: [Color.primary.opacity(DesignTokens.Surface.revealGlow), .clear],
                                                      center: center, startRadius: 0,
                                                      endRadius: max(proxy.size.width, proxy.size.height) / 2 + 40))
                            shape.strokeBorder(RadialGradient(colors: [Color.primary.opacity(DesignTokens.Surface.revealEdge), .clear],
                                                              center: center, startRadius: 0, endRadius: 80),
                                               lineWidth: 1)
                        }
                    }
                    .transition(.opacity)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
                }
            }
            .onContinuousHover { phase in
                switch phase {
                case .active(let point):
                    location = point
                    if !isHovering { withAnimation(DesignTokens.Motion.hover) { isHovering = true } }
                case .ended:
                    withAnimation(DesignTokens.Motion.hover) { isHovering = false }
                }
            }
    }

    /// The pointer as a point of the row's own box; the middle while the row has no size yet.
    static func center(_ point: CGPoint, in size: CGSize) -> UnitPoint {
        guard size.width > 0, size.height > 0 else { return .center }
        return UnitPoint(x: point.x / size.width, y: point.y / size.height)
    }
}
