# Feature map: BetterShot

Rubric for `.claude/skills/verify/SKILL.md`. Keep this file identical to its copy in `.agents/skills/verify/`.
Base: 580abf99bedf8370cdb1d33963d5226d0902e192 · App type: native macOS desktop app (driven offscreen through the standalone checks)

The grader in SKILL.md reads the **Rows** table: F1 is graded by its own rule; for F2–F26 and F31 the first backticked
string in *Expected result* must appear verbatim (`grep -F`) in `$RUN_DIR/checks.log`. `scripts/run-checks.sh`
prints `PASS {Name}: {last output line}` only when that check exits 0 (scripts/run-checks.sh:21-22), and the
expected text is each check's own final `print`. Where the final line holds run-dependent numbers, only its
stable prefix is graded.

## Rows

| ID | Feature | How to reach | Action | Expected result | Mutates | Source |
|---|---|---|---|---|---|---|
| F1 | Standalone suite builds and runs | `bash scripts/run-checks.sh` | run once, output to `$RUN_DIR/checks.log` | exit 0, no line starting `FAIL`, one `PASS` line per `Tests/*Check.swift` plus `SFSymbolsCheck` | no (temp dirs under `BETTERSHOT_TESTING=1`) | AGENTS.md:11, .github/workflows/ci.yml:41-42, scripts/run-checks.sh:7-39 |
| F2 | Region selection geometry | `RegionGeometryCheck` in the suite | read its line in `checks.log` | `PASS RegionGeometryCheck: RegionGeometryCheck passed` | no | Tests/RegionGeometryCheck.swift:29, README.md:89 |
| F3 | Freeze screen while selecting, lossless crop | `FrozenScreenFrameCheck` | read its line | `PASS FrozenScreenFrameCheck: FrozenScreenFrameCheck passed: display origins, 1x/2x crops, orientation, bounds, and lossless PNG pixels` | no | Tests/FrozenScreenFrameCheck.swift:54 |
| F4 | Native window/OCR selectors via screencapture | `ScreencaptureRunnerCheck` | read its line | `PASS ScreencaptureRunnerCheck: ScreencaptureRunnerCheck passed` | no | Tests/ScreencaptureRunnerCheck.swift:58 |
| F5 | Private staging of every screenshot | `DeckStagingCheck` | read its line | `PASS DeckStagingCheck: DeckStagingCheck passed` | no | Tests/DeckStagingCheck.swift:69, AGENTS.md (Capture and saving) |
| F6 | Copy to clipboard | `ClipboardImageCheck` | read its line | `PASS ClipboardImageCheck: ClipboardImageCheck: PNG/JPEG bytes kept, TIFF to PNG, file references, fallbacks, and write failures verified` | no | Tests/ClipboardImageCheck.swift:89, README.md:91 |
| F7 | Saved file names | `FileNamingCheck` | read its line | `PASS FileNamingCheck: file naming: 11 groups checked` | no | Tests/FileNamingCheck.swift:24 |
| F8 | Export formats | `ExportFormatCheck` | read its line | `PASS ExportFormatCheck: export format: ` | no | Tests/ExportFormatCheck.swift:22 |
| F9 | `bettershot://` routes; malformed URLs rejected (error path) | `CaptureURLActionCheck` | read its line | `PASS CaptureURLActionCheck: CaptureURLActionCheck: URL routes and malformed URL rejection verified` | no | Tests/CaptureURLActionCheck.swift:17-19, README.md:143-158 |
| F10 | Shortcut key labels | `KeyLabelCheck` | read its line | `PASS KeyLabelCheck: special keys, F1–F20, keypad privacy, recording style, VoiceOver, and US/German/Dvorak/French layouts` | no | Tests/KeyLabelCheck.swift:61, README.md:92-100 |
| F11 | Shortcut recorder in Settings > Shortcuts | `ShortcutRecorderFieldCheck` | read its line | `PASS ShortcutRecorderFieldCheck: native bezel/clear, modifier echo, commit, Escape, global-only Delete clearing, repeat, balanced lifecycle, and focus/window cancellation` | no | Tests/ShortcutRecorderFieldCheck.swift:103 |
| F12 | Image editor annotations | `AnnotationCommitCheck` | read its line | `PASS AnnotationCommitCheck: AnnotationCommitCheck: all assertions passed` | no | Tests/AnnotationCommitCheck.swift:97 |
| F13 | Smart redaction | `SmartRedactionCheck` | read its line | `PASS SmartRedactionCheck: SmartRedactionCheck: all assertions passed` | no | Tests/SmartRedactionCheck.swift:43 |
| F14 | Image offset | `ImageOffsetCheck` | read its line | `PASS ImageOffsetCheck: image offset: ` | no | Tests/ImageOffsetCheck.swift:32-33 |
| F15 | Device frames | `DeviceFrameCheck` | read its line | `PASS DeviceFrameCheck: device frames: 3 kinds x 2000 sizes keep proportional insets and 1:1 screens, parts stay inside, geometry scales exactly, chrome matches at 1x and 3x, layouts grow by the insets, no frame unchanged` | no | Tests/DeviceFrameCheck.swift:35-36 |
| F16 | Two-image comparison | `ImageComparisonCheck` | read its line | `PASS ImageComparisonCheck: image comparison: clamping, sidecar rules, ` | no | Tests/ImageComparisonCheck.swift:51-52 |
| F17 | Batch resize | `BatchResizeCheck` | read its line | `PASS BatchResizeCheck: batch resize: ordered results, failure isolation, names, collisions, sources untouched, folder errors` | no | Tests/BatchResizeCheck.swift:23 |
| F18 | Gallery multi-select | `MediaGallerySelectionCheck` | read its line | `PASS MediaGallerySelectionCheck: gallery selection: single click, command toggle, shift range, shift-arrow extend, filter keep, batch sources in order` | no | Tests/MediaGallerySelectionCheck.swift:18-19 |
| F19 | OCR text scan (timings not graded) | `TextRecognitionCheck` | read its line | `PASS TextRecognitionCheck: TextRecognitionCheck: Latin, CJK, Cyrillic, barcode, blank, and missing files; first scan ` | no | Tests/TextRecognitionCheck.swift:71 |
| F20 | Recording save | `RecordingSaveCheck` | read its line | `PASS RecordingSaveCheck: RecordingSaveCheck: flattened output, concurrent saves, failure retry, in-place resave, template naming, one name per recording, and source preservation verified` | no | Tests/RecordingSaveCheck.swift:141 |
| F21 | Video crop | `StudioCropCheck` | read its line | `PASS StudioCropCheck: StudioCropCheck passed: sanitize, cropped size, point remap, anchor clamp, expanded rect` | no | Tests/StudioCropCheck.swift:45 |
| F22 | Video mask | `StudioMaskCheck` | read its line | `PASS StudioMaskCheck: StudioMaskCheck passed` | no | Tests/StudioMaskCheck.swift:50 |
| F23 | Share links (offline, Keychain blocked) | `ShareLinkCheck` | read its line | `PASS ShareLinkCheck: ShareLinkCheck: all assertions passed` | no | Tests/ShareLinkCheck.swift:146 |
| F24 | Onboarding first run | `OnboardingStateCheck` | read its line | `PASS OnboardingStateCheck: Onboarding: first-run-only, existing-user migration, step resume, dismissal, preference preservation, and downgrade checks passed` | no | Tests/OnboardingStateCheck.swift:40 |
| F25 | Updater trust | `UpdaterTrustCheck` | read its line | `PASS UpdaterTrustCheck: UpdaterTrustCheck: release URLs pinned to this repo, and only this team's signature installs` | no | Tests/UpdaterTrustCheck.swift:43 |
| F26 | SF Symbols exist on macOS 14 | `SFSymbolsCheck` (scripts/check-sf-symbols.py) | read its line | `PASS SFSymbolsCheck: ` | no | scripts/run-checks.sh:30-31, AGENTS.md (Platform) |
| F31 | Gallery icon sizes and list preview | `MediaGalleryLayoutCheck` | read its line | `PASS MediaGalleryLayoutCheck: gallery layout: stored choices, columns per icon size, decode sizes, preview beside or below, details of similar captures` | no | Tests/MediaGalleryLayoutCheck.swift:16-17, README.md:67-70 |

