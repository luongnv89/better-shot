import AppKit
import AVFoundation
import SwiftUI

@testable import BetterShot

/// Larger Media Gallery items (#47), driven through the production views: each icon
/// size draws thumbnails of that size in as many columns as the arrow keys step by;
/// the list view shows a large preview of the selected screenshot or video; its
/// details come from the previewed file and tell captures with the same picture
/// apart; another item's preview never stays up; and the chosen view and size
/// come back in a new gallery. Fixtures are one solid color, so the checks measure
/// where it lands in a rendered window. Writes snapshots to .build/gallery-snapshots.
@main
struct MediaGalleryPreviewIntegration {
    static let snapshots = URL(fileURLWithPath: ".build/gallery-snapshots", isDirectory: true)
    /// 9 Sep 2026, 12:20:00 UTC.
    static let date = Date(timeIntervalSince1970: 1_788_956_400)

    struct Fixtures {
        let root: URL
        let screenshot: URL
        let video: URL
        let longerVideo: URL
        let other: URL
    }

    @MainActor static func main() async throws {
        setbuf(stdout, nil)
        precondition(ProcessInfo.processInfo.environment["BETTERSHOT_TESTING"] == "1",
                     "Run through Tests/run-exports.sh")
        precondition(RecordingSessionStore.allSessions().isEmpty, "the gallery must not open the user's recordings")
        _ = NSApplication.shared
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        try? FileManager.default.removeItem(at: snapshots)
        try FileManager.default.createDirectory(at: snapshots, withIntermediateDirectories: true)

        let fixtures = Fixtures(root: root, screenshot: root.appendingPathComponent("screenshot.png"),
                                video: root.appendingPathComponent("video.mov"),
                                longerVideo: root.appendingPathComponent("longer.mov"),
                                other: root.appendingPathComponent("other.png"))
        let magenta = solidImage(.magenta, width: 1280, height: 720)
        try write(magenta, to: fixtures.screenshot)
        try write(solidImage(.cyan, width: 640, height: 480), to: fixtures.other)
        try await writeMovie(magenta, seconds: 1, to: fixtures.video)
        try await writeMovie(magenta, seconds: 1.5, to: fixtures.longerVideo)

        try await checkIconSizes(fixtures)
        try await checkListPreview(fixtures)
        try await checkFileDetails(fixtures)
        try await checkTellingApart(fixtures)
        try await checkPaneStates(fixtures)
        try await checkKeptChoices(fixtures)
        print("PASS gallery previews: icon sizes and columns, "
              + "large screenshot and video preview at 780, 1080, and 1240 pt, "
              + "details from the previewed file, similar captures told apart, no stale preview, "
              + "view and size kept in a new gallery")
    }

    // MARK: - Icon sizes

    @MainActor static func checkIconSizes(_ fixtures: Fixtures) async throws {
        let items = [item("a", fixtures.video, .recording)] + (1..<8).map { item("\($0)", fixtures.screenshot) }
        // Beside the 210 pt sidebar, a 780 pt window leaves the grid 570 pt and a 1080 pt one 870 pt.
        let columns: [MediaGalleryIconSize: [Int]] = [
            .small: [4, 6], .medium: [3, 4], .large: [2, 3], .extraLarge: [2, 3]
        ]
        let expected: [(MediaGalleryIconSize, CGFloat)] = [
            (.small, 64), (.medium, 112), (.large, 160), (.extraLarge, 200)
        ]
        for (size, artwork) in expected {
            for (width, count) in zip([CGFloat(780), 1080], columns[size]!) {
                let view = Rendered(MediaGalleryContent(items: items, iconSize: size), width: width)
                let row = try await view.wait(for: "\(size) thumbnails at \(Int(width))") { picture in
                    let row = picture.firstRow(of: .magenta, in: view.detail)
                    return row.count == count ? row : nil
                }
                precondition(row.allSatisfy { abs($0.upperBound - $0.lowerBound - artwork) <= 2 },
                             "\(size) thumbnails must be \(artwork) pt wide: \(row)")
                view.close()
            }
        }
        for scheme in [ColorScheme.light, .dark] {
            let view = Rendered(MediaGalleryContent(items: items, iconSize: .extraLarge), width: 780, scheme: scheme)
            _ = try await view.wait(for: "the largest grid") { $0.bounds(of: .magenta, in: view.detail) }
            try view.snapshot("grid-extra-large-780-\(scheme)")
            view.close()
        }
    }

