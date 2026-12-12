import SwiftUI
import Nuke

/// improvement (Fluent's adaptive tint): the colour a title's page glows with, the one that covers most of its poster.
enum PosterTint {
    struct Tint: Equatable, Sendable {
        var hue: Double
        var saturation: Double
        var brightness: Double
    }

    /// The poster drawn at 24 × 36 in sRGB. Each pixel votes for one of twelve hue buckets (red in the middle of the
    /// first) with its saturation × brightness; near-grey and near-black pixels don't vote. The winning bucket's mean
    /// colour, made bright enough to glow on either ground and never loud. nil when the winner covers too little of the
    /// poster: a black-and-white poster keeps the plain ground.
    static func tint(of image: CGImage) -> Tint? {
        let width = 24, height = 36
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                                      space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        context.interpolationQuality = .medium
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        guard let data = context.data else { return nil }
        let pixels = data.bindMemory(to: UInt8.self, capacity: width * height * 4)
        var weights = [Double](repeating: 0, count: 12)
        var sums = [(red: Double, green: Double, blue: Double)](repeating: (0, 0, 0), count: 12)
        for offset in stride(from: 0, to: width * height * 4, by: 4) {
            let red = Double(pixels[offset]) / 255
            let green = Double(pixels[offset + 1]) / 255
            let blue = Double(pixels[offset + 2]) / 255
            let colour = hsb(red: red, green: green, blue: blue)
            guard colour.saturation > 0.25, colour.brightness > 0.15 else { continue }
            let bucket = Int((colour.hue + 1.0 / 24).truncatingRemainder(dividingBy: 1) * 12) % 12
            let weight = colour.saturation * colour.brightness
            weights[bucket] += weight
            sums[bucket].red += red * weight
            sums[bucket].green += green * weight
            sums[bucket].blue += blue * weight
        }
        guard let best = weights.indices.max(by: { weights[$0] < weights[$1] }),
              weights[best] > Double(width * height) * 0.04 else { return nil }
        let total = weights[best]
        let mean = hsb(red: sums[best].red / total, green: sums[best].green / total, blue: sums[best].blue / total)
        return Tint(hue: mean.hue, saturation: min(mean.saturation, 0.75), brightness: max(mean.brightness, 0.6))
    }

    static func hsb(red: Double, green: Double, blue: Double) -> (hue: Double, saturation: Double, brightness: Double) {
        let maximum = max(red, green, blue)
        let delta = maximum - min(red, green, blue)
        var hue = 0.0
        if delta > 0 {
            switch maximum {
            case red: hue = (green - blue) / delta
            case green: hue = (blue - red) / delta + 2
            default: hue = (red - green) / delta + 4
            }
            hue /= 6
            if hue < 0 { hue += 1 }
        }
        return (hue, maximum > 0 ? delta / maximum : 0, maximum)
    }
}

/// The tint of each poster this session, so a page opened again doesn't read its poster again.
@MainActor
final class PosterTintCache {
    static let shared = PosterTintCache()
    /// A nil inside: the poster has no colour to glow with.
    private var tints: [String: PosterTint.Tint?] = [:]

    /// The poster's tint if it was read before (a nil inside: it has none), without waiting.
    func known(_ poster: String) -> PosterTint.Tint?? {
        tints[poster]
    }

    /// From the image cache the card filled; a poster that can't load gives no glow, and is asked again next time.
    func tint(for poster: String) async -> PosterTint.Tint? {
        if let known = tints[poster] { return known }
        guard !poster.isEmpty, let url = URL(string: poster),
              let image = try? await ImagePipeline.shared.image(for: url),
              let cgImage = image.platformCGImage else { return nil }
        let tint = await Task.detached(priority: .utility) { PosterTint.tint(of: cgImage) }.value
        tints[poster] = .some(tint)
        return tint
    }
}

/// improvement (Fluent's adaptive tint): a title's page glows with its poster's colour around the poster (`anchor`, in
/// the page's points), fading out within `radius` in every direction, so it reaches up under the bar and pulling the page
/// down shows no edge. Given the page's `scrollSpace` it travels at half the scroll's speed, and the page's content slides
/// over it. A grey poster, one that can't load and the moment before the colour is read leave the plain ground; the glow
/// fades in when it has one. Reduce Motion keeps it still.
struct PosterGlow: View {
    var poster: String
    var anchor: CGPoint
    /// The scroll view's named coordinate space, where the page's top sits at 0 before it scrolls (DetailsViewComponent's
    /// title-in-bar measure counts on the same). nil: the glow doesn't move (the loading page has no scroll view).
    var scrollSpace: String? = nil
    @State private var tint: PosterTint.Tint?
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private static let radius: CGFloat = 560
    /// How far the glow runs past the page's sides, into the safe areas of a phone held sideways.
    private static let spill: CGFloat = 200

    init(poster: String, anchor: CGPoint, scrollSpace: String? = nil) {
        self.poster = poster
        self.anchor = anchor
        self.scrollSpace = scrollSpace
        // A poster read before (the card's, the loading page's) glows from the first frame instead of fading in again.
        _tint = State(initialValue: PosterTintCache.shared.known(poster) ?? nil)
    }

    var body: some View {
        let color = tint.map { Color(hue: $0.hue, saturation: $0.saturation, brightness: $0.brightness) } ?? .clear
        let strength = DesignTokens.Surface.glow(scheme)
        // The scroll view's own space, not `.scrollView`: there the page's top sat 58 pt down before any scroll.
        let space = reduceMotion ? nil : scrollSpace
        GeometryReader { proxy in
            RadialGradient(colors: [color.opacity(strength), color.opacity(strength * 0.35), .clear],
                           center: UnitPoint(x: (anchor.x + Self.spill) / max(proxy.size.width, 1), y: 0.5),
                           startRadius: 0, endRadius: Self.radius)
        }
        // The gradient's middle on the poster: clear at the top and bottom of the frame, and past the page's sides, so
        // a sideways phone's safe area shows no edge.
        .frame(height: Self.radius * 2)
        .padding(.horizontal, -Self.spill)
        .padding(.top, anchor.y - Self.radius)
        .opacity(tint == nil ? 0 : 1)
        .visualEffect { content, proxy in
            guard let space else { return content.offset(y: 0) }
            let scrolled = -proxy.frame(in: .named(space)).minY
            return content.offset(y: DesignTokens.Motion.parallaxOffset(scrolled: scrolled))
        }
        .animation(DesignTokens.Motion.smooth, value: tint)
        .task(id: poster) { tint = await PosterTintCache.shared.tint(for: poster) }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}
