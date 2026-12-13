import Foundation
import UniformTypeIdentifiers

/// Builds the human-readable name, details and impact note for each item.
struct ItemDescription {
    var name: String
    var detail: String?
    var note: String?
    var warning = false
    var status: OwnerStatus = .unknown
    var ownerName: String?
    var appURL: URL?
    var suggested = false
}

enum ItemDescriber {
    enum OwnerKind { case cache, log }

    static func describe(url: URL, root: ScanRoot, definition: CategoryDefinition,
                         resolver: AppOwnerResolver, relatedAppRunning: Bool, isDirectory: Bool) -> ItemDescription {
        let fileName = url.lastPathComponent

        if root.mode == .itself {
            var d = ItemDescription(name: root.label ?? fileName, detail: url.tildePath, note: root.note)
            if relatedAppRunning {
                d.note = "Quit the related app first. " + (root.note ?? "")
                d.warning = true
            }
            d.suggested = definition.risk == .safe && !relatedAppRunning
            return d
        }

        switch definition.id {
        case CategoryID.appCaches, CategoryID.hiddenCaches, CategoryID.systemCaches:
            return ownerBased(fileName, resolver: resolver, kind: .cache)
        case CategoryID.logs, CategoryID.systemLogs:
            return ownerBased(fileName, resolver: resolver, kind: .log)
        case CategoryID.devCaches:
            var d = ownerBased(fileName, resolver: resolver, kind: .cache)
            d.suggested = false
            return d
        case CategoryID.derivedData:
            return derivedData(url, xcodeRunning: relatedAppRunning)
        case CategoryID.simulator:
            return ItemDescription(
                name: fileName,
                detail: "Simulator cache",
                note: relatedAppRunning
                    ? "Simulator or Xcode is open. Quit them first."
                    : "Rebuilt automatically the next time a simulator starts (the first start is slower).",
                warning: relatedAppRunning,
                suggested: !relatedAppRunning)
        case CategoryID.deviceSupport:
            return deviceSupport(url, platform: root.label ?? "Device")
        case CategoryID.archives:
            return archive(url)
        case CategoryID.downloads:
            return download(url, isDirectory: isDirectory)
        case CategoryID.iosBackups:
            return backup(url)
        case CategoryID.trash:
            return ItemDescription(
                name: fileName,
                detail: isDirectory ? "Folder in the Trash" : "File in the Trash",
                note: "You already deleted this. Removing it from the Trash erases it permanently.")
        default:
            return ItemDescription(name: fileName)
        }
    }

    // MARK: - Caches and logs (named after the app that made them)

    static func ownerBased(_ folder: String, resolver: AppOwnerResolver, kind: OwnerKind) -> ItemDescription {
        let owner = resolver.owner(forFolderNamed: folder)
        var d = ItemDescription(name: folder, status: owner.status, ownerName: owner.name, appURL: owner.appURL)

        switch owner.status {
        case .running:
            let app = owner.name ?? folder
            d.name = app
            d.detail = folder == app ? "\(app) is open now" : "\(folder) · \(app) is open now"
            d.note = kind == .cache
                ? "\(app) is open right now. Quit it before cleaning, otherwise it may re-create these files at once or act strangely until it restarts."
                : "\(app) is open and may still be writing these logs. Removing them is harmless, but quitting it first is cleaner."
            d.warning = kind == .cache
            d.suggested = kind == .log

        case .installed:
            let app = owner.name ?? folder
            d.name = app
            d.detail = folder == app ? "Used by \(app)" : "\(folder) · used by \(app)"
            d.note = kind == .cache
                ? "\(app) rebuilds this cache the next time it runs. It may start a little slower once."
                : "Old log history for \(app). The app keeps working and writes new logs."
            d.suggested = true

        case .notInstalled:
            d.detail = "No matching app is installed"
            d.note = kind == .cache
                ? "Probably left over from an app you removed. Nothing uses it any more."
                : "Logs from an app that is no longer installed."
            d.suggested = true

        case .system:
            if let name = owner.name { d.name = name }
            d.detail = owner.name == nil ? "Part of macOS" : "\(folder) · part of macOS"
            d.note = kind == .cache
                ? "Used by a built-in part of macOS, which re-creates it when needed. If something acts strangely afterwards, restart your Mac."
                : "macOS log history. Only useful for troubleshooting."
            d.suggested = kind == .log

        case .unknown:
            let knownList = kind == .cache ? KnownItems.caches : KnownItems.logs
            if let known = knownList[folder] {
                d.name = known.title
                d.detail = folder
                d.note = known.note
                d.warning = known.warning
                d.suggested = !known.warning
                if kind == .cache,
                   let open = known.appPrefixes.lazy.compactMap({ resolver.runningApp(bundleIDPrefix: $0) }).first {
                    d.status = .running
                    d.ownerName = open.name
                    d.appURL = open.url
                    d.detail = "\(folder) · \(open.name) is open now"
                    d.note = "\(open.name) is open right now. Quit it before cleaning. " + known.note
                    d.warning = true
                    d.suggested = false
                } else if kind == .cache,
                          let installed = known.appPrefixes.lazy.compactMap({ resolver.installedApp(bundleID: $0) }).first {
                    d.status = .installed
                    d.ownerName = installed.name
                    d.appURL = installed.url
                    d.detail = "\(folder) · used by \(installed.name)"
                }
            } else {
                d.detail = kind == .cache ? "Cache folder" : "Log folder"
                d.note = kind == .cache
                    ? "Couldn't tell which app made this. Whatever made it re-creates it if it needs it."
                    : "Log history. Only useful for troubleshooting."
                d.suggested = kind == .log
            }
        }
        return d
    }

