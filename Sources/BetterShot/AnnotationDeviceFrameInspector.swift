//
//  AnnotationDeviceFrameInspector.swift
//  BetterShot
//

import SwiftUI

/// The Device Frame section (#8): None, iPhone, MacBook or Terminal around the
/// screenshot and, for the MacBook, the display's padding and whether it shows
/// the canvas background. Edits go through the editor model, so each choice is
/// one undo step and a Display Padding drag is one step.
struct AnnotationDeviceFrameSection: View {
    @Bindable var model: AnnotationEditorModel
    @Binding var isExpanded: Bool
    let onEditorAction: () -> Void

    var body: some View {
        InspectorDisclosureSection(
            title: "Device Frame",
            isExpanded: $isExpanded,
            accessory: {
                if model.backgroundSettings.deviceFrame.isVisible {
                    InspectorClearButton(help: "Remove device frame") {
                        onEditorAction()
                        var settings = model.backgroundSettings
                        settings.deviceFrame = .none
                        model.updateBackgroundSettings(settings)
                    }
                }
            },
            content: {
                AnnotationDeviceFrameInspector(
                    settings: Binding(get: { model.backgroundSettings }, set: { model.updateBackgroundSettings($0) }),
                    onEditorAction: onEditorAction,
                    onDisplayPaddingEditingChanged: { model.setDeviceFrameEditing($0) }
                )
            }
        )
    }
}

struct AnnotationDeviceFrameInspector: View {
    @Binding var settings: AnnotationBackgroundSettings
    let onEditorAction: () -> Void
    var onDisplayPaddingEditingChanged: (Bool) -> Void = { _ in }

    var body: some View {
        VStack(alignment: .leading, spacing: InspectorMetrics.rowSpacing) {
            InspectorSegmented(
                options: AnnotationDeviceFrame.allCases,
                isSelected: { $0 == settings.deviceFrame },
                onTap: { kind in
                    onEditorAction()
                    settings.deviceFrame = kind
                },
                label: { kind in
                    Text(kind.title)
                        .font(.system(size: 10.5, weight: .medium))
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                }
            )
            .accessibilityElement(children: .contain)
            .accessibilityLabel("Device frame")

            if settings.deviceFrame.isVisible, !settings.effectiveDeviceFrame.isVisible {
                Text("Fill canvases show no frame. Choose Fit to see it.")
                    .font(.inspectorLabel)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            if settings.deviceFrame == .macBook {
                displayControls
                    .disabled(!settings.effectiveDeviceFrame.isVisible)
            }
        }
    }

    private var displayControls: some View {
        VStack(alignment: .leading, spacing: InspectorMetrics.groupLabelSpacing) {
            InspectorGroupLabel("Display")

            VStack(alignment: .leading, spacing: InspectorMetrics.rowSpacing) {
                HStack(spacing: 8) {
                    Text("Use background in display")
                        .font(.inspectorLabel)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                    Spacer(minLength: 4)
                    Toggle("Use background in display", isOn: Binding(
                        get: { settings.deviceFrameDisplay.reusesBackground },
                        set: { value in
                            onEditorAction()
                            settings.deviceFrameDisplay.reusesBackground = value
                        }
                    ))
                    .labelsHidden()
                    .toggleStyle(.switch)
                    .controlSize(.mini)
                }
                .disabled(!settings.isEnabled)
                .help(settings.isEnabled
                      ? "Show the canvas background inside the display, around the screenshot"
                      : "Choose a background to show it inside the display")

                if !settings.isEnabled {
                    Text("Choose a background to show it in the display.")
                        .font(.inspectorLabel)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }

                InspectorSlider(
                    "Display Padding",
                    value: Binding(
                        get: { settings.deviceFrameDisplay.padding },
                        set: { settings.deviceFrameDisplay.padding = AnnotationDeviceFrameDisplay.clampedPadding($0) }
                    ),
                    range: AnnotationDeviceFrameDisplay.paddingRange,
                    format: .percent(),
                    onEditingChanged: onDisplayPaddingEditingChanged
                )
                .help("Room between the screenshot and the display's edge")
            }
        }
    }
}
