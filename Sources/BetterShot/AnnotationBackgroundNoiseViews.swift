//
//  AnnotationBackgroundNoiseViews.swift
//  BetterShot
//

import SwiftUI

/// The live canvas's grain: the export's tile, stretched over the same canvas.
struct AnnotationBackgroundNoiseOverlay: View {
    let amount: CGFloat
    let canvasSize: CGSize

    var body: some View {
        if AnnotationBackgroundNoise.isVisible(amount),
           let tile = AnnotationBackgroundNoise.tile(for: canvasSize) {
            Image(decorative: tile, scale: 1)
                .resizable()
                .interpolation(.medium)
                .opacity(Double(min(amount, 1)))
                .allowsHitTesting(false)
        }
    }
}

/// The Noise slider under the fill pickers. Grain belongs to the fill, so it
/// is off without a background; then the slider shows 0% and keeps the stored
/// amount for when a background returns.
struct AnnotationBackgroundNoiseControl: View {
    @Binding var settings: AnnotationBackgroundSettings
    var onEditingChanged: (Bool) -> Void = { _ in }

    var body: some View {
        InspectorSlider(
            "Noise",
            value: settings.isEnabled ? $settings.noise : .constant(0),
            range: AnnotationBackgroundSettings.noiseRange,
            format: .percent(),
            onEditingChanged: onEditingChanged
        )
        .disabled(!settings.isEnabled)
        .opacity(settings.isEnabled ? 1 : 0.46)
        .help(settings.isEnabled ? "Add film grain to the background" : "Choose a background to add noise")
    }
}
