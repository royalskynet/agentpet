import XCTest
@testable import agentpet

/// Decoding contract between resource_guard.py's status.json and the HUD.
/// If the guard changes its schema, this fixture should fail before users notice.
final class ResourceStatusTests: XCTestCase {

    private let fixture = """
    {
      "schema_version": 1,
      "ts": 1764000000.0,
      "memory": {
        "tier": "RED", "raw_tier": "YELLOW", "free_pct": 43,
        "pressure_level": 1, "swap_used_gb": 14.49, "swap_free_gb": 1.51, "swap_total_gb": 16.0
      },
      "disk": {"free_gb": 13.5, "total_gb": 228.0, "tier": "YELLOW"},
      "plans": {
        "light": [
          {"id": "cache-cmd-uv", "kind": "cache-cmd", "cmdkey": "uv", "label": "uv cache", "size_mb": 3900, "detail": "rebuildable"},
          {"id": "cache-cmd-npm", "kind": "cache-cmd", "cmdkey": "npm", "label": "npm cache", "size_mb": null, "detail": "rebuildable"}
        ],
        "heavy": [],
        "extreme": [
          {"id": "app-Figma", "kind": "app", "label": "Figma（2 個程序）", "size_mb": 1457, "pids": [1, 2], "detail": "SIGTERM"}
        ]
      },
      "top": [{"mb": 1802, "name": "Google Chrome"}]
    }
    """

    func testDecodesGuardSnapshot() throws {
        let data = Data(fixture.utf8)
        let status = try JSONDecoder().decode(ResourceStatus.self, from: data)
        XCTAssertEqual(status.schemaVersion, 1)
        XCTAssertEqual(status.memory.tier, "RED")
        XCTAssertEqual(status.memory.freePct, 43)
        XCTAssertEqual(status.memory.swapFreeGb, 1.51, accuracy: 0.001)
        XCTAssertEqual(status.disk.freeGb, 13.5, accuracy: 0.001)
        XCTAssertEqual(status.disk.totalGb, 228, accuracy: 0.001)
        XCTAssertEqual(status.plans["light"]?.count, 2)
        XCTAssertEqual(status.plans["extreme"]?.first?.id, "app-Figma")
        XCTAssertEqual(status.top.first?.mb, 1802)
    }

    func testNullSizeMbDecodesAsNil() throws {
        let data = Data(fixture.utf8)
        let status = try JSONDecoder().decode(ResourceStatus.self, from: data)
        let npm = status.plans["light"]?.first { $0.id == "cache-cmd-npm" }
        XCTAssertNotNil(npm)
        XCTAssertNil(npm?.sizeMb)
        XCTAssertEqual(npm?.sizeText, "")
    }

    func testSizeTextFormatting() throws {
        let data = Data(fixture.utf8)
        let status = try JSONDecoder().decode(ResourceStatus.self, from: data)
        let uv = status.plans["light"]?.first { $0.id == "cache-cmd-uv" }
        XCTAssertEqual(uv?.sizeText, "3.8G")
        let app = status.plans["extreme"]?.first
        XCTAssertEqual(app?.sizeText, "1.4G")
    }
}
