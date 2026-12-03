//
//  AnnotationDeviceFrameRenderer.swift
//  BetterShot
//

import CoreGraphics

/// Draws a device frame's chrome with Core Graphics. The export and the live
/// canvas both call this one routine (the canvas through a SwiftUI `Canvas`),
/// so they paint the same frame. The context must have a top-left origin; the
/// exporter flips its y-up bitmap into one before calling.
nonisolated enum AnnotationDeviceFrameRenderer {
    enum Layer {
        /// Everything under the screenshot: body, bezels, title bar, base.
        case back
        /// What sits over the screenshot: the iPhone's Dynamic Island.
        case front
    }

    static func draw(_ geometry: AnnotationDeviceFrameGeometry, layer: Layer, in context: CGContext) {
        context.saveGState()
        defer { context.restoreGState() }
        switch (geometry.kind, layer) {
        case (.none, _):
            return
        case (.iPhone, .back):
            drawPhoneBody(geometry, in: context)
        case (.iPhone, .front):
            let island = geometry.islandRect
            let radius = min(island.width, island.height) / 2
            fill(CGPath(roundedRect: island, cornerWidth: radius, cornerHeight: radius, transform: nil),
                 color: Palette.black, in: context)
        case (.macBook, .back):
            drawLaptopLid(geometry, in: context)
            drawLaptopBase(geometry, in: context)
        case (.terminal, .back):
            drawTerminalWindow(geometry, in: context)
        case (.macBook, .front), (.terminal, .front):
            return
        }
    }

    // MARK: - iPhone

    private static func drawPhoneBody(_ geometry: AnnotationDeviceFrameGeometry, in context: CGContext) {
        let body = geometry.outline
        fillVertical(body, in: geometry.frameRect, from: Palette.phoneTop, to: Palette.phoneBottom, context: context)
        stroke(AnnotationDeviceFrameGeometry.roundedRect(
            geometry.frameRect.insetBy(dx: geometry.hairline / 2, dy: geometry.hairline / 2),
            radius: geometry.bodyRadius - geometry.hairline / 2),
               color: Palette.rim, width: geometry.hairline, in: context)
        fill(geometry.screenPath, color: Palette.black, in: context)
    }

    // MARK: - MacBook

    private static func drawLaptopLid(_ geometry: AnnotationDeviceFrameGeometry, in context: CGContext) {
        let lid = AnnotationDeviceFrameGeometry.roundedRect(
            geometry.lidRect, topLeft: geometry.lidTopRadius, topRight: geometry.lidTopRadius,
            bottomLeft: 0, bottomRight: 0)
        fillVertical(lid, in: geometry.lidRect, from: Palette.lidTop, to: Palette.lidBottom, context: context)
        let inset = geometry.hairline / 2
        stroke(AnnotationDeviceFrameGeometry.roundedRect(
            geometry.lidRect.insetBy(dx: inset, dy: inset),
            topLeft: geometry.lidTopRadius - inset, topRight: geometry.lidTopRadius - inset,
            bottomLeft: 0, bottomRight: 0),
               color: Palette.rim, width: geometry.hairline, in: context)
        fill(geometry.displayPath, color: Palette.screen, in: context)

        fill(circle(at: geometry.cameraCenter, radius: geometry.cameraRadius), color: Palette.camera, in: context)
        fill(circle(at: geometry.cameraCenter, radius: geometry.cameraRadius * 0.55), color: Palette.lens, in: context)
    }

    private static func drawLaptopBase(_ geometry: AnnotationDeviceFrameGeometry, in context: CGContext) {
        let rect = geometry.baseRect
        guard rect.height > 0 else { return }
        let base = AnnotationDeviceFrameGeometry.roundedRect(
            rect, topLeft: geometry.baseTopRadius, topRight: geometry.baseTopRadius,
            bottomLeft: geometry.baseBottomRadius, bottomRight: geometry.baseBottomRadius)
        fillVertical(base, in: rect, from: Palette.baseTop, to: Palette.baseBottom, context: context)

        context.saveGState()
        context.addPath(base)
        context.clip()
        // The hinge throws a soft shadow onto the deck.
        let hinge = CGRect(x: rect.minX, y: rect.minY, width: rect.width, height: rect.height * 0.4)
        fillVertical(CGPath(rect: hinge, transform: nil), in: hinge, from: Palette.hingeShadow,
                     to: Palette.clear, context: context)
        let notch = geometry.notchRect
        fill(CGPath(roundedRect: notch, cornerWidth: notch.height / 2, cornerHeight: notch.height / 2, transform: nil),
             color: Palette.notch, in: context)
        context.restoreGState()

        stroke(AnnotationDeviceFrameGeometry.roundedRect(
            rect.insetBy(dx: geometry.hairline / 2, dy: geometry.hairline / 2),
            topLeft: geometry.baseTopRadius, topRight: geometry.baseTopRadius,
            bottomLeft: geometry.baseBottomRadius - geometry.hairline / 2,
            bottomRight: geometry.baseBottomRadius - geometry.hairline / 2),
               color: Palette.baseRim, width: geometry.hairline, in: context)
    }

    // MARK: - Terminal

    private static func drawTerminalWindow(_ geometry: AnnotationDeviceFrameGeometry, in context: CGContext) {
        let window = geometry.outline
        fill(window, color: Palette.terminalBody, in: context)

        context.saveGState()
        context.addPath(window)
        context.clip()
        let bar = geometry.titleBarRect
        fillVertical(CGPath(rect: bar, transform: nil), in: bar, from: Palette.titleTop,
                     to: Palette.titleBottom, context: context)
        let separator = CGMutablePath()
        separator.move(to: CGPoint(x: bar.minX, y: bar.maxY - geometry.hairline / 2))
        separator.addLine(to: CGPoint(x: bar.maxX, y: bar.maxY - geometry.hairline / 2))
        stroke(separator, color: Palette.separator, width: geometry.hairline, in: context)
        context.restoreGState()

        let radius = geometry.trafficLightRadius
        for (center, colors) in zip(geometry.trafficLightCenters, Palette.trafficLights) {
            let light = circle(at: center, radius: radius)
            fill(light, color: colors.fill, in: context)
            stroke(light, color: colors.edge, width: radius * 0.12, in: context)
        }

        let inset = geometry.hairline / 2
        stroke(AnnotationDeviceFrameGeometry.roundedRect(geometry.frameRect.insetBy(dx: inset, dy: inset),
                                                         radius: geometry.windowRadius - inset),
               color: Palette.rim, width: geometry.hairline, in: context)
    }

    // MARK: - Painting

    private static func circle(at center: CGPoint, radius: CGFloat) -> CGPath {
        CGPath(ellipseIn: CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2),
               transform: nil)
    }

    private static func fill(_ path: CGPath, color: CGColor, in context: CGContext) {
        context.addPath(path)
        context.setFillColor(color)
        context.fillPath()
    }

    private static func stroke(_ path: CGPath, color: CGColor, width: CGFloat, in context: CGContext) {
        guard width > 0 else { return }
        context.addPath(path)
        context.setStrokeColor(color)
        context.setLineWidth(width)
        context.strokePath()
    }

    /// Fills `path` with a top-to-bottom gradient spanning `rect`.
    private static func fillVertical(
        _ path: CGPath, in rect: CGRect, from top: CGColor, to bottom: CGColor, context: CGContext
    ) {
        guard let gradient = CGGradient(colorsSpace: Palette.space, colors: [top, bottom] as CFArray,
                                        locations: [0, 1]) else {
            fill(path, color: top, in: context)
            return
        }
        context.saveGState()
        context.addPath(path)
        context.clip()
        context.drawLinearGradient(gradient, start: CGPoint(x: rect.midX, y: rect.minY),
                                   end: CGPoint(x: rect.midX, y: rect.maxY), options: [])
        context.restoreGState()
    }

    private enum Palette {
        static let space = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()

        static func color(_ hex: UInt32, alpha: CGFloat = 1) -> CGColor {
            CGColor(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
                    blue: CGFloat(hex & 0xFF) / 255, alpha: alpha)
        }

        static let black = color(0x000000)
        static let clear = color(0x000000, alpha: 0)
        static let rim = color(0xFFFFFF, alpha: 0.14)
        static let phoneTop = color(0x2E3034)
        static let phoneBottom = color(0x17181B)
        static let lidTop = color(0x3A3F45)
        static let lidBottom = color(0x1B1E22)
        static let screen = color(0x050506)
        static let camera = color(0x0C0D10)
        static let lens = color(0x7AA2FF, alpha: 0.3)
        static let baseTop = color(0xD5DAE0)
        static let baseBottom = color(0x8F97A2)
        static let baseRim = color(0xFFFFFF, alpha: 0.35)
        static let hingeShadow = color(0x000000, alpha: 0.28)
        static let notch = color(0x6B727C, alpha: 0.8)
        static let terminalBody = color(0x1E1E1E)
        static let titleTop = color(0x3B3B3D)
        static let titleBottom = color(0x2C2C2E)
        static let separator = color(0x000000, alpha: 0.5)
        static let trafficLights: [(fill: CGColor, edge: CGColor)] = [
            (color(0xFF5F57), color(0xE0443E)),
            (color(0xFEBC2E), color(0xD4A017)),
            (color(0x28C840), color(0x14A630))
        ]
    }
}
