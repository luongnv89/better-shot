//
//  AnnotationDeviceFrame.swift
//  BetterShot
//

import CoreGraphics

/// Device frames (#7): an iPhone, a MacBook or a Terminal window drawn around
/// the screenshot as vector chrome, so it stays sharp at any capture size.
/// The frame hugs the screenshot, which keeps its native pixels: the chrome
/// adds insets on each edge and never crops or resamples it.
nonisolated enum AnnotationDeviceFrame: String, CaseIterable, Identifiable, Sendable {
    case none
    case iPhone
    case macBook
    case terminal

    var id: String { rawValue }

    var title: String {
        switch self {
        case .none: "None"
        case .iPhone: "iPhone"
        case .macBook: "MacBook"
        case .terminal: "Terminal"
        }
    }

    var isVisible: Bool { self != .none }

    /// Extra PNG-cache-key bytes; empty without a frame so those keys are unchanged.
    var cacheSalt: String { isVisible ? "\u{0}deviceFrame=" + rawValue : "" }

    /// The length every chrome proportion is measured against: the
    /// screenshot's longer edge, capped at twice its shorter edge so a thin
    /// strip does not get a frame sized for its length.
    static func unit(for size: CGSize) -> CGFloat {
        guard size.width.isFinite, size.height.isFinite, size.width > 0, size.height > 0 else { return 0 }
        return min(max(size.width, size.height), 2 * min(size.width, size.height))
    }
}

/// The MacBook display's options (#8). Padding opens room between the
/// screenshot and the bezel, so the screenshot reads as a window on the
/// screen. That room is the screen's black, or the canvas background when
/// `reusesBackground` is on and there is a background to show.
nonisolated struct AnnotationDeviceFrameDisplay: Equatable, Sendable {
    /// Room on each side of the screenshot, as a share of the frame's unit
    /// length (`AnnotationDeviceFrame.unit`), so it keeps its proportion at
    /// any capture size.
    var padding: CGFloat = 0
    var reusesBackground = false

    static let paddingRange: ClosedRange<CGFloat> = 0...0.2

    /// A finite padding inside `paddingRange`; anything unreadable is none.
    static func clampedPadding(_ value: CGFloat) -> CGFloat {
        guard value.isFinite else { return 0 }
        return min(max(value, paddingRange.lowerBound), paddingRange.upperBound)
    }
}

/// Everything the Device Frame section edits, as one undo value.
nonisolated struct AnnotationDeviceFrameSelection: Equatable, Sendable {
    var kind: AnnotationDeviceFrame = .none
    var display = AnnotationDeviceFrameDisplay()
}

/// Chrome widths on each edge of the screenshot, in the units of the space
/// they were made for (screenshot pixels from `metrics`).
nonisolated struct AnnotationDeviceFrameInsets: Equatable, Sendable {
    var top: CGFloat
    var left: CGFloat
    var bottom: CGFloat
    var right: CGFloat

    static let zero = AnnotationDeviceFrameInsets(top: 0, left: 0, bottom: 0, right: 0)

    var horizontal: CGFloat { left + right }
    var vertical: CGFloat { top + bottom }

    func scaled(by scale: CGFloat) -> AnnotationDeviceFrameInsets {
        AnnotationDeviceFrameInsets(top: top * scale, left: left * scale, bottom: bottom * scale, right: right * scale)
    }

    /// Each inset rounded up to whole pixels: the room a native-size canvas
    /// leaves so the screenshot can sit on whole pixels inside the chrome.
    var wholePixels: AnnotationDeviceFrameInsets {
        AnnotationDeviceFrameInsets(top: top.rounded(.up), left: left.rounded(.up),
                                    bottom: bottom.rounded(.up), right: right.rounded(.up))
    }

    /// The screenshot inside a frame of `frameRect` (top-left origin). Pass
    /// the screenshot's `size` when known, so it is exact rather than derived.
    func screenRect(in frameRect: CGRect, size: CGSize? = nil) -> CGRect {
        CGRect(x: frameRect.minX + left, y: frameRect.minY + top,
               width: size?.width ?? frameRect.width - horizontal, height: size?.height ?? frameRect.height - vertical)
    }

    /// The frame around a screenshot at `screenRect` (top-left origin).
    func frameRect(around screenRect: CGRect) -> CGRect {
        CGRect(x: screenRect.minX - left, y: screenRect.minY - top,
               width: screenRect.width + horizontal, height: screenRect.height + vertical)
    }
}

