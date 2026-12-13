import Foundation

public enum CategoryID {
    public static let appCaches = "appCaches"
    public static let logs = "logs"
    public static let hiddenCaches = "hiddenCaches"
    public static let systemCaches = "systemCaches"
    public static let systemLogs = "systemLogs"
    public static let devCaches = "devCaches"
    public static let derivedData = "derivedData"
    public static let simulator = "simulator"
    public static let deviceSupport = "deviceSupport"
    public static let archives = "archives"
    public static let downloads = "downloads"
    public static let iosBackups = "iosBackups"
    public static let trash = "trash"
}

/// Everything SafeClean knows how to clean, with the explanations shown to the user.
/// Only the folders listed here can ever be removed (see `SafetyGuard`).
public enum CategoryCatalog {
    /// The hidden per-user cache folder macOS uses (/var/folders/…/C).
    public static func darwinUserCacheDir() -> URL? {
        let length = confstr(_CS_DARWIN_USER_CACHE_DIR, nil, 0)
        guard length > 0 else { return nil }
        var buffer = [CChar](repeating: 0, count: length)
        guard confstr(_CS_DARWIN_USER_CACHE_DIR, &buffer, length) > 0 else { return nil }
        return URL(fileURLWithPath: String(cString: buffer), isDirectory: true)
    }

