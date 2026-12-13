import Foundation

public extension Int64 {
    /// "1.2 GB", using the same units as Finder.
    var byteString: String {
        ByteCountFormatter.string(fromByteCount: self, countStyle: .file)
    }
}

public extension URL {
    /// Path with the home folder shown as "~".
    var tildePath: String {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        let full = path
        if full == home { return "~" }
        if full.hasPrefix(home + "/") { return "~" + full.dropFirst(home.count) }
        return full
    }
}

public struct DiskInfo: Sendable {
    public let name: String
    public let total: Int64
    public let available: Int64
    public var used: Int64 { max(total - available, 0) }

    public static func current() -> DiskInfo? {
        let home = FileManager.default.homeDirectoryForCurrentUser
        let keys: Set<URLResourceKey> = [
            .volumeTotalCapacityKey,
            .volumeAvailableCapacityForImportantUsageKey,
            .volumeAvailableCapacityKey,
        ]
        guard let values = try? home.resourceValues(forKeys: keys),
              let total = values.volumeTotalCapacity else { return nil }
        let available = values.volumeAvailableCapacityForImportantUsage
            ?? Int64(values.volumeAvailableCapacity ?? 0)
        let rootName = try? URL(fileURLWithPath: "/").resourceValues(forKeys: [.volumeLocalizedNameKey]).volumeLocalizedName
        return DiskInfo(name: rootName ?? "Startup Disk", total: Int64(total), available: available)
    }
}
