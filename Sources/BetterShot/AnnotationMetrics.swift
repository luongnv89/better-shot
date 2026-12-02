//
//  AnnotationMetrics.swift
//  BetterShot
//

import AppKit

enum AnnotationTextMetrics {
    static let minimumFontSize: CGFloat = 9
    static let defaultFontName: String = "SF Pro"
    /// Maps normalized lineHeight to a screen font size given imageFrame height.
    static let fontScale: CGFloat = 0.72

    /// Font size for the final image render (uses pixel height).
    static func renderedFontSize(lineHeight: CGFloat, imagePixelHeight: CGFloat) -> CGFloat {
        max(lineHeight * imagePixelHeight * fontScale, minimumFontSize)
    }

    static func lineCount(for text: String) -> Int {
        let lines = text.components(separatedBy: .newlines)
        return max(lines.count, 1)
    }
}
