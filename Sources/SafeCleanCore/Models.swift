import Foundation

/// How careful the user should be before removing a category.
public enum RiskLevel: Int, Comparable, CaseIterable, Sendable {
    case safe = 0
    case caution = 1
    case review = 2

    public static func < (lhs: RiskLevel, rhs: RiskLevel) -> Bool { lhs.rawValue < rhs.rawValue }

    public var title: String {
        switch self {
        case .safe: return "Safe to clean"
        case .caution: return "Use caution"
        case .review: return "Review carefully"
        }
    }

    public var explanation: String {
        switch self {
        case .safe: return "Re-created automatically. Removing it doesn't break anything."
        case .caution: return "Nothing breaks, but something gets slower once or has to be downloaded again."
        case .review: return "May contain things you want to keep. Check every item yourself."
        }
    }
}

/// What it takes to get removed data back.
public enum Recoverability: Sendable {
    case regenerates
    case redownloads
    case permanent

    public var title: String {
        switch self {
        case .regenerates: return "Re-created automatically by the app or macOS."
        case .redownloads: return "Downloaded again automatically when it's needed."
        case .permanent: return "Not re-created. Once the Trash is emptied it is gone, unless you have a backup."
        }
    }
}

/// A folder the scanner looks at, and how items are picked from it.
public struct ScanRoot: Sendable, Hashable {
    public enum Mode: Sendable, Hashable {
        /// Every item directly inside the folder becomes one item.
        case children
        /// The folder itself is one item.
        case itself
        /// Bundles with this extension, up to `maxDepth` folders deep (e.g. Xcode archives).
        case bundles(ext: String, maxDepth: Int)
        /// Direct children that haven't been opened or changed for `days` days.
        case unusedChildren(days: Int)
    }

    public let url: URL
    public let mode: Mode
    /// Display name (for `.itself`) or platform name (for device support folders).
    public let label: String?
    /// Item-specific impact note (for `.itself`).
    public let note: String?

    public init(_ url: URL, _ mode: Mode, label: String? = nil, note: String? = nil) {
        self.url = url
        self.mode = mode
        self.label = label
        self.note = note
    }
}

/// A kind of removable data, with plain-language explanations of what it is and what removing it does.
public struct CategoryDefinition: Identifiable, Sendable {
    public let id: String
    public let name: String
    public let symbol: String
    public let risk: RiskLevel
    public let recoverability: Recoverability
    /// One line for overview cards.
    public let summary: String
    public let whatItIs: String
    public let impact: String
    public let tip: String?
    public let roots: [ScanRoot]
    /// Apps that should be closed before cleaning (a warning is shown if they are running).
    public let relatedAppBundleIDs: [String]
    /// Items can only be erased, not moved to the Trash (they are already in the Trash).
    public let permanentOnly: Bool
    /// macOS only lets apps with Full Disk Access read these folders.
    public let needsFullDiskAccess: Bool
    /// System-owned: removed with administrator rights (macOS asks for the password) and erased directly.
    public var requiresAdmin: Bool = false
    /// Restarting the Mac after cleaning is recommended.
    public var recommendsRestart: Bool = false
    /// Low-risk items are selected automatically after a scan.
    public var autoSelect: Bool = true

    /// Removed directly instead of being moved to the Trash.
    public var erasesDirectly: Bool { permanentOnly || requiresAdmin }
}

public enum OwnerStatus: String, Sendable, Hashable {
    case running
    case installed
    case notInstalled
    case system
    case unknown
}

/// One thing that can be removed (a file, or a folder removed as a whole).
public struct CleanupItem: Identifiable, Hashable, Sendable {
    public var id: String { url.path }
    public let url: URL
    public let categoryID: String
    public let name: String
    public let detail: String?
    /// What removing this specific item means.
    public let note: String?
    public let noteIsWarning: Bool
    public let size: Int64
    public let lastActivity: Date?
    public let ownerStatus: OwnerStatus
    public let ownerName: String?
    public let ownerAppURL: URL?
    public let isDirectory: Bool
    /// Some files inside couldn't be read, so the size may be too small and removal may be partial.
    public let partiallyReadable: Bool
    /// Pre-selected after a scan because it's low risk.
    public let suggested: Bool
    /// What's inside, by kind, biggest first.
    public var contents: [ContentPart] = []

    /// Folder of the app this belongs to, for matching an app's items across categories.
    public var ownerKey: String? { ownerAppURL?.standardizedFileURL.path }
}

public struct CategoryResult: Sendable {
    public let definition: CategoryDefinition
    public var items: [CleanupItem]
    /// Folders macOS refused to list (privacy protection).
    public let accessDenied: [URL]
    public let anyRootExists: Bool
    /// Names of related apps that are open right now.
    public let runningRelatedApps: [String]

    public var totalSize: Int64 { items.reduce(0) { $0 + $1.size } }
}

public enum DeleteMode: Sendable, Hashable {
    case moveToTrash
    case permanent
}

public struct DeletionResult: Sendable, Identifiable {
    public let id = UUID()
    public let item: CleanupItem
    public let succeeded: Bool
    public let wasPermanent: Bool
    public let trashURL: URL?
    public let error: String?
}
