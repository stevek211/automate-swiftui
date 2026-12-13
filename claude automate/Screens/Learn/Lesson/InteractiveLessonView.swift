import SwiftUI

/// Renders an `InteractiveLesson`: text blocks interleaved with live figures.
struct InteractiveLessonView: View {
    let lesson: InteractiveLesson
    @Environment(AppState.self) private var appState
    @State private var interactedFigures: Set<LessonFigure> = []

    var body: some View {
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
                            Image(systemName: "chevron.right")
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
            Label("\(lesson.readTimeMinutes) min read · Interactive", systemImage: "hand.draw")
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
                Image(systemName: "lightbulb")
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

        case .figure(let figure, let caption):
            VStack(alignment: .leading, spacing: AGSpacing.sm) {
                figureView(figure)
                Text(caption)
                    .font(.quicksandScaled(.regular, size: 13))
                    .foregroundStyle(Color.agMutedForeground)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 4)
            }
        }
    }

    /// A list that sits close under the paragraph or subheading that introduces it.
    private func list(_ items: [String], marker: @escaping (Int) -> String) -> some View {
        VStack(alignment: .leading, spacing: AGSpacing.sm) {
            ForEach(Array(items.enumerated()), id: \.offset) { index, item in
                HStack(alignment: .firstTextBaseline, spacing: AGSpacing.sm) {
                    Text(marker(index))
                        .font(.quicksandScaled(.semibold, size: 16))
                        .foregroundStyle(Color.agPrimary)
                        .frame(minWidth: 14, alignment: .leading)
                    Text(styled(item))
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
    private func styled(_ text: String) -> AttributedString {
        var result = (try? AttributedString(
            markdown: text,
            options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        )) ?? AttributedString(text)
        for run in result.runs {
            let bold = run.inlinePresentationIntent?.contains(.stronglyEmphasized) == true
            result[run.range].font = .quicksandScaled(bold ? .bold : .regular, size: 16)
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
        }
    }

    /// Logs the first interaction with each figure, not every drag.
    private func recordInteraction(_ figure: LessonFigure) {
        guard !interactedFigures.contains(figure) else { return }
        interactedFigures.insert(figure)
        AnalyticsService.shared.track(.lessonFigureInteracted(lessonId: lesson.id, figure: figure.rawValue))
    }
}

#Preview {
    NavigationStack {
        InteractiveLessonView(lesson: DemoLessons.engine)
    }
    .environment(AppState())
}
