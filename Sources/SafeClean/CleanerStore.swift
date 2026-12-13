import SwiftUI
import AppKit
import SafeCleanCore

enum SidebarItem: Hashable {
    case overview
    case storage
    case category(String)
}

enum ScanState {
    case notScanned, scanning, done
}

enum CategoryStatus {
    case notScanned, scanning, needsPermission, notFound, empty
    case found(size: Int64, count: Int)
}

struct ReviewGroup: Identifiable {
    let definition: CategoryDefinition
    let items: [CleanupItem]
    let runningRelatedApps: [String]
    var id: String { definition.id }
    var size: Int64 { items.reduce(0) { $0 + $1.size } }
}

struct CleanupReport {
    let results: [DeletionResult]
    let mode: DeleteMode
    var successes: [DeletionResult] { results.filter(\.succeeded) }
    var failures: [DeletionResult] { results.filter { !$0.succeeded } }
    var trashed: [DeletionResult] { successes.filter { !$0.wasPermanent } }
    var erased: [DeletionResult] { successes.filter(\.wasPermanent) }
    var removedSize: Int64 { successes.reduce(0) { $0 + $1.item.size } }
    var trashedSize: Int64 { trashed.reduce(0) { $0 + $1.item.size } }
}

@MainActor
@Observable
final class CleanerStore {
    let definitions: [CategoryDefinition] = CategoryCatalog.all()
    var results: [String: CategoryResult] = [:]
    var scanStates: [String: ScanState] = [:]
    var selectedIDs: Set<String> = []
    var disk: DiskInfo? = DiskInfo.current()
    var sidebarSelection: SidebarItem? = .overview
    var isScanning = false
    var hasScanned = false
    var isCleaning = false
    var showingReview = false
    var report: CleanupReport?
    /// The item whose own "Clean…" window is open.
    var itemToClean: CleanupItem?

    // Storage breakdown (read-only)
    let storageAreas: [StorageArea] = StorageCatalog.areas()
    var storageResults: [String: StorageAreaResult] = [:]
    var storageStates: [String: ScanState] = [:]
    var isMeasuringStorage = false
    var storageMeasuredAt: Date?
    /// The user asked to measure the private folders (Documents, Desktop, Downloads…).
    var privateFoldersRequested = false
    /// Folders the user opened, outermost first.
    var storagePath: [URL] = []
    var folderContents: [String: FolderContents] = [:]
    var loadingFolders: Set<String> = []

    /// Only for automated screenshots: categories to leave out (avoids macOS permission prompts).
    private let skippedCategories: Set<String> = Set(
        (ProcessInfo.processInfo.environment["SAFECLEAN_SKIP"] ?? "").split(separator: ",").map(String.init))

    // MARK: Lookups

    func definition(_ id: String) -> CategoryDefinition? {
        definitions.first { $0.id == id }
    }

    func items(in id: String) -> [CleanupItem] { results[id]?.items ?? [] }

    var allItems: [CleanupItem] { definitions.flatMap { items(in: $0.id) } }

    var totalFound: Int64 { results.values.reduce(0) { $0 + $1.totalSize } }

    var doneCount: Int { scanStates.values.filter { $0 == .done }.count }

    /// Overview cards: biggest first once scanning has finished.
    var definitionsForOverview: [CategoryDefinition] {
        guard hasScanned, !isScanning else { return definitions }
        return definitions.sorted { (results[$0.id]?.totalSize ?? 0) > (results[$1.id]?.totalSize ?? 0) }
    }

    func status(of id: String) -> CategoryStatus {
        switch scanStates[id] ?? .notScanned {
        case .notScanned: return .notScanned
        case .scanning: return .scanning
        case .done:
            guard let result = results[id] else { return .notScanned }
            if result.items.isEmpty {
                if !result.accessDenied.isEmpty { return .needsPermission }
                return result.anyRootExists ? .empty : .notFound
            }
            return .found(size: result.totalSize, count: result.items.count)
        }
    }

