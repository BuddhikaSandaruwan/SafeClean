import Foundation

public enum SafetyError: LocalizedError, Equatable {
    case protectedPath(String)
    case outsideAllowedFolders(String)
    case missing(String)

    public var errorDescription: String? {
        switch self {
        case .protectedPath(let path):
            return "Refused: \(path) is a protected folder."
        case .outsideAllowedFolders(let path):
            return "Refused: \(path) is not inside a folder SafeClean is allowed to clean."
        case .missing(let path):
            return "\(path) no longer exists."
        }
    }
}

/// Last check before anything is removed. An item is only allowed if it sits exactly where its
/// category says it should (for example directly inside ~/Library/Caches), never the folder itself,
/// and never a protected system or personal folder.
public enum SafetyGuard {
    static func protectedPaths() -> Set<String> {
        let home = FileManager.default.homeDirectoryForCurrentUser
        let homeFolders = ["", "Library", "Library/Caches", "Library/Logs", "Library/Application Support",
                           "Library/Developer", "Documents", "Desktop", "Downloads", "Pictures", "Movies",
                           "Music", "Public", "Applications", ".Trash"]
        var set = Set(homeFolders.map { normalized(home.appendingPathComponent($0)) })
        for path in ["/", "/Applications", "/System", "/Library", "/Library/Caches", "/Library/Logs",
                     "/Library/Application Support", "/Users", "/private", "/usr", "/bin", "/sbin", "/etc",
                     "/var", "/var/folders", "/opt", "/Volumes", "/cores"] {
            set.insert(normalized(URL(fileURLWithPath: path)))
        }
        if let hidden = CategoryCatalog.darwinUserCacheDir() {
            set.insert(normalized(hidden))
            set.insert(normalized(hidden.deletingLastPathComponent()))
        }
        set.insert(normalized(FileManager.default.temporaryDirectory))
        return set
    }

    /// Resolves symbolic links in the parent folders but keeps the last part as-is, so a link is
    /// removed as a link and never followed to its target.
    static func normalized(_ url: URL) -> String {
        let standardized = url.standardizedFileURL
        let last = standardized.lastPathComponent
        let parent = standardized.deletingLastPathComponent().resolvingSymlinksInPath().standardizedFileURL
        if last == "/" || last.isEmpty { return parent.path }
        return parent.appendingPathComponent(last).standardizedFileURL.path
    }

    static func fullyResolved(_ url: URL) -> String {
        url.resolvingSymlinksInPath().standardizedFileURL.path
    }

    public static func check(_ item: CleanupItem, in definition: CategoryDefinition) throws {
        let raw = item.url.path
        let components = item.url.pathComponents
        guard !components.contains(".."), !components.contains("."), item.url.isFileURL else {
            throw SafetyError.protectedPath(raw)
        }

        let itemPath = normalized(item.url)
        guard !protectedPaths().contains(itemPath) else {
            throw SafetyError.protectedPath(item.url.tildePath)
        }

        let parentPath = (itemPath as NSString).deletingLastPathComponent
        let allowed = definition.roots.contains { root in
            switch root.mode {
            case .itself:
                return itemPath == normalized(root.url)
            case .children, .unusedChildren:
                return parentPath == fullyResolved(root.url)
            case .bundles(let ext, let maxDepth):
                let rootPath = fullyResolved(root.url)
                guard itemPath.hasPrefix(rootPath + "/"), item.url.pathExtension == ext else { return false }
                let depth = itemPath.dropFirst(rootPath.count + 1).split(separator: "/").count
                return depth >= 1 && depth <= maxDepth
            }
        }
        guard allowed else { throw SafetyError.outsideAllowedFolders(item.url.tildePath) }

        // Check the link itself, not what it points to.
        let exists = (try? item.url.resourceValues(forKeys: [.isSymbolicLinkKey])) != nil
            || FileManager.default.fileExists(atPath: raw)
        guard exists else { throw SafetyError.missing(item.url.tildePath) }
    }
}
