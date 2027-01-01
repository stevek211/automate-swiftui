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

    /// Figma: the overdue ring. No palette token matches it.
    static let overdue = Color(hex: "AB322A")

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

    // Service Logbook: no palette token matches these, so they're fixed design colors.
    static let rotateText = Color(hex: "A96810")
    static let inspectionPanel = Color(hex: "F2F7F5")

    /// Action tags in the Log Service sheet (Figma "Log Service Modal").
    /// No palette token matches these, so they're fixed design colors.
    static let replaceTag = Color(hex: "FF6C64")
    static let inspectTag = Color(hex: "DFB200")
    /// Perform / rotate / clean / adjust tags: the brand teal, so "do it"
    /// items read differently from replacements and inspections.
    static var serviceTag: Color { Color.theme.brand }
}

/// The featured visit has its own artwork and colors. Keep the other logbook
/// rows and the alternate debug palettes on the shared theme.
enum VisitStyle {
    case standard, nextService

    private var usesCardColors: Bool { self == .nextService && Color.theme.name == Palette.current.name }

    var ink: Color { usesCardColors ? Color(hex: "202630") : ServicePlanPalette.textPrimary }
    var muted: Color { usesCardColors ? Color(hex: "626977") : ServicePlanPalette.textMuted }
    var accent: Color { usesCardColors ? Color(hex: "23776E") : ServicePlanPalette.teal }
    var divider: Color { usesCardColors ? Color(hex: "E5E4DE") : ServicePlanPalette.borderLight }
    var button: Color { usesCardColors ? Color(hex: "295450") : ServicePlanPalette.tealDeep }
}

// MARK: - Log Service Button

struct LogServiceButton: View {
    var style: VisitStyle = .standard
    var onTap: () -> Void = {}

    var body: some View {
        Button(action: onTap) {
            Text("Log this service")
                .font(.quicksand(.bold, size: 17))
                .tracking(style == .nextService ? 0.28 : 0)
                .foregroundStyle(.white)
                .padding(.bottom, style == .nextService ? 7 : 0)
                .frame(maxWidth: .infinity)
                .frame(minHeight: 50)
                .background {
                    RoundedRectangle(cornerRadius: 14, style: style == .nextService ? .circular : .continuous)
                        .fill(style.button)
                        .shadow(color: .black.opacity(style == .nextService ? 0.25 : 0), radius: 2, y: 1)
                }
        }
        .buttonStyle(.plain)
    }
}

// MARK: - What a visit includes

/// Everything in one visit (Figma: Service Logbook): the work to do, then the parts to look at,
/// tucked under "Multi-point inspection".
struct VisitItemList: View {
    let milestone: ServicePlanMilestone
    var style: VisitStyle = .standard
    @State private var isOpen = false

    private var work: [ServicePlanItem] { milestone.services + milestone.possibleServices }
    private var checks: [ServicePlanItem] { milestone.inspections + milestone.possibleInspections }
    private var showsChecks: Bool { isOpen }
    /// The same number as the summary above: a check only some cars need is listed with its condition but not counted.
    private var checkCount: String {
        let count = milestone.inspections.isEmpty ? checks.count : milestone.inspections.count
        return "\(count) check\(count == 1 ? "" : "s")"
    }

    var body: some View {
        VStack(alignment: style == .nextService ? .leading : .center, spacing: 0) {
            ForEach(work) { ServiceItemRow(item: $0, style: style) }

            if checks.count == 1, let check = checks.first {
                ServiceItemRow(item: check, style: style)
            } else if checks.count > 1 {
                if style == .nextService || !work.isEmpty {
                    Rectangle()
                        .fill(style.divider)
                        .frame(height: 1)
                        .padding(.top, 2)
                }
                inspectionToggle
                if showsChecks {
                    inspectionPanel
                        .padding(.bottom, style == .nextService ? 0 : 16)
                        .transition(.opacity)
                }
            }
        }
    }

