import CryptoKit
import Darwin
import Foundation

struct CodexRolloutFile {
    private let handle: FileHandle
    private let identity: String
    let size: UInt64

    init(url: URL) throws {
        let descriptor = Darwin.open(url.path, O_RDONLY | O_NOFOLLOW | O_CLOEXEC | O_NONBLOCK)
        guard descriptor >= 0 else { throw CocoaError(.fileReadUnknown) }
        let handle = FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
        var info = stat()
        guard fstat(descriptor, &info) == 0, info.st_mode & S_IFMT == S_IFREG, info.st_size >= 0 else {
            throw CocoaError(.fileReadUnknown)
        }
        self.handle = handle
        size = UInt64(info.st_size)
        identity = "codex-rollout-v1:\(info.st_dev):\(info.st_ino):\(info.st_birthtimespec.tv_sec):\(info.st_birthtimespec.tv_nsec)"
    }

    static func sourceID(for url: URL) -> String {
        SHA256.hash(data: Data(url.standardizedFileURL.path.utf8)).description
    }

    func fingerprint(at position: UInt64) throws -> String {
        let window = min(position, 4_096)
        var digest = SHA256()
        digest.update(data: Data("\(identity):\(position)".utf8))
        for offset in [UInt64(0), position - window] where window > 0 {
            try handle.seek(toOffset: offset)
            guard let bytes = try handle.read(upToCount: Int(window)), bytes.count == Int(window) else {
                throw CocoaError(.fileReadCorruptFile)
            }
            digest.update(data: bytes)
        }
        return digest.finalize().description
    }

    // A nil line is an oversized, newline-terminated record. An unterminated tail stays unread until a later import.
    func readLines(_ consume: (Data?, UInt64) throws -> Bool) throws -> UInt64 {
        try handle.seek(toOffset: 0)
        let lineLimit = 2 * 1_024 * 1_024
        var line = Data()
        var oversized = false
        var offset: UInt64 = 0
        var lastComplete: UInt64 = 0

        while offset < size {
            try Task.checkCancellation()
            guard let chunk = try handle.read(upToCount: Int(min(size - offset, 65_536))), !chunk.isEmpty else {
                throw CocoaError(.fileReadCorruptFile)
            }
            var start = chunk.startIndex
            while start < chunk.endIndex {
                let end = chunk[start...].firstIndex(of: 10) ?? chunk.endIndex
                if !oversized {
                    if line.count + end - start > lineLimit {
                        oversized = true
                        line.removeAll(keepingCapacity: true)
                    } else {
                        line.append(chunk[start..<end])
                    }
                }
                guard end < chunk.endIndex else { break }
                try Task.checkCancellation()
                lastComplete = offset + UInt64(end - chunk.startIndex + 1)
                guard try consume(oversized ? nil : line, lastComplete) else { return lastComplete }
                line.removeAll(keepingCapacity: true)
                oversized = false
                start = end + 1
            }
            offset += UInt64(chunk.count)
        }
        return lastComplete
    }
}
