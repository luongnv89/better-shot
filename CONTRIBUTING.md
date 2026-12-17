# Contributing to BetterShot

Thanks for helping improve BetterShot. Contributions can be code, documentation,
clear bug reports, or feedback on accessibility and everyday workflows.

This guide covers getting a development build running, finding the right code,
and validating a change. Read [AGENTS.md](AGENTS.md) before editing: it is the
shared source of truth for native UI, capture behavior, persistence, and agent
rules. [CLAUDE.md](CLAUDE.md) imports those same instructions. Our
[Code of Conduct](CODE_OF_CONDUCT.md) applies to project participation.

[Getting started](#getting-started) · [Code map](#code-map) ·
[Making a change](#making-a-change) · [Validation](#validation) ·
[Submitting changes](#submitting-changes)

## Before you start

Search [existing issues](https://github.com/KartikLabhshetwar/better-shot/issues)
for related work. Small fixes and documentation improvements can go straight to
a pull request. For a substantial feature or a change to an established workflow,
open an issue describing the problem and proposed behavior first.

A useful bug report includes:

- BetterShot version, macOS version, and Mac architecture.
- Steps to reproduce, expected behavior, and actual behavior.
- Relevant context, such as multiple displays, capture mode, or export settings.
- A screenshot, short recording, or error message when available, with private
  information removed.

## Getting started

### Requirements

- macOS 14 or later to run BetterShot. Microphone narration needs macOS 15, and
  narration subtitles and teleprompter speech tracking need macOS 26. Gate those
  APIs with `#available` and keep the macOS 14 fallbacks working.
- Xcode 26 or later, including its command-line tools. Open Xcode once to finish
  setup and select it under **Xcode > Settings > Locations > Command Line Tools**.
- [XcodeGen](https://github.com/yonaskolb/XcodeGen), available through Homebrew.

Check the active toolchain with `xcodebuild -version`. Apple's standalone Command
Line Tools installation does not replace the full Xcode app for this project.

### First build

Fork the repository on GitHub, then clone your fork (replace `YOUR_USERNAME`):

```bash
brew install xcodegen
git clone https://github.com/YOUR_USERNAME/better-shot.git
cd better-shot
git switch -c fix/describe-the-change
make release
open .build/Build/Products/Release/BetterShot.app
```

`make release` generates the Xcode project and produces an **unsigned Release
build**. It is the simplest build path for a fork and the one CI uses. No
maintainer signing identity or cloud credentials are needed to build or test.

### Working in Xcode

```bash
make generate
open BetterShot.xcodeproj
```

Choose your own signing team or **Sign to Run Locally** for interactive development.
Keep signing changes local. `make build` and `make run` inherit the signing settings
in [project.yml](project.yml), which reference the maintainer's identity.

Treat `project.yml` as the project configuration source. `make generate` regenerates
the project and syncs version/build values from [version.json](version.json), so
changes made only in the generated project may be overwritten.

The app uses Swift 5 language compatibility with main-actor default isolation and
approachable concurrency. Standalone checks compile in Swift 6 mode. Keep the
existing compiler settings unless changing them is the task itself.

### Everyday commands

Run these from the repository root:

| Command | Purpose |
| --- | --- |
| `make generate` | Sync version/build and regenerate the Xcode project |
| `make release` | Build unsigned Release, as CI does |
| `make build` | Build Debug with configured signing |
| `make run` | Build Debug, stop the running BetterShot process, and launch the new app |
| `make install` | Build Release, sign it with your certificate, and install it in `~/Applications` |
| `make test` | Build unsigned Debug and run standalone, editor, and export checks |
| `make test-build` | Clean and build unsigned Release |
| `make clean` | Remove build artifacts |
| `make version` | Print the version from `version.json` |

**Finish active captures and save your work before `make run`**: it terminates the
running app. `make lint` can display compiler diagnostics, but its recipe can
mask a failed build; use a real build or `make test` as the gate.

To use your own build every day, install it with `make install` instead of copying
the `make release` app. macOS ties Accessibility, Screen Recording, and other
permissions to the app's signature. `make release` is ad hoc signed, so its signature
changes with every build and global shortcuts stop working after each update.
`make install` signs with the Apple Development certificate in your keychain, replaces
the whole app, and reopens it if it was running. It asks BetterShot to quit first and
installs nothing if it stays open. Set `SIGN_IDENTITY` to choose another certificate
(keep using the same one) or `INSTALL_DIR` to install elsewhere.

## Code map

| Location | Start here for |
| --- | --- |
| [Sources/App/](Sources/App/) | App lifecycle, onboarding, and URL actions |
| [Sources/Capture/](Sources/Capture/) | Screenshot orchestration, selection, OCR, and color picking |
| [Sources/Preview/](Sources/Preview/) | Floating capture deck, private staging, and pinned images |
| [Sources/History/](Sources/History/) | Capture records, retention, and source/export path resolution |
| [Sources/Models/](Sources/Models/) | Preferences, capture models, backgrounds, and onboarding state |
| [Sources/Services/](Sources/Services/) | Shortcut catalog and dispatch, image framing, and updater |
| [Sources/Settings/](Sources/Settings/) | Native settings and preference bindings |
| [Sources/Sharing/](Sources/Sharing/) | R2 credentials, signed requests, uploads, and share manifests |
| [Sources/Views/](Sources/Views/) | Menu tray, onboarding views, shared surfaces, and status toasts |
| [Sources/BetterShot/](Sources/BetterShot/) | Image editor, recording, video studio, and rendering |
| [Resources/](Resources/) | App/menu icons, backgrounds, entitlements, and onboarding media |
| [Tests/](Tests/) | Standalone regression checks and integration programs |

Inside `Sources/BetterShot/`, look for `Anno*` and `Annotation*` files for image
editing, `Recording*` for video capture and editing, and `Teleprompter*` for the
script overlay.

## Making a change

Trace the user action through its callers, storage, preview, and export before
editing. Reuse existing helpers and native controls; fix shared behavior where
all affected callers meet. Keep unrelated cleanup out of the diff.

### Capture and saving

The screenshot path runs through `ShortcutService`, `CaptureOrchestrator`,
`ScreenCapture`, private staging/history, and the preview or image editor.
Scrolling Capture is the `.scrollCapture` action: the menu bar, capture bar,
shortcut, and `bettershot://capture/scroll` all reach it through
`CaptureOrchestrator.performCapture`. It selects an area with
`RegionSelectionOverlay` and uses `ScrollCaptureSessionPresenter` to Stop into
that same private preview flow or Cancel/Escape without staging a file.
`ScrollCaptureController` ports MacShot's engine: frames come from
`CGWindowListCreateImage` (loaded at runtime) for windows below the selection
outline, so BetterShot's panels never appear in them. Vision registration and
merging run off the main actor, and manual, automatic, and final captures are
serialized. The reference frame only advances when a strip is appended or the
page is unchanged, so scrolling back after a missed join recovers.
Every join redraws the overlap below the pinned header from the newer frame, and
Stop's final frame refreshes the page end even without further scrolling, so
content that fades in on scroll is captured settled. The live preview is
downscaled off the main actor.
`ScrollFrameAnalyzer` compares native pixel strides and channel layouts; never
assume captured rows are packed. Auto Scroll posts continuous pixel-unit scroll
events sized to the area, which mouse utilities such as Mac Mouse Fix pass
through unchanged; line events get reversed or smoothed. It pauses on app
changes and stops at page end, after repeated misses, or at the size limit. Run
`BETTERSHOT_CHECK_CAPTURE_UI=1 bash Tests/run-exports.sh` after a test build to
check stitching and the compact capture controls in both appearances.
Region screenshots use `RegionSelectionOverlay` with the previous area
(`AppPreferences.lastRegionRect`) preselected, so Return captures it again, then
reactivate the previously frontmost app before `screencapture -R` takes the shot.
`AppPreferences.preselectPreviousRegion`, exposed as Start with the last area
selected in Settings > Capture > Region, defaults on. Turning it off opens every
use of the selector empty, including scrolling and recording areas, and still
stores the chosen area for Capture Previous Region.
The selector overlays, the capture countdown, and the recording bar take their
window collection behavior from `CaptureOverlayWindowBehavior`, which includes
`.fullScreenAuxiliary` so they join an app's native full-screen Space; never use
`.fullScreenPrimary` there. Opening the selector or the capture bar never
calls `NSApp.activate`: with the Dock icon shown, activating BetterShot makes
macOS leave the full-screen Space for the desktop. The selector is a
non-activating `CaptureOverlayPanel` that still takes key focus, and the bar's
panel is non-activating too. Build the selector window with
`CaptureOverlayPanel.makeSelectorWindow`. `Tests/CaptureOverlayWindowBehaviorCheck.swift`
covers the values and that window, and fails if `RegionSelectionOverlay` stops using
it or if the selector or `RecordingBarPresenter.showPicker` calls `NSApp.activate`.
`ScreenCapturePermission.isReadyToCapture` runs before every screenshot except
the color picker, and before recording sources load. Once BetterShot has seen
Screen Recording access, a later launch that preflights as denied, as a login
item can before macOS applies the grant, offers a restart once instead of failing.
It never runs at launch.
OCR keeps macOS's native `/usr/sbin/screencapture -i` selector.
Region screenshots can instead use macOS's native selector via
`AppPreferences.nativeRegionSelector`, exposed as Use native macOS region selector
in Settings > Capture > Region. It defaults off. `ScreenCapture.captureRegion`
checks it first and reuses `interactiveShot(window: false, includeShadow: false)`
without activating BetterShot, so open menus and popovers remain available for
capture. It does not update the remembered rectangle; Capture Previous Region keeps
the last area chosen with BetterShot's selector. Scrolling and recording area
selection still use BetterShot's selector because they need the rectangle.
`AppPreferences.captureRegionOnRelease`, exposed as Capture as soon as I let go
in Settings > Capture > Region, chooses immediate capture on release or adjustment
before confirmation in BetterShot's selector, which preserves the remembered
rectangle on both paths. Native selection always captures on release, so the
control is disabled there.
`AppPreferences.freezeScreenDuringRegionCapture`, exposed as Freeze the screen
while selecting, snapshots every display with `FrozenScreenCapture` before the
selector appears. `RegionSelectionOverlay` shows each frame behind its selection
view, and `FrozenScreenFrame` crops the confirmed area from that frame at native
pixel size; never take a second shot after confirmation. It defaults off and
applies only to region screenshots using BetterShot's selector: the countdown runs
first, and native-selector, window, OCR, previous-region, scrolling, and recording
captures stay live. The setting is disabled while native selection is on, and
native mode must never snapshot displays.
`Tests/FrozenScreenFrameCheck.swift` covers crop origins, scales, and PNG pixels.
Window screenshots use `/usr/sbin/screencapture -i -w`, retaining cancellation,
shadow options, native pixel dimensions, and private PNG staging.
OCR and color results copy through `CaptureOrchestrator.completeTextCapture`;
empty OCR must not erase the clipboard.
Recording areas use BetterShot's adjustable AppKit selector.
`RecordingPickerControls` owns the compact `RecordingOptionsView`. Keep the 0.5.4 Display/Window/Area and Camera/Mic/Audio/Script strip in the floating bar.
Discard and Start Over, including their shortcuts, use
`RecordingBarPresenter.confirmRecordingAction` and a standalone `NSAlert.runModal()`.
Do not attach SwiftUI alerts or sheets to the transparent recording panel: its
oversized hosting area becomes an opaque backdrop. Cancel preserves the recording.
Run `BETTERSHOT_CHECK_CAPTURE_UI=1 bash Tests/run-exports.sh` after building for
focused light/dark capture layout checks without generating a video fixture.
Keep source selection separate from starting a recording, preserve permission checks
for camera/microphone, and keep screenshot and recording delays distinct.

Every screenshot starts in `DeckStaging`. Copy only updates the clipboard and
retains a private file for file-based paste targets. Edit, Pin, Share, and drag-out
retain working files internally. Only explicit Save/Export, capture-and-save,
or enabled automatic saving writes a deliverable to the configured folder.
Automatic screenshot saving defaults on for new installs. At launch, use
`OnboardingState.prepareForLaunch` before other preference migrations to identify
a new install, then `AfterCaptureActions.prepareForLaunch` to preserve upgrades'
explicit choices and previous unset/off behavior. Unfinished onboarding is not a
new install. Restore General defaults uses the new-install saving default.
Explicit Copy/Edit/Pin actions bypass automatic saving, and failed saves keep
the capture for retry. Keeping screenshot previews open protects only private staged files. Saved and
retained previews follow Hide After. The timer checks the live pointer and tool
focus while the panel is key; hover/focus callbacks must not cancel its task.

Image-editor Save commits to history and creates or atomically replaces the
associated export, even for an untouched image. Copy and Share do not update
that export. Export opens a save panel for a new destination.

A recording package's `exportPath` metadata names its save-folder file.
`RecordingDeliverable.save` replaces that file in its own format while it exists,
and otherwise writes a new file and records it. Video-editor Save re-renders it;
video-editor Export always writes a new file. `checkStudioSaveUpdatesSavedVideo`
in `Tests/ExportIntegration.swift` covers this against the production editor.

[ScreenshotFileNaming](Sources/BetterShot/ScreenshotFileNaming.swift) is the shared,
Foundation-only deliverable name renderer. Preserve sanitization and keep
previews from advancing counters. Recording package directory names identify
projects and must not change with the deliverable template.
`captureName` already removes the format extension; append the requested
extension without stripping another dotted suffix. Video saves stage the complete
copy/remux before replacing an export, and choose collision-free default names
after asynchronous conversion. Keep the naming and failed-save regressions in
`Tests/ExportIntegration.swift` against these production paths.

### Editing, rendering, and persistence

Image annotations use source-pixel coordinates. `AnnoShapeDrawing` is shared by
the canvas and export; `AnnotationImageTransform` handles full-resolution rotation
and reflection while retaining editable annotations and undo history. A
low-resolution preview must never become an export source.

Recording capture starts at `RecordingCaptureEntry` and `ScreenRecordingManager`.
Packages retain `screen.mov`, optional `camera.mov`, input/capture/edit metadata,
and a flattened deliverable. Source movies remain unchanged. Input capture is
limited to the supported pointer and shortcut events; never record plain typing.

`RecordingStudioLayout`, in
[RecordingStudioStyle.swift](Sources/BetterShot/RecordingStudioStyle.swift), supplies
shared screen/camera geometry. Preview, export, saved projects, undo, and render
cache invalidation must agree on camera layouts, crop, masks, cursor styling,
and effects. Camera frame ratio is independent of canvas ratio. Older projects
must retain compatible defaults and saved artwork, including legacy Hand cursors
and the `macOS` storage key for Arrow.

`ViewportTimeline.build` adapts Cap's `zoom_spring.rs`: magnification and a
travel-space center (0 is flush left/top, 1 flush right/bottom) use separate
springs, so every frame stays inside the source. The center pre-aims while
unzoomed, holds its last framing while zooming out, and Auto cues follow
fixed pointer regions (50% by 70% of the zoomed view) instead of raw samples.
Instant cues snap within 0.1 seconds of their boundaries. `checkZoomCamera`
in the export integration run covers these rules against production code.

The image editor's canvas comes from `AnnotationBackgroundLayout.make`, which the
canvas, zoom, settled scene preview, and export all use. An aspect ratio grows the
canvas around the native-size screenshot. A fixed size (`AnnotationCanvasSize`, with
the App Store table in `AnnotationCanvasSizePreset`) makes the canvas exactly that many
pixels (1 to 8192 per side) and resamples the card by the layout's `contentScale`: Fit
stays inside the padding, and Fill covers the canvas with the screenshot alone, ignores
padding, and drops the border (`screenshotBorderThickness` is 0) and corner rounding.
Custom Size rejects typed sides outside that range (`AnnotationCanvasSize.parse`) rather
than clamping them. `StoredBackground`
keeps it in the optional `canvasWidth`, `canvasHeight`, and `canvasScaling` fields, which
are omitted when no size is set, so older documents and their export cache keys are
unchanged. Saved background presets share `StoredBackground`, so a preset carries its
fixed size like its `aspectRatio`, and applying a preset saved without one clears it. [AnnotationCanvasSizeCheck.swift](Tests/AnnotationCanvasSizeCheck.swift) keeps
the earlier ratio layout as an oracle, and
[CanvasSizeIntegration.swift](Tests/CanvasSizeIntegration.swift) checks exported pixel
sizes through the production renderer.

Batch resize (`BatchResizeEngine`) renders several images at one fixed size through
`AnnotationRenderer.render` with only the chosen background
(`BatchResizeEngine.settings(background:)`: no padding, corners, or shadow), one image
at a time, as lossless PNGs. Each copy is named
`ScreenshotFileNaming.resizedFileName` (`shot-1280x800.png`) and made unique through
`uniqueURL` against existing files, earlier copies in the batch, and every source, so
a batch never overwrites a file or writes to a source. One result per image keeps a
failure from stopping the rest. [BatchResizeCheck.swift](Tests/BatchResizeCheck.swift)
covers names, collisions, and failures with a stand-in renderer, and
[BatchResizeIntegration.swift](Tests/BatchResizeIntegration.swift) checks the
production pixels.

The Batch Resize window (`BatchResizeWindowController`, opened from Batch Resize in the
menu bar or from the Media Gallery's Batch Resize toolbar button and context menu;
`open(sources:on:)` adds images, and while a batch runs they wait in the store's
`queued` list for the next draft; added after a batch finishes, they start a new draft of
their own) keeps one `BatchResizeStore` for the app session, so a
finished batch is still shown when the window reopens. The store holds a `BatchSession`:
`editing(BatchDraft)`, `running(BatchRun)`, or `finished(BatchOutcome)`, each with only
its own actions; Retry takes `BatchRetryItem`s, which only a finished batch makes, for its
failed and cancelled images, so a written copy is never rendered twice. Previews
(`BatchResizePreviewRenderer`) decode like the export, ignoring EXIF orientation, and
compose the same settings on a canvas scaled to fit 640 pixels. They are display-only:
Start always renders the original files. The engine runs off the main thread. Cancel, and
closing the window, set a lock-protected flag that the `isCancelled` closure of
`BatchResizeEngine.run(sources:target:background:outputDirectory:isCancelled:progress:)`
reads before each image, so the image in progress finishes and the rest fail with
`BatchResizeEngine.cancelledMessage`, which the window shows as Cancelled; any other
failure stays a failure. Size, background, and folder are not saved: the folder starts at
the screenshot folder and choosing another never changes that setting.
[BatchResizeSessionCheck.swift](Tests/BatchResizeSessionCheck.swift) covers the phases, and
[BatchResizeWindowIntegration.swift](Tests/BatchResizeWindowIntegration.swift) drives the
store and the production engine.

The image offset (`AnnotationBackgroundSettings.imageOffset`) moves the card after
alignment places it, inside the same layout. On each axis -1 reaches the left or top canvas
edge, +1 the right or bottom edge, 0 keeps the aligned position, and values between move in
proportion. The canvas size never changes, the card stays inside the canvas, and on a Fill
canvas the offset pans which part of the screenshot shows. It is
gated like alignment (`effectiveImageOffset` is zero under camera effects or without a
canvas), and a corner the alignment squares stays square only while the card still touches
that edge. `StoredBackground` keeps it in the optional `imageOffsetX`/`imageOffsetY` fields,
omitted at zero, so a preset carries its offset like its alignment. Offset, noise, and device
frame edits are the image editor's only undoable background settings: `AnnotationEditorHistory`
journals shape, image, offset, noise, and frame steps so undo walks them in order, and a slider
drag is one step.
[ImageOffsetCheck.swift](Tests/ImageOffsetCheck.swift) compares zero-offset layouts with
the alignment-only layout, and [ImageOffsetIntegration.swift](Tests/ImageOffsetIntegration.swift)
checks exported placement, previews, the sidecar, and undo order.

Manual shadow controls (`AnnotationBackgroundSettings.shadowAdjustments`) act on the
shadow a style resolves, in `AnnotationShadowStyle.layer(strength:referenceEdge:adjustments:)`,
the one resolver the exporter, the settled scene preview, and the live canvas backdrop share.
Blur multiplies the style's radius (0–300%) without changing its drop, Shadow X and Shadow Y
add an offset of up to ±25% of the card's shorter edge (+X right, +Y down, so offsets follow
the capture size), and opacity multiplies the style's alpha (0–200%). Core Graphics offsets
shadows in its y-up base space, so the exporter negates Y while SwiftUI uses it as is. The
identity values (100%, 0%, 0%, 100%) return the style's shadow unchanged, and
`StoredBackground` keeps them in the optional `shadowBlur`, `shadowOffsetX`,
`shadowOffsetY`, and `shadowOpacity` fields, omitted at identity, so older documents,
presets, and their export cache keys are unchanged; stored values clamp to the slider ranges.
Like the other background settings except the image offset, noise, and device frame, they are not
undo steps.
[ShadowControlsCheck.swift](Tests/ShadowControlsCheck.swift) compares identity layers with
the earlier formula, and [ShadowIntegration.swift](Tests/ShadowIntegration.swift) checks
shadow pixels in exports and both previews, and the sidecar keys.

Background noise (`AnnotationBackgroundSettings.noise`, 0–100%) is film grain over the fill,
drawn only when a background style is set and never over the screenshot. `AnnotationBackgroundNoise`
builds one grain tile per canvas proportion: square cells, 720 across the canvas's shorter edge
(the long edge capped at 4096 cells), each a uniform value from a hash of its column and row, so
the grain is deterministic and does not drift between renders. The exporter and the settled scene
preview draw it through `AnnotationBackgroundRenderer.drawFill`, and the live canvas stretches
the same tile over `AnnotationBackgroundStageFill`, so all three show the same grain at their own
scale; the amount is the tile's opacity, and 0 draws nothing. `StoredBackground` keeps it in the
optional `noise` field, omitted at zero, so older documents, presets, and their export cache keys
are unchanged; stored values clamp to 0–1. Noise edits are undo steps journaled with the image
offset, one per slider drag. [BackgroundNoiseCheck.swift](Tests/BackgroundNoiseCheck.swift) checks
the grid, cell statistics, the tile, and history order, and
[BackgroundNoiseIntegration.swift](Tests/BackgroundNoiseIntegration.swift) compares export,
settled-preview, and live-canvas grain, the sidecar, and undo.

Device frames (`AnnotationBackgroundSettings.deviceFrame`: iPhone, MacBook, or Terminal
window) are vector chrome around the screenshot, which keeps its native size and pixels: the
frame hugs it instead of cropping or resampling it into a fixed device shape.
`AnnotationDeviceFrameMetrics` sizes every part as a share of one length (the screenshot's
longer edge, capped at twice its shorter edge), never rounded, so a downscaled preview gets the
same frame in proportion. The layout grows the card by the frame's per-edge insets (rounded up to
whole pixels on ratio canvases, so the exporter can snap the screenshot to whole pixels wherever
the card sits, edge-stuck or offset included; exact on fixed canvases). A frame replaces the
border and the Corners radius (the frame owns the screen corners), and Fill draws no frame, as
it draws no border. `AnnotationDeviceFrameRenderer` draws the chrome in two layers, the body
under the screenshot and the iPhone's Dynamic Island over it (under annotations; on the left
edge for a landscape screenshot), in a
top-left-origin context: the exporter flips its bitmap into one and draws inside the camera
foreground, so the chrome tilts with the card, and the live canvas runs the same routine
through a SwiftUI `Canvas` (`AnnotationDeviceFrameViews.swift`). The card shadow is cast from
the frame's silhouette in both. `AnnotationRenderer`'s PNG cache key also adds the frame
name (nothing without a frame); with no frame every layout, render, and the PNG copy fast path
are unchanged.
[DeviceFrameCheck.swift](Tests/DeviceFrameCheck.swift) checks metrics, part placement,
exact scaling, 1x/3x rendering, and layouts, and
[DeviceFrameIntegration.swift](Tests/DeviceFrameIntegration.swift) checks exported pixels,
composition with background, padding, shadow, and camera, both previews, the editor canvas,
and the cache key.

The image editor's Device Frame section (`AnnotationDeviceFrameInspector.swift`) picks None,
iPhone, MacBook, or Terminal. The MacBook adds `AnnotationDeviceFrameDisplay`: Display Padding
(0–20% of the frame's unit length) opens room on every side of the screenshot inside the lid,
which `AnnotationDeviceFrameMetrics.display` adds to each inset, so layouts, whole-pixel
snapping, and both previews follow it and the screenshot never moves within its own pixels.
`AnnotationDeviceFrameGeometry.displayRect` is the lid's opening; the screenshot clip stays
concentric with it. The opening is the screen's black, or, with Use background in display and a
background set, the canvas fill fitted to the opening (`drawDisplayBackground`, the export's
`drawFill` run in a top-left context by both the exporter and the live `Canvas`). Padding 0 is
exactly the #7 frame. `StoredBackground` keeps the choice in the optional `deviceFrame`,
`displayPadding`, and `displayReusesBackground` fields, each omitted at its default; an unknown
frame loads as none and padding clamps. Presets carry the frame; MacBook options under another
frame never make a preset look edited. Every edit goes through
`AnnotationEditorModel.updateBackgroundSettings`, so a pick, the toggle, and the section's
clear button are one undo step each and a padding drag is one step.
[DeviceFramePickerCheck.swift](Tests/DeviceFramePickerCheck.swift) checks padded metrics,
geometry, layouts, and the journal, and
[DeviceFramePickerIntegration.swift](Tests/DeviceFramePickerIntegration.swift) checks exported
pixels, both previews, the sidecar, presets, and undo.

Two-image layouts (#9) put a second image beside (Side by Side) or below (Stacked) the
screenshot on one background. The types live in `AnnotationComparison.swift`:
`ComparisonGeometry` (orientation, split 20–80%, gap 0–20%, swapped) clamps in its only
initializer, which the inspector, undo, and decoding all go through, and changes only through
value-returning transitions; image 2 is `SecondImageState`, either a `StagedSecondImage` (the
file chosen in the editor, never written to History or the save folder) or a
`CommittedSecondImage`, the companion file `<file>.second.png` beside the History image (the
whole display name, as for the sidecar, so `Foo.png` and `Foo.jpg` never share one).
`ScreenshotHistoryStore.commitAnnotations` writes the companion (PNG bytes as they are, other
formats re-encoded as PNG) before anything else and is the only place a staged image becomes a
committed one, so a picked path never reaches the sidecar. `removeAnnotations`, `delete`, and
`MediaGalleryItem.localFiles` (History files only) remove it; a commit without a comparison
removes it too. The sidecar keeps the optional `comparison` key on `AnnotationDocument`
(omitted without one; version stays 2; nothing is added to `StoredBackground`, which presets and
Default Look share); a comparison without image 2 does not decode and is dropped on its own,
and a decoded companion name resolves only to its own display image's `<file>.second.png`.
`AnnotationBackgroundLayout.make(contentSize:settings:comparison:)`
(`AnnotationBackgroundLayout+Comparison.swift`) builds one composition card that the canvas pads,
aligns, and offsets like a single screenshot: along the split the slots follow the split ratio,
with the screenshot at its native size on ratio canvases (`imageRect` stays the screenshot's,
so annotations, crop, and hit-testing follow its slot under Swap), image 2 fills its slot's
length at its own aspect ratio, the gap is a share of the two slots' length, and both images
land on whole pixels, edges included, on ratio and fixed-size canvases alike (a scaled image keeps
its shape to within a pixel). A ratio canvas that would pass `comparisonPixelBudget` (the
largest fixed-size canvas, 8192 x 8192 pixels) or 16384 pixels on a side, as a 20% split beside
a large image 2 can, scales down as a whole (`contentScale` below 1), so the preview, the
settled preview, and the export keep one shape. Only image 2's aspect ratio matters, so its preview lays out like the file.
Swap reverses the slot order; the screenshot stays the base image. Switching orientation changes
geometry only. While a comparison is shown, `resolved(forComparison:)` hides the device frame
and turns Fill into Fit (the stored settings keep both); each photo gets its own border,
corners, and shadow (both shadows go down before either photo), the camera turns the pair as
one card, scene blur covers it, and Screenshot progressive blur stays on the screenshot. Image 2
is always read through `AnnotationSecondImageDecoder`, which applies its EXIF orientation, so its
size, the editor preview (either preview resolution), the export, and the companion file (stored
upright) agree on a phone photo. The
export (`AnnotationRenderer.render`) decodes image 2 at full resolution from its file and
`AnnotationBackgroundRenderer+Comparison.swift` draws it, the live canvas (`AnnotationCanvas+Comparison.swift`) and settled preview draw
the same layout scaled, and the PNG cache key adds the geometry and image 2's bytes (nothing
without a comparison). The Second Image section (`AnnotationComparisonInspector.swift`) holds
Side by Side, Stacked, Choose Image…, and Gallery… without image 2, and the orientation, Split
and Gap sliders, Swap, Replace…, the gallery button, and Remove with it; each change is one undo
step and a slider drag is one step. Image 2 sources (#10) all stage through
`AnnotationEditorModel+Comparison.swift`: Choose Image… and gallery picks read the file in
place; a drop on the section or the editor canvas (`secondImageDropDestination`, ignored while
cropping) takes the first image file and stages a private copy (`stableImageSnapshotURL`,
removed on load or close), so a temporary or moved file still saves. A drop that cannot be read
names the file in the section and in the canvas's inline error bar (`canvasErrorMessage`) and is
announced to VoiceOver, because the section may be closed or the inspector hidden. Side by Side and Stacked
call `startComparison`, which pre-fills image 2 from the newest screenshot in
`HistoryStore.records` other than the open capture (its display, base, raw, beautified, and
edited files and each one's `.second.png` companion are excluded, and the file must exist) in one
undo step; with no such capture it installs nothing and the section opens the file picker in
that orientation. Pre-fill never runs on section expansion. The gallery popover
(`AnnotationComparisonGalleryPicker.swift`) lists `MediaGalleryItem.collect` screenshots with
the same exclusions; the pure filtering lives in `ComparisonImageSources.swift`. Before a commit replaces or removes the
companion, `detachCommittedSecondImageSteps` points older undo steps at a private copy.
[ImageComparisonCheck.swift](Tests/ImageComparisonCheck.swift) checks clamping, decoding, the
sidecar rules, slot geometry, undo steps, and the image 2 source filters, and
[ImageComparisonIntegration.swift](Tests/ImageComparisonIntegration.swift) checks exported
pixels, both previews and the editor canvas, the cache key, frames and Fill, the companion
file's lifecycle, reopening, old sidecars, and undo;
[ImageComparisonSourcesIntegration.swift](Tests/ImageComparisonSourcesIntegration.swift) checks
pre-fill, gallery picks, and drops.

`GradientPreset.presets` in [BackgroundStyle.swift](Sources/Models/BackgroundStyle.swift)
is the palette source. General > Default Look initializes new media; editing a
saved project must not overwrite those defaults. No Background retains framing
settings for reuse. MP4 has no alpha channel, so uncovered areas render black.

### UI, shortcuts, and automation

Use the shared editor chrome, inspector components, and `InspectorSlider`; keep
both inspectors on the left. Preserve keyboard focus, text editing, accessible
action names, light/dark appearances, and reduced transparency/motion. The full
interaction requirements live in [AGENTS.md](AGENTS.md).

Media Gallery treats local availability and cloud links independently: a shared
item with a local source belongs in both locations. Preserve package-based
resolution when recording exports move or disappear, native table sorting,
single-click selection, double-click opening, and deletion confirmations.
Multi-select (#13) lives in `MediaGallerySelection` (Foundation-only, checked by
`Tests/MediaGallerySelectionCheck.swift`): in the icon view a plain click selects one
item, Command-click toggles, and Shift-click selects the visible range from the anchor.
Arrow keys move from the `lead` (the item last clicked or moved to) and select one item;
Shift-arrow arrives as a key press (`onKeyPress`, since `onMoveCommand` never sees it) and
selects the range from the anchor to the new lead. Each card's VoiceOver Add to Selection /
Remove from Selection action toggles it like a Command-click; while VoiceOver runs, focus
changes never select, so moving the VoiceOver cursor keeps a multi-selection. The list view's `Table` selects natively and opens rows through its primary action.
Batch Resize sends the selected screenshots with a local file (`batchResizeSource`) in
display order to `BatchResizeWindowController.open(sources:on:)`; videos and cloud-only
items are skipped.
Sizes and the list preview (#47) live in `MediaGalleryLayout` (Foundation-only, checked by
`Tests/MediaGalleryLayoutCheck.swift`). `MediaGalleryIconSize` sets each icon size's artwork,
decode size (320 px or more), and column count; the grid lays out that count and both arrow-key
handlers step by it, so never use an adaptive column there. `MediaGalleryPreviewLayout` puts the
preview beside the list only when whole default file names still fit (`MediaGalleryListColumns`) and
its image is at least `besideImageMinimum` (360 pt) wide, the widest the image below the list gets, so
widening the window never shrinks the preview. `MediaGalleryWindowSize` opens the window at 1240 × 740 pt,
the preview beside the list, shrunk to the screen's visible frame; the minimum stays 780 × 560 pt.
`MediaGalleryPreviewPane` follows `selection.single`, decodes off the main actor, and shows a
loaded image only for the item it belongs to. Its dimensions and duration are read from the
previewed file, since an edit or export can differ from the stored capture; the stored values
stand in only for items without a local file, and nothing is fetched from the cloud.
`MediaGallery` alone reads and writes the kept view and size (`AppPreferences`);
`MediaGalleryContent` takes them as arguments and reports changes through callbacks.
Gallery and Settings use resizable native navigation columns.

`ShortcutRecorderField` uses a native search-field bezel, focus ring, and inline
clear button. Recording suspends global shortcuts through the existing
`ShortcutService` recording guard, commits through `validationError`, and cancels
on focus/window loss. With `clearsOnDelete`, set for global-scope rows, unmodified
Delete clears; editor-scope rows record it (`imageDelete` and `videoDelete` default
to it), and modified Delete is always recordable.

[ShortcutCatalog.swift](Sources/Services/ShortcutCatalog.swift) defines action IDs,
groups, scopes, and defaults. Do not renumber persisted IDs. New actions start
unassigned; customized and disabled bindings must survive migration. Active
editor bindings take priority over matching global bindings without intercepting
normal text-field behavior.
`KeyLabel` owns layout-aware shortcut labels, special-key glyphs, VoiceOver names,
and the recording overlay's existing special-key style. Input-source changes
refresh labels without changing stored key codes. Number-row labels stay digits,
and printable keypad keys still pass through the recording modifier guard.

[CaptureURLAction.swift](Sources/App/CaptureURLAction.swift) parses the supported
`bettershot://` routes. The app delegate dispatches them. Preserve malformed-URL
rejection and the guard against starting a second recording session.

### 3D video shots

`Recording3DShot.swift` owns pose limits, perspective projection, presets, and the
sorted, binary-searched shot timeline. Times refer to the edited movie, as mask
ranges do; clip trims/speed changes clamp the effective track without deleting
authored shots. Missing `shots3D` fields mean no effect in legacy projects.
`RecordingStudioModel` handles undo, draft/save/discard, and render invalidation.
`Recording3DInspector` and `Recording3DLane` use the existing inspector controls.
The timeline’s **+ Add** menu creates Zoom and 3D Shot segments at the playhead.
Only allocate the cut-marker row when there are cuts; lane backgrounds, edit
content, and total height must use the same visibility rules.

The optional `Recording3DPose.camera` stores independent camera orbit, screen
fold, distance, vertical field of view, and camera-plane pan. Legacy poses omit
it and keep the previous projection. Preset selection writes both endpoints,
linear timing, and zero boundary transition; angles include a slow drift, with
Still available explicitly. Named scenes retain their relative shot durations.

`Recording3DTimeline.autoScene` shares Cap's scene pool, one-second minimum,
weighted boundaries, and nearby clip-cut snapping with named scenes. Short ranges
use a prefix of the scene; manually authored/legacy shots retain their 0.2-second
minimum. Clip boundaries come from cumulative edited durations, including speed.
`suggested3DScene` is transient: only `previewTimeline3D` reads it. Cancel restores
the playhead, Apply writes one undoable edit, and save/export never read suggestions.
Keep Looks, Camera, Depth Blur, Keyframes, and Timing expanded as separate cards. The
fixed section shortcuts above the inspector scroll to their section IDs; do not
hide granular controls behind an Edit menu. Screen fold and lens controls stay
visible with the other camera sliders. Animated-property buttons select the
existing keyframe editor, including its graph and numeric Bézier handles.
Start/End thumbnails select the pose being edited. `Recording3DOrbitPad` changes
only its tilt axes through the same model update and undo group as numeric entry;
disable the pad while either axis has keyframes. Keep exact sliders available
for keyboard and accessibility use. Preset/scene grids adapt to inspector width.

`Recording3DAnimation` stores optional focus settings and per-property keyframes.
Keyframe positions are fractions of a shot, so resizing preserves relative timing.
Tracks are normalized at edit/load time and binary-searched while rendering;
Bézier control points are bounded and inverted with a fixed iteration limit.
Format 8 keeps new fields optional for older projects; independent entry/exit
times fall back to the legacy shared transition. Reversing or flipping
shots also transforms their curves and focus settings.

For projects with 3D shots, `Recording3DPreview` reads AVPlayer video outputs and
uses `StudioFrameCompositor.composedImage` directly in a Metal view. Keep at most
two preview frames in flight and remove the outputs when the view disappears.
The preview player supplies already-masked pixels; the compositor must not apply
those masks a second time. Subtitles stay in SwiftUI, above the effect.

Preview and export share one perspective warp plus `Recording3DBlurRenderer`’s
Gaussian/three-ring disc kernels adapted from Cap. Kernels compile once, and blur
strength scales from
1080p, and the None/flat paths skip the extra passes. The screen, masks, pointer,
and camera share the transform. Keyboard captions stay sharp above blur, while
the background stays in canvas space
and participates in focus blur. Crop and mask editing keep the native flat player
so source-coordinate handles remain usable. No video pixels are read back to CPU.

The inverse warp clips rays behind the camera instead of pulling the camera back.
A transparent full-canvas input prevents texture-edge clamping from filling padded
areas with video. Zoom magnifies this whole plane and recenters its target, while
flat card/camera shadows fade with shot activity. Gaussian taps use bilinear pairs
with unchanged weights; the reference radius cap bounds the loop at 160 pixels.

`Tests/Fixtures/Cap3DReference.json` contains all 13 upstream presets and 248
geometry/zoom/transition cases generated by compiling Cap's actual `camera3d.rs`.
`Cap3DScenes.json` adds 138 auto/named scenes generated by executing the upstream
`three-d.ts`, covering short clips, minimum durations, weighted timing, cut
snapping, and all endpoint/blur values. Both fixtures use the same pinned commit.
Regenerate from a pinned Cap checkout with `python3 scripts/generate-cap-3d-reference.py /path/to/Cap`
(requires Bun and Rust only for regeneration). Normal tests consume the fixture
without network access or an upstream runtime. The GPU checks separately cover
ring positions/highlight gain, Gaussian impulse weights, horizon clipping,
transparent padding, shadow suppression, and whole-card zoom.

Adapted rendering code carries Cap's AGPLv3 attribution and license in
`Resources/Licenses/`, bundled with the application. Keep those notices and the
corresponding-source/build instructions with distributions; see the repository
`LICENSE`.

`make test` includes projection/normalization checks, model persistence/undo,
compact light/dark snapshots, production compositor checks, and encoded 30/60 fps
video checks. For focused checks after a build:

```bash
BETTERSHOT_CHECK_3D_ONLY=1 bash Tests/run-exports.sh
# With existing Screen Recording permission, capture displayed player windows:
BETTERSHOT_CHECK_3D_ONLY=1 BETTERSHOT_CHECK_3D_WINDOWS=1 bash Tests/run-exports.sh
# With optimized Release objects, measure warm 1080p/4K transform, Gaussian, and bokeh GPU frame times:
BETTERSHOT_DERIVED_DATA=.build BETTERSHOT_BUILD_CONFIGURATION=Release BETTERSHOT_CHECK_3D_ONLY=1 BETTERSHOT_BENCHMARK_3D=1 bash Tests/run-exports.sh
```

Offscreen snapshots do not validate live AVPlayer layers. The optional window
check plays and seeks the production editor in both appearances using fixture
media. It does not automate pointer dragging or keyboard entry in the controls.

## Validation

### Native changes

```bash
make test
```

This builds unsigned Debug in `.build/tests` with testability enabled, runs
[scripts/run-checks.sh](scripts/run-checks.sh), then
[Tests/run-exports.sh](Tests/run-exports.sh). The runners set
`BETTERSHOT_TESTING=1` so tests use isolated storage and do not access real R2
Keychain credentials. `Tests/run-exports.sh` names each run's program
`ExportIntegration-<pid>`, which gives its `UserDefaults.standard` a private
domain that the runner deletes afterwards, so overlapping runs in other worktrees
cannot rewrite its save folder or dismiss delay. `MediaGalleryPreviewIntegration-<pid>` works the same way. The separate test build directory keeps unsigned tests from replacing
a running signed dev app and invalidating its Screen Recording permission. Quit the dev
app before rebuilding its `.build` bundle. Always use the runners; never substitute production
credentials to make a test pass.

Keep the Mac unlocked and awake while the integration checks run: a locked or
sleeping console session stalls AppKit transitions and AVFoundation encoding.
`Tests/run-exports.sh` fails at once if the session is locked, holds a
`caffeinate` display assertion while it runs, prints each program's `TIME`,
and kills any check program that runs longer than `BETTERSHOT_CHECK_TIMEOUT`
seconds (default 600;
`ExportIntegration`, the slowest, takes about 80), saving a stack sample to `.build/check-hangs` and
failing with the session's lock state. Raise the limit on a slow machine. Inside
`ExportIntegration`, generating the source movie fails with the same lock state
when `AVAssetWriter` stops making progress.

For a logic regression, add a small check against production code. Standalone
checks are `Tests/*Check.swift`; an optional matching `.sources` file lists the
production files to compile. For example, [FileNamingCheck.sources](Tests/FileNamingCheck.sources)
points directly to the production filename renderer. Run the standalone suite
with `bash scripts/run-checks.sh`. It compiles each check for the `minimumOS` in
`version.json` and runs `scripts/check-sf-symbols.py`, which fails on any SF
Symbol name that is missing or newer than that minimum.

### Focused integration checks

After `make test` has produced Debug objects, these commands reuse them. Rebuild
with `make test` when production code changes.

| Area | Command |
| --- | --- |
| Live scroll capture, automatic page-end detection, and ordered pixels (requires existing Screen Recording and Accessibility permissions) | `BETTERSHOT_CHECK_SCROLL_CAPTURE=1 bash Tests/run-exports.sh` |
| Interactive native window selection, pixels, staging, preview, and Escape (requires existing Screen Recording permission) | `BETTERSHOT_CHECK_WINDOW_CAPTURE=1 bash Tests/run-exports.sh` |
| Screenshot Copy/Save and private storage | `BETTERSHOT_CHECK_SCREENSHOT_SAVING=1 bash Tests/run-exports.sh` |
| Fixed image canvas sizes, Fit/Fill, preview proportions, and older saved backgrounds | `BETTERSHOT_CHECK_CANVAS_SIZES=1 bash Tests/run-exports.sh` |
| Batch resize to App Store and custom sizes on a chosen background, per-image failures, output names, and untouched sources | `BETTERSHOT_CHECK_BATCH_RESIZE=1 bash Tests/run-exports.sh` |
| The Batch Resize window: adding and removing images, previews against the export, progress and per-image results, Retry, Cancel and closing during a run, queued images, and the unchanged screenshot folder (also writes window snapshots to `.build/batch-window-snapshots`) | `BETTERSHOT_CHECK_BATCH_WINDOW=1 bash Tests/run-exports.sh` |
| Image offset placement in exports and previews, saved offsets, and undo order (also writes inspector snapshots to `.build/image-offset-snapshots`) | `BETTERSHOT_CHECK_IMAGE_OFFSET=1 bash Tests/run-exports.sh` |
| Manual shadow blur, offset, and opacity in exports and previews, and saved adjustments (also writes inspector snapshots to `.build/shadow-snapshots`) | `BETTERSHOT_CHECK_SHADOW=1 bash Tests/run-exports.sh` |
| Background noise in exports and both previews, the saved amount, and undo order (also writes inspector snapshots to `.build/noise-snapshots`) | `BETTERSHOT_CHECK_NOISE=1 bash Tests/run-exports.sh` |
| Device frames in exports, both previews, and the editor canvas, with background, padding, shadow, and camera (also writes renders to `.build/device-frame-snapshots`) | `BETTERSHOT_CHECK_DEVICE_FRAME=1 bash Tests/run-exports.sh` |
| The device-frame picker: MacBook display padding and background in exports and both previews, the saved frame, presets, and undo order (also writes renders and inspector snapshots to `.build/device-frame-picker-snapshots`) | `BETTERSHOT_CHECK_DEVICE_FRAME_PICKER=1 bash Tests/run-exports.sh` |
| Two-image layouts: side by side and stacked placement, split, gap and swap in exports, both previews, and the editor canvas, the cache key, the companion file, the sidecar, undo order, and image 2 from recent captures, the gallery, and drops (also writes renders, inspector, and gallery picker snapshots to `.build/image-comparison-snapshots`) | `BETTERSHOT_CHECK_COMPARISON=1 bash Tests/run-exports.sh` |
| Video compositing and encoded exports | `BETTERSHOT_CHECK_VIDEO_EXPORTS=1 bash Tests/run-exports.sh` |
| Larger gallery items: icon sizes and columns, the list view's large preview of screenshots and videos, details from the previewed file, and the kept view and size (also writes snapshots to `.build/gallery-snapshots`) | `BETTERSHOT_CHECK_GALLERY=1 bash Tests/run-exports.sh` |
| Displayed Gallery and Settings windows | `BETTERSHOT_CHECK_LIBRARY_WINDOWS=1 bash Tests/run-exports.sh` |
| Editor focus, full screen, and tray handoff | `BETTERSHOT_CHECK_EDITOR_WINDOWS=1 bash Tests/run-exports.sh` |
| Actual SwiftUI editor scenes, automatic/manual full screen | `BETTERSHOT_CHECK_EDITOR_SCENES=1 bash Tests/run-exports.sh` |

The screenshot check uses the production post-capture path with fixture media;
it does not request capture permission. Video checks cover decoded colors,
masks, camera ratios, cached frames, 30/60 fps, audio, render invalidation, and
cancellation with GPU work in flight.

Editor snapshots are written to `.build/editor-snapshots/`. Review narrow and
wide layouts in both appearances. Displayed-window checks need a logged-in
desktop session; Gallery/Settings screenshots also need existing Screen Recording
permission. Editor-window checks can exercise fullscreen captures with existing
permission, but do not automate region selection or start microphone/camera
recordings.

Offscreen snapshots cannot prove live AVPlayer rendering, native toolbars,
global shortcuts, capture selection, or permissions. Test affected interactions
manually and state what remains unverified.

### Export performance

Build optimized objects, then run the synthetic export benchmark without another
build running alongside it:

```bash
make generate
xcodebuild -project BetterShot.xcodeproj -scheme BetterShot -configuration Release \
  -derivedDataPath .build CODE_SIGNING_ALLOWED=NO ENABLE_TESTABILITY=YES \
  SWIFT_COMPILATION_MODE=incremental build
BETTERSHOT_DERIVED_DATA=.build BETTERSHOT_BUILD_CONFIGURATION=Release BETTERSHOT_BENCHMARK=1 bash Tests/run-exports.sh
```

It measures two-minute 1080p clips with plain and heavy effects, including 60/30 fps
variants and upload preparation. It does not upload or read R2 credentials.
See [export-performance.md](docs/export-performance.md) for workloads, measurements,
and their limits.

### Local installer checks

Install `create-dmg` with `brew install create-dmg`, then run `make dmg` for an
unsigned local-test installer. Packaging needs a logged-in desktop session and
Finder automation permission.

To package an existing Release build and validate the result:

```bash
bash scripts/create-dmg.sh .build/Build/Products/Release/BetterShot.app release/BetterShot-installer-preview.dmg
bash Tests/check-dmg.sh release/BetterShot-installer-preview.dmg .build/Build/Products/Release/BetterShot.app
```

Check the background, bundled clover volume icon, icon positions after remounting,
and Applications link in both appearances.

## Submitting changes

External contributors should open a focused PR from a branch on their fork.
Maintainer tasks go directly to `main` unless a PR is explicitly requested.

Before submitting:

- Explain the concrete problem and resulting behavior; link the relevant issue.
- Run checks appropriate to the change: `make test` for native logic/rendering.
  For documentation-only edits,
  verify commands and links against the repository; no native rebuild is needed.
- Include screenshots for UI changes and name the appearances, window sizes,
  and interactions actually tested. Report failures or gaps honestly.
- Update user and contributor documentation when behavior or workflows change,
  and add a changelog entry when appropriate. Preserve historical entries and
  contributor credit.
- Review the diff for unrelated edits, personal signing identities, credentials,
  generated build output, and local configuration.

Use short, descriptive commit messages, such as
`fix: preserve cursor hotspot in Retina exports`. A PR description should let a
reviewer understand the problem, change, and validation without reading the
original conversation.

[CI](.github/workflows/build.yml) currently runs `make release` and checks that the
app exists. It does **not** run the full regression suite, so a green CI build
alone does not replace local validation.

[version.json](version.json) is the version source. Do not bump a version or
publish release binaries as part of a routine contribution. `make ship` is a
maintainer-only signed/notarized release workflow that depends on local release
tooling and credentials; it is not a development check. Releases require an
explicit maintainer request.

Contributions are licensed under the project's [BSD 3-Clause License](LICENSE).

### Onboarding and release notes

`OnboardingView` is a four-step native flow: Welcome, Permissions, Saving, and
Practice. Each `OnboardingStep` page has a hero, a large title, and its content above
one bottom bar with Skip or Back, progress dots, and Continue or Done. Permissions
asks only for screen capture and Accessibility through `OnboardingPermissionRow`
and `OnboardingPermissions`, the model behind Settings' `SettingsPermissionRow`;
recordings request the microphone and camera when they need them. Saving edits the
same folder and automatic-saving preferences as Settings › General. Practice watches
`CaptureOrchestrator.lastCaptureURL` and shows the first capture taken after it
appears. Every step change is saved through `OnboardingState.save(step:)`, so a
permission restart reopens setup on that step. Skip and Done finish through
`OnboardingWindowController.finish`, and closing the window also marks onboarding
seen. Pages change with a 0.2-second ease-out move, or a fade with Reduce Motion.
Settings › About › Take the Tour reopens the same flow. Run `make test` for the
onboarding checks.

`CHANGELOG.md` is bundled directly. Every `version.json` version must have a
`## [x.y.z]` entry. `ReleaseNotes` parses these entries and tracks dismissed versions
separately from onboarding completion; do not reset either marker on upgrades.
The launch flow presents pending setup first, otherwise unread release notes,
then honors the capture-bar startup preference. Offline notes include skipped
versions; Settings → About can reopen the notes or tour.

3D insertion hover and click share `Recording3DTimeline.insertionRange`. Keep the
ghost non-interactive and avoid project mutations/render-cache invalidation while
skimming. Tests cover placement boundaries, undo/persistence, and compact light/dark
snapshots of the ghost, onboarding steps, and release notes.

For window screenshot changes, also select a window and cancel with Escape in the
signed dev app. Standalone test executables use their terminal’s capture identity
and cannot establish that the installed app’s picker authorization works.
