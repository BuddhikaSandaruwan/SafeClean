import Foundation

/// Where to look for one part of the storage breakdown.
public struct StorageRoot: Sendable {
    public enum Filter: Sendable {
        case all
        /// Only names starting with "." (hidden), except these.
        case hidden(except: Set<String>)
        /// Only names not starting with ".", except these.
        case visible(except: Set<String>)
        case excluding(Set<String>)
    }

    public let url: URL
    public let filter: Filter

    public init(_ url: URL, _ filter: Filter = .all) {
        self.url = url
        self.filter = filter
    }

    public func includes(_ name: String) -> Bool {
        switch filter {
        case .all: return true
        case .hidden(let except): return name.hasPrefix(".") && !except.contains(name)
        case .visible(let except): return !name.hasPrefix(".") && !except.contains(name)
        case .excluding(let names): return !names.contains(name)
        }
    }
}

/// One part of the disk shown in the storage breakdown.
public struct StorageArea: Identifiable, Sendable {
    public enum Source: Sendable {
        /// Measured folder by folder.
        case folders([StorageRoot])
        /// Whole volumes (macOS itself, swap), measured from the volume's own numbers.
        case volumes([String])
    }

    public let id: String
    public let name: String
    public let symbol: String
    /// What it is.
    public let summary: String
    /// How to make it smaller, safely.
    public let advice: String
    public let source: Source
    /// macOS asks before an app may read it (or it needs Full Disk Access), so it is only measured on request.
    public var isPrivate = false
    /// Folder names are app names or bundle IDs worth turning into app names.
    public var namesAreApps = false
    /// SafeClean categories that can clean part of this.
    public var cleanupCategoryIDs: [String] = []

    public var roots: [StorageRoot] {
        if case .folders(let roots) = source { return roots }
        return []
    }
}

public enum StorageAreaID {
    public static let apps = "apps"
    public static let appData = "appData"
    public static let caches = "caches"
    public static let developer = "developer"
    public static let devTools = "devTools"
    public static let homebrew = "homebrew"
    public static let documents = "documents"
    public static let desktop = "desktop"
    public static let downloads = "downloads"
    public static let media = "media"
    public static let otherHome = "otherHome"
    public static let containers = "containers"
    public static let cloud = "cloud"
    public static let mail = "mail"
    public static let trash = "trash"
    public static let sharedLibrary = "sharedLibrary"
    public static let tempCaches = "tempCaches"
    public static let swap = "swap"
    public static let macOS = "macOS"
}

