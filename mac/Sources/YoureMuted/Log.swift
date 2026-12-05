import Foundation

/// Appends plain lines to ~/Library/Logs/YoureMuted.log. Only changes are logged,
/// so the file stays small; it is cut back when it passes 1 MB.
enum Log {
    static let url = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Library/Logs/YoureMuted.log")
    private static let queue = DispatchQueue(label: "log")
    private static let stamp: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd HH:mm:ss"
        return f
    }()

    static func info(_ message: String) {
        let line = "\(stamp.string(from: Date())) \(message)\n"
        queue.async {
            let fm = FileManager.default
            if let size = (try? fm.attributesOfItem(atPath: url.path))?[.size] as? Int, size > 1_000_000,
               let old = try? String(contentsOf: url, encoding: .utf8) {
                try? String(old.suffix(200_000)).write(to: url, atomically: true, encoding: .utf8)
            }
            if !fm.fileExists(atPath: url.path) { fm.createFile(atPath: url.path, contents: nil) }
            guard let handle = try? FileHandle(forWritingTo: url) else { return }
            defer { try? handle.close() }
            _ = try? handle.seekToEnd()
            try? handle.write(contentsOf: Data(line.utf8))
        }
    }

    /// Wait for queued lines to be written (used before the process exits).
    static func flush() { queue.sync {} }
}
