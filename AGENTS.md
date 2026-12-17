# BetterShot agent rules

BetterShot is a native macOS screenshot and screen-recording app (`Sources/`, SwiftUI + AppKit,
ScreenCaptureKit, AVFoundation). Preserve current UI and behavior unless the task asks to change it.

## Commands
- Regenerate the Xcode project after adding, moving, or deleting source files: `make generate`
  (`project.yml` is the source; `BetterShot.xcodeproj` is generated).
- Build like CI (unsigned Release): `make release`. `make build`/`make run` use the maintainer's
  signing, and `make run` kills the running app.
- Update the installed app (`~/Applications`) only with `make install`, and only when asked: it quits the
  running app. Copying a `make release` build there drops its macOS permissions and global shortcuts.
- Standalone checks only (~90 s): `bash scripts/run-checks.sh`
- Full suite (Debug build + standalone + editor/export checks): `make test`
- Focused integration checks after `make test`: `BETTERSHOT_CHECK_<AREA>=1 bash Tests/run-exports.sh`
  (areas and flags: CONTRIBUTING.md → Validation).
- Lint one file: `swiftlint lint --quiet --baseline swiftlint-baseline.json <file>`
- All commit hooks: `pre-commit run --all-files` (pre-push also runs `scripts/run-checks.sh`).
- New logic check: add `Tests/<Name>Check.swift` plus an optional `Tests/<Name>Check.sources` listing
  the production files it compiles; `scripts/run-checks.sh` picks it up.
- Before committing, follow `.agents/skills/verify/SKILL.md`

## Constraints
- Never: push to, open a PR against, or file an issue on upstream `KartikLabhshetwar/better-shot`.
  This clone is the fork `luongnv89/better-shot`; pass `--repo luongnv89/better-shot` to `gh` writes.
- Never: edit `BetterShot.xcodeproj` by hand, or change toolchain settings in `project.yml` (Swift 5
  mode, main-actor default isolation, approachable concurrency) as a side effect.
- Never: commit signing identities or credentials, log credentials, touch real R2 credentials in tests,
  or weaken release signing. Tests run with `BETTERSHOT_TESTING=1` through the provided runners.
- Never: publish releases or binaries (`make ship`), bump `version.json`, or remove installed apps or
  user data unless asked.
- Never: bypass hooks (`--no-verify`) or add to `swiftlint-baseline.json`/`.gitleaksignore` to pass a check.
- Ask first: new dependencies, changes to persisted formats or IDs, deleting user-visible features.
- Maintainer tasks push to `main` directly; open a PR only when asked.

## Platform
- Deployment target macOS 14.0 (`minimumOS` in `version.json`). Gate macOS 15/26 APIs with
  `#available` and keep a working macOS 14 fallback. SF Symbols must exist on macOS 14
  (`scripts/check-sf-symbols.py` enforces it).
- Check Screen Recording access at capture time through `ScreenCapturePermission`, never at launch.
- Plain typing is never recorded; don't expand input capture for cursor or keystroke features.

## UI rules
- Identity: `AppIcon` (app) and `MenuBarIcon` (menu tray) clover assets. Controls use SF Symbols only;
  no third-party icon packs. Cloud sharing is always `icloud.and.arrow.up`.
- Reuse `EditorChrome`, `EditorButtonStyle`, `studioGlass`, `studioEffectCard`, `InspectorMetrics`,
  and existing inspector components. Use `InspectorSlider` for every slider (hide the TextField label
  in Forms); keep keyboard input, units, bounds, precision, and undo grouping.
- Both editors keep the inspector on the left. Image tools live in one toolbar; never duplicate tool,
  aspect-ratio, or redaction controls in the sidebar. Video inspector tabs: Background, Cursor, Camera,
  Effects, Zoom & Clips; effect cards stay expanded with no outer chevrons.
- Keep classic frosted chrome, light and dark appearances, Reduce Transparency, and Reduce Motion.
  In dark mode effect cards are lighter grey than the sidebar. No Liquid Glass redesigns.
- Hide scroll indicators in both editors but keep scrolling; nothing may clip in narrow windows.
- One shared capture bar using `BarMetrics` (capture 64 pt, recording 38 pt). The recording row is
  Stop/timer, Pause, Restart, Discard.
- No new animation unless asked; if asked: opacity/transform, ease-out, ≤200 ms, no perpetual motion,
  never animate large blur surfaces.
