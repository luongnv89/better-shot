//
//  BatchResizeView.swift
//  BetterShot
//
//  The Batch Resize window (#12): size, background, and folder on the left,
//  the images with their before-and-after previews and results on the right.
//

import AppKit
import SwiftUI
import UniformTypeIdentifiers

struct BatchResizeView: View {
    /// Wide enough for the settings column and a row with both previews.
    static let minimumSize = NSSize(width: 720, height: 520)

    @Bindable var store: BatchResizeStore

    var body: some View {
        HStack(spacing: 0) {
            BatchResizeSettingsPanel(store: store)
                .frame(width: 280)
            Divider()
            BatchResizeItemList(store: store)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        // While the slideshow covers the window, only its controls take focus.
        .disabled(store.slideshow != nil)
        .accessibilityHidden(store.slideshow != nil)
        .frame(minWidth: Self.minimumSize.width, minHeight: Self.minimumSize.height)
        .scrollIndicators(.hidden)
        .background(EditorChrome.workspace)
        .tint(EditorChrome.accent)
        .overlay {
            if store.slideshow != nil {
                BatchResizeSlideshowView(store: store)
            }
        }
        .background(TransferToast(status: store.transferStatus, onCancel: store.cancel,
                                  onRetry: { store.retry() }, onDismiss: store.dismissStatus))
    }
}

// MARK: - Settings

private struct BatchResizeSettingsPanel: View {
    @Bindable var store: BatchResizeStore

    private let swatchColumns = Array(repeating: GridItem(.flexible(), spacing: 6), count: 8)

    var body: some View {
        VStack(spacing: 0) {
            ScrollView(.vertical, showsIndicators: false) {
                VStack(alignment: .leading, spacing: 0) {
                    InspectorSection("Size") { sizeControls }
                    separator
                    InspectorSection("Background") { backgroundControls }
                    separator
                    InspectorSection("Save To") { folderControls }
                }
                .disabled(!store.isEditing)
            }
            Divider()
            BatchResizeActions(store: store)
                .padding(InspectorMetrics.horizontalPadding)
        }
        .background(.regularMaterial)
    }

    private var separator: some View {
        Rectangle()
            .fill(Color(nsColor: .separatorColor).opacity(0.45))
            .frame(height: 0.5)
            .padding(.horizontal, InspectorMetrics.horizontalPadding)
    }

    // MARK: Size

