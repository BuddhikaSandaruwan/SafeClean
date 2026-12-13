import Foundation

/// One thing that changes (or explicitly doesn't) when an item is removed.
public struct ImpactArea: Identifiable, Sendable, Hashable {
    public enum Level: Int, Sendable, Comparable {
        case warning = 0, changes = 1, unaffected = 2
        public static func < (lhs: Level, rhs: Level) -> Bool { lhs.rawValue < rhs.rawValue }
    }

    public let id: String
    public let symbol: String
    public let title: String
    public let detail: String
    public let level: Level
    /// For content areas: how much of the item this is.
    public let size: Int64?

    public init(id: String, symbol: String, title: String, detail: String, level: Level, size: Int64? = nil) {
        self.id = id
        self.symbol = symbol
        self.title = title
        self.detail = detail
        self.level = level
        self.size = size
    }
}

/// Works out the impacted areas for removing an item, from what's inside it, its app, and its category.
public enum ImpactAnalyzer {
    public static func areas(for item: CleanupItem, in definition: CategoryDefinition, appIsOpen: Bool) -> [ImpactArea] {
        var areas: [ImpactArea] = []
        let app = item.ownerName ?? "The app"
        let rebuildable = definition.recoverability != .permanent

        if appIsOpen {
            areas.append(ImpactArea(
                id: "open", symbol: "exclamationmark.triangle.fill", title: "\(app) is open",
                detail: "Quit \(app) first. Otherwise it may re-create these files right away or behave oddly until it restarts.",
                level: .warning))
        }

        guard rebuildable else {
            // Personal files, archives, backups, logs: what is lost is the item itself.
            areas.append(ImpactArea(
                id: "loss", symbol: definition.risk == .review ? "exclamationmark.octagon.fill" : "minus.circle",
                title: definition.risk == .review ? "This can't be re-created" : "History is removed",
                detail: item.note ?? definition.impact,
                level: definition.risk == .review ? .warning : .changes))
            if definition.id == CategoryID.logs || definition.id == CategoryID.systemLogs {
                areas.append(ImpactArea(id: "apps", symbol: "checkmark.circle.fill", title: "Apps and settings",
                                        detail: "Nothing stops working; apps write new logs.", level: .unaffected))
            }
            return areas
        }

        // What's inside, biggest first.
        for part in item.contents {
            areas.append(ImpactArea(id: "content-\(part.kind.rawValue)", symbol: part.kind.symbol,
                                    title: part.kind.title, detail: part.kind.impact, level: .changes, size: part.size))
        }

        let downloadAgain = item.contents.filter { $0.kind.redownloads }.reduce(Int64(0)) { $0 + $1.size }
        if downloadAgain >= 20_000_000 {
            areas.append(ImpactArea(
                id: "data", symbol: "network", title: "Internet data",
                detail: "About \(downloadAgain.byteString) may be downloaded again when it's needed.",
                level: .changes))
        }

        areas.append(ImpactArea(
            id: "speed", symbol: "speedometer", title: "Speed, once",
            detail: definition.recoverability == .redownloads
                ? "The next install, build or device connection is slower and needs internet."
                : "The first launch or first use afterwards is a little slower while the cache is rebuilt.",
            level: .changes))

        if definition.recommendsRestart || item.ownerStatus == .system {
            areas.append(ImpactArea(
                id: "restart", symbol: "arrow.clockwise.circle", title: "Restart recommended",
                detail: "Part of macOS uses this. Restart your Mac afterwards so it starts with a fresh cache.",
                level: .changes))
        }

        switch definition.id {
        case CategoryID.derivedData:
            areas.append(ImpactArea(id: "code", symbol: "checkmark.circle.fill", title: "Source code and projects",
                                    detail: "Not touched. Only build output and indexes are removed.", level: .unaffected))
        case CategoryID.deviceSupport, CategoryID.simulator:
            areas.append(ImpactArea(id: "devices", symbol: "checkmark.circle.fill", title: "Devices, simulators and apps",
                                    detail: "Not touched. Only cached symbols and data are removed.", level: .unaffected))
        case CategoryID.devCaches:
            areas.append(ImpactArea(id: "projects", symbol: "checkmark.circle.fill", title: "Projects and installed tools",
                                    detail: "Keep working. Only downloaded copies are removed.", level: .unaffected))
        default:
            areas.append(ImpactArea(id: "files", symbol: "checkmark.circle.fill", title: "Your documents and files",
                                    detail: "Not stored in cache folders, so not affected.", level: .unaffected))
            areas.append(ImpactArea(id: "settings", symbol: "checkmark.circle.fill", title: "Settings, sign-ins and passwords",
                                    detail: "Apps keep these elsewhere, so you normally stay signed in and keep your settings.",
                                    level: .unaffected))
        }
        return areas
    }

    /// Short "affects …" summary for compact lists.
    public static func summary(for item: CleanupItem, in definition: CategoryDefinition) -> String {
        let affected = areas(for: item, in: definition, appIsOpen: item.ownerStatus == .running)
            .filter { $0.level != .unaffected }
            .map { area -> String in
                switch area.id {
                case "open": return "app is open"
                case "data": return "internet data"
                case "speed": return "speed (once)"
                case "restart": return "restart recommended"
                case "loss": return area.title.lowercased()
                default:
                    if area.id.hasPrefix("content-"),
                       let kind = ContentKind(rawValue: String(area.id.dropFirst("content-".count))) {
                        return kind.shortTitle.lowercased()
                    }
                    return area.title.lowercased()
                }
            }
        return affected.joined(separator: ", ")
    }
}
