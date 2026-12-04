import AppKit
import SwiftUI

@testable import BetterShot

// MARK: - Image 2 sources (#10)

extension ImageComparisonIntegration {
    /// The named negative case: with only the open capture and a screenshot whose
    /// file is gone in History, Side by Side and Stacked install nothing, add no
    /// undo step and leave the edit unchanged.
    @MainActor static func checkPrefillWithoutCandidateInstallsNothing(_ fixtures: Fixtures) throws {
        let history = HistoryStore.shared
        precondition(history.records.isEmpty, "the check starts from an empty History")
        guard let open = history.importCapture(from: fixtures.source, named: "Open ✓.png", deleteSource: false),
              let gone = history.importCapture(from: fixtures.secondURL, named: "Gone.png", deleteSource: false) else {
            preconditionFailure("History imports the fixtures")
        }
        try FileManager.default.removeItem(at: history.urlForRecord(gone))
        let model = openEditor(history.displayURLForRecord(open))
        defer { model.releaseEditorResources() }

        precondition(model.recentSecondImageChoice == nil && model.secondImageGalleryChoices().isEmpty,
                     "the open capture and missing files are never offered")
        for orientation in ComparisonOrientation.allCases {
            precondition(!model.startComparison(orientation), "without another capture the layout does not start")
            precondition(model.comparison == nil && model.secondPreviewImage == nil && !model.canUndo
                         && !model.hasUnsavedChanges && model.secondImageError == nil,
                         "with no other capture, starting a layout installs nothing and leaves the edit unchanged")
        }
        for record in history.records { history.deleteRecord(record) }
    }

    /// An editor on `url` with the check's background, saved.
    @MainActor static func openEditor(_ url: URL) -> AnnotationEditorModel {
        let model = AnnotationEditorModel()
        model.load(url: url)
        model.backgroundSettings = settings()
        model.markSaved()
        return model
    }

    /// Side by Side and Stacked start pre-filled from the newest other screenshot
    /// in History in one undo step; the gallery lists the other screenshots, and
    /// a pick from it replaces image 2.
    @MainActor static func checkPrefillFromRecentCapture(_ fixtures: Fixtures) throws {
        let history = HistoryStore.shared
        precondition(history.records.isEmpty, "the check starts from an empty History")
        guard let open = history.importCapture(from: fixtures.source, named: "Open ✓.png", deleteSource: false),
              let other = history.importCapture(from: fixtures.secondURL, named: "Other.png",
                                                deleteSource: false) else {
            preconditionFailure("History imports the fixtures")
        }
        let model = openEditor(history.displayURLForRecord(open))
        defer { model.releaseEditorResources() }
        let otherURL = history.displayURLForRecord(other)
        model.beginCropping()
        precondition(!model.startComparison(.stacked) && model.comparison == nil, "cropping starts no layout")
        model.cancelCrop()

        precondition(model.startComparison(.stacked), "Stacked starts with the newest other capture")
        precondition(model.comparison?.geometry == ComparisonGeometry(orientation: .stacked)
                     && model.secondImageURL?.path == otherURL.path && model.secondImageSize == size
                     && model.hasUnsavedChanges, "the layout is pre-filled with that capture, stacked")
        precondition(!model.startComparison(.sideBySide)
                     && model.comparison?.geometry.orientation == .stacked, "a started layout is left alone")
        model.undo()
        precondition(model.comparison == nil && !model.canUndo && !model.hasUnsavedChanges,
                     "starting a pre-filled layout undoes in one step")
        model.redo()
        precondition(model.secondImageURL?.path == otherURL.path, "and redoes in one step")

        try checkGalleryPickReplace(model, otherURL: otherURL, fixtures: fixtures)
        for record in history.records { history.deleteRecord(record) }
    }

    /// A gallery pick replaces image 2 and keeps the layout; replace and remove each undo in one step.
    @MainActor static func checkGalleryPickReplace(
        _ model: AnnotationEditorModel, otherURL: URL, fixtures: Fixtures
    ) throws {
        let history = HistoryStore.shared
        guard let newest = history.importCapture(from: fixtures.largeSecondURL, named: "Newest.png",
                                                 deleteSource: false) else {
            preconditionFailure("History imports the fixtures")
        }
        let newestURL = history.displayURLForRecord(newest)
        let gallery = model.secondImageGalleryChoices()
        precondition(gallery.map(\.url.path) == [newestURL.path, otherURL.path],
                     "the gallery lists the other screenshots newest first, without the open one or missing files")
        precondition(gallery.map(\.title) == ["Newest.png", "Other.png"], "each under its capture's name")

        model.chooseSecondImage(at: gallery[0].url)
        precondition(model.secondImageURL?.path == newestURL.path
                     && model.secondImageSize == CGSize(width: 360, height: 240)
                     && model.comparison?.geometry.orientation == .stacked,
                     "a gallery pick replaces image 2 and keeps the layout")
        model.undo()
        precondition(model.secondImageURL?.path == otherURL.path, "replacing from the gallery is one undo step")
        model.redo()
        model.removeSecondImage()
        precondition(model.comparison == nil && model.secondPreviewImage == nil, "Remove clears image 2")
        model.undo()
        precondition(model.secondImageURL?.path == newestURL.path, "removing image 2 is one undo step")
    }