    // MARK: - List preview

    @MainActor static func checkListPreview(_ fixtures: Fixtures) async throws {
        let items = [item("Recording 2026-09-09 at 12.20.00.mov", fixtures.video, .recording),
                     item("Screenshot 2026-09-09 at 12.19.59.png", fixtures.screenshot, date: date - 1)]
        for scheme in [ColorScheme.light, .dark] {
            // Below the list at 780 and 1080 pt; beside it in the 1240 pt default window.
            for width: CGFloat in [780, 1080, 1240] {
                let view = Rendered(MediaGalleryContent(items: items, listView: true), width: width, scheme: scheme)
                let table = try await view.wait(for: "the list") { _ in view.table }
                let beside = width == MediaGalleryWindowSize.preferred.width
                let pane = beside
                    ? CGRect(x: 790, y: 0, width: 450, height: 650)
                    : CGRect(x: view.detail.minX, y: 340, width: view.detail.width, height: 310)
                precondition(view.picture().bounds(of: .magenta, in: pane) == nil, "nothing is selected yet")
                for (row, kind) in ["video", "screenshot"].enumerated() {
                    table.selectRowIndexes([row], byExtendingSelection: false)
                    let preview = try await view.wait(for: "the \(kind) preview at \(Int(width))") {
                        $0.bounds(of: .magenta, in: pane)
                    }
                    precondition(preview.width >= 192,
                                 "a \(kind) preview is at least three times a 64 pt icon: \(preview)")
                    precondition(abs(preview.width / preview.height - 16 / 9) < 0.05,
                                 "the whole \(kind) is shown, not clipped: \(preview)")
                    precondition(!beside || preview.width >= 390,
                                 "in the default window, a \(kind) preview beside the list is about 400 pt wide")
                    try view.snapshot("list-\(kind)-\(Int(width))-\(scheme)")
                    table.deselectAll(nil)
                    _ = try await view.wait(for: "an empty preview") {
                        $0.bounds(of: .magenta, in: pane) == nil ? true : nil
                    }
                }
                view.close()
            }
        }
    }

    // MARK: - Details

    /// Edits and exports change the file a capture shows, so its details must not repeat the stored size.
    @MainActor static func checkFileDetails(_ fixtures: Fixtures) async throws {
        let history = HistoryStore(storageDirectory: fixtures.root.appendingPathComponent("history"))
        let record = history.referenceCapture(at: fixtures.other)!
        precondition(record.pixelWidth == 640 && history.setBeautifiedPath(fixtures.screenshot.path, for: record.id))
        let edited = MediaGalleryItem.collect(history: history, edits: [], projects: [])[0]
        precondition(edited.previewURL.path == fixtures.screenshot.path)
        try await expect(edited, "1280 × 720 px", nil, "a beautified capture")

        let session = RecordingSession(directoryURL: fixtures.root.appendingPathComponent("Demo.bettershotrec"))
        try FileManager.default.createDirectory(at: session.directoryURL, withIntermediateDirectories: true)
        try FileManager.default.copyItem(at: fixtures.longerVideo, to: session.screenURL)
        let summary = RecordingProjectSummary(session: session, displayName: "Demo", createdAt: date, duration: 9,
            pixelSize: CGSize(width: 99, height: 99), isSaved: false, hasUnsavedDraft: false, sizeOnDisk: 0)
        let empty = HistoryStore(storageDirectory: fixtures.root.appendingPathComponent("empty"))
        let project = MediaGalleryItem.collect(history: empty, edits: [], projects: [summary])[0]
        try await expect(project, "1280 × 720 px", "1.5 s", "a project")
        try FileManager.default.copyItem(at: fixtures.video, to: session.finalURL)
        try await expect(project, "1280 × 720 px", "1.0 s", "a project cut in its export")

        // With no local file, the stored values are all there is.
        let shared = ScreenshotHistoryItem(id: UUID(), createdAt: date, updatedAt: date, fileName: "gone.mov",
            pixelWidth: 800, pixelHeight: 600, kind: .video, duration: 7, cloudURL: "https://example.com/s/gone")
        let unread = ScreenshotHistoryItem(id: UUID(), createdAt: date, updatedAt: date, fileName: "unread.png",
            pixelWidth: 0, pixelHeight: 0, cloudURL: "https://example.com/s/unread")
        let cloud = MediaGalleryItem.collect(history: empty, edits: [shared, unread], projects: [])
        try await expect(cloud.first { $0.kind == .recording }!, "800 × 600 px", "7.0 s", "a cloud-only video")
        try await expect(cloud.first { $0.kind == .screenshot }!, nil, nil, "a cloud-only item of unknown size")
    }

