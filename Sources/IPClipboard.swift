import AppKit

enum IPClipboard {
    @discardableResult static func copy(_ address:String, to pasteboard:NSPasteboard = .general)->Bool {
        pasteboard.clearContents()
        return pasteboard.setString(address,forType:.string)
    }
}
