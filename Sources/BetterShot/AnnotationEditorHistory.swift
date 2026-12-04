//
//  AnnotationEditorHistory.swift
//  BetterShot
//

import CoreGraphics

/// The order of the image editor's undo steps. Shape edits and image changes
/// keep their own stacks (`AnnoEditor` and the image snapshots); this journal
/// records which kind of step came next, so undo and redo walk every kind in
/// the order the user made them. Image offset, background noise, device
/// frame and two-image layout steps carry their own values.
nonisolated struct AnnotationEditorHistory {
    enum Step: Equatable {
        case shapes
        case image
        /// Restores this image offset.
        case imageOffset(CGPoint)
        /// Restores this background noise amount.
        case backgroundNoise(CGFloat)
        /// Restores this device frame and its display options.
        case deviceFrame(AnnotationDeviceFrameSelection)
        /// Restores this two-image layout (#9), or none.
        case comparison(EditorComparison?)

        /// True when both steps restore the same background value, whatever it is.
        func isSameValue(as other: Step) -> Bool {
            switch (self, other) {
            case (.imageOffset, .imageOffset), (.backgroundNoise, .backgroundNoise), (.deviceFrame, .deviceFrame),
                 (.comparison, .comparison): true
            default: false
            }
        }
    }

    private(set) var undoSteps: [Step] = []
    private(set) var redoSteps: [Step] = []
    /// The value step when the current slider drag began; nil outside a drag.
    private(set) var stepBeforeDrag: Step?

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

    /// Rewrites every recorded step, undo and redo alike, including the one a
    /// drag is holding. The editor uses it when a commit replaces a file that
    /// older steps still name.
    mutating func replaceSteps(_ transform: (Step) -> Step) {
        undoSteps = undoSteps.map(transform)
        redoSteps = redoSteps.map(transform)
        stepBeforeDrag = stepBeforeDrag.map(transform)
    }

    mutating func reset() {
        undoSteps.removeAll()
        redoSteps.removeAll()
        stepBeforeDrag = nil
    }

    /// A slider drag is one step, however many values it passes through.
    /// `step` restores the value the drag starts from.
    mutating func beginDrag(from step: Step) {
        if stepBeforeDrag == nil { stepBeforeDrag = step }
    }

    /// Returns true when the drag recorded a step. `step` restores the value
    /// the drag ended on; a drag back to its start records nothing.
    @discardableResult
    mutating func endDrag(at step: Step) -> Bool {
        guard let before = stepBeforeDrag, before.isSameValue(as: step) else { return false }
        stepBeforeDrag = nil
        guard before != step else { return false }
        record(before)
        return true
    }

    /// Typed values and arrow keys are a step each; a change during a drag
    /// waits for the drag to end. Returns true when it recorded a step.
    @discardableResult
    mutating func valueChanged(from old: Step, to new: Step) -> Bool {
        guard old != new, stepBeforeDrag == nil else { return false }
        record(old)
        return true
    }

    mutating func beginOffsetDrag(at offset: CGPoint) {
        beginDrag(from: .imageOffset(offset))
    }

    @discardableResult
    mutating func endOffsetDrag(at offset: CGPoint) -> Bool {
        endDrag(at: .imageOffset(offset))
    }

    @discardableResult
    mutating func offsetChanged(from old: CGPoint, to new: CGPoint) -> Bool {
        valueChanged(from: .imageOffset(old), to: .imageOffset(new))
    }
}