    @MainActor static func expect(_ item: MediaGalleryItem, _ dimensions: String?, _ duration: String?,
                                  _ name: String) async throws {
        let rows = await details(item).rows
        precondition(rows.first { $0.label == "Dimensions" }?.value == dimensions
                     && rows.first { $0.label == "Duration" }?.value == duration, "\(name): \(rows)")
    }

    @MainActor static func details(_ item: MediaGalleryItem) async -> MediaGalleryDetails {
        item.details(file: await MediaGalleryFileFacts(reading: .init(url: item.previewURL, kind: item.kind)))
    }

    /// Captures with the same name and picture read and render differently without being opened.
    @MainActor static func checkTellingApart(_ fixtures: Fixtures) async throws {
        let name = "Capture “same”"
        let pairs = [
            "screenshots a second apart": [item(name, fixtures.screenshot),
                                           item(name, fixtures.screenshot, date: date + 1)],
            "recordings with the same first frame": [item(name, fixtures.video, .recording),
                                                     item(name, fixtures.longerVideo, .recording)]
        ]
        for (what, pair) in pairs {
            let first = pair[0], second = pair[1]
            let (firstDetails, secondDetails) = (await details(first), await details(second))
            precondition(firstDetails != secondDetails, "\(what) must have different details")
            let picture = try await loadedPane(first)
            let again = try await loadedPane(first)
            let different = try await loadedPane(second)
            precondition(picture == again, "the same item renders the same")
            precondition(picture != different, "\(what) must look different in the preview")
        }
        // The middle is what a truncated name loses.
        let start = String(repeating: "long-name-", count: 8)
        let left = try await loadedPane(item(start + "1" + start, fixtures.screenshot))
        let right = try await loadedPane(item(start + "2" + start, fixtures.screenshot))
        precondition(left != right, "a long name is shown in full")
    }

    @MainActor static func loadedPane(_ item: MediaGalleryItem) async throws -> Picture {
        let view = Rendered(pane(item), width: 600, height: 280)
        defer { view.close() }
        _ = try await view.wait(for: "the preview of \(item.title)") { $0.bounds(of: .magenta) }
        return view.picture()
    }

    // MARK: - Pane states

    @MainActor static func checkPaneStates(_ fixtures: Fixtures) async throws {
        let gone = fixtures.root.appendingPathComponent("gone.png")
        var cloudOnly = item("Shared", gone)
        cloudOnly.cloudURL = URL(string: "https://example.com/s/gone")
        let states = [pane(nil), pane(nil, count: 2), pane(nil, count: 3), pane(cloudOnly)].map { pane in
            let view = Rendered(pane, width: 600, height: 280)
            defer { view.close() }
            return view.picture()
        }
        let blank = Rendered(MediaGalleryPreviewPane(item: nil, selectedCount: 0, layout: layout).hidden(),
                             width: 600, height: 280)
        defer { blank.close() }
        for (index, state) in (states + [blank.picture()]).enumerated() {
            precondition(!states.dropFirst(index + 1).contains(state),
                         "no selection, each count, and a cloud-only item each say something different")
        }
        let cloud = Rendered(MediaGalleryContent(items: [cloudOnly], listView: true, category: .cloudAll), width: 780)
        let list = try await cloud.wait(for: "the cloud list") { _ in cloud.table }
        let unselected = cloud.picture()
        list.selectRowIndexes([0], byExtendingSelection: false)
        _ = try await cloud.wait(for: "the cloud-only details") { $0 == unselected ? nil : true }
        try cloud.snapshot("list-cloud-only-780")
        cloud.close()

        // Selecting another item: the old picture must be gone before the new one has loaded.
        let view = Rendered(pane(item("first", fixtures.screenshot)), width: 600, height: 280)
        defer { view.close() }
        _ = try await view.wait(for: "the first preview") { $0.bounds(of: .magenta) }
        view.show(pane(item("second", fixtures.other)))
        precondition(view.picture().bounds(of: .magenta) == nil,
                     "the last item's picture must not sit beside this one's name")
        _ = try await view.wait(for: "the second preview") { $0.bounds(of: .cyan) }
    }

