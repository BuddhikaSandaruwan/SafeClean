import Foundation
import Testing
@testable import SafeCleanCore

// All tests work inside fresh temporary folders. Nothing in your real home folder is touched.

private func makeTempDir() throws -> URL {
    let dir = FileManager.default.temporaryDirectory
        .appendingPathComponent("SafeCleanTests-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    return dir
}

private func writeFile(_ url: URL, bytes: Int) throws {
    try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    try Data(repeating: 0x41, count: bytes).write(to: url)
}

private func definition(_ roots: [ScanRoot], id: String = "test", permanentOnly: Bool = false) -> CategoryDefinition {
    CategoryDefinition(id: id, name: "Test", symbol: "folder", risk: .safe, recoverability: .regenerates,
                       summary: "", whatItIs: "", impact: "", tip: nil, roots: roots,
                       relatedAppBundleIDs: [], permanentOnly: permanentOnly, needsFullDiskAccess: false)
}

private func item(_ url: URL, category: String = "test") -> CleanupItem {
    CleanupItem(url: url, categoryID: category, name: url.lastPathComponent, detail: nil, note: nil,
                noteIsWarning: false, size: 0, lastActivity: nil, ownerStatus: .unknown, ownerName: nil,
                ownerAppURL: nil, isDirectory: false, partiallyReadable: false, suggested: false)
}

@Suite struct SafetyGuardTests {
    @Test func allowsDirectChild() throws {
        let root = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: root) }
        let child = root.appendingPathComponent("cache-folder")
        try writeFile(child.appendingPathComponent("a.bin"), bytes: 10)
        try SafetyGuard.check(item(child), in: definition([ScanRoot(root, .children)]))
    }

    @Test func refusesTheRootFolderItself() throws {
        let root = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: root) }
        #expect(throws: SafetyError.self) {
            try SafetyGuard.check(item(root), in: definition([ScanRoot(root, .children)]))
        }
    }

    @Test func refusesNestedItemsAndOtherFolders() throws {
        let root = try makeTempDir()
        let other = try makeTempDir()
        defer {
            try? FileManager.default.removeItem(at: root)
            try? FileManager.default.removeItem(at: other)
        }
        let nested = root.appendingPathComponent("a/b")
        try writeFile(nested, bytes: 1)
        let outside = other.appendingPathComponent("x")
        try writeFile(outside, bytes: 1)
        let def = definition([ScanRoot(root, .children)])
        #expect(throws: SafetyError.self) { try SafetyGuard.check(item(nested), in: def) }
        #expect(throws: SafetyError.self) { try SafetyGuard.check(item(outside), in: def) }
    }

    @Test func refusesPathTricks() throws {
        let root = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: root) }
        let def = definition([ScanRoot(root, .children)])
        let sneaky = URL(fileURLWithPath: root.path + "/../" + root.lastPathComponent + "/x")
        #expect(throws: SafetyError.self) { try SafetyGuard.check(item(sneaky), in: def) }
    }

    @Test func refusesProtectedFoldersEvenIfConfigured() throws {
        let home = FileManager.default.homeDirectoryForCurrentUser
        let def = definition([ScanRoot(home, .itself), ScanRoot(home.appendingPathComponent("Library"), .itself)])
        #expect(throws: SafetyError.self) { try SafetyGuard.check(item(home), in: def) }
        #expect(throws: SafetyError.self) {
            try SafetyGuard.check(item(home.appendingPathComponent("Library")), in: def)
        }
        let docs = definition([ScanRoot(home, .children)])
        #expect(throws: SafetyError.self) {
            try SafetyGuard.check(item(home.appendingPathComponent("Documents")), in: docs)
        }
    }

    @Test func bundlesModeRespectsExtensionAndDepth() throws {
        let root = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: root) }
        let good = root.appendingPathComponent("2024-01-01/App.xcarchive")
        let tooDeep = root.appendingPathComponent("a/b/c/App.xcarchive")
        let wrongExt = root.appendingPathComponent("2024-01-01/notes.txt")
        for url in [good, tooDeep, wrongExt] { try writeFile(url, bytes: 1) }
        let def = definition([ScanRoot(root, .bundles(ext: "xcarchive", maxDepth: 2))])
        try SafetyGuard.check(item(good), in: def)
        #expect(throws: SafetyError.self) { try SafetyGuard.check(item(tooDeep), in: def) }
        #expect(throws: SafetyError.self) { try SafetyGuard.check(item(wrongExt), in: def) }
    }
}

