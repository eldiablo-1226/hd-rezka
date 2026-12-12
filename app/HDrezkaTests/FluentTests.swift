import XCTest
import SwiftUI
import CoreGraphics
@testable import HDrezka

/// The Fluent layer (the owner's choice of 2026-12-12): its motion tokens, a card's press and hover, the haptics, the
/// reveal under the pointer, the acrylic's grain and the colour a title's page glows with.
@MainActor
final class FluentTests: XCTestCase {
    // MARK: Motion

    func testTheCascadeStepsThirtyMillisecondsAndStopsAfterTheFirstScreen() throws {
        XCTAssertEqual(DesignTokens.Motion.cascadeDelay(0), 0)
        XCTAssertEqual(try XCTUnwrap(DesignTokens.Motion.cascadeDelay(1)), 0.03, accuracy: 1e-9)
        XCTAssertEqual(try XCTUnwrap(DesignTokens.Motion.cascadeDelay(11)), 0.33, accuracy: 1e-9)
        XCTAssertNil(DesignTokens.Motion.cascadeDelay(12), "a card past the first screen appears at once")
        XCTAssertNil(DesignTokens.Motion.cascadeDelay(40), "so does one that comes with a later page")
    }

    func testTheHeaderGlowTravelsAtHalfTheScrollAndStaysPutWhenPulledDown() {
        XCTAssertEqual(DesignTokens.Motion.parallaxOffset(scrolled: 200), 100)
        XCTAssertEqual(DesignTokens.Motion.parallaxOffset(scrolled: 0), 0)
        XCTAssertEqual(DesignTokens.Motion.parallaxOffset(scrolled: -60), 0, "pulled down, it stays with the header")
    }

    func testReduceMotionTakesTheAnimationAway() {
        XCTAssertNil(DesignTokens.Motion.animation(DesignTokens.Motion.snappy, reduceMotion: true))
        XCTAssertNotNil(DesignTokens.Motion.animation(DesignTokens.Motion.snappy, reduceMotion: false))
    }

    // MARK: Cards

    func testACardSinksUnderTheFingerAndRisesUnderThePointer() {
        XCTAssertEqual(CardButtonStyle.scale(isPressed: true, isHovered: true, reduceMotion: false), 0.98)
        XCTAssertEqual(CardButtonStyle.scale(isPressed: false, isHovered: true, reduceMotion: false), 1.015)
        XCTAssertEqual(CardButtonStyle.scale(isPressed: false, isHovered: false, reduceMotion: false), 1)
        XCTAssertEqual(CardButtonStyle.lift(isPressed: false, isHovered: true, reduceMotion: false), -2)
        XCTAssertEqual(CardButtonStyle.lift(isPressed: true, isHovered: true, reduceMotion: false), 0,
                       "pressed, it sits down again")
        XCTAssertEqual(CardButtonStyle.lift(isPressed: false, isHovered: false, reduceMotion: false), 0)
    }

    func testUnderReduceMotionACardNeitherMovesNorGrows() {
        XCTAssertEqual(CardButtonStyle.scale(isPressed: true, isHovered: true, reduceMotion: true), 1)
        XCTAssertEqual(CardButtonStyle.scale(isPressed: false, isHovered: true, reduceMotion: true), 1)
        XCTAssertEqual(CardButtonStyle.lift(isPressed: false, isHovered: true, reduceMotion: true), 0)
    }

    func testOnlyAHoveredCardThatIsNotPressedIsRaised() {
        XCTAssertTrue(CardHighlight(isHovered: true, isPressed: false).isRaised)
        XCTAssertFalse(CardHighlight(isHovered: true, isPressed: true).isRaised)
        XCTAssertFalse(CardHighlight(isHovered: false, isPressed: false).isRaised)
    }

    // MARK: Haptics

    func testACardTapsTheFingerOnlyAsItGoesDown() {
        XCTAssertEqual(DesignTokens.Haptics.press, .impact(weight: .light))
        XCTAssertTrue(DesignTokens.Haptics.isPressDown(from: false, to: true))
        XCTAssertFalse(DesignTokens.Haptics.isPressDown(from: true, to: false), "lifting the finger is quiet")
    }