    private var inspectionToggle: some View {
        Button {
            withAnimation(.easeInOut(duration: 0.2)) { isOpen = !showsChecks }
        } label: {
            HStack(spacing: 11) {
                Image("logbook-icon-checklist")
                    .frame(width: 22)
                    .accessibilityHidden(true)
                Text("Multi-point inspection")
                    .font(.quicksand(.bold, size: 16))
                    .foregroundStyle(style.ink)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 4)
                Text(checkCount)
                    .font(.quicksand(.semibold, size: 13))
                    .fixedSize()
                Image(showsChecks ? "logbook-icon-up" : "logbook-icon-down")
                    .padding(.leading, 4)
                    .padding(.trailing, style == .nextService ? 1 : 0)
                    .accessibilityHidden(true)
            }
            .foregroundStyle(style.accent)
            .frame(minHeight: style == .nextService ? 62 : 57)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityHint(showsChecks ? "Hides the list" : "Shows the list")
    }

    private var inspectionPanel: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(checks) { item in
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    Circle()
                        .fill(ServicePlanPalette.teal)
                        .frame(width: 5, height: 5)
                        .alignmentGuide(.firstTextBaseline) { $0[.bottom] + 2 }
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(item.name)
                            .font(.quicksand(.medium, size: 14))
                            .foregroundStyle(ServicePlanPalette.textPrimary)
                            .fixedSize(horizontal: false, vertical: true)
                        if let note = item.note { ServiceItemNote(text: note) }
                    }
                }
                .padding(.vertical, 5)
                .frame(minHeight: 29)
                .accessibilityElement(children: .combine)
            }
        }
        .padding(.leading, 15)
        .padding(.trailing, 12)
        .padding(.vertical, 4)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(ServicePlanPalette.inspectionPanel, in: RoundedRectangle(cornerRadius: 12))
    }
}

// MARK: - Action Label

/// Plain caps label ("REPLACE", "ADJUST"): colored text only, no chip background.
struct ActionLabel: View {
    let action: ServiceAction
    let style: VisitStyle

    var body: some View {
        Text(action.isInspection ? "INSPECT" : action.displayText)
            .font(.quicksand(.semibold, size: 12))
            .foregroundStyle(action == .rotate ? ServicePlanPalette.rotateText : style.accent)
    }
}

// MARK: - Service Item Row

struct ServiceItemRow: View {
    let item: ServicePlanItem
    let style: VisitStyle
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var showInterval = false

    /// A mileage dealers give has its range behind an ⓘ. Any other note is shown.
    private var interval: String? {
        item.note == OEMScheduleItemInput.unconfirmedMileageNote ? nil : item.typicalIntervalText
    }

    var body: some View {
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 5)) : AnyLayout(HStackLayout(spacing: 11))
        layout {
            if style == .nextService, let icon = ServiceItemIcon.nextServiceAsset(for: item) {
                Image(icon)
                    .frame(width: 22, height: 24, alignment: .leading)
                    .offset(y: -0.5)
                    .accessibilityHidden(true)
            } else {
                ServiceItemIconView(name: item.name, category: item.category, action: item.action)
            }

            VStack(alignment: .leading, spacing: 2) {
                if let interval {
                    Button { showInterval = true } label: {
                        HStack(spacing: 6) {
                            name
                            Image(icon: "info.circle")
                                .font(.system(size: 12))
                                .foregroundStyle(ServicePlanPalette.teal)
                                .accessibilityHidden(true)
                        }
                        .frame(minHeight: 35)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityHint(interval)
                    .popover(isPresented: $showInterval) {
                        Text(interval)
                            .font(.quicksand(.medium, size: 13))
                            .foregroundStyle(ServicePlanPalette.textPrimary)
                            .fixedSize()
                            .padding(.horizontal, 16)
                            .padding(.vertical, 12)
                            .presentationCompactAdaptation(.popover)
                            .presentationBackground(ServicePlanPalette.cardBg) // the default lets the card's text show through
                    }
                } else {
                    name
                    if let note = item.note { ServiceItemNote(text: note) }
                }
            }

            if !typeSize.isAccessibilitySize { Spacer(minLength: 4) }

            Group {
                if item.isConditional {
                    Text(item.conditionLabel)
                        .font(.quicksand(.semibold, size: 12))
                        .foregroundStyle(ServicePlanPalette.textMuted)
                } else {
                    ActionLabel(action: item.action, style: style)
                }
            }
            .fixedSize()
        }
        .padding(.vertical, typeSize.isAccessibilitySize || (interval == nil && item.note != nil) ? 6 : 0)
        .frame(minHeight: 35)
        .accessibilityElement(children: interval == nil ? .combine : .contain)
    }

    private var name: some View {
        Text(item.name)
            .font(.quicksand(.medium, size: 15))
            .foregroundStyle(style.ink)
            .multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true)
    }
}

