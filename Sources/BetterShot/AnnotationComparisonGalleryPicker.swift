//
//  AnnotationComparisonGalleryPicker.swift
//  BetterShot
//

import AppKit
import SwiftUI

/// The Media Gallery's screenshots, newest first, shown from the Second Image
/// section (#10). Choosing one makes it image 2.
struct AnnotationComparisonGalleryPicker: View {
    let choices: [ComparisonImageSources.Candidate]
    let onPick: (ComparisonImageSources.Candidate) -> Void

    private let columns = [GridItem(.adaptive(minimum: 84), spacing: 8)]

    var body: some View {
        VStack(alignment: .leading, spacing: InspectorMetrics.rowSpacing) {
            Text("Media Gallery")
                .font(.inspectorSectionHeader)

            if choices.isEmpty {
                Text("No other screenshots in the Media Gallery yet. Take a screenshot, or choose an image file.")
                    .font(.inspectorLabel)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                ScrollView {
                    LazyVGrid(columns: columns, spacing: 8) {
                        ForEach(choices) { choice in
                            AnnotationComparisonGalleryChoice(choice: choice) { onPick(choice) }
                        }
                    }
                }
                .scrollIndicators(.hidden)
                .frame(height: 280)
            }
        }
        .padding(12)
        .frame(width: 300, alignment: .topLeading)
    }
}

/// One screenshot: its thumbnail, decoded off the main actor, and its name.
private struct AnnotationComparisonGalleryChoice: View {
    let choice: ComparisonImageSources.Candidate
    let action: () -> Void

    @State private var thumbnail: NSImage?

    var body: some View {
        Button(action: action) {
            VStack(spacing: 4) {
                Group {
                    if let thumbnail {
                        Image(nsImage: thumbnail)
                            .resizable()
                            .scaledToFit()
                    } else {
                        Image(systemName: "photo")
                            .font(.system(size: 20))
                            .foregroundStyle(.secondary)
                    }
                }
                .frame(maxWidth: .infinity)
                .frame(height: 60)
                .background(Color.primary.opacity(0.05),
                            in: RoundedRectangle(cornerRadius: InspectorMetrics.fieldRadius))

                Text(choice.title)
                    .font(.inspectorLabel)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(choice.title)
        .accessibilityLabel("Use \(choice.title) as the second image")
        .task(id: choice.id) {
            let source = HistoryStore.ThumbnailSource(url: choice.url, kind: .screenshot)
            let decoded = await Task.detached(priority: .utility) {
                HistoryStore.decodeThumbnail(source, maxSize: 160)
            }.value
            guard !Task.isCancelled else { return }
            thumbnail = decoded
        }
    }
}
