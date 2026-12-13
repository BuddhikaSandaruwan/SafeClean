import SwiftUI
import AppKit
import SafeCleanCore

/// Clean one app's cache (or any single item) after seeing exactly which areas it affects.
struct ItemCleanSheet: View {
    @Environment(CleanerStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    let item: CleanupItem

    @State private var appOpen: Bool
    @State private var quitting = false
    @State private var quitFailed = false
    @State private var includedRelated: Set<String> = []
    @State private var mode: DeleteMode = .moveToTrash
    @State private var acknowledged = false
    @State private var askPermanent = false
    @State private var report: CleanupReport?

    init(item: CleanupItem) {
        self.item = item
        _appOpen = State(initialValue: item.ownerStatus == .running)
    }

    private var definition: CategoryDefinition? { store.definition(item.categoryID) }
    private var appName: String { item.ownerName ?? item.name }
    private var related: [CleanupItem] { store.relatedItems(for: item) }
    private var itemsToClean: [CleanupItem] { [item] + related.filter { includedRelated.contains($0.id) } }
    private var totalSize: Int64 { itemsToClean.reduce(0) { $0 + $1.size } }

    var body: some View {
        Group {
            if let report {
                ReportView(report: report) { dismiss() }
            } else if let definition {
                content(definition)
            }
        }
        .frame(width: 720, height: 740)
        .interactiveDismissDisabled(store.isCleaning)
        .task(id: item.id) { await watchApp() }
    }

    // MARK: Layout

    private func content(_ definition: CategoryDefinition) -> some View {
        let areas = ImpactAnalyzer.areas(for: item, in: definition, appIsOpen: appOpen)
        let affected = areas.filter { $0.level != .unaffected && $0.id != "open" }
        let unaffected = areas.filter { $0.level == .unaffected }

        return VStack(spacing: 0) {
            header(definition)
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    if appOpen { appOpenBanner }
                    if definition.recoverability != .permanent && !item.contents.isEmpty {
                        ContentBar(parts: item.contents, total: item.size)
                    }
                    impactSection("What will be affected", areas: affected)
                    if !unaffected.isEmpty {
                        impactSection("Not affected", areas: unaffected)
                    }
                    ImpactLine(symbol: "arrow.uturn.backward", title: "Can you get it back?",
                               text: recoverabilityText(for: definition, mode: mode))
                    if !related.isEmpty { relatedSection }
                }
                .padding(20)
            }
            Divider()
            footer(definition)
        }
        .overlay {
            if store.isCleaning {
                ZStack {
                    Color.black.opacity(0.15)
                    ProgressView("Cleaning…")
                        .padding(28)
                        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14))
                }
            }
        }
        .alert("Delete permanently?", isPresented: $askPermanent) {
            Button("Delete Permanently", role: .destructive) { run() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("\(totalSize.byteString) will be erased without going to the Trash. This can't be undone.")
        }
    }

    private func header(_ definition: CategoryDefinition) -> some View {
        HStack(alignment: .top, spacing: 14) {
            ItemIcon(item: item, size: 48)
            VStack(alignment: .leading, spacing: 4) {
                Text(title(definition))
                    .font(.title2.bold())
                    .lineLimit(2)
                Text([definition.name, item.size.byteString, item.ownerName.map { "used by \($0)" }]
                        .compactMap { $0 }.joined(separator: " · "))
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
                Text(item.url.tildePath)
                    .font(.caption.monospaced())
                    .foregroundStyle(.tertiary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .textSelection(.enabled)
            }
            Spacer()
            RiskBadge(risk: definition.risk)
        }
        .padding(20)
    }

    private var appOpenBanner: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(.orange)
                    .font(.title3)
                VStack(alignment: .leading, spacing: 4) {
                    Text("\(appName) is open").font(.headline)
                    Text("Quit it before cleaning. Otherwise it may re-create these files right away or behave oddly until it restarts. Quitting asks the app to close normally, so it can save your work first.")
                        .font(.callout)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 8)
                if item.ownerAppURL != nil {
                    Button {
                        Task { await quitApp() }
                    } label: {
                        if quitting {
                            ProgressView().controlSize(.small).frame(width: 80)
                        } else {
                            Text("Quit \(appName)")
                        }
                    }
                    .disabled(quitting)
                }
            }
            if quitFailed {
                Text("\(appName) didn't quit. It may be asking you to save something; check its window.")
                    .font(.caption)
                    .foregroundStyle(.orange)
            }
        }
        .padding(12)
        .background(Color.orange.opacity(0.10), in: RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Color.orange.opacity(0.3)))
    }

    private func impactSection(_ title: String, areas: [ImpactArea]) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title).font(.headline)
            ForEach(areas) { area in
                ImpactRow(area: area)
            }
        }
        .cardStyle()
    }

    private var relatedSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Other files from \(appName)").font(.headline)
            Text("Found in other places. Tick any you want to clean at the same time.")
                .font(.callout)
                .foregroundStyle(.secondary)
            ForEach(related) { other in
                Toggle(isOn: Binding(
                    get: { includedRelated.contains(other.id) },
                    set: { on in
                        if on { includedRelated.insert(other.id) } else { includedRelated.remove(other.id) }
                    })) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("\(store.definition(other.categoryID)?.name ?? "Other") · \(other.size.byteString)")
                            .fontWeight(.medium)
                        if let note = other.note {
                            Text(note).font(.caption).foregroundStyle(.secondary)
                        }
                        Text(other.url.tildePath)
                            .font(.caption2.monospaced())
                            .foregroundStyle(.tertiary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }
                }
                .toggleStyle(.checkbox)
            }
        }
        .cardStyle()
    }

    private func footer(_ definition: CategoryDefinition) -> some View {
        let needsAck = appOpen || mode == .permanent || definition.erasesDirectly || definition.risk == .review
        return VStack(alignment: .leading, spacing: 12) {
            if definition.erasesDirectly {
                Label(definition.requiresAdmin
                        ? "System files are erased directly. macOS will ask for your administrator password."
                        : "This is already in the Trash, so it will be erased permanently.",
                      systemImage: "info.circle")
                    .font(.callout)
            } else {
                Picker("Remove by:", selection: $mode) {
                    Text("Moving to Trash (recommended). You can put it back until you empty the Trash.")
                        .tag(DeleteMode.moveToTrash)
                    Text("Deleting permanently. Frees space right away, but can't be undone.")
                        .tag(DeleteMode.permanent)
                }
                .pickerStyle(.radioGroup)
            }

            if needsAck {
                Toggle(isOn: $acknowledged) {
                    Text(appOpen
                         ? "Clean anyway, even though \(appName) is open."
                         : "I've read what will be affected and want to continue.")
                        .fontWeight(.medium)
                }
                .toggleStyle(.checkbox)
            }

            HStack {
                Button("Cancel") { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Spacer()
                Text(itemsToClean.count == 1 ? totalSize.byteString : "\(itemsToClean.count) items · \(totalSize.byteString)")
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
                Button(actionTitle(definition), role: mode == .permanent || definition.erasesDirectly ? .destructive : nil) {
                    if mode == .permanent && !definition.erasesDirectly { askPermanent = true } else { run() }
                }
                .buttonStyle(.borderedProminent)
                .tint(mode == .permanent || definition.erasesDirectly ? .red : .accentColor)
                .controlSize(.large)
                .disabled(store.isCleaning || (needsAck && !acknowledged))
            }
        }
        .padding(20)
    }

    private func title(_ definition: CategoryDefinition) -> String {
        if definition.recoverability == .permanent { return "Remove \u{201C}\(item.name)\u{201D}?" }
        if let owner = item.ownerName, item.ownerStatus != .system { return "Clean the \(owner) cache?" }
        return "Clean \(item.name)?"
    }

        private func actionTitle(_ definition: CategoryDefinition) -> String {
        if definition.erasesDirectly { return "Erase" }
        return mode == .permanent ? "Delete Permanently" : "Move to Trash"
    }

    // MARK: Actions

    private func run() {
        let items = itemsToClean
        let chosenMode = mode
        Task {
            if let result = await store.clean(items, mode: chosenMode) { report = result }
        }
    }

    /// Keeps the "is open" state current while the sheet is shown (e.g. after the user quits the app).
    private func watchApp() async {
        guard let appURL = item.ownerAppURL else { return }
        while !Task.isCancelled {
            appOpen = !store.runningApps(at: appURL).isEmpty
            try? await Task.sleep(nanoseconds: 1_000_000_000)
        }
    }

    private func quitApp() async {
        guard let appURL = item.ownerAppURL else { return }
        quitting = true
        quitFailed = false
        for app in store.runningApps(at: appURL) { app.terminate() }
        for _ in 0..<20 {
            try? await Task.sleep(nanoseconds: 500_000_000)
            if store.runningApps(at: appURL).isEmpty {
                appOpen = false
                quitting = false
                return
            }
        }
        quitting = false
        quitFailed = true
    }
}

