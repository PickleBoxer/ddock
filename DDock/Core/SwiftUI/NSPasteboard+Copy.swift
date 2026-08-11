import AppKit

extension NSPasteboard {
    static func copy(_ value: String) {
        general.clearContents()
        general.setString(value, forType: .string)
    }
}
