import SwiftUI

struct ServiceAlertListSheet: View {
    @Environment(AppState.self) private var appState
    @Environment(\.dismiss) private var dismiss
    /// The service the owner is telling us about.
    @State private var answering: MaintenanceItem?

    var vehicle: Vehicle? {
        appState.selectedVehicle
    }

    private var canTellWhatsDue: Bool {
        guard let id = appState.selectedVehicleId else { return false }
        return appState.canTellWhatsDue(for: id)
    }

    private var emptyMessage: String {
        if canTellWhatsDue { return "No maintenance alerts at this time." }
        if let id = appState.selectedVehicleId, appState.scheduleLookup(for: id)?.isWaiting == true {
            return "We're getting your service schedule. Alerts will show up here once it's ready."
        }
        return "There are no mileages to go by for this car. Your logbook has the details."
    }

    var body: some View {
        // Worked out once per redraw; the lists below are parts of it.
        let items = appState.selectedVehicleId.map(appState.maintenanceItems(for:)) ?? []
        let overdueItems = items.filter { $0.status == .overdue }
        let dueSoonItems = items.filter { $0.status == .dueSoon }
        let noRecordItems = items.filter { $0.status == .noRecord }
        let onTrackItems = items.filter { $0.status == .onTrack && $0.dueMileage != nil }
            .sorted { ($0.dueMileage ?? 0) < ($1.dueMileage ?? 0) }

        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    // Vehicle back-link
                    if vehicle != nil {
                        BackButton()
                    }

                    // ── Needs Attention (Overdue) ──────────────────
                    if !overdueItems.isEmpty {
                        Text("Needs Attention")
                            .font(.quicksandScaled(.bold, size: 24))
                            .foregroundStyle(Color.agForeground)

                        ForEach(overdueItems) { item in
                            MaintenanceAlertCard(item: item, style: .overdue, appState: appState) { answering = item }
                        }
                    }

                    // ── Coming Up Soon ──────────────────────────────
                    if !dueSoonItems.isEmpty {
                        Text("Coming Up Soon")
                            .font(.quicksandScaled(.bold, size: 24))
                            .foregroundStyle(Color.agForeground)
                            .padding(.top, overdueItems.isEmpty ? 0 : 8)

                        ForEach(dueSoonItems) { item in
                            MaintenanceAlertCard(item: item, style: .dueSoon, appState: appState) { answering = item }
                        }
                    }

                    // ── Empty State ─────────────────────────────────
                    if overdueItems.isEmpty && dueSoonItems.isEmpty && noRecordItems.isEmpty {
                        VStack(spacing: AGSpacing.md) {
                            Image(icon: canTellWhatsDue ? "checkmark.circle.fill" : "clock")
                                .font(.system(size: 48))
                                .foregroundStyle(canTellWhatsDue ? Color.agSuccess : Color.agMutedForeground)
                                .accessibilityHidden(true)
                            Text(canTellWhatsDue ? "All caught up!" : "Nothing to show yet")
                                .font(.quicksandScaled(.semibold, size: 18))
                            Text(emptyMessage)
                                .font(.quicksandScaled(.regular, size: 15))
                                .foregroundStyle(Color.agMutedForeground)
                                .multilineTextAlignment(.center)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, AGSpacing.xxxl)
                    }

                    // ── No Record ───────────────────────────────────
                    if !noRecordItems.isEmpty {
                        ServiceStatusList(
                            title: "Worth Checking",
                            detail: "We have no record of these. They may already be done. Tap one to tell us when, and we'll track it from there.",
                            items: noRecordItems
                        ) { answering = $0 }
                    }

                    // ── On Track ────────────────────────────────────
                    if !onTrackItems.isEmpty {
                        ServiceStatusList(title: "On Track", items: onTrackItems, canTap: { $0.isFromAnswer == true }) { answering = $0 }
                    }
                }
                .padding(AGSpacing.screenPadding)
            }
            .background(Color.agBackground)
            .tracksScreen("Service Alerts")
            .sheet(item: $answering) { item in
                if let vehicle { LastDoneSheet(item: item, vehicle: vehicle) }
            }
            .swipeBack(isEnabled: vehicle != nil) { dismiss() }
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }
}

