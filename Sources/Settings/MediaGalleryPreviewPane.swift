import AVFoundation
import SwiftUI

/// What the previewed file itself says. An edit or export can differ from the stored capture.
nonisolated struct MediaGalleryFileFacts: Sendable {
    var pixelSize: CGSize?
    var duration: Double?

    init(reading source: HistoryStore.ThumbnailSource) async {
        let kind = CaptureKind.resolved(for: source.url, fallback: source.kind)
        let size = HistoryStore.pixelSize(of: source.url, kind: kind)
        pixelSize = MediaGalleryItem.knownSize(width: size.width, height: size.height)
        if kind == .recording {
            let seconds = try? await AVURLAsset(url: source.url).load(.duration).seconds
            duration = seconds.flatMap { $0.isFinite && $0 > 0 ? $0 : nil }
        }
    }
}

/// The list view's large preview of the selected item, with the details that tell similar captures apart (#47).
struct MediaGalleryPreviewPane: View {
    let item: MediaGalleryItem?
    let selectedCount: Int
    let layout: MediaGalleryPreviewLayout
    @State private var loaded: Loaded?

    private struct Loaded {
        let file: [String]
        let image: NSImage?
        let facts: MediaGalleryFileFacts
    }

    private struct Request: Equatable {
        let file: [String]
        let decodeSize: CGFloat
    }

    var body: some View {
        Group {
            if let item {
                preview(item)
            } else if selectedCount > 1 {
                message("\(selectedCount) items selected", systemImage: "square.stack")
            } else {
                message("Select an item to see a larger preview.", systemImage: "photo.on.rectangle")
            }
        }
        .frame(width: layout.pane.width, height: layout.pane.height)
        .task(id: item.map { Request(file: $0.fileKey, decodeSize: layout.decodeSize) }) { await load() }
    }

    private func message(_ text: String, systemImage: String) -> some View {
        VStack(spacing: 8) {
            Image(systemName: systemImage).font(.system(size: 28)).accessibilityHidden(true)
            Text(text).multilineTextAlignment(.center)
        }
        .foregroundStyle(.secondary)
        .padding(MediaGalleryPreviewLayout.padding)
    }

    private func preview(_ item: MediaGalleryItem) -> some View {
        // Another item's image or details must never show while this one's load.
        let current = loaded?.file == item.fileKey ? loaded : nil
        let stack = layout.isBeside
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: MediaGalleryPreviewLayout.padding))
            : AnyLayout(HStackLayout(alignment: .top, spacing: MediaGalleryPreviewLayout.padding))
        return stack {
            artwork(item, current: current)
                .frame(width: layout.image.width, height: layout.image.height)
            ScrollView { details(item.details(file: current?.facts)) }
                .id(item.id)
        }
        .padding(MediaGalleryPreviewLayout.padding)
    }

    private func artwork(_ item: MediaGalleryItem, current: Loaded?) -> some View {
        ZStack {
            if let image = current?.image {
                Image(nsImage: image).resizable().scaledToFit()
                    .overlay(alignment: .bottomTrailing) {
                        if item.kind == .recording {
                            Image(systemName: "play.circle.fill")
                                .symbolRenderingMode(.palette).foregroundStyle(.white, .black.opacity(0.7))
                                .font(.system(size: 32)).padding(8)
                        }
                    }
                    .shadow(color: .black.opacity(0.15), radius: 2, y: 1)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            } else if current != nil || !item.hasLocalFile {
                Image(systemName: item.kind == .recording ? "video" : "photo")
                    .font(.system(size: 64)).foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityElement(children: .ignore)
        .accessibilityAddTraits(.isImage)
        .accessibilityLabel(current?.image == nil ? "No preview of \(item.title)" : "Preview of \(item.title)")
    }

    private func details(_ details: MediaGalleryDetails) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(details.title)
                .font(.headline)
                .fixedSize(horizontal: false, vertical: true)
            Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: 12, verticalSpacing: 6) {
                ForEach(details.rows, id: \.label) { row in
                    GridRow {
                        Text(row.label).foregroundStyle(.secondary)
                        Text(row.value).fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            .font(.callout)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func load() async {
        guard let item, item.hasLocalFile else {
            loaded = nil
            return
        }
        let source = HistoryStore.ThumbnailSource(url: item.previewURL, kind: item.kind)
        let maxSize = layout.decodeSize
        // Moving through the list quickly cancels the decodes that have not started.
        let work = Task.detached(priority: .userInitiated) { () -> (NSImage?, MediaGalleryFileFacts)? in
            guard !Task.isCancelled else { return nil }
            let image = HistoryStore.decodeThumbnail(source, maxSize: maxSize)
            return (image, await MediaGalleryFileFacts(reading: source))
        }
        let result = await withTaskCancellationHandler { await work.value } onCancel: { work.cancel() }
        guard !Task.isCancelled, let (image, facts) = result else { return }
        loaded = Loaded(file: item.fileKey, image: image, facts: facts)
    }
}

extension MediaGalleryItem {
    /// Changes when the previewed file does, so an edit is decoded again.
    var fileKey: [String] { [previewURL.path, String(describing: modifiedAt)] }

    /// The previewed file's own size and length once read. The stored ones describe the capture before
    /// edits and exports, so they stand in only when there is no local file, as for a cloud-only share.
    func details(file: MediaGalleryFileFacts?) -> MediaGalleryDetails {
        MediaGalleryDetails(title: title, kind: kindLabel, date: createdAt,
                            pixelSize: hasLocalFile ? file?.pixelSize : storedPixelSize,
                            duration: hasLocalFile ? file?.duration : storedDuration)
    }

    /// Records store 0 × 0 when a file could not be read.
    nonisolated static func knownSize(width: Int, height: Int) -> CGSize? {
        width > 0 && height > 0 ? CGSize(width: width, height: height) : nil
    }
}
