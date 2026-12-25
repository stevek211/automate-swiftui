import SwiftUI

// MARK: - Parts key

/// Something a lesson figure can name, light up and explain.
protocol LessonPart: Hashable, Identifiable {
    var title: String { get }
    var detail: String { get }
}

extension LessonPart {
    var id: Self { self }
}

/// Every part of a figure as a small picture with its name. Choosing one lights
/// it up in the drawing above and says what it does.
struct PartsKey<Part: LessonPart, Picture: View>: View {
    let parts: [Part]
    /// What the hint calls the whole drawing, e.g. "engine".
    let whole: String
    @Binding var selection: Part?
    var onInteract: () -> Void = {}
    @ViewBuilder let picture: (Part) -> Picture

    private let columns = Array(repeating: GridItem(.flexible(), spacing: 6, alignment: .top), count: 4)

    var body: some View {
        VStack(alignment: .leading, spacing: AGSpacing.md) {
            Divider().overlay(Color.theme.hairline)

            LazyVGrid(columns: columns, spacing: 6) {
                ForEach(parts) { part in
                    cell(part)
                }
            }

            // Room for the longest description, so the card never jumps.
            ZStack(alignment: .topLeading) {
                ForEach(parts) { part in
                    description(part).hidden()
                }
                if let selection {
                    description(selection)
                } else {
                    Text("Tap a part to find it in the \(whole) and see what it does.")
                        .font(.quicksand(.medium, size: 13))
                        .foregroundStyle(Color.agMutedForeground)
                }
            }
            .frame(maxWidth: .infinity, alignment: .topLeading)
            .accessibilityHidden(true)
        }
    }

    private func description(_ part: Part) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(part.title)
                .font(.quicksand(.bold, size: 14))
                .foregroundStyle(Color.agForeground)
            Text(part.detail)
                .font(.quicksand(.medium, size: 13))
                .foregroundStyle(Color.agMutedForeground)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func cell(_ part: Part) -> some View {
        let selected = selection == part
        return Button {
            withAnimation(.easeOut(duration: 0.2)) { selection = selected ? nil : part }
            onInteract()
        } label: {
            VStack(spacing: 4) {
                picture(part)
                    .frame(width: 58, height: 40)
                Text(part.title)
                    .font(.quicksand(selected ? .bold : .medium, size: 11))
                    .foregroundStyle(Color.agForeground)
                    .multilineTextAlignment(.center)
                    .lineLimit(2, reservesSpace: true)
            }
            .padding(.top, 8)
            .padding(.horizontal, 2)
            .padding(.bottom, 4)
            .frame(maxWidth: .infinity)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(selected ? Color.agPrimary10 : Color.agMuted.opacity(0.55))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .stroke(selected ? Color.agPrimary : .clear, lineWidth: 1)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(part.title)
        .accessibilityHint(part.detail)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}