// MARK: - Compact status list

/// One quiet card of services, for the ones that don't need an alert each.
private struct ServiceStatusList: View {
    let title: String
    var detail: String? = nil
    let items: [MaintenanceItem]
    /// Logged services are corrected in the logbook, so their rows can't be tapped here.
    var canTap: (MaintenanceItem) -> Bool = { _ in true }
    let onTap: (MaintenanceItem) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(.quicksandScaled(.bold, size: 18))
                .foregroundStyle(Color.agForeground)
                .accessibilityAddTraits(.isHeader)
            if let detail {
                Text(detail)
                    .font(.quicksandScaled(.regular, size: 13))
                    .foregroundStyle(Color.agMutedForeground)
                    .fixedSize(horizontal: false, vertical: true)
            }
            VStack(spacing: 0) {
                ForEach(items) { item in
                    if canTap(item) {
                        Button { onTap(item) } label: { row(item) }
                            .buttonStyle(.plain)
                            .accessibilityHint("Tell us when this was last done")
                    } else {
                        row(item)
                    }
                    if item.id != items.last?.id {
                        Rectangle().fill(Color.agBorder).frame(height: 1)
                    }
                }
            }
            .padding(.horizontal, 16)
            .background(Color.agCard)
            .clipShape(RoundedRectangle(cornerRadius: 16))
            .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(Color.agBorder, lineWidth: 1))
        }
        .padding(.top, 8)
    }

    private func row(_ item: MaintenanceItem) -> some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(item.name)
                    .font(.quicksandScaled(.semibold, size: 15))
                    .foregroundStyle(Color.agForeground)
                Text(item.dueMileage.map { "Next due at \(item.isEstimate == true ? "around " : "")\($0.formatted()) mi" } ?? "No record")
                    .font(.quicksandScaled(.regular, size: 13))
                    .foregroundStyle(Color.agMutedForeground)
            }
            .multilineTextAlignment(.leading)
            Spacer(minLength: 0)
            if canTap(item) {
                Image(icon: "chevron.right")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Color.agMutedForeground)
                    .accessibilityHidden(true)
            }
        }
        .padding(.vertical, 12)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Maintenance Alert Card

struct MaintenanceAlertCard: View {
    let item: MaintenanceItem
    let style: CardStyle
    let appState: AppState
    /// Opens "when was this last done?", offered when we're going by the owner's answer.
    var onCorrect: () -> Void = {}

    /// Logged services are corrected in the logbook instead.
    private var canAnswer: Bool { item.isFromAnswer == true || item.isMissed == true }

    enum CardStyle {
        case overdue, dueSoon

        var dotColor: Color {
            switch self {
            case .overdue: Color.agDestructive
            case .dueSoon: Color.agWarning
            }
        }

        var borderColor: Color {
            switch self {
            case .overdue: Color.agDestructive.opacity(0.25)
            case .dueSoon: Color.agWarning.opacity(0.25)
            }
        }

