//
//  AnnotationCanvasSizeMenu.swift
//  BetterShot
//

import SwiftUI

/// Image editor toolbar control for the canvas: an aspect ratio that grows
/// around the screenshot, an App Store size, or a custom pixel size, plus how
/// the screenshot fits a fixed size. Picking a ratio clears the fixed size.
struct AnnotationCanvasSizeMenu: View {
    @Binding var settings: AnnotationBackgroundSettings
    let onEditorAction: () -> Void
    @State private var isCustomSizePresented = false
    @State private var draftWidth = ""
    @State private var draftHeight = ""

    var body: some View {
        Menu {
            Section("Aspect Ratio") {
                Picker("Aspect Ratio", selection: ratioSelection) {
                    ForEach(AnnotationBackgroundAspectRatio.allCases) { ratio in
                        Text(ratio.title).tag(Optional(ratio))
                    }
                }
                .pickerStyle(.inline)
                .labelsHidden()
            }

            ForEach(AnnotationCanvasSizePreset.Platform.allCases, id: \.self) { platform in
                Section(platform.title) {
                    Picker(platform.title, selection: presetSelection) {
                        ForEach(AnnotationCanvasSizePreset.presets(for: platform)) { preset in
                            Text(preset.title).tag(Optional(preset))
                        }
                    }
                    .pickerStyle(.inline)
                    .labelsHidden()
                }
            }

            Section {
                Button(isCustomSize ? "Custom Size (\(title))…" : "Custom Size…", action: presentCustomSize)
            }

            Section("Fixed Size Scaling") {
                Picker("Fixed Size Scaling", selection: scalingSelection) {
                    ForEach(AnnotationCanvasScaling.allCases) { scaling in
                        Text(scaling.title).tag(scaling)
                    }
                }
                .pickerStyle(.inline)
                .labelsHidden()
                .disabled(settings.fixedCanvasSize == nil)
            }
        } label: {
            Label(title, systemImage: "aspectratio")
        }
        .accessibilityValue(accessibilityValue)
        .popover(isPresented: $isCustomSizePresented, arrowEdge: .bottom) {
            customSizeEditor
        }
    }

    private var title: String {
        settings.fixedCanvasSize?.title ?? settings.aspectRatio.title
    }

    private var accessibilityValue: String {
        guard let size = settings.fixedCanvasSize else { return settings.aspectRatio.title }
        return "\(size.width) by \(size.height) pixels, \(size.scaling.title)"
    }

    private var isCustomSize: Bool {
        settings.fixedCanvasSize.map { $0.preset == nil } ?? false
    }

    private var ratioSelection: Binding<AnnotationBackgroundAspectRatio?> {
        Binding(
            get: { settings.fixedCanvasSize == nil ? settings.aspectRatio : nil },
            set: { ratio in
                guard let ratio else { return }
                onEditorAction()
                settings.fixedCanvasSize = nil
                settings.aspectRatio = ratio
            }
        )
    }

    private var presetSelection: Binding<AnnotationCanvasSizePreset?> {
        Binding(
            get: { settings.fixedCanvasSize?.preset },
            set: { preset in
                guard let preset else { return }
                applySize(width: preset.width, height: preset.height)
            }
        )
    }

    private var scalingSelection: Binding<AnnotationCanvasScaling> {
        Binding(
            get: { settings.fixedCanvasSize?.scaling ?? .fit },
            set: { scaling in
                onEditorAction()
                settings.fixedCanvasSize?.scaling = scaling
            }
        )
    }

    /// Keeps the chosen Fit/Fill when switching between fixed sizes.
    private func applySize(width: Int, height: Int) {
        onEditorAction()
        settings.fixedCanvasSize = AnnotationCanvasSize(
            width: width,
            height: height,
            scaling: settings.fixedCanvasSize?.scaling ?? .fit
        )
    }

    private func presentCustomSize() {
        onEditorAction()
        let current = settings.fixedCanvasSize ?? AnnotationCanvasSizePreset.mac1280x800.size
        draftWidth = String(current.width)
        draftHeight = String(current.height)
        isCustomSizePresented = true
    }

    private var draftEntry: Result<AnnotationCanvasSize, AnnotationCanvasSize.EntryError> {
        AnnotationCanvasSize.parse(width: draftWidth, height: draftHeight)
    }

    private var draftProblem: String? {
        guard case .failure(let error) = draftEntry else { return nil }
        return error.message
    }

    /// Return reaches this even while Apply is disabled, so it checks the entry itself.
    private func applyCustomSize() {
        guard case .success(let size) = draftEntry else { return }
        applySize(width: size.width, height: size.height)
        isCustomSizePresented = false
    }

    private var customSizeEditor: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Custom Size")
                    .font(.system(size: 14, weight: .semibold))

                Text(
                    "Export at exactly this size, \(AnnotationCanvasSize.pixelRange.lowerBound) to "
                        + "\(AnnotationCanvasSize.pixelRange.upperBound) pixels per side."
                )
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            HStack(spacing: 6) {
                dimensionField("Width", text: $draftWidth)
                Text("×").foregroundStyle(.secondary)
                dimensionField("Height", text: $draftHeight)
                Text("px").foregroundStyle(.secondary)
            }

            if let draftProblem {
                Label(draftProblem, systemImage: "exclamationmark.triangle.fill")
                    .font(.system(size: 11))
                    .foregroundStyle(.red)
                    .fixedSize(horizontal: false, vertical: true)
            }

            HStack {
                Spacer()
                Button("Cancel") { isCustomSizePresented = false }
                    .keyboardShortcut(.cancelAction)
                Button("Apply", action: applyCustomSize)
                    .keyboardShortcut(.defaultAction)
                    .disabled(draftProblem != nil)
            }
        }
        .padding(16)
        .frame(width: 260)
    }

    private func dimensionField(_ label: String, text: Binding<String>) -> some View {
        TextField(label, text: text)
            .textFieldStyle(.roundedBorder)
            .multilineTextAlignment(.trailing)
            .frame(width: 72)
            .accessibilityLabel("\(label) in pixels")
            .onSubmit(applyCustomSize)
            .onChange(of: text.wrappedValue) { _, newValue in
                // Whole pixels only; five digits is enough to reach the 8192 bound.
                let digits = String(newValue.filter { $0.isASCII && $0.isNumber }.prefix(5))
                if digits != newValue {
                    text.wrappedValue = digits
                }
            }
    }
}
