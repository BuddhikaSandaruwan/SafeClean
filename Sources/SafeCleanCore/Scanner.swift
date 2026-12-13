import Foundation
import CoreServices

/// Finds cleanable items. Scanning only reads the disk; it never changes anything.
public struct Scanner: Sendable {
    public init() {}

    public func scan(_ definition: CategoryDefinition, resolver: AppOwnerResolver, now: Date = Date()) -> CategoryResult {
        let fm = FileManager.default
        var items: [CleanupItem] = []
        var denied: [URL] = []
        var anyRootExists = false
        let ownBundleID = Bundle.main.bundleIdentifier
        let runningRelated = definition.relatedAppBundleIDs.compactMap { resolver.runningAppName(bundleID: $0) }
        let relatedRunning = !runningRelated.isEmpty

        func add(_ url: URL, _ root: ScanRoot, lastActivity: Date? = nil) {
            let item = makeItem(url, root: root, definition: definition, resolver: resolver,
                                relatedAppRunning: relatedRunning, lastActivity: lastActivity)
            // Empty items free nothing, so they are not worth showing.
            // System-owned folders we can't read at all are usually protected by macOS and can't be removed.
            if item.size > 0 || (item.partiallyReadable && !definition.requiresAdmin) { items.append(item) }
        }

        for root in definition.roots {
            guard fm.fileExists(atPath: root.url.path) else { continue }
            anyRootExists = true

            switch root.mode {
            case .itself:
                add(root.url, root)

            case .children:
                guard let children = Self.listChildren(root.url, denied: &denied) else { continue }
                for child in children where child.lastPathComponent != ownBundleID {
                    add(child, root)
                }

            case .unusedChildren(let days):
                guard let children = Self.listChildren(root.url, denied: &denied) else { continue }
                let cutoff = now.addingTimeInterval(-Double(days) * 86_400)
                for child in children where !child.lastPathComponent.hasPrefix(".") {
                    guard let last = Self.lastActivity(child, includeLastOpened: true), last < cutoff else { continue }
                    add(child, root, lastActivity: last)
                }

            case .bundles(let ext, let maxDepth):
                for bundle in Self.findBundles(in: root.url, ext: ext, maxDepth: maxDepth, denied: &denied) {
                    add(bundle, root)
                }
            }
        }

        items.sort { $0.size > $1.size }
        return CategoryResult(definition: definition, items: items, accessDenied: denied,
                              anyRootExists: anyRootExists, runningRelatedApps: runningRelated)
    }

    private func makeItem(_ url: URL, root: ScanRoot, definition: CategoryDefinition, resolver: AppOwnerResolver,
                          relatedAppRunning: Bool, lastActivity: Date?) -> CleanupItem {
        let measured = Self.measure(url)
        let d = ItemDescriber.describe(url: url, root: root, definition: definition, resolver: resolver,
                                       relatedAppRunning: relatedAppRunning, isDirectory: measured.isDirectory)
        return CleanupItem(
            url: url,
            categoryID: definition.id,
            name: d.name,
            detail: d.detail,
            note: d.note,
            noteIsWarning: d.warning,
            size: measured.size,
            lastActivity: lastActivity ?? Self.lastActivity(url, includeLastOpened: false),
            ownerStatus: d.status,
            ownerName: d.ownerName,
            ownerAppURL: d.appURL,
            isDirectory: measured.isDirectory,
            partiallyReadable: measured.partial,
            suggested: d.suggested && !measured.partial && measured.size > 0,
            contents: measured.contents
        )
    }

    // MARK: - File system helpers

    static func listChildren(_ url: URL, denied: inout [URL]) -> [URL]? {
        do {
            let list = try FileManager.default.contentsOfDirectory(at: url, includingPropertiesForKeys: nil, options: [])
            return list.filter { ![".DS_Store", ".localized"].contains($0.lastPathComponent) }
        } catch {
            if isPermissionError(error) { denied.append(url) }
            return nil
        }
    }

    static func isPermissionError(_ error: Error) -> Bool {
        let ns = error as NSError
        let posixDenied = [Int(EPERM), Int(EACCES)]
        if ns.domain == NSCocoaErrorDomain && ns.code == NSFileReadNoPermissionError { return true }
        if ns.domain == NSPOSIXErrorDomain && posixDenied.contains(ns.code) { return true }
        if let underlying = ns.userInfo[NSUnderlyingErrorKey] as? NSError,
           underlying.domain == NSPOSIXErrorDomain, posixDenied.contains(underlying.code) { return true }
        return false
    }

