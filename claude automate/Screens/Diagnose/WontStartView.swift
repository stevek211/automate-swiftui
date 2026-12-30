import SwiftUI

/// "Won't Start" in Diagnose: pick what the car is doing, then see the likely cause.
struct WontStartView: View {
    @Environment(AppState.self) private var appState
    @State private var selected: WontStartSymptom?
    @State private var hasTrackedView = false

    var body: some View {
        if let guide = WontStartGuide.shared {
            ScrollView {
                VStack(alignment: .leading, spacing: AGSpacing.xl) {
                    if appState.selectedVehicle?.isElectricOrHybrid == true {
                        WontStartCallout(text: guide.electricOrHybridNote, icon: "bolt.car.fill", color: .agWarning)
                    }

                    Text(guide.intro)
                        .font(.quicksandScaled(.regular, size: 15))
                        .foregroundStyle(Color.agMutedForeground)
                        .lineSpacing(3)

                    VStack(spacing: AGSpacing.md) {
                        ForEach(guide.symptoms) { symptom in
                            Button {
                                AnalyticsService.shared.track(.wontStartSymptomSelected(symptomId: symptom.id))
                                selected = symptom
                            } label: {
                                WontStartRow(title: symptom.title, icon: symptom.iconName)
                            }
                            .buttonStyle(ScaleButtonStyle())
                        }
                    }
                }
                .padding(AGSpacing.screenPadding)
            }
            .appBackground()
            .navigationTitle("Won't Start")
            .navigationBarTitleDisplayMode(.inline)
            .standardBackButton()
            .navigationDestination(item: $selected) { WontStartResultView(guide: guide, symptom: $0) }
            .onAppear {
                // Coming back from a result isn't another view.
                guard !hasTrackedView else { return }
                hasTrackedView = true
                AnalyticsService.shared.track(.wontStartGuideViewed)
            }
        } else {
            ComingSoonView(title: "Won't Start")
        }
    }
}

private extension WontStartSymptom {
    var iconName: String {
        switch id {
        case "clicks": "key.fill"
        case "dead": "power"
        case "spins": "arrow.triangle.2.circlepath"
        case "battery_light": "minus.plus.batteryblock.fill"
        case "dim": "headlight.low.beam.fill"
        case "overnight": "moon.zzz.fill"
        case "crusty": "allergens.fill"
        default: "questionmark"
        }
    }
}

// MARK: - Result

/// What's likely wrong for one symptom, what to check and when to get help.
struct WontStartResultView: View {
    let guide: WontStartGuide
    let symptom: WontStartSymptom
    @Environment(AppState.self) private var appState
    @State private var showsReading = false

    private var isElectricOrHybrid: Bool { appState.selectedVehicle?.isElectricOrHybrid == true }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: AGSpacing.xl) {
                if isElectricOrHybrid {
                    WontStartCallout(text: guide.electricOrHybridNote, icon: "bolt.car.fill", color: .agWarning)
                }
                if symptom.urgent == true {
                    WontStartCallout(text: symptom.callForHelp, icon: "exclamationmark.triangle.fill", color: .agDestructive)
                }

                Text(symptom.title)
                    .font(.quicksandScaled(.bold, size: 24))
                    .foregroundStyle(Color.agForeground)
                    .accessibilityAddTraits(.isHeader)

                VStack(alignment: .leading, spacing: AGSpacing.xs) {
                    Text("Likely cause")
                        .font(.quicksandScaled(.semibold, size: 13))
                        .foregroundStyle(Color.agPrimary)
                        .accessibilityAddTraits(.isHeader)
                    Text(symptom.likely)
                        .font(.quicksandScaled(.semibold, size: 20))
                        .foregroundStyle(Color.agForeground)
                    Text(symptom.why)
                        .font(.quicksandScaled(.regular, size: 15))
                        .foregroundStyle(Color.agMutedForeground)
                        .lineSpacing(3)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .cardStyle()

                WontStartSection(title: "Check this") { WontStartList(items: symptom.check) }
                WontStartSection(title: "What to do") { WontStartList(items: symptom.next) }
                WontStartSection(title: "When to get help") { WontStartText(symptom.callForHelp) }

                if !isElectricOrHybrid {
                    let checks = guide.voltageChecks(for: symptom)
                    if !checks.isEmpty { reading(checks) }

                    if symptom.showJumpStart {
                        NavigationLink {
                            JumpStartView(guide: guide.jumpStart)
                        } label: {
                            WontStartRow(title: guide.jumpStart.title, icon: "bolt.fill")
                        }
                        .buttonStyle(ScaleButtonStyle())
                    }
                }

                if let lesson = DemoLessons.lesson(id: "battery-basics") {
                    NavigationLink(value: LearnRoute.lesson(lesson)) {
                        WontStartRow(title: "See how the battery works", icon: "book.fill")
                    }
                    .buttonStyle(ScaleButtonStyle())
                }

                Text(guide.disclaimer)
                    .font(.quicksandScaled(.regular, size: 13))
                    .foregroundStyle(Color.agMutedForeground)
            }
            .padding(AGSpacing.screenPadding)
        }
        .appBackground()
        .navigationTitle("Won't Start")
        .navigationBarTitleDisplayMode(.inline)
        .standardBackButton()
    }

    private func reading(_ checks: [VoltageCheck]) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Button {
                withAnimation(.snappy(duration: 0.25)) { showsReading.toggle() }
            } label: {
                WontStartRowContent(title: "Check my reading", icon: "gauge.with.needle.fill",
                                    chevron: "chevron.down", isTurned: showsReading)
            }
            .buttonStyle(.plain)
            .accessibilityValue(showsReading ? "Expanded" : "Collapsed")

            if showsReading {
                VStack(alignment: .leading, spacing: AGSpacing.xxl) {
                    ForEach(checks, id: \.title) { VoltageReader(check: $0) }
                }
                .padding([.horizontal, .bottom], AGSpacing.cardPadding)
                .transition(.opacity)
            }
        }
        .wontStartCard()
    }
}

