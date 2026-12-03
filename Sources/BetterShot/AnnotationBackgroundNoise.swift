//
//  AnnotationBackgroundNoise.swift
//  BetterShot
//

import CoreGraphics
import Foundation

/// Film grain over the image editor's background fill (#5). The grain is one
/// fixed field of square cells sized from the canvas's shorter edge, so the
/// full-size export, the settled preview and the live canvas draw the same
/// pattern at their own scale. Each cell's value comes from a hash of its
/// column and row, never from a running generator, so a canvas one cell wider
/// keeps every other cell where it was.
nonisolated enum AnnotationBackgroundNoise {
    /// Cells across the canvas's shorter edge.
    static let cellsPerShortEdge = 720
    /// Very long canvases (tall scroll captures) get larger cells instead of a
    /// tile that grows without bound.
    static let maxCellsPerLongEdge = 4096
    /// The strongest cell at 100%: white or black at this alpha. Like the Tauri
    /// app's ±50% channel noise, mid-tones move by up to about a quarter.
    static let maxCellAlpha: CGFloat = 0.5

    struct Grid: Hashable {
        let columns: Int
        let rows: Int
    }

    nonisolated(unsafe) private static let tileCache: NSCache<NSString, TileBox> = {
        let cache = NSCache<NSString, TileBox>()
        cache.countLimit = 4
        return cache
    }()

    static func isVisible(_ amount: CGFloat) -> Bool {
        amount.isFinite && amount > 0.0001
    }

    /// The cell grid for a canvas of this size. Only the proportions matter:
    /// every scale of one canvas gets the same grid.
    static func grid(for canvasSize: CGSize) -> Grid? {
        let width = canvasSize.width
        let height = canvasSize.height
        guard width.isFinite, height.isFinite, width > 0, height > 0 else { return nil }
        let cellSize = max(
            min(width, height) / CGFloat(cellsPerShortEdge),
            max(width, height) / CGFloat(maxCellsPerLongEdge)
        )
        return Grid(
            columns: max(1, Int((width / cellSize).rounded())),
            rows: max(1, Int((height / cellSize).rounded()))
        )
    }

    /// The grain at one cell, from -1 (darkest) to 1 (lightest), uniform like
    /// the Tauri app's noise.
    static func cellValue(column: Int, row: Int) -> CGFloat {
        var mixed = UInt64(truncatingIfNeeded: column) &* 0x9E37_79B9_7F4A_7C15
            ^ UInt64(truncatingIfNeeded: row) &* 0xC2B2_AE3D_27D4_EB4F
            ^ 0x6E01_5E5E_ED00_0005
        mixed = (mixed ^ (mixed >> 30)) &* 0xBF58_476D_1CE4_E5B9
        mixed = (mixed ^ (mixed >> 27)) &* 0x94D0_49BB_1331_11EB
        mixed ^= mixed >> 31
        return CGFloat(mixed >> 11) / CGFloat(UInt64(1) << 53) * 2 - 1
    }

    /// The full-strength grain for a canvas of this size, one pixel per cell:
    /// premultiplied white specks above zero, black below. Callers scale it to
    /// the canvas and set the amount as its opacity.
    static func tile(for canvasSize: CGSize) -> CGImage? {
        guard let grid = grid(for: canvasSize) else { return nil }
        let key = "\(grid.columns)x\(grid.rows)" as NSString
        if let cached = tileCache.object(forKey: key) {
            return cached.image
        }
        guard let image = makeTile(grid) else { return nil }
        tileCache.setObject(TileBox(image), forKey: key, cost: grid.columns * grid.rows * 4)
        return image
    }

    /// Draws the grain over `rect` at `amount` (0...1). `canvasSize` is the
    /// canvas the grid belongs to, in any unit; `rect` is where that canvas
    /// sits in the context.
    static func draw(amount: CGFloat, canvasSize: CGSize, in rect: CGRect, context: CGContext) {
        guard isVisible(amount), let tile = tile(for: canvasSize) else { return }
        context.saveGState()
        context.setAlpha(min(amount, 1))
        context.interpolationQuality = .high
        context.draw(tile, in: rect)
        context.restoreGState()
    }

    private static func makeTile(_ grid: Grid) -> CGImage? {
        let bytesPerRow = grid.columns * 4
        var pixels = [UInt8](repeating: 0, count: bytesPerRow * grid.rows)
        for row in 0..<grid.rows {
            for column in 0..<grid.columns {
                let value = cellValue(column: column, row: row)
                let alpha = UInt8((abs(value) * maxCellAlpha * 255).rounded())
                let level = value > 0 ? alpha : 0
                let offset = row * bytesPerRow + column * 4
                pixels[offset] = level
                pixels[offset + 1] = level
                pixels[offset + 2] = level
                pixels[offset + 3] = alpha
            }
        }
        guard let provider = CGDataProvider(data: Data(pixels) as CFData),
              let colorSpace = CGColorSpace(name: CGColorSpace.sRGB) else { return nil }
        return CGImage(
            width: grid.columns,
            height: grid.rows,
            bitsPerComponent: 8,
            bitsPerPixel: 32,
            bytesPerRow: bytesPerRow,
            space: colorSpace,
            bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
            provider: provider,
            decode: nil,
            shouldInterpolate: true,
            intent: .defaultIntent
        )
    }

    private final class TileBox {
        let image: CGImage
        init(_ image: CGImage) { self.image = image }
    }
}
