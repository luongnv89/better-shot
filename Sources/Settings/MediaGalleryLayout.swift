//
//  MediaGalleryLayout.swift
//  BetterShot
//
//  Media Gallery sizes and text (#47): the icon view's thumbnail sizes and column
//  count, where the list view's preview goes, and the details shown under it.
//  Foundation-only, so the standalone check compiles it alone.
//

import Foundation

/// The raw values are stored in preferences.
nonisolated enum MediaGalleryViewMode: String, Sendable {
    case icons, list

    init(stored: String?) {
        self = stored.flatMap(Self.init(rawValue:)) ?? .icons
    }
}

/// The raw values are stored in preferences.
nonisolated enum MediaGalleryIconSize: String, CaseIterable, Sendable {
    case small, medium, large, extraLarge

    static let columnSpacing: CGFloat = 16
    static let gridPadding: CGFloat = 24

    init(stored: String?) {
        self = stored.flatMap(Self.init(rawValue:)) ?? .small
    }

    var title: String {
        switch self {
        case .small: "Small"
        case .medium: "Medium"
        case .large: "Large"
        case .extraLarge: "Extra Large"
        }
    }

    /// The side of the square a thumbnail fits in, in points.
    var artwork: CGFloat {
        switch self {
        case .small: 64
        case .medium: 112
        case .large: 160
        case .extraLarge: 200
        }
    }

    /// Pixels to decode for a 2x display. 320 is the floor the 64 pt icons have always used.
    var decodeSize: CGFloat { max(320, artwork * 2) }

    /// Columns in a grid `width` points wide. The grid lays out this many and the Up and Down
    /// arrow keys move by it, so the two cannot disagree.
    func columnCount(width: CGFloat) -> Int {
        let narrowestColumn = artwork + 48
        let available = width - 2 * Self.gridPadding + Self.columnSpacing
        return max(1, Int(available / (narrowestColumn + Self.columnSpacing)))
    }
}

/// The list view's column widths, shared by its table and the preview's placement.
nonisolated enum MediaGalleryListColumns {
    /// The longest abbreviated date in common locales is 119 pt, in Brazilian Portuguese.
    static let date: CGFloat = 121
    static let kind: CGFloat = 76
    /// Shows a whole default file name (244 pt at most) after its icon and before its actions menu.
    static let wholeName: CGFloat = 331
    /// The table's own margins and column spacing.
    private static let tableInsets: CGFloat = 66

    static let listWidth = wholeName + date + kind + tableInsets
}

/// The Media Gallery window's opening size: wide enough by default for the list view's preview to
/// sit beside whole default file names.
nonisolated enum MediaGalleryWindowSize {
    static let preferred = CGSize(width: 1240, height: 740)
    static let minimum = CGSize(width: 780, height: 560)

    /// The preferred size, shrunk to a screen's visible frame and centered in it, so the window never
    /// opens partly off-screen.
    static func frame(in visible: CGRect) -> CGRect {
        let size = CGSize(width: min(preferred.width, visible.size.width).rounded(.down),
                          height: min(preferred.height, visible.size.height).rounded(.down))
        let origin = CGPoint(x: (visible.origin.x + (visible.size.width - size.width) / 2).rounded(.down),
                             y: (visible.origin.y + (visible.size.height - size.height) / 2).rounded(.down))
        return CGRect(origin: origin, size: size)
    }
}

/// Where the list view's preview goes: beside the list when its image is at least as wide as the
/// stacked layout's and the list still shows whole default file names, below the list otherwise.
nonisolated struct MediaGalleryPreviewLayout: Sendable {
    static let padding: CGFloat = 16
    /// The narrowest image beside the list and the widest one below it, so widening the window never
    /// swaps a large stacked preview for a small one beside the list.
    static let besideImageMinimum: CGFloat = 360
    private static let divider: CGFloat = 1
    private static let paneWidth: ClosedRange<CGFloat> = (besideImageMinimum + 2 * padding)...520
    private static let paneHeight: ClosedRange<CGFloat> = 200...280

    let isBeside: Bool
    let pane: CGSize
    /// The box the preview image fits in.
    let image: CGSize

    init(available: CGSize) {
        let room = available.width - MediaGalleryListColumns.listWidth - Self.divider
        let besideWidth = min((available.width * 0.42).clamped(to: Self.paneWidth), room).rounded(.down)
        // GeometryReader first reports a zero size, which must not make a negative frame.
        let stackedImageWidth = max(0, min(available.width / 2 - Self.padding, Self.besideImageMinimum).rounded(.down))
        isBeside = besideWidth - 2 * Self.padding >= max(stackedImageWidth, Self.besideImageMinimum)
        if isBeside {
            let imageWidth = besideWidth - 2 * Self.padding
            pane = CGSize(width: besideWidth, height: available.height)
            image = CGSize(width: imageWidth, height: min(imageWidth * 0.9, available.height * 0.55).rounded(.down))
        } else {
            let height = (available.height * 0.45).clamped(to: Self.paneHeight).rounded(.down)
            pane = CGSize(width: available.width, height: height)
            image = CGSize(width: stackedImageWidth, height: height - 2 * Self.padding)
        }
    }

    /// Pixels to decode for a 2x display, in steps of 256 so resizing the window rarely decodes again.
    var decodeSize: CGFloat { (max(image.width, image.height) * 2 / 256).rounded(.up) * 256 }
}

/// What the list view's preview says about an item. Captures that look alike differ here.
nonisolated struct MediaGalleryDetails: Equatable, Sendable {
    struct Row: Equatable, Sendable {
        let label: String
        let value: String
    }

    let title: String
    let rows: [Row]

    init(title: String, kind: String, date: Date, pixelSize: CGSize?, duration: Double?,
         locale: Locale = .autoupdatingCurrent, timeZone: TimeZone = .autoupdatingCurrent) {
        self.title = title
        let created = Date.FormatStyle(date: .abbreviated, time: .standard, locale: locale, timeZone: timeZone)
        var rows = [Row(label: "Kind", value: kind), Row(label: "Created", value: date.formatted(created))]
        if let pixelSize {
            rows.append(Row(label: "Dimensions", value: "\(Int(pixelSize.width)) × \(Int(pixelSize.height)) px"))
        }
        if let duration {
            rows.append(Row(label: "Duration", value: Self.durationText(duration)))
        }
        self.rows = rows
    }

    /// Tenths under a minute, since short recordings often differ by less than a second.
    private static func durationText(_ seconds: Double) -> String {
        let tenths = (seconds * 10).rounded() / 10
        if tenths < 60 { return String(format: "%.1f s", tenths) }
        let total = Int(seconds.rounded())
        return total < 3600
            ? String(format: "%d:%02d", total / 60, total % 60)
            : String(format: "%d:%02d:%02d", total / 3600, total / 60 % 60, total % 60)
    }
}

nonisolated private extension CGFloat {
    func clamped(to range: ClosedRange<CGFloat>) -> CGFloat {
        Swift.min(Swift.max(self, range.lowerBound), range.upperBound)
    }
}
