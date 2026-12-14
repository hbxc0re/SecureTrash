import Darwin
import Foundation
import Security

public enum SecureEraseError: Error, LocalizedError, Sendable {
    case protectedOrInvalidPath(String)
    case ioError(path: String, code: Int32)
    case randomGenerationFailed(OSStatus)
    case cancelled

    public var errorDescription: String? {
        switch self {
        case .protectedOrInvalidPath(let reason):
            return reason
        case .ioError(let path, let code):
            let message = String(cString: strerror(code))
            return "Failed on \(URL(fileURLWithPath: path).lastPathComponent): \(message) (errno \(code))"
        case .randomGenerationFailed(let status):
            return "Cryptographic random generation failed (status \(status))"
        case .cancelled:
            return "Secure erase was cancelled."
        }
    }
}

public struct EraseProgress: Sendable {
    public let currentItemName: String
    public let currentPass: Int
    public let totalPasses: Int
    public let completedItems: Int
    public let totalItems: Int
    public let completedBytes: Int64
    public let totalBytes: Int64

    public var fractionCompleted: Double {
        if totalBytes > 0 {
            return min(1.0, max(0.0, Double(completedBytes) / Double(totalBytes)))
        }
        if totalItems > 0 {
            return min(1.0, max(0.0, Double(completedItems) / Double(totalItems)))
        }
        return 0.0
    }
}

public struct EraseItemFailure: Identifiable, Sendable {
    public let id = UUID()
    public let url: URL
    public let errorMessage: String
}

public struct EraseReport: Sendable {
    public let erasedItems: [URL]
    public let failures: [EraseItemFailure]
    public let filesShredded: Int
    public let bytesOverwritten: Int64
    public let wasCancelled: Bool
}

public final class SecureEraser: Sendable {
    private static let chunkSize = 1024 * 1024 // 1 MiB

    public init() {}

    public func erase(
        urls: [URL],
        method: EraseMethod,
        onProgress: (@Sendable (EraseProgress) -> Void)? = nil
    ) async -> EraseReport {
        var erasedItems: [URL] = []
        var failures: [EraseItemFailure] = []
        var filesShredded = 0
        var bytesOverwritten: Int64 = 0
        var wasCancelled = false

        var totalBytesAcrossTargets: Int64 = 0
        var inspected: [(url: URL, sizeBytes: Int64)] = []
        for url in urls {
            let standardized = url.standardizedFileURL
            let size = (try? PathSafety.inspect(url: standardized).sizeBytes) ?? 0
            totalBytesAcrossTargets += size * Int64(method.passCount)
            inspected.append((standardized, size))
        }

        var completedBytes: Int64 = 0
        let totalItems = inspected.count

        for (index, target) in inspected.enumerated() {
            if Task.isCancelled {
                wasCancelled = true
                break
            }

            do {
                let result = try eraseTarget(
                    at: target.url,
                    method: method,
                    completedItems: index,
                    totalItems: totalItems,
                    baseCompletedBytes: completedBytes,
                    totalBytes: totalBytesAcrossTargets,
                    onProgress: onProgress
                )
                completedBytes += result.bytesWritten
                bytesOverwritten += result.bytesWritten
                filesShredded += result.filesRemoved
                erasedItems.append(target.url)
            } catch SecureEraseError.cancelled {
                wasCancelled = true
                break
            } catch {
                failures.append(EraseItemFailure(
                    url: target.url,
                    errorMessage: error.localizedDescription
                ))
            }
        }

        onProgress?(EraseProgress(
            currentItemName: "",
            currentPass: method.passCount,
            totalPasses: method.passCount,
            completedItems: erasedItems.count,
            totalItems: totalItems,
            completedBytes: totalBytesAcrossTargets,
            totalBytes: totalBytesAcrossTargets
        ))

        return EraseReport(
            erasedItems: erasedItems,
            failures: failures,
            filesShredded: filesShredded,
            bytesOverwritten: bytesOverwritten,
            wasCancelled: wasCancelled
        )
    }

