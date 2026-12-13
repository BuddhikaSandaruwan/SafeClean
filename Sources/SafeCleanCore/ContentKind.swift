import Foundation

/// What kind of data a cache holds, worked out from folder and file names (e.g. "Code Cache", "GPUCache").
public enum ContentKind: String, CaseIterable, Sendable, Hashable {
    case webContent, compiledCode, graphics, media, images, updates, packages, indexes, logs, temporary, fonts, other

    public var title: String {
        switch self {
        case .webContent: return "Web & downloaded content"
        case .compiledCode: return "Compiled code"
        case .graphics: return "Graphics (GPU) cache"
        case .media: return "Audio & video"
        case .images: return "Images & thumbnails"
        case .updates: return "Downloaded app updates"
        case .packages: return "Downloaded packages"
        case .indexes: return "Indexes & build data"
        case .logs: return "Logs & crash reports"
        case .temporary: return "Temporary files"
        case .fonts: return "Font cache"
        case .other: return "Other cached data"
        }
    }

    public var shortTitle: String {
        switch self {
        case .webContent: return "Web content"
        case .compiledCode: return "Compiled code"
        case .graphics: return "Graphics"
        case .media: return "Audio & video"
        case .images: return "Images"
        case .updates: return "Updates"
        case .packages: return "Packages"
        case .indexes: return "Indexes"
        case .logs: return "Logs"
        case .temporary: return "Temporary"
        case .fonts: return "Fonts"
        case .other: return "Other"
        }
    }

    /// What removing this kind of data affects.
    public var impact: String {
        switch self {
        case .webContent: return "Pages, pictures and files the app downloaded. They load from the internet again when needed, a little slower the first time."
        case .compiledCode: return "Pre-compiled scripts and code. Rebuilt automatically; the app may feel slower for a moment."
        case .graphics: return "Pre-built graphics shaders. Rebuilt automatically; animations may stutter briefly the first time."
        case .media: return "Recently played audio and video. It streams again when you play it."
        case .images: return "Pictures, icons and previews. Loaded or created again when they are shown."
        case .updates: return "Update files the app downloaded. Your installed version is not affected; an update that is waiting may download again."
        case .packages: return "Packages a tool downloaded. Downloaded again on the next install."
        case .indexes: return "Search indexes and build data. Rebuilt automatically, which can take a while."
        case .logs: return "History for troubleshooting. Nothing stops working."
        case .temporary: return "Leftovers from earlier tasks. Normally not needed any more."
        case .fonts: return "Prepared fonts. Rebuilt; text may appear slowly for a moment."
        case .other: return "Re-created by the app when it needs it."
        }
    }

    public var symbol: String {
        switch self {
        case .webContent: return "globe"
        case .compiledCode: return "curlybraces"
        case .graphics: return "square.3.layers.3d"
        case .media: return "play.rectangle"
        case .images: return "photo"
        case .updates: return "arrow.down.app"
        case .packages: return "shippingbox"
        case .indexes: return "magnifyingglass"
        case .logs: return "doc.text"
        case .temporary: return "clock.arrow.circlepath"
        case .fonts: return "textformat"
        case .other: return "square.stack"
        }
    }

    /// Has to be downloaded again (uses internet data) rather than rebuilt locally.
    public var redownloads: Bool {
        switch self {
        case .webContent, .media, .updates, .packages: return true
        default: return false
        }
    }

    private static let byFolderName: [String: ContentKind] = {
        let table: [ContentKind: [String]] = [
            .webContent: ["cache", "cache_data", "cache2", "fscacheddata", "webkit", "networkcache", "netcache",
                          "nsurlcache", "urlcache", "http-cache", "httpcache"],
            .compiledCode: ["code cache", "js", "wasm", "scriptcache", "script cache", "jit", "bytecode", "compiled"],
            .graphics: ["gpucache", "dawncache", "dawngraphitecache", "dawnwebgpucache", "graphitedawncache",
                        "grshadercache", "shadercache", "shader cache", "shaders", "com.apple.metal", "metal",
                        "metalcache"],
            .media: ["media cache", "mediacache", "media", "audio", "video", "videos", "music", "podcasts", "streams"],
            .images: ["images", "image", "imagecache", "image cache", "thumbnails", "thumbnail", "thumbs", "previews",
                      "avatars", "emoji", "stickers", "icons", "iconcache", "com.apple.dock.iconcache",
                      "com.apple.iconservices", "com.apple.iconservicesagent", "com.apple.quicklook.thumbnailcache"],
            .updates: ["shipit", "sparkle", "org.sparkle-project.sparkle", "updates", "update", "updater",
                       "pendingupdate", "installer", "squirrel"],
            .packages: ["downloads", "packages", "pkgs", "_cacache", "registry", "wheels", "http-v2", "homebrew", "pip",
                        "yarn", "cocoapods", "npm", "pnpm", "maven", "ms-playwright", "puppeteer", "node-gyp"],
            .indexes: ["index", "indexes", "indices", "caches", "symbolcache", "symbolcache.noindex", "modulecache",
                       "modulecache.noindex", "clang", "go-build", "sdkexplicitprecompiledmodules", "index.noindex",
                       "build", "intermediates.noindex"],
            .logs: ["logs", "log", "crashpad", "crashreports", "crash reports", "diagnosticreports"],
            .temporary: ["tmp", "temp", "temporary"],
            .fonts: ["fonts", "fontcache"],
        ]
        var map: [String: ContentKind] = [:]
        for (kind, names) in table { for name in names { map[name] = kind } }
        return map
    }()

    /// Classifies a folder path (outermost folder first). The outermost recognised name wins, so files
    /// inside a "Yarn" or "Homebrew" cache count as packages even if a package is called "images".
    public static func classify(folders: [String]) -> ContentKind {
        for folder in folders {
            if let kind = byFolderName[folder.lowercased()] { return kind }
        }
        return .other
    }

    /// Recognises a few file types by name.
    public static func classify(fileName: String) -> ContentKind? {
        let lower = fileName.lowercased()
        if ["cache.db", "cache.db-wal", "cache.db-shm"].contains(lower) { return .webContent }
        switch (lower as NSString).pathExtension {
        case "log", "ips", "crash", "diag", "spin", "hang": return .logs
        case "tmp", "temp": return .temporary
        default: return nil
        }
    }
}

public struct ContentPart: Sendable, Hashable, Identifiable {
    public var id: ContentKind { kind }
    public let kind: ContentKind
    public let size: Int64

    public init(kind: ContentKind, size: Int64) {
        self.kind = kind
        self.size = size
    }
}
