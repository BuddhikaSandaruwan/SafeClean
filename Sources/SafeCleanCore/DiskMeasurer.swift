import Foundation
import Darwin

/// Measures a folder the way `du` does: space actually allocated on disk, symlinks not followed,
/// never crossing onto another volume, hard-linked files counted once. It only reads.
public enum DiskMeasurer {
    public enum RootStatus: Sendable, Equatable {
        case ok, missing, denied
    }

    /// One item directly inside the measured folder.
    public struct Child: Sendable, Hashable {
        public let name: String
        public let url: URL
        public let isDirectory: Bool
        public internal(set) var size: Int64 = 0
        /// The biggest item inside this one (one level down), e.g. "vm_bundles".
        public internal(set) var biggestInside: String?
        public internal(set) var biggestInsideSize: Int64 = 0
        /// Some folders inside couldn't be read, so the real size may be larger.
        public internal(set) var partial = false
    }

    public struct Result: Sendable {
        public internal(set) var total: Int64 = 0
        /// Biggest first.
        public internal(set) var children: [Child] = []
        public internal(set) var rootStatus: RootStatus = .ok
        /// Folders that couldn't be read (only the first few are kept).
        public internal(set) var unreadable: [URL] = []
        public internal(set) var unreadableCount = 0
        public var partial: Bool { unreadableCount > 0 }
    }

    private struct FileKey: Hashable {
        let device: Int32
        let inode: UInt64
    }

    /// Measures `root` and each item directly inside it. `include` decides which of those items count.
    public static func measure(_ root: URL, include: (String) -> Bool = { _ in true }) -> Result {
        var result = Result()

        var info = stat()
        if lstat(root.path, &info) != 0 {
            result.rootStatus = (errno == EPERM || errno == EACCES) ? .denied : .missing
            return result
        }
        // A file (or a link) on its own: just its size.
        if (info.st_mode & S_IFMT) != S_IFDIR {
            result.total = Int64(info.st_blocks) * 512
            return result
        }

        guard let cPath = strdup(root.path) else { return result }
        defer { free(cPath) }
        var argv: [UnsafeMutablePointer<CChar>?] = [cPath, nil]
        guard let fts = fts_open(&argv, FTS_PHYSICAL | FTS_XDEV | FTS_NOCHDIR, nil) else {
            result.rootStatus = .denied
            return result
        }
        defer { fts_close(fts) }

        var children: [Child] = []
        var inside: [[String: Int64]] = []
        var current: Int?
        var currentInside: String?
        var seenLinks = Set<FileKey>()
        var visited = 0

        while let entry = fts_read(fts) {
            visited += 1
            if visited % 4096 == 0, Task.isCancelled { break }

            let e = entry.pointee
            let kind = Int32(e.fts_info)
            let level = Int(e.fts_level)
            if kind == FTS_DP || kind == FTS_DOT || kind == FTS_DC { continue }

            if level == 0 {
                if kind == FTS_DNR || kind == FTS_ERR || kind == FTS_NS {
                    let code = e.fts_errno
                    result.rootStatus = (code == EPERM || code == EACCES) ? .denied : .missing
                    return result
                }
            } else if level == 1 {
                let name = lastComponent(e.fts_path)
                // fts reports an unreadable folder twice: first as a folder, then as FTS_DNR.
                if kind == FTS_DNR, let c = current, children[c].name == name {
                    children[c].partial = true
                    result.unreadableCount += 1
                    if result.unreadable.count < 20 { result.unreadable.append(children[c].url) }
                    continue
                }
                guard include(name) else {
                    if kind == FTS_D { _ = fts_set(fts, entry, Int32(FTS_SKIP)) }
                    current = nil
                    continue
                }
                let isDirectory = kind == FTS_D || kind == FTS_DNR
                children.append(Child(name: name,
                                      url: root.appendingPathComponent(name, isDirectory: isDirectory),
                                      isDirectory: isDirectory))
                inside.append([:])
                current = children.count - 1
                currentInside = nil
            } else if level == 2 {
                currentInside = lastComponent(e.fts_path)
            }
            if level >= 1 && current == nil { continue }

            if kind == FTS_DNR || kind == FTS_ERR {
                result.unreadableCount += 1
                if result.unreadable.count < 20, let path = e.fts_path {
                    result.unreadable.append(URL(fileURLWithPath: String(cString: path)))
                }
                if let c = current { children[c].partial = true }
            }
            // An unreadable folder was already counted when it was first reported.
            guard kind != FTS_NS, kind != FTS_ERR, kind != FTS_DNR, let statPointer = e.fts_statp else { continue }
            let s = statPointer.pointee
            if s.st_nlink > 1 && (s.st_mode & S_IFMT) != S_IFDIR {
                guard seenLinks.insert(FileKey(device: s.st_dev, inode: s.st_ino)).inserted else { continue }
            }

            let size = Int64(s.st_blocks) * 512
            result.total += size
            if level >= 1, let c = current {
                children[c].size += size
                if level >= 2, let name = currentInside { inside[c][name, default: 0] += size }
            }
        }

        for index in children.indices {
            if let biggest = inside[index].max(by: { $0.value < $1.value }) {
                children[index].biggestInside = biggest.key
                children[index].biggestInsideSize = biggest.value
            }
        }
        result.children = children.sorted { $0.size > $1.size }
        return result
    }

    /// Space used by one mounted volume (e.g. "/" for macOS itself), as `df` shows it.
    /// On APFS all volumes share one container, so this asks the volume itself rather than
    /// subtracting free space (which belongs to the whole container).
    public static func volumeUsed(_ path: String) -> Int64? {
        var request = attrlist()
        request.bitmapcount = u_short(ATTR_BIT_MAP_COUNT)
        request.volattr = attrgroup_t(ATTR_VOL_INFO) | attrgroup_t(ATTR_VOL_SPACEUSED)
        var buffer = [UInt8](repeating: 0, count: 32)
        let status = buffer.withUnsafeMutableBytes { raw in
            getattrlist(path, &request, raw.baseAddress, raw.count, 0)
        }
        guard status == 0 else { return nil }
        // Layout: UInt32 total length, then the 64-bit space used.
        let used = buffer.withUnsafeBytes { $0.loadUnaligned(fromByteOffset: 4, as: Int64.self) }
        return used >= 0 ? used : nil
    }

    private static func lastComponent(_ path: UnsafeMutablePointer<CChar>?) -> String {
        guard let path else { return "" }
        return (String(cString: path) as NSString).lastPathComponent
    }
}