@Suite struct ScannerTests {
    @Test func findsChildrenAndSortsBySize() throws {
        let root = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: root) }
        try writeFile(root.appendingPathComponent("small/file.bin"), bytes: 4_096)
        try writeFile(root.appendingPathComponent("big/file.bin"), bytes: 400_000)
        try writeFile(root.appendingPathComponent(".DS_Store"), bytes: 10)

        let result = Scanner().scan(definition([ScanRoot(root, .children)]), resolver: AppOwnerResolver())
        #expect(result.items.map(\.url.lastPathComponent) == ["big", "small"])
        #expect(result.items[0].size >= 400_000)
        #expect(result.anyRootExists)
        #expect(result.accessDenied.isEmpty)
    }

    @Test func unusedChildrenSkipsRecentFiles() throws {
        let root = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: root) }
        try writeFile(root.appendingPathComponent("new.pdf"), bytes: 100)
        let result = Scanner().scan(definition([ScanRoot(root, .unusedChildren(days: 30))]), resolver: AppOwnerResolver())
        #expect(result.items.isEmpty)
    }

    @Test func reportsFoldersMacOSWontLetUsRead() throws {
        let root = try makeTempDir()
        let locked = root.appendingPathComponent("locked")
        try writeFile(locked.appendingPathComponent("secret"), bytes: 10)
        try FileManager.default.setAttributes([.posixPermissions: 0o000], ofItemAtPath: locked.path)
        defer {
            try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: locked.path)
            try? FileManager.default.removeItem(at: root)
        }
        let result = Scanner().scan(definition([ScanRoot(locked, .children)]), resolver: AppOwnerResolver())
        #expect(result.items.isEmpty)
        #expect(result.accessDenied.count == 1)
    }

    @Test func missingFoldersAreNotErrors() throws {
        let missing = FileManager.default.temporaryDirectory.appendingPathComponent("does-not-exist-\(UUID())")
        let result = Scanner().scan(definition([ScanRoot(missing, .children)]), resolver: AppOwnerResolver())
        #expect(!result.anyRootExists)
        #expect(result.items.isEmpty)
    }
}

