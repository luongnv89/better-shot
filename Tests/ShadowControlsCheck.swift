import CoreGraphics
import Foundation

/// SplitMix64 with a fixed seed so every run checks the same cases.
struct SeededGenerator: RandomNumberGenerator {
    var state: UInt64
    init(seed: UInt64) { state = seed }
    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var mixed = state
        mixed = (mixed ^ (mixed >> 30)) &* 0xBF58_476D_1CE4_E5B9
        mixed = (mixed ^ (mixed >> 27)) &* 0x94D0_49BB_1331_11EB
        return mixed ^ (mixed >> 31)
    }
}

/// Manual shadow controls (#4): identity adjustments reproduce every style's
/// shadow exactly as before, so saved projects keep their look; blur, X/Y
/// offset, and opacity each change only their own part of the shadow, offsets
/// follow the card size, out-of-range values clamp, and Soft, Long, Glow, and
/// Crisp stay four distinct styles with and without adjustments.
@main
enum ShadowControlsCheck {
    static func main() {
        var generator = SeededGenerator(seed: 0x5AD0_0C71)
        let identityCases = checkIdentityMatchesLegacy(&generator)
        let controlCases = checkEachControlChangesOnlyItsOwnPart(&generator)
        checkOffsetsFollowTheCardSize(&generator)
        checkClamping()
        checkStylesStayDistinct()
        checkDefaults()
        print("shadow controls: \(identityCases) identity layers match the legacy formula, "
              + "\(controlCases) single-control layers")
    }

    static func randomStrength(_ generator: inout SeededGenerator) -> CGFloat {
        CGFloat.random(in: 0.001...1, using: &generator)
    }

    static func randomEdge(_ generator: inout SeededGenerator) -> CGFloat {
        CGFloat.random(in: 1...5000, using: &generator)
    }

    static func checkIdentityMatchesLegacy(_ generator: inout SeededGenerator) -> Int {
        var cases = 0
        for _ in 0..<5000 {
            // Includes out-of-range strengths and empty cards, which have no shadow.
            let strength = CGFloat.random(in: -0.2...1.2, using: &generator)
            let edge = Bool.random(using: &generator)
                ? randomEdge(&generator) : CGFloat.random(in: -5...5, using: &generator)
            for style in AnnotationShadowStyle.allCases {
                let reference = Reference.layer(style, strength: strength, referenceEdge: edge)
                for layer in [
                    style.layer(strength: strength, referenceEdge: edge),
                    style.layer(strength: strength, referenceEdge: edge, adjustments: AnnotationShadowAdjustments())
                ] {
                    guard let reference else {
                        precondition(layer == nil, "\(style) cast a shadow the legacy formula did not")
                        continue
                    }
                    guard let layer else { preconditionFailure("\(style) lost its legacy shadow") }
                    precondition(layer.xOffset == 0 && layer.yOffset == reference.yOffset
                                 && layer.radius == reference.radius && layer.alpha == reference.alpha,
                                 "identity changed \(style) at \(strength), \(edge): \(layer) vs \(reference)")
                }
                cases += 1
            }
        }
        return cases
    }

    static func checkEachControlChangesOnlyItsOwnPart(_ generator: inout SeededGenerator) -> Int {
        var cases = 0
        for _ in 0..<2000 {
            let strength = randomStrength(&generator)
            let edge = randomEdge(&generator)
            let blur = CGFloat.random(in: AnnotationShadowAdjustments.blurRange, using: &generator)
            let offsetX = CGFloat.random(in: AnnotationShadowAdjustments.offsetRange, using: &generator)
            let offsetY = CGFloat.random(in: AnnotationShadowAdjustments.offsetRange, using: &generator)
            let opacity = CGFloat.random(in: AnnotationShadowAdjustments.opacityRange, using: &generator)
            for style in AnnotationShadowStyle.allCases {
                let legacy = Reference.layer(style, strength: strength, referenceEdge: edge)!
                func layer(_ adjustments: AnnotationShadowAdjustments) -> AnnotationShadowLayer {
                    style.layer(strength: strength, referenceEdge: edge, adjustments: adjustments)!
                }

                // Blur scales the spread only; the style keeps its drop.
                let blurred = layer(AnnotationShadowAdjustments(blur: blur))
                precondition(blurred.radius == legacy.radius * blur && blurred.yOffset == legacy.yOffset
                             && blurred.xOffset == 0 && blurred.alpha == legacy.alpha,
                             "blur \(blur) changed more than the \(style) spread")

                // X moves right by a share of the card's shorter edge.
                let movedX = layer(AnnotationShadowAdjustments(offsetX: offsetX))
                precondition(movedX.xOffset == offsetX * edge && movedX.yOffset == legacy.yOffset
                             && movedX.radius == legacy.radius && movedX.alpha == legacy.alpha,
                             "X \(offsetX) changed more than the \(style) horizontal offset")

                // Y adds to the style's own drop (+ is down).
                let movedY = layer(AnnotationShadowAdjustments(offsetY: offsetY))
                precondition(abs(movedY.yOffset - (legacy.yOffset + offsetY * edge)) <= edge * 1e-12
                             && movedY.xOffset == 0 && movedY.radius == legacy.radius && movedY.alpha == legacy.alpha,
                             "Y \(offsetY) changed more than the \(style) drop")

                // Opacity scales the darkness and never leaves 0...1.
                let faded = layer(AnnotationShadowAdjustments(opacity: opacity))
                precondition(faded.alpha == min(1, legacy.alpha * opacity) && faded.alpha >= 0 && faded.alpha <= 1
                             && faded.radius == legacy.radius && faded.yOffset == legacy.yOffset
                             && faded.xOffset == 0,
                             "opacity \(opacity) changed more than the \(style) alpha")
                cases += 4
            }
        }
        return cases
    }

