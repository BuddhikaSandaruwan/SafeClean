import SwiftUI
import SafeCleanCore

struct ContentView: View {
    @Environment(CleanerStore.self) private var store

    var body: some View {
        @Bindable var store = store
        NavigationSplitView {
            SidebarView()
                .navigationSplitViewColumnWidth(min: 240, ideal: 270, max: 340)
        } detail: {
            detailView
                .safeAreaInset(edge: .bottom, spacing: 0) {
                    if store.sidebarSelection != .storage { SelectionBar() }
                }
        }
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button {
                    Task { await store.scan() }
                } label: {
                    Label(store.hasScanned ? "Scan Again" : "Scan", systemImage: "arrow.clockwise")
                }
                .disabled(store.isScanning || store.isCleaning)
                .help("Look for files that can be cleaned. Scanning never deletes anything.")
            }
        }
        .sheet(isPresented: $store.showingReview) {
            ReviewSheet()
                .environment(store)
        }
        .sheet(item: $store.itemToClean) { item in
            ItemCleanSheet(item: item)
                .environment(store)
        }
        .task {
            if let dir = ProcessInfo.processInfo.environment["SAFECLEAN_SNAPSHOT_DIR"] {
                await DebugSnapshot.run(store: store, directory: dir)
            }
        }
    }

    @ViewBuilder
    private var detailView: some View {
        switch store.sidebarSelection {
        case .category(let id):
            CategoryDetailView(categoryID: id).id(id)
        case .storage:
            StorageView()
        default:
            OverviewView()
        }
    }
}

// MARK: - Sidebar

struct SidebarView: View {
    @Environment(CleanerStore.self) private var store

    var body: some View {
        @Bindable var store = store
        List(selection: $store.sidebarSelection) {
            Label("Overview", systemImage: "chart.pie")
                .tag(SidebarItem.overview)
            StorageSidebarRow()
                .tag(SidebarItem.storage)
            Section("What can be cleaned") {
                ForEach(store.definitions) { definition in
                    SidebarCategoryRow(definition: definition)
                        .tag(SidebarItem.category(definition.id))
                }
            }
        }
        .listStyle(.sidebar)
    }
}

struct StorageSidebarRow: View {
    @Environment(CleanerStore.self) private var store

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "chart.bar.xaxis")
                .frame(width: 20)
            VStack(alignment: .leading, spacing: 1) {
                Text("What's Using Space")
                Text(store.isMeasuringStorage ? "Measuring…"
                     : store.storageMeasuredAt == nil ? "See every folder's size" : "Measured \(store.storageMeasuredTotal.byteString)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 4)
            if store.isMeasuringStorage { ProgressView().controlSize(.small) }
        }
        .padding(.vertical, 2)
    }
}

struct SidebarCategoryRow: View {
    @Environment(CleanerStore.self) private var store
    let definition: CategoryDefinition

    var body: some View {
        let selected = store.selectedSize(in: definition.id)
        HStack(spacing: 8) {
            Image(systemName: definition.symbol)
                .foregroundStyle(definition.risk.color)
                .frame(width: 20)
            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 4) {
                    Text(definition.name).lineLimit(1)
                    if definition.requiresAdmin {
                        Image(systemName: "lock.fill")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .help("Needs your administrator password to clean")
                    }
                }
                Text(store.statusText(of: definition.id))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 4)
            if case .scanning = store.status(of: definition.id) {
                ProgressView().controlSize(.small)
            } else if selected > 0 {
                Text(selected.byteString)
                    .font(.caption.weight(.semibold).monospacedDigit())
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(Color.accentColor.opacity(0.18), in: Capsule())
                    .help("Selected for cleaning")
            }
        }
        .padding(.vertical, 2)
    }
}

// MARK: - Bottom bar

struct SelectionBar: View {
    @Environment(CleanerStore.self) private var store

    var body: some View {
        let count = store.selectedIDs.count
        HStack(spacing: 12) {
            Image(systemName: count == 0 ? "circle.dashed" : "checkmark.circle.fill")
                .font(.title2)
                .foregroundStyle(count == 0 ? Color.secondary : Color.accentColor)
            VStack(alignment: .leading, spacing: 2) {
                Text(count == 0 ? "Nothing selected" : "\(count) item\(count == 1 ? "" : "s") selected · \(store.selectedSize.byteString)")
                    .font(.headline)
                    .monospacedDigit()
                Text("Nothing is removed until you review the list and confirm.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Button("Clear Selection") { store.selectedIDs.removeAll() }
                .disabled(count == 0)
            Button {
                store.showingReview = true
            } label: {
                Label("Review & Clean…", systemImage: "checklist")
                    .padding(.horizontal, 4)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .disabled(count == 0 || store.isScanning || store.isCleaning)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
        .background(.bar)
        .overlay(alignment: .top) { Divider() }
    }
}