/// A condition or tip from the manufacturer's guide, under the service it changes.
struct ServiceItemNote: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.quicksand(.medium, size: 12))
            .foregroundStyle(ServicePlanPalette.textMuted)
            .multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true)
    }
}

// MARK: - Item icon

/// Monochrome icon shown beside each service item. Uses a line-art asset
/// when one exists for the part, otherwise a generic wrench.
struct ServiceItemIconView: View {
    let name: String
    let category: String
    var action: ServiceAction? = nil

    var body: some View {
        Group {
            if let asset = ServiceItemIcon.logbookAsset(name: name, category: category, action: action) {
                Image(asset) // drawn at its own size
            } else if let asset = ServiceItemIcon.asset(name: name, category: category) {
                Image(asset)
                    .renderingMode(.template)
                    .resizable()
                    .scaledToFit()
                    .frame(width: 20, height: 20)
            } else {
                Image(icon: "wrench.adjustable")
                    .resizable()
                    .scaledToFit()
                    .frame(width: 17, height: 17)
            }
        }
        .foregroundStyle(ServicePlanPalette.textPrimary)
        .frame(width: 22, height: 24)
        .accessibilityHidden(true)
    }
}

// MARK: - Category → icon mapping

enum ServiceItemIcon {
    static func nextServiceAsset(for item: ServicePlanItem) -> String? {
        switch asset(name: item.name, category: item.category) {
        case "service-icon-oil": return "next-service-icon-oil"
        case "service-icon-spark-plug": return "next-service-icon-spark-plug"
        default: return nil
        }
    }