    static let layout = MediaGalleryPreviewLayout(available: CGSize(width: 600, height: 640))

    @MainActor static func pane(_ item: MediaGalleryItem?, count: Int = 1) -> MediaGalleryPreviewPane {
        MediaGalleryPreviewPane(item: item, selectedCount: item == nil && count == 1 ? 0 : count, layout: layout)
    }

    // MARK: - Kept choices

    /// Chooses through the toolbar's own menus, then opens a second gallery, as closing and reopening the window does.
    @MainActor static func checkKeptChoices(_ fixtures: Fixtures) async throws {
        HistoryStore.shared.referenceCapture(at: fixtures.screenshot)
        try await expectGallery(artwork: 64, "a first gallery") { gallery in
            try await choose("Icon Size", in: gallery) { $0.title == "Large" }
            try await waitForDefault("bs_mediaGalleryIconSize", "large")
        }
        try await expectGallery(artwork: 160, "the chosen size in a new gallery") { gallery in
            // The segments carry only images, so their menu items have no titles: icons, then list.
            try await choose("View", in: gallery) { $0 === $0.menu?.items.last }
            try await waitForDefault("bs_mediaGalleryViewMode", "list")
        }
        try await expectGallery(artwork: nil, "the list in a new gallery") { gallery in
            precondition(gallery.window.toolbar!.items.allSatisfy { $0.label != "Icon Size" },
                         "the list has no icon size to choose")
            try await choose("View", in: gallery) { $0 === $0.menu?.items.first }
            try await waitForDefault("bs_mediaGalleryViewMode", "icons")
        }
        try await expectGallery(artwork: 160, "the icons again, at the chosen size") { _ in }
        UserDefaults.standard.set("mosaic", forKey: "bs_mediaGalleryViewMode")
        UserDefaults.standard.set("gigantic", forKey: "bs_mediaGalleryIconSize")
        try await expectGallery(artwork: 64, "unknown stored choices") { _ in }
    }

    /// Opens a gallery showing icons `artwork` points wide, or the list when nil, and runs `body` on it.
    @MainActor static func expectGallery(artwork: CGFloat?, _ name: String,
                                         body: (Rendered) async throws -> Void) async throws {
        let gallery = Rendered(gallery: MediaGallery())
        defer { gallery.close() }
        if let artwork {
            let row = try await gallery.wait(for: name) { picture in
                picture.firstRow(of: .magenta, in: gallery.detail).first
            }
            precondition(abs(row.upperBound - row.lowerBound - artwork) <= 2, "\(name): \(row)")
            precondition(gallery.table == nil, "\(name) shows icons")
        } else {
            _ = try await gallery.wait(for: name) { _ in gallery.table }
        }
        try await body(gallery)
    }

    @MainActor static func choose(_ label: String, in gallery: Rendered,
                                  where matches: (NSMenuItem) -> Bool) async throws {
        let menu = try await poll("the toolbar's \(label) menu") {
            gallery.window.toolbar?.items.first { $0.label == label }?.menuFormRepresentation?.submenu
        }
        menu.delegate?.menuNeedsUpdate?(menu)
        guard let index = menu.items.firstIndex(where: matches) else {
            preconditionFailure("the \(label) menu lacks the choice")
        }
        menu.performActionForItem(at: index)
    }

    @MainActor static func waitForDefault(_ key: String, _ value: String) async throws {
        try await poll("\(key) to be \(value)") { UserDefaults.standard.string(forKey: key) == value ? true : nil }
    }
}
