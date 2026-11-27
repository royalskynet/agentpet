import SwiftUI

/// The replacement for the token-burn / cost blocks in the stats HUD:
/// two quota-style health bars (memory + disk) plus the cleanup panels they
/// open. Everything displayed comes straight from the guard's status.json;
/// this view recomputes nothing.
struct ResourceHealthSection: View {
    @ObservedObject private var store = ResourceStatusStore.shared

    /// Cleanup tier keys as emitted by the guard's build_plans().
    private static let tierOrder = ["light", "heavy", "extreme"]
    private static let tierLabels: [String: String] = [
        "light": NSLocalizedString("輕度", comment: "cleanup tier"),
        "heavy": NSLocalizedString("重度", comment: "cleanup tier"),
        "extreme": NSLocalizedString("極端", comment: "cleanup tier"),
    ]

    /// Which small cleanup button is visible, and which cleanup panel is open.
    private enum CleanupMode {
        case memory
        case disk
    }

    @State private var selectedCleanup: CleanupMode?
    @State private var openCleanup: CleanupMode?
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
                if openCleanup != .memory && selectedCleanup == .memory {
                    cleanupButton(.memory, in: status)
                }
                if openCleanup == .memory {
                    memoryPanel(status)
                }
                diskBar(status)
                if openCleanup != .disk && selectedCleanup == .disk {
                    cleanupButton(.disk, in: status)
                }
                if openCleanup == .disk {
                    diskPanel(status)
                }
            } else {
                HStack(spacing: 5) {
                    Circle().fill(Color.gray).frame(width: 5, height: 5)
                    Text("resource-guard offline")
                        .font(.system(size: 9)).foregroundStyle(.white.opacity(0.45))
                }
            }
        }
    }

    // MARK: - Health bars (cleanup entry points)

    private func memoryBar(_ s: ResourceStatus) -> some View {
        let used = 1 - s.memory.freePct / 100
        let trailing = String(format: NSLocalizedString("%d%% free · swap 剩 %.1fG", comment: ""),
                              Int(s.memory.freePct.rounded()), s.memory.swapFreeGb)
        return Button {
            toggleCleanup(.memory)
        } label: {
            HealthBar(label: NSLocalizedString("記憶體", comment: "memory"), fraction: used,
                      tier: s.memory.tier, trailing: trailing)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(NSLocalizedString("點一下顯示記憶體清理按鈕。", comment: "memory cleanup entry tooltip"))
    }

    private func diskBar(_ s: ResourceStatus) -> some View {
        let used = s.disk.totalGb > 0 ? 1 - s.disk.freeGb / s.disk.totalGb : 0
        let trailing = String(format: NSLocalizedString("%.0fG 可用", comment: "disk free"), s.disk.freeGb)
        return Button {
            toggleCleanup(.disk)
        } label: {
            HealthBar(label: NSLocalizedString("磁碟", comment: "disk"), fraction: used,
                      tier: s.disk.tier, trailing: trailing)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(NSLocalizedString("點一下顯示磁碟清理按鈕。", comment: "disk cleanup entry tooltip"))
    }

    private func toggleCleanup(_ mode: CleanupMode) {
        withAnimation(.easeInOut(duration: 0.15)) {
            guard selectedCleanup != mode else {
                selectedCleanup = nil
                openCleanup = nil
                return
            }
            selectedCleanup = mode
            openCleanup = nil
        }
    }

    private func cleanupButton(_ mode: CleanupMode, in s: ResourceStatus) -> some View {
        HStack {
            Spacer()
            Button {
                withAnimation(.easeInOut(duration: 0.15)) {
                    openCleanup = mode
                    switch mode {
                    case .memory:
                        checked = []
                        resultNote = nil
                    case .disk:
                        selectTier(selectedTier, in: s)
                    }
                }
            } label: {
                Text(mode == .memory ? "清理記憶體⋯" : "清理磁碟⋯")
                    .font(.system(size: 10, weight: .medium))
            }
            .buttonStyle(.plain)
            .foregroundStyle(.white.opacity(0.6))
            .help(mode == .memory
                  ? NSLocalizedString("會列出可關閉的大型 App 與可重啟的背景服務；關閉 App 前未存內容可能遺失。", comment: "memory cleanup button tooltip")
                  : NSLocalizedString("顯示可清理的磁碟項目。", comment: "disk cleanup button tooltip"))
        }
    }

    // MARK: - Cleanup plan items

    /// Large apps and approved background services belong to memory cleanup.
    private func memoryItems(_ s: ResourceStatus) -> [PlanItem] {
        (s.plans["extreme"] ?? []).filter { $0.kind == "app" || $0.kind == "service-restart" }
    }

    /// Keep app and service actions out of disk cleanup.
    private func diskItems(_ s: ResourceStatus, tier: String) -> [PlanItem] {
        (s.plans[tier] ?? []).filter { ["cache-cmd", "cache-dir", "disk-major"].contains($0.kind) }
    }

    // MARK: - Cleanup panels

    @ViewBuilder
    private func memoryPanel(_ s: ResourceStatus) -> some View {
        let items = memoryItems(s)
        VStack(alignment: .leading, spacing: 5) {
            panelHeader("記憶體清理")

            Text("這裡是關閉大型 App 或重啟白名單背景服務來釋放記憶體，不是直接清空 RAM。")
                .font(.system(size: 9)).foregroundStyle(.white.opacity(0.45))

            if items.isEmpty {
                Text("目前沒有可關閉的大型 App 或可重啟的背景服務")
                    .font(.system(size: 9)).foregroundStyle(.white.opacity(0.45))
            } else {
                ForEach(items) { item in
                    itemRow(item)
                }
                runRow(items)
            }
            resultNoteView()
        }
    }

    @ViewBuilder
    private func diskPanel(_ s: ResourceStatus) -> some View {
        let items = diskItems(s, tier: selectedTier)
        VStack(alignment: .leading, spacing: 5) {
            panelHeader("磁碟清理")

            tierSelector(s)

            if items.isEmpty {
                Text("這一檔沒有可清項目")
                    .font(.system(size: 9)).foregroundStyle(.white.opacity(0.45))
            } else {
                ForEach(items) { item in
                    itemRow(item)
                }
                runRow(items)
            }
            resultNoteView()
        }
    }

    private func panelHeader(_ title: LocalizedStringKey) -> some View {
        HStack(spacing: 5) {
            Text(title)
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(.white.opacity(0.75))
            Spacer()
            Button {
                withAnimation(.easeInOut(duration: 0.15)) { openCleanup = nil }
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
    }

    private func runRow(_ items: [PlanItem]) -> some View {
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

    @ViewBuilder
    private func resultNoteView() -> some View {
        if let resultNote {
            Text(verbatim: resultNote)
                .font(.system(size: 9)).foregroundStyle(.white.opacity(0.55))
                .lineLimit(2)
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
        let items = diskItems(s, tier: key)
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
            intro = NSLocalizedString("極端：包含磁碟大項；關閉大型 App 請用記憶體清理。", comment: "extreme tier tooltip")
        default:
            intro = NSLocalizedString("主要清掉可重建的磁碟快取，不會直接清記憶體。", comment: "light/heavy tier tooltip")
        }

        let items = diskItems(s, tier: key)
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
        checked = Set(diskItems(s, tier: key).map(\.id))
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
