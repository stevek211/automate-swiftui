import SwiftUI

// MARK: - Design Tokens

enum ServicePlanPalette {
    static var bg: Color { Color.theme.background }
    static var cardBg: Color { Color.theme.card }

    static var teal: Color { Color.theme.brand }
    static var tealDeep: Color { Color.theme.brandDeep }
    static var tealBright: Color { Color.theme.brand }
    static var tealTintChip: Color { Color.theme.brand.opacity(0.10) }
    static var tealTintBtn: Color { Color.theme.brand.opacity(0.11) }

    static var chipSage: Color { Color.theme.success.opacity(0.45) }

    static var greenTint: Color { Color.theme.success.opacity(0.15) }
    static var greenText: Color { Color.theme.success }
    static var replaceTint: Color { Color.theme.brand.opacity(0.18) }

    static var neutralChipBg: Color { Color.theme.surfaceAlt }
    static var neutralChipTxt: Color { Color.theme.mutedText }

    static var borderLight: Color { Color.theme.border }
    static var borderDefault: Color { Color.theme.border }
    static var borderSoft: Color { Color.theme.borderStrong }
    static var borderCheckbox: Color { Color.theme.borderStrong }
    static var dotColor: Color { Color.theme.faintText }

    static var textPrimary: Color { Color.theme.ink }
    static var textSecondary: Color { Color.theme.ink.opacity(0.85) }
    static var textMuted: Color { Color.theme.mutedText }
    static var textBody: Color { Color.theme.mutedText }
    static var textFaint: Color { Color.theme.faintText }
    static var textItem: Color { Color.theme.ink }
    static var actionNeutral: Color { Color.theme.mutedText }

    /// Action tags in the Log Service sheet (Figma "Log Service Modal").
    /// No palette token matches these, so they're fixed design colors.
    static let replaceTag = Color(hex: "FF6C64")
    static let inspectTag = Color(hex: "DFB200")
    /// Perform / rotate / clean / adjust tags: the brand teal, so "do it"
    /// items read differently from replacements and inspections.
    static var serviceTag: Color { Color.theme.brand }
}

// MARK: - Circular Miles Gauge

struct MilesGauge: View {
    let milesUntilNext: Int
    /// 0–1, how far we are through the current interval.
    let progress: Double

    var body: some View {
        ZStack {
            // Track
            Circle()
                .stroke(ServicePlanPalette.borderLight, lineWidth: 9)

            // Progress arc
            Circle()
                .trim(from: 0, to: max(0, min(1, progress)))
                .stroke(
                    ServicePlanPalette.teal,
                    style: StrokeStyle(lineWidth: 9, lineCap: .round)
                )
                .rotationEffect(.degrees(-90))

            // Center content
            VStack(spacing: 4) {
                Text(milesUntilNext.formatted())
                    .font(.quicksand(.semibold, size: 22))
                    .foregroundStyle(ServicePlanPalette.textPrimary)
                    .monospacedDigit()
                Text("mi to next")
                    .font(.quicksand(.regular, size: 14))
                    .foregroundStyle(ServicePlanPalette.textMuted)
            }
        }
        .frame(width: 120, height: 120)
    }
}

// MARK: - Log Service Button

struct LogServiceButton: View {
    var onTap: () -> Void = {}