@Suite struct CleanerTests {
    @Test func permanentDeleteRemovesOnlyTheSelectedItem() throws {
        let root = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: root) }
        let doomed = root.appendingPathComponent("remove-me")
        let kept = root.appendingPathComponent("keep-me")
        try writeFile(doomed.appendingPathComponent("a"), bytes: 10)
        try writeFile(kept.appendingPathComponent("b"), bytes: 10)
        let def = definition([ScanRoot(root, .children)])

        let results = Cleaner().remove([item(doomed)], definitions: ["test": def], mode: .permanent)
        #expect(results.count == 1 && results[0].succeeded && results[0].wasPermanent)
        #expect(!FileManager.default.fileExists(atPath: doomed.path))
        #expect(FileManager.default.fileExists(atPath: kept.path))
        #expect(FileManager.default.fileExists(atPath: root.path))
    }

    @Test func moveToTrashCanBePutBack() throws {
        let root = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: root) }
        let file = root.appendingPathComponent("safeclean-test-\(UUID().uuidString).txt")
        try writeFile(file, bytes: 10)
        let def = definition([ScanRoot(root, .children)])

        let results = Cleaner().remove([item(file)], definitions: ["test": def], mode: .moveToTrash)
        let trashed = try #require(results.first?.trashURL)
        #expect(results[0].succeeded && !results[0].wasPermanent)
        #expect(!FileManager.default.fileExists(atPath: file.path))
        #expect(FileManager.default.fileExists(atPath: trashed.path))

        // "Put Back", then tidy up so the test leaves nothing in the real Trash.
        try FileManager.default.moveItem(at: trashed, to: file)
        #expect(FileManager.default.fileExists(atPath: file.path))
    }

    @Test func refusesItemsOutsideTheCategory() throws {
        let root = try makeTempDir()
        let other = try makeTempDir()
        defer {
            try? FileManager.default.removeItem(at: root)
            try? FileManager.default.removeItem(at: other)
        }
        let stranger = other.appendingPathComponent("important.doc")
        try writeFile(stranger, bytes: 10)
        let def = definition([ScanRoot(root, .children)])

        let results = Cleaner().remove([item(stranger)], definitions: ["test": def], mode: .permanent)
        #expect(results[0].succeeded == false)
        #expect(FileManager.default.fileExists(atPath: stranger.path))
    }

    @Test func permanentOnlyCategoriesNeverUseTheTrash() throws {
        let root = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: root) }
        let file = root.appendingPathComponent("old")
        try writeFile(file, bytes: 10)
        let def = definition([ScanRoot(root, .children)], permanentOnly: true)
        let results = Cleaner().remove([item(file)], definitions: ["test": def], mode: .moveToTrash)
        #expect(results[0].succeeded && results[0].wasPermanent && results[0].trashURL == nil)
    }
}

@Suite struct OwnerResolverTests {
    @Test func bundleIDHeuristic() {
        #expect(AppOwnerResolver.looksLikeBundleID("com.apple.Safari"))
        #expect(AppOwnerResolver.looksLikeBundleID("com.microsoft.VSCode.ShipIt"))
        #expect(!AppOwnerResolver.looksLikeBundleID("Homebrew"))
        #expect(!AppOwnerResolver.looksLikeBundleID("node-gyp"))
        #expect(!AppOwnerResolver.looksLikeBundleID("Microsoft Edge"))
        #expect(!AppOwnerResolver.looksLikeBundleID("com.apple"))
    }

    @Test func finderIsTreatedAsPartOfMacOS() {
        let owner = AppOwnerResolver().owner(forFolderNamed: "com.apple.finder")
        #expect(owner.status == .system)
        #expect(owner.name == "Finder")
    }

    @Test func unknownVendorAppIsReportedAsNotInstalled() {
        let owner = AppOwnerResolver().owner(forFolderNamed: "com.nonexistent-vendor-\(Int.random(in: 1000...9999)).someapp")
        #expect(owner.status == .notInstalled)
    }
}

@Suite struct CatalogTests {
    @Test func everyCategoryIsExplained() {
        let all = CategoryCatalog.all()
        #expect(Set(all.map(\.id)).count == all.count)
        for definition in all {
            #expect(!definition.whatItIs.isEmpty)
            #expect(!definition.impact.isEmpty)
            #expect(!definition.roots.isEmpty)
        }
    }

    @Test func catalogFoldersAreOnlyTheExpectedOnes() throws {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        let hidden = try #require(CategoryCatalog.darwinUserCacheDir()).standardizedFileURL.path
        let systemRoots = ["/Library/Caches", "/Library/Logs"]
        for definition in CategoryCatalog.all() {
            for root in definition.roots {
                let path = root.url.standardizedFileURL.path
                if definition.requiresAdmin {
                    #expect(systemRoots.contains(path), "\(path)")
                } else {
                    #expect(path.hasPrefix(home + "/") || path == hidden, "\(path)")
                }
            }
        }
    }

