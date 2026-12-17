import AppKit
import AVFoundation
import SwiftUI

@testable import BetterShot

/// Rendering and fixtures for `MediaGalleryPreviewIntegration`.

enum FixtureColor {
    case magenta, cyan

    var cgColor: CGColor {
        self == .magenta
            ? CGColor(srgbRed: 1, green: 0, blue: 1, alpha: 1) : CGColor(srgbRed: 0, green: 1, blue: 1, alpha: 1)
    }

    /// Loose enough for H.264 and display color conversion; no gallery control comes close.
    func matches(red: UInt8, green: UInt8, blue: UInt8) -> Bool {
        let (full, empty) = self == .magenta ? (red, green) : (green, red)
        return full > 170 && blue > 170 && empty < 130
    }
}

/// One rendered view, measured in points from its top-left corner.
struct Picture: Equatable {
    private let pixels: [UInt8]
    private let width: Int
    private let height: Int
    private let scale: CGFloat

    init(_ bitmap: NSBitmapImageRep) {
        width = bitmap.pixelsWide
        height = bitmap.pixelsHigh
        scale = CGFloat(bitmap.pixelsWide) / bitmap.size.width
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        let context = CGContext(data: &pixels, width: width, height: height, bitsPerComponent: 8,
                                bytesPerRow: width * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        context.draw(bitmap.cgImage!, in: CGRect(x: 0, y: 0, width: width, height: height))
        self.pixels = pixels
    }

    private func columns(of color: FixtureColor, row: Int, in area: CGRect) -> [Int] {
        (Int(area.minX * scale)..<min(width, Int(area.maxX * scale))).filter { column in
            let start = (row * width + column) * 4
            return color.matches(red: pixels[start], green: pixels[start + 1], blue: pixels[start + 2])
        }
    }

    private func rows(_ area: CGRect) -> Range<Int> {
        Int(area.minY * scale)..<min(height, Int(area.maxY * scale))
    }

    func bounds(of color: FixtureColor, in area: CGRect = .infinite) -> CGRect? {
        let area = area.intersection(CGRect(x: 0, y: 0, width: CGFloat(width) / scale, height: CGFloat(height) / scale))
        var found = CGRect.null
        for row in rows(area) {
            let columns = columns(of: color, row: row, in: area)
            guard let first = columns.first, let last = columns.last else { continue }
            found = found.union(CGRect(x: first, y: row, width: last - first + 1, height: 1))
        }
        return found.isNull ? nil : found.applying(CGAffineTransform(scaleX: 1 / scale, y: 1 / scale))
    }

    /// Where `color` starts and stops across the topmost thumbnails, one range each.
    func firstRow(of color: FixtureColor, in area: CGRect) -> [ClosedRange<CGFloat>] {
        guard let top = rows(area).first(where: { !columns(of: color, row: $0, in: area).isEmpty }) else { return [] }
        // A few points down, clear of antialiased edges.
        var runs: [ClosedRange<CGFloat>] = []
        for column in columns(of: color, row: min(height - 1, top + Int(8 * scale)), in: area) {
            let left = CGFloat(column) / scale, right = CGFloat(column + 1) / scale
            if let last = runs.last, left - last.upperBound < 1 {
                runs[runs.count - 1] = last.lowerBound...right
            } else {
                runs.append(left...right)
            }
        }
        return runs
    }
}

/// A view in an offscreen window. SwiftUI loads thumbnails in tasks, so checks poll what it draws.
@MainActor
final class Rendered {
    let window: NSWindow
    private var hosting: NSView { window.contentView! }

    /// Right of the sidebar, above the status bar.
    var detail: CGRect { CGRect(x: 212, y: 0, width: hosting.bounds.width - 212, height: hosting.bounds.height - 32) }

    init(_ view: some View, width: CGFloat, height: CGFloat = 680, scheme: ColorScheme = .light) {
        let frame = NSRect(x: 0, y: 0, width: width, height: height)
        window = NSWindow(contentRect: frame, styleMask: [.borderless], backing: .buffered, defer: false)
        window.appearance = NSAppearance(named: scheme == .light ? .aqua : .darkAqua)
        NSApp.appearance = window.appearance
        window.isReleasedWhenClosed = false
        let hosting = NSHostingView(rootView: Self.root(view, width: width, height: height))
        hosting.frame = frame
        window.contentView = hosting
        hosting.layoutSubtreeIfNeeded()
    }

    /// The gallery as its window controller hosts it, which is what gives it a toolbar.
    init(gallery: MediaGallery) {
        window = NSWindow(contentViewController: NSHostingController(rootView: gallery))
        window.styleMask = [.titled, .closable, .resizable, .fullSizeContentView]
        window.isReleasedWhenClosed = false
        window.setContentSize(MediaGalleryWindowSize.preferred)
        hosting.layoutSubtreeIfNeeded()
    }

