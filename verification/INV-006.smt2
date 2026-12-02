; INV-006: ScrollFrameAnalyzer.pixelDifference reads every channel byte inside the pixel buffer.
; Code: Sources/Capture/ScrollFrameAnalyzer.swift
;   Frame.offset: guard x, y >= 0 ...; offset = y * bytesPerRow + x * 4; guard offset + 3 < length (lines 44-47)
;   channel offsets come from line 75: each of (2,1,0) (1,2,3) (3,2,1) (0,1,2), so 0 <= c <= 3
;   read: bytes[offset + redOffset] etc. (lines 84-86)
; Scope: unbounded mathematical integers (Swift traps on overflow instead of wrapping);
;   x, y, bytesPerRow >= 0 by the guards in Frame.offset and frame(for:).
(declare-const x Int) (declare-const y Int) (declare-const bpr Int) (declare-const len Int) (declare-const c Int)
(assert (and (>= x 0) (>= y 0) (>= bpr 0) (>= len 0)))
(define-fun off () Int (+ (* y bpr) (* x 4)))
(assert (< (+ off 3) len))
(assert (or (= c 0) (= c 1) (= c 2) (= c 3)))
(assert (not (and (>= (+ off c) 0) (< (+ off c) len))))
(check-sat)
