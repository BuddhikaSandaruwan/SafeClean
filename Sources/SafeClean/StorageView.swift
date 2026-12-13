import SwiftUI
import AppKit
import SafeCleanCore

/// "What's Using Space": every part of the disk, biggest first, with a look inside any folder.
/// Read-only: nothing on these screens deletes anything.
struct StorageView: View {
    @Environment(CleanerStore.self) private var store

    var body: some View {
        Group {
            if let folder = store.storagePath.last {
                FolderBrowserView(url: folder).id(folder)
            } else {
                StorageOverviewView()
            }
        }
        .task {
            if store.storageMeasuredAt == nil && !store.isMeasuringStorage {
                await store.measureStorage()
            }
        }
    }
}

// MARK: - Overview

struct StorageOverviewView: View {
    @Environment(CleanerStore.self) private var store
    @State private var askPrivate = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                header

                if let disk = store.disk {
                    StorageBar(disk: disk).cardStyle()
                }

                if store.isMeasuringStorage {
                    HStack(spacing: 10) {
                        ProgressView().controlSize(.small)
                        Text("Measuring… \(store.storageDoneCount) of \(store.storageStates.count) parts done. Nothing is changed.")
                    }
                    .font(.title3)
                }

                if !store.privateFoldersRequested {
                    privateFoldersCard
                }

                ForEach(store.storageRows) { result in
                    StorageAreaCard(result: result)
                }

                if let rest = store.storageEverythingElse, !store.isMeasuringStorage {
                    everythingElseCard(rest)
                }

                Text("Sizes are the space files actually take on disk. Copies that share space (APFS clones) are counted in full, so a few numbers can be a little high.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(28)
            .frame(maxWidth: 1100, alignment: .leading)
        }
        .alert("Measure your private folders?", isPresented: $askPrivate) {
            Button("Continue") { Task { await store.measurePrivateFolders() } }
            Button("Open Full Disk Access Settings") { store.openFullDiskAccessSettings() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("macOS may ask whether SafeClean can access your Desktop, Documents and Downloads folders, iCloud Drive and other apps' data. Allow the ones you want measured. SafeClean only reads sizes.\n\nMail, Messages and the Trash can only be measured with Full Disk Access, which also stops these questions.")
        }
    }

    private var header: some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 4) {
                Text("What's Using Space")
                    .font(.largeTitle.bold())
                Text("Every part of your disk, biggest first. Click a folder to look inside. This page only measures; it never deletes anything.")
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 16)
            Button {
                Task { await store.measureStorage() }
            } label: {
                Label("Measure Again", systemImage: "arrow.clockwise")
            }
            .disabled(store.isMeasuringStorage)
        }
    }

    private var privateFoldersCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("Private folders aren't measured yet", systemImage: "lock.fill")
                .font(.headline)
            Text("\(ListFormatter.localizedString(byJoining: store.privateStorageAreas.map(\.name))). macOS asks you before an app may read these, so SafeClean only measures them when you ask. Until then, their space counts as \u{201C}Everything else\u{201D}.")
                .font(.callout)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 10) {
                Button("Measure Private Folders…") { askPrivate = true }
                    .buttonStyle(.borderedProminent)
                    .disabled(store.isMeasuringStorage)
                Button("Open Full Disk Access Settings") { store.openFullDiskAccessSettings() }
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.accentColor.opacity(0.08), in: RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Color.accentColor.opacity(0.25)))
    }

    private func everythingElseCard(_ size: Int64) -> some View {
        var text = "Used space that isn't in the parts above: system data such as Spotlight indexes, other user accounts, local Time Machine snapshots, and folders SafeClean couldn't read."
        if !store.privateFoldersRequested {
            text += " It also includes your private folders until you measure them."
        }
        text += " System Settings › General › Storage shows Apple's own breakdown."
        return HStack(alignment: .top, spacing: 12) {
            Image(systemName: "questionmark.folder")
                .font(.title3)
                .foregroundStyle(.white)
                .frame(width: 36, height: 36)
                .background(Color.gray.gradient, in: RoundedRectangle(cornerRadius: 9))
            VStack(alignment: .leading, spacing: 3) {
                Text("Everything else").font(.headline)
                Text(text)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 12)
            Text(size.byteString)
                .font(.title3.bold())
                .monospacedDigit()
        }
        .cardStyle()
    }
}

// MARK: - Disk bar

struct StorageBar: View {
    @Environment(CleanerStore.self) private var store
    let disk: DiskInfo

