import Foundation
import CoreServices

/// One file or folder in the storage breakdown.
public struct StorageEntry: Identifiable, Sendable, Hashable {
    public var id: String { url.path }
    public let url: URL
    public let name: String
    public let size: Int64
    /// A normal folder you can look inside (not an app or other package).
    public let canOpen: Bool
    public let isApp: Bool
    /// The app this folder belongs to, when its name says so (e.g. "com.docker.docker" → Docker).
    public let ownerName: String?
    public let ownerAppURL: URL?
    public let note: String?
    public let biggestInside: String?
    public let biggestInsideSize: Int64
    /// For apps: when it was last opened, according to Spotlight.
    public let lastOpened: Date?
    /// Some folders inside couldn't be read.
    public let partial: Bool
}

public struct StorageAreaResult: Identifiable, Sendable {
    public var id: String { area.id }
    public let area: StorageArea
    public let size: Int64
    /// Biggest first.
    public let entries: [StorageEntry]
    /// Places macOS didn't let SafeClean read.
    public let denied: [URL]
    /// Some folders inside couldn't be read, so the real size may be larger.
    public let partial: Bool
    /// At least one of the area's places exists on this Mac.
    public let found: Bool
}

public struct FolderContents: Sendable {
    public let url: URL
    public let size: Int64
    public let entries: [StorageEntry]
    public let denied: Bool
    public let partial: Bool
}

/// Builds the storage breakdown. Only reads the disk.
public struct StorageAnalyzer: Sendable {
    public let home: URL

    public init(home: URL = FileManager.default.homeDirectoryForCurrentUser) {
        self.home = home
    }

    public func analyze(_ area: StorageArea, resolver: AppOwnerResolver) -> StorageAreaResult {
        switch area.source {
        case .volumes(let paths):
            let sizes = paths.compactMap { DiskMeasurer.volumeUsed($0) }
            return StorageAreaResult(area: area, size: sizes.reduce(0, +), entries: [], denied: [],
                                     partial: false, found: !sizes.isEmpty)

        case .folders(let roots):
            var total: Int64 = 0
            var entries: [StorageEntry] = []
            var denied: [URL] = []
            var partial = false
            var found = false
            for root in roots {
                let result = DiskMeasurer.measure(root.url, include: root.includes)
                switch result.rootStatus {
                case .missing: continue
                case .denied:
                    found = true
                    denied.append(root.url)
                    continue
                case .ok:
                    found = true
                }
                total += result.total
                partial = partial || result.partial
                entries += result.children.map { entry(for: $0, resolveOwners: area.namesAreApps, resolver: resolver) }
            }
            entries.sort { $0.size > $1.size }
            return StorageAreaResult(area: area, size: total, entries: entries, denied: denied,
                                     partial: partial, found: found)
        }
    }

    /// What's inside one folder, for looking deeper.
    public func contents(of folder: URL, resolver: AppOwnerResolver) -> FolderContents {
        let result = DiskMeasurer.measure(folder)
        let parent = folder.lastPathComponent
        let namesAreApps = ["Application Support", "Caches", "Containers", "Group Containers"].contains(parent)
        return FolderContents(
            url: folder, size: result.total,
            entries: result.children.map { entry(for: $0, resolveOwners: namesAreApps, resolver: resolver) },
            denied: result.rootStatus == .denied, partial: result.partial)
    }

    func entry(for child: DiskMeasurer.Child, resolveOwners: Bool, resolver: AppOwnerResolver) -> StorageEntry {
        let url = child.url
        let isApp = child.isDirectory && url.pathExtension.lowercased() == "app"
        let isPackage = child.isDirectory
            && ((try? url.resourceValues(forKeys: [.isPackageKey]).isPackage) ?? false)

        var ownerName: String?
        var ownerAppURL: URL?
        if isApp {
            ownerAppURL = url
        } else if resolveOwners {
            let owner = resolver.owner(forFolderNamed: child.name)
            if let name = owner.name, name.caseInsensitiveCompare(child.name) != .orderedSame {
                ownerName = name
            }
            ownerAppURL = owner.appURL
        }

        let name = isApp ? (child.name as NSString).deletingPathExtension
                         : (StorageNotes.displayName(for: url) ?? child.name)
        return StorageEntry(
            url: url, name: name, size: child.size,
            canOpen: child.isDirectory && !isPackage,
            isApp: isApp,
            ownerName: ownerName, ownerAppURL: ownerAppURL,
            note: StorageNotes.note(for: url, home: home),
            biggestInside: child.isDirectory && !isPackage ? child.biggestInside : nil,
            biggestInsideSize: child.biggestInsideSize,
            lastOpened: isApp ? Self.lastOpened(url) : nil,
            partial: child.partial)
    }

    /// A short explanation for well-known folders (e.g. ~/.gradle), if there is one.
    public func note(for url: URL) -> String? {
        StorageNotes.note(for: url, home: home)
    }

    static func lastOpened(_ url: URL) -> Date? {
        guard let item = MDItemCreateWithURL(kCFAllocatorDefault, url as CFURL) else { return nil }
        return MDItemCopyAttribute(item, kMDItemLastUsedDate) as? Date
    }
}
