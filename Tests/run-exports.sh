#!/bin/bash
# Run after make test. Custom builds can set BETTERSHOT_DERIVED_DATA.
set -euo pipefail
cd "$(dirname "$0")/.."
out="$(mktemp -d)"
program="ExportIntegration-$$"
gallery_program="MediaGalleryPreviewIntegration-$$"
check_pid=""
trap '[[ -z "$check_pid" ]] || kill -9 "$check_pid" >/dev/null 2>&1 || true; rm -rf "$out"; for domain in "$program" "$gallery_program"; do defaults delete "$domain" >/dev/null 2>&1 || true; rm -f "$HOME/Library/Preferences/$domain.plist"; done' EXIT
arch="$(uname -m)"
configuration="${BETTERSHOT_BUILD_CONFIGURATION:-Debug}"
derived="${BETTERSHOT_DERIVED_DATA:-.build/tests}"
# A locked or sleeping console session stalls AppKit transitions and AVFoundation
# encoding, which hung make test with no output (issue #26). Refuse to start
# locked, keep the display awake while the checks run, and kill any check
# program that outlives BETTERSHOT_CHECK_TIMEOUT seconds.
check_timeout="${BETTERSHOT_CHECK_TIMEOUT:-600}"
if [[ ! "$check_timeout" =~ ^[1-9][0-9]*$ ]]; then
    echo "FAIL BETTERSHOT_CHECK_TIMEOUT must be a whole number of seconds, got '$check_timeout'" >&2
    exit 1
fi
console_locked() {
    [[ "$(ioreg -n Root -d1 -a 2>/dev/null | plutil -extract IOConsoleLocked raw -o - - 2>/dev/null)" == "true" ]]
}
console_state() {
    if console_locked; then echo locked; else echo unlocked; fi
}
if console_locked; then
    echo "FAIL the console session is locked; integration checks stall while the Mac is locked. Unlock it and rerun." >&2
    exit 1
fi
caffeinate -d -i -w $$ >/dev/null &
# Runs one check program with BETTERSHOT_TESTING=1. On timeout it saves a stack
# sample to .build/check-hangs and fails instead of waiting forever.
run_check() {
    local name started status=0
    name="$(basename "$1")"
    started=$SECONDS
    BETTERSHOT_TESTING=1 "$@" &
    check_pid=$!
    while kill -0 "$check_pid" 2>/dev/null; do
        if (( SECONDS - started >= check_timeout )); then
            mkdir -p .build/check-hangs
            sample "$check_pid" 2 -file ".build/check-hangs/$name.txt" >/dev/null 2>&1 || true
            kill -9 "$check_pid" >/dev/null 2>&1 || true
            wait "$check_pid" 2>/dev/null || true
            check_pid=""
            echo "FAIL $name did not finish within ${check_timeout}s (console session $(console_state)); stack sample: .build/check-hangs/$name.txt. A locked or sleeping Mac stalls these checks: unlock it and rerun, or raise BETTERSHOT_CHECK_TIMEOUT on a slow machine." >&2
            exit 1
        fi
        sleep 0.5
    done
    wait "$check_pid" || status=$?
    check_pid=""
    echo "TIME $name: $((SECONDS - started))s"
    return "$status"
}
objects=()
for object in "$derived"/Build/Intermediates.noindex/BetterShot.build/"$configuration"/BetterShot.build/Objects-normal/"$arch"/*.o; do
    [[ "$object" == */BetterShotApp.o ]] || objects+=("$object")
done
if [[ "${BETTERSHOT_CHECK_SCROLL_CAPTURE:-0}" == "1" ]]; then
    swiftc -parse-as-library -module-cache-path .build/ExportCheckModules \
        -I "$derived/Build/Products/$configuration" Tests/ScrollCaptureIntegration.swift \
        "${objects[@]}" "$derived/Build/Products/$configuration/DockProgress.o" \
        -o "$out/ScrollCaptureIntegration"
    run_check "$out/ScrollCaptureIntegration"
    exit 0
