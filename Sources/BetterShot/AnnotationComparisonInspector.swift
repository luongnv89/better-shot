//
//  AnnotationComparisonInspector.swift
//  BetterShot
//

import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// The Second Image section (#9): choose an image to place beside or below
/// the screenshot, then arrange the pair. Edits go through the editor model,
/// so each is one undo step and a Split or Gap drag is one step.
struct AnnotationComparisonSection: View {
    @Bindable var model: AnnotationEditorModel
    @Binding var isExpanded: Bool
    let onEditorAction: () -> Void

    var body: some View {
        InspectorDisclosureSection(
            title: "Second Image",
            isExpanded: $isExpanded,
            accessory: {
                if model.comparison != nil {
                    InspectorClearButton(help: "Remove second image") {
                        onEditorAction()
                        model.removeSecondImage()
                    }
                    .accessibilityLabel("Remove second image")
                }
            },
            content: {
                AnnotationComparisonInspector(
                    geometry: model.comparison?.geometry,
                    settings: model.backgroundSettings,
                    errorMessage: model.secondImageError,
                    onChooseImage: chooseImage,
                    onOrientation: { orientation in
                        onEditorAction()
                        model.setComparisonOrientation(orientation)
                    },
                    onSwap: {
                        onEditorAction()
                        model.swapComparisonImages()
                    },
                    onGeometry: { model.setComparisonGeometry($0) },
                    onEditingChanged: { model.setComparisonEditing($0) }
                )
            }
        )
    }
}

extension AnnotationComparisonSection {
    /// Image 2 stays staged in the editor until a save writes it beside the screenshot.
    private func chooseImage() {
        onEditorAction()
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.image]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.canChooseFiles = true
        panel.title = "Choose Second Image"
        panel.begin { response in
            guard response == .OK, let url = panel.url else { return }
            model.chooseSecondImage(at: url)
        }
    }
}

/// The section's controls: without a second image, a Choose Image button;
/// with one, the orientation, Split and Gap sliders, Swap and Replace.
struct AnnotationComparisonInspector: View {
    let geometry: ComparisonGeometry?
    let settings: AnnotationBackgroundSettings
    var errorMessage: String?
    var onChooseImage: () -> Void = {}
    var onOrientation: (ComparisonOrientation) -> Void = { _ in }
    var onSwap: () -> Void = {}
    var onGeometry: (ComparisonGeometry) -> Void = { _ in }
    var onEditingChanged: (Bool) -> Void = { _ in }

    var body: some View {
        VStack(alignment: .leading, spacing: InspectorMetrics.rowSpacing) {
            if let geometry {
                arrangement(geometry)
            } else {
                Text("Place another image beside or below the screenshot on the same background.")
                    .font(.inspectorLabel)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)

                Button(action: onChooseImage) {
                    Label("Choose Image…", systemImage: "photo.on.rectangle")
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .help("Choose the image to show beside the screenshot")
            }

            if let errorMessage {
                Text(errorMessage)
                    .font(.inspectorLabel)
                    .foregroundStyle(.red)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    @ViewBuilder
    private func arrangement(_ geometry: ComparisonGeometry) -> some View {
        orientationPicker(geometry)
        sliders(geometry)
        actions(geometry)

        if settings.deviceFrame.isVisible || settings.fixedCanvasSize?.scaling == .fill {
            Text("With two images, device frames are hidden and Fill canvases fit both images.")
                .font(.inspectorLabel)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func orientationPicker(_ geometry: ComparisonGeometry) -> some View {
        InspectorSegmented(
            options: ComparisonOrientation.allCases,
            isSelected: { $0 == geometry.orientation },
            onTap: onOrientation,
            label: { orientation in
                HStack(spacing: 4) {
                    Image(systemName: orientation == .sideBySide ? "rectangle.split.2x1" : "rectangle.split.1x2")
                        .font(.system(size: 10, weight: .medium))
                    Text(orientation.title)
                        .font(.system(size: 10.5, weight: .medium))
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                }
            }
        )
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Arrangement")
    }

    @ViewBuilder
    private func sliders(_ geometry: ComparisonGeometry) -> some View {
        InspectorSlider(
            "Split",
            value: Binding(get: { geometry.splitRatio }, set: { onGeometry(geometry.with(splitRatio: $0)) }),
            range: ComparisonGeometry.splitRange,
            format: .percent(),
            onEditingChanged: onEditingChanged
        )
        .help(geometry.orientation == .sideBySide
              ? "The left image's share of the width"
              : "The top image's share of the height")

        InspectorSlider(
            "Gap",
            value: Binding(get: { geometry.gap }, set: { onGeometry(geometry.with(gap: $0)) }),
            range: ComparisonGeometry.gapRange,
            format: .percent(),
            onEditingChanged: onEditingChanged
        )
        .help("Space between the two images")
    }

    private func actions(_ geometry: ComparisonGeometry) -> some View {
        HStack(spacing: 8) {
            Button(action: onSwap) {
                Label("Swap", systemImage: geometry.orientation == .sideBySide
                      ? "arrow.left.arrow.right" : "arrow.up.arrow.down")
            }
            .help("Trade the two images' places")

            Button(action: onChooseImage) {
                Label("Replace…", systemImage: "photo.on.rectangle")
            }
            .help("Choose a different second image")
        }
        .buttonStyle(.bordered)
        .controlSize(.small)
    }
}
