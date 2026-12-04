import Foundation

/// Media Gallery multi-select (#13): a plain click selects one item, Command
/// toggles, Shift selects the range from the anchor in display order, arrow
/// keys and filters narrow the selection, and Batch Resize receives only the
/// selected items it can resize, in display order.
@main
enum MediaGallerySelectionCheck {
    static let visible = ["a", "b", "c", "d", "e"]

    static func main() {
        checkClicks()
        checkRanges()
        checkKeep()
        checkBatchSources()
        print("gallery selection: single click, command toggle, shift range, filter keep, batch sources in order")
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

    static func checkKeep() {
        var selection = MediaGallerySelection()
        selection.click("a", visible: visible)
        selection.click("c", visible: visible, command: true)
        selection.keep(["a", "b"])
        precondition(selection.ids == ["a"] && selection.anchor == nil, "hidden items leave the selection")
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