fi
if [[ "${BETTERSHOT_CHECK_WINDOW_CAPTURE:-0}" == "1" ]]; then
    swiftc -parse-as-library -module-cache-path .build/ExportCheckModules \
        -I "$derived/Build/Products/$configuration" Tests/WindowCaptureIntegration.swift \
        "${objects[@]}" "$derived/Build/Products/$configuration/DockProgress.o" \
        -o "$out/WindowCaptureIntegration"
    run_check "$out/WindowCaptureIntegration"
    exit 0
fi
canvas_sizes() {
    swiftc -parse-as-library -module-cache-path .build/ExportCheckModules \
        -I "$derived/Build/Products/$configuration" Tests/CanvasSizeIntegration.swift \
        "${objects[@]}" "$derived/Build/Products/$configuration/DockProgress.o" \
        -o "$out/CanvasSizeIntegration"
    run_check "$out/CanvasSizeIntegration"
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
    run_check "$out/ImageOffsetIntegration"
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
    run_check "$out/ShadowIntegration"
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
    run_check "$out/BackgroundNoiseIntegration"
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
    run_check "$out/DeviceFrameIntegration"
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
    run_check "$out/DeviceFramePickerIntegration"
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
    run_check "$out/BatchResizeIntegration"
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
    run_check "$out/BatchResizeWindowIntegration"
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
    run_check "$out/ImageComparisonIntegration"
}
if [[ "${BETTERSHOT_CHECK_COMPARISON:-0}" == "1" ]]; then
    image_comparison
    exit 0
fi
# Its own program name gives the view and size it saves a private defaults domain, deleted on exit.
# It opens the whole gallery, so a private home keeps the user's real recordings out of it.
gallery_previews() {
    swiftc -parse-as-library -module-cache-path .build/ExportCheckModules \
        -I "$derived/Build/Products/$configuration" Tests/MediaGalleryPreviewIntegration.swift \
        Tests/MediaGalleryRendering.swift Tests/MovieWriting.swift \
        "${objects[@]}" "$derived/Build/Products/$configuration/DockProgress.o" \
        -o "$out/$gallery_program"
    mkdir -p "$out/home"
    CFFIXED_USER_HOME="$out/home" run_check "$out/$gallery_program"
}
if [[ "${BETTERSHOT_CHECK_GALLERY:-0}" == "1" ]]; then
    gallery_previews
    exit 0
fi
if [[ "${BETTERSHOT_CHECK_EDITOR_SCENES:-0}" == "1" ]]; then
    swiftc -parse-as-library -module-cache-path .build/ExportCheckModules \
        -I "$derived/Build/Products/$configuration" Tests/EditorSceneIntegration.swift \
        "${objects[@]}" "$derived/Build/Products/$configuration/DockProgress.o" \
        -o "$out/EditorSceneIntegration"
    for editor in image video; do
        for automatic in 0 1; do
            run_check "$out/EditorSceneIntegration" "$editor" "$automatic"
        done
    done
    exit 0
fi
swiftc -parse-as-library -module-name ExportIntegration -module-cache-path .build/ExportCheckModules \
    -I "$derived/Build/Products/$configuration" Tests/ExportIntegration.swift Tests/EditorUIIntegration.swift Tests/ImageTransformIntegration.swift Tests/Recording3DIntegration.swift \
    Tests/PreviewOverlayWaiting.swift Tests/MovieWriting.swift Tests/InMemoryDefaults.swift \
    "${objects[@]}" "$derived/Build/Products/$configuration/DockProgress.o" \
    -o "$out/$program"
# The snapshots instantiate sharing UI; do not read the real R2 Keychain from this test binary.
run_check "$out/$program"
canvas_sizes
image_offsets
shadows
background_noise
device_frames
device_frame_picker
batch_resize
batch_window
image_comparison
gallery_previews
