import Foundation

/// Media Gallery multi-select (#13): a plain click selects one item, Command
/// toggles, Shift selects the range from the anchor in display order, arrow
/// keys select one item while Shift-arrow extends from the anchor, filters
/// narrow the selection, and Batch Resize receives only the selected items it
/// can resize, in display order.
@main
enum MediaGallerySelectionCheck {
    static let visible = ["a", "b", "c", "d", "e"]

    static func main() {
        checkClicks()
        checkRanges()
        checkKeyboard()
        checkKeep()
        checkBatchSources()
        print("gallery selection: single click, command toggle, shift range, shift-arrow extend, "
            + "filter keep, batch sources in order")
    }

    static func checkClicks() {
        var selection = MediaGallerySelection()
        precondition(selection.ids.isEmpty && selection.single == nil)
        selection.click("b", visible: visible)
        precondition(selection.ids == ["b"] && selection.single == "b" && selection.anchor == "b")
        selection.click("d", visible: visible)
        precondition(selection.ids == ["d"], "a plain click replaces the selection")
        selection.click("b", visible: visible, command: true)
        precondition(selection.ids == ["b", "d"] && selection.single == nil, "Command adds an item")
        selection.click("d", visible: visible, command: true)
        precondition(selection.ids == ["b"], "Command removes a selected item")
        selection.select("e")
        precondition(selection.ids == ["e"] && selection.anchor == "e", "arrow keys select one item")
        selection.select(nil)
        precondition(selection.ids.isEmpty && selection.anchor == nil)
    }

    static func checkRanges() {
        var selection = MediaGallerySelection()
        selection.click("b", visible: visible)
        selection.click("d", visible: visible, shift: true)
        precondition(selection.ids == ["b", "c", "d"] && selection.anchor == "b", "Shift selects the range")
        selection.click("a", visible: visible, shift: true)
        precondition(selection.ids == ["a", "b"], "Shift re-ranges from the same anchor, backwards too")
        selection.click("e", visible: visible, command: true)
        selection.click("c", visible: visible, command: true, shift: true)
        precondition(selection.ids == ["a", "b", "c", "d", "e"], "Command-Shift adds the range to the selection")
        var fresh = MediaGallerySelection()
        fresh.click("c", visible: visible, shift: true)
        precondition(fresh.ids == ["c"] && fresh.anchor == "c", "Shift without an anchor selects one item")
    }

    static func checkKeyboard() {
        var selection = MediaGallerySelection()
        selection.select("b")
        precondition(selection.lead == "b")
        selection.move(to: "c", visible: visible, extend: true)
        precondition(selection.ids == ["b", "c"] && selection.anchor == "b" && selection.lead == "c",
                     "Shift-arrow extends from the anchor and moves the cursor: \(selection)")
        selection.move(to: "d", visible: visible, extend: true)
        precondition(selection.ids == ["b", "c", "d"] && selection.lead == "d", "Shift-arrow keeps extending")
        selection.move(to: "a", visible: visible, extend: true)
        precondition(selection.ids == ["a", "b"] && selection.anchor == "b" && selection.lead == "a",
                     "Shift-arrow past the anchor re-ranges backwards from it")
        selection.move(to: "e", visible: visible, extend: false)
        precondition(selection.ids == ["e"] && selection.anchor == "e" && selection.lead == "e",
                     "a plain arrow selects one item")
        var fresh = MediaGallerySelection()
        fresh.move(to: "c", visible: visible, extend: true)
        precondition(fresh.ids == ["c"] && fresh.anchor == "c" && fresh.lead == "c",
                     "Shift-arrow without an anchor selects one item")
        var clicked = MediaGallerySelection()
        clicked.click("a", visible: visible)
        clicked.click("c", visible: visible, shift: true)
        precondition(clicked.anchor == "a" && clicked.lead == "c", "a Shift-click moves the cursor, not the anchor")
        clicked.click("e", visible: visible, command: true)
        precondition(clicked.ids == ["a", "b", "c", "e"] && clicked.lead == "e",
                     "Add to Selection (a Command-click) moves the cursor")    }

    static func checkKeep() {
        var selection = MediaGallerySelection()
        selection.click("a", visible: visible)
        selection.click("c", visible: visible, command: true)
        selection.keep(["a", "b"])
        precondition(selection.ids == ["a"] && selection.anchor == nil && selection.lead == nil,
                     "hidden items leave the selection")
        var kept = MediaGallerySelection()
        kept.click("b", visible: visible)
        kept.click("d", visible: visible, shift: true)
        kept.keep(["b", "c"])
        precondition(kept.anchor == "b" && kept.lead == nil, "a hidden cursor clears while the anchor stays")
    }

    static func checkBatchSources() {
        struct Item { let id: String; let video: Bool; let available: Bool }
        let items = [Item(id: "a", video: false, available: true), Item(id: "b", video: true, available: true),
                     Item(id: "c", video: false, available: false), Item(id: "d", video: false, available: true),
                     Item(id: "e", video: false, available: true)]
        let sources = MediaGallerySelection.batchSources(items, ids: ["e", "a", "b", "c"], id: \.id) {
            $0.video || !$0.available ? nil : URL(fileURLWithPath: "/tmp/\($0.id).png")
        }
        precondition(sources.map(\.lastPathComponent) == ["a.png", "e.png"],
                     "only selected, available screenshots, in display order: \(sources)")
        precondition(MediaGallerySelection.batchSources(items, ids: [], id: \.id) { _ in nil }.isEmpty)
    }
}
