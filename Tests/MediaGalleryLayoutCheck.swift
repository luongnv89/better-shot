import Foundation

/// Media Gallery sizes and details (#47): the icon view's columns match what SwiftUI's
/// adaptive grid produced at every size, thumbnails decode sharply but no larger than
/// needed, the list view's preview stays large without squeezing the list, the details
/// tell similar captures apart, and unknown stored choices fall back to the defaults.
@main
enum MediaGalleryLayoutCheck {
    static func main() {
        checkStoredChoices()
        checkColumns()
        checkDecodeSizes()
        checkPreviewLayout()
        checkDetails()
        print("gallery layout: stored choices, columns per icon size, decode sizes, preview beside or below, "
              + "details of similar captures")
    }

    static func checkStoredChoices() {
        precondition(MediaGalleryViewMode(stored: nil) == .icons, "the gallery first opens as icons")
        precondition(MediaGalleryViewMode(stored: "mosaic") == .icons, "an unknown view opens as icons")
        precondition(MediaGalleryViewMode(stored: "list") == .list)
        precondition(MediaGalleryIconSize(stored: nil) == .small, "the gallery first opens at its original size")
        precondition(MediaGalleryIconSize(stored: "gigantic") == .small, "an unknown size opens at the original size")
        // The stored names are a persisted format: renaming one would forget the user's choice.
        let stored: [(String, MediaGalleryIconSize)] = [
            ("small", .small), ("medium", .medium), ("large", .large), ("extraLarge", .extraLarge)
        ]
        for (name, size) in stored { precondition(MediaGalleryIconSize(stored: name) == size, name) }
    }

    /// Counts measured from a rendered `LazyVGrid` with `.adaptive(minimum:)` columns at each width:
    /// the narrowest and default 780 pt window, its widest list, the default window, and a wide one.
    static func checkColumns() {
        let widths: [CGFloat] = [520, 570, 600, 870, 1390]
        let measured: [(MediaGalleryIconSize, [Int])] = [
            (.small, [3, 4, 4, 6, 10]), (.medium, [2, 3, 3, 4, 7]),
            (.large, [2, 2, 2, 3, 6]), (.extraLarge, [1, 2, 2, 3, 5])
        ]
        for (size, columns) in measured {
            for (width, count) in zip(widths, columns) {
                precondition(size.columnCount(width: width) == count, "\(size) at \(width)")
            }
        }
        // The arrow keys' 128 pt step before #47: a fifth column needs 5 × 112 + 4 × 16 + 48 = 672 pt.
        precondition(MediaGalleryIconSize.small.columnCount(width: 671) == 4)
        precondition(MediaGalleryIconSize.small.columnCount(width: 672) == 5)
        precondition(MediaGalleryIconSize.extraLarge.columnCount(width: 0) == 1, "never zero columns")
    }

    static func checkDecodeSizes() {
        precondition(MediaGalleryIconSize.small.artwork == 64, "the default look is unchanged")
        precondition(MediaGalleryIconSize.small.decodeSize == 320, "the default decode is unchanged")
        let sizes = MediaGalleryIconSize.allCases
        for (smaller, larger) in zip(sizes, sizes.dropFirst()) {
            precondition(larger.artwork > smaller.artwork, "each size is larger than the one before")
        }
        for size in sizes {
            precondition(size.decodeSize >= size.artwork * 2, "\(size) is sharp on a 2x display")
            precondition(size.decodeSize <= max(320, size.artwork * 2), "\(size) decodes no more than it needs")
        }
    }

    static func checkPreviewLayout() {
        for width in stride(from: CGFloat(520), through: 1600, by: 1) {
            for height: CGFloat in [440, 660, 1000] {
                let layout = MediaGalleryPreviewLayout(available: CGSize(width: width, height: height))
                let name = "\(width) × \(height)"
                let list = layout.isBeside
                    ? CGSize(width: width - layout.pane.width, height: height)
                    : CGSize(width: width, height: height - layout.pane.height)
                precondition(list.width >= 420 && list.height >= 200, "the list keeps its columns and rows: \(name)")
                precondition(layout.image.width >= 192 && layout.image.height >= 150,
                             "the preview is at least three times the 64 pt icons: \(name)")
                precondition(layout.image.width + 32 <= layout.pane.width
                             && layout.image.height + 32 <= layout.pane.height, "the image fits the pane: \(name)")
                precondition(layout.decodeSize >= 2 * max(layout.image.width, layout.image.height)
                             && layout.decodeSize <= 1280, "sharp, but bounded: \(name)")
            }
        }
        // 780 pt, the narrowest window, leaves 520 to 600 pt beside the sidebar; 1080 pt, the default, about 870.
        let widths: [(CGFloat, Bool)] = [(520, false), (600, false), (699, false), (700, true), (870, true)]
        for (width, beside) in widths {
            precondition(MediaGalleryPreviewLayout(available: CGSize(width: width, height: 600)).isBeside == beside,
                         "\(width)")
        }
    }

    static func checkDetails() {
        // 17 Dec 2026, 10:05:03 UTC.
        let date = Date(timeIntervalSince1970: 1_797_501_903)
        let screenshot = details(kind: "Screenshot", date: date, pixelSize: CGSize(width: 1920, height: 1080))
        precondition(screenshot.title == "Área “1” <b>.png", "the full name is kept exactly")
        precondition(screenshot.rows.map(\.label) == ["Kind", "Created", "Dimensions"])
        precondition(screenshot.rows[0].value == "Screenshot" && screenshot.rows[2].value == "1920 × 1080 px")
        precondition(screenshot.rows[1].value.contains("17 Dec 2026") && screenshot.rows[1].value.contains("10:05:03"),
                     "created shows the day and the second: \(screenshot.rows[1].value)")
        precondition(details(kind: "Video", date: date).rows.map(\.label) == ["Kind", "Created"],
                     "unknown dimensions and duration are left out")

        // Captures with the same name, kind, and pixels still differ by any one of these.
        let sameSize = CGSize(width: 1920, height: 1080)
        precondition(screenshot != details(kind: "Screenshot", date: date + 1, pixelSize: sameSize))
        let cropped = CGSize(width: 1920, height: 1079)
        precondition(screenshot != details(kind: "Screenshot", date: date, pixelSize: cropped))
        precondition(duration(12) != duration(12.4), "short recordings differ by tenths")

        for (seconds, text) in [(0.5, "0.5 s"), (12.4, "12.4 s"), (59.94, "59.9 s"), (59.96, "1:00"),
                                (75, "1:15"), (3599.4, "59:59"), (3600, "1:00:00"), (3725, "1:02:05")] {
            precondition(duration(seconds) == text, "\(seconds) s reads \(duration(seconds) ?? "nothing")")
        }
    }

    static func duration(_ seconds: Double) -> String? {
        details(kind: "Video", date: .distantPast, duration: seconds).rows.first { $0.label == "Duration" }?.value
    }

    static func details(kind: String, date: Date, pixelSize: CGSize? = nil,
                        duration: Double? = nil) -> MediaGalleryDetails {
        MediaGalleryDetails(title: "Área “1” <b>.png", kind: kind, date: date, pixelSize: pixelSize,
                            duration: duration, locale: Locale(identifier: "en_GB"), timeZone: .gmt)
    }
}
