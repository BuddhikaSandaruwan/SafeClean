import SwiftUI
import SafeCleanCore

/// The last step: shows exactly what will be removed and what that means, before anything happens.
struct ReviewSheet: View {
    @Environment(CleanerStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var mode: DeleteMode = .moveToTrash
    @State private var acknowledged = false
    @State private var askPermanent = false

    var body: some View {
        Group {
            if let report = store.report {
                ReportView(report: report) {
                    store.report = nil
                    dismiss()
                }
            } else {
                reviewContent
            }
        }
        .frame(width: 800, height: 720)
        .interactiveDismissDisabled(store.isCleaning)
        .onDisappear { store.report = nil }
    }

    // MARK: Review

    private var groups: [ReviewGroup] { store.reviewGroups }
    private var itemCount: Int { groups.reduce(0) { $0 + $1.items.count } }
    private var totalSize: Int64 { groups.reduce(0) { $0 + $1.size } }
    private var permanentOnlyCount: Int {
        groups.filter { $0.definition.permanentOnly }.reduce(0) { $0 + $1.items.count }
    }
    private var adminCount: Int {
        groups.filter { $0.definition.requiresAdmin }.reduce(0) { $0 + $1.items.count }
    }
    /// Items that never go to the Trash (already in the Trash, or system-owned).
    private var directCount: Int {
        groups.filter { $0.definition.erasesDirectly }.reduce(0) { $0 + $1.items.count }
    }

    private var needsAcknowledgement: Bool {
        mode == .permanent || directCount > 0 || groups.contains { $0.definition.risk == .review }
    }

    private var actionTitle: String {
        let noun = "\(itemCount) Item\(itemCount == 1 ? "" : "s")"
        if mode == .permanent { return "Delete \(noun) Permanently" }
        if directCount == 0 { return "Move \(noun) to Trash" }
        if permanentOnlyCount == itemCount { return "Erase \(noun) from Trash" }
        return directCount == itemCount ? "Erase \(noun)" : "Clean \(noun)"
    }

    private var reviewContent: some View {
        VStack(spacing: 0) {
            HStack(alignment: .top, spacing: 14) {
                Image(systemName: "checklist")
                    .font(.system(size: 30))
                    .foregroundStyle(Color.accentColor)
                VStack(alignment: .leading, spacing: 4) {
                    Text("Review before cleaning").font(.title2.bold())
                    Text("Check what will be removed and what happens afterwards. Nothing has been changed yet.")
                        .foregroundStyle(.secondary)
                }
                Spacer()
            }
            .padding(20)

            Divider()

            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    totals
                    warnings
                    ForEach(groups) { group in
                        ReviewGroupView(group: group, mode: mode)
                    }
                }
                .padding(20)
            }

            Divider()
            footer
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
            Text("\(itemCount) items (\(totalSize.byteString)) will be erased without going to the Trash. This can't be undone.")
        }
    }

    private var totals: some View {
        HStack(spacing: 12) {
            StatTile(title: "Items", value: "\(itemCount)", symbol: "doc.on.doc")
            StatTile(title: "Space to free", value: totalSize.byteString, symbol: "externaldrive")
            if let disk = store.disk {
                StatTile(title: mode == .permanent ? "Free space after" : "Free after emptying Trash",
                         value: (disk.available + totalSize).byteString,
                         symbol: "arrow.up.right.circle")
            }
        }
    }

    @ViewBuilder
    private var warnings: some View {
        let runningOwners = Set(groups.flatMap(\.items).filter { $0.ownerStatus == .running && $0.noteIsWarning }.compactMap(\.ownerName))
        let runningRelated = Set(groups.flatMap(\.runningRelatedApps))
        let openApps = runningOwners.union(runningRelated).sorted()
        let reviewNames = groups.filter { $0.definition.risk == .review }.map(\.definition.name)
        let partial = groups.flatMap(\.items).filter(\.partiallyReadable).count

        if !openApps.isEmpty {
            Banner(symbol: "exclamationmark.triangle.fill",
                   text: "Quit these apps first: \(openApps.joined(separator: ", ")). Removing files an app is using can make it misbehave until it restarts.")
        }
        if !reviewNames.isEmpty {
            Banner(symbol: "eye.fill",
                   text: "You selected items marked \u{201C}Review carefully\u{201D} (\(reviewNames.joined(separator: ", "))). These may be things you can't get back. Check each one below.",
                   tint: .red)
        }
        if permanentOnlyCount > 0 {
            Banner(symbol: "trash.slash.fill",
                   text: "\(permanentOnlyCount) item\(permanentOnlyCount == 1 ? " is" : "s are") already in the Trash and will be erased permanently.",
                   tint: .red)
        }
        if adminCount > 0 {
            Banner(symbol: "lock.shield.fill",
                   text: "\(adminCount) system item\(adminCount == 1 ? " needs" : "s need") administrator rights. macOS will ask for your password in its own window (SafeClean never sees it). System items are erased directly, not moved to the Trash.",
                   tint: .purple)
        }
        if groups.contains(where: { $0.definition.recommendsRestart }) {
            Banner(symbol: "arrow.clockwise.circle.fill",
                   text: "You selected system caches. Restart your Mac after cleaning so everything starts with fresh caches.",
                   tint: .blue)
        }
        if partial > 0 {
            Banner(symbol: "lock.fill",
                   text: "\(partial) item\(partial == 1 ? " contains" : "s contain") files macOS protects. They may only be partly removed.",
                   tint: .blue)
        }
        if mode == .moveToTrash && directCount < itemCount {
            Banner(symbol: "info.circle.fill",
                   text: "Moving to the Trash doesn't free space yet. Empty the Trash afterwards to get the space back. Until then you can still use \u{201C}Put Back\u{201D}.",
                   tint: .blue)
        }
    }

    private var footer: some View {
        VStack(alignment: .leading, spacing: 12) {
            Picker("Remove by:", selection: $mode) {
                Text("Moving to Trash (recommended). You can put items back until you empty the Trash.")
                    .tag(DeleteMode.moveToTrash)
                Text("Deleting permanently. Frees space right away, but can't be undone.")
                    .tag(DeleteMode.permanent)
            }
            .pickerStyle(.radioGroup)

            if needsAcknowledgement {
                Toggle(isOn: $acknowledged) {
                    Text("I've checked the list above and understand what will be removed.")
                        .fontWeight(.medium)
                }
                .toggleStyle(.checkbox)
            }

            HStack {
                Button("Cancel") { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Spacer()
                Button(actionTitle, role: mode == .permanent ? .destructive : nil) {
                    if mode == .permanent { askPermanent = true } else { run() }
                }
                .buttonStyle(.borderedProminent)
                .tint(mode == .permanent ? .red : .accentColor)
                .controlSize(.large)
                .disabled(itemCount == 0 || store.isCleaning || (needsAcknowledgement && !acknowledged))
            }
        }
        .padding(20)
    }

    private func run() {
        Task { await store.clean(mode: mode) }
    }
}