public enum StorageCatalog {
    public static func areas(home: URL = FileManager.default.homeDirectoryForCurrentUser) -> [StorageArea] {
        let library = home.appendingPathComponent("Library")
        let fm = FileManager.default
        let brew = fm.fileExists(atPath: "/opt/homebrew") ? URL(fileURLWithPath: "/opt/homebrew")
                                                          : URL(fileURLWithPath: "/usr/local")
        let brewSplit: Set<String> = ["share", "Cellar", "Caskroom"]
        let standardHomeFolders: Set<String> = ["Library", "Desktop", "Documents", "Downloads", "Pictures",
                                                "Movies", "Music", "Applications"]

        var areas: [StorageArea] = [
            StorageArea(
                id: StorageAreaID.apps, name: "Applications", symbol: "square.grid.2x2",
                summary: "Apps installed for everyone (/Applications) and just for you (~/Applications).",
                advice: "To remove an app you no longer use, quit it and drag it to the Trash. Its data in App data and App containers usually stays behind, so check those too.",
                source: .folders([StorageRoot(URL(fileURLWithPath: "/Applications")),
                                  StorageRoot(home.appendingPathComponent("Applications"))])),

            StorageArea(
                id: StorageAreaID.appData, name: "App data", symbol: "folder.badge.gearshape",
                summary: "What apps keep for you in ~/Library/Application Support: databases, downloads, virtual machines and settings.",
                advice: "Don't delete these by hand while you still use the app: you'd lose its data. Clear downloads from the app's own settings, or remove the folder after uninstalling the app.",
                source: .folders([StorageRoot(library.appendingPathComponent("Application Support"))]),
                namesAreApps: true),

            StorageArea(
                id: StorageAreaID.caches, name: "Caches", symbol: "internaldrive",
                summary: "Copies apps keep so they load faster (~/Library/Caches).",
                advice: "Safe to clean. SafeClean shows what each app's cache affects before removing it.",
                source: .folders([StorageRoot(library.appendingPathComponent("Caches"))]),
                namesAreApps: true,
                cleanupCategoryIDs: [CategoryID.appCaches]),

            StorageArea(
                id: StorageAreaID.developer, name: "Xcode & Android data", symbol: "hammer",
                summary: "Simulators, build data, device support and SDKs from Xcode and Android Studio.",
                advice: "Build data, simulator caches and old device support can be cleaned in SafeClean. Delete simulators you don't use in Xcode › Window › Devices and Simulators.",
                source: .folders([StorageRoot(library.appendingPathComponent("Developer")),
                                  StorageRoot(URL(fileURLWithPath: "/Library/Developer")),
                                  StorageRoot(library.appendingPathComponent("Android"))]),
                cleanupCategoryIDs: [CategoryID.derivedData, CategoryID.simulator, CategoryID.deviceSupport,
                                     CategoryID.archives]),

            StorageArea(
                id: StorageAreaID.devTools, name: "Developer tools (hidden folders)", symbol: "terminal",
                summary: "Hidden folders in your home folder, such as .gradle, .npm, .android and .cache, where programming tools keep packages, SDKs and caches.",
                advice: "Package caches can be cleaned in SafeClean. Before deleting a tool's whole folder, make sure you no longer use that tool.",
                source: .folders([StorageRoot(home, .hidden(except: [".Trash"]))]),
                cleanupCategoryIDs: [CategoryID.devCaches]),

            StorageArea(
                id: StorageAreaID.homebrew, name: "Homebrew & command-line tools", symbol: "mug",
                summary: "Tools installed with Homebrew (\(brew.path)), including SDKs such as Flutter or the Android command-line tools.",
                advice: "Remove tools you no longer use with \u{201C}brew uninstall <name>\u{201D}, then run \u{201C}brew cleanup\u{201D} to delete old versions and downloads.",
                source: .folders(brewSplit.sorted().map { StorageRoot(brew.appendingPathComponent($0)) }
                                 + [StorageRoot(brew, .excluding(brewSplit))])),

            StorageArea(
                id: StorageAreaID.media, name: "Pictures, Movies & Music", symbol: "photo.on.rectangle",
                summary: "Your Photos library, videos and music.",
                advice: "Manage photos inside the Photos app. With Optimise Mac Storage (Photos › Settings › iCloud), only smaller copies are kept on this Mac.",
                source: .folders([StorageRoot(home.appendingPathComponent("Pictures")),
                                  StorageRoot(home.appendingPathComponent("Movies")),
                                  StorageRoot(home.appendingPathComponent("Music"))])),

            StorageArea(
                id: StorageAreaID.otherHome, name: "Other folders in your home", symbol: "folder",
                summary: "Folders and files you or your tools created directly in your home folder.",
                advice: "These are usually your own files or projects. Look inside before removing anything.",
                source: .folders([StorageRoot(home, .visible(except: standardHomeFolders))])),

            StorageArea(
                id: StorageAreaID.sharedLibrary, name: "Shared system data (/Library)", symbol: "building.columns",
                summary: "Data for all users: system caches and logs, downloaded macOS updates, fonts, plug-ins and drivers.",
                advice: "System caches and logs can be cleaned in SafeClean. Leave the rest: apps and macOS need it.",
                source: .folders([StorageRoot(URL(fileURLWithPath: "/Library"), .excluding(["Developer"]))]),
                cleanupCategoryIDs: [CategoryID.systemCaches, CategoryID.systemLogs]),

            StorageArea(
                id: StorageAreaID.swap, name: "Memory swap", symbol: "memorychip",
                summary: "When apps need more memory than your Mac has, macOS moves some of it to disk. The sleep image is kept here too.",
                advice: "Restart your Mac to clear it. To keep it small, quit heavy apps you're not using, such as IDEs, Docker and browsers with many tabs.",
                source: .volumes(["/System/Volumes/VM"])),

            StorageArea(
                id: StorageAreaID.macOS, name: "macOS", symbol: "apple.logo",
                summary: "The operating system on its own sealed, read-only volume, plus the files it needs to start up and update.",
                advice: "Can't be reduced. If an update is waiting, installing it frees the space its download uses.",
                source: .volumes(["/", "/System/Volumes/Preboot", "/System/Volumes/Update"])),

            // Private: macOS asks the user before an app may read these, so they are measured only on request.
            StorageArea(
                id: StorageAreaID.documents, name: "Documents", symbol: "doc",
                summary: "Your own files and projects.",
                advice: "Only you can decide. Look for old projects, videos and installers (.dmg) you no longer need. Build folders such as node_modules or build can be re-created by your tools.",
                source: .folders([StorageRoot(home.appendingPathComponent("Documents"))]),
                isPrivate: true),

            StorageArea(
                id: StorageAreaID.desktop, name: "Desktop", symbol: "menubar.dock.rectangle",
                summary: "Files on your desktop.",
                advice: "Screenshots and screen recordings often pile up here.",
                source: .folders([StorageRoot(home.appendingPathComponent("Desktop"))]),
                isPrivate: true),

            StorageArea(
                id: StorageAreaID.downloads, name: "Downloads", symbol: "arrow.down.circle",
                summary: "Files you downloaded.",
                advice: "Installers and files you've already used can usually go. SafeClean lists downloads you haven't opened in months.",
                source: .folders([StorageRoot(home.appendingPathComponent("Downloads"))]),
                isPrivate: true,
                cleanupCategoryIDs: [CategoryID.downloads]),

            StorageArea(
                id: StorageAreaID.containers, name: "App containers", symbol: "shippingbox",
                summary: "Data of App Store and sandboxed apps (~/Library/Containers and Group Containers). Docker Desktop keeps its virtual disk here.",
                advice: "Clear data from inside the app itself. For Docker, run \u{201C}docker system prune\u{201D} or use Docker Desktop's Troubleshoot › Clean / Purge data.",
                source: .folders([StorageRoot(library.appendingPathComponent("Containers")),
                                  StorageRoot(library.appendingPathComponent("Group Containers"))]),
                isPrivate: true,
                namesAreApps: true),

            StorageArea(
                id: StorageAreaID.cloud, name: "iCloud Drive & cloud storage", symbol: "icloud",
                summary: "Files from iCloud Drive and services such as Google Drive or Dropbox that are downloaded to this Mac. Files kept only in the cloud don't use space here.",
                advice: "To free space without deleting, right-click a file or folder in Finder and choose Remove Download.",
                source: .folders([StorageRoot(library.appendingPathComponent("Mobile Documents")),
                                  StorageRoot(library.appendingPathComponent("CloudStorage"))]),
                isPrivate: true),

            StorageArea(
                id: StorageAreaID.mail, name: "Mail & Messages", symbol: "envelope",
                summary: "Downloaded mail and Messages attachments. Reading them needs Full Disk Access.",
                advice: "In Messages › Settings › General, Keep messages: 1 Year removes older messages and their attachments. In Mail, delete large old messages and empty Deleted Messages.",
                source: .folders([StorageRoot(library.appendingPathComponent("Mail")),
                                  StorageRoot(library.appendingPathComponent("Messages"))]),
                isPrivate: true),

            StorageArea(
                id: StorageAreaID.trash, name: "Trash", symbol: "trash",
                summary: "Files you deleted. They use space until the Trash is emptied. Reading it needs Full Disk Access.",
                advice: "Empty the Trash in Finder to get the space back.",
                source: .folders([StorageRoot(home.appendingPathComponent(".Trash"))]),
                isPrivate: true,
                cleanupCategoryIDs: [CategoryID.trash]),
        ]

        if let userTemp = CategoryCatalog.darwinUserCacheDir()?.deletingLastPathComponent() {
            areas.insert(StorageArea(
                id: StorageAreaID.tempCaches, name: "Hidden caches & temporary files", symbol: "eye.slash",
                summary: "Caches and temporary files macOS keeps for your account, hidden in \(userTemp.path).",
                advice: "The caches can be cleaned in SafeClean. Temporary files are removed automatically, mostly when you restart.",
                source: .folders([StorageRoot(userTemp)]),
                cleanupCategoryIDs: [CategoryID.hiddenCaches]), at: areas.firstIndex { $0.id == StorageAreaID.swap } ?? areas.endIndex)
        }
        return areas
    }
}