    var body: some View {
        Button(action: onTap) {
            Text("Log this service")
                .font(.quicksand(.semibold, size: 13))
                .tracking(0.28)
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 10)
                .background(ServicePlanPalette.tealDeep, in: RoundedRectangle(cornerRadius: 14))
                .shadow(color: .black.opacity(0.25), radius: 2, y: 1)
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Action Label

/// Plain caps label ("REPLACE", "INSPECT"): colored text only, no chip background.
struct ActionLabel: View {
    let action: ServiceAction

    private var fg: Color {
        switch action {
        case .replace, .adjust, .clean: return ServicePlanPalette.teal
        case .rotate:               return Color.theme.accent
        case .perform:              return ServicePlanPalette.greenText
        case .inspect, .check:      return ServicePlanPalette.actionNeutral
        }
    }

    var body: some View {
        Text(action.displayText)
            .font(.quicksand(.medium, size: 14))
            .kerning(0.4)
            .foregroundStyle(fg)
    }
}

// MARK: - Service Item Row

struct ServiceItemRow: View {
    let item: ServicePlanItem

    var body: some View {
        HStack(spacing: 10) {
            ServiceItemIconView(name: item.name, category: item.category)

            VStack(alignment: .leading, spacing: 2) {
                Text(item.name)
                    .font(.quicksand(.regular, size: 15))
                    .foregroundStyle(ServicePlanPalette.textItem)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
                if let note = item.note { ServiceItemNote(text: note) }
            }

            Spacer(minLength: 4)

            // Labels share a left edge, so "ROTATE" lines up under "REPLACE".
            Group {
                if item.isConditional {
                    IfNeededLabel()
                } else {
                    ActionLabel(action: item.action)
                }
            }
            .fixedSize()
            .frame(minWidth: 64, alignment: .leading)
        }
        .padding(.horizontal, 4)
        .padding(.vertical, 6)
        .frame(minHeight: 31)
        .accessibilityElement(children: .combine)
    }
}

/// A condition or tip from the manufacturer's guide, under the service it changes.
struct ServiceItemNote: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.quicksand(.regular, size: 11))
            .foregroundStyle(ServicePlanPalette.textSecondary)
            .multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true)
    }
}

/// Stands in for the action on services that are only needed if their note applies.
struct IfNeededLabel: View {
    var body: some View {
        Text("IF NEEDED")
            .font(.quicksand(.medium, size: 14))
            .kerning(0.4)
            .foregroundStyle(ServicePlanPalette.textMuted)
    }
}

// MARK: - Item icon

/// 18pt monochrome icon shown beside each service item. Uses a line-art asset
/// when one exists for the part, otherwise a generic wrench.
struct ServiceItemIconView: View {
    let name: String
    let category: String

    var body: some View {
        Group {
            if let asset = ServiceItemIcon.asset(name: name, category: category) {
                Image(asset)
                    .renderingMode(.template)
                    .resizable()
                    .scaledToFit()
            } else {
                Image(icon: "wrench.adjustable")
                    .resizable()
                    .scaledToFit()
                    .padding(1.5)
            }
        }
        .foregroundStyle(ServicePlanPalette.textPrimary)
        .frame(width: 18, height: 18)
        .accessibilityHidden(true)
    }
}

// MARK: - Category → icon mapping

enum ServiceItemIcon {
    /// Line-art asset for an item, matched on the item name first (categories
    /// from our schedules are broad — "fluids" covers brake fluid and diff fluid)
    /// then on category. Nil means no dedicated icon yet → generic fallback.
    static func asset(name: String, category: String) -> String? {
        let n = name.lowercased()
        let c = category.lowercased().replacingOccurrences(of: "ai-", with: "")
        if n.contains("oil") && !n.contains("differential") && !n.contains("transmission") {
            return "service-icon-oil"
        }
        if n.contains("tire") || n.contains("tyre") || c == "tires" { return "service-icon-tire" }
        if n.contains("transmission") || n.contains("differential") || n.contains("transfer case")
            || c == "transmission" {
            return "service-icon-transmission"
        }
        if n.contains("brake") || c == "brakes" { return "service-icon-brakes" }
        if n.contains("spark plug") { return "service-icon-spark-plug" }
        if n.contains("filter") || c == "filters" { return "service-icon-filter" }
        if c == "oil" { return "service-icon-oil" }
        return nil
    }

    static func customAsset(for category: String) -> String? {
        switch category.lowercased() {
        case "oil": return "service-icon-oil"
        default:    return nil
        }
    }

