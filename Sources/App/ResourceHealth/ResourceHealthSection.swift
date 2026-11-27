import SwiftUI

/// The replacement for the token-burn / cost blocks in the stats HUD:
/// two quota-style health bars (memory + disk) plus the three-tier cleanup
/// plan picker. Everything displayed comes straight from the guard's
/// status.json; this view recomputes nothing.
struct ResourceHealthSection: View {
    @ObservedObject private var store = ResourceStatusStore.shared

    /// Cleanup tier keys as emitted by the guard's build_plans().
    private static let tierOrder = ["light", "heavy", "extreme"]
    private static let tierLabels: [String: String] = [
        "light": NSLocalizedString("輕度", comment: "cleanup tier"),
        "heavy": NSLocalizedString("重度", comment: "cleanup tier"),
        "extreme": NSLocalizedString("極端", comment: "cleanup tier"),
    ]

    @State private var cleanupExpanded = false
    @State private var selectedTier = "light"
    @State private var checked: Set<String> = []
    @State private var running = false
    @State private var resultNote: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("MAC HEALTH")
                .font(.system(size: 9, weight: .semibold)).tracking(0.8)
                .foregroundStyle(.white.opacity(0.35))

            if let status = store.status, !store.isStale {
                memoryBar(status)
                diskBar(status)
                cleanupControls(status)
            } else {
                HStack(spacing: 5) {
                    Circle().fill(Color.gray).frame(width: 5, height: 5)
                    Text("resource-guard offline")
                        .font(.system(size: 9)).foregroundStyle(.white.opacity(0.45))
                }
            }
        }
    }

    private func memoryBar(_ s: ResourceStatus) -> some View {
        let used = 1 - s.memory.freePct / 100
        let trailing = String(format: NSLocalizedString("%d%% free · swap 剩 %.1fG", comment: ""),
                              Int(s.memory.freePct.rounded()), s.memory.swapFreeGb)
        return HealthBar(label: NSLocalizedString("記憶體", comment: "memory"), fraction: used,
                         tier: s.memory.tier, trailing: trailing)
    }

    private func diskBar(_ s: ResourceStatus) -> some View {
        let used = s.disk.totalGb > 0 ? 1 - s.disk.freeGb / s.disk.totalGb : 0
        let trailing = String(format: NSLocalizedString("%.0fG 可用", comment: "disk free"), s.disk.freeGb)
        return HealthBar(label: NSLocalizedString("磁碟", comment: "disk"), fraction: used,
                         tier: s.disk.tier, trailing: trailing)
    }

    // MARK: - Cleanup plans

    @ViewBuilder
    private func cleanupControls(_ s: ResourceStatus) -> some View {
        if !cleanupExpanded {
            HStack {
                Spacer()
                Button {
                    withAnimation(.easeInOut(duration: 0.15)) { cleanupExpanded = true }
                    selectTier(selectedTier, in: s)
                } label: {
                    Text("清理磁碟⋯")
                        .font(.system(size: 10, weight: .medium))
                }
                .buttonStyle(.plain)
                .foregroundStyle(.white.opacity(0.6))
                .help(NSLocalizedString("清理主要是在釋放磁碟空間，不是直接清記憶體；極端方案可能包含關閉大型 App 來釋放記憶體。", comment: "cleanup entry tooltip"))
            }
        } else {
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 5) {
                    Text("磁碟清理")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.75))
                    Spacer()
                    Button {
                        withAnimation(.easeInOut(duration: 0.15)) { cleanupExpanded = false }
                    } label: {
                        Image(systemName: "chevron.up")
                            .font(.system(size: 9, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.55))
                            .frame(width: 16, height: 12)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help("收起清理")
                }

                tierSelector(s)

                let items = s.plans[selectedTier] ?? []
                if items.isEmpty {
                    Text("這一檔沒有可清項目")
                        .font(.system(size: 9)).foregroundStyle(.white.opacity(0.45))
                } else {
                    ForEach(items) { item in
                        itemRow(item)
                    }
                    HStack {
                        Text(verbatim: totalText(items))
                            .font(.system(size: 9)).foregroundStyle(.white.opacity(0.45))
                        Spacer()
                        if running {
                            ProgressView().controlSize(.small)
                        } else {
                            Button {
                                runCleanup(items)
                            } label: {
                                Text("執行清理")
                                    .font(.system(size: 10, weight: .semibold))
                            }
                            .buttonStyle(.plain)
                            .foregroundStyle(.orange)
                            .disabled(checked.isEmpty)
                        }
                    }
                }
                if let resultNote {
                    Text(verbatim: resultNote)
                        .font(.system(size: 9)).foregroundStyle(.white.opacity(0.55))
                        .lineLimit(2)
                }
            }
        }
    }

    private func itemRow(_ item: PlanItem) -> some View {
        HStack(spacing: 6) {
            Toggle(isOn: Binding(
                get: { checked.contains(item.id) },
                set: { on in
                    if on { checked.insert(item.id) } else { checked.remove(item.id) }
                }
            )) {
                VStack(alignment: .leading, spacing: 1) {
                    Text(verbatim: item.label)
                        .font(.system(size: 10)).foregroundStyle(.white.opacity(0.85))
                        .lineLimit(1).truncationMode(.tail)
                    if let detail = item.detail, !detail.isEmpty {
                        Text(verbatim: detail)
                            .font(.system(size: 8)).foregroundStyle(.white.opacity(0.4))
                            .lineLimit(1).truncationMode(.tail)
                    }
                }
            }
            .toggleStyle(.checkbox)
            Spacer(minLength: 2)
            Text(verbatim: item.sizeText)
                .font(.system(size: 9, weight: .semibold)).foregroundStyle(.white.opacity(0.55))
                .fixedSize()
        }
    }

    private func pickerLabel(_ key: String, in s: ResourceStatus) -> String {
        let items = s.plans[key] ?? []
        let total = items.reduce(0.0) { $0 + ($1.sizeMb ?? 0) }
        let base = Self.tierLabels[key] ?? key
        guard total > 0 else { return base }
        return total >= 1024 ? String(format: "%@ %.1fG", base, total / 1024)
                             : String(format: "%@ %dM", base, Int(total))
    }

    /// Segmented-control look built from plain buttons so each tier can carry
    /// its own hover tooltip (a SwiftUI Picker exposes only one).
    private func tierSelector(_ s: ResourceStatus) -> some View {
        HStack(spacing: 1) {
            ForEach(Self.tierOrder, id: \.self) { key in
                let selected = key == selectedTier
                Button {
                    selectTier(key, in: s)
                } label: {
                    Text(verbatim: pickerLabel(key, in: s))
                        .font(.system(size: 10, weight: selected ? .semibold : .regular))
                        .foregroundStyle(Color.white.opacity(selected ? 0.9 : 0.55))
                        .lineLimit(1)
                        .padding(.vertical, 3)
                        .frame(maxWidth: .infinity)
                        .background(
                            RoundedRectangle(cornerRadius: 4, style: .continuous)
                                .fill(Color.white.opacity(selected ? 0.16 : 0.05))
                        )
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(tierTooltip(key, in: s))
            }
        }
        .padding(1)
        .background(
            RoundedRectangle(cornerRadius: 5, style: .continuous)
                .fill(Color.white.opacity(0.06))
        )
    }

    private func tierTooltip(_ key: String, in s: ResourceStatus) -> String {
        let intro: String
        switch key {
        case "extreme":
            intro = NSLocalizedString("極端：包含磁碟大項；也可能包含關閉大型 App 來釋放記憶體。", comment: "extreme tier tooltip")
        default:
            intro = NSLocalizedString("主要清掉可重建的磁碟快取，不會直接清記憶體。", comment: "light/heavy tier tooltip")
        }

        let items = s.plans[key] ?? []
        guard !items.isEmpty else {
            return intro + "\n" + NSLocalizedString("目前沒有可清項目", comment: "empty tier tooltip")
        }

        var lines = [intro]
        for item in items.prefix(6) {
            let size = item.sizeText
            lines.append(size.isEmpty ? "・\(item.label)" : "・\(item.label) \(size)")
        }
        if items.count > 6 {
            lines.append(String(format: NSLocalizedString("…還有 %d 項", comment: "tier tooltip overflow"), items.count - 6))
        }
        return lines.joined(separator: "\n")
    }

    private func selectTier(_ key: String, in s: ResourceStatus) {
        selectedTier = key
        // Every item in the tier starts checked: the point of the batch design
        // is one confirmation for the whole plan, with opt-out per item.
        checked = Set((s.plans[key] ?? []).map(\.id))
        resultNote = nil
    }

    private func totalText(_ items: [PlanItem]) -> String {
        let total = items.filter { checked.contains($0.id) }.reduce(0.0) { $0 + ($1.sizeMb ?? 0) }
        if total >= 1024 { return String(format: NSLocalizedString("已選 %.1fG", comment: ""), total / 1024) }
        return String(format: NSLocalizedString("已選 %dM", comment: ""), Int(total))
    }

    private func runCleanup(_ items: [PlanItem]) {
        let ids = items.filter { checked.contains($0.id) }.map(\.id)
        guard !ids.isEmpty else { return }
        running = true
        resultNote = nil
        Task {
            do {
                let result = try await CleanupRunner.apply(ids: ids)
                await MainActor.run {
                    running = false
                    // The guard reports per-item failures in its JSON even when
                    // the process exits 0, so a plain exit-code check is not enough.
                    let itemFailures = result.output.contains("\"ok\": false")
                    resultNote = result.exitCode == 0 && !itemFailures
                        ? NSLocalizedString("完成，空間會在下輪更新", comment: "")
                        : String(format: NSLocalizedString("部分失敗（exit %d），詳見 guard log", comment: ""), result.exitCode)
                    store.reload()
                }
            } catch {
                await MainActor.run {
                    running = false
                    resultNote = String(format: NSLocalizedString("無法執行：%@", comment: ""), error.localizedDescription)
                }
            }
        }
    }
}