    public static func all(home: URL = FileManager.default.homeDirectoryForCurrentUser) -> [CategoryDefinition] {
        let library = home.appendingPathComponent("Library", isDirectory: true)
        let developer = library.appendingPathComponent("Developer", isDirectory: true)
        let xcode = developer.appendingPathComponent("Xcode", isDirectory: true)
        let xcodeID = "com.apple.dt.Xcode"
        let simulatorID = "com.apple.iphonesimulator"
        let hiddenCacheRoots = darwinUserCacheDir().map { [ScanRoot($0, .children)] } ?? []

        return [
            CategoryDefinition(
                id: CategoryID.appCaches,
                name: "App Caches",
                symbol: "shippingbox",
                risk: .safe,
                recoverability: .regenerates,
                summary: "Temporary files apps keep so they can open things faster.",
                whatItIs: "Temporary files that apps save so they can work faster: thumbnails, web content, downloaded updates and similar data. Each app has its own folder.",
                impact: "Apps re-create these files automatically. Right after cleaning, some apps may open a little slower and pictures or web pages may load again once. Your documents, settings, passwords and logins are not stored here, so they are not affected.",
                tip: "Quit an app before you remove its cache. Caches grow back over time, so this frees space only until apps fill them again.",
                roots: [ScanRoot(library.appendingPathComponent("Caches"), .children)],
                relatedAppBundleIDs: [],
                permanentOnly: false,
                needsFullDiskAccess: false
            ),
            CategoryDefinition(
                id: CategoryID.logs,
                name: "Log Files",
                symbol: "doc.text.magnifyingglass",
                risk: .safe,
                recoverability: .permanent,
                summary: "Records apps write about what they did, used for troubleshooting.",
                whatItIs: "Text files where apps and macOS record what they did, plus crash reports. They are mainly useful when you need to troubleshoot a problem.",
                impact: "Nothing stops working. You only lose history that a developer or support team might ask for when you report a problem. Apps simply start new log files.",
                tip: "If you're troubleshooting a problem with an app right now, keep its logs until the problem is solved.",
                roots: [ScanRoot(library.appendingPathComponent("Logs"), .children)],
                relatedAppBundleIDs: [],
                permanentOnly: false,
                needsFullDiskAccess: false
            ),
            CategoryDefinition(
                id: CategoryID.hiddenCaches,
                name: "Hidden System Caches",
                symbol: "eye.slash",
                risk: .caution,
                recoverability: .regenerates,
                summary: "Caches macOS keeps in a hidden folder for your account.",
                whatItIs: "A hidden folder (/var/folders/\u{2026}/C) where macOS and apps keep caches for your user account, such as icon caches, Quick Look thumbnails, compiler caches and data for app helpers.",
                impact: "macOS and apps re-create these files when they need them. Icons, thumbnails and previews may take a moment to appear again, and the next build is slower once. Restart your Mac after cleaning so everything starts with fresh caches.",
                tip: "Quit open apps first. Temporary files (the \u{2026}/T folder) are not shown, because macOS clears them itself when you restart.",
                roots: hiddenCacheRoots,
                relatedAppBundleIDs: [],
                permanentOnly: false,
                needsFullDiskAccess: false,
                recommendsRestart: true,
                autoSelect: false
            ),
            CategoryDefinition(
                id: CategoryID.systemCaches,
                name: "System Caches",
                symbol: "gearshape.2",
                risk: .caution,
                recoverability: .regenerates,
                summary: "Shared caches macOS and apps keep for all users.",
                whatItIs: "Caches in /Library/Caches that macOS and installed apps share between all user accounts, such as update and font caches. They belong to the system, so removing them needs your administrator password.",
                impact: "macOS re-creates them when needed. Some system features may be slower right after cleaning. Restart your Mac afterwards.",
                tip: "Folders macOS protects (System Integrity Protection) can't be removed by any app, so they are not listed. System files are erased directly instead of going to the Trash.",
                roots: [ScanRoot(URL(fileURLWithPath: "/Library/Caches", isDirectory: true), .children)],
                relatedAppBundleIDs: [],
                permanentOnly: false,
                needsFullDiskAccess: false,
                requiresAdmin: true,
                recommendsRestart: true,
                autoSelect: false
            ),
            CategoryDefinition(
                id: CategoryID.systemLogs,
                name: "System Log Files",
                symbol: "doc.text.below.ecg",
                risk: .safe,
                recoverability: .permanent,
                summary: "Logs and crash reports kept for all users.",
                whatItIs: "Logs and crash reports in /Library/Logs, written by macOS and by system-wide software such as installers, VPN clients and security tools. Removing them needs your administrator password.",
                impact: "Nothing stops working. You only lose troubleshooting history, and the software keeps writing new logs.",
                tip: "If your company manages this Mac, its IT team may rely on some of these logs (for example from a VPN or security tool). Ask before removing those.",
                roots: [ScanRoot(URL(fileURLWithPath: "/Library/Logs", isDirectory: true), .children)],
                relatedAppBundleIDs: [],
                permanentOnly: false,
                needsFullDiskAccess: false,
                requiresAdmin: true,
                autoSelect: false
            ),
            CategoryDefinition(
                id: CategoryID.devCaches,
                name: "Developer Package Caches",
                symbol: "terminal",
                risk: .caution,
                recoverability: .redownloads,
                summary: "Packages downloaded by npm, Gradle, Cargo and other tools.",
                whatItIs: "Copies of packages and tools that developer tools downloaded: npm, Gradle, Cargo, and command-line tools that use the ~/.cache folder.",
                impact: "Your projects and installed tools keep working. The next install or build has to download these packages again, so it will be slower and needs an internet connection.",
                tip: "Watch out for large AI models (for example Hugging Face). Downloading them again can take a long time.",
                roots: [
                    ScanRoot(home.appendingPathComponent(".npm/_cacache"), .itself,
                             label: "npm cache",
                             note: "Packages npm has downloaded. Projects keep working; npm downloads packages again on the next install."),
                    ScanRoot(home.appendingPathComponent(".gradle/caches"), .itself,
                             label: "Gradle caches",
                             note: "Dependencies and build caches for Gradle and Android builds. The next build downloads them again and is slower once."),
                    ScanRoot(home.appendingPathComponent(".cargo/registry/cache"), .itself,
                             label: "Cargo downloads",
                             note: "Downloaded Rust crate files. Cargo downloads them again when needed."),
                    ScanRoot(home.appendingPathComponent(".cache"), .children),
                ],
                relatedAppBundleIDs: [],
                permanentOnly: false,
                needsFullDiskAccess: false
            ),
            CategoryDefinition(
                id: CategoryID.derivedData,
                name: "Xcode Build Data",
                symbol: "hammer",
                risk: .safe,
                recoverability: .regenerates,
                summary: "Build products and indexes Xcode creates for each project.",
                whatItIs: "Xcode's DerivedData folder: build products, intermediate files and search indexes created every time you build a project.",
                impact: "Your source code and project settings are not touched. The next build of each project is a full build (slower once) and Xcode re-indexes the project. Build data for projects you deleted is just leftover.",
                tip: "Quit Xcode before cleaning.",
                roots: [ScanRoot(xcode.appendingPathComponent("DerivedData"), .children)],
                relatedAppBundleIDs: [xcodeID],
                permanentOnly: false,
                needsFullDiskAccess: false
            ),
            CategoryDefinition(
                id: CategoryID.simulator,
                name: "Simulator & Preview Caches",
                symbol: "ipad.and.iphone",
                risk: .safe,
                recoverability: .regenerates,
                summary: "Caches the iOS Simulator and SwiftUI previews rebuild themselves.",
                whatItIs: "Cache files created by the iOS Simulator (such as shared system libraries for each simulator version) and the simulators Xcode makes for SwiftUI previews.",
                impact: "Your simulators and the apps installed in them stay. The next simulator start or SwiftUI preview is slower while the cache is rebuilt.",
                tip: "Quit Simulator and Xcode first.",
                roots: [
                    ScanRoot(developer.appendingPathComponent("CoreSimulator/Caches"), .children),
                    ScanRoot(xcode.appendingPathComponent("UserData/Previews"), .itself,
                             label: "SwiftUI Previews",
                             note: "Simulators Xcode creates for SwiftUI previews. Xcode re-creates them; the next preview takes longer to start."),
                ],
                relatedAppBundleIDs: [xcodeID, simulatorID],
                permanentOnly: false,
                needsFullDiskAccess: false
            ),
            CategoryDefinition(
                id: CategoryID.deviceSupport,
                name: "Device Support Files",
                symbol: "iphone",
                risk: .caution,
                recoverability: .redownloads,
                summary: "Debug symbols Xcode copied from devices you connected.",
                whatItIs: "When you connect an iPhone, iPad, Apple Watch or Apple TV for development, Xcode copies debug symbols for its system version. Every new OS version adds another folder, often several GB.",
                impact: "Nothing breaks. If you connect a device running that OS version again, Xcode copies the symbols again, which takes a few minutes. Old versions you no longer test on are good candidates.",
                tip: nil,
                roots: [
                    ScanRoot(xcode.appendingPathComponent("iOS DeviceSupport"), .children, label: "iOS"),
                    ScanRoot(xcode.appendingPathComponent("watchOS DeviceSupport"), .children, label: "watchOS"),
                    ScanRoot(xcode.appendingPathComponent("tvOS DeviceSupport"), .children, label: "tvOS"),
                    ScanRoot(xcode.appendingPathComponent("visionOS DeviceSupport"), .children, label: "visionOS"),
                ],
                relatedAppBundleIDs: [xcodeID],
                permanentOnly: false,
                needsFullDiskAccess: false
            ),
            CategoryDefinition(
                id: CategoryID.archives,
                name: "Xcode Archives",
                symbol: "archivebox",
                risk: .review,
                recoverability: .permanent,
                summary: "Release builds you archived, with their debug symbols.",
                whatItIs: "Builds you created with Product > Archive in Xcode. Each archive contains the app and its debug symbols (dSYM files).",
                impact: "You can no longer re-export or re-upload these builds, and crash reports from those app versions may not be readable (symbolicated) any more.",
                tip: "Keep archives for app versions that are still in the App Store or with testers. Old test builds are usually fine to remove.",
                roots: [ScanRoot(xcode.appendingPathComponent("Archives"), .bundles(ext: "xcarchive", maxDepth: 2))],
                relatedAppBundleIDs: [xcodeID],
                permanentOnly: false,
                needsFullDiskAccess: false
            ),
            CategoryDefinition(
                id: CategoryID.downloads,
                name: "Old Downloads",
                symbol: "arrow.down.circle",
                risk: .review,
                recoverability: .permanent,
                summary: "Files in Downloads you haven't opened for 30+ days.",
                whatItIs: "Files and folders in your Downloads folder that you haven't opened or changed for more than 30 days: installers, archives, documents, images and more.",
                impact: "These are your own files. After the Trash is emptied they are gone, unless you have another copy (a backup, an email, or the website you got them from).",
                tip: "Installer files (.dmg, .pkg) are usually safe to remove once the app is installed.",
                roots: [ScanRoot(home.appendingPathComponent("Downloads"), .unusedChildren(days: 30))],
                relatedAppBundleIDs: [],
                permanentOnly: false,
                needsFullDiskAccess: false
            ),
            CategoryDefinition(
                id: CategoryID.iosBackups,
                name: "iPhone & iPad Backups",
                symbol: "externaldrive",
                risk: .review,
                recoverability: .permanent,
                summary: "Device backups that Finder saved on this Mac.",
                whatItIs: "Backups of your iPhone or iPad that Finder saved on this Mac. Each one can be many GB.",
                impact: "You can't restore a device from a backup after it's deleted. If that device is lost or broken, the data in this backup is gone too.",
                tip: "Only remove backups of devices you no longer own, or devices that are also backed up to iCloud.",
                roots: [ScanRoot(library.appendingPathComponent("Application Support/MobileSync/Backup"), .children)],
                relatedAppBundleIDs: [],
                permanentOnly: false,
                needsFullDiskAccess: true
            ),
            CategoryDefinition(
                id: CategoryID.trash,
                name: "Trash",
                symbol: "trash",
                risk: .caution,
                recoverability: .permanent,
                summary: "Files you already deleted. They still use space.",
                whatItIs: "Files you already moved to the Trash. They still take up disk space until the Trash is emptied.",
                impact: "Items are erased permanently and \u{201C}Put Back\u{201D} won't be possible any more. Make sure nothing here is still needed.",
                tip: "Files deleted from other drives are kept in those drives' own Trash and aren't shown here.",
                roots: [ScanRoot(home.appendingPathComponent(".Trash"), .children)],
                relatedAppBundleIDs: [],
                permanentOnly: true,
                needsFullDiskAccess: true
            ),
        ]
    }
}
