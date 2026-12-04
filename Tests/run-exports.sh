#!/bin/bash
# Run after make test. Custom builds can set BETTERSHOT_DERIVED_DATA.
set -euo pipefail
cd "$(dirname "$0")/.."
out="$(mktemp -d)"
program="ExportIntegration-$$"
trap 'rm -rf "$out"; defaults delete "$program" >/dev/null 2>&1 || true; rm -f "$HOME/Library/Preferences/$program.plist"' EXIT
arch="$(uname -m)"
configuration="${BETTERSHOT_BUILD_CONFIGURATION:-Debug}"
derived="${BETTERSHOT_DERIVED_DATA:-.build/tests}"
objects=()
for object in "$derived"/Build/Intermediates.noindex/BetterShot.build/"$configuration"/BetterShot.build/Objects-normal/"$arch"/*.o; do
    [[ "$object" == */BetterShotApp.o ]] || objects+=("$object")
done
if [[ "${BETTERSHOT_CHECK_SCROLL_CAPTURE:-0}" == "1" ]]; then
    swiftc -parse-as-library -module-cache-path .build/ExportCheckModules \
        -I "$derived/Build/Products/$configuration" Tests/ScrollCaptureIntegration.swift \
        "${objects[@]}" "$derived/Build/Products/$configuration/DockProgress.o" \
        -o "$out/ScrollCaptureIntegration"
    BETTERSHOT_TESTING=1 "$out/ScrollCaptureIntegration"
    exit 0
fi
if [[ "${BETTERSHOT_CHECK_WINDOW_CAPTURE:-0}" == "1" ]]; then
    swiftc -parse-as-library -module-cache-path .build/ExportCheckModules \
        -I "$derived/Build/Products/$configuration" Tests/WindowCaptureIntegration.swift \
        "${objects[@]}" "$derived/Build/Products/$configuration/DockProgress.o" \
        -o "$out/WindowCaptureIntegration"
    BETTERSHOT_TESTING=1 "$out/WindowCaptureIntegration"
    exit 0
fi
canvas_sizes() {
    swiftc -parse-as-library -module-cache-path .build/ExportCheckModules \
        -I "$derived/Build/Products/$configuration" Tests/CanvasSizeIntegration.swift \
        "${objects[@]}" "$derived/Build/Products/$configuration/DockProgress.o" \
        -o "$out/CanvasSizeIntegration"
    BETTERSHOT_TESTING=1 "$out/CanvasSizeIntegration"
}
if [[ "${BETTERSHOT_CHECK_CANVAS_SIZES:-0}" == "1" ]]; then
    canvas_sizes
    exit 0
fi
image_offsets() {
    swiftc -parse-as-library -module-cache-path .build/ExportCheckModules \
        -I "$derived/Build/Products/$configuration" Tests/ImageOffsetIntegration.swift \
        "${objects[@]}" "$derived/Build/Products/$configuration/DockProgress.o" \
        -o "$out/ImageOffsetIntegration"
    BETTERSHOT_TESTING=1 "$out/ImageOffsetIntegration"
}
if [[ "${BETTERSHOT_CHECK_IMAGE_OFFSET:-0}" == "1" ]]; then
    image_offsets
    exit 0
fi
shadows() {
    swiftc -parse-as-library -module-cache-path .build/ExportCheckModules \
        -I "$derived/Build/Products/$configuration" Tests/ShadowIntegration.swift \
        "${objects[@]}" "$derived/Build/Products/$configuration/DockProgress.o" \
        -o "$out/ShadowIntegration"
    BETTERSHOT_TESTING=1 "$out/ShadowIntegration"
}
if [[ "${BETTERSHOT_CHECK_SHADOW:-0}" == "1" ]]; then
    shadows
    exit 0
fi
background_noise() {
    swiftc -parse-as-library -module-cache-path .build/ExportCheckModules \
        -I "$derived/Build/Products/$configuration" Tests/BackgroundNoiseIntegration.swift \
        "${objects[@]}" "$derived/Build/Products/$configuration/DockProgress.o" \
        -o "$out/BackgroundNoiseIntegration"
    BETTERSHOT_TESTING=1 "$out/BackgroundNoiseIntegration"
}
if [[ "${BETTERSHOT_CHECK_NOISE:-0}" == "1" ]]; then
    background_noise
    exit 0