struct StatTile: View {
    let title: String
    let value: String
    let symbol: String

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Label(title, systemImage: symbol)
                .font(.caption)
                .foregroundStyle(.secondary)
            Text(value)
                .font(.title2.weight(.semibold).monospacedDigit())
        }
        .cardStyle(padding: 12)
    }
}

struct ReviewGroupView: View {
    let group: ReviewGroup
    let mode: DeleteMode
    @State private var expanded: Bool

    init(group: ReviewGroup, mode: DeleteMode) {
        self.group = group
        self.mode = mode
        _expanded = State(initialValue: group.items.count <= 12 || group.definition.risk != .safe)
    }

    private var recoverText: String { recoverabilityText(for: group.definition, mode: mode) }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                Image(systemName: group.definition.symbol)
                    .font(.title3)
                    .foregroundStyle(group.definition.risk.color)
                    .frame(width: 26)
                VStack(alignment: .leading, spacing: 2) {
                    Text(group.definition.name).font(.headline)
                    Text("\(group.items.count) item\(group.items.count == 1 ? "" : "s") · \(group.size.byteString)")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }
                Spacer()
                RiskBadge(risk: group.definition.risk)
            }

            VStack(alignment: .leading, spacing: 8) {
                ImpactLine(symbol: "exclamationmark.bubble", title: "What happens", text: group.definition.impact)
                ImpactLine(symbol: "arrow.uturn.backward", title: "Can you get it back?", text: recoverText)
            }

            DisclosureGroup(isExpanded: $expanded) {
                VStack(spacing: 0) {
                    ForEach(group.items) { item in
                        ReviewItemRow(item: item, definition: group.definition)
                        if item.id != group.items.last?.id { Divider() }
                    }
                }
                .padding(.top, 4)
            } label: {
                Text(expanded ? "Items to remove" : "Show all \(group.items.count) items")
                    .font(.callout.weight(.medium))
            }
        }
        .cardStyle()
    }
}

