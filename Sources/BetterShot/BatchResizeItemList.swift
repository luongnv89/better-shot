//
//  BatchResizeItemList.swift
//  BetterShot
//
//  The Batch Resize window's image list (#12): each image with its original
//  and resized previews, its status, and Remove, Reveal, or Retry beside it.
//

import AppKit
import SwiftUI
import UniformTypeIdentifiers

// MARK: - Images

struct BatchResizeItemList: View {
    @Bindable var store: BatchResizeStore
    @State private var isDropTargeted = false

    var body: some View {
        let rows = store.session.results
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Text(rows.count == 1 ? "1 Image" : "\(rows.count) Images")
                    .font(.headline)
                    .accessibilityAddTraits(.isHeader)
                Spacer(minLength: 8)
                Button {
                    store.openSlideshow()
                } label: {
                    Label("Slideshow", systemImage: "photo.on.rectangle.angled")
                }
                .buttonStyle(EditorButtonStyle(bordered: true))
                .disabled(rows.isEmpty)
                .help("Step through the original and resized previews")
                Button("Add Images…", action: addImages)
                    .buttonStyle(EditorButtonStyle(bordered: true))
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            Divider()

            if !store.queued.queued.isEmpty {
                Label(queuedMessage(store.queued.queued.count), systemImage: "clock")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 8)
                Divider()
            }

            if rows.isEmpty {
                emptyState
            } else {
                ScrollView(.vertical, showsIndicators: false) {
                    LazyVStack(spacing: 8) {
                        ForEach(rows, id: \.item.id) { result in
                            BatchResizeRow(
                                result: result,
                                preview: store.previews[result.item.id],
                                previewFailure: store.previewFailures[result.item.id],
                                isEditing: store.isEditing,
                                canRetry: store.canRetry,
                                onOpen: { store.openSlideshow(at: result.item.id) },
                                onRemove: { store.remove(result.item.id) },
                                onRetry: { store.retry(result.item.id) }
                            )
                        }
                    }
                    .padding(12)
                }
            }
        }
        .dropDestination(for: URL.self) { urls, _ in
            let images = urls.filter(Self.isImage)
            store.add(images)
            return !images.isEmpty
        } isTargeted: { isDropTargeted = $0 }
        .overlay {
            if isDropTargeted {
                RoundedRectangle(cornerRadius: 10)
                    .strokeBorder(EditorChrome.accent, lineWidth: 2)
                    .padding(6)
                    .allowsHitTesting(false)
            }
        }
    }

    private var emptyState: some View {
        VStack(spacing: 10) {
            Image(systemName: "photo.stack")
                .font(.system(size: 34, weight: .light))
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
            Text("No images yet").font(.headline)
            Text("Drop images here, or add them, to resize them all to one size.")
                .font(.callout)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            Button("Add Images…", action: addImages)
                .buttonStyle(EditorButtonStyle(selected: true, horizontalPadding: 16))
        }
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func queuedMessage(_ count: Int) -> String {
        let images = count == 1 ? "1 image" : "\(count) images"
        return store.isRunning
            ? "\(images) will be added when this batch finishes."
            : "\(images) will be added when you edit the batch."
    }

    private func addImages() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = true
        panel.allowedContentTypes = [.image]
        panel.prompt = "Add"
        panel.begin { response in
            guard response == .OK else { return }
            store.add(panel.urls)
        }
    }

    nonisolated private static func isImage(_ url: URL) -> Bool {
        UTType(filenameExtension: url.pathExtension)?.conforms(to: .image) == true
    }
}

private struct BatchResizeRow: View {
    let result: BatchResult
    let preview: BatchResizePreview?
    let previewFailure: String?
    let isEditing: Bool
    /// False while a batch runs, when Retry would do nothing.
    let canRetry: Bool
    let onOpen: () -> Void
    let onRemove: () -> Void
    let onRetry: () -> Void

    private var name: String { result.item.source.lastPathComponent }

