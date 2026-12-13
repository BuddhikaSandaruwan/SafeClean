import SwiftUI
import AppKit
import SafeCleanCore

enum ItemSort: String, CaseIterable, Identifiable {
    case size = "Size"
    case name = "Name"
    case date = "Date"
    var id: String { rawValue }
}

struct CategoryDetailView: View {
    @Environment(CleanerStore.self) private var store
    let categoryID: String
    @State private var sort: ItemSort = .size

    var body: some View {
        if let definition = store.definition(categoryID) {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    header(definition)
                    explanations(definition)
                    banners(definition)
                    itemsSection(definition)
                }
                .padding(24)
                .frame(maxWidth: 1100, alignment: .leading)
            }
        }
    }

    // MARK: Header & explanations

    private func header(_ definition: CategoryDefinition) -> some View {
        HStack(alignment: .center, spacing: 14) {
            Image(systemName: definition.symbol)
                .font(.system(size: 30))
                .foregroundStyle(definition.risk.color)
                .frame(width: 52, height: 52)
                .background(definition.risk.color.opacity(0.12), in: RoundedRectangle(cornerRadius: 12))
            VStack(alignment: .leading, spacing: 4) {
                Text(definition.name).font(.largeTitle.bold())
                HStack(spacing: 10) {
                    RiskBadge(risk: definition.risk)
                    Text(store.statusText(of: definition.id))
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }
            }
            Spacer()
        }
    }

    private func explanations(_ definition: CategoryDefinition) -> some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 260), spacing: 12, alignment: .top)], alignment: .leading, spacing: 12) {
            InfoCard(title: "What is it?", symbol: "questionmark.circle.fill",
                     text: definition.whatItIs)
            InfoCard(title: "What happens if you remove it?", symbol: "exclamationmark.bubble.fill",
                     text: definition.impact, tint: definition.risk.color)
            InfoCard(title: "Can you get it back?", symbol: "arrow.uturn.backward.circle.fill",
                     text: definition.permanentOnly
                        ? "No. These items are already in the Trash, so removing them erases them."
                        : definition.requiresAdmin
                            ? (definition.recoverability == .regenerates
                                ? "Yes, macOS re-creates them when needed. They are erased directly, not moved to the Trash."
                                : "No. System files are erased directly, not moved to the Trash, so they're gone unless you have a backup.")
                            : definition.recoverability.title,
                     footnote: definition.tip.map { "Tip: \($0)" })
        }
    }

    @ViewBuilder
    private func banners(_ definition: CategoryDefinition) -> some View {
        let result = store.results[definition.id]
        if let running = result?.runningRelatedApps, !running.isEmpty {
            Banner(symbol: "exclamationmark.triangle.fill",
                   text: "\(running.joined(separator: " and ")) \(running.count == 1 ? "is" : "are") open right now. Quit before cleaning these files. Nothing from here was pre-selected.")
        }
        if let denied = result?.accessDenied, !denied.isEmpty {
            Banner(symbol: "lock.fill",
                   text: "macOS didn't let SafeClean read \(denied.map(\.tildePath).joined(separator: ", ")). To include it, turn on SafeClean in System Settings > Privacy & Security > Full Disk Access, then scan again.",
                   tint: .blue,
                   actionTitle: "Open Settings") { store.openFullDiskAccessSettings() }
        }
        if definition.requiresAdmin {
            Banner(symbol: "lock.shield.fill",
                   text: "These belong to macOS, so cleaning them needs your administrator password. macOS asks for it in its own window when you confirm; SafeClean never sees or stores it. Nothing here is selected automatically.",
                   tint: .purple)
        }
        if definition.recommendsRestart {
            Banner(symbol: "arrow.clockwise.circle.fill",
                   text: "Restart your Mac after cleaning these, so macOS and your apps start with fresh caches.",
                   tint: .blue)
        }
        if definition.risk == .review {
            Banner(symbol: "eye.fill",
                   text: "These may be files you want to keep, so nothing here is selected automatically. Tick only what you're sure about.",
                   tint: .red)
        }
    }

    // MARK: Items

    @ViewBuilder
    private func itemsSection(_ definition: CategoryDefinition) -> some View {
        switch store.status(of: definition.id) {
        case .notScanned:
            placeholder("Not scanned yet", symbol: "magnifyingglass",
                        text: "Click Scan in the toolbar to see what's here.")
        case .scanning:
            HStack(spacing: 10) {
                ProgressView().controlSize(.small)
                Text("Measuring folders…").foregroundStyle(.secondary)
            }
            .padding(.top, 20)
        case .needsPermission:
            placeholder("No access", symbol: "lock",
                        text: "Give SafeClean Full Disk Access to look inside this folder.")
        case .notFound:
            placeholder("Not on this Mac", symbol: "checkmark.circle",
                        text: "None of these folders exist, so there's nothing to clean.")
        case .empty:
            placeholder("Nothing to clean", symbol: "checkmark.circle",
                        text: "This folder is empty or nothing matched.")
        case .found:
            itemList(definition)
        }
    }

    private func placeholder(_ title: String, symbol: String, text: String) -> some View {
        ContentUnavailableView(title, systemImage: symbol, description: Text(text))
            .frame(maxWidth: .infinity)
            .padding(.vertical, 30)
    }

    private func itemList(_ definition: CategoryDefinition) -> some View {
        let items = sorted(store.items(in: definition.id))
        let selectedCount = store.selectedItems(in: definition.id).count
        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                Text("\(items.count) items")
                    .font(.title3.bold())
                Text("\(selectedCount) selected · \(store.selectedSize(in: definition.id).byteString)")
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
                Spacer()
                Picker("Sort by", selection: $sort) {
                    ForEach(ItemSort.allCases) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)
                .frame(width: 200)
                Menu("Select") {
                    Button("Select All") { store.setSelected(items, true) }
                    Button("Select Suggested (low risk)") { store.selectSuggested(in: definition.id) }
                    Button("Select None") { store.setSelected(items, false) }
                }
                .fixedSize()
            }
            LazyVStack(spacing: 6) {
                ForEach(items) { item in
                    ItemRow(item: item,
                            dateLabel: definition.id == CategoryID.downloads ? "Last used" : "Modified",
                            showContents: definition.recoverability != .permanent)
                }
            }
        }
    }

    private func sorted(_ items: [CleanupItem]) -> [CleanupItem] {
        switch sort {
        case .size: return items.sorted { $0.size > $1.size }
        case .name: return items.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        case .date: return items.sorted { ($0.lastActivity ?? .distantFuture) < ($1.lastActivity ?? .distantFuture) }
        }
    }
}

