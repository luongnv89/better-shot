//
//  AnnotationEditorModel+Comparison.swift
//  BetterShot
//

import AppKit

/// Image 2's editing preview, never the source for a save, copy or export;
/// its full-resolution pixel size, which the layout uses; and why the last
/// Choose Image failed, shown beside the button until the next choice.
struct AnnotationSecondImagePreview {
    var image: NSImage?
    var size: CGSize = .zero
    var error: String?
}

/// Two-image layouts (#9). Image 2 is chosen into the editor as a staged
/// image and becomes a committed companion file only when the edit is saved.
/// Every change is one undo step; a Split or Gap drag is one step.
extension AnnotationEditorModel {
    var secondPreviewImage: NSImage? {
        get { secondImagePreview.image }
        set { secondImagePreview.image = newValue }
    }

    var secondImageSize: CGSize {
        get { secondImagePreview.size }
        set { secondImagePreview.size = newValue }
    }

    var secondImageError: String? {
        get { secondImagePreview.error }
        set { secondImagePreview.error = newValue }
    }

    /// The file image 2 is read from: the picked file until a save, then its
    /// companion beside the History image.
    var secondImageURL: URL? {
        comparison?.secondImageURL(displayURL: sourceURL)
    }

    /// What the layout needs, or nil without a comparison.
    var comparisonLayoutInput: AnnotationComparisonLayoutInput? {
        guard let comparison, secondImageSize.width > 0, secondImageSize.height > 0 else { return nil }
        return AnnotationComparisonLayoutInput(geometry: comparison.geometry, secondContentSize: secondImageSize)
    }

    /// What a save, copy or export renders: image 2 from its file, never the preview.
    var comparisonSource: AnnotationComparisonSource? {
        guard let comparison, comparisonLayoutInput != nil, let secondImageURL else { return nil }
        return AnnotationComparisonSource(geometry: comparison.geometry, secondImageURL: secondImageURL)
    }

    /// The background as it renders: a comparison hides the device frame and
    /// fits a Fill canvas. `backgroundSettings` itself keeps both.
    var renderBackgroundSettings: AnnotationBackgroundSettings {
        backgroundSettings.resolved(forComparison: comparisonLayoutInput != nil)
    }

    /// The canvas layout the editor, zoom and export share.
    var backgroundLayout: AnnotationBackgroundLayout {
        AnnotationBackgroundLayout.make(contentSize: imageSize, settings: backgroundSettings,
                                        comparison: comparisonLayoutInput)
    }

    // MARK: - Commands

    /// Puts `url` beside the screenshot, side by side unless a layout is already
    /// set, or replaces the current image 2. Nothing is written to disk.
    func chooseSecondImage(at url: URL) {
        let previous = comparison
        let staged = EditorComparison(geometry: comparison?.geometry ?? ComparisonGeometry(),
                                      secondImage: .staged(StagedSecondImage(pickedURL: url)))
        guard installComparison(staged) else {
            secondImageError = "Unable to open \(url.lastPathComponent). Choose another image."
            return
        }
        secondImageError = nil
        recordComparisonChange(from: previous)
    }

    func removeSecondImage() {
        let previous = comparison
        secondImageError = nil
        installComparison(nil)
        recordComparisonChange(from: previous)
    }

    /// Side by side or stacked. Only the arrangement changes; image 2 stays.
    func setComparisonOrientation(_ orientation: ComparisonOrientation) {
        guard var updated = comparison else { return }
        let previous = comparison
        updated.setOrientation(orientation)
        comparison = updated
        recordComparisonChange(from: previous)
    }

    /// Trades the two slots. The screenshot stays the base image and keeps its annotations.
    func swapComparisonImages() {
        guard var updated = comparison else { return }
        let previous = comparison
        updated.swapSlots()
        comparison = updated
        recordComparisonChange(from: previous)
    }

    /// The Split and Gap sliders. Typed values and arrow keys are a step each;
    /// a drag waits for `setComparisonEditing(false)`.
    func setComparisonGeometry(_ geometry: ComparisonGeometry) {
        guard var updated = comparison else { return }
        let previous = comparison
        updated.geometry = geometry
        comparison = updated
        recordComparisonChange(from: previous)
    }

    /// Brackets a Split or Gap drag so the whole drag undoes in one step.
    func setComparisonEditing(_ isEditing: Bool) {
        if isEditing {
            editHistory.beginDrag(from: .comparison(comparison))
        } else if editHistory.endDrag(at: .comparison(comparison)) {
            imageRedoStack.removeAll()
        }
    }

    // MARK: - Loading and saving

    func loadComparison(_ stored: StoredComparison?) {
        secondImageError = nil
        if !installComparison(stored.map(EditorComparison.init(stored:))) {
            installComparison(nil)
        }
    }

    /// After a commit: the sidecar now names image 2's companion file, so the
    /// editor reads image 2 from there.
    func adoptCommittedComparison(displayURL: URL) {
        guard comparison != nil,
              let stored = ScreenshotHistoryStore.shared.loadEditDocument(for: displayURL)?.comparison,
              stored.secondImage.url(forDisplay: displayURL) != nil else { return }
        comparison = EditorComparison(stored: stored)
    }

    /// Before a commit replaces or removes image 2's companion file, points the
    /// undo steps that still name it at a private copy, so undoing past the save
    /// restores the image they were recorded with.
    func detachCommittedSecondImageSteps() {
        guard let sourceURL else { return }
        var copies: [URL: URL] = [:]
        editHistory.replaceSteps { step in
            guard case .comparison(let value?) = step,
                  case .committed(let committed) = value.secondImage,
                  let url = committed.url(forDisplay: sourceURL) else { return step }
            guard let copy = copies[url] ?? stableImageSnapshotURL(for: url) else { return step }
            copies[url] = copy
            var detached = value
            detached.secondImage = .staged(StagedSecondImage(pickedURL: copy))
            return .comparison(detached)
        }
    }

    // MARK: - Internals

    /// Sets the comparison and, when image 2 changes, loads its preview and size.
    /// Returns false and changes nothing when image 2 cannot be read.
    @discardableResult
    func installComparison(_ newValue: EditorComparison?) -> Bool {
        guard let newValue else {
            comparison = nil
            secondPreviewImage = nil
            secondImageSize = .zero
            return true
        }
        if newValue.secondImage == comparison?.secondImage, secondPreviewImage != nil {
            comparison = newValue
            return true
        }
        let previewLimit = BetterShotPreferences.lowResolutionEditorPreview ? previewImageMaxPixelSize : nil
        guard let url = newValue.secondImageURL(displayURL: sourceURL),
              let size = AnnotationSecondImageDecoder.size(at: url),
              let preview = AnnotationSecondImageDecoder.image(at: url, maxPixelSize: previewLimit) else {
            return false
        }
        comparison = newValue
        secondPreviewImage = NSImage(cgImage: preview, size: CGSize(width: preview.width, height: preview.height))
        secondImageSize = size
        return true
    }

    private func recordComparisonChange(from previous: EditorComparison?) {
        guard previous != comparison else { return }
        if editHistory.valueChanged(from: .comparison(previous), to: .comparison(comparison)) {
            imageRedoStack.removeAll()
        }
    }
}