    static func sfSymbol(for category: String, action: ServiceAction) -> String {
        switch category.lowercased() {
        case "oil":          return "drop.fill"
        case "tires":        return "arrow.triangle.2.circlepath"
        case "brakes":       return "car.side"
        case "filters":      return "wind"
        case "battery":      return "bolt.fill"
        case "transmission": return "gearshape.2.fill"
        case "cooling":      return "thermometer"
        case "fluids":       return "drop"
        case "belts":        return "arrow.triangle.2.circlepath.circle"
        case "ignition":     return "bolt.circle.fill"
        case "suspension":   return "car.rear"
        case "engine":       return "engine.combustion.fill"
        case "exhaust":      return "smoke.fill"
        case "electrical":   return "bolt"
        default:
            switch action {
            case .inspect: return "magnifyingglass"
            case .replace: return "wrench.fill"
            case .rotate:  return "arrow.triangle.2.circlepath"
            default:       return "wrench.and.screwdriver"
            }
        }
    }
}

// MARK: - Compact Upcoming Row

struct CompactMilestoneRow: View {
    let milestone: ServicePlanMilestone
    /// The last row in the list has no line under it.
    var showsDivider: Bool = true
    @State private var isExpanded = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button {
                withAnimation(.easeInOut(duration: 0.2)) { isExpanded.toggle() }
            } label: {
                HStack(alignment: .center, spacing: 0) {
                    // Mileage
                    Text(milestone.mileage.formatted())
                        .font(.quicksand(.semibold, size: 18))
                        .foregroundStyle(ServicePlanPalette.textPrimary)

                    Spacer()

                    // Item summary + chevron
                    HStack(spacing: 12) {
                        Text("\(milestone.replaceCount) replace · \(milestone.dueItems.count) items")
                            .font(.quicksand(.regular, size: 14))
                            .foregroundStyle(ServicePlanPalette.textSecondary)
                        Image(icon: isExpanded ? "chevron.up" : "chevron.down")
                            .font(.system(size: 10, weight: .medium))
                            .foregroundStyle(ServicePlanPalette.dotColor)
                            .frame(width: 11, height: 11)
                    }
                }
                .frame(height: 47)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if isExpanded {
                VStack(spacing: 2) {
                    ForEach(milestone.itemsByAction) { item in
                        ServiceItemRow(item: item)
                    }
                }
                .padding(.bottom, 10)
                .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
        .overlay(alignment: .bottom) {
            if showsDivider {
                Rectangle()
                    .fill(Color.black.opacity(0.15))
                    .frame(height: 0.75)
            }
        }
    }
}

// MARK: - Time-Based Service Row

/// A service the guide schedules only by time ("Every 3 years").
struct TimeBasedService: Identifiable, Hashable {
    let name: String
    let action: ServiceAction
    let category: String
    let interval: String

    var id: String { "\(name)|\(action.rawValue)" }
}

/// Tapping the row logs the service.
struct TimeBasedServiceRow: View {
    let service: TimeBasedService
    let make: String
    var lastDone: Date?
    let onTap: () -> Void

    var body: some View {
        Button(action: onTap) {
            HStack(spacing: 10) {
                Image(icon: "calendar")
                    .font(.system(size: 14))
                    .foregroundStyle(ServicePlanPalette.textBody)
                    .frame(width: 16, height: 16)
                    .accessibilityHidden(true)

                VStack(alignment: .leading, spacing: 2) {
                    Text(service.name)
                        .font(.quicksand(.regular, size: 15))
                        .foregroundStyle(ServicePlanPalette.textPrimary)
                    ServiceItemNote(text: lastDone.map {
                        "Last done \($0.formatted(.dateTime.month(.wide).year()))"
                    } ?? "\(make) gives no mileage for this")
                }

                Spacer(minLength: 8)

                Text(service.interval)
                    .font(.quicksand(.semibold, size: 13))
                    .foregroundStyle(ServicePlanPalette.textPrimary)
                    .multilineTextAlignment(.trailing)
                    .fixedSize(horizontal: false, vertical: true)
                Image(icon: "chevron.right")
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(ServicePlanPalette.dotColor)
                    .frame(width: 11, height: 11)
                    .accessibilityHidden(true)
            }
            .padding(.vertical, 8)
            .frame(minHeight: 54)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityHint("Logs this service")
        .overlay(alignment: .bottom) {
            Rectangle()
                .fill(Color.black.opacity(0.15))
                .frame(height: 0.75)
        }
    }
}

// MARK: - Completed Milestone Row

struct CompletedMilestoneRow: View {
    let milestone: ServicePlanMilestone
    let doneItemIDs: Set<UUID>
    let requiredCount: Int
    /// False when nothing was logged for this visit. The row then says so and offers to log it.
    let hasRecord: Bool
    /// What the logged services cost in all.
    let cost: Double
    /// Usually one, but the services can have been done on different days or at different shops.
    let receipts: [ServiceReceipt]
    let onLog: () -> Void
    let onViewReceipt: (ServiceReceipt) -> Void
    @State private var isExpanded = false