    @Test func systemCategoriesAreNeverPreselected() {
        for definition in CategoryCatalog.all() where definition.requiresAdmin || definition.recommendsRestart {
            #expect(definition.autoSelect == false, "\(definition.id)")
        }
    }
}

// MARK: - Administrator removal (tested without admin rights, on temporary files only)

/// Runs the generated command as the current user instead of as administrator.
private struct PlainShellRunner: PrivilegedRunner {
    func run(shellCommand: String, prompt: String) -> PrivilegedRunResult {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/sh")
        process.arguments = ["-c", shellCommand]
        do { try process.run() } catch { return .failed("\(error)") }
        process.waitUntilExit()
        return process.terminationStatus == 0 ? .ok : .failed("exit \(process.terminationStatus)")
    }
}

private struct CancellingRunner: PrivilegedRunner {
    func run(shellCommand: String, prompt: String) -> PrivilegedRunResult { .cancelled }
}

private let trickyNames = ["it's here", "a \"quoted\" name", "$(touch PWNED)", "back\\slash", "ticks `touch PWNED2`", "semi; touch PWNED3"]

private func adminDefinition(_ root: URL) -> CategoryDefinition {
    var d = definition([ScanRoot(root, .children)])
    d.requiresAdmin = true
    return d
}

@Suite struct AdminRemovalTests {
    @Test func shellCommandKeepsTrickyNamesAsPlainText() throws {
        let root = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: root) }
        let targets = trickyNames.map { root.appendingPathComponent($0) }
        for t in targets { try writeFile(t.appendingPathComponent("f"), bytes: 10) }
        let keep = root.appendingPathComponent("keep")
        try writeFile(keep, bytes: 10)

        let results = Cleaner(privileged: PlainShellRunner())
            .remove(targets.map { item($0) }, definitions: ["test": adminDefinition(root)], mode: .moveToTrash)

        #expect(results.allSatisfy { $0.succeeded && $0.wasPermanent && $0.trashURL == nil })
        for t in targets { #expect(!FileManager.default.fileExists(atPath: t.path), "\(t.lastPathComponent)") }
        #expect(FileManager.default.fileExists(atPath: keep.path))
        let leftovers = try FileManager.default.contentsOfDirectory(atPath: root.path)
        #expect(leftovers == ["keep"])
        let cwd = FileManager.default.currentDirectoryPath
        for marker in ["PWNED", "PWNED2", "PWNED3"] {
            #expect(!FileManager.default.fileExists(atPath: cwd + "/" + marker))
        }
    }

    @Test func appleScriptLayerKeepsTrickyNamesAsPlainText() throws {
        let root = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: root) }
        let targets = trickyNames.map { root.appendingPathComponent($0) }
        for t in targets { try writeFile(t, bytes: 10) }
        let keep = root.appendingPathComponent("keep")
        try writeFile(keep, bytes: 10)

        // Same osascript path the app uses, but without asking for admin rights.
        let runner = AppleScriptAdminRunner(useAdministratorPrivileges: false)
        let result = runner.run(shellCommand: AdminCommand.removalCommand(for: targets.map(\.path)), prompt: "test")
        #expect(result == .ok)
        let leftovers = try FileManager.default.contentsOfDirectory(atPath: root.path)
        #expect(leftovers == ["keep"])
    }

    @Test func cancellingThePasswordRemovesNothing() throws {
        let root = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: root) }
        let target = root.appendingPathComponent("system-cache")
        try writeFile(target, bytes: 10)
        let results = Cleaner(privileged: CancellingRunner())
            .remove([item(target)], definitions: ["test": adminDefinition(root)], mode: .permanent)
        #expect(results.count == 1 && !results[0].succeeded)
        #expect(results[0].error?.contains("cancelled") == true)
        #expect(FileManager.default.fileExists(atPath: target.path))
    }

    @Test func adminItemsOutsideTheirFolderNeverReachTheCommand() throws {
        let root = try makeTempDir()
        let other = try makeTempDir()
        defer {
            try? FileManager.default.removeItem(at: root)
            try? FileManager.default.removeItem(at: other)
        }
        let stranger = other.appendingPathComponent("important")
        try writeFile(stranger, bytes: 10)
        let results = Cleaner(privileged: PlainShellRunner())
            .remove([item(stranger)], definitions: ["test": adminDefinition(root)], mode: .permanent)
        #expect(!results[0].succeeded)
        #expect(FileManager.default.fileExists(atPath: stranger.path))
    }

    @Test func pathsWithLineBreaksAreRefused() {
        #expect(!AdminCommand.isAcceptable("/Library/Caches/bad\nname"))
        #expect(AdminCommand.isAcceptable("/Library/Caches/com.example.app"))
    }
}

