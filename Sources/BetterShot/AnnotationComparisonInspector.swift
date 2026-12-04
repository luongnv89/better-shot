//
//  AnnotationComparisonInspector.swift
//  BetterShot
//

import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// The Second Image section (#9): choose an image to place beside or below
/// the screenshot, then arrange the pair. Image 2 comes from a file, the Media
/// Gallery, a drop, or the newest other capture (#10). Edits go through the
/// editor model, so each is one undo step and a Split or Gap drag is one step.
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
                    onStart: startComparison,
                    onChooseImage: { chooseImage(orientation: .sideBySide) },
                    loadGalleryChoices: model.secondImageGalleryChoices,
                    onPickGalleryImage: { url in
                        onEditorAction()
                        model.chooseSecondImage(at: url)
                    },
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
                .secondImageDropDestination(model, onDrop: onEditorAction)
            }
        )
    }
}

extension AnnotationComparisonSection {
    /// Without another capture to start from, Side by Side and Stacked open the file picker.
    private func startComparison(_ orientation: ComparisonOrientation) {
        onEditorAction()
        if !model.startComparison(orientation) {
            chooseImage(orientation: orientation)
        }
    }

    /// Image 2 stays staged in the editor until a save writes it beside the screenshot.
    private func chooseImage(orientation: ComparisonOrientation) {
        onEditorAction()
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.image]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.canChooseFiles = true
        panel.title = "Choose Second Image"
        panel.begin { response in
            guard response == .OK, let url = panel.url else { return }
            model.chooseSecondImage(at: url, orientation: orientation)
        }
    }
}

extension View {
    /// Image files dropped here become the second image (#10); `onDrop` runs first.
    func secondImageDropDestination(_ model: AnnotationEditorModel, onDrop: @escaping () -> Void) -> some View {
        dropDestination(for: URL.self) { urls, _ in
            onDrop()
            return model.dropSecondImage(urls)
        }
    }
}

/// The section's controls: without a second image, Side by Side and Stacked
/// (pre-filled from the newest other capture), Choose Image and Media Gallery;
/// with one, the orientation, Split and Gap sliders, Swap, Replace and Gallery.
struct AnnotationComparisonInspector: View {
    let geometry: ComparisonGeometry?
    let settings: AnnotationBackgroundSettings
    var errorMessage: String?
    var onStart: (ComparisonOrientation) -> Void = { _ in }
    var onChooseImage: () -> Void = {}
    var loadGalleryChoices: () -> [ComparisonImageSources.Candidate] = { [] }
    var onPickGalleryImage: (URL) -> Void = { _ in }
    var onOrientation: (ComparisonOrientation) -> Void = { _ in }
    var onSwap: () -> Void = {}
    var onGeometry: (ComparisonGeometry) -> Void = { _ in }
    var onEditingChanged: (Bool) -> Void = { _ in }

    @State private var galleryChoices: [ComparisonImageSources.Candidate] = []
    @State private var isGalleryPresented = false

    var body: some View {
        VStack(alignment: .leading, spacing: InspectorMetrics.rowSpacing) {
            if let geometry {
                arrangement(geometry)
            } else {
                start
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
    private var start: some View {
        Text("Place another image beside or below the screenshot on the same background. "
             + "Start with your latest other capture, pick an image, or drop one on the editor.")
            .font(.inspectorLabel)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)

        HStack(spacing: 8) {
            ForEach(ComparisonOrientation.allCases, id: \.self) { orientation in
                Button {
                    onStart(orientation)
                } label: {
                    Label(orientation.title, systemImage: Self.symbol(for: orientation))
                }
                .help("\(orientation.title) with your latest other capture, or a file if there is none")
            }
        }
        .buttonStyle(.bordered)
        .controlSize(.small)

        HStack(spacing: 8) {
            Button(action: onChooseImage) {
                Label("Choose Image…", systemImage: "photo.on.rectangle")
            }
            .help("Choose the image to show beside the screenshot")

            Button(action: openGallery) {
                Label("Gallery…", systemImage: "square.grid.2x2")
            }
            .help("Pick a screenshot from the Media Gallery")
            .popover(isPresented: $isGalleryPresented, arrowEdge: .trailing) { galleryPicker }
        }
        .buttonStyle(.bordered)
        .controlSize(.small)
    }

    private static func symbol(for orientation: ComparisonOrientation) -> String {
        orientation == .sideBySide ? "rectangle.split.2x1" : "rectangle.split.1x2"
    }

    /// Lists the gallery when it opens, so the popover shows what is there now.
    private func openGallery() {
        galleryChoices = loadGalleryChoices()
        isGalleryPresented = true
    }

    private var galleryPicker: some View {
        AnnotationComparisonGalleryPicker(choices: galleryChoices) { choice in
            isGalleryPresented = false
            onPickGalleryImage(choice.url)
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
                    Image(systemName: Self.symbol(for: orientation))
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

            Button(action: openGallery) {
                Image(systemName: "square.grid.2x2")
            }
            .help("Replace the second image with a screenshot from the Media Gallery")
            .accessibilityLabel("Replace from Media Gallery")
            .popover(isPresented: $isGalleryPresented, arrowEdge: .trailing) { galleryPicker }
        }
        .buttonStyle(.bordered)
        .controlSize(.small)
    }
}
