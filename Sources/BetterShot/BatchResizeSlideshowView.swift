//
//  BatchResizeSlideshowView.swift
//  BetterShot
//
//  Steps through the batch's before-and-after previews (#12). Previous and
//  Next follow the arrow keys and stop at the ends; Escape closes it. It
//  never advances on its own.
//

import SwiftUI

struct BatchResizeSlideshowView: View {
    @Bindable var store: BatchResizeStore

    var body: some View {
        if let slideshow = store.slideshow,
           let result = store.session.results.first(where: { $0.item.id == slideshow.current }) {
            let preview = store.previews[result.item.id]
            VStack(spacing: 0) {
                HStack(spacing: 10) {
                    Text(result.item.source.lastPathComponent)
                        .font(.headline)
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .accessibilityAddTraits(.isHeader)
                    Text("\(slideshow.index + 1) of \(slideshow.itemIDs.count)")
                        .font(.callout.monospacedDigit())
                        .foregroundStyle(.secondary)
                    Spacer(minLength: 8)
                    Button {
                        close()
                    } label: {
                        Image(systemName: "xmark")
                    }
                    .buttonStyle(EditorButtonStyle(horizontalPadding: 10))
                    .keyboardShortcut(.cancelAction)
                    .help("Close Slideshow (Esc)")
                    .accessibilityLabel("Close Slideshow")
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
                Divider()

                HStack(spacing: 16) {
                    pane("Original", image: preview?.original, detail: preview.map { preview in
                        let size = preview.originalSize
                        return AnnotationCanvasSize.title(width: Int(size.width), height: Int(size.height))
                    })
                    pane("Resized", image: preview?.resized, detail: store.target?.title)
                }
                .padding(16)
                .frame(maxWidth: .infinity, maxHeight: .infinity)

                Divider()
                HStack(spacing: 12) {
                    Button {
                        store.slideshow?.previous()
                    } label: {
                        Label("Previous", systemImage: "chevron.left")
                    }
                    .buttonStyle(EditorButtonStyle(bordered: true))
                    .keyboardShortcut(.leftArrow, modifiers: [])
                    .disabled(!slideshow.canGoBack)
                    .help("Previous image (Left Arrow)")
                    Spacer(minLength: 8)
                    if let failure = store.previewFailures[result.item.id] {
                        Label(failure, systemImage: "exclamationmark.triangle.fill")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                    Spacer(minLength: 8)
                    Button {
                        store.slideshow?.next()
                    } label: {
                        Label("Next", systemImage: "chevron.right")
                    }
                    .buttonStyle(EditorButtonStyle(bordered: true))
                    .keyboardShortcut(.rightArrow, modifiers: [])
                    .disabled(!slideshow.canGoForward)
                    .help("Next image (Right Arrow)")
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
            }
            .background(EditorChrome.workspace)
            .accessibilityAddTraits(.isModal)
            .onExitCommand(perform: close)
        }
    }

    private func close() {
        store.slideshow = nil
    }

    private func pane(_ title: String, image: CGImage?, detail: String?) -> some View {
        VStack(spacing: 8) {
            GeometryReader { proxy in
                BatchResizeThumbnail(image: image, failed: image == nil && store.slideshow.map {
                    store.previewFailures[$0.current] != nil
                } == true, size: proxy.size)
            }
            HStack(spacing: 6) {
                Text(title).font(.system(size: 12, weight: .semibold))
                if let detail {
                    Text(detail).font(.system(size: 11).monospacedDigit()).foregroundStyle(.secondary)
                }
            }
            .lineLimit(1)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(detail.map { "\(title), \($0)" } ?? title)
    }
}
