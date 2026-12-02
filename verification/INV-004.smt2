; INV-004: RecordingTimelineViewport.resizing never builds an inverted ClosedRange
;   (leading: start <= range.upperBound; trailing: range.lowerBound <= end), which would trap,
;   for finite inputs with minimumDuration > 0 and range within bounds.
; Code: Sources/BetterShot/RecordingTimelineInteraction.swift:75-86
;   guard delta.isFinite, minimumDuration.isFinite, minimumDuration > 0   -> preconditions on dl, md
;   available = leading ? hi - bL : bU - lo      (line 78)
;   minimum = min(minimumDuration, available)    (line 79)
;   start = min(max(lo + delta, bL), hi - minimum)   (line 81)
;   end = max(min(hi + delta, bU), lo + minimum)     (line 84)
; Assumption (callers): bL <= lo <= hi <= bU, all finite. Scope: binary64, RNE.
(define-sort D () (_ FloatingPoint 11 53))
(define-fun smin ((x D) (y D)) D (ite (fp.lt y x) y x))   ; Swift.min(x, y): y < x ? y : x
(define-fun smax ((x D) (y D)) D (ite (fp.geq y x) y x))  ; Swift.max(x, y): y >= x ? y : x
(define-fun fin ((x D)) Bool (not (or (fp.isNaN x) (fp.isInfinite x))))
(define-fun zero () D ((_ to_fp 11 53) RNE 0.0))

(declare-const lo D) (declare-const hi D) (declare-const bL D) (declare-const bU D)
(declare-const dl D) (declare-const md D)
(assert (and (fin lo) (fin hi) (fin bL) (fin bU) (fin dl) (fin md)))
(assert (fp.lt zero md))
(assert (and (fp.leq bL lo) (fp.leq lo hi) (fp.leq hi bU)))
(define-fun minL () D (smin md (fp.sub RNE hi bL)))
(define-fun start () D (smin (smax (fp.add RNE lo dl) bL) (fp.sub RNE hi minL)))
(define-fun minT () D (smin md (fp.sub RNE bU lo)))
(define-fun end () D (smax (smin (fp.add RNE hi dl) bU) (fp.add RNE lo minT)))
(assert (not (and (fp.leq start hi) (fp.leq lo end))))
(check-sat)
