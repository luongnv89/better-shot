//
//  AnnotationImageOffsetControls.swift
//  BetterShot
//

import SwiftUI

/// Offset X/Y, shown right below the alignment grid. Like alignment, the
/// offset moves a flat card on a canvas, so camera effects and screenshots
/// without a canvas disable it.
struct AnnotationImageOffsetControls: View {
    @Binding var settings: AnnotationBackgroundSettings
    let onEditingChanged: (Bool) -> Void

    private var isEnabled: Bool {
        settings.usesCanvasLayout && !settings.camera.hasEffect
    }

    var body: some View {
        VStack(alignment: .leading, spacing: InspectorMetrics.rowSpacing) {
            InspectorSlider(
                "Offset X",
                value: $settings.imageOffset.x,
                range: AnnotationBackgroundSettings.imageOffsetRange,
                format: .percent(signed: true),
                onEditingChanged: onEditingChanged
            )

            InspectorSlider(
                "Offset Y",
                value: $settings.imageOffset.y,
                range: AnnotationBackgroundSettings.imageOffsetRange,
                format: .percent(signed: true),
                onEditingChanged: onEditingChanged
            )
        }
        .disabled(!isEnabled)
        .opacity(isEnabled ? 1 : 0.46)
    }
}
