//
//  MediaGallerySelection.swift
//  BetterShot
//
//  Media Gallery multi-select (#13): Finder-style clicks and arrow keys in the
//  icon view and the screenshots a selection sends to Batch Resize.
//  Foundation-only, so the standalone check compiles it alone.
//

import Foundation

nonisolated struct MediaGallerySelection: Equatable, Sendable {
    var ids: Set<String> = []
    /// The item a Shift-click or Shift-arrow extends from: the last item clicked without Shift.
    var anchor: String?
    /// The keyboard cursor arrow keys move from: the item last clicked, selected, or moved to.
    var lead: String?

    /// A plain click selects only `id`; Command toggles it; Shift selects the
    /// visible range from the anchor to `id`, adding to the selection when
    /// Command is also held. `visible` is the gallery's display order.
    mutating func click(_ id: String, visible: [String], command: Bool = false, shift: Bool = false) {
        if shift, let anchor, let start = visible.firstIndex(of: anchor), let end = visible.firstIndex(of: id) {
            let range = Set(visible[min(start, end)...max(start, end)])
            ids = command ? ids.union(range) : range
            lead = id
            return
        }
        if command {
            if ids.remove(id) == nil { ids.insert(id) }
        } else {
            ids = [id]
        }
        anchor = id
        lead = id
    }

    /// Selects only `id`, as arrow keys and keyboard focus do.
    mutating func select(_ id: String?) {
        ids = id.map { [$0] } ?? []
        anchor = id
        lead = id
    }

    /// An arrow key moved the cursor to `id`: it selects only `id`, or with Shift
    /// (`extend`) selects the visible range from the anchor, like a Shift-click.
    mutating func move(to id: String, visible: [String], extend: Bool) {
        if extend {
            click(id, visible: visible, shift: true)
        } else {
            select(id)
        }
    }

    /// Drops items the gallery no longer shows, such as after a filter or a deletion.
    mutating func keep(_ visible: [String]) {
        ids.formIntersection(visible)
        if let anchor, !visible.contains(anchor) { self.anchor = nil }
        if let lead, !visible.contains(lead) { self.lead = nil }
    }

    /// The only selected item, for opening with Return or naming in the status bar.
    var single: String? { ids.count == 1 ? ids.first : nil }

    /// The files Batch Resize receives, in display order. `source` returns nil
    /// for items it cannot resize, such as videos or missing files.
    static func batchSources<Item>(_ visible: [Item], ids: Set<String>, id: (Item) -> String,
                                   source: (Item) -> URL?) -> [URL] {
        visible.filter { ids.contains(id($0)) }.compactMap(source)
    }
}
