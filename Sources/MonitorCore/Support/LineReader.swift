import Foundation

/// Reads complete lines appended to a file since `offset`, in fixed-size chunks.
/// An unfinished last line is left for the next read.
enum LineReader {
    static func read(_ url: URL, from offset: UInt64, containing needles: [String], chunk: Int = 1 << 20, _ body: (Data) -> Void) throws -> UInt64 {
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        try handle.seek(toOffset: offset)
        let needles = needles.map { Array($0.utf8) }
        var consumed = offset
        var carry = Data()
        while true {
            try Task.checkCancellation()
            let done = try autoreleasepool { () -> Bool in
                guard let data = try handle.read(upToCount: chunk), !data.isEmpty else { return true }
                let scanFrom = carry.count
                carry.append(data)
                var used = 0
                carry.withUnsafeBytes { raw in
                    guard let base = raw.baseAddress else { return }
                    var search = scanFrom
                    while search < raw.count, let hit = memchr(base + search, 0x0A, raw.count - search) {
                        let end = UnsafeRawPointer(hit) - base
                        if end > used, needles.contains(where: { memmem(base + used, end - used, $0, $0.count) != nil }) {
                            body(Data(bytes: base + used, count: end - used))
                        }
                        used = end + 1
                        search = used
                    }
                }
                if used > 0 { carry = Data(carry[(carry.startIndex + used)...]) }
                consumed += UInt64(used)
                return false
            }
            if done { return consumed }
        }
    }
}

/// Finds files that changed since their cursor and parses them a few at a time.
struct FileSweep: Sendable {
    struct Change: Sendable { var url: URL; var cursor: FileCursor }
    typealias Parser = @Sendable (Change) throws -> ([UsageRecord], [LimitReading], FileCursor)

    static func files(under roots: [URL], where accept: (URL) -> Bool) -> [URL] {
        roots.flatMap { root -> [URL] in
            guard let e = FileManager.default.enumerator(at: root, includingPropertiesForKeys: [.isRegularFileKey]) else { return [] }
            return e.compactMap { $0 as? URL }.filter(accept)
        }
    }

    static func changes(_ files: [URL], known: [String: FileCursor]) -> [Change] {
        files.compactMap { url in
            guard let a = try? FileManager.default.attributesOfItem(atPath: url.path), let size = a[.size] as? UInt64 else { return nil }
            let id = (a[.systemFileNumber] as? UInt64) ?? 0, modified = (a[.modificationDate] as? Date)?.timeIntervalSince1970 ?? 0
            var c = known[url.path] ?? FileCursor(path: url.path, offset: 0, fileID: id, modified: 0)
            if c.fileID == id, c.modified == modified { return nil }
            // Replaced or truncated: start over. Keys make rereading harmless.
            if c.fileID != id || c.offset > size { c = FileCursor(path: url.path, offset: 0, fileID: id, modified: 0) }
            c.modified = modified
            return Change(url: url, cursor: c)
        }
    }

    /// Saves after each file so an interrupted first import resumes where it stopped. Returns unreadable paths.
    static func run(_ changes: [Change], store: MonitorStore, width: Int = 4, parse: @escaping Parser) async throws -> Int {
        try await withThrowingTaskGroup(of: Bool.self) { group in
            var next = changes.makeIterator(), failures = 0
            func add() {
                guard let c = next.next() else { return }
                group.addTask {
                    do {
                        let (records, limits, cursor) = try parse(c)
                        try store.save(.init(records: records, limits: limits), cursors: [cursor])
                        return true
                    } catch is CocoaError { return false }
                }
            }
            for _ in 0..<width { add() }
            while let ok = try await group.next() { if !ok { failures += 1 }; add() }
            return failures
        }
    }
}