    /// The icons drawn for the Service Logbook. Other parts use `asset`.
    static func logbookAsset(name: String, category: String, action: ServiceAction?) -> String? {
        if name.lowercased().contains("park") && name.lowercased().contains("brake") { return "logbook-icon-parking" }
        if action == .rotate || name.lowercased().contains("rotation") { return "logbook-icon-rotate" }
        switch asset(name: name, category: category) {
        case "service-icon-oil": return "logbook-icon-oil"
        case "service-icon-filter": return "logbook-icon-cabin"
        default: return nil
        }
    }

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
    @State private var isExpanded = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button {
                withAnimation(.easeInOut(duration: 0.2)) { isExpanded.toggle() }
            } label: {
                HStack(spacing: 0) {
                    Text("\(milestone.mileage.formatted()) mi")
                        .font(.quicksand(.semibold, size: 18))
                        .foregroundStyle(ServicePlanPalette.textPrimary)
                    Spacer()
                    Image(isExpanded ? "logbook-icon-up" : "logbook-icon-down")
                        .foregroundStyle(ServicePlanPalette.teal)
                        .padding(.trailing, 6)
                }
                .frame(minHeight: 53)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("\(milestone.mileage.formatted()) miles, \(milestone.summary)")
            .accessibilityHint(isExpanded ? "Hides the list" : "Shows the list")

            if isExpanded {
                VisitItemList(milestone: milestone)
                    .padding(.bottom, 8)
                    .transition(.opacity.combined(with: .move(edge: .top)))
            }

            Rectangle()
                .fill(ServicePlanPalette.borderLight)
                .frame(height: 1)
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
    /// The guide's condition or follow-up work: "Only for: ...", "Fill as needed".
    var note: String? = nil

    var id: String { "\(name)|\(action.rawValue)|\(note ?? "")" }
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
                    if let note = service.note { ServiceItemNote(text: note) }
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

    private var actionLabel: String { (item.isConditional ? item.conditionLabel : item.action.displayText).lowercased() }

    private var actionColor: Color {
        item.action == .replace && !item.isConditional ? ServicePlanPalette.teal : ServicePlanPalette.textMuted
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

struct MileageHeader: View {
    let gauge: MileageGauge?
    let mileage: Int
    let timestamp: String
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ScaledMetric(relativeTo: .body) private var diameter: CGFloat = 120

    var body: some View {
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 20)) : AnyLayout(HStackLayout(spacing: 20))
        layout {
            if let gauge { ring(gauge) }
            VStack(alignment: .leading, spacing: 8) {
                Text("Current mileage").font(.quicksandScaled(.semibold, size: 18))
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Text(mileage.formatted()).font(.roboto(size: 24)).foregroundStyle(ServicePlanPalette.textPrimary)
                    Text("mi").font(.quicksandScaled(.medium, size: 13))
                    Image(icon: "pencil").font(.body).foregroundStyle(ServicePlanPalette.teal).accessibilityHidden(true)
                }
                .lineLimit(1).minimumScaleFactor(0.6)
                Text(timestamp).font(.quicksandScaled(.regular, size: 14))
                    .foregroundStyle(ServicePlanPalette.textSecondary)
            }
            .fixedSize(horizontal: false, vertical: true)
        }
        .foregroundStyle(ServicePlanPalette.textMuted)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 5)
        .padding(.vertical, 20)
        .overlay(alignment: .bottom) { Rectangle().fill(ServicePlanPalette.borderLight).frame(height: 1) }
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    private func ring(_ gauge: MileageGauge) -> some View {
        // Figma: Mileage & progress ring states. No palette token matches the amber.
        let amber = Color(hex: "C27A0B"), red = ServicePlanPalette.overdue
        let (title, subtitle, tint): (String, String, Color) = switch gauge.state {
        case .upcoming: (gauge.miles.formatted(), "mi remaining", ServicePlanPalette.teal)
        case .soon: (gauge.miles.formatted(), "mi remaining", amber)
        case .due: ("Service", "due now", amber)
        case .overdue: (gauge.miles.formatted(), "mi overdue", red)
        case .outdated: ("Update", "mileage", Color(hex: "BFC4C8"))
        }
        let titleColor = switch gauge.state {
        case .overdue: red
        case .outdated: Color(hex: "505968")
        default: ServicePlanPalette.textPrimary
        }
        let size = min(diameter, typeSize.isAccessibilitySize ? 230 : 135)
        return ZStack {
            Circle().stroke(ServicePlanPalette.borderLight, lineWidth: 9)
            Circle().trim(from: 0, to: gauge.state == .outdated ? 1 : gauge.fraction)
                .stroke(tint, style: StrokeStyle(lineWidth: 9, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .animation(reduceMotion ? nil : .easeInOut(duration: 0.4), value: gauge)
            VStack(spacing: 4) {
                Text(title).font(.quicksandScaled(.semibold, size: 22)).foregroundStyle(titleColor)
                Text(subtitle).font(.quicksandScaled(.regular, size: 13))
            }
            .lineLimit(1).minimumScaleFactor(0.45).frame(width: size * 0.82)
        }
        .frame(width: size, height: size)
    }
}
