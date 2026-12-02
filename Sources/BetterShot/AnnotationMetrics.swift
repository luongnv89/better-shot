//
//  AnnotationMetrics.swift
//  BetterShot
//

import AppKit

enum AnnotationTextMetrics {
    static let minimumFontSize: CGFloat = 9
    static let defaultFontName: String = "SF Pro"

    static func lineCount(for text: String) -> Int {
        let lines = text.components(separatedBy: .newlines)
        return max(lines.count, 1)
    }
}