    private func eraseTarget(
        at url: URL,
        method: EraseMethod,
        completedItems: Int,
        totalItems: Int,
        baseCompletedBytes: Int64,
        totalBytes: Int64,
        onProgress: (@Sendable (EraseProgress) -> Void)?
    ) throws -> (bytesWritten: Int64, filesRemoved: Int) {
        if Task.isCancelled {
            throw SecureEraseError.cancelled
        }

        if let reason = PathSafety.rejectionReason(for: url) {
            throw SecureEraseError.protectedOrInvalidPath(reason)
        }

        var st = stat()
        guard lstat(url.path, &st) == 0 else {
            throw SecureEraseError.ioError(path: url.path, code: errno)
        }

        let fileType = st.st_mode & S_IFMT

        if fileType == S_IFLNK {
            try unlinkPath(url.path)
            return (0, 1)
        }

        if fileType == S_IFDIR {
            return try eraseDirectory(
                at: url,
                method: method,
                completedItems: completedItems,
                totalItems: totalItems,
                baseCompletedBytes: baseCompletedBytes,
                totalBytes: totalBytes,
                onProgress: onProgress
            )
        }

        if fileType == S_IFREG {
            let written = try shredRegularFile(
                at: url,
                size: Int64(st.st_size),
                method: method,
                completedItems: completedItems,
                totalItems: totalItems,
                baseCompletedBytes: baseCompletedBytes,
                totalBytes: totalBytes,
                onProgress: onProgress
            )
            return (written, 1)
        }

        // Special files (FIFOs, sockets, etc.) cannot be overwritten; unlink safely.
        try unlinkPath(url.path)
        return (0, 1)
    }

    private func eraseDirectory(
        at directoryURL: URL,
        method: EraseMethod,
        completedItems: Int,
        totalItems: Int,
        baseCompletedBytes: Int64,
        totalBytes: Int64,
        onProgress: (@Sendable (EraseProgress) -> Void)?
    ) throws -> (bytesWritten: Int64, filesRemoved: Int) {
        let entries: [URL]
        do {
            entries = try FileManager.default.contentsOfDirectory(
                at: directoryURL,
                includingPropertiesForKeys: nil,
                options: []
            )
        } catch {
            // Try relaxing permissions if user owns the directory without read/exec.
            chmod(directoryURL.path, 0o700)
            entries = try FileManager.default.contentsOfDirectory(
                at: directoryURL,
                includingPropertiesForKeys: nil,
                options: []
            )
        }

        var totalWritten: Int64 = 0
        var totalRemoved = 0

        for entry in entries {
            let subResult = try eraseTarget(
                at: entry,
                method: method,
                completedItems: completedItems,
                totalItems: totalItems,
                baseCompletedBytes: baseCompletedBytes + totalWritten,
                totalBytes: totalBytes,
                onProgress: onProgress
            )
            totalWritten += subResult.bytesWritten
            totalRemoved += subResult.filesRemoved
        }

        // Obfuscate directory name before removing it.
        let pathToRemove = renameToRandomName(at: directoryURL)
        if rmdir(pathToRemove) != 0 {
            chmod(pathToRemove, 0o700)
            if rmdir(pathToRemove) != 0 {
                throw SecureEraseError.ioError(path: directoryURL.path, code: errno)
            }
        }

        return (totalWritten, totalRemoved)
    }

