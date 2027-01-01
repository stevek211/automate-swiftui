import SwiftUI

// MARK: - Clock
//
// Each figure owns one clock. While playing, the angle is computed from the
// time elapsed since play began, so nothing is mutated per frame.

@Observable
final class EngineClock {
    enum Speed: CaseIterable {
        case slow, normal, fast

        var degreesPerSecond: Double {
            switch self {
            case .slow: return 45
            case .normal: return 150
            case .fast: return 720
            }
        }

        var label: String {
            switch self {
            case .slow: return "Slow"
            case .normal: return "1×"
            case .fast: return "Fast"
            }
        }

        var next: Speed {
            switch self {
            case .slow: return .normal
            case .normal: return .fast
            case .fast: return .slow
            }
        }
    }

    private(set) var isPlaying = false
    private(set) var speed: Speed = .normal
    private var baseAngle: Double
    private var startDate = Date()

    init(angle: Double = 0) {
        baseAngle = angle
    }

    func angle(at date: Date) -> Double {
        guard isPlaying else { return baseAngle }
        return baseAngle + date.timeIntervalSince(startDate) * speed.degreesPerSecond
    }

    func play() {
        startDate = .now
        isPlaying = true
    }

    func pause() {
        guard isPlaying else { return }
        baseAngle = angle(at: .now)
        isPlaying = false
    }

    func set(_ angle: Double) {
        baseAngle = angle
        startDate = .now
    }

    func cycleSpeed() {
        baseAngle = angle(at: .now)
        startDate = .now
        speed = speed.next
    }
}

// MARK: - Figure card

/// A card holding one live figure, its play/scrub controls and a caption.
struct EngineFigureCard<Content: View, Footer: View>: View {
    /// Scrubber range: 360 for crank-only figures, 720 for the full cycle.
    let range: Double
    /// For figures that scrub through something other than the crankshaft: says where
    /// it is now, in place of the degrees and the stroke.
    let progress: ((_ angle: Double) -> String)?
    let onInteract: () -> Void
    let content: (_ angle: Double, _ clock: EngineClock) -> Content
    /// Shown under the controls.
    let footer: Footer

    @State private var clock: EngineClock

