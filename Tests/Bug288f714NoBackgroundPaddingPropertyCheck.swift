import CoreGraphics
import Foundation

/// SplitMix64 with a fixed seed so every run checks the same cases.
struct SeededGenerator: RandomNumberGenerator {
    var state: UInt64
    init(seed: UInt64) { state = seed }
    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}

/// Property for 288f714 (camera effects forced a hidden minimum padding): with no
/// background and a camera effect, the layout's padding is exactly the requested
/// fraction of the shortest edge, and the card keeps the content's size.
@main
enum Bug288f714NoBackgroundPaddingPropertyCheck {
    static func main() {
        var pinned = AnnotationBackgroundSettings()
        pinned.style = .none
        pinned.padding = 0
        pinned.camera.rollDegrees = 10
        let pinnedLayout = AnnotationBackgroundLayout.make(contentSize: CGSize(width: 800, height: 600), settings: pinned)
        precondition(pinnedLayout.padding == 0, "288f714: zero padding must stay zero, got \(pinnedLayout.padding)")
        var generator = SeededGenerator(seed: 0x288F_7140)
        for _ in 0..<1000 {
            var settings = AnnotationBackgroundSettings()
            settings.style = .none
            settings.padding = CGFloat.random(in: 0...0.5, using: &generator)
            switch Int.random(in: 0...3, using: &generator) {
            case 0: settings.camera.rollDegrees = CGFloat.random(in: 1...45, using: &generator)
            case 1: settings.camera.tiltXDegrees = CGFloat.random(in: 1...30, using: &generator)
            case 2: settings.camera.rotationYDegrees = CGFloat.random(in: 1...30, using: &generator)
            default: settings.camera.zoom = CGFloat.random(in: 1.1...2, using: &generator)
            }
            let size = CGSize(width: CGFloat(Int.random(in: 1...4000, using: &generator)),
                              height: CGFloat(Int.random(in: 1...4000, using: &generator)))
            let layout = AnnotationBackgroundLayout.make(contentSize: size, settings: settings)
            let expected = min(size.width, size.height) * settings.padding
            precondition(abs(layout.padding - expected) < 1e-6,
                         "padding \(layout.padding) must equal the requested \(expected) for \(size) at \(settings.padding)")
            precondition(layout.canvasSize.width >= size.width && layout.canvasSize.height >= size.height)
        }
        print("no-background camera padding: 1000 random layouts")
    }
}