    private func shredRegularFile(
        at url: URL,
        size: Int64,
        method: EraseMethod,
        completedItems: Int,
        totalItems: Int,
        baseCompletedBytes: Int64,
        totalBytes: Int64,
        onProgress: (@Sendable (EraseProgress) -> Void)?
    ) throws -> Int64 {
        let path = url.path
        var fd = open(path, O_RDWR)
        if fd < 0 && errno == EACCES {
            // Ensure owner read/write if it's a read-only user file.
            chmod(path, 0o600)
            fd = open(path, O_RDWR)
        }
        guard fd >= 0 else {
            throw SecureEraseError.ioError(path: path, code: errno)
        }

        var closed = false
        defer {
            if !closed {
                close(fd)
            }
        }

        var totalWrittenForFile: Int64 = 0
        var buffer = [UInt8](repeating: 0, count: Self.chunkSize)
        let displayName = url.lastPathComponent
        let totalPasses = method.passCount

        for (passIndex, pattern) in method.passes.enumerated() {
            if Task.isCancelled {
                throw SecureEraseError.cancelled
            }

            if size > 0 {
                if lseek(fd, 0, SEEK_SET) < 0 {
                    throw SecureEraseError.ioError(path: path, code: errno)
                }

                switch pattern {
                case .byte(let value):
                    buffer.withUnsafeMutableBytes { rawBuffer in
                        guard let base = rawBuffer.baseAddress else { return }
                        memset(base, Int32(value), Self.chunkSize)
                    }
                case .random:
                    break
                }

                var remaining = size
                while remaining > 0 {
                    if Task.isCancelled {
                        throw SecureEraseError.cancelled
                    }

                    let bytesToWrite = Int(min(Int64(Self.chunkSize), remaining))

                    if case .random = pattern {
                        let status = buffer.withUnsafeMutableBytes { rawBuffer in
                            SecRandomCopyBytes(kSecRandomDefault, bytesToWrite, rawBuffer.baseAddress!)
                        }
                        if status != errSecSuccess {
                            throw SecureEraseError.randomGenerationFailed(status)
                        }
                    }

                    try writeAll(fd: fd, buffer: buffer, count: bytesToWrite, path: path)
                    remaining -= Int64(bytesToWrite)
                    totalWrittenForFile += Int64(bytesToWrite)

                    onProgress?(EraseProgress(
                        currentItemName: displayName,
                        currentPass: passIndex + 1,
                        totalPasses: totalPasses,
                        completedItems: completedItems,
                        totalItems: totalItems,
                        completedBytes: baseCompletedBytes + totalWrittenForFile,
                        totalBytes: totalBytes
                    ))
                }
            } else {
                onProgress?(EraseProgress(
                    currentItemName: displayName,
                    currentPass: passIndex + 1,
                    totalPasses: totalPasses,
                    completedItems: completedItems,
                    totalItems: totalItems,
                    completedBytes: baseCompletedBytes,
                    totalBytes: totalBytes
                ))
            }

            syncDescriptor(fd)
        }

        if ftruncate(fd, 0) != 0 {
            throw SecureEraseError.ioError(path: path, code: errno)
        }
        syncDescriptor(fd)

        close(fd)
        closed = true

        let renamedPath = renameToRandomName(at: url)
        try unlinkPath(renamedPath)

        return totalWrittenForFile
    }

    private func writeAll(fd: Int32, buffer: [UInt8], count: Int, path: String) throws {
        var offset = 0
        try buffer.withUnsafeBytes { rawBuffer in
            guard let baseAddress = rawBuffer.baseAddress else { return }
            while offset < count {
                let written = write(fd, baseAddress.advanced(by: offset), count - offset)
                if written < 0 {
                    if errno == EINTR {
                        continue
                    }
                    throw SecureEraseError.ioError(path: path, code: errno)
                }
                offset += written
            }
        }
    }

    private func syncDescriptor(_ fd: Int32) {
        // F_FULLFSYNC asks the drive to flush its physical write cache on macOS.
        if fcntl(fd, F_FULLFSYNC) != 0 {
            fsync(fd)
        }
    }

    private func renameToRandomName(at url: URL) -> String {
        let parent = url.deletingLastPathComponent()
        for _ in 0..<8 {
            let randomName = ".st_\(UUID().uuidString.replacingOccurrences(of: "-", with: "").prefix(16))"
            let candidate = parent.appendingPathComponent(randomName).path
            if rename(url.path, candidate) == 0 {
                return candidate
            }
        }
        return url.path
    }

    private func unlinkPath(_ path: String) throws {
        if unlink(path) != 0 {
            let dir = URL(fileURLWithPath: path).deletingLastPathComponent().path
            chmod(dir, 0o700)
            if unlink(path) != 0 {
                throw SecureEraseError.ioError(path: path, code: errno)
            }
        }
    }
}