    private var sizeControls: some View {
        VStack(alignment: .leading, spacing: InspectorMetrics.rowSpacing) {
            Picker("Size", selection: $store.sizeChoice) {
                ForEach(AnnotationCanvasSizePreset.Platform.allCases, id: \.self) { platform in
                    Section(platform.title) {
                        ForEach(AnnotationCanvasSizePreset.presets(for: platform)) { preset in
                            Text(preset.title).tag(BatchResizeStore.SizeChoice.preset(preset))
                        }
                    }
                }
                Divider()
                Text("Custom Size").tag(BatchResizeStore.SizeChoice.custom)
            }
            .labelsHidden()
            .pickerStyle(.menu)
            .accessibilityLabel("Output size")

            if store.sizeChoice == .custom {
                HStack(spacing: 6) {
                    dimensionField("Width", text: $store.customWidth)
                    Text("×").foregroundStyle(.secondary)
                    dimensionField("Height", text: $store.customHeight)
                    Text("px").foregroundStyle(.secondary)
                }
                .font(.inspectorValue)

                if let problem = store.sizeProblem {
                    Label(problem, systemImage: "exclamationmark.triangle.fill")
                        .font(.system(size: 11))
                        .foregroundStyle(.red)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            VStack(alignment: .leading, spacing: InspectorMetrics.groupLabelSpacing) {
                InspectorGroupLabel("Scaling")
                InspectorSegmented(
                    options: AnnotationCanvasScaling.allCases,
                    isSelected: { $0 == store.scaling },
                    onTap: { store.scaling = $0 },
                    label: { scaling in
                        Text(scaling.title).font(.system(size: 10.5, weight: .medium))
                    }
                )
                Text(store.scaling == .fit
                     ? "Fit shows each whole image on the background."
                     : "Fill covers the canvas with each image, cropping its edges.")
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.top, 4)
        }
    }

    private func dimensionField(_ label: String, text: Binding<String>) -> some View {
        TextField(label, text: text)
            .textFieldStyle(.roundedBorder)
            .multilineTextAlignment(.trailing)
            .frame(width: 72)
            .accessibilityLabel("\(label) in pixels")
            .onChange(of: text.wrappedValue) { _, newValue in
                // Whole pixels only; five digits is enough to reach the 8192 bound.
                let digits = String(newValue.filter { $0.isASCII && $0.isNumber }.prefix(5))
                if digits != newValue {
                    text.wrappedValue = digits
                }
            }
    }

    // MARK: Background

    private var backgroundControls: some View {
        VStack(alignment: .leading, spacing: InspectorMetrics.rowSpacing) {
            Button {
                store.background = .none
            } label: {
                Label("No Background", systemImage: store.background == .none ? "checkmark" : "rectangle.slash")
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .accessibilityAddTraits(store.background == .none ? .isSelected : [])

            InspectorGroupLabel("Color")
            LazyVGrid(columns: swatchColumns, spacing: 6) {
                ForEach(AnnotationBackgroundColor.plainPresets) { color in
                    InspectorTile(isSelected: store.background == .solid(color)) {
                        store.background = .solid(color)
                    } content: {
                        Rectangle().fill(color.color)
                    }
                    .help(color.title)
                    .accessibilityLabel(color.title)
                    .accessibilityAddTraits(store.background == .solid(color) ? .isSelected : [])
                }
            }

            InspectorGroupLabel("Gradient")
                .padding(.top, 4)
            LazyVGrid(columns: swatchColumns, spacing: 6) {
                ForEach(AnnotationBackgroundGradient.presets) { gradient in
                    InspectorTile(isSelected: store.background == .gradient(gradient)) {
                        store.background = .gradient(gradient)
                    } content: {
                        AnnotationBackgroundStageFill(style: .gradient(gradient))
                    }
                    .help(gradient.title)
                    .accessibilityLabel(gradient.title)
                    .accessibilityAddTraits(store.background == .gradient(gradient) ? .isSelected : [])
                }
            }
        }
    }

    // MARK: Folder

    private var folderControls: some View {
        VStack(alignment: .leading, spacing: InspectorMetrics.rowSpacing) {
            HStack(spacing: 8) {
                Image(systemName: "folder")
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 1) {
                    Text(FileManager.default.displayName(atPath: store.outputFolder.path))
                        .font(.inspectorValue)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Text((store.outputFolder.path as NSString).abbreviatingWithTildeInPath)
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
                .help(store.outputFolder.path)
                Spacer(minLength: 0)
                Button("Choose…", action: chooseFolder)
                    .buttonStyle(EditorButtonStyle(horizontalPadding: 8, bordered: true))
                    .accessibilityLabel("Choose output folder")
            }
            Text("Copies are saved as PNGs named after each image and its size. Existing files are never replaced.")
                .font(.system(size: 10.5))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func chooseFolder() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.allowsMultipleSelection = false
        panel.prompt = "Choose"
        panel.message = "Choose where to save the resized copies."
        panel.directoryURL = store.outputFolder
        panel.begin { response in
            guard response == .OK, let url = panel.url else { return }
            store.outputFolder = url
        }
    }
}

// MARK: - Actions

/// Start, Cancel, and what to do with a finished batch.
private struct BatchResizeActions: View {
    @Bindable var store: BatchResizeStore

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            switch store.session {
            case .editing(let draft):
                Button {
                    store.start()
                } label: {
                    Text(startTitle(count: draft.items.count)).frame(maxWidth: .infinity)
                }
                .buttonStyle(EditorButtonStyle(selected: true))
                .disabled(store.startProblem != nil)
                if let problem = store.startProblem {
                    caption(problem)
                }

            case .running(let run):
                ProgressView(value: run.fraction)
                    .progressViewStyle(.linear)
                    .controlSize(.small)
                    .accessibilityLabel("Batch progress")
                caption(run.isCancelRequested
                        ? "Cancelling after the current image…"
                        : "Resized \(run.completed) of \(run.items.count)")
                Button {
                    store.cancel()
                } label: {
                    Text("Cancel").frame(maxWidth: .infinity)
                }
                .buttonStyle(EditorButtonStyle(bordered: true))
                .disabled(run.isCancelRequested)

            case .finished(let outcome):
                caption(summary(outcome))
                if !outcome.retryItems.isEmpty {
                    let count = outcome.retryItems.count
                    Button {
                        store.retry()
                    } label: {
                        Label(count == 1 ? "Retry 1 Image" : "Retry \(count) Images", systemImage: "arrow.clockwise")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(EditorButtonStyle(selected: true))
                }
                HStack(spacing: 8) {
                    Button {
                        NSWorkspace.shared.activateFileViewerSelecting(outcome.written)
                    } label: {
                        Text("Show in Finder").frame(maxWidth: .infinity)
                    }
                    .buttonStyle(EditorButtonStyle(bordered: true))
                    .disabled(outcome.written.isEmpty)
                    Button {
                        store.editAgain()
                    } label: {
                        Text("Edit Batch").frame(maxWidth: .infinity)
                    }
                    .buttonStyle(EditorButtonStyle(bordered: true))
                    .help("Change the images or settings and resize again")
                }
            }
        }
    }

    private func startTitle(count: Int) -> String {
        switch count {
        case 0: "Resize Images"
        case 1: "Resize 1 Image"
        default: "Resize \(count) Images"
        }
    }

    private func summary(_ outcome: BatchOutcome) -> String {
        var parts = ["\(outcome.written.count) resized"]
        if outcome.failedCount > 0 { parts.append("\(outcome.failedCount) failed") }
        if outcome.cancelledCount > 0 { parts.append("\(outcome.cancelledCount) cancelled") }
        return parts.joined(separator: " · ")
    }

    private func caption(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 11))
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
    }
}