    func testAChoiceTicksOnlyWhenTheUserChangesIt() {
        XCTAssertEqual(DesignTokens.Haptics.choice, .selection)
        XCTAssertTrue(DesignTokens.Haptics.isNewChoice(from: DetailsMode.about, to: .watch))
        XCTAssertFalse(DesignTokens.Haptics.isNewChoice(from: nil, to: DetailsMode.watch),
                       "the page picks its first half itself as it opens")
        XCTAssertFalse(DesignTokens.Haptics.isNewChoice(from: DetailsMode.watch, to: .watch))
    }

    func testTheSiteAnswerFeelsAsItWent() {
        XCTAssertEqual(DesignTokens.Haptics.saved, .success)
        XCTAssertEqual(DesignTokens.Haptics.refused, .error)
    }

    // MARK: Reveal

    func testTheRevealCentresOnThePointer() {
        XCTAssertEqual(RevealHighlight.center(CGPoint(x: 50, y: 10), in: CGSize(width: 200, height: 40)),
                       UnitPoint(x: 0.25, y: 0.25))
        XCTAssertEqual(RevealHighlight.center(CGPoint(x: 5, y: 5), in: .zero), .center, "a row not laid out yet")
    }

    // MARK: Acrylic

    func testTheAcrylicGrainIsATileOfVaryingGreys() throws {
        let tile = try XCTUnwrap(NoiseTexture.tile)
        XCTAssertEqual(tile.width, 128)
        XCTAssertEqual(tile.height, 128)
        let bytes = try XCTUnwrap(tile.dataProvider?.data as Data?)
        XCTAssertGreaterThan(Set(bytes).count, 200, "a flat tile would be no grain at all")
    }

    // MARK: Poster tint

    func testAPosterGlowsWithItsMainColour() throws {
        let tint = try XCTUnwrap(PosterTint.tint(of: poster([(red, 1)])))
        XCTAssertTrue(tint.hue < 0.04 || tint.hue > 0.96, "red, got hue \(tint.hue)")
    }

    func testTheColourThatCoversMostOfThePosterWins() throws {
        let tint = try XCTUnwrap(PosterTint.tint(of: poster([(blue, 0.7), (yellow, 0.3)])))
        XCTAssertEqual(tint.hue, 2.0 / 3, accuracy: 0.05, "blue")
    }

    func testAGreyOrBlackPosterHasNoGlow() throws {
        XCTAssertNil(PosterTint.tint(of: try poster([(grey, 1)])))
        XCTAssertNil(PosterTint.tint(of: try poster([(black, 1)])))
        XCTAssertNil(PosterTint.tint(of: try poster([(grey, 0.98), (red, 0.02)])), "a speck of colour isn't the poster's")
    }

    func testADarkPosterStillGlowsBrightEnoughToSeeButNeverLoud() throws {
        let tint = try XCTUnwrap(PosterTint.tint(of: poster([(darkRed, 1)])))
        XCTAssertGreaterThanOrEqual(tint.brightness, 0.6)
        XCTAssertLessThanOrEqual(tint.saturation, 0.75)
    }

    // MARK: Helpers

    private let red = CGColor(srgbRed: 1, green: 0, blue: 0, alpha: 1)
    private let darkRed = CGColor(srgbRed: 0.3, green: 0.02, blue: 0.02, alpha: 1)
    private let blue = CGColor(srgbRed: 0.1, green: 0.2, blue: 0.9, alpha: 1)
    private let yellow = CGColor(srgbRed: 0.95, green: 0.85, blue: 0.1, alpha: 1)
    private let grey = CGColor(srgbRed: 0.5, green: 0.5, blue: 0.5, alpha: 1)
    private let black = CGColor(srgbRed: 0, green: 0, blue: 0, alpha: 1)

    /// A 2:3 poster of horizontal bands, each covering its share of the height.
    private func poster(_ bands: [(CGColor, Double)]) throws -> CGImage {
        let width = 200, height = 300
        let context = try XCTUnwrap(CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                              space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        var top = 0.0
        for (color, share) in bands {
            context.setFillColor(color)
            context.fill(CGRect(x: 0, y: top, width: Double(width), height: share * Double(height)))
            top += share * Double(height)
        }
        return try XCTUnwrap(context.makeImage())
    }
}
