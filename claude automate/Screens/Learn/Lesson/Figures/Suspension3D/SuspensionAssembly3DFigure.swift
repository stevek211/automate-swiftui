import SwiftUI
import RealityKit

/// A front suspension corner you can turn, zoom and drive over a bump. Teaches one idea:
/// the spring cushions the bump, the shock absorber controls the bounce, and the control
/// arm guides the wheel.
struct SuspensionAssembly3DFigure: View {
    var onInteract: () -> Void = {}

    @State private var scene = SuspensionStrutScene()
    @State private var camera = StrutCameraView.home
    @State private var dragStart: StrutCameraView?
    @State private var zoomStart: Float?
    @State private var selection: SuspensionPart?
    @State private var worn = false
    @State private var runID = 0
    @State private var running = false
    @State private var result: Bool?           // whether the last finished run had worn shocks
    @State private var visible = false         // on screen, so the model should move
    @State private var near = false            // close enough to the screen to keep the 3D view loaded
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(alignment: .leading, spacing: AGSpacing.md) {
            viewport
            ConditionPicker(worn: worn) { newValue in
                onInteract()
                worn = newValue
                if result != newValue { result = nil }
            }
            bumpButton
            if let result, !running {
                feedback(worn: result)
                    .transition(.opacity.combined(with: .move(edge: .top)))
            }
            PartsKey(parts: SuspensionPart.allCases, whole: "model", selection: Binding(
                get: { selection }, set: { aim(at: $0) }
            ), onInteract: onInteract) { SuspensionPartPicture(part: $0) }
        }
        .padding(AGSpacing.cardPadding)
        .background(RoundedRectangle(cornerRadius: 17, style: .continuous).fill(Color.agCard))
        .overlay(RoundedRectangle(cornerRadius: 17, style: .continuous).stroke(Color.agBorder, lineWidth: 1))
        .animation(reduceMotion ? nil : .snappy(duration: 0.3), value: result)
        .animation(reduceMotion ? nil : .snappy(duration: 0.3), value: selection)
        .onAppear {
            scene.onSettled = { wasWorn in
                running = false
                result = wasWorn
            }
        }
    }

    // MARK: 3D view

    private var viewport: some View {
        ZStack {
            // Only keep the 3D view alive while it is on or near the screen, so nothing renders or
            // simulates while the learner reads elsewhere in the lesson.
            if near {
                RealityView { content in
                    content.camera = .virtual
                    content.renderingEffects.antialiasing = .multisample4X
                    pushState()
                    await scene.attach(to: content)
                } update: { _ in
                    pushState()
                } placeholder: {
                    ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                .onDisappear { scene.detach() }
                .gesture(rotateGesture.simultaneously(with: zoomGesture))
                .simultaneousGesture(
                    SpatialTapGesture().targetedToAnyEntity().onEnded { value in
                        if let part = scene.part(for: value.entity) { select(part) }
                    }
                )
                .onTapGesture(count: 2, perform: resetView)
            }
        }
        .frame(height: 320)
        .frame(maxWidth: .infinity)
        .clipped()
        .contentShape(Rectangle())
        .trackNearScreen($near)
        .onScrollVisibilityChange(threshold: 0.02) { visible = $0 }
        .onDisappear { visible = false }
        .overlay(alignment: .topTrailing) {
            Button(action: resetView) {
                Image(systemName: "arrow.counterclockwise")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Color.agMutedForeground)
                    .frame(width: 30, height: 30)
                    .background(Circle().fill(Color.agMuted))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Reset view")
        }
        .accessibilityElement()
        .accessibilityLabel("Front suspension with a spring, shock absorber, control arm and steering knuckle")
        .accessibilityValue(accessibilityValue)
        .accessibilityAction(named: "Reset view", resetView)
    }

    private var accessibilityValue: String {
        if running { return worn ? "Driving over a bump with worn shocks" : "Driving over a bump" }
        return selection.map { "\($0.title) selected" } ?? "No part selected"
    }

    private func pushState() {
        scene.target = SuspensionStrutScene.Target(
            camera: camera, selection: selection, worn: worn, runID: runID,
            reduceMotion: reduceMotion, active: visible
        )
    }

    // MARK: Controls

    private var bumpButton: some View {
        Button {
            onInteract()
            result = nil
            running = true
            runID += 1
        } label: {
            Label(running ? "Driving…" : "Hit a bump", systemImage: "play.fill")
                .font(.quicksand(.semibold, size: 15))
                .foregroundStyle(Color.theme.card)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 10)
                .background(Capsule().fill(Color.agPrimary.opacity(running ? 0.6 : 1)))
        }
        .buttonStyle(.plain)
        .allowsHitTesting(!running)
    }

    private func feedback(worn: Bool) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: worn ? "exclamationmark.triangle" : "checkmark.circle")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(worn ? Color.agTerracotta : Color.agPrimary)
                .padding(.top, 1)
            Text(worn
                 ? "Notice how the car keeps bouncing? Worn shocks make it harder to control the movement of the suspension."
                 : "Notice how quickly the car settles after the bump? The shock absorber controls the spring's movement.")
                .font(.quicksand(.regular, size: 14))
                .foregroundStyle(Color.agForeground)
                .lineSpacing(3)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.agMuted))
        .accessibilityElement(children: .combine)
    }

    // MARK: Interaction

    private var rotateGesture: some Gesture {
        DragGesture(minimumDistance: 4)
            .onChanged { value in
                if dragStart == nil { dragStart = camera; onInteract() }
                guard let start = dragStart else { return }
                camera.yaw = start.yaw + Float(value.translation.width) * 0.012
                camera.pitch = min(1.2, max(-0.25, start.pitch + Float(value.translation.height) * 0.008))
            }
            .onEnded { _ in dragStart = nil }
    }

    private var zoomGesture: some Gesture {
        MagnifyGesture()
            .onChanged { value in
                if zoomStart == nil { zoomStart = camera.zoom; onInteract() }
                guard let start = zoomStart else { return }
                camera.zoom = min(2.6, max(0.75, start * Float(value.magnification)))
            }
            .onEnded { _ in zoomStart = nil }
    }

    private func select(_ part: SuspensionPart) {
        onInteract()
        aim(at: selection == part ? nil : part)
    }

    /// Lights up a part and turns to show it, or goes back to the whole model.
    private func aim(at part: SuspensionPart?) {
        selection = part
        look(at: part?.view ?? .home)
    }

    private func resetView() {
        selection = nil
        look(at: .home)
    }

    /// Turns to a preset angle by the shortest way round.
    private func look(at view: StrutCameraView) {
        let turns = ((camera.yaw - view.yaw) / (2 * .pi)).rounded()
        camera = StrutCameraView(yaw: view.yaw + turns * 2 * .pi, pitch: view.pitch, zoom: view.zoom)
    }
}

/// Two-option capsule switch matching the lesson's other segmented controls.
private struct ConditionPicker: View {
    let worn: Bool
    let onSelect: (Bool) -> Void
    @Namespace private var namespace

    var body: some View {
        HStack(spacing: 0) {
            ForEach([false, true], id: \.self) { option in
                let selected = worn == option
                Button {
                    withAnimation(.snappy(duration: 0.25)) { onSelect(option) }
                } label: {
                    Text(option ? "Worn shocks" : "Healthy suspension")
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

#Preview {
    ScrollView {
        SuspensionAssembly3DFigure().padding()
    }
    .background(Color.agBackground)
}
