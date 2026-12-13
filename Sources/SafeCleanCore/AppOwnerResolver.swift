import AppKit

/// Works out which app a cache or log folder belongs to (from names like "com.spotify.client"),
/// and whether that app is installed or open right now.
public final class AppOwnerResolver: @unchecked Sendable {
    public struct Owner: Sendable {
        public let name: String?
        public let bundleID: String?
        public let appURL: URL?
        public let status: OwnerStatus
    }

    private let runningApps: [String: String]   // lowercased bundle ID -> app name
    private let runningByName: [String: String] // lowercased app name -> app name
    private let runningVisibleApps: [String: (name: String, url: URL?)] // lowercased bundle ID -> app the user can quit
    private var cache: [String: Owner] = [:]
    private let lock = NSLock()

    private static let appFolders: [URL] = [
        URL(fileURLWithPath: "/Applications"),
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Applications"),
        URL(fileURLWithPath: "/System/Applications"),
        URL(fileURLWithPath: "/System/Applications/Utilities"),
    ]

    public init() {
        var byID: [String: String] = [:]
        var byName: [String: String] = [:]
        var visible: [String: (name: String, url: URL?)] = [:]
        for app in NSWorkspace.shared.runningApplications {
            guard let id = app.bundleIdentifier else { continue }
            let name = app.localizedName ?? id
            byID[id.lowercased()] = name
            // Only real apps (with a Dock icon or menu bar presence), not background helpers.
            if app.activationPolicy != .prohibited {
                byName[name.lowercased()] = name
                visible[id.lowercased()] = (name, app.bundleURL)
            }
        }
        runningApps = byID
        runningByName = byName
        runningVisibleApps = visible
    }

    public func runningAppName(bundleID: String) -> String? {
        runningApps[bundleID.lowercased()]
    }

    /// An open app (not a background helper) whose bundle ID starts with `prefix` (e.g. "com.jetbrains.").
    public func runningApp(bundleIDPrefix prefix: String) -> (name: String, url: URL?)? {
        let p = prefix.lowercased()
        return runningVisibleApps.filter { $0.key.hasPrefix(p) }.values.sorted { $0.name < $1.name }.first
    }

    /// An installed app with exactly this bundle ID.
    public func installedApp(bundleID: String) -> (name: String, url: URL)? {
        guard !bundleID.hasSuffix("."),
              let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else { return nil }
        let app = Self.outermostApp(url)
        return (Self.appName(app), app)
    }

    public func owner(forFolderNamed name: String) -> Owner {
        lock.lock()
        if let cached = cache[name] {
            lock.unlock()
            return cached
        }
        lock.unlock()

        let owner = resolve(name)
        lock.lock()
        cache[name] = owner
        lock.unlock()
        return owner
    }

    /// "com.vendor.App" style names (at least three parts, lowercase first part).
    static func looksLikeBundleID(_ text: String) -> Bool {
        guard !text.contains(" "), !text.contains("/") else { return false }
        let parts = text.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count >= 3, parts.allSatisfy({ !$0.isEmpty }) else { return false }
        let first = parts[0]
        return (2...6).contains(first.count) && first.allSatisfy { $0.isLetter && $0.isLowercase }
    }

    private func resolve(_ name: String) -> Owner {
        guard Self.looksLikeBundleID(name) else {
            return resolveByAppName(name)
        }

        // Try the full ID first, then shorter prefixes, so helper folders such as
        // "com.vendor.App.ShipIt" are matched to "com.vendor.App".
        var parts = name.split(separator: ".").map(String.init)
        while parts.count >= 3 {
            let candidate = parts.joined(separator: ".")
            let appURL = NSWorkspace.shared.urlForApplication(withBundleIdentifier: candidate).map(Self.outermostApp)
            let runningName = runningApps[candidate.lowercased()]

            if let appURL, Self.isSystemComponent(appURL) {
                // Built-in parts of macOS (Finder, Dock, Spotlight...) can't be quit or removed.
                return Owner(name: Self.appName(appURL), bundleID: candidate, appURL: appURL, status: .system)
            }
            if let runningName {
                // A running helper ("Google Chrome Helper") is reported under its main app ("Google Chrome").
                let mainApp = appURL ?? Self.parentApp(of: Array(parts.dropLast()))
                return Owner(name: mainApp.map(Self.appName) ?? runningName, bundleID: candidate, appURL: mainApp, status: .running)
            }
            if let appURL {
                return Owner(name: Self.appName(appURL), bundleID: candidate, appURL: appURL, status: .installed)
            }
            parts.removeLast()
        }

        if name.lowercased().hasPrefix("com.apple.") {
            return Owner(name: nil, bundleID: name, appURL: nil, status: .system)
        }
        return Owner(name: nil, bundleID: name, appURL: nil, status: .notInstalled)
    }

    /// Folders named after an app, such as "Microsoft Edge" or "Claude".
    private func resolveByAppName(_ name: String) -> Owner {
        let fm = FileManager.default
        let appURL = Self.appFolders
            .map { $0.appendingPathComponent("\(name).app") }
            .first { fm.fileExists(atPath: $0.path) }
        if let runningName = runningByName[name.lowercased()] {
            return Owner(name: runningName, bundleID: nil, appURL: appURL, status: .running)
        }
        if let appURL {
            return Owner(name: name, bundleID: nil, appURL: appURL, status: .installed)
        }
        return Owner(name: nil, bundleID: nil, appURL: nil, status: .unknown)
    }

    /// Built-in background parts of macOS (Finder, Dock, Spotlight...), which can't be quit or removed.
    /// Apps in /System/Applications (Music, Photos...) are treated like normal apps.
    static func isSystemComponent(_ url: URL) -> Bool {
        url.path.hasPrefix("/System/Library/")
    }

    private static func parentApp(of parts: [String]) -> URL? {
        var parts = parts
        while parts.count >= 3 {
            if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: parts.joined(separator: ".")) {
                return outermostApp(url)
            }
            parts.removeLast()
        }
        return nil
    }

    /// Helpers live inside their main app ("Google Chrome.app/…/Google Chrome Helper.app"):
    /// report the app the user knows.
    static func outermostApp(_ url: URL) -> URL {
        let path = url.path
        guard let range = path.range(of: ".app/") else { return url }
        return URL(fileURLWithPath: String(path[..<range.lowerBound]) + ".app")
    }

    static func appName(_ url: URL) -> String {
        url.deletingPathExtension().lastPathComponent
    }
}