// MARK: - Pieces

struct ImpactRow: View {
    let area: ImpactArea

    private var tint: Color {
        switch area.level {
        case .warning: return .orange
        case .unaffected: return .green
        case .changes:
            if area.id.hasPrefix("content-"),
               let kind = ContentKind(rawValue: String(area.id.dropFirst("content-".count))) {
                return kind.color
            }
            return .blue
        }
    }

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: area.symbol)
                .foregroundStyle(tint)
                .frame(width: 22)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 8) {
                    Text(area.title).fontWeight(.semibold)
                    if let size = area.size {
                        Text(size.byteString)
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                    }
                }
                Text(area.detail)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

struct ContentBar: View {
    let parts: [ContentPart]
    let total: Int64

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("What's inside").font(.headline)
            GeometryReader { geo in
                HStack(spacing: 0) {
                    ForEach(parts) { part in
                        Rectangle()
                            .fill(part.kind.color.gradient)
                            .frame(width: geo.size.width * CGFloat(part.size) / CGFloat(max(total, 1)))
                    }
                }
            }
            .frame(height: 14)
            .clipShape(Capsule())
            HStack(spacing: 14) {
                ForEach(parts.prefix(5)) { part in
                    HStack(spacing: 5) {
                        Circle().fill(part.kind.color).frame(width: 8, height: 8)
                        Text("\(part.kind.shortTitle) \(part.size.byteString)").monospacedDigit()
                    }
                }
            }
            .font(.caption)
            .foregroundStyle(.secondary)
        }
        .cardStyle()
    }
}
