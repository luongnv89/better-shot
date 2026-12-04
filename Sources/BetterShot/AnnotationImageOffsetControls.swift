//
//  AnnotationImageOffsetControls.swift
//  BetterShot
//

import SwiftUI

/// Offset X/Y, shown right below the alignment grid. Like alignment, the
/// offset moves a flat card on a canvas, so camera effects and screenshots
/// without a canvas disable it; then the sliders show the 0% the layout uses
/// and keep the stored offset for when they are enabled again.
struct AnnotationImageOffsetControls: View {
    @Binding var settings: AnnotationBackgroundSettings
    let onEditingChanged: (Bool) -> Void

    private var isEnabled: Bool {
        settings.usesCanvasLayout && !settings.camera.hasEffect
    }

    private var disabledReason: String {
        settings.camera.hasEffect
            ? "Reset Camera to use offset"
            : "Add a background or canvas size to offset the screenshot"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: InspectorMetrics.rowSpacing) {
            InspectorSlider(
                "Offset X",
                value: isEnabled ? $settings.imageOffset.x : .constant(0),
                range: AnnotationBackgroundSettings.imageOffsetRange,
                format: .percent(signed: true),
                onEditingChanged: onEditingChanged
            )

            InspectorSlider(
                "Offset Y",
                value: isEnabled ? $settings.imageOffset.y : .constant(0),
                range: AnnotationBackgroundSettings.imageOffsetRange,
                format: .percent(signed: true),
                onEditingChanged: onEditingChanged
            )
        }
        .disabled(!isEnabled)
        .opacity(isEnabled ? 1 : 0.46)
        .help(isEnabled ? "Move the screenshot from its aligned position" : disabledReason)
    }
}