    /// A drop takes the first image file as image 2 through a private copy that
    /// outlives the dropped file until Save; anything else, or a drop while
    /// cropping, changes nothing.
    @MainActor static func checkDropStagesScratchCopy(_ fixtures: Fixtures) throws {
        let store = ScreenshotHistoryStore.shared
        let fileManager = FileManager.default
        let directory = fixtures.output.deletingLastPathComponent()
        let notes = directory.appendingPathComponent("notes.txt")
        try Data("not an image".utf8).write(to: notes)
        let broken = directory.appendingPathComponent("broken ✓.png")
        try Data("not a png".utf8).write(to: broken)
        let dropped = directory.appendingPathComponent("dragged ✓.png")
        try fileManager.copyItem(at: fixtures.secondURL, to: dropped)
        let replacement = directory.appendingPathComponent("replacement.png")
        try fileManager.copyItem(at: fixtures.largeSecondURL, to: replacement)

        let historyURL = store.importScreenshot(from: fixtures.source, named: "Drop target.png")
        let model = AnnotationEditorModel()
        defer { model.releaseEditorResources() }
        model.load(url: historyURL)
        model.backgroundSettings = settings()
        model.markSaved()

        precondition(!model.dropSecondImage([notes, URL(string: "https://example.com/a.png")!])
                     && model.comparison == nil && model.secondImageError == nil && !model.canUndo
                     && model.canvasErrorMessage == nil, "a drop without an image file changes nothing")
        precondition(!model.dropSecondImage([broken]) && model.comparison == nil
                     && model.secondImageError == "Unable to open broken ✓.png. Choose another image."
                     && model.canvasErrorMessage == model.secondImageError && model.errorMessage == nil,
                     "an unreadable drop changes nothing and names the dropped file on the canvas too")
        model.chooseSecondImage(at: broken)
        precondition(model.secondImageError != nil && model.canvasErrorMessage == nil,
                     "a failed Choose Image after a failed drop says why in the section only")
        model.beginCropping()
        precondition(!model.dropSecondImage([dropped]) && model.comparison == nil, "a drop while cropping is ignored")
        model.cancelCrop()

        precondition(model.dropSecondImage([notes, dropped]), "the first image file in a drop becomes image 2")
        guard let staged = model.secondImageURL, staged.path != dropped.path else {
            preconditionFailure("the editor reads a private copy of a dropped file")
        }
        precondition(model.secondImageError == nil && model.canvasErrorMessage == nil
                     && model.comparison?.geometry == ComparisonGeometry()
                     && model.secondImageSize == size, "a drop starts side by side and clears the error")
        model.undo()
        precondition(model.comparison == nil && !model.hasUnsavedChanges, "a drop is one undo step")
        model.redo()

        try fileManager.removeItem(at: dropped)
        try commit(model)
        let companion = ScreenshotHistoryStore.secondImageURL(for: historyURL)
        precondition(load(companion).bytes == Pixels(fixtures.second).bytes,
                     "Save writes the dropped image after the dropped file is gone")
        try checkDropReplaceAndRemove(model, historyURL: historyURL, replacement: replacement, fixtures: fixtures)
    }

    /// Replace by a drop, then remove: each is one step and Save follows it.
    @MainActor static func checkDropReplaceAndRemove(
        _ model: AnnotationEditorModel, historyURL: URL, replacement: URL, fixtures: Fixtures
    ) throws {
        let companion = ScreenshotHistoryStore.secondImageURL(for: historyURL)
        let geometry = model.comparison?.geometry
        precondition(model.dropSecondImage([replacement]) && model.comparison?.geometry == geometry
                     && model.secondImageSize == CGSize(width: 360, height: 240),
                     "a drop replaces image 2 and keeps the layout")
        model.undo()
        precondition(model.secondImageURL == companion, "replacing by a drop is one undo step")
        model.redo()
        try commit(model)
        precondition(load(companion).bytes == Pixels(fixtures.largeSecond).bytes, "Save writes the replacement")
        model.removeSecondImage()
        try commit(model)
        precondition(!FileManager.default.fileExists(atPath: companion.path), "removing it removes the companion")
        precondition(ScreenshotHistoryStore.shared.delete(url: historyURL), "the item is in History")
    }

    /// The gallery popover with screenshots and with none, in both appearances.
    @MainActor static func snapshotGalleryPicker(_ fixtures: Fixtures) throws {
        let choices = [
            ComparisonImageSources.Candidate(title: "Second ✓ \"one\".png", url: fixtures.secondURL,
                                             isScreenshot: true),
            ComparisonImageSources.Candidate(title: "A very long screenshot name that truncates.png",
                                             url: fixtures.largeSecondURL, isScreenshot: true),
            ComparisonImageSources.Candidate(title: "Source.png", url: fixtures.source, isScreenshot: true)
        ]
        for (name, list) in [("choices", choices), ("empty", [])] {
            for scheme in [ColorScheme.light, .dark] {
                let view = AnnotationComparisonGalleryPicker(choices: list) { _ in }
                let url = snapshots.appendingPathComponent("gallery-picker-\(name)-\(scheme).png")
                try snapshot(view, scheme: scheme, width: 300, height: list.isEmpty ? 120 : 340, to: url)
            }
        }
    }
}