    /// "Completed · $284.50", or "4 of 5 completed · $284.50" when some items weren't done.
    private var summary: String {
        guard hasRecord else { return "No record" }
        let done = doneItemIDs.count >= requiredCount ? "Completed" : "\(doneItemIDs.count) of \(requiredCount) completed"
        return cost > 0 ? "\(done) · $\(cost.formatted(.number.precision(.fractionLength(2))))" : done
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button {
                withAnimation(.easeInOut(duration: 0.2)) { isExpanded.toggle() }
            } label: {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(milestone.mileage.formatted())
                        .font(.quicksand(.semibold, size: 18))
                        .foregroundStyle(ServicePlanPalette.textPrimary)

                    Spacer(minLength: 8)

                    Text(summary)
                        .font(.quicksand(.medium, size: 13))
                        .foregroundStyle(hasRecord ? ServicePlanPalette.teal : ServicePlanPalette.textSecondary)

                    Image(icon: isExpanded ? "chevron.up" : "chevron.down")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(ServicePlanPalette.dotColor)
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 14)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if isExpanded {
                VStack(spacing: 0) {
                    ForEach(milestone.itemsByAction) { item in
                        CompletedServiceItemRow(item: item, isDone: doneItemIDs.contains(item.id))
                    }
                    if !hasRecord {
                        LogServiceButton(onTap: onLog)
                            .padding(.top, 10)
                            .padding(.bottom, 6)
                    }
                    ForEach(receipts) { receipt in
                        let day = receipt.date.formatted(.dateTime.month(.abbreviated).day().year())
                        Button { onViewReceipt(receipt) } label: {
                            Text(receipts.count == 1 ? "View receipt" : "View receipt · \(day)")
                                .font(.quicksand(.semibold, size: 13))
                                .foregroundStyle(.white)
                                .frame(maxWidth: .infinity)
                                .frame(height: 40)
                                .background(ServicePlanPalette.textPrimary, in: RoundedRectangle(cornerRadius: 14))
                        }
                        .buttonStyle(.plain)
                        .padding(.top, 10)
                    }
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 10)
                .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
    }
}

// MARK: - Read-only item row for completed milestones

struct CompletedServiceItemRow: View {
    let item: ServicePlanItem
    let isDone: Bool

    private var actionLabel: String { item.isConditional ? "if needed" : item.action.rawValue.lowercased() }

    private var actionColor: Color {
        item.action.group == .replacements && !item.isConditional ? ServicePlanPalette.teal : ServicePlanPalette.textMuted
    }

    var body: some View {
        HStack(spacing: 10) {
            Group {
                if isDone {
                    Image(icon: "checkmark")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(ServicePlanPalette.textMuted)
                        .accessibilityLabel("Done")
                } else {
                    Circle().stroke(ServicePlanPalette.borderLight, lineWidth: 1)
                }
            }
            .frame(width: 13, height: 13)

            VStack(alignment: .leading, spacing: 2) {
                Text(item.name)
                    .font(.quicksand(.medium, size: 13))
                    .foregroundStyle(ServicePlanPalette.textPrimary)
                    .lineLimit(1)
                if item.isConditional, let note = item.note { ServiceItemNote(text: note) }
            }

            Spacer(minLength: 4)

            Text(actionLabel)
                .font(Font.custom("Menlo", size: 12).weight(.regular))
                .tracking(0.40)
                .foregroundStyle(actionColor)
        }
        .padding(.horizontal, 4)
        .padding(.vertical, 6)
        .frame(minHeight: 27)
    }
}
