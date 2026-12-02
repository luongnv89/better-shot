; INV-005: Recording3DTimeline.init keeps shots ordered and disjoint, which shot(at:)'s
;   binary search (Recording3DShot.swift:464-472) relies on: for each kept shot after prev,
;   prev.end <= shot.start and shot.start < shot.end, and 0 <= start, end <= duration.
; Code: Sources/BetterShot/Recording3DShot.swift:441-447 (inductive step of the loop)
;   shots filtered to finite start/end and sorted by start  -> (fin s) (fin e)
;   shot.start = max(0, max(shot.start, normalized.last?.end ?? 0))   (line 444) -> st
;   shot.end = min(duration, shot.end)                                (line 445) -> en
;   guard shot.end - shot.start >= minimumDuration - 0.000_001        (line 446), minimumDuration = 0.2 (line 217)
; Induction hypothesis: the previous kept shot has 0 <= pe <= D (pe = its end). Base case: pe = 0.
; Scope: binary64, RNE; duration finite and > 0 (guard at line 438).
(define-sort D () (_ FloatingPoint 11 53))
(define-fun smin ((x D) (y D)) D (ite (fp.lt y x) y x))   ; Swift.min(x, y): y < x ? y : x
(define-fun smax ((x D) (y D)) D (ite (fp.geq y x) y x))  ; Swift.max(x, y): y >= x ? y : x
(define-fun fin ((x D)) Bool (not (or (fp.isNaN x) (fp.isInfinite x))))
(define-fun zero () D ((_ to_fp 11 53) RNE 0.0))

(declare-const s D) (declare-const e D) (declare-const pe D) (declare-const dur D)
(assert (and (fin s) (fin e) (fin pe) (fin dur)))
(assert (fp.lt zero dur))
(assert (and (fp.leq zero pe) (fp.leq pe dur)))
(define-fun st () D (smax zero (smax s pe)))
(define-fun en () D (smin dur e))
(define-fun thr () D (fp.sub RNE ((_ to_fp 11 53) RNE 0.2) ((_ to_fp 11 53) RNE 0.000001)))
(assert (fp.geq (fp.sub RNE en st) thr))
(assert (not (and (fp.leq pe st) (fp.lt st en) (fp.leq zero st) (fp.leq en dur))))
(check-sat)