struct ItemRow: View {
    @Environment(CleanerStore.self) private var store
    let item: CleanupItem
    let dateLabel: String
    var showContents = true

    var body: some View {
        let selected = store.isSelected(item)
        HStack(alignment: .top, spacing: 10) {
            Toggle("", isOn: Binding(get: { store.isSelected(item) }, set: { store.setSelected(item, $0) }))
                .toggleStyle(.checkbox)
                .labelsHidden()
                .padding(.top, 6)
            ItemIcon(item: item)
            VStack(alignment: .leading, spacing: 3) {
                Text(item.name)
                    .fontWeight(.medium)
                    .lineLimit(1)
                    .truncationMode(.middle)
                if let detail = item.detail {
                    Text(detail)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
                if let note = item.note {
                    Label(note, systemImage: item.noteIsWarning ? "exclamationmark.triangle.fill" : "info.circle")
                        .font(.caption)
                        .foregroundStyle(item.noteIsWarning ? Color.orange : Color.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if showContents && !item.contents.isEmpty {
                    ContentChips(parts: item.contents)
                        .padding(.top, 1)
                }
                if item.partiallyReadable {
                    Label("macOS protects some files inside. The size may be too small and they may not all be removed.",
                          systemImage: "lock")
                        .font(.caption)
                        .foregroundStyle(.orange)
                }
                Text(item.url.tildePath)
                    .font(.caption2.monospaced())
                    .foregroundStyle(.tertiary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .help(item.url.path)
            }
            Spacer(minLength: 12)
            VStack(alignment: .trailing, spacing: 3) {
                Text(item.size.byteString)
                    .font(.body.weight(.semibold).monospacedDigit())
                if let date = item.lastActivity {
                    Text("\(dateLabel) \(date.formatted(.relative(presentation: .named)))")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Button("Clean\u{2026}") { store.itemToClean = item }
                    .controlSize(.small)
                    .padding(.top, 2)
                    .disabled(store.isScanning || store.isCleaning)
                    .help("See exactly what removing just this affects, then clean it")
            }
            Button {
                store.reveal(item)
            } label: {
                Image(systemName: "magnifyingglass")
            }
            .buttonStyle(.borderless)
            .help("Show in Finder")
            .padding(.top, 2)
        }
        .padding(.vertical, 8)
        .padding(.horizontal, 12)
        .background(selected ? Color.accentColor.opacity(0.09) : Color.primary.opacity(0.03),
                    in: RoundedRectangle(cornerRadius: 8))
        .contentShape(Rectangle())
        .onTapGesture { store.toggle(item) }
        .contextMenu {
            Button("Show in Finder") { store.reveal(item) }
            Button("Copy Path") {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(item.url.path, forType: .string)
            }
        }
    }
}
