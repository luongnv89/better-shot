//
//  AnnotationBackgroundRenderer+Noise.swift
//  BetterShot
//

import CoreGraphics

extension AnnotationBackgroundRenderer {
    /// The canvas fill and, with a background, its grain. `canvasSize` is the
    /// layout's canvas, which sets the grain grid; `rect` is where it is drawn.
    static func drawFill(
        _ settings: AnnotationBackgroundSettings,
        canvasSize: CGSize,
        in rect: CGRect,
        context: CGContext
    ) {
        drawBackground(settings.style, in: rect, context: context)
        guard settings.isEnabled else { return }
        AnnotationBackgroundNoise.draw(amount: settings.noise, canvasSize: canvasSize, in: rect, context: context)
    }
}
