import Foundation

/// Polls ~/.resource-guard/status.json every 10 seconds. The file is small and
/// written atomically by the guard, so a plain Data(contentsOf:) is enough; a
/// decode failure keeps the previous snapshot instead of blanking the UI.
@MainActor
final class ResourceStatusStore: ObservableObject {
    static let shared = ResourceStatusStore()

    @Published private(set) var status: ResourceStatus?

    private var timer: Timer?

    private static var url: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent(".resource-guard/status.json")
    }

    /// Snapshots older than this mean the guard daemon is not running.
    static let staleAfterSeconds: TimeInterval = 180

    func start() {
        guard timer == nil else { return }
        reload()
        timer = Timer.scheduledTimer(withTimeInterval: 10, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.reload() }
        }
    }

    func reload() {
        guard let data = try? Data(contentsOf: Self.url),
              let decoded = try? JSONDecoder().decode(ResourceStatus.self, from: data) else {
            return
        }
        let oldTier = status?.memory.tier
        status = decoded
        if decoded.memory.tier != oldTier {
            StatusBarController.shared.refreshHealthDot()
        }
    }

    var isStale: Bool {
        guard let status else { return true }
        return Date().timeIntervalSince1970 - status.ts > Self.staleAfterSeconds
    }

    /// nil = no usable data (guard offline); otherwise GREEN/YELLOW/RED/FATAL.
    var healthTier: String? {
        guard let status, !isStale else { return nil }
        return status.memory.tier
    }
}
