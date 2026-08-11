import AppKit

extension NSPasteboard {
    /// Replaces the pasteboard's contents with a single string - the one-line clipboard action
    /// `ListView`'s row menu and `DatabaseDetailView`'s copy buttons both performed independently
    /// before this existed.
    static func copy(_ value: String) {
        general.clearContents()
        general.setString(value, forType: .string)
    }
}