    var body: some View {
        let rows = store.storageRows.filter { $0.size > 0 }
        let rest = store.storageEverythingElse ?? 0
        let measured = rows.reduce(Int64(0)) { $0 + $1.size }
        let base = CGFloat(max(disk.total, measured + rest + disk.available, 1))

        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Label(disk.name, systemImage: "internaldrive.fill")
                    .font(.headline)
                Spacer()
                Text("\(disk.used.byteString) used · \(disk.available.byteString) free of \(disk.total.byteString)")
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }

            GeometryReader { geo in
                HStack(spacing: 0) {
                    ForEach(rows) { row in
                        segment(row.area.color, width: geo.size.width * CGFloat(row.size) / base)
                            .help("\(row.area.name): \(row.size.byteString)")
                    }
                    if rest > 0 {
                        segment(Color.gray.opacity(0.55), width: geo.size.width * CGFloat(rest) / base)
                            .help("Everything else: \(rest.byteString)")
                    }
                    Spacer(minLength: 0)
                }
                .frame(width: geo.size.width, alignment: .leading)
                .background(Color.primary.opacity(0.08))
                .clipShape(RoundedRectangle(cornerRadius: 6))
            }
            .frame(height: 22)

            LazyVGrid(columns: [GridItem(.adaptive(minimum: 220), spacing: 12, alignment: .leading)],
                      alignment: .leading, spacing: 6) {
                ForEach(rows.prefix(10)) { row in
                    legend(row.area.color, row.area.name, row.size)
                }
                if rest > 0 { legend(Color.gray.opacity(0.55), "Everything else", rest) }
                legend(Color.primary.opacity(0.12), "Free", disk.available)
            }
            .font(.caption)
        }
    }

    private func segment(_ color: Color, width: CGFloat) -> some View {
        Rectangle()
            .fill(color.gradient)
            .frame(width: max(width, 0))
            .overlay(alignment: .trailing) {
                Rectangle().fill(Color(nsColor: .windowBackgroundColor).opacity(0.7)).frame(width: width > 3 ? 1 : 0)
            }
    }

    private func legend(_ color: Color, _ name: String, _ size: Int64) -> some View {
        HStack(spacing: 6) {
            RoundedRectangle(cornerRadius: 2).fill(color).frame(width: 10, height: 10)
            Text(name).lineLimit(1)
            Text(size.byteString)
                .foregroundStyle(.secondary)
                .monospacedDigit()
        }
    }
}

// MARK: - One area

struct StorageAreaCard: View {
    @Environment(CleanerStore.self) private var store
    let result: StorageAreaResult
    @State private var showAll = false

    private static let collapsedCount = 5

    var body: some View {
        let area = result.area
        let entries = result.entries.filter { $0.size > 0 || $0.partial }
        let shown = showAll ? entries : Array(entries.prefix(Self.collapsedCount))

        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: area.symbol)
                    .font(.title3)
                    .foregroundStyle(.white)
                    .frame(width: 36, height: 36)
                    .background(area.color.gradient, in: RoundedRectangle(cornerRadius: 9))
                VStack(alignment: .leading, spacing: 3) {
                    Text(area.name).font(.headline)
                    Text(area.summary)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 12)
                VStack(alignment: .trailing, spacing: 2) {
                    Text(result.size.byteString)
                        .font(.title3.bold())
                        .monospacedDigit()
                    if let disk = store.disk, disk.used > 0, result.size > 0 {
                        Text("\(percent(result.size, of: disk.used)) of used space")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }

            if !result.denied.isEmpty {
                Banner(symbol: "lock.fill",
                       text: "macOS didn't let SafeClean read \(ListFormatter.localizedString(byJoining: result.denied.map(\.tildePath))). To include it, give SafeClean Full Disk Access, then measure again.",
                       actionTitle: "Open Settings") { store.openFullDiskAccessSettings() }
            }

            if !shown.isEmpty {
                VStack(spacing: 0) {
                    ForEach(shown) { entry in
                        StorageEntryRow(entry: entry, total: result.size)
                        if entry.id != shown.last?.id { Divider() }
                    }
                }
                .padding(.horizontal, 10)
                .background(Color.primary.opacity(0.03), in: RoundedRectangle(cornerRadius: 8))

                if entries.count > Self.collapsedCount {
                    Button(showAll ? "Show Fewer" : "Show All \(entries.count)") {
                        withAnimation(.easeInOut(duration: 0.2)) { showAll.toggle() }
                    }
                    .buttonStyle(.link)
                    .font(.callout)
                }
            }

            if result.partial {
                Text("Some folders inside couldn't be read, so the real size may be larger.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Label {
                Text(area.advice).fixedSize(horizontal: false, vertical: true)
            } icon: {
                Image(systemName: "lightbulb.fill").foregroundStyle(.yellow)
            }
            .font(.callout)

            let cleanups = area.cleanupCategoryIDs.compactMap { store.definition($0) }
            if !cleanups.isEmpty {
                HStack(spacing: 14) {
                    Text("Clean with SafeClean:").foregroundStyle(.secondary)
                    ForEach(cleanups) { definition in
                        Button(definition.name) { store.sidebarSelection = .category(definition.id) }
                            .buttonStyle(.link)
                    }
                }
                .font(.callout)
            }
        }
        .cardStyle()
    }
}