    func statusText(of id: String) -> String {
        switch status(of: id) {
        case .notScanned: return "Not scanned yet"
        case .scanning: return "Scanning…"
        case .needsPermission: return "Needs permission"
        case .notFound: return "Not on this Mac"
        case .empty: return "Nothing to clean"
        case .found(let size, let count): return "\(size.byteString) · \(count) item\(count == 1 ? "" : "s")"
        }
    }

    // MARK: Selection

    func isSelected(_ item: CleanupItem) -> Bool { selectedIDs.contains(item.id) }

    func toggle(_ item: CleanupItem) { setSelected(item, !isSelected(item)) }

    func setSelected(_ item: CleanupItem, _ on: Bool) {
        if on { selectedIDs.insert(item.id) } else { selectedIDs.remove(item.id) }
    }

    func setSelected(_ items: [CleanupItem], _ on: Bool) {
        for item in items { setSelected(item, on) }
    }

    func selectSuggested(in id: String) {
        let list = items(in: id)
        setSelected(list, false)
        setSelected(list.filter(\.suggested), true)
    }

    func selectedItems(in id: String) -> [CleanupItem] { items(in: id).filter { selectedIDs.contains($0.id) } }

    var selectedItems: [CleanupItem] { allItems.filter { selectedIDs.contains($0.id) } }

    var selectedSize: Int64 { selectedItems.reduce(0) { $0 + $1.size } }

    func selectedSize(in id: String) -> Int64 { selectedItems(in: id).reduce(0) { $0 + $1.size } }

    var reviewGroups: [ReviewGroup] {
        definitions.compactMap { definition in
            let items = selectedItems(in: definition.id).sorted { $0.size > $1.size }
            guard !items.isEmpty else { return nil }
            return ReviewGroup(definition: definition, items: items,
                               runningRelatedApps: results[definition.id]?.runningRelatedApps ?? [])
        }
    }

    // MARK: Scan (read-only)

    func scan() async {
        guard !isScanning, !isCleaning else { return }
        isScanning = true
        results = [:]
        selectedIDs = []
        let toScan = definitions.filter { !skippedCategories.contains($0.id) }
        scanStates = [:]
        for definition in toScan { scanStates[definition.id] = .scanning }

        let resolver = AppOwnerResolver()
        let scanner = Scanner()
        await withTaskGroup(of: CategoryResult.self) { group in
            for definition in toScan {
                group.addTask(priority: .userInitiated) {
                    scanner.scan(definition, resolver: resolver)
                }
            }
            for await result in group {
                results[result.definition.id] = result
                scanStates[result.definition.id] = .done
                for item in result.items where item.suggested && result.definition.autoSelect {
                    selectedIDs.insert(item.id)
                }
            }
        }

        disk = DiskInfo.current()
        isScanning = false
        hasScanned = true
    }

    // MARK: Storage breakdown (read-only)

    var privateStorageAreas: [StorageArea] { storageAreas.filter(\.isPrivate) }

    /// Measured areas that exist on this Mac, biggest first.
    var storageRows: [StorageAreaResult] {
        storageAreas.compactMap { storageResults[$0.id] }
            .filter { $0.found && ($0.size > 0 || !$0.denied.isEmpty) }
            .sorted { $0.size > $1.size }
    }

    var storageMeasuredTotal: Int64 { storageResults.values.reduce(0) { $0 + $1.size } }

    /// Used space that isn't in any measured area (system data, other users, unreadable or unmeasured folders).
    var storageEverythingElse: Int64? {
        guard let disk, storageMeasuredAt != nil else { return nil }
        return max(disk.used - storageMeasuredTotal, 0)
    }

    var storageDoneCount: Int { storageStates.values.filter { $0 == .done }.count }

    /// Measures every area (private ones only once the user has asked for them).
    func measureStorage() async {
        await measureStorage(storageAreas.filter { !$0.isPrivate || privateFoldersRequested })
    }

