import Foundation

/// Mirrors ~/.resource-guard/status.json written by resource_guard.py.
/// The guard owns all measurement, whitelist and execution logic; this app
/// only renders the snapshot and passes item ids back for `--apply`.
struct ResourceStatus: Codable {
    let schemaVersion: Int
    let ts: TimeInterval
    let memory: Memory
    let disk: Disk
    let plans: [String: [PlanItem]]
    let top: [TopProcess]

    struct Memory: Codable {
        let tier: String
        let rawTier: String
        let freePct: Double
        let pressureLevel: Int
        let swapUsedGb: Double
        let swapFreeGb: Double
        let swapTotalGb: Double

        enum CodingKeys: String, CodingKey {
            case tier
            case rawTier = "raw_tier"
            case freePct = "free_pct"
            case pressureLevel = "pressure_level"
            case swapUsedGb = "swap_used_gb"
            case swapFreeGb = "swap_free_gb"
            case swapTotalGb = "swap_total_gb"
        }
    }

    struct Disk: Codable {
        let freeGb: Double
        let totalGb: Double
        let tier: String

        enum CodingKeys: String, CodingKey {
            case freeGb = "free_gb"
            case totalGb = "total_gb"
            case tier
        }
    }

    struct TopProcess: Codable {
        let mb: Int
        let name: String
    }

    enum CodingKeys: String, CodingKey {
        case schemaVersion = "schema_version"
        case ts, memory, disk, plans, top
    }

    /// Tier word used for colours everywhere: GREEN / YELLOW / RED / FATAL.
    static func tierColorIsBad(_ tier: String) -> Bool { tier == "RED" || tier == "FATAL" }
}

/// One clearable item inside a cleanup plan tier. `sizeMb` is a Double because
/// the guard emits either null or an integer and we never want decoding of the
/// whole snapshot to fail over one odd value.
struct PlanItem: Codable, Identifiable {
    let id: String
    let kind: String
    let label: String
    let sizeMb: Double?
    let detail: String?

    enum CodingKeys: String, CodingKey {
        case id, kind, label, detail
        case sizeMb = "size_mb"
    }

    var sizeText: String {
        guard let mb = sizeMb else { return "" }
        if mb >= 1024 { return String(format: "%.1fG", mb / 1024) }
        return "\(Int(mb))M"
    }
}