struct ImpactLine: View {
    let symbol: String
    let title: String
    let text: String

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Image(systemName: symbol).foregroundStyle(.secondary).frame(width: 16)
            (Text(title.hasSuffix("?") ? title + " " : title + ": ").fontWeight(.semibold) + Text(text))
                .font(.callout)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

struct ReviewItemRow: View {
    let item: CleanupItem
    let definition: CategoryDefinition

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            ItemIcon(item: item).scaleEffect(0.8).frame(width: 24, height: 24)
            VStack(alignment: .leading, spacing: 2) {
                Text(item.name).fontWeight(.medium).lineLimit(1).truncationMode(.middle)
                if let note = item.note {
                    Text(note)
                        .font(.caption)
                        .foregroundStyle(item.noteIsWarning ? Color.orange : Color.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                let affects = ImpactAnalyzer.summary(for: item, in: definition)
                if !affects.isEmpty {
                    (Text("Affects: ").fontWeight(.semibold) + Text(affects))
                        .font(.caption)
                        .foregroundStyle(.blue)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Text(item.url.tildePath)
                    .font(.caption2.monospaced())
                    .foregroundStyle(.tertiary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .textSelection(.enabled)
            }
            Spacer(minLength: 10)
            Text(item.size.byteString)
                .monospacedDigit()
                .foregroundStyle(.secondary)
        }
        .padding(.vertical, 7)
    }
}

// MARK: - After cleaning

struct ReportView: View {
    @Environment(CleanerStore.self) private var store
    let report: CleanupReport
    let onDone: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(spacing: 14) {
                Image(systemName: report.failures.isEmpty ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                    .font(.system(size: 38))
                    .foregroundStyle(report.failures.isEmpty ? Color.green : Color.orange)
                VStack(alignment: .leading, spacing: 3) {
                    Text(report.failures.isEmpty ? "Cleanup finished" : "Cleanup finished, with some problems")
                        .font(.title2.bold())
                    Text("\(report.successes.count) item\(report.successes.count == 1 ? "" : "s") removed · \(report.removedSize.byteString)")
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }
            }

            if !report.trashed.isEmpty {
                Banner(symbol: "trash",
                       text: "\(report.trashed.count) item\(report.trashed.count == 1 ? " was" : "s were") moved to the Trash. The space (\(report.trashedSize.byteString)) is freed when you empty the Trash. Changed your mind? Open the Trash, right-click an item and choose Put Back.",
                       tint: .blue,
                       actionTitle: "Open Trash") { store.openTrash() }
            }
            if report.successes.contains(where: { store.definition($0.item.categoryID)?.recommendsRestart == true }) {
                Banner(symbol: "arrow.clockwise.circle.fill",
                       text: "System caches were removed. Restart your Mac when convenient, so macOS and your apps start with fresh caches.",
                       tint: .blue)
            }
            if !report.erased.isEmpty {
                Banner(symbol: "checkmark.circle",
                       text: "\(report.erased.count) item\(report.erased.count == 1 ? " was" : "s were") deleted permanently. That space is free now.",
                       tint: .green)
            }

            if !report.failures.isEmpty {
                Text("Couldn't remove \(report.failures.count) item\(report.failures.count == 1 ? "" : "s"):")
                    .font(.headline)
                ScrollView {
                    VStack(alignment: .leading, spacing: 10) {
                        ForEach(report.failures) { failure in
                            VStack(alignment: .leading, spacing: 2) {
                                Text(failure.item.name).fontWeight(.medium)
                                Text(failure.error ?? "Unknown error")
                                    .font(.caption)
                                    .foregroundStyle(.orange)
                                Text(failure.item.url.tildePath)
                                    .font(.caption2.monospaced())
                                    .foregroundStyle(.tertiary)
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(maxHeight: 260)
            }

            Text("Every removed item is recorded in the cleanup history, with its original location.")
                .font(.callout)
                .foregroundStyle(.secondary)

            Spacer(minLength: 0)

            HStack {
                Button("Open Cleanup History") { store.openHistory() }
                Spacer()
                Button("Done", action: onDone)
                    .keyboardShortcut(.defaultAction)
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
            }
        }
        .padding(28)
    }
}