    // MARK: - Xcode

    static func derivedData(_ url: URL, xcodeRunning: Bool) -> ItemDescription {
        let folder = url.lastPathComponent
        var d = ItemDescription(name: folder, detail: "Build data")

        let infoPlist = url.appendingPathComponent("info.plist")
        let workspace = (NSDictionary(contentsOf: infoPlist) as? [String: Any])?["WorkspacePath"] as? String

        // Project folders look like "MyApp-dkgqytsabcdefghijklmnopqrs" (name, dash, 28 letters).
        let dash = folder.lastIndex(of: "-")
        let suffix = dash.map { folder[folder.index(after: $0)...] } ?? ""
        let looksLikeProject = workspace != nil
            || (suffix.count == 28 && suffix.allSatisfy { $0.isLetter && $0.isLowercase })

        if looksLikeProject, let dash {
            d.name = String(folder[..<dash])
            d.detail = "Build data for project"
            d.note = "The next build of this project is a full build (slower once)."
            if let workspace {
                d.detail = "Project: " + URL(fileURLWithPath: workspace).tildePath
                if !FileManager.default.fileExists(atPath: workspace) {
                    d.note = "This project no longer exists at that location, so this build data is just leftover."
                }
            }
        } else {
            d.name = folder == "ModuleCache.noindex" ? "Shared module cache" : folder
            d.detail = "Shared by all projects"
            d.note = "Xcode rebuilds this on the next build."
        }

        if xcodeRunning {
            d.note = "Xcode is open. Quit Xcode first. " + (d.note ?? "")
            d.warning = true
        }
        d.suggested = !xcodeRunning
        return d
    }

    static func deviceSupport(_ url: URL, platform: String) -> ItemDescription {
        let folder = url.lastPathComponent   // e.g. "iPhone15,2 17.1 (21B80)" or "17.1 (21B80)"
        let version = folder.split(separator: " ").first { $0.first?.isNumber == true && $0.contains(".") }
        return ItemDescription(
            name: version.map { "\(platform) \($0)" } ?? folder,
            detail: folder,
            note: "Xcode copies these again if you connect a device running this \(platform) version (takes a few minutes).")
    }

    static func archive(_ url: URL) -> ItemDescription {
        var d = ItemDescription(name: url.deletingPathExtension().lastPathComponent, detail: "Xcode archive")
        if let info = NSDictionary(contentsOf: url.appendingPathComponent("Info.plist")) as? [String: Any] {
            let props = info["ApplicationProperties"] as? [String: Any]
            let version = props?["CFBundleShortVersionString"] as? String
            let build = props?["CFBundleVersion"] as? String
            let bundleID = props?["CFBundleIdentifier"] as? String
            if let name = info["Name"] as? String {
                d.name = name + (version.map { " \($0)" } ?? "") + (build.map { " (\($0))" } ?? "")
            }
            var parts: [String] = []
            if let created = info["CreationDate"] as? Date {
                parts.append("Archived \(created.formatted(date: .abbreviated, time: .omitted))")
            }
            if let bundleID { parts.append(bundleID) }
            if !parts.isEmpty { d.detail = parts.joined(separator: " · ") }
        }
        d.note = "If this version is in the App Store or with testers, keep it: you need it to read crash reports from that version."
        return d
    }

    // MARK: - Personal files

    static func download(_ url: URL, isDirectory: Bool) -> ItemDescription {
        var d = ItemDescription(name: url.lastPathComponent)
        switch url.pathExtension.lowercased() {
        case "dmg", "pkg", "mpkg", "xip", "iso":
            d.detail = "Installer"
            d.note = "Installer file. If the app is already installed, you usually don't need this any more."
        case "zip", "tar", "gz", "tgz", "rar", "7z", "bz2", "xz":
            d.detail = "Archive"
            d.note = "Compressed archive. Make sure you've unpacked anything you still need."
        case "app":
            d.detail = "App"
            d.note = "An app sitting in Downloads. If you use it, move it to Applications instead of deleting it."
            d.warning = true
        default:
            if isDirectory {
                d.detail = "Folder"
            } else {
                d.detail = UTType(filenameExtension: url.pathExtension)?.localizedDescription ?? "File"
            }
            d.note = "Your own file. Once the Trash is emptied it can't be recovered unless you have another copy."
        }
        return d
    }

    static func backup(_ url: URL) -> ItemDescription {
        var d = ItemDescription(name: "Device backup", detail: url.lastPathComponent)
        if let info = NSDictionary(contentsOf: url.appendingPathComponent("Info.plist")) as? [String: Any] {
            if let device = (info["Device Name"] as? String) ?? (info["Display Name"] as? String) {
                d.name = device
            }
            var parts: [String] = []
            if let product = info["Product Name"] as? String { parts.append(product) }
            if let version = info["Product Version"] as? String { parts.append("iOS \(version)") }
            if let date = info["Last Backup Date"] as? Date {
                parts.append("backed up \(date.formatted(date: .abbreviated, time: .omitted))")
            }
            if !parts.isEmpty { d.detail = parts.joined(separator: " · ") }
        }
        d.note = "After this is deleted you can't restore the device from it. Keep it unless the device is gone or also backed up to iCloud."
        d.warning = true
        return d
    }
}
