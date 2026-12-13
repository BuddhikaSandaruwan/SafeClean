import Foundation

/// Plain-language notes for well-known folders whose names aren't app IDs.
enum KnownItems {
    struct Info {
        let title: String
        let note: String
        let warning: Bool
        /// Bundle-ID prefixes of the app(s) that use this folder, to warn if one is open.
        var appPrefixes: [String] = []
    }

    /// Folders in cache locations (~/Library/Caches, ~/.cache).
    static let caches: [String: Info] = [
        // ~/Library/Caches
        "Homebrew": Info(title: "Homebrew downloads",
                         note: "Package files Homebrew already downloaded. Installed packages keep working; brew downloads files again only if it needs them.",
                         warning: false),
        "pip": Info(title: "Python pip downloads",
                    note: "Python packages pip downloaded. Installed packages keep working; pip downloads them again when needed.",
                    warning: false),
        "Yarn": Info(title: "Yarn package cache",
                     note: "Packages Yarn downloaded. Projects keep working; the next install downloads them again.",
                     warning: false),
        "CocoaPods": Info(title: "CocoaPods downloads",
                          note: "Pods CocoaPods downloaded. The next `pod install` downloads them again.",
                          warning: false),
        "ms-playwright": Info(title: "Playwright browsers",
                              note: "Browsers used by Playwright tests. They are downloaded again (several hundred MB) the next time you run `npx playwright install`.",
                              warning: false),
        "Cypress": Info(title: "Cypress test runner",
                        note: "Cypress app binaries. Downloaded again the next time you install Cypress in a project.",
                        warning: false),
        "ColorSync": Info(title: "ColorSync (macOS colour profiles)",
                          note: "Cache for macOS colour management. Re-created automatically.",
                          warning: false),
        "clang": Info(title: "Compiler cache (clang)",
                      note: "Compiled module cache used by Xcode and command-line builds. Rebuilt on the next build (slower once).",
                      warning: false),
        "go-build": Info(title: "Go build cache",
                         note: "Compiled Go packages. Go rebuilds them next time, so the next build is slower once.",
                         warning: false),
        "node-gyp": Info(title: "node-gyp headers",
                         note: "Node.js header files for building native modules. Downloaded again when needed.",
                         warning: false),
        "JetBrains": Info(title: "JetBrains IDE caches",
                          note: "Caches and indexes of JetBrains IDEs. The IDE re-indexes your projects next time (slower once).",
                          warning: false,
                          appPrefixes: ["com.jetbrains."]),
        "Google": Info(title: "Google apps (e.g. Chrome)",
                       note: "Browser cache. Pages and images load from the internet again once. You stay signed in; bookmarks and passwords are stored elsewhere.",
                       warning: false,
                       appPrefixes: ["com.google.Chrome"]),
        "Mozilla": Info(title: "Firefox",
                        note: "Browser cache. Pages and images load from the internet again once. Bookmarks and passwords are stored elsewhere.",
                        warning: false,
                        appPrefixes: ["org.mozilla.firefox"]),
        "Firefox": Info(title: "Firefox",
                        note: "Browser cache. Pages and images load from the internet again once. Bookmarks and passwords are stored elsewhere.",
                        warning: false,
                        appPrefixes: ["org.mozilla.firefox"]),
        "electron": Info(title: "Electron downloads",
                         note: "Electron runtimes used by build tools. Downloaded again when needed.",
                         warning: false),
        "typescript": Info(title: "TypeScript cache",
                           note: "Type definitions downloaded by editors. Downloaded again when needed.",
                           warning: false),

        // ~/.cache
        "huggingface": Info(title: "Hugging Face models",
                            note: "Downloaded AI models and datasets. They are downloaded again, often many GB, the next time a tool needs them.",
                            warning: true),
        "torch": Info(title: "PyTorch models",
                      note: "Downloaded PyTorch models. Downloaded again when needed, which can be large.",
                      warning: true),
        "puppeteer": Info(title: "Puppeteer browsers",
                          note: "Browsers downloaded by Puppeteer for automated tests. Downloaded again (a few hundred MB) the next time Puppeteer needs them.",
                          warning: false),
        "pre-commit": Info(title: "pre-commit environments",
                           note: "Tool environments for git pre-commit hooks. Rebuilt on your next commit (slower once).",
                           warning: false),
        "uv": Info(title: "uv package cache",
                   note: "Python packages downloaded by uv. Downloaded again when needed.",
                   warning: false),
    ]

    /// Folders in ~/Library/Logs.
    static let logs: [String: Info] = [
        "CrashReporter": Info(title: "Older crash reports",
                              note: "Crash reports from earlier macOS versions. Only useful for troubleshooting.",
                              warning: false),
        "PaloAltoNetworks": Info(title: "Palo Alto Networks logs",
                                 note: "Logs from Palo Alto Networks software, for example the GlobalProtect VPN. If your company manages this Mac, its IT team may need them.",
                                 warning: false),
        "DiagnosticReports": Info(title: "Crash & diagnostic reports",
                                  note: "Reports created when apps crash or freeze. Only useful if you plan to send them to a developer.",
                                  warning: false),
    ]
}