// MARK: - What's inside & impacted areas

@Suite struct ContentAndImpactTests {
    @Test func recognisesBrowserStyleCacheFolders() {
        #expect(ContentKind.classify(folders: ["Google", "Chrome", "Default", "Cache", "Cache_Data"]) == .webContent)
        #expect(ContentKind.classify(folders: ["Google", "Chrome", "Default", "Code Cache", "js"]) == .compiledCode)
        #expect(ContentKind.classify(folders: ["com.microsoft.teams2", "GPUCache"]) == .graphics)
        #expect(ContentKind.classify(folders: ["com.apple.metal", "abc"]) == .graphics)
        #expect(ContentKind.classify(folders: ["com.example.app", "ShipIt"]) == .updates)
        #expect(ContentKind.classify(folders: ["com.example.app", "random"]) == .other)
    }

    @Test func outermostFolderWinsInsidePackageCaches() {
        // A package called "images" inside the Yarn cache is still a downloaded package.
        #expect(ContentKind.classify(folders: ["Yarn", "v6", "npm-images-1.0", "images"]) == .packages)
    }

    @Test func recognisesFilesByName() {
        #expect(ContentKind.classify(fileName: "Cache.db") == .webContent)
        #expect(ContentKind.classify(fileName: "crash.log") == .logs)
        #expect(ContentKind.classify(fileName: "data.bin") == nil)
    }

    @Test func scanSplitsSizeByKind() throws {
        let root = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: root) }
        let app = root.appendingPathComponent("com.example.browser")
        try writeFile(app.appendingPathComponent("Default/Cache/Cache_Data/f1"), bytes: 300_000)
        try writeFile(app.appendingPathComponent("Default/GPUCache/g1"), bytes: 100_000)
        try writeFile(app.appendingPathComponent("notes.log"), bytes: 20_000)

        let result = Scanner().scan(definition([ScanRoot(root, .children)]), resolver: AppOwnerResolver())
        let contents = try #require(result.items.first?.contents)
        #expect(contents.map(\.kind) == [.webContent, .graphics, .logs])
        #expect(contents.reduce(0) { $0 + $1.size } == result.items[0].size)
    }

    private func cacheItem(_ contents: [ContentPart], status: OwnerStatus = .installed) -> CleanupItem {
        CleanupItem(url: URL(fileURLWithPath: "/tmp/x"), categoryID: CategoryID.appCaches, name: "Browser",
                    detail: nil, note: nil, noteIsWarning: false, size: contents.reduce(0) { $0 + $1.size },
                    lastActivity: nil, ownerStatus: status, ownerName: "Browser", ownerAppURL: nil,
                    isDirectory: true, partiallyReadable: false, suggested: false, contents: contents)
    }

    @Test func impactListWarnsFirstWhenTheAppIsOpen() throws {
        let caches = try #require(CategoryCatalog.all().first { $0.id == CategoryID.appCaches })
        let item = cacheItem([ContentPart(kind: .webContent, size: 600_000_000),
                              ContentPart(kind: .compiledCode, size: 200_000_000)], status: .running)
        let areas = ImpactAnalyzer.areas(for: item, in: caches, appIsOpen: true)
        #expect(areas.first?.id == "open")
        #expect(areas.first?.level == .warning)
        #expect(areas.contains { $0.id == "content-webContent" && $0.size == 600_000_000 })
        #expect(areas.contains { $0.id == "data" })           // 600 MB has to be downloaded again
        #expect(areas.contains { $0.id == "settings" && $0.level == .unaffected })
        #expect(ImpactAnalyzer.summary(for: item, in: caches).hasPrefix("app is open, web content"))
    }

    @Test func noInternetNoticeForLocallyRebuiltCaches() throws {
        let caches = try #require(CategoryCatalog.all().first { $0.id == CategoryID.appCaches })
        let item = cacheItem([ContentPart(kind: .graphics, size: 500_000_000)])
        let areas = ImpactAnalyzer.areas(for: item, in: caches, appIsOpen: false)
        #expect(!areas.contains { $0.id == "data" || $0.id == "open" })
    }

    @Test func personalFilesShowWhatIsLostNotCacheAdvice() throws {
        let downloads = try #require(CategoryCatalog.all().first { $0.id == CategoryID.downloads })
        let item = cacheItem([ContentPart(kind: .other, size: 10)])
        let areas = ImpactAnalyzer.areas(for: item, in: downloads, appIsOpen: false)
        #expect(areas.map(\.id) == ["loss"])
        #expect(areas[0].level == .warning)
    }
}

