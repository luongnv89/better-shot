//
//  AnnotationEditorHistory.swift
//  BetterShot
//

import CoreGraphics

/// The order of the image editor's undo steps. Shape edits and image changes
/// keep their own stacks (`AnnoEditor` and the image snapshots); this journal
/// records which kind of step came next, so undo and redo walk every kind in
/// the order the user made them. Image offset steps carry their own values.
nonisolated struct AnnotationEditorHistory {
    enum Step: Equatable {
        case shapes
        case image
        /// Restores this image offset.
        case imageOffset(CGPoint)
    }

    private(set) var undoSteps: [Step] = []
    private(set) var redoSteps: [Step] = []
    /// The offset when the current slider drag began; nil outside a drag.
    private(set) var offsetBeforeDrag: CGPoint?

    var canUndo: Bool { !undoSteps.isEmpty }
    var canRedo: Bool { !redoSteps.isEmpty }

    /// A new edit: it goes on top and ends the redo history.
    mutating func record(_ step: Step) {
        undoSteps.append(step)
        redoSteps.removeAll()
    }

    mutating func popUndo() -> Step? { undoSteps.popLast() }
    mutating func popRedo() -> Step? { redoSteps.popLast() }

    /// The step that redoes (or, from `pushUndo`, undoes) what was just reverted.
    mutating func pushRedo(_ step: Step) { redoSteps.append(step) }
    mutating func pushUndo(_ step: Step) { undoSteps.append(step) }

    mutating func reset() {
        undoSteps.removeAll()
        redoSteps.removeAll()
        offsetBeforeDrag = nil
    }

    /// A slider drag is one step, however many values it passes through.
    mutating func beginOffsetDrag(at offset: CGPoint) {
        if offsetBeforeDrag == nil { offsetBeforeDrag = offset }
    }

    /// Returns true when the drag recorded a step.
    @discardableResult
    mutating func endOffsetDrag(at offset: CGPoint) -> Bool {
        guard let before = offsetBeforeDrag else { return false }
        offsetBeforeDrag = nil
        guard before != offset else { return false }
        record(.imageOffset(before))
        return true
    }

    /// Typed values and arrow keys are a step each; a change during a drag
    /// waits for the drag to end. Returns true when it recorded a step.
    @discardableResult
    mutating func offsetChanged(from old: CGPoint, to new: CGPoint) -> Bool {
        guard old != new, offsetBeforeDrag == nil else { return false }
        record(.imageOffset(old))
        return true
    }
}
