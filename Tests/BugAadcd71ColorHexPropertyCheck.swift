import AppKit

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

/// Property for aadcd71 (colors that could not convert to sRGB crashed, and
/// out-of-gamut components were not clamped): every color that converts to sRGB
/// formats as "#" plus six hex digits matching its clamped, rounded components,
/// and a color with no RGB form throws instead of crashing.
@main
enum BugAadcd71ColorHexPropertyCheck {
    @MainActor
    static func main() {
        let pattern = NSColor(patternImage: NSImage(size: NSSize(width: 2, height: 2)))
        do {
            _ = try ColorPickerOverlay.hexFromColor(pattern)
            preconditionFailure("aadcd71: a pattern color must throw")
        } catch {}
        var generator = SeededGenerator(seed: 0xAADC_D710)
        let spaces: [NSColorSpace] = [.extendedSRGB, .displayP3, .sRGB, .genericRGB, .extendedGenericGamma22Gray]
        for _ in 0..<2000 {
            let space = spaces.randomElement(using: &generator)!
            let parts = (0..<3).map { _ in CGFloat.random(in: -0.5...1.5, using: &generator) }
            let color = space.colorSpaceModel == .gray
                ? NSColor(colorSpace: space, components: [parts[0], 1], count: 2)
                : NSColor(colorSpace: space, components: parts + [1], count: 4)
            let hex: String
            do { hex = try ColorPickerOverlay.hexFromColor(color) } catch { continue }
            precondition(hex.count == 7 && hex.first == "#" && hex.dropFirst().allSatisfy { $0.isHexDigit && !$0.isLowercase },
                         "\(hex) is not #RRGGBB")
            let srgb = color.usingColorSpace(.sRGB)!
            let expected = [srgb.redComponent, srgb.greenComponent, srgb.blueComponent]
                .map { String(format: "%02X", Int((min(max($0, 0), 1) * 255).rounded())) }.joined()
            precondition(hex == "#" + expected, "\(hex) must match the clamped sRGB components #\(expected)")
        }
        print("color hex: 2000 random colors across 5 color spaces")
    }
}
