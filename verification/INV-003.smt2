; INV-003: RecordingTimelineViewport.setPosition keeps 0 <= position <= max(0, duration - visibleSeconds)
; Code: Sources/BetterShot/RecordingTimelineInteraction.swift:48-51
;   guard seconds.isFinite, duration.isFinite      -> (fin s) (fin d)
;   position = min(max(seconds, 0), max(0, duration - visibleSeconds))   -> pos below
; Scope: IEEE-754 binary64, round-to-nearest-even; visibleSeconds is any non-NaN double.
(define-sort D () (_ FloatingPoint 11 53))
(define-fun smin ((x D) (y D)) D (ite (fp.lt y x) y x))   ; Swift.min(x, y): y < x ? y : x
(define-fun smax ((x D) (y D)) D (ite (fp.geq y x) y x))  ; Swift.max(x, y): y >= x ? y : x
(define-fun fin ((x D)) Bool (not (or (fp.isNaN x) (fp.isInfinite x))))
(define-fun zero () D ((_ to_fp 11 53) RNE 0.0))

(declare-const s D) (declare-const d D) (declare-const v D)
(assert (fin s)) (assert (fin d)) (assert (not (fp.isNaN v)))
(define-fun hi () D (smax zero (fp.sub RNE d v)))
(define-fun pos () D (smin (smax s zero) hi))
(assert (not (and (fp.leq zero pos) (fp.leq pos hi))))
(check-sat)
