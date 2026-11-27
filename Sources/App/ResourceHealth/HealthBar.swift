import SwiftUI

/// Quota-style bar in the spirit of LimitWindowsView: capsule track, zone
/// colour driven by the guard's tier word (not re-derived here). Used in the
/// stats HUD for memory and disk.
struct HealthBar: View {
    let label: String
    /// 0...1, how full the bar is (1 = critical).
    let fraction: Double
    let tier: String
    let trailing: String
    var compact = true

    private var color: Color {
        switch tier {
        case "FATAL", "RED": return .red
        case "YELLOW": return .orange
        default: return .green
        }
    }

    var body: some View {
        let small: Font = compact ? .system(size: 9) : .caption
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 5) {
                Circle().fill(color).frame(width: 5, height: 5)
                Text(verbatim: label).font(small).foregroundStyle(.secondary).lineLimit(1)
                Spacer(minLength: 4)
                Text(verbatim: trailing)
                    .font(compact ? .system(size: 10, weight: .semibold) : .caption.weight(.semibold))
                    .foregroundStyle(color)
                    .lineLimit(1)
                    .fixedSize()
            }
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.primary.opacity(0.1))
                    Capsule().fill(color).frame(width: max(2, geo.size.width * min(max(fraction, 0), 1)))
                }
            }
            .frame(height: compact ? 4 : 5)
        }
    }
}