    var body: some View {
        HStack(spacing: 10) {
            Button(action: onOpen) {
                HStack(spacing: 6) {
                    BatchResizeThumbnail(image: preview?.original, failed: previewFailure != nil)
                    Image(systemName: "arrow.right")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(.secondary)
                    BatchResizeThumbnail(image: preview?.resized, failed: previewFailure != nil)
                }
            }
            .buttonStyle(.plain)
            .help("Compare the original and resized previews")
            .accessibilityLabel("Compare \(name) before and after")

            VStack(alignment: .leading, spacing: 3) {
                Text(name)
                    .font(.system(size: 12, weight: .medium))
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .help(result.item.source.path)
                if let size = preview?.originalSize {
                    Text(AnnotationCanvasSize.title(width: Int(size.width), height: Int(size.height)))
                        .font(.system(size: 10.5).monospacedDigit())
                        .foregroundStyle(.secondary)
                }
                status
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            trailingAction
        }
        .padding(8)
        .studioEffectCard()
    }

    @ViewBuilder
    private var status: some View {
        switch result.status {
        case .pending:
            if let previewFailure {
                statusLabel(previewFailure, icon: "exclamationmark.triangle.fill", tint: .orange)
            } else if !isEditing {
                statusLabel("Waiting", icon: "clock", tint: .secondary)
            }
        case .working:
            HStack(spacing: 5) {
                ProgressView().controlSize(.mini)
                Text("Resizing…").font(.system(size: 11)).foregroundStyle(.secondary)
            }
        case .written(let url):
            statusLabel("Saved as \(url.lastPathComponent)", icon: "checkmark.circle.fill", tint: .green)
        case .failed(let message):
            statusLabel(message, icon: "exclamationmark.triangle.fill", tint: .orange, wraps: true)
        case .cancelled:
            statusLabel("Cancelled", icon: "xmark.circle", tint: .secondary)
        }
    }

    /// `wraps` shows the whole text (a failure's reason) instead of two lines.
    private func statusLabel(_ text: String, icon: String, tint: Color, wraps: Bool = false) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 4) {
            Image(systemName: icon).foregroundStyle(tint).accessibilityHidden(true)
            Text(text)
                .foregroundStyle(.secondary)
                .lineLimit(wraps ? nil : 2)
                .fixedSize(horizontal: false, vertical: wraps)
        }
        .font(.system(size: 11))
        .help(text)
    }

    @ViewBuilder
    private var trailingAction: some View {
        if isEditing {
            Button(action: onRemove) {
                Image(systemName: "minus.circle")
            }
            .buttonStyle(EditorButtonStyle(horizontalPadding: 8))
            .help("Remove from the batch")
            .accessibilityLabel("Remove \(name)")
        } else if case .written(let url) = result.status {
            Button("Reveal") { NSWorkspace.shared.activateFileViewerSelecting([url]) }
                .buttonStyle(EditorButtonStyle(horizontalPadding: 8, bordered: true))
                .help("Show in Finder")
                .accessibilityLabel("Reveal \(url.lastPathComponent) in Finder")
        } else if canRetry && result.status.isRetryable {
            Button("Retry", action: onRetry)
                .buttonStyle(EditorButtonStyle(horizontalPadding: 8, bordered: true))
                .accessibilityLabel("Retry \(name)")
        }
    }
}

/// A preview at its own aspect ratio on a quiet tile; a spinner while it renders.
struct BatchResizeThumbnail: View {
    let image: CGImage?
    var failed = false
    var size = CGSize(width: 72, height: 54)

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 4, style: .continuous)
                .fill(Color.primary.opacity(0.05))
            if let image {
                Image(decorative: image, scale: 1)
                    .resizable()
                    .interpolation(.high)
                    .scaledToFit()
                    .padding(2)
            } else if failed {
                Image(systemName: "photo")
                    .foregroundStyle(.tertiary)
                    .accessibilityHidden(true)
            } else {
                ProgressView().controlSize(.small)
            }
        }
        .frame(width: size.width, height: size.height)
    }
}