## Full (run only when asked: "verify full")

Not part of the default run or the stress test. These write outside the repo (xcodebuild: `~/Library/Caches/org.swift.swiftpm`,
`~/Library/Developer`; `Tests/run-exports.sh:9`: the `ExportIntegration-{pid}` defaults domain; `make generate`
rewrites `project.yml` and the tracked `BetterShot.xcodeproj`). AGENTS.md:101 still requires `make test` for native
logic or rendering changes.

| ID | Feature | How to reach | Action | Expected result | Mutates | Source |
|---|---|---|---|---|---|---|
| F29 | Full suite: Debug build, standalone, editor and export integration checks | `make test` | run | exit 0 | no (`BETTERSHOT_TESTING=1` storage) | Makefile:92-97, CONTRIBUTING.md:642-658 |
| F30 | Unsigned Release build, as CI | `make release` | run | exit 0 and `.build/Build/Products/Release/BetterShot.app` exists | no | Makefile:57-66, .github/workflows/build.yml:37-43 |

## Not driven

- F27 Launch the app and its menu bar icon — not driven: launching uses the real `com.bettershot.app` defaults domain
  (project.yml:46), an unsigned build can break the signed app's Screen Recording access (CONTRIBUTING.md:655-657),
  and no desktop UI driver is available. Check manually.
- F28 Live `⌘⇧4` region capture and the other global shortcuts — not driven: needs Accessibility and Screen Recording
  and interactive selection; offscreen checks cannot prove them (CONTRIBUTING.md:716-718, README.md:88-100).