    /// Measures Documents, Desktop, Downloads and the other private places. macOS may ask the user first.
    func measurePrivateFolders() async {
        privateFoldersRequested = true
        await measureStorage(privateStorageAreas)
    }

    private func measureStorage(_ areas: [StorageArea]) async {
        guard !isMeasuringStorage else { return }
        isMeasuringStorage = true
        for area in areas { storageStates[area.id] = .scanning }
        folderContents = [:]

        let analyzer = StorageAnalyzer()
        let resolver = AppOwnerResolver()
        await withTaskGroup(of: StorageAreaResult.self) { group in
            for area in areas {
                group.addTask(priority: .userInitiated) { analyzer.analyze(area, resolver: resolver) }
            }
            for await result in group {
                storageResults[result.area.id] = result
                storageStates[result.area.id] = .done
            }
        }
        disk = DiskInfo.current()
        storageMeasuredAt = Date()
        isMeasuringStorage = false
    }

    func openFolder(_ url: URL) {
        storagePath.append(url)
        Task { await loadFolder(url) }
    }

    func loadFolder(_ url: URL, force: Bool = false) async {
        let key = url.path
        guard force || folderContents[key] == nil, !loadingFolders.contains(key) else { return }
        loadingFolders.insert(key)
        let contents = await Task.detached(priority: .userInitiated) {
            StorageAnalyzer().contents(of: url, resolver: AppOwnerResolver())
        }.value
        folderContents[key] = contents
        loadingFolders.remove(key)
    }

    func reveal(_ url: URL) {
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }

    // MARK: Clean

    /// Cleans everything selected (from the review sheet).
    func clean(mode: DeleteMode) async {
        if let result = await clean(selectedItems, mode: mode) { report = result }
    }

    /// Cleans the given items and returns what happened.
    func clean(_ items: [CleanupItem], mode: DeleteMode) async -> CleanupReport? {
        guard !items.isEmpty, !isCleaning else { return nil }
        isCleaning = true
        let definitionsByID = Dictionary(uniqueKeysWithValues: definitions.map { ($0.id, $0) })

        let outcome = await Task.detached(priority: .userInitiated) {
            Cleaner().remove(items, definitions: definitionsByID, mode: mode)
        }.value

        HistoryLog.record(outcome, categoryNames: definitionsByID.mapValues(\.name))

        let removed = Set(outcome.filter(\.succeeded).map(\.item.id))
        for (id, var result) in results {
            result.items.removeAll { removed.contains($0.id) }
            results[id] = result
        }
        selectedIDs.subtract(removed)
        disk = DiskInfo.current()
        isCleaning = false
        return CleanupReport(results: outcome, mode: mode)
    }

    /// The same app's other cache and log folders (e.g. Chrome's hidden helper cache).
    func relatedItems(for item: CleanupItem) -> [CleanupItem] {
        guard let key = item.ownerKey else { return [] }
        let places: Set<String> = [CategoryID.appCaches, CategoryID.hiddenCaches, CategoryID.logs]
        return allItems.filter { $0.id != item.id && $0.ownerKey == key && places.contains($0.categoryID) }
    }

    /// Open copies of the app at this location (helpers inside it don't count).
    func runningApps(at appURL: URL) -> [NSRunningApplication] {
        let path = appURL.standardizedFileURL.path
        return NSWorkspace.shared.runningApplications.filter { $0.bundleURL?.standardizedFileURL.path == path }
    }

    // MARK: Finder & Settings

    func reveal(_ item: CleanupItem) {
        NSWorkspace.shared.activateFileViewerSelecting([item.url])
    }

    func openTrash() {
        NSWorkspace.shared.open(FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".Trash"))
    }

    func openHistory() {
        HistoryLog.ensureExists()
        NSWorkspace.shared.open(HistoryLog.fileURL)
    }

    func openFullDiskAccessSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles") {
            NSWorkspace.shared.open(url)
        }
    }
}