// MARK: - Volts

private struct VoltageReader: View {
    let check: VoltageCheck
    @State private var volts: Double

    init(check: VoltageCheck) {
        self.check = check
        _volts = State(initialValue: check.start)
    }

    private var reading: String { VoltageCheck.rounded(volts).formatted(.number.precision(.fractionLength(1))) }

    var body: some View {
        let band = check.band(for: volts)
        VStack(alignment: .leading, spacing: AGSpacing.md) {
            Text(check.title)
                .font(.quicksandScaled(.semibold, size: 16))
                .foregroundStyle(Color.agForeground)
                .accessibilityAddTraits(.isHeader)
            WontStartText(check.how)

            HStack(spacing: AGSpacing.sm) {
                stepButton("minus", "Lower", by: -check.step)
                Text("\(reading) V")
                    .font(.quicksandScaled(.bold, size: 24))
                    .monospacedDigit()
                    .foregroundStyle(Color.agForeground)
                    .frame(maxWidth: .infinity)
                    .accessibilityHidden(true)
                stepButton("plus", "Raise", by: check.step)
            }

            Slider(value: $volts, in: check.min...check.max, step: check.step)
                .tint(Color.agPrimary)
                .accessibilityLabel(check.title)
                .accessibilityValue("\(reading) volts. \(band?.verdict ?? "")")

            if let band {
                WontStartCallout(text: band.verdict, icon: band.tone.iconName, color: band.tone.color)
            }
            if let note = check.note {
                Text(note)
                    .font(.quicksandScaled(.regular, size: 13))
                    .foregroundStyle(Color.agMutedForeground)
            }
        }
    }

    private func stepButton(_ symbol: String, _ label: String, by change: Double) -> some View {
        Button {
            volts = min(check.max, max(check.min, VoltageCheck.rounded(volts + change)))
        } label: {
            Image(icon: symbol)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(Color.agPrimary)
                .frame(width: 44, height: 44)
                .background(Circle().fill(Color.agPrimary10))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(label) \(check.title.lowercased())")
    }
}

private extension VoltageCheck.Tone {
    var color: Color {
        switch self {
        case .good: .agSuccess
        case .watch: .agWarning
        case .bad: .agDestructive
        }
    }

