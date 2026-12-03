//
//  AnnotationEditorModel+History.swift
//  BetterShot
//

import CoreGraphics

/// Undo and redo walk one ordered journal (`AnnotationEditorHistory`) across
/// the shape engine's stack, the image snapshots, and image offset steps, so
/// every kind of edit reverts in the order the user made it.
extension AnnotationEditorModel {
    /// Called by the engine before every shape edit.
    func recordShapeStep() {
        imageRedoStack.removeAll()
        editHistory.record(.shapes)
    }

    /// Called after a crop, rotation, or flip pushed its snapshot.
    func recordImageStep() {
        imageRedoStack.removeAll()
        editHistory.record(.image)
    }

    func resetEditHistory() {
        imageUndoStack = []
        imageRedoStack = []
        editHistory.reset()
    }

    /// Undoes one step. Returns false for a step its stack no longer holds (the
    /// engine keeps only its newest edits), so undo moves on to the next one.
    func revert(_ step: AnnotationEditorHistory.Step) -> Bool {
        switch step {
        case .shapes:
            guard engine.canUndo else { return false }
            engine.undo()
        case .image:
            guard !imageUndoStack.isEmpty else { return false }
            let depth = imageUndoStack.count
            undoImageChange()
            guard imageUndoStack.count < depth else {
                // The snapshot failed and the error is showing; keep the step for a retry.
                editHistory.pushUndo(.image)
                return true
            }
        case .imageOffset(let offset):
            editHistory.pushRedo(.imageOffset(backgroundSettings.imageOffset))
            backgroundSettings.imageOffset = offset
            return true
        }
        editHistory.pushRedo(step)
        return true
    }

    /// Redoes one step, with the same rules as `revert(_:)`.
    func reapply(_ step: AnnotationEditorHistory.Step) -> Bool {
        switch step {
        case .shapes:
            guard engine.canRedo else { return false }
            engine.redo()
        case .image:
            guard !imageRedoStack.isEmpty else { return false }
            let depth = imageRedoStack.count
            redoImageChange()
            guard imageRedoStack.count < depth else {
                editHistory.pushRedo(.image)
                return true
            }
        case .imageOffset(let offset):
            editHistory.pushUndo(.imageOffset(backgroundSettings.imageOffset))
            backgroundSettings.imageOffset = offset
            return true
        }
        editHistory.pushUndo(step)
        return true
    }

    // MARK: - Image offset

    /// The background inspector's edits. A changed image offset becomes an undo
    /// step; the other background settings are not undoable yet.
    func updateBackgroundSettings(_ settings: AnnotationBackgroundSettings) {
        let previousOffset = backgroundSettings.imageOffset
        backgroundSettings = settings
        if editHistory.offsetChanged(from: previousOffset, to: settings.imageOffset) {
            imageRedoStack.removeAll()
        }
    }

    /// Brackets an offset slider drag so the whole drag undoes in one step.
    func setImageOffsetEditing(_ isEditing: Bool) {
        if isEditing {
            editHistory.beginOffsetDrag(at: backgroundSettings.imageOffset)
        } else if editHistory.endOffsetDrag(at: backgroundSettings.imageOffset) {
            imageRedoStack.removeAll()
        }
    }
}