        var whyItMattersColor: Color {
            switch self {
            case .overdue: Color.agDestructive
            case .dueSoon: Color.agWarning
            }
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            // Status dot + title
            HStack(spacing: 8) {
                Circle()
                    .fill(style.dotColor)
                    .frame(width: 10, height: 10)
                Text(item.name)
                    .font(.quicksandScaled(.bold, size: 16))
                    .foregroundStyle(Color.agForeground)
            }

            // Due mileage subtitle
            if let dueMileage = item.dueMileage {
                let remaining = dueMileage - (appState.selectedVehicle?.mileage ?? 0)
                if remaining > 0 {
                    Text("Due in about \(remaining.formatted()) miles")
                        .font(.quicksandScaled(.regular, size: 13))
                        .foregroundStyle(Color.agMutedForeground)
                } else if remaining == 0 {
                    Text("Due now")
                        .font(.quicksandScaled(.regular, size: 13))
                        .foregroundStyle(Color.agMutedForeground)
                } else {
                    Text("Overdue by \(item.isEstimate == true ? "about " : "")\(abs(remaining).formatted()) miles")
                        .font(.quicksandScaled(.regular, size: 13))
                        .foregroundStyle(Color.agDestructive)
                }
            }

            // "WHY IT MATTERS" box
            VStack(alignment: .leading, spacing: 6) {
                Text("WHY IT MATTERS")
                    .font(.quicksandScaled(.bold, size: 11))
                    .foregroundStyle(style.whyItMattersColor)

                Text(item.description)
                    .font(.quicksandScaled(.regular, size: 13))
                    .foregroundStyle(Color.agMutedForeground)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(style.dotColor.opacity(0.05))
            .clipShape(RoundedRectangle(cornerRadius: 10))
            .overlay(
                RoundedRectangle(cornerRadius: 10)
                    .strokeBorder(style.dotColor.opacity(0.12), lineWidth: 1)
            )

            // Cost estimate
            if item.estimatedCostLow > 0 || item.estimatedCostHigh > 0 {
                HStack(spacing: 4) {
                    Text("Typical cost:")
                        .font(.quicksandScaled(.regular, size: 12))
                        .foregroundStyle(Color.agMutedForeground)
                    Text("$\(Int(item.estimatedCostLow))–\(Int(item.estimatedCostHigh)) at a shop")
                        .font(.quicksandScaled(.medium, size: 12))
                        .foregroundStyle(Color.agForeground)
                    if item.diyDifficulty <= 2 {
                        Text("· $\(Int(item.estimatedCostLow / 2))–\(Int(item.estimatedCostHigh / 2)) DIY")
                            .font(.quicksandScaled(.regular, size: 12))
                            .foregroundStyle(Color.agMutedForeground)
                    }
                }
            }

            // Action buttons
            HStack(spacing: 10) {
                Button {
                    appState.selectedTab = .learn
                } label: {
                    HStack(spacing: 6) {
                        Image(icon: "text.bubble.fill")
                            .font(.system(size: 12))
                        Text("Learn more")
                            .font(.quicksandScaled(.medium, size: 13))
                    }
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
                    .background(Color.agPrimary)
                    .clipShape(RoundedRectangle(cornerRadius: 10))
                }
                .buttonStyle(ScaleButtonStyle())

                Button {
                    // Set reminder isn't built yet.
                    if canAnswer { onCorrect() } else { AnalyticsService.shared.track(.unfinishedFeatureTapped("Set reminder")) }
                } label: {
                    HStack(spacing: 6) {
                        Image(icon: canAnswer ? "pencil" : "clock.fill")
                            .font(.system(size: 12))
                        Text(item.isMissed == true ? "Already done?" : canAnswer ? "Fix last done" : "Set reminder")
                            .font(.quicksandScaled(.medium, size: 13))
                    }
                    .foregroundStyle(Color.agForeground)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
                    .background(Color.agMuted)
                    .clipShape(RoundedRectangle(cornerRadius: 10))
                    .overlay(
                        RoundedRectangle(cornerRadius: 10)
                            .strokeBorder(Color.agBorder, lineWidth: 1)
                    )
                }
                .buttonStyle(ScaleButtonStyle())
            }
        }
        .padding(16)
        .background(Color.agCard)
        .clipShape(RoundedRectangle(cornerRadius: 16))
        .overlay(
            RoundedRectangle(cornerRadius: 16)
                .strokeBorder(style.borderColor, lineWidth: 1)
        )
    }
}

#Preview {
    ServiceAlertListSheet()
        .environment(AppState())
}