/// Short explanations for well-known folders.
enum StorageNotes {
    static func note(for url: URL, home: URL) -> String? {
        let path = url.path
        let homePath = home.path
        let key = path.hasPrefix(homePath + "/") ? "~" + path.dropFirst(homePath.count) : path
        if let note = byPath[key] { return note }
        return byName[url.lastPathComponent]
    }

    static func displayName(for url: URL) -> String? {
        guard url.deletingLastPathComponent().path == CategoryCatalog.darwinUserCacheDir()?.deletingLastPathComponent().path
        else { return nil }
        switch url.lastPathComponent {
        case "C": return "Caches (C)"
        case "T": return "Temporary files (T)"
        default: return nil
        }
    }

    private static let byPath: [String: String] = [
        "~/.gradle": "Gradle: downloaded libraries and build caches. Downloaded again when you build.",
        "~/.android": "Android settings and emulators (avd). Delete emulators you don't use in Android Studio's Device Manager.",
        "~/.npm": "npm's package cache. Downloaded again when needed.",
        "~/.yarn": "Yarn's package cache. Downloaded again when needed.",
        "~/.cache": "Caches from command-line tools, such as pip, uv or downloaded AI models.",
        "~/.vscode": "VS Code extensions.",
        "~/.cargo": "Rust packages and tools.",
        "~/.rustup": "Rust toolchains.",
        "~/.m2": "Maven's downloaded libraries. Downloaded again when you build.",
        "~/.pub-cache": "Dart and Flutter packages. Downloaded again when needed.",
        "~/.nvm": "Node.js versions installed with nvm.",
        "~/.local": "Programs and data installed just for you (for example with pipx or uv).",
        "~/.ollama": "AI models downloaded with Ollama.",
        "~/.docker": "Docker settings and command-line plug-ins.",
        "~/.jdks": "Java versions downloaded by IntelliJ IDEA.",
        "~/.pyenv": "Python versions installed with pyenv.",
        "~/.conda": "Python environments from Conda.",
        "~/miniconda3": "Python environments from Conda.",
        "~/anaconda3": "Python environments from Conda.",
        "~/Library/Developer/CoreSimulator": "iOS simulators, with their apps and data.",
        "~/Library/Developer/Xcode": "Xcode build data, device support and archives.",
        "/Library/Developer/CoreSimulator": "Simulator runtimes (iOS, watchOS and others) installed by Xcode.",
        "/Library/Developer/CommandLineTools": "Apple's command-line developer tools (git, clang).",
        "~/Library/Android/sdk": "Android SDK installed by Android Studio.",
        "/Library/Updates": "macOS updates downloaded and waiting to be installed.",
        "/Library/Caches": "System caches. Can be cleaned as System Caches.",
        "/Library/Logs": "System logs. Can be cleaned as System Log Files.",
        "/Library/Application Support": "Data that apps keep for all users.",
        "/Library/Fonts": "Fonts installed for all users.",
        "/opt/homebrew/share/android-commandlinetools": "Android SDK installed with Homebrew: system images, NDK and emulator. Remove parts you don't use with sdkmanager --uninstall.",
        "/opt/homebrew/share/flutter": "Flutter SDK installed with Homebrew.",
        "/opt/homebrew/Library": "Homebrew itself.",
        "~/Library/Application Support/MobileSync": "iPhone and iPad backups.",
    ]

    private static let byName: [String: String] = [
        "com.docker.install": "Docker Desktop's installer files. A large \u{201C}in_progress\u{201D} folder is usually left from an install or update that didn't finish.",
        "com.docker.docker": "Docker Desktop: its Linux virtual disk with your images, containers and volumes.",
        "Photos Library.photoslibrary": "Your Photos library. Open Photos to manage it.",
        "node_modules": "Packages for a JavaScript project. Re-created with npm install.",
        "DerivedData": "Xcode build data. Re-created when you build.",
        "Pods": "CocoaPods packages for a project. Re-created with pod install.",
    ]
}