- Icon-only actions need accessible names (tooltips are not enough). Destructive actions use the
  existing native alerts; recoverable errors appear beside the action with a retry.
- Export/share progress uses `TransferStatusCard` inside `TransferToast` (separate top-of-screen panel
  on the editor's display), with Copy/Open/Reveal/Retry.

## Interaction rules
- A second click on an active image tool returns to Select. Blur/Pixelate toggle out of mask editing
  on a second click. A second click on video Crop cancels the uncommitted crop, keeping the applied one.
- Video mask scope: Crop Only (selected rectangle) or Full Frame (whole source); preview, export, and
  project persistence agree.
- Scissors starts unselected, then stays active across cuts until clicked again or S is pressed. Keep
  cut badges below the filmstrip, removed-duration labels, and source hover previews.
- Shortcut defaults: ⌘⇧4 region, ⌘⇧3 fullscreen, ⌘⇧2 capture bar (always), ⌘⇧5 recording options,
  ⌘⇧O OCR, ⌘⇧C color picker, ⌘⇧1 previous region. `ShortcutService`/`ShortcutCatalog` are the source
  for labels; never renumber persisted IDs; migrations keep customized and disabled bindings.

## Capture and saving
- Region screenshots use BetterShot's AppKit selector by default; the native-selector setting routes
  through `screencapture -i`, never updates the remembered rectangle, and disables "capture on release"
  and "freeze screen". Window screenshots and OCR use macOS's native selectors. Recording areas use the
  AppKit selector; never call it Apple's recording picker. Details: CONTRIBUTING.md → Capture and saving.
- Preserve capture-window exclusion, display/coordinate conversion, cancellation, and focus restore.
  Never start a recording after cancellation.
- Keep untouched capture pixels, integer-pixel framing, and lossless PNG. A low-resolution preview is
  never the source for save, copy, or export.
- Every screenshot stages privately (`DeckStaging`). Only explicit Save/Export, capture-and-save, or
  enabled automatic saving writes to the save folder; Copy/Edit/Pin bypass automatic saving. Failed
  saves stay for retry. Editor Save works on untouched screenshots.
- `ScreenshotFileNaming` is the only deliverable-name source: pure, Foundation-only, sanitized.
  Recording package directory names are project identity; never rename them.

## Recording, rendering, persistence
- Preview, export, saved projects, undo, and render-cache invalidation must agree on camera layouts,
  crop, masks, cursor styling, 3D shots, and effects. Geometry comes from `RecordingStudioLayout`.
- Camera frame ratio is independent of canvas ratio; legacy projects default to 1:1 and the Bubble
  layout. Keep the `macOS` storage key for the Arrow cursor and render legacy Hand with
  `NSCursor.pointingHand`. Never regenerate cursor PNGs per frame.
- Old projects must keep decoding: add optional fields, never repurpose stored ones. Use existing
  history/project resolvers and atomic writes; keep raw captures, source movies, masks, and undo.
- Backgrounds: `GradientPreset.presets` in `Sources/Models/BackgroundStyle.swift` is the only palette;
  reuse its drawing everywhere. General > Default Look seeds new images and videos; project edits never
  overwrite it.
- Code adapted from Cap keeps its AGPLv3 notices in `Resources/Licenses/`.

## Done when
- `make test` passes for native logic or rendering changes; `bash scripts/run-checks.sh` at minimum
  otherwise. `pre-commit run --all-files` passes.
- UI changes were checked in light and dark appearances and a narrow window. Report what offscreen
  snapshots cannot prove (live AVPlayer, native toolbars, global shortcuts, permissions, interactive capture).
- README and CONTRIBUTING.md are updated when behavior or workflows change. `CHANGELOG.md` is bundled
  and parsed by `ReleaseNotes`; preserve historical entries and contributor credit.

## Read when needed
- Architecture, code map, per-area design notes, focused checks: `CONTRIBUTING.md`
- Export benchmarks: `docs/export-performance.md`; onboarding flow: `docs/onboarding.md`

## Token Efficiency
- Never re-read files you just wrote or edited. You know the contents.
- Never re-run commands to "verify" unless the outcome was uncertain.
- Don't echo back large blocks of code or file contents unless asked.
- Batch related edits into single operations. Don't make 5 edits when 1 handles it.
- Report results and blockers plainly.
- If a task needs 1 tool call, don't use 3.
