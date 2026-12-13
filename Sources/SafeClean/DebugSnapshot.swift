import SwiftUI
import AppKit
import SafeCleanCore

/// Development aid: when SAFECLEAN_SNAPSHOT_DIR is set, the app scans, saves PNG images of its
/// main screens and the review sheet, then quits. It only opens the review sheet; it never cleans.
@MainActor
enum DebugSnapshot {
    static func run(store: CleanerStore, directory: String) async {
        let out = URL(fileURLWithPath: directory, isDirectory: true)
        try? FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)

        await pause(1.5)
        capture(out, "1-welcome")

        await store.scan()
        store.sidebarSelection = .overview
        await pause(1.5)
        capture(out, "2-overview")

        // Storage breakdown (private folders are never measured here, so macOS asks nothing).
        store.sidebarSelection = .storage
        await pause(0.5)
        while store.storageMeasuredAt == nil || store.isMeasuringStorage { await pause(0.5) }
        await pause(1.0)
        capture(out, "9-storage")
        // Every card at full length (the window only shows the top).
        let cards = VStack(alignment: .leading, spacing: 20) {
            ForEach(store.storageRows) { StorageAreaCard(result: $0) }
        }
        .padding(28)
        .frame(width: 1100)
        .background(Color(nsColor: .windowBackgroundColor))
        .environment(store)
        .environment(\.colorScheme, .dark)
        let renderer = ImageRenderer(content: cards)
        renderer.scale = 1
        if let image = renderer.nsImage, let tiff = image.tiffRepresentation,
           let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]) {
            try? png.write(to: out.appendingPathComponent("9-storage-cards.png"))
        }

        if let folder = store.storageResults[StorageAreaID.appData]?.entries.first(where: \.canOpen) {
            store.openFolder(folder.url)
            await pause(0.5)
            while store.folderContents[folder.url.path] == nil { await pause(0.5) }
            await pause(1.0)
            capture(out, "10-storage-folder")
            store.storagePath = []
        }

        store.sidebarSelection = .category(CategoryID.appCaches)
        await pause(1.5)
        capture(out, "3-app-caches")

        // The per-app window for the biggest app cache (only opened, never confirmed).
        store.itemToClean = store.items(in: CategoryID.appCaches).first
        await pause(1.5)
        capture(out, "8-item-sheet")
        store.itemToClean = nil
        await pause(0.8)

        store.sidebarSelection = .category(CategoryID.trash)
        await pause(1.0)
        capture(out, "4-trash-no-access")

        store.sidebarSelection = .category(CategoryID.hiddenCaches)
        await pause(1.0)
        capture(out, "6-hidden-system-caches")

        store.sidebarSelection = .category(CategoryID.systemLogs)
        await pause(1.0)
        capture(out, "7-system-logs")

        // Review screenshot only: pick a few system items. Nothing is cleaned.
        store.selectedIDs = []
        store.setSelected(Array(store.items(in: CategoryID.hiddenCaches).prefix(2)), true)
        store.setSelected(Array(store.items(in: CategoryID.systemLogs).prefix(2)), true)
        store.sidebarSelection = .overview
        store.showingReview = true
        await pause(2.0)
        capture(out, "5-review")

        store.showingReview = false
        await pause(0.5)
        NSApp.terminate(nil)
    }

    private static func pause(_ seconds: Double) async {
        try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
    }

    private static func capture(_ dir: URL, _ name: String) {
        let windows = NSApp.windows.filter { $0.isVisible && $0.contentView != nil }
        for (index, window) in windows.enumerated() {
            guard let view = window.contentView?.superview ?? window.contentView else { continue }
            let bounds = view.bounds
            guard let rep = view.bitmapImageRepForCachingDisplay(in: bounds) else { continue }
            view.cacheDisplay(in: bounds, to: rep)
            guard let data = rep.representation(using: .png, properties: [:]) else { continue }
            let suffix = index == 0 ? "" : "-window\(index)"
            try? data.write(to: dir.appendingPathComponent("\(name)\(suffix).png"))
        }
    }
}
