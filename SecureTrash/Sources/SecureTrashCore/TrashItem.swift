import Foundation

public struct StagedTrashItem: Identifiable, Hashable, Sendable {
    public let id: UUID
    public let url: URL
    public let name: String
    public let isDirectory: Bool
    public let isSymlink: Bool
    public let sizeBytes: Int64
    public let fileCount: Int
    public let addedAt: Date

    public init(
        id: UUID = UUID(),
        url: URL,
        name: String,
        isDirectory: Bool,
        isSymlink: Bool,
        sizeBytes: Int64,
        fileCount: Int,
        addedAt: Date = Date()
    ) {
        self.id = id
        self.url = url
        self.name = name
        self.isDirectory = isDirectory
        self.isSymlink = isSymlink
        self.sizeBytes = sizeBytes
        self.fileCount = fileCount
        self.addedAt = addedAt
    }

    public var standardizedPath: String {
        url.standardizedFileURL.path
    }
}

public enum PathSafety {
    /// Paths that must never be staged or erased directly.
    public static func rejectionReason(for url: URL) -> String? {
        let standardized = url.standardizedFileURL
        let path = standardized.path

        let protectedExact: Set<String> = [
            "/",
            "/Applications",
            "/bin",
            "/cores",
            "/dev",
            "/etc",
            "/home",
            "/Library",
            "/Network",
            "/opt",
            "/private",
            "/sbin",
            "/System",
            "/tmp",
            "/Users",
            "/usr",
            "/var",
            "/Volumes",
            NSHomeDirectory(),
            URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Desktop").path,
            URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Documents").path,
            URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Downloads").path,
            URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library").path
        ]

        if protectedExact.contains(path) {
            return "Protected system or user root folder cannot be erased: \(path)"
        }

        if path.hasPrefix("/System/") || path == "/System" {
            return "System-protected path cannot be erased: \(path)"
        }

        var st = stat()
        if lstat(path, &st) != 0 {
            return "Item no longer exists on disk: \(url.lastPathComponent)"
        }

        return nil
    }

    public static func inspect(url: URL) throws -> StagedTrashItem {
        let standardized = url.standardizedFileURL
        if let reason = rejectionReason(for: standardized) {
            throw SecureEraseError.protectedOrInvalidPath(reason)
        }

        var st = stat()
        guard lstat(standardized.path, &st) == 0 else {
            throw SecureEraseError.ioError(path: standardized.path, code: errno)
        }

        let mode = st.st_mode & S_IFMT
        if mode == S_IFLNK {
            return StagedTrashItem(
                url: standardized,
                name: standardized.lastPathComponent,
                isDirectory: false,
                isSymlink: true,
                sizeBytes: 0,
                fileCount: 1
            )
        }

        if mode == S_IFDIR {
            let summary = summarizeDirectory(at: standardized)
            return StagedTrashItem(
                url: standardized,
                name: standardized.lastPathComponent,
                isDirectory: true,
                isSymlink: false,
                sizeBytes: summary.totalBytes,
                fileCount: max(1, summary.fileCount)
            )
        }

        return StagedTrashItem(
            url: standardized,
            name: standardized.lastPathComponent,
            isDirectory: false,
            isSymlink: false,
            sizeBytes: Int64(st.st_size),
            fileCount: 1
        )
    }

    private static func summarizeDirectory(at url: URL) -> (totalBytes: Int64, fileCount: Int) {
        var totalBytes: Int64 = 0
        var fileCount = 0

        guard let entries = try? FileManager.default.contentsOfDirectory(
            at: url,
            includingPropertiesForKeys: nil,
            options: []
        ) else {
            return (0, 0)
        }

        for entry in entries {
            var st = stat()
            guard lstat(entry.path, &st) == 0 else { continue }
            let mode = st.st_mode & S_IFMT
            if mode == S_IFLNK {
                fileCount += 1
            } else if mode == S_IFDIR {
                let sub = summarizeDirectory(at: entry)
                totalBytes += sub.totalBytes
                fileCount += sub.fileCount
            } else if mode == S_IFREG {
                totalBytes += Int64(st.st_size)
                fileCount += 1
            }
        }

        return (totalBytes, fileCount)
    }
}
