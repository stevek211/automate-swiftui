import SwiftUI

/// Renders an `InteractiveLesson`: text blocks interleaved with live figures.
struct InteractiveLessonView: View {
    let lesson: InteractiveLesson
    @Environment(AppState.self) private var appState
    @State private var interactedFigures: Set<LessonFigure> = []

    var body: some View {
        ScrollViewReader { proxy in
            page
                .toolbar {
                    if let heading = lesson.shortcutHeading {
                        ToolbarItem(placement: .topBarTrailing) { shortcut(to: heading, proxy) }
                    }
                }
        }
    }

    private func shortcut(to heading: String, _ proxy: ScrollViewProxy) -> some View {
        Button {
            withAnimation(.snappy) { proxy.scrollTo(heading, anchor: .top) }
        } label: {
            Text(heading)
                .font(.quicksand(.semibold, size: 14))
                .foregroundStyle(Color.agPrimary)
        }
        .accessibilityHint("Scrolls to this section")
    }

    private var page: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: AGSpacing.xl) {
                header

                ForEach(Array(lesson.blocks.enumerated()), id: \.offset) { _, block in
                    blockView(block)
                }

                if let name = lesson.relatedSystemName,
                   let system = appState.carSystems.first(where: { $0.name == name }) {
                    NavigationLink(value: LearnRoute.system(system)) {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(lesson.relatedTitle)
                                    .font(.quicksandScaled(.semibold, size: 15))
                                    .foregroundStyle(Color.agForeground)
                                Text(lesson.relatedSubtitle)
                                    .font(.quicksandScaled(.regular, size: 13))
                                    .foregroundStyle(Color.agMutedForeground)
                            }
                            Spacer()
                            Image(icon: "chevron.right")
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundStyle(Color.agMutedForeground)
                        }
                        .padding(AGSpacing.cardPadding)
                        .background(
                            RoundedRectangle(cornerRadius: 17, style: .continuous).fill(Color.agCard)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 17, style: .continuous).stroke(Color.agBorder, lineWidth: 1)
                        )
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(AGSpacing.screenPadding)
        }
        .appBackground()
        .navigationTitle("")
        .navigationBarTitleDisplayMode(.inline)
        .standardBackButton()
        .onAppear {
            AnalyticsService.shared.track(.lessonViewed(lessonId: lesson.id))
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: AGSpacing.sm) {
            Label("\(lesson.readTimeMinutes) min read · Interactive", icon: "hand.draw")
                .font(.quicksandScaled(.medium, size: 12))
                .foregroundStyle(Color.agMutedForeground)
            Text(lesson.title)
                .font(.quicksandScaled(.bold, size: 26))
                .foregroundStyle(Color.agForeground)
            Text(lesson.subtitle)
                .font(.quicksandScaled(.regular, size: 15))
                .foregroundStyle(Color.agMutedForeground)
                .lineSpacing(4)
        }
    }

    @ViewBuilder
    private func blockView(_ block: LessonBlock) -> some View {
        switch block {
        case .heading(let text):
            Text(text)
                .font(.quicksandScaled(.bold, size: 20))
                .foregroundStyle(Color.agForeground)
                .padding(.top, AGSpacing.sm)
                .accessibilityAddTraits(.isHeader)
                .id(text)

        case .paragraph(let text):
            Text(styled(text))
                .foregroundStyle(Color.agForeground.opacity(0.85))
                .lineSpacing(5)
                .fixedSize(horizontal: false, vertical: true)

        case .subheading(let text):
            Text(text)
                .font(.quicksandScaled(.bold, size: 16))
                .foregroundStyle(Color.agForeground)
                .padding(.bottom, -AGSpacing.sm)

        case .bullets(let items):
            list(items) { _ in "•" }

        case .numbered(let items):
            list(items) { "\($0 + 1)." }

        case .callout(let text):
            HStack(alignment: .top, spacing: AGSpacing.md) {
                Image(icon: "lightbulb")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(Color.agPrimary)
                Text(text)
                    .font(.quicksandScaled(.medium, size: 14))
                    .foregroundStyle(Color.agForeground)
                    .lineSpacing(3)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(AGSpacing.cardPadding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.agPrimary10))

        case .diveDeeper(let topic, let details):
            DiveDeeper(topic: topic) {
                ForEach(Array(details.enumerated()), id: \.offset) { index, detail in
                    switch detail {
                    case .paragraph(let text):
                        Text(styled(text, size: 15))
                            .foregroundStyle(Color.agForeground.opacity(0.85))
                            .lineSpacing(4)
                            .fixedSize(horizontal: false, vertical: true)
                    case .bullets(let items):
                        list(items, size: 15) { _ in "•" }
                            // Nothing above it to sit close to when it comes first.
                            .padding(.top, index == 0 ? AGSpacing.sm : 4)
                    default:
                        EmptyView()
                    }
                }
            }

        case .questions(let items):
            VStack(spacing: AGSpacing.sm) {
                ForEach(items, id: \.question) { LessonQuestionCard(item: $0) }
            }

        case .carStatus(let topicId):
            LessonCarStatus(topicId: topicId)

        case .figure(let figure, let caption):
            VStack(alignment: .leading, spacing: AGSpacing.sm) {
                figureView(figure)
                if !caption.isEmpty {
                    Text(caption)
                        .font(.quicksandScaled(.regular, size: 13))
                        .foregroundStyle(Color.agMutedForeground)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.horizontal, 4)
                }
            }
        }
    }

    /// A list that sits close under the paragraph or subheading that introduces it.
    private func list(_ items: [String], size: CGFloat = 16, marker: @escaping (Int) -> String) -> some View {
        VStack(alignment: .leading, spacing: AGSpacing.sm) {
            ForEach(Array(items.enumerated()), id: \.offset) { index, item in
                HStack(alignment: .firstTextBaseline, spacing: AGSpacing.sm) {
                    Text(marker(index))
                        .font(.quicksandScaled(.semibold, size: size))
                        .foregroundStyle(Color.agPrimary)
                        .frame(minWidth: 14, alignment: .leading)
                    Text(styled(item, size: size))
                        .foregroundStyle(Color.agForeground.opacity(0.85))
                        .lineSpacing(5)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .padding(.leading, 4)
        .padding(.top, -AGSpacing.sm)
    }

    /// Body text with **bold** runs set in Quicksand Bold.
    private func styled(_ text: String, size: CGFloat = 16) -> AttributedString {
        var result = (try? AttributedString(
            markdown: text,
            options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        )) ?? AttributedString(text)
        for run in result.runs {
            let bold = run.inlinePresentationIntent?.contains(.stronglyEmphasized) == true
            result[run.range].font = .quicksandScaled(bold ? .bold : .regular, size: size)
        }
        return result
    }

    @ViewBuilder
    private func figureView(_ figure: LessonFigure) -> some View {
        let interact = { recordInteraction(figure) }
        switch figure {
        case .crankSlider: CrankSliderFigure(onInteract: interact)
        case .cylinderCutaway: CylinderCutawayFigure(onInteract: interact)
        case .valveTiming: ValveTimingFigure(onInteract: interact)
        case .pressureVolume: PressureVolumeFigure(onInteract: interact)
        case .multiCylinder: MultiCylinderFigure(onInteract: interact)
        case .brakeAssembly3D: BrakeAssembly3DFigure(onInteract: interact)
        case .brakeSystem: BrakeSystemFigure(onInteract: interact)
        case .hydraulicLeverage: HydraulicLeverageFigure(onInteract: interact)
        case .caliperClamp: CaliperClampFigure(onInteract: interact)
        case .suspensionComparison: SuspensionComparisonFigure(onInteract: interact)
        case .suspensionAssembly3D: SuspensionAssembly3DFigure(onInteract: interact)
        case .battery3D: Battery3DFigure(onInteract: interact)
        case .oilChange: OilChangeFigure(onInteract: interact)
        }
    }

    /// Logs the first interaction with each figure, not every drag.
    private func recordInteraction(_ figure: LessonFigure) {
        guard !interactedFigures.contains(figure) else { return }
        interactedFigures.insert(figure)
        AnalyticsService.shared.track(.lessonFigureInteracted(lessonId: lesson.id, figure: figure.rawValue))
    }
}

// MARK: - Dive deeper

/// A folded card for readers who want more. Closed, it shows only its topic.
private struct DiveDeeper<Content: View>: View {
    let topic: String
    @ViewBuilder let content: Content
    @State private var isOpen = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button {
                withAnimation(.snappy(duration: 0.25)) { isOpen.toggle() }
            } label: {
                HStack(spacing: AGSpacing.md) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Dive deeper")
                            .font(.quicksandScaled(.semibold, size: 12))
                            .foregroundStyle(Color.agPrimary)
                        Text(topic)
                            .font(.quicksandScaled(.semibold, size: 15))
                            .foregroundStyle(Color.agForeground)
                            .multilineTextAlignment(.leading)
                    }
                    Spacer(minLength: 0)
                    Image(icon: "chevron.down")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(Color.agMutedForeground)
                        .rotationEffect(.degrees(isOpen ? 180 : 0))
                }
                .padding(AGSpacing.cardPadding)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityElement(children: .ignore)
            .accessibilityAddTraits(.isButton)
            .accessibilityLabel("Dive deeper: \(topic)")
            .accessibilityValue(isOpen ? "Expanded" : "Collapsed")

            if isOpen {
                VStack(alignment: .leading, spacing: AGSpacing.md) { content }
                    .padding(.horizontal, AGSpacing.cardPadding)
                    .padding(.bottom, AGSpacing.cardPadding)
                    .transition(.opacity)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(Color.agBorder, lineWidth: 1)
        )
    }
}

#Preview {
    NavigationStack {
        InteractiveLessonView(lesson: DemoLessons.engine)
    }
    .environment(AppState())
}
