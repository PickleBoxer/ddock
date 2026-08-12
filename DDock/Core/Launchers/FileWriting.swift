import Foundation

/// The subset of `FileManager`'s disk calls `TerminalLauncher` needs to stage a launch script or
/// Warp config - a seam so those calls can be substituted independently of the quoting logic that
/// builds their contents.
protocol FileWriting {
    func write(_ contents: String, to url: URL) throws
    func setPosixPermissions(_ permissions: Int, ofItemAt url: URL) throws
    func createDirectory(at url: URL) throws
}

struct LiveFileWriter: FileWriting {
    func write(_ contents: String, to url: URL) throws {
        try contents.write(to: url, atomically: true, encoding: .utf8)
    }

    func setPosixPermissions(_ permissions: Int, ofItemAt url: URL) throws {
        try FileManager.default.setAttributes([.posixPermissions: permissions], ofItemAtPath: url.path)
    }

    func createDirectory(at url: URL) throws {
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    }
}
