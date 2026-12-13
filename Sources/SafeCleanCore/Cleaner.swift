import Foundation

/// Removes items after `SafetyGuard` approves each of them.
/// System-owned items are removed together with administrator rights (one password prompt);
/// everything else is moved to the Trash or erased by SafeClean itself.
public struct Cleaner: Sendable {
    let privileged: PrivilegedRunner

    public init(privileged: PrivilegedRunner = AppleScriptAdminRunner()) {
        self.privileged = privileged
    }

    public func remove(_ items: [CleanupItem], definitions: [String: CategoryDefinition], mode: DeleteMode) -> [DeletionResult] {
        var results: [String: DeletionResult] = [:]
        var adminItems: [CleanupItem] = []

        for item in items {
            guard let definition = definitions[item.categoryID] else {
                results[item.id] = failure(item, permanent: false, "Unknown category; nothing was removed.")
                continue
            }
            guard definition.requiresAdmin else { continue }
            do {
                try SafetyGuard.check(item, in: definition)
                guard AdminCommand.isAcceptable(item.url.path) else {
                    throw SafetyError.protectedPath(item.url.tildePath)
                }
                adminItems.append(item)
            } catch {
                results[item.id] = failure(item, permanent: true, error.localizedDescription)
            }
        }

        // Ask for the password first, so the prompt appears right after the user confirms.
        for result in removeWithAdminRights(adminItems) { results[result.item.id] = result }

        for item in items where results[item.id] == nil {
            guard let definition = definitions[item.categoryID] else { continue }
            results[item.id] = removeOne(item, definition: definition, mode: mode)
        }
        return items.compactMap { results[$0.id] }
    }

    private func removeOne(_ item: CleanupItem, definition: CategoryDefinition, mode: DeleteMode) -> DeletionResult {
        let fm = FileManager.default
        let permanent = mode == .permanent || definition.erasesDirectly
        do {
            try SafetyGuard.check(item, in: definition)
            if permanent {
                try fm.removeItem(at: item.url)
                return DeletionResult(item: item, succeeded: true, wasPermanent: true, trashURL: nil, error: nil)
            }
            var trashed: NSURL?
            try fm.trashItem(at: item.url, resultingItemURL: &trashed)
            return DeletionResult(item: item, succeeded: true, wasPermanent: false, trashURL: trashed as URL?, error: nil)
        } catch {
            return failure(item, permanent: permanent, error.localizedDescription)
        }
    }

    private func removeWithAdminRights(_ items: [CleanupItem]) -> [DeletionResult] {
        guard !items.isEmpty else { return [] }
        let command = AdminCommand.removalCommand(for: items.map(\.url.path))
        let prompt = "SafeClean needs your administrator password to remove \(items.count) system item\(items.count == 1 ? "" : "s") you selected."

        switch privileged.run(shellCommand: command, prompt: prompt) {
        case .cancelled:
            return items.map { failure($0, permanent: true, "You cancelled the password prompt, so this was not removed.") }
        case .failed(let message):
            // Nothing should have run, but check the disk anyway.
            return items.map { item in
                Self.stillExists(item.url)
                    ? failure(item, permanent: true, "Couldn't get administrator rights: \(message)")
                    : DeletionResult(item: item, succeeded: true, wasPermanent: true, trashURL: nil, error: nil)
            }
        case .ok:
            return items.map { item in
                Self.stillExists(item.url)
                    ? failure(item, permanent: true, "macOS protects some or all of this item, so it couldn't be removed completely.")
                    : DeletionResult(item: item, succeeded: true, wasPermanent: true, trashURL: nil, error: nil)
            }
        }
    }

    /// Looks at the item itself (a link is not followed).
    static func stillExists(_ url: URL) -> Bool {
        var info = stat()
        return lstat(url.path, &info) == 0
    }

    private func failure(_ item: CleanupItem, permanent: Bool, _ message: String) -> DeletionResult {
        DeletionResult(item: item, succeeded: false, wasPermanent: permanent, trashURL: nil, error: message)
    }
}

/// Plain-text record of everything SafeClean removed, so there is always a trail.
public enum HistoryLog {
    public static var fileURL: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return base.appendingPathComponent("SafeClean", isDirectory: true)
            .appendingPathComponent("cleanup-history.txt")
    }

    public static func ensureExists() {
        let fm = FileManager.default
        let url = fileURL
        try? fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        if !fm.fileExists(atPath: url.path) {
            let header = "SafeClean cleanup history\nEvery item SafeClean removed is listed here.\n\n"
            fm.createFile(atPath: url.path, contents: Data(header.utf8))
        }
    }

    public static func record(_ results: [DeletionResult], categoryNames: [String: String], date: Date = Date()) {
        guard !results.isEmpty else { return }
        ensureExists()
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd HH:mm:ss"
        let stamp = formatter.string(from: date)

        var text = ""
        for r in results {
            let action = !r.succeeded ? "FAILED " : (r.wasPermanent ? "DELETED" : "TRASHED")
            let category = categoryNames[r.item.categoryID] ?? r.item.categoryID
            text += "\(stamp)  \(action)  \(r.item.size.byteString)  [\(category)]  \(r.item.url.path)"
            if let trashURL = r.trashURL { text += "  -> \(trashURL.path)" }
            if let error = r.error { text += "  (\(error))" }
            text += "\n"
        }

        if let handle = try? FileHandle(forWritingTo: fileURL) {
            defer { try? handle.close() }
            _ = try? handle.seekToEnd()
            try? handle.write(contentsOf: Data(text.utf8))
        }
    }
}
