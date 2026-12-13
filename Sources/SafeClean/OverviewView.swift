import SwiftUI
import SafeCleanCore

struct OverviewView: View {
    @Environment(CleanerStore.self) private var store

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Storage Overview")
                        .font(.largeTitle.bold())
                    Text("See what is using space, what each item is, and what happens if you remove it.")
                        .foregroundStyle(.secondary)
                }

                if let disk = store.disk {
                    VStack(alignment: .leading, spacing: 12) {
                        DiskUsageBar(disk: disk, selected: store.selectedSize)
                        Button {
                            store.sidebarSelection = .storage
                        } label: {
                            Label("See what's using your space, folder by folder", systemImage: "chart.bar.xaxis")
                        }
                        .buttonStyle(.link)
                    }
                    .cardStyle()
                }

                if !store.hasScanned && !store.isScanning {
                    WelcomeCard()
                } else {
                    scanSummary
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 250), spacing: 14)], spacing: 14) {
                        ForEach(store.definitionsForOverview) { definition in
                            CategoryCard(definition: definition)
                        }
                    }
                }

                RiskLegend()

                Text("Sizes are estimates. macOS may free a little less than shown (for example because of shared APFS copies or Time Machine local snapshots), and space only comes back after the Trash is emptied.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(28)
            .frame(maxWidth: 1100, alignment: .leading)
        }
    }

    private var scanSummary: some View {
        HStack(spacing: 10) {
            if store.isScanning {
                ProgressView().controlSize(.small)
                Text("Scanning… \(store.doneCount) of \(store.scanStates.count) categories checked. Nothing is changed while scanning.")
            } else {
                Image(systemName: "checkmark.seal.fill").foregroundStyle(.green)
                Text("Found **\(store.totalFound.byteString)** that could be cleaned. Nothing has been deleted.")
            }
        }
        .font(.title3)
    }
}

struct WelcomeCard: View {
    @Environment(CleanerStore.self) private var store

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Label("How SafeClean works", systemImage: "hand.raised.fill")
                .font(.title2.bold())
            StepRow(number: 1, title: "Scan",
                    text: "SafeClean only reads your disk to measure folders. Nothing is changed.")
            StepRow(number: 2, title: "Inspect",
                    text: "Every category and every item explains what it is and what happens if you remove it.")
            StepRow(number: 3, title: "Review & confirm",
                    text: "Before anything is removed you see the full list and its impact again. By default items go to the Trash, so you can put them back.")
            Button {
                Task { await store.scan() }
            } label: {
                Label("Start Scan", systemImage: "magnifyingglass")
                    .frame(minWidth: 160)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .keyboardShortcut(.defaultAction)
        }
        .cardStyle(padding: 22)
    }
}

struct StepRow: View {
    let number: Int
    let title: String
    let text: String

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Text("\(number)")
                .font(.headline)
                .frame(width: 28, height: 28)
                .background(Color.accentColor.opacity(0.15), in: Circle())
                .foregroundStyle(Color.accentColor)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.headline)
                Text(text).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

struct CategoryCard: View {
    @Environment(CleanerStore.self) private var store
    let definition: CategoryDefinition

    var body: some View {
        let selected = store.selectedSize(in: definition.id)
        let status = store.status(of: definition.id)
        Button {
            store.sidebarSelection = .category(definition.id)
        } label: {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Image(systemName: definition.symbol)
                        .font(.title2)
                        .foregroundStyle(definition.risk.color)
                        .frame(width: 30)
                    Text(definition.name).font(.headline)
                    Spacer()
                    if case .scanning = status { ProgressView().controlSize(.small) }
                }
                Text(headline(for: status))
                    .font(.title2.weight(.semibold).monospacedDigit())
                    .foregroundStyle(isMuted(status) ? .secondary : .primary)
                Text(definition.summary)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .lineLimit(2, reservesSpace: true)
                HStack {
                    RiskBadge(risk: definition.risk)
                    Spacer()
                    if selected > 0 {
                        Text("\(selected.byteString) selected")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(Color.accentColor)
                    }
                }
            }
            .cardStyle(padding: 14)
            .contentShape(RoundedRectangle(cornerRadius: 12))
        }
        .buttonStyle(.plain)
    }

    private func headline(for status: CategoryStatus) -> String {
        switch status {
        case .found(let size, _): return size.byteString
        case .scanning: return "Scanning…"
        case .needsPermission: return "Needs permission"
        case .notFound: return "Not on this Mac"
        case .empty: return "Nothing to clean"
        case .notScanned: return "—"
        }
    }

    private func isMuted(_ status: CategoryStatus) -> Bool {
        if case .found = status { return false }
        return true
    }
}

struct RiskLegend: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("What the labels mean").font(.headline)
            ForEach(RiskLevel.allCases, id: \.self) { risk in
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    RiskBadge(risk: risk).frame(width: 150, alignment: .leading)
                    Text(risk.explanation).foregroundStyle(.secondary)
                }
            }
        }
        .cardStyle()
    }
}