    var iconName: String {
        switch self {
        case .good: "checkmark.circle.fill"
        case .watch: "exclamationmark.circle.fill"
        case .bad: "xmark.octagon.fill"
        }
    }
}

// MARK: - Jump-start

/// Shows when never to jump a battery first, and the steps only once the user says it looks OK.
struct JumpStartView: View {
    let guide: JumpStartGuide
    @State private var looksOK = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: AGSpacing.xl) {
                WontStartCallout(text: guide.neverIf, icon: "exclamationmark.octagon.fill", color: .agDestructive)

                if looksOK {
                    WontStartSection(title: "Before you start") { WontStartList(items: guide.before) }
                    WontStartSection(title: "Steps, in this order") { WontStartList(items: guide.steps, isNumbered: true) }
                    WontStartSection(title: "After it starts") { WontStartText(guide.after) }
                    WontStartCallout(text: guide.acid, icon: "cross.case.fill", color: .agDestructive)
                } else {
                    Button("It looks OK") {
                        withAnimation(.snappy(duration: 0.25)) { looksOK = true }
                    }
                    .buttonStyle(PrimaryButtonStyle())
                }
            }
            .padding(AGSpacing.screenPadding)
        }
        .appBackground()
        .navigationTitle(guide.title)
        .navigationBarTitleDisplayMode(.inline)
        .standardBackButton()
    }
}

// MARK: - Pieces

private struct WontStartSection<Content: View>: View {
    let title: String
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: AGSpacing.sm) {
            Text(title)
                .font(.quicksandScaled(.semibold, size: 16))
                .foregroundStyle(Color.agForeground)
                .accessibilityAddTraits(.isHeader)
            content
        }
    }
}

private struct WontStartText: View {
    let text: String
    init(_ text: String) { self.text = text }

    var body: some View {
        Text(text)
            .font(.quicksandScaled(.regular, size: 15))
            .foregroundStyle(Color.agMutedForeground)
            .lineSpacing(3)
            .fixedSize(horizontal: false, vertical: true)
    }
}

private struct WontStartList: View {
    let items: [String]
    var isNumbered = false

    var body: some View {
        VStack(alignment: .leading, spacing: AGSpacing.md) {
            ForEach(Array(items.enumerated()), id: \.offset) { index, item in
                HStack(alignment: .firstTextBaseline, spacing: AGSpacing.sm) {
                    Text(isNumbered ? "\(index + 1)." : "•")
                        .font(.quicksandScaled(.semibold, size: 15))
                        .foregroundStyle(Color.agPrimary)
                        .accessibilityHidden(!isNumbered)
                    WontStartText(item)
                }
                .accessibilityElement(children: .combine)
            }
        }
    }
}

/// A tinted box with an icon. The words carry the meaning, not the color.
private struct WontStartCallout: View {
    let text: String
    let icon: String
    let color: Color

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: AGSpacing.md) {
            Image(icon: icon)
                .font(.quicksandScaled(.semibold, size: 16))
                .foregroundStyle(color)
                .accessibilityHidden(true)
            Text(text)
                .font(.quicksandScaled(.semibold, size: 15))
                .foregroundStyle(Color.agForeground)
                .lineSpacing(3)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(AGSpacing.cardPadding)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(color.opacity(0.1), in: RoundedRectangle(cornerRadius: AGSpacing.cornerRadius))
    }
}

private struct WontStartRow: View {
    let title: String
    let icon: String

    var body: some View {
        WontStartRowContent(title: title, icon: icon).wontStartCard()
    }
}

private struct WontStartRowContent: View {
    let title: String
    let icon: String
    var chevron = "chevron.right"
    var isTurned = false

    var body: some View {
        HStack(spacing: AGSpacing.md) {
            Image(icon: icon)
                .font(.system(size: 18))
                .foregroundStyle(Color.agForeground)
                .frame(width: 40, height: 40)
                .background(Color.agPrimary10, in: RoundedRectangle(cornerRadius: 12))
                .accessibilityHidden(true)
            Text(title)
                .font(.quicksandScaled(.semibold, size: 16))
                .foregroundStyle(Color.agForeground)
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .leading)
            Image(icon: chevron)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(Color.agMutedForeground)
                .rotationEffect(.degrees(isTurned ? 180 : 0))
                .accessibilityHidden(true)
        }
        .padding(AGSpacing.cardPadding)
        .contentShape(Rectangle())
    }
}

private extension View {
    func wontStartCard() -> some View {
        background(Color.agCard)
            .clipShape(RoundedRectangle(cornerRadius: AGSpacing.cornerRadiusLg))
            .overlay(RoundedRectangle(cornerRadius: AGSpacing.cornerRadiusLg).strokeBorder(Color.agBorder, lineWidth: 1))
    }
}

#Preview {
    NavigationStack { WontStartView() }
        .environment(AppState())
}