    private static func root(_ view: some View, width: CGFloat, height: CGFloat) -> AnyView {
        AnyView(view.background(Color(nsColor: .textBackgroundColor)).frame(width: width, height: height))
    }

    /// Replaces the view's inputs, as a new selection does, keeping its state.
    func show(_ view: some View) {
        (hosting as? NSHostingView<AnyView>)?.rootView = Self.root(view, width: hosting.bounds.width,
                                                                    height: hosting.bounds.height)
        hosting.layoutSubtreeIfNeeded()
    }

    func close() {
        window.contentView = nil
        window.close()
    }

    /// The list view's table. The sidebar is a table with one column.
    var table: NSTableView? {
        func find(in view: NSView) -> NSTableView? {
            if let table = view as? NSTableView, table.numberOfColumns > 1 { return table }
            return view.subviews.lazy.compactMap { find(in: $0) }.first
        }
        return find(in: hosting)
    }

    private func bitmap() -> NSBitmapImageRep {
        hosting.layoutSubtreeIfNeeded()
        let bitmap = hosting.bitmapImageRepForCachingDisplay(in: hosting.bounds)!
        hosting.cacheDisplay(in: hosting.bounds, to: bitmap)
        return bitmap
    }

    func picture() -> Picture { Picture(bitmap()) }

    func snapshot(_ name: String) throws {
        try bitmap().representation(using: .png, properties: [:])!
            .write(to: MediaGalleryPreviewIntegration.snapshots.appendingPathComponent("\(name).png"))
    }

    func wait<Value>(for name: String, until found: (Picture) -> Value?) async throws -> Value {
        try await poll(name) { found(picture()) }
    }
}

@MainActor @discardableResult
func poll<Value>(_ name: String, _ found: () -> Value?) async throws -> Value {
    let deadline = ContinuousClock.now + .seconds(10)
    while ContinuousClock.now < deadline {
        if let value = found() { return value }
        try await Task.sleep(for: .milliseconds(20))
    }
    preconditionFailure("timed out waiting for \(name)")
}

@MainActor
func item(_ title: String, _ url: URL, _ kind: CaptureKind = .screenshot,
          date: Date = MediaGalleryPreviewIntegration.date) -> MediaGalleryItem {
    MediaGalleryItem(id: title, title: title, createdAt: date, kind: kind, localURL: url, editorURL: url)
}

func solidImage(_ color: FixtureColor, width: Int, height: Int) -> CGImage {
    let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                            space: CGColorSpace(name: CGColorSpace.sRGB)!,
                            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    context.setFillColor(color.cgColor)
    context.fill(CGRect(x: 0, y: 0, width: width, height: height))
    return context.makeImage()!
}

func write(_ image: CGImage, to url: URL) throws {
    try NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])!.write(to: url)
}

@MainActor
func writeMovie(_ image: CGImage, seconds: Double, to url: URL) async throws {
    let writer = try AVAssetWriter(outputURL: url, fileType: .mov)
    let input = AVAssetWriterInput(mediaType: .video, outputSettings: [
        AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: image.width, AVVideoHeightKey: image.height
    ])
    let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: [
        kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32ARGB,
        kCVPixelBufferWidthKey as String: image.width, kCVPixelBufferHeightKey as String: image.height
    ])
    writer.add(input)
    precondition(writer.startWriting())
    writer.startSession(atSourceTime: .zero)
    for frame in 0..<Int(seconds * 30) {
        try await MovieWriting.waitUntilReady(input, frame: frame)
        var created: CVPixelBuffer?
        CVPixelBufferPoolCreatePixelBuffer(nil, adaptor.pixelBufferPool!, &created)
        let buffer = created!
        CVPixelBufferLockBaseAddress(buffer, [])
        let context = CGContext(data: CVPixelBufferGetBaseAddress(buffer), width: image.width, height: image.height,
                                bitsPerComponent: 8, bytesPerRow: CVPixelBufferGetBytesPerRow(buffer),
                                space: CGColorSpaceCreateDeviceRGB(),
                                bitmapInfo: CGImageAlphaInfo.noneSkipFirst.rawValue)!
        context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        CVPixelBufferUnlockBaseAddress(buffer, [])
        precondition(adaptor.append(buffer, withPresentationTime: CMTime(value: CMTimeValue(frame), timescale: 30)))
    }
    input.markAsFinished()
    writer.endSession(atSourceTime: CMTime(seconds: seconds, preferredTimescale: 600))
    try await MovieWriting.finish(writer, duration: seconds)
    precondition(writer.status == .completed, writer.error?.localizedDescription ?? "the movie was not written")
}
