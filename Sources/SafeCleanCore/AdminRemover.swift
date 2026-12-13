import Foundation

public enum PrivilegedRunResult: Sendable, Equatable {
    case ok
    case cancelled
    case failed(String)
}

/// Runs a shell command with administrator rights.
public protocol PrivilegedRunner: Sendable {
    func run(shellCommand: String, prompt: String) -> PrivilegedRunResult
}

/// Uses macOS's own password dialog (AppleScript `do shell script … with administrator privileges`).
/// The password is typed into a system window; SafeClean never sees or stores it.
public struct AppleScriptAdminRunner: PrivilegedRunner {
    /// `false` runs the same script without admin rights (used by tests on temporary files).
    public let useAdministratorPrivileges: Bool

    public init(useAdministratorPrivileges: Bool = true) {
        self.useAdministratorPrivileges = useAdministratorPrivileges
    }

    public func run(shellCommand: String, prompt: String) -> PrivilegedRunResult {
        let script = AdminCommand.appleScript(shellCommand: shellCommand, prompt: prompt,
                                              admin: useAdministratorPrivileges)
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        process.arguments = ["-e", script]
        let errors = Pipe()
        process.standardError = errors
        process.standardOutput = FileHandle.nullDevice
        do {
            try process.run()
        } catch {
            return .failed(error.localizedDescription)
        }
        let errorData = errors.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        if process.terminationStatus == 0 { return .ok }

        let message = String(data: errorData, encoding: .utf8)?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? "Unknown error"
        if message.contains("-128") || message.localizedCaseInsensitiveContains("cancel") { return .cancelled }
        return .failed(message)
    }
}

/// Builds the removal command. Every path is single-quoted for the shell and then escaped again for
/// the AppleScript string, so names with spaces, quotes, `$`, backticks or backslashes stay plain text.
public enum AdminCommand {
    static func shellQuote(_ text: String) -> String {
        "'" + text.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }

    static func appleScriptLiteral(_ text: String) -> String {
        let escaped = text
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
        return "\"" + escaped + "\""
    }

    /// One `rm` per item, so one failure doesn't stop the rest. The result is checked per item
    /// afterwards by looking at the disk, so the command itself always ends successfully.
    static func removalCommand(for paths: [String]) -> String {
        (paths.map { "/bin/rm -rf -- \(shellQuote($0)) 2>/dev/null" } + ["exit 0"]).joined(separator: "; ")
    }

    static func appleScript(shellCommand: String, prompt: String, admin: Bool) -> String {
        var script = "do shell script \(appleScriptLiteral(shellCommand))"
        if admin {
            script += " with prompt \(appleScriptLiteral(prompt)) with administrator privileges"
        }
        return script
    }

    /// Paths with control characters (such as line breaks) are refused for admin removal.
    static func isAcceptable(_ path: String) -> Bool {
        path.hasPrefix("/") && !path.unicodeScalars.contains { CharacterSet.controlCharacters.contains($0) }
    }
}
