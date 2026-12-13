import SwiftUI
import AppKit

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        if ProcessInfo.processInfo.environment["SAFECLEAN_SNAPSHOT_DIR"] == nil {
            NSApp.activate()
        }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}

@main
struct SafeCleanApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @State private var store = CleanerStore()

    var body: some Scene {
        Window("SafeClean", id: "main") {
            ContentView()
                .environment(store)
                .frame(minWidth: 960, minHeight: 620)
        }
        .defaultSize(width: 1200, height: 800)
        .commands {
            CommandGroup(replacing: .newItem) {}
            CommandMenu("Cleanup") {
                Button("Scan") { Task { await store.scan() } }
                    .keyboardShortcut("r", modifiers: .command)
                    .disabled(store.isScanning || store.isCleaning)
                Button("Review & Clean…") { store.showingReview = true }
                    .keyboardShortcut(.return, modifiers: .command)
                    .disabled(store.selectedIDs.isEmpty || store.isScanning)
                Divider()
                Button("Open Cleanup History") { store.openHistory() }
                Button("Open Full Disk Access Settings") { store.openFullDiskAccessSettings() }
            }
        }
    }
}
