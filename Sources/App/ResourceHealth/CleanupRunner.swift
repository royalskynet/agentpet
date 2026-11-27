import Foundation

/// Executes `resource_guard.py --apply --ids ...` as a one-shot process.
/// The guard re-verifies whitelist and paths for every id, so this runner
/// never needs — and never gets — the ability to bypass it.
enum CleanupRunner {

    struct Result {
        let exitCode: Int32
        let output: String
    }

    enum RunnerError: Error, LocalizedError {
        case scriptMissing
        var errorDescription: String? {
            switch self {
            case .scriptMissing: return "resource_guard.py not found (expected ~/.resource-guard/resource_guard.py)"
            }
        }
    }

    private static var scriptPath: String {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent(".resource-guard/resource_guard.py").path
    }

    private static let pythonCandidates = [
        "/opt/homebrew/bin/python3.12",
        "/opt/homebrew/bin/python3",
        "/usr/bin/python3",
    ]

    /// Runs the apply pass off the main thread; ids are passed as one
    /// comma-joined argument exactly like the guard's own tests do.
    static func apply(ids: [String]) async throws -> Result {
        let script = scriptPath
        guard FileManager.default.fileExists(atPath: script) else { throw RunnerError.scriptMissing }
        guard let python = pythonCandidates.first(where: { FileManager.default.fileExists(atPath: $0) }) else {
            throw RunnerError.scriptMissing
        }
        return try await withCheckedThrowingContinuation { cont in
            DispatchQueue.global(qos: .userInitiated).async {
                let proc = Process()
                proc.executableURL = URL(fileURLWithPath: python)
                proc.arguments = [script, "--apply", "--ids", ids.joined(separator: ",")]
                let pipe = Pipe()
                proc.standardOutput = pipe
                proc.standardError = pipe
                do {
                    try proc.run()
                } catch {
                    cont.resume(throwing: error)
                    return
                }
                proc.waitUntilExit()
                let out = String(data: pipe.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
                cont.resume(returning: Result(exitCode: proc.terminationStatus, output: out))
            }
        }
    }
}