/// The frame's main parts for one screenshot size. Every length is an exact
/// share of `unit`, never rounded, so a downscaled preview of the screenshot
/// gets the same frame in proportion as the export. The exporter snaps the
/// screenshot itself to whole pixels; the chrome is vector and antialiased.
nonisolated struct AnnotationDeviceFrameMetrics: Equatable, Sendable {
    let kind: AnnotationDeviceFrame
    /// `AnnotationDeviceFrame.unit` of the screenshot, in this space.
    let unit: CGFloat
    /// The bezel around the screen: iPhone on all sides; MacBook lid sides.
    let bezel: CGFloat
    /// MacBook lid above the screen, or the Terminal title bar.
    let top: CGFloat
    /// MacBook lid below the screen.
    let chin: CGFloat
    /// How far the MacBook base reaches past the lid on each side.
    let overhang: CGFloat
    /// MacBook base height.
    let base: CGFloat
    /// Room between the screenshot and the MacBook bezel (#8); 0 otherwise.
    let display: CGFloat

    /// `nil` for `.none` and for a screenshot with no area.
    /// `displayPadding` is a share of `unit` and applies to the MacBook only.
    init?(kind: AnnotationDeviceFrame, contentSize: CGSize, displayPadding: CGFloat = 0) {
        let unit = AnnotationDeviceFrame.unit(for: contentSize)
        guard kind.isVisible, unit > 0 else { return nil }
        func pixels(_ fraction: CGFloat) -> CGFloat { unit * fraction }
        self.kind = kind
        self.unit = unit
        switch kind {
        case .none:
            return nil
        case .iPhone:
            bezel = pixels(0.014)
            top = bezel
            chin = bezel
            overhang = 0
            base = 0
            display = 0
        case .macBook:
            bezel = pixels(0.012)
            top = pixels(0.02)
            chin = pixels(0.016)
            overhang = pixels(0.05)
            base = pixels(0.028)
            display = pixels(AnnotationDeviceFrameDisplay.clampedPadding(displayPadding))
        case .terminal:
            bezel = 0
            top = pixels(0.024)
            chin = 0
            overhang = 0
            base = 0
            display = 0
        }
    }

    private init(kind: AnnotationDeviceFrame, unit: CGFloat, bezel: CGFloat, top: CGFloat,
                 chin: CGFloat, overhang: CGFloat, base: CGFloat, display: CGFloat) {
        self.kind = kind
        self.unit = unit
        self.bezel = bezel
        self.top = top
        self.chin = chin
        self.overhang = overhang
        self.base = base
        self.display = display
    }

    var insets: AnnotationDeviceFrameInsets {
        AnnotationDeviceFrameInsets(top: top + display, left: overhang + bezel + display,
                                    bottom: chin + base + display, right: overhang + bezel + display)
    }

    /// The same frame in a space `scale` times larger (a fixed canvas, a zoomed preview).
    func scaled(by scale: CGFloat) -> AnnotationDeviceFrameMetrics {
        AnnotationDeviceFrameMetrics(kind: kind, unit: unit * scale, bezel: bezel * scale, top: top * scale,
                                     chin: chin * scale, overhang: overhang * scale, base: base * scale,
                                     display: display * scale)
    }
}

