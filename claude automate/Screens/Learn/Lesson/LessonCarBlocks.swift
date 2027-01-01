import SwiftUI

// MARK: - Question card

/// A question that opens to show its answer.
struct LessonQuestionCard: View {
    let item: LessonQuestion
    @Environment(AppState.self) private var appState
    @State private var isOpen = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button {
                withAnimation(.snappy(duration: 0.25)) { isOpen.toggle() }
            } label: {
                HStack(spacing: AGSpacing.md) {
                    Text(item.question)
                        .font(.quicksandScaled(.medium, size: 15))
                        .foregroundStyle(Color.agForeground)
                        .multilineTextAlignment(.leading)
                    Spacer(minLength: 0)
                    Image(systemName: isOpen ? "minus" : "plus") // A matching pair; our icon set has no minus.
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(Color.agPrimary)
                }
                .padding(AGSpacing.cardPadding)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityElement(children: .ignore)
            .accessibilityAddTraits(.isButton)
            .accessibilityLabel(item.question)
            .accessibilityValue(isOpen ? "Expanded" : "Collapsed")

            if isOpen {
                VStack(alignment: .leading, spacing: AGSpacing.sm) {
                    Text(item.answer)
                        .font(.quicksandScaled(.regular, size: 14))
                        .foregroundStyle(Color.agMutedForeground)
                    if let lastDone {
                        Text(lastDone)
                            .font(.quicksandScaled(.semibold, size: 14))
                            .foregroundStyle(Color.agPrimary)
                    }
                }
                .lineSpacing(3)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, AGSpacing.cardPadding)
                .padding(.bottom, AGSpacing.cardPadding)
                .transition(.opacity)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.agCard)
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    private var lastDone: String? {
        guard let topic = item.lastDoneTopicId.flatMap({ LearnTopicCatalog.topic(id: $0) }),
              let vehicle = appState.learnVehicle,
              let log = appState.lastLog(of: topic, for: vehicle.id) else { return nil }
        let date = log.date.formatted(date: .abbreviated, time: .omitted)
        return "Your \(topic.title.lowercased()) was last logged \(date). Ask what’s changed since then."
    }
}

// MARK: - Car status

/// Where the selected car stands with one service, and when it was last logged.
struct LessonCarStatus: View {
    let topicId: String
    @Environment(AppState.self) private var appState

    var body: some View {
        if let vehicle = appState.learnVehicle,
           let topic = LearnTopicCatalog.topic(id: topicId),
           let item = appState.maintenanceItems(for: vehicle.id)
               .first(where: { topic.matches(name: $0.name, category: $0.category) }) {
            VStack(alignment: .leading, spacing: AGSpacing.sm) {
                HStack(alignment: .firstTextBaseline) {
                    Text("Your \(String(vehicle.year)) \(vehicle.model)")
                        .font(.quicksandScaled(.semibold, size: 16))
                        .foregroundStyle(Color.agForeground)
                    Spacer(minLength: AGSpacing.sm)
                    Text(item.status.rawValue)
                        .font(.quicksandScaled(.semibold, size: 14))
                        .foregroundStyle(statusColor(item.status))
                }
                Text(advice(item, service: topic.title.lowercased()))
                    .font(.quicksandScaled(.regular, size: 15))
                    .foregroundStyle(Color.agForeground)
                if let log = appState.lastLog(of: topic, for: vehicle.id) {
                    Text("Last logged \(log.date.formatted(date: .abbreviated, time: .omitted)) at \(LearnPersonalizer.shortMiles(log.mileage))")
                        .font(.quicksandScaled(.regular, size: 13))
                        .foregroundStyle(Color.agMutedForeground)
                }
            }
            .fixedSize(horizontal: false, vertical: true)
            .padding(AGSpacing.cardPadding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 17, style: .continuous).fill(Color.agPrimary10))
            .accessibilityElement(children: .combine)
        }
    }

    private func advice(_ item: MaintenanceItem, service: String) -> String {
        let miles = (item.dueMileage ?? item.nextScheduledMileage).map {
            (item.isEstimate == true ? "about " : "") + LearnPersonalizer.shortMiles($0)
        }
        switch item.status {
        case .overdue:
            return miles.map { "Your \(service) was due at \($0). Schedule one now." } ?? "Your \(service) is overdue. Schedule one now."
        case .dueSoon:
            return miles.map { "Your next \(service) is due at \($0). Schedule one soon." } ?? "Your next \(service) is due soon."
        case .noRecord:
            return "There’s no record of your last \(service). Log it to see when the next one is due."
        case .onTrack, .completed:
            return miles.map { "Your next \(service) is due at \($0)." } ?? "You’re up to date."
        }
    }

    private func statusColor(_ status: MaintenanceStatus) -> Color {
        switch status {
        case .overdue: .agDestructive
        case .dueSoon: .agWarning
        case .noRecord: .agMutedForeground
        case .onTrack, .completed: .agPrimary
        }
    }
}

private extension AppState {
    var learnVehicle: Vehicle? { selectedVehicle ?? vehicles.first }

    /// The latest real service logged for a topic, leaving out add-car estimates and
    /// inspections that were only marked as not checked.
    func lastLog(of topic: LearnTopic, for vehicleId: UUID) -> ServiceLog? {
        serviceLogs(for: vehicleId)
            .filter { log in
                !log.isBaselineEstimate && log.notes != ServiceLog.notCheckedNote
                    && topic.matches(name: log.planName, category: log.category.rawValue)
            }
            .max { $0.date < $1.date }
    }
}