    static func checkOffsetsFollowTheCardSize(_ generator: inout SeededGenerator) {
        for _ in 0..<500 {
            let strength = randomStrength(&generator)
            let edge = randomEdge(&generator)
            let adjustments = AnnotationShadowAdjustments(offsetX: 0.1, offsetY: -0.2)
            for style in AnnotationShadowStyle.allCases {
                let small = style.layer(strength: strength, referenceEdge: edge, adjustments: adjustments)!
                let large = style.layer(strength: strength, referenceEdge: edge * 2, adjustments: adjustments)!
                precondition(abs(large.xOffset - small.xOffset * 2) <= edge * 1e-12
                             && abs(large.yOffset - small.yOffset * 2) <= edge * 1e-12
                             && abs(large.radius - small.radius * 2) <= edge * 1e-12,
                             "\(style) offsets must scale with the card")
            }
        }
    }

    static func checkClamping() {
        let style = AnnotationShadowStyle.soft
        func layer(_ adjustments: AnnotationShadowAdjustments) -> AnnotationShadowLayer {
            style.layer(strength: 0.6, referenceEdge: 800, adjustments: adjustments)!
        }
        func same(_ lhs: AnnotationShadowLayer, _ rhs: AnnotationShadowLayer) -> Bool {
            lhs.xOffset == rhs.xOffset && lhs.yOffset == rhs.yOffset
                && lhs.radius == rhs.radius && lhs.alpha == rhs.alpha
        }
        let legacy = layer(AnnotationShadowAdjustments())
        precondition(same(layer(AnnotationShadowAdjustments(blur: 9)), layer(AnnotationShadowAdjustments(blur: 3))),
                     "blur above 300% clamps")
        precondition(layer(AnnotationShadowAdjustments(blur: -2)).radius == 0, "blur below 0% clamps to a hard shadow")
        precondition(layer(AnnotationShadowAdjustments(offsetX: 4)).xOffset == 200
                     && layer(AnnotationShadowAdjustments(offsetX: -4)).xOffset == -200,
                     "X clamps to ±25% of the shorter edge")
        precondition(layer(AnnotationShadowAdjustments(offsetY: 4)).yOffset == legacy.yOffset + 200
                     && layer(AnnotationShadowAdjustments(offsetY: -4)).yOffset == legacy.yOffset - 200,
                     "Y clamps to ±25% of the shorter edge")
        precondition(layer(AnnotationShadowAdjustments(opacity: 5)).alpha == legacy.alpha * 2,
                     "opacity above 200% clamps")
        precondition(layer(AnnotationShadowAdjustments(opacity: -1)).alpha == 0, "opacity below 0% clamps")
        for broken in [CGFloat.nan, .infinity, -.infinity] {
            let damaged = AnnotationShadowAdjustments(blur: broken, offsetX: broken, offsetY: broken, opacity: broken)
            precondition(damaged.clamped.isIdentity && same(layer(damaged), legacy),
                         "a non-finite adjustment falls back to the style's shadow")
        }
        precondition(AnnotationShadowAdjustments.blurRange == 0...3
                     && AnnotationShadowAdjustments.offsetRange == -0.25...0.25
                     && AnnotationShadowAdjustments.opacityRange == 0...2)
    }

    static func checkStylesStayDistinct() {
        precondition(AnnotationShadowStyle.allCases.map(\.title) == ["Soft", "Long", "Glow", "Crisp"],
                     "the four shadow styles stay available in order")
        let adjusted = AnnotationShadowAdjustments(blur: 1.7, offsetX: 0.05, offsetY: -0.04, opacity: 0.6)
        for adjustments in [AnnotationShadowAdjustments(), adjusted] {
            let layers = AnnotationShadowStyle.allCases.map {
                $0.layer(strength: 0.3, referenceEdge: 600, adjustments: adjustments)!
            }
            let keys = Set(layers.map { "\($0.yOffset)|\($0.radius)|\($0.alpha)" })
            precondition(keys.count == 4, "each style must keep its own shadow, got \(layers)")
        }
    }

    static func checkDefaults() {
        precondition(AnnotationBackgroundSettings().shadowAdjustments.isIdentity,
                     "new edits start at the style's shadow")
        precondition(BeautifierConfig().annotationBackgroundSettings.shadowAdjustments.isIdentity,
                     "Default Look leaves the adjustments at identity")
        for changed in [
            AnnotationShadowAdjustments(blur: 0.5), AnnotationShadowAdjustments(offsetX: 0.01),
            AnnotationShadowAdjustments(offsetY: -0.01), AnnotationShadowAdjustments(opacity: 1.5)
        ] {
            precondition(!changed.isIdentity, "\(changed) must not read as identity")
        }
    }
}

/// The shadow formula before manual controls existed, copied verbatim from
/// `AnnotationShadowStyle.layer(strength:referenceEdge:)` as the oracle for
/// projects saved without adjustments.
enum Reference {
    struct Layer {
        var yOffset: CGFloat
        var radius: CGFloat
        var alpha: CGFloat
    }

    static func layer(_ style: AnnotationShadowStyle, strength: CGFloat, referenceEdge: CGFloat) -> Layer? {
        let strength = min(max(strength, 0), 1)
        guard strength > 0, referenceEdge > 0 else { return nil }

        let radius = referenceEdge * 0.17 * strength * style.radiusScale
        let alpha = min(0.5, min(0.35, 0.08 + strength * 1.35) * style.opacityScale)
        return Layer(
            yOffset: radius * style.yOffsetScale,
            radius: radius,
            alpha: alpha
        )
    }
}