@Suite struct StorageTests {
    @Test func measuresChildrenBiggestFirst() throws {
        let root = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: root) }
        try writeFile(root.appendingPathComponent("big/inner/a.bin"), bytes: 300_000)
        try writeFile(root.appendingPathComponent("big/small.bin"), bytes: 10_000)
        try writeFile(root.appendingPathComponent("small.bin"), bytes: 50_000)

        let result = DiskMeasurer.measure(root)
        #expect(result.rootStatus == .ok)
        #expect(result.children.map(\.name) == ["big", "small.bin"])
        let big = try #require(result.children.first)
        #expect(big.isDirectory)
        #expect(big.size >= 310_000)
        #expect(big.biggestInside == "inner")
        #expect(result.total >= big.size + result.children[1].size)
    }

    @Test func filtersLeaveItemsOut() throws {
        let root = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: root) }
        try writeFile(root.appendingPathComponent(".gradle/a.bin"), bytes: 1_000)
        try writeFile(root.appendingPathComponent(".Trash/b.bin"), bytes: 1_000)
        try writeFile(root.appendingPathComponent("Documents/c.bin"), bytes: 1_000)

        let hidden = DiskMeasurer.measure(root, include: StorageRoot(root, .hidden(except: [".Trash"])).includes)
        #expect(hidden.children.map(\.name) == [".gradle"])
        let visible = DiskMeasurer.measure(root, include: StorageRoot(root, .visible(except: ["Documents"])).includes)
        #expect(visible.children.isEmpty)
    }

    @Test func hardLinksCountOnceAndSymlinksAreNotFollowed() throws {
        let root = try makeTempDir()
        let outside = try makeTempDir()
        defer {
            try? FileManager.default.removeItem(at: root)
            try? FileManager.default.removeItem(at: outside)
        }
        let file = root.appendingPathComponent("a/file.bin")
        try writeFile(file, bytes: 200_000)
        try FileManager.default.createDirectory(at: root.appendingPathComponent("b"), withIntermediateDirectories: true)
        try FileManager.default.linkItem(at: file, to: root.appendingPathComponent("b/link.bin"))
        try writeFile(outside.appendingPathComponent("huge.bin"), bytes: 1_000_000)
        try FileManager.default.createSymbolicLink(at: root.appendingPathComponent("c"), withDestinationURL: outside)

        let result = DiskMeasurer.measure(root)
        #expect(result.total >= 200_000)
        #expect(result.total < 400_000)
    }

    @Test func missingAndUnreadableFolders() throws {
        let root = try makeTempDir()
        let locked = root.appendingPathComponent("locked")
        try writeFile(locked.appendingPathComponent("x.bin"), bytes: 1_000)
        try FileManager.default.setAttributes([.posixPermissions: 0o000], ofItemAtPath: locked.path)
        defer {
            try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: locked.path)
            try? FileManager.default.removeItem(at: root)
        }
        #expect(DiskMeasurer.measure(root.appendingPathComponent("nope")).rootStatus == .missing)
        #expect(DiskMeasurer.measure(locked).rootStatus == .denied)
        let parent = DiskMeasurer.measure(root)
        #expect(parent.partial)
        #expect(parent.children.first?.partial == true)
    }

    @Test func volumeSizeIsSensible() throws {
        let used = try #require(DiskMeasurer.volumeUsed("/"))
        let disk = try #require(DiskInfo.current())
        #expect(used > 1_000_000_000)
        #expect(used < disk.total)
    }

    /// The automatic measurement must never read folders macOS guards with a permission prompt.
    @Test func automaticAreasLeavePrivateFoldersAlone() {
        let home = URL(fileURLWithPath: "/Users/someone")
        let privatePaths = ["Desktop", "Documents", "Downloads", "Library/Containers", "Library/Group Containers",
                            "Library/Mobile Documents", "Library/CloudStorage", "Library/Mail", "Library/Messages", ".Trash"]
            .map { home.appendingPathComponent($0).path }
        for area in StorageCatalog.areas(home: home) where !area.isPrivate {
            for root in area.roots {
                let path = root.url.path
                #expect(!privatePaths.contains { path == $0 || path.hasPrefix($0 + "/") }, "\(area.id) reads \(path)")
                for privatePath in privatePaths where privatePath.hasPrefix(path + "/") {
                    let first = String(privatePath.dropFirst(path.count + 1).split(separator: "/")[0])
                    #expect(!root.includes(first), "\(area.id) would read \(privatePath)")
                }
            }
        }
    }

    @Test func areasDoNotCountTheSameFolderTwice() {
        let home = URL(fileURLWithPath: "/Users/someone")
        let roots = StorageCatalog.areas(home: home).flatMap { area in area.roots.map { (area.id, $0) } }
        for (idA, a) in roots {
            for (idB, b) in roots where a.url.path != b.url.path && a.url.path.hasPrefix(b.url.path + "/") {
                let first = String(a.url.path.dropFirst(b.url.path.count + 1).split(separator: "/")[0])
                #expect(!b.includes(first), "\(a.url.path) (\(idA)) is also counted by \(idB)")
            }
        }
    }

    @Test func analyzerNamesAppsAndExplainsKnownFolders() throws {
        let home = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: home) }
        try writeFile(home.appendingPathComponent("Applications/Thing.app/Contents/MacOS/Thing"), bytes: 20_000)
        try writeFile(home.appendingPathComponent(".gradle/caches/x.bin"), bytes: 30_000)
        let area = StorageArea(id: "t", name: "T", symbol: "folder", summary: "", advice: "",
                               source: .folders([StorageRoot(home.appendingPathComponent("Applications")),
                                                 StorageRoot(home, .hidden(except: []))]))

        let result = StorageAnalyzer(home: home).analyze(area, resolver: AppOwnerResolver())
        #expect(result.found)
        #expect(result.size >= 50_000)
        let app = try #require(result.entries.first { $0.isApp })
        #expect(app.name == "Thing")
        #expect(!app.canOpen)
        let gradle = try #require(result.entries.first { $0.name == ".gradle" })
        #expect(gradle.canOpen)
        #expect(gradle.note?.contains("Gradle") == true)
        #expect(gradle.biggestInside == "caches")
    }
}