    static func findBundles(in root: URL, ext: String, maxDepth: Int, denied: inout [URL]) -> [URL] {
        var found: [URL] = []
        var queue: [(URL, Int)] = [(root, 0)]
        while !queue.isEmpty {
            let (dir, level) = queue.removeFirst()
            guard level < maxDepth, let children = listChildren(dir, denied: &denied) else { continue }
            for child in children {
                if child.pathExtension == ext {
                    found.append(child)
                } else if (try? child.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true {
                    queue.append((child, level + 1))
                }
            }
        }
        return found
    }

    private final class Flag: @unchecked Sendable { var value = false }

    /// Disk space used (allocated size), split by kind of content. Symbolic links are not followed.
    static func measure(_ url: URL) -> (size: Int64, isDirectory: Bool, partial: Bool, contents: [ContentPart]) {
        let keys: Set<URLResourceKey> = [.isDirectoryKey, .isSymbolicLinkKey, .isRegularFileKey,
                                         .totalFileAllocatedSizeKey, .fileAllocatedSizeKey]
        guard let values = try? url.resourceValues(forKeys: keys) else { return (0, false, true, []) }
        let ownSize = Int64(values.totalFileAllocatedSize ?? values.fileAllocatedSize ?? 0)
        if values.isSymbolicLink == true || values.isDirectory != true {
            let kind = ContentKind.classify(fileName: url.lastPathComponent)
                ?? ContentKind.classify(folders: [url.deletingLastPathComponent().lastPathComponent])
            return (ownSize, false, false, ownSize > 0 ? [ContentPart(kind: kind, size: ownSize)] : [])
        }

        let rootPath = url.path
        let rootName = url.lastPathComponent
        var sizeByKind: [ContentKind: Int64] = [:]
        var kindByFolder: [String: ContentKind] = [:]

        let unreadable = Flag()
        var total: Int64 = 0
        let enumerator = FileManager.default.enumerator(
            at: url,
            includingPropertiesForKeys: Array(keys),
            options: [],
            errorHandler: { _, _ in
                unreadable.value = true
                return true
            })
        while let file = enumerator?.nextObject() as? URL {
            guard let v = try? file.resourceValues(forKeys: [.isRegularFileKey, .totalFileAllocatedSizeKey, .fileAllocatedSizeKey]),
                  v.isRegularFile == true else { continue }
            let size = Int64(v.totalFileAllocatedSize ?? v.fileAllocatedSize ?? 0)
            total += size

            let folder = file.deletingLastPathComponent().path
            var kind: ContentKind
            if let known = kindByFolder[folder] {
                kind = known
            } else {
                var folders = [rootName]
                if folder.hasPrefix(rootPath + "/") {
                    folders += folder.dropFirst(rootPath.count + 1).split(separator: "/").map(String.init)
                }
                kind = ContentKind.classify(folders: folders)
                kindByFolder[folder] = kind
            }
            if kind == .other, let byName = ContentKind.classify(fileName: file.lastPathComponent) { kind = byName }
            sizeByKind[kind, default: 0] += size
        }
        let contents = sizeByKind.filter { $0.value > 0 }
            .map { ContentPart(kind: $0.key, size: $0.value) }
            .sorted { $0.size > $1.size }
        return (total, true, unreadable.value, contents)
    }

    /// Latest of: modified, added to its folder, and (optionally) last opened according to Spotlight.
    static func lastActivity(_ url: URL, includeLastOpened: Bool) -> Date? {
        let values = try? url.resourceValues(forKeys: [.contentModificationDateKey, .addedToDirectoryDateKey])
        var dates = [values?.contentModificationDate, values?.addedToDirectoryDate].compactMap { $0 }
        if includeLastOpened,
           let item = MDItemCreateWithURL(kCFAllocatorDefault, url as CFURL),
           let lastUsed = MDItemCopyAttribute(item, kMDItemLastUsedDate) as? Date {
            dates.append(lastUsed)
        }
        return dates.max()
    }
}