// MARK: - One file or folder

struct StorageEntryRow: View {
    @Environment(CleanerStore.self) private var store
    let entry: StorageEntry
    let total: Int64

    private var unknownSize: Bool { entry.partial && entry.size < 1_000_000 }

    var body: some View {
        HStack(spacing: 10) {
            Button {
                if entry.canOpen { store.openFolder(entry.url) }
            } label: {
                HStack(spacing: 10) {
                    FileIcon(url: entry.ownerAppURL ?? entry.url, size: 26)
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 6) {
                            Text(entry.name)
                                .fontWeight(.medium)
                                .lineLimit(1)
                                .truncationMode(.middle)
                            if let owner = entry.ownerName {
                                Text(owner)
                                    .font(.caption)
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 1)
                                    .background(Color.primary.opacity(0.08), in: Capsule())
                                    .foregroundStyle(.secondary)
                            }
                        }
                        if let detail {
                            Text(detail)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .lineLimit(2)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    Spacer(minLength: 8)
                    if !unknownSize {
                        ProportionBar(fraction: Double(entry.size) / Double(max(total, 1)))
                            .frame(width: 80, height: 5)
                    }
                    Text(unknownSize ? "Unknown" : entry.size.byteString)
                        .monospacedDigit()
                        .foregroundStyle(unknownSize ? .secondary : .primary)
                        .frame(minWidth: 72, alignment: .trailing)
                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.tertiary)
                        .opacity(entry.canOpen ? 1 : 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(entry.canOpen ? "Look inside \(entry.name)" : entry.url.tildePath)

            Button {
                store.reveal(entry.url)
            } label: {
                Image(systemName: "magnifyingglass")
            }
            .buttonStyle(.borderless)
            .help("Show in Finder")
        }
        .padding(.vertical, 7)
        .contextMenu {
            Button("Show in Finder") { store.reveal(entry.url) }
            Button("Copy Path") {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(entry.url.path, forType: .string)
            }
        }
    }

    private var detail: String? {
        var parts: [String] = []
        if let note = entry.note {
            parts.append(note)
        } else if let inside = entry.biggestInside, entry.biggestInsideSize > 0, entry.size >= 10_000_000 {
            parts.append("Biggest inside: \(inside), \(entry.biggestInsideSize.byteString)")
        }
        if let opened = entry.lastOpened {
            parts.append("Last opened \(opened.formatted(.relative(presentation: .named)))")
        }
        if unknownSize {
            parts.append("macOS only lets SafeClean read this with Full Disk Access")
        }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }
}

// MARK: - Looking inside a folder

struct FolderBrowserView: View {
    @Environment(CleanerStore.self) private var store
    let url: URL

    private static let maxRows = 300