fi
device_frames() {
    swiftc -parse-as-library -module-cache-path .build/ExportCheckModules \
        -I "$derived/Build/Products/$configuration" Tests/DeviceFrameIntegration.swift \
        "${objects[@]}" "$derived/Build/Products/$configuration/DockProgress.o" \
        -o "$out/DeviceFrameIntegration"
    BETTERSHOT_TESTING=1 "$out/DeviceFrameIntegration"
}
if [[ "${BETTERSHOT_CHECK_DEVICE_FRAME:-0}" == "1" ]]; then
    device_frames
    exit 0
fi
device_frame_picker() {
    swiftc -parse-as-library -module-cache-path .build/ExportCheckModules \
        -I "$derived/Build/Products/$configuration" Tests/DeviceFramePickerIntegration.swift \
        "${objects[@]}" "$derived/Build/Products/$configuration/DockProgress.o" \
        -o "$out/DeviceFramePickerIntegration"
    BETTERSHOT_TESTING=1 "$out/DeviceFramePickerIntegration"
}
if [[ "${BETTERSHOT_CHECK_DEVICE_FRAME_PICKER:-0}" == "1" ]]; then
    device_frame_picker
    exit 0
fi
batch_resize() {
    swiftc -parse-as-library -module-cache-path .build/ExportCheckModules \
        -I "$derived/Build/Products/$configuration" Tests/BatchResizeIntegration.swift \
        "${objects[@]}" "$derived/Build/Products/$configuration/DockProgress.o" \
        -o "$out/BatchResizeIntegration"
    BETTERSHOT_TESTING=1 "$out/BatchResizeIntegration"
}
if [[ "${BETTERSHOT_CHECK_BATCH_RESIZE:-0}" == "1" ]]; then
    batch_resize
    exit 0
fi
batch_window() {
    swiftc -parse-as-library -module-cache-path .build/ExportCheckModules \
        -I "$derived/Build/Products/$configuration" Tests/BatchResizeWindowIntegration.swift \
        "${objects[@]}" "$derived/Build/Products/$configuration/DockProgress.o" \
        -o "$out/BatchResizeWindowIntegration"
    BETTERSHOT_TESTING=1 "$out/BatchResizeWindowIntegration"
}
if [[ "${BETTERSHOT_CHECK_BATCH_WINDOW:-0}" == "1" ]]; then
    batch_window
    exit 0
fi
image_comparison() {
    swiftc -parse-as-library -module-cache-path .build/ExportCheckModules \
        -I "$derived/Build/Products/$configuration" Tests/ImageComparisonIntegration.swift \
        Tests/ImageComparisonSourcesIntegration.swift "${objects[@]}" "$derived/Build/Products/$configuration/DockProgress.o" \
        -o "$out/ImageComparisonIntegration"
    BETTERSHOT_TESTING=1 "$out/ImageComparisonIntegration"
}
if [[ "${BETTERSHOT_CHECK_COMPARISON:-0}" == "1" ]]; then
    image_comparison
    exit 0
fi
if [[ "${BETTERSHOT_CHECK_EDITOR_SCENES:-0}" == "1" ]]; then
    swiftc -parse-as-library -module-cache-path .build/ExportCheckModules \
        -I "$derived/Build/Products/$configuration" Tests/EditorSceneIntegration.swift \
        "${objects[@]}" "$derived/Build/Products/$configuration/DockProgress.o" \
        -o "$out/EditorSceneIntegration"
    for editor in image video; do
        for automatic in 0 1; do
            BETTERSHOT_TESTING=1 "$out/EditorSceneIntegration" "$editor" "$automatic"
        done
    done
    exit 0
fi
swiftc -parse-as-library -module-name ExportIntegration -module-cache-path .build/ExportCheckModules \
    -I "$derived/Build/Products/$configuration" Tests/ExportIntegration.swift Tests/EditorUIIntegration.swift Tests/ImageTransformIntegration.swift Tests/Recording3DIntegration.swift \
    Tests/PreviewOverlayWaiting.swift \
    "${objects[@]}" "$derived/Build/Products/$configuration/DockProgress.o" \
    -o "$out/$program"
# The snapshots instantiate sharing UI; do not read the real R2 Keychain from this test binary.
BETTERSHOT_TESTING=1 "$out/$program"
canvas_sizes
image_offsets
shadows
background_noise
device_frames
device_frame_picker
batch_resize
batch_window
image_comparison