    init(range: Double = 720, initialAngle: Double = 0, progress: ((_ angle: Double) -> String)? = nil,
         onInteract: @escaping () -> Void = {},
         @ViewBuilder content: @escaping (_ angle: Double, _ clock: EngineClock) -> Content,
         @ViewBuilder footer: () -> Footer = { EmptyView() }) {
        self.range = range
        self.progress = progress
        self.onInteract = onInteract
        self.content = content
        self.footer = footer()
        _clock = State(initialValue: EngineClock(angle: initialAngle))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: AGSpacing.md) {
            TimelineView(.animation(paused: !clock.isPlaying)) { timeline in
                let angle = clock.angle(at: timeline.date)
                VStack(alignment: .leading, spacing: AGSpacing.md) {
                    content(angle, clock)
                    controls(angle: angle, clock: clock)
                }
            }
            footer
        }
        .padding(AGSpacing.cardPadding)
        .background(
            RoundedRectangle(cornerRadius: 17, style: .continuous)
                .fill(Color.agCard)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 17, style: .continuous)
                .stroke(Color.agBorder, lineWidth: 1)
        )
        .onScrollVisibilityChange(threshold: 0.05) { visible in
            if !visible { clock.pause() }
        }
    }

    private func wrapped(_ angle: Double) -> Double {
        let r = angle.truncatingRemainder(dividingBy: range)
        return r < 0 ? r + range : r
    }

    @ViewBuilder
    private func controls(angle: Double, clock: EngineClock) -> some View {
        let shown = wrapped(angle)
        HStack(spacing: AGSpacing.md) {
            Button {
                if clock.isPlaying { clock.pause() } else { clock.play(); onInteract() }
            } label: {
                Image(icon: clock.isPlaying ? "pause.fill" : "play.fill")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(Color.theme.card)
                    .frame(width: 36, height: 36)
                    .background(Circle().fill(Color.agPrimary))
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(clock.isPlaying ? "Pause" : "Play")

            Slider(
                value: Binding(
                    get: { shown },
                    set: { newValue in
                        clock.pause()
                        clock.set(newValue)
                        onInteract()
                    }
                ),
                in: 0...range
            )
            .tint(Color.agPrimary)
            .accessibilityLabel(progress == nil ? "Crankshaft position" : "Progress")
            .accessibilityValue(progress?(shown) ?? "\(Int(shown)) degrees")

            if progress == nil {
                Text("\(Int(shown))°")
                    .font(.quicksand(.semibold, size: 13))
                    .monospacedDigit()
                    .foregroundStyle(Color.agForeground)
                    .frame(width: 40, alignment: .trailing)
                    .accessibilityHidden(true)
            }
        }

        HStack {
            if let progress {
                Text(progress(shown))
                    .font(.quicksand(.semibold, size: 13))
                    .foregroundStyle(Color.agForeground)
            } else if range == 720 {
                let stroke = EngineStroke(angle: angle)
                HStack(spacing: 6) {
                    Circle()
                        .fill(Color.agPrimary)
                        .frame(width: 7, height: 7)
                    Text("\(stroke.name) stroke")
                        .font(.quicksand(.semibold, size: 13))
                        .foregroundStyle(Color.agForeground)
                }
            } else {
                Text("Drag the crankshaft, or press play")
                    .font(.quicksand(.medium, size: 12))
                    .foregroundStyle(Color.agMutedForeground)
            }
            Spacer()
            Button {
                clock.cycleSpeed()
            } label: {
                Label(clock.speed.label, icon: "speedometer")
                    .font(.quicksand(.semibold, size: 12))
                    .foregroundStyle(Color.agPrimary)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(Capsule().fill(Color.agPrimary10))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Speed: \(clock.speed.label)")
        }
    }
}

// MARK: - Gas key

/// What the colours of the gas and its dots stand for.
struct EngineGasKey: View {
    var body: some View {
        HStack(spacing: AGSpacing.md) {
            item("Air + fuel", EngineDrawing.intakeColor)
            item("Burning", Color.theme.accent)
            item("Exhaust", Color.theme.mutedText.opacity(0.65))
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Color key: teal is air and fuel, orange is burning gas, gray is exhaust")
    }

    private func item(_ title: String, _ color: Color) -> some View {
        HStack(spacing: 5) {
            Circle().fill(color).frame(width: 7, height: 7)
            Text(title)
                .font(.quicksand(.medium, size: 12))
                .foregroundStyle(Color.agMutedForeground)
        }
    }
}

// MARK: - Pill switch

/// A two- or three-way switch in the app's own font and colours.
struct EnginePillSwitch<Value: Hashable>: View {
    let options: [(value: Value, title: String)]
    @Binding var selection: Value
    @Namespace private var namespace

    var body: some View {
        HStack(spacing: 0) {
            ForEach(options, id: \.value) { option in
                let selected = selection == option.value
                Button {
                    withAnimation(.snappy(duration: 0.25)) { selection = option.value }
                } label: {
                    Text(option.title)
                        .font(.quicksand(.semibold, size: 13))
                        .foregroundStyle(selected ? Color.agForeground : Color.agMutedForeground)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 8)
                        .background {
                            if selected {
                                Capsule()
                                    .fill(Color.agCard)
                                    .shadow(color: .black.opacity(0.08), radius: 3, y: 1)
                                    .matchedGeometryEffect(id: "selected", in: namespace)
                            }
                        }
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
        .padding(3)
        .background(Capsule().fill(Color.agMuted))
    }
}

// MARK: - Crank drag handle

/// An invisible circle over the crank: dragging around it turns the engine.
/// Only this area captures touches, so the lesson still scrolls everywhere else.
struct CrankHandle: View {
    let layout: CylinderLayout
    let clock: EngineClock
    var onInteract: () -> Void = {}
    /// Called for a touch that didn't turn the crank.
    var onTap: () -> Void = {}

    @State private var lastAngle: Double?

    var body: some View {
        let r = layout.crankHitRadius
        Circle()
            .fill(Color.clear)
            .contentShape(Circle())
            .frame(width: 2 * r, height: 2 * r)
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        let dx = value.location.x - r
                        let dy = value.location.y - r
                        let phi = atan2(dx, -dy) * 180 / .pi
                        if let last = lastAngle {
                            var delta = phi - last
                            delta = (delta + 540).truncatingRemainder(dividingBy: 360) - 180
                            clock.set(clock.angle(at: .now) + delta)
                        } else {
                            clock.pause()
                            onInteract()
                        }
                        lastAngle = phi
                    }
                    .onEnded { value in
                        lastAngle = nil
                        if hypot(value.translation.width, value.translation.height) < 6 { onTap() }
                    }
            )
            .position(layout.origin)
            .accessibilityHidden(true)
    }
}