    var body: some View {
        let contents = store.folderContents[url.path]
        VStack(spacing: 0) {
            breadcrumbs
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    HStack(alignment: .top, spacing: 14) {
                        FileIcon(url: url, size: 48)
                        VStack(alignment: .leading, spacing: 4) {
                            Text(url.lastPathComponent)
                                .font(.title.bold())
                                .lineLimit(2)
                            Text(url.tildePath)
                                .font(.callout.monospaced())
                                .foregroundStyle(.secondary)
                                .textSelection(.enabled)
                            if let note = StorageAnalyzer().note(for: url) {
                                Text(note)
                                    .font(.callout)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                        Spacer(minLength: 12)
                        VStack(alignment: .trailing, spacing: 8) {
                            Text(contents?.size.byteString ?? "…")
                                .font(.title2.bold())
                                .monospacedDigit()
                            Button("Show in Finder") { store.reveal(url) }
                        }
                    }

                    if let contents {
                        list(contents)
                    } else {
                        HStack(spacing: 10) {
                            ProgressView().controlSize(.small)
                            Text("Measuring…")
                        }
                        .font(.title3)
                    }

                    Label("SafeClean doesn't delete anything from this page. To remove something you're sure you don't need, use Show in Finder and move it to the Trash yourself.",
                          systemImage: "hand.raised")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(28)
                .frame(maxWidth: 1100, alignment: .leading)
            }
        }
        .task(id: url) { await store.loadFolder(url) }
    }

    @ViewBuilder
    private func list(_ contents: FolderContents) -> some View {
        let entries = contents.entries.filter { $0.size > 0 || $0.partial }
        if contents.denied {
            Banner(symbol: "lock.fill",
                   text: "macOS didn't let SafeClean read this folder. Give SafeClean Full Disk Access to look inside.",
                   actionTitle: "Open Settings") { store.openFullDiskAccessSettings() }
        } else if entries.isEmpty {
            Text("This folder is empty.")
                .foregroundStyle(.secondary)
        } else {
            VStack(spacing: 0) {
                ForEach(entries.prefix(Self.maxRows)) { entry in
                    StorageEntryRow(entry: entry, total: contents.size)
                    Divider()
                }
            }
            .padding(.horizontal, 12)
            .cardStyle(padding: 4)
            if entries.count > Self.maxRows {
                Text("… and \(entries.count - Self.maxRows) smaller items.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            if contents.partial {
                Text("Some folders inside couldn't be read, so the real size may be larger.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var breadcrumbs: some View {
        HStack(spacing: 6) {
            Button {
                store.storagePath.removeLast()
            } label: {
                Image(systemName: "chevron.left")
            }
            .keyboardShortcut("[", modifiers: .command)
            .help("Back")

            Button("What's Using Space") { store.storagePath = [] }
                .buttonStyle(.link)
            ForEach(Array(store.storagePath.enumerated()), id: \.offset) { index, folder in
                Image(systemName: "chevron.right")
                    .font(.caption)
                    .foregroundStyle(.tertiary)
                if index == store.storagePath.count - 1 {
                    Text(folder.lastPathComponent)
                        .fontWeight(.semibold)
                        .lineLimit(1)
                } else {
                    Button(folder.lastPathComponent) {
                        store.storagePath = Array(store.storagePath.prefix(index + 1))
                    }
                    .buttonStyle(.link)
                    .lineLimit(1)
                }
            }
            Spacer()
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 10)
    }
}

// MARK: - Small pieces

struct FileIcon: View {
    let url: URL
    var size: CGFloat = 28

    var body: some View {
        Image(nsImage: NSWorkspace.shared.icon(forFile: url.path))
            .resizable()
            .interpolation(.high)
            .frame(width: size, height: size)
    }
}

struct ProportionBar: View {
    let fraction: Double

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.primary.opacity(0.08))
                Capsule().fill(Color.accentColor.gradient)
                    .frame(width: geo.size.width * min(max(fraction, 0), 1))
            }
        }
    }
}

private func percent(_ part: Int64, of whole: Int64) -> String {
    let value = Double(part) / Double(max(whole, 1))
    return value < 0.01 ? "<1%" : value.formatted(.percent.precision(.fractionLength(0)))
}

extension StorageArea {
    var color: Color {
        switch id {
        case StorageAreaID.apps: return .blue
        case StorageAreaID.appData: return .purple
        case StorageAreaID.caches: return .teal
        case StorageAreaID.developer: return .orange
        case StorageAreaID.devTools: return .indigo
        case StorageAreaID.homebrew: return .brown
        case StorageAreaID.documents: return .cyan
        case StorageAreaID.desktop: return .mint
        case StorageAreaID.downloads: return .green
        case StorageAreaID.media: return .pink
        case StorageAreaID.otherHome: return .yellow
        case StorageAreaID.containers: return .red
        case StorageAreaID.cloud: return Color(red: 0.35, green: 0.6, blue: 1.0)
        case StorageAreaID.mail: return Color(red: 0.85, green: 0.45, blue: 0.35)
        case StorageAreaID.trash: return Color(white: 0.6)
        case StorageAreaID.sharedLibrary: return Color(red: 0.6, green: 0.5, blue: 0.4)
        case StorageAreaID.tempCaches: return Color(red: 0.45, green: 0.7, blue: 0.6)
        case StorageAreaID.swap: return Color(red: 0.95, green: 0.7, blue: 0.2)
        case StorageAreaID.macOS: return Color(white: 0.35)
        default: return .accentColor
        }
    }
}