/// Where every part of a frame lands, in a top-left-origin space: the export
/// flips into it, the live canvas draws in it directly. Both previews and the
/// export build this from the same metrics, so they draw the same frame.
nonisolated struct AnnotationDeviceFrameGeometry {
    let metrics: AnnotationDeviceFrameMetrics
    /// Where the screenshot sits.
    let screenRect: CGRect
    /// Everything the chrome covers.
    let frameRect: CGRect

    var kind: AnnotationDeviceFrame { metrics.kind }
    private var unit: CGFloat { metrics.unit }

    /// `metrics` must already be in this space (`scaled(by:)`).
    init(metrics: AnnotationDeviceFrameMetrics, screenRect: CGRect) {
        self.metrics = metrics
        self.screenRect = screenRect
        frameRect = metrics.insets.frameRect(around: screenRect)
    }

    // MARK: Screen

    /// The lid's screen opening: the screenshot plus the MacBook's display
    /// padding (#8). Without padding it is the screenshot itself.
    var displayRect: CGRect {
        metrics.display > 0 ? screenRect.insetBy(dx: -metrics.display, dy: -metrics.display) : screenRect
    }

    var displayPath: CGPath {
        let radii = displayRadii
        return Self.roundedRect(displayRect, topLeft: radii.top, topRight: radii.top,
                                bottomLeft: radii.bottom, bottomRight: radii.bottom)
    }

    /// Corner radii for the screenshot clip, by visual corner. Inside a
    /// padded display they stay concentric with the display's corners.
    var screenRadii: Corners {
        let display = displayRadii
        guard metrics.display > 0 else { return display }
        let limit = min(screenRect.width, screenRect.height) / 2
        return Corners(top: min(max(0, display.top - metrics.display), limit),
                       bottom: min(max(0, display.bottom - metrics.display), limit))
    }

    /// Corner radii for the screen opening, by visual corner.
    var displayRadii: Corners {
        let limit = min(displayRect.width, displayRect.height) / 2
        switch kind {
        case .none:
            return Corners(top: 0, bottom: 0)
        case .iPhone:
            let radius = min(unit * 0.07, limit)
            return Corners(top: radius, bottom: radius)
        case .macBook:
            return Corners(top: min(unit * 0.006, limit), bottom: 0)
        case .terminal:
            return Corners(top: 0, bottom: windowRadius)
        }
    }

    /// Radii for a shape whose left and right corners match.
    struct Corners: Equatable {
        var top: CGFloat
        var bottom: CGFloat
    }

    var screenPath: CGPath {
        let radii = screenRadii
        return Self.roundedRect(screenRect, topLeft: radii.top, topRight: radii.top,
                                bottomLeft: radii.bottom, bottomRight: radii.bottom)
    }

    // MARK: Outline

    /// The frame's silhouette: what casts the shadow.
    var outline: CGPath { outline(outset: 0) }

    /// The silhouette grown by `outset` on every side, for the shadow knockout.
    func outline(outset: CGFloat) -> CGPath {
        switch kind {
        case .none:
            return CGPath(rect: screenRect.insetBy(dx: -outset, dy: -outset), transform: nil)
        case .iPhone:
            return Self.roundedRect(frameRect.insetBy(dx: -outset, dy: -outset), radius: bodyRadius + outset)
        case .macBook:
            let lid = Self.roundedRect(lidRect.insetBy(dx: -outset, dy: -outset), topLeft: lidTopRadius + outset,
                                       topRight: lidTopRadius + outset, bottomLeft: 0, bottomRight: 0)
            let base = Self.roundedRect(baseRect.insetBy(dx: -outset, dy: -outset), topLeft: baseTopRadius + outset,
                                        topRight: baseTopRadius + outset, bottomLeft: baseBottomRadius + outset,
                                        bottomRight: baseBottomRadius + outset)
            return lid.union(base)
        case .terminal:
            return Self.roundedRect(frameRect.insetBy(dx: -outset, dy: -outset), radius: windowRadius + outset)
        }
    }

    // MARK: Parts

    /// iPhone body corners stay concentric with the screen.
    var bodyRadius: CGFloat { screenRadii.top + metrics.bezel }

    var lidRect: CGRect {
        let display = displayRect
        return CGRect(x: display.minX - metrics.bezel, y: frameRect.minY,
                      width: display.width + metrics.bezel * 2, height: metrics.top + display.height + metrics.chin)
    }

    var baseRect: CGRect {
        CGRect(x: frameRect.minX, y: lidRect.maxY, width: frameRect.width, height: metrics.base)
    }

    var lidTopRadius: CGFloat { min(unit * 0.014, lidRect.width / 2, lidRect.height / 2) }
    var baseTopRadius: CGFloat { min(unit * 0.003, metrics.base / 2) }
    var baseBottomRadius: CGFloat { min(metrics.base * 0.45, baseRect.width / 2) }

    var windowRadius: CGFloat { min(unit * 0.008, frameRect.width / 2, frameRect.height / 2) }

    /// The Terminal title bar.
    var titleBarRect: CGRect {
        CGRect(x: frameRect.minX, y: frameRect.minY, width: frameRect.width, height: metrics.top)
    }

    /// Close, minimize and zoom, left to right.
    var trafficLightCenters: [CGPoint] {
        let bar = metrics.top
        let spacing = bar * 0.72
        let start = frameRect.minX + bar * 0.62
        return (0..<3).map { CGPoint(x: start + CGFloat($0) * spacing, y: frameRect.minY + bar / 2) }
    }

    var trafficLightRadius: CGFloat { metrics.top * 0.22 }

    /// The iPhone's Dynamic Island over the screen: centred on the top edge,
    /// or on the left edge when the screenshot is landscape, as a turned phone.
    var islandRect: CGRect {
        let landscape = screenRect.width > screenRect.height
        let across = landscape ? screenRect.width : screenRect.height
        let along = landscape ? screenRect.height : screenRect.width
        let thickness = min(unit * 0.045, across * 0.2)
        let length = min(thickness * 3.4, along * 0.5)
        let inset = min(unit * 0.014, across * 0.05)
        if landscape {
            return CGRect(x: screenRect.minX + inset, y: screenRect.midY - length / 2, width: thickness, height: length)
        }
        return CGRect(x: screenRect.midX - length / 2, y: screenRect.minY + inset, width: length, height: thickness)
    }

    /// The MacBook camera, centered in the lid above the screen.
    var cameraCenter: CGPoint { CGPoint(x: lidRect.midX, y: frameRect.minY + metrics.top / 2) }
    var cameraRadius: CGFloat { min(unit * 0.0025, metrics.top * 0.3) }

    /// The thumb notch cut into the front edge of the MacBook base.
    var notchRect: CGRect {
        let width = min(unit * 0.1, baseRect.width * 0.3)
        let height = metrics.base * 0.3
        return CGRect(x: baseRect.midX - width / 2, y: baseRect.minY - height / 2, width: width, height: height)
    }

    /// A rim stroke width that scales with the frame.
    var hairline: CGFloat { unit * 0.0016 }

    // MARK: Paths

    static func roundedRect(_ rect: CGRect, radius: CGFloat) -> CGPath {
        roundedRect(rect, topLeft: radius, topRight: radius, bottomLeft: radius, bottomRight: radius)
    }

    /// A rectangle with its own radius per visual corner, for a top-left-origin
    /// space. Radii are clamped to half the shorter side.
    static func roundedRect(
        _ rect: CGRect, topLeft: CGFloat, topRight: CGFloat, bottomLeft: CGFloat, bottomRight: CGFloat
    ) -> CGPath {
        let path = CGMutablePath()
        guard rect.width > 0, rect.height > 0 else { return path }
        let limit = min(rect.width, rect.height) / 2
        func clamp(_ radius: CGFloat) -> CGFloat { min(max(0, radius), limit) }
        let topLeft = clamp(topLeft), topRight = clamp(topRight)
        let bottomLeft = clamp(bottomLeft), bottomRight = clamp(bottomRight)
        path.move(to: CGPoint(x: rect.minX + topLeft, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX - topRight, y: rect.minY))
        path.addArc(tangent1End: CGPoint(x: rect.maxX, y: rect.minY),
                    tangent2End: CGPoint(x: rect.maxX, y: rect.minY + topRight), radius: topRight)
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY - bottomRight))
        path.addArc(tangent1End: CGPoint(x: rect.maxX, y: rect.maxY),
                    tangent2End: CGPoint(x: rect.maxX - bottomRight, y: rect.maxY), radius: bottomRight)
        path.addLine(to: CGPoint(x: rect.minX + bottomLeft, y: rect.maxY))
        path.addArc(tangent1End: CGPoint(x: rect.minX, y: rect.maxY),
                    tangent2End: CGPoint(x: rect.minX, y: rect.maxY - bottomLeft), radius: bottomLeft)
        path.addLine(to: CGPoint(x: rect.minX, y: rect.minY + topLeft))
        path.addArc(tangent1End: CGPoint(x: rect.minX, y: rect.minY),
                    tangent2End: CGPoint(x: rect.minX + topLeft, y: rect.minY), radius: topLeft)
        path.closeSubpath()
        return path
    }
}
