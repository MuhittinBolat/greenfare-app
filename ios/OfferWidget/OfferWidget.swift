import ActivityKit
import SwiftUI
import WidgetKit

@main
struct OfferWidgets: WidgetBundle { var body: some Widget { OfferActivity() } }

private func tint(_ v: String) -> Color {
    switch v {
    case "good": return Color(red: 0.05, green: 0.62, blue: 0.36)
    case "fair": return Color(red: 0.76, green: 0.42, blue: 0)
    case "bad": return Color(red: 0.86, green: 0.21, blue: 0.27)
    case "unsure": return Color(red: 0.42, green: 0.35, blue: 0.88)
    case "stopped": return Color(red: 0.86, green: 0.21, blue: 0.27)
    default: return Color(red: 0.36, green: 0.42, blue: 0.5)
    }
}
private func symbol(_ v: String) -> String {
    switch v {
    case "good": return "checkmark.circle.fill"
    case "fair": return "minus.circle.fill"
    case "bad": return "xmark.circle.fill"
    case "unsure": return "questionmark.circle.fill"
    case "stopped": return "exclamationmark.triangle.fill"
    default: return "eye.circle.fill"
    }
}

/// Güncellenemeyen eski karar kilit ekranında kalıp yeni teklifin sanılmasın.
private func shown(_ c: ActivityViewContext<ShiftAttributes>) -> ShiftAttributes.ContentState {
    guard c.isStale else { return c.state }
    return .init(verdict: "idle", word: c.attributes.idle, values: [], reason: "", offers: c.state.offers, distance: c.state.distance)
}

struct OfferActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: ShiftAttributes.self) { c in
            HStack(spacing: 14) {
                Image(systemName: symbol(shown(c).verdict)).font(.system(size: 40)).foregroundStyle(tint(shown(c).verdict))
                VStack(alignment: .leading, spacing: 2) {
                    Text(shown(c).word).font(.title2.bold()).foregroundStyle(tint(shown(c).verdict))
                    if !shown(c).reason.isEmpty { Text(shown(c).reason).font(.subheadline).foregroundStyle(.secondary) }
                }
                Spacer()
                Values(state: shown(c))
            }
            .padding(16)
        } dynamicIsland: { c in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    Label(shown(c).word, systemImage: symbol(shown(c).verdict)).font(.title3.bold()).foregroundStyle(tint(shown(c).verdict))
                }
                DynamicIslandExpandedRegion(.trailing) { Text(shown(c).values.first ?? shown(c).distance).font(.title3.bold()) }
                DynamicIslandExpandedRegion(.bottom) {
                    HStack {
                        Text(shown(c).reason).foregroundStyle(.secondary)
                        Spacer()
                        Text(shown(c).values.dropFirst().joined(separator: "   "))
                    }.font(.subheadline)
                }
            } compactLeading: {
                Image(systemName: symbol(shown(c).verdict)).foregroundStyle(tint(shown(c).verdict))
            } compactTrailing: {
                Text(shown(c).values.first ?? "\(shown(c).offers)").font(.caption.bold()).foregroundStyle(tint(shown(c).verdict))
            } minimal: {
                Image(systemName: symbol(shown(c).verdict)).foregroundStyle(tint(shown(c).verdict))
            }
        }
    }
}

private struct Values: View {
    let state: ShiftAttributes.ContentState
    var body: some View {
        VStack(alignment: .trailing, spacing: 2) {
            if let first = state.values.first {
                Text(first).font(.title2.bold())
                Text(state.values.dropFirst().joined(separator: "  ")).font(.subheadline).foregroundStyle(.secondary)
            } else {
                Text(state.distance).font(.title3.bold())
            }
        }
    }
}
