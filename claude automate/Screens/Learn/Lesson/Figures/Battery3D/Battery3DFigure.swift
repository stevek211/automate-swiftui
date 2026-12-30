import SwiftUI
import UIKit
import RealityKit

/// An engine bay you can turn, zoom and tap, with a battery that opens up. Teaches one idea:
/// the battery starts the engine, the engine refills the battery, and plates and acid inside
/// it hold the power.
struct Battery3DFigure: View {
    var onInteract: () -> Void = {}

    @State private var stage = BatteryStage()
    @State private var camera = BatteryCameraView.home
    @State private var dragStart: BatteryCameraView?
    @State private var zoomStart: Float?
    @State private var selection: BatteryPart?
    @State private var inside = false
    @State private var lastTap = Date.distantPast
    @State private var lessonSize = CGSize.zero
    @State private var fullSize = CGSize.zero
    @State private var visible = false         // on screen, so the model should move
    @State private var near = false            // close enough to the screen to keep the 3D view loaded
    @State private var expanded = false        // full screen is open, and has the 3D view
    @State private var needsAim = false        // something was picked before the model had loaded
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var viewportSize: CGSize { expanded ? fullSize : lessonSize }
    private var scene: Battery3DScene { stage.scene }

    var body: some View {
        VStack(alignment: .leading, spacing: AGSpacing.md) {
            // Runs to the edges of the card, as a dark window in it.
            lessonViewport
                .padding([.horizontal, .top], -AGSpacing.cardPadding)
            controls
        }
        .padding(AGSpacing.cardPadding)
        .background(RoundedRectangle(cornerRadius: 17, style: .continuous).fill(Color.agCard))
        .overlay(RoundedRectangle(cornerRadius: 17, style: .continuous).stroke(Color.agBorder, lineWidth: 1))
        .animation(reduceMotion ? nil : .snappy(duration: 0.3), value: selection)
        .background { WindowLayer(isShown: expanded) { fullScreen } }
    }

    private var fullScreen: some View {
        VStack(spacing: 0) {
            viewport(holds: expanded, size: $fullSize, roundButton("xmark", "Close full screen") { expanded = false })
            VStack(alignment: .leading, spacing: AGSpacing.md) { controls }
                .padding(AGSpacing.cardPadding)
                .background(Color.agCard.ignoresSafeArea(edges: .bottom))
        }
        .background(BatteryBackdrop().ignoresSafeArea())
        .accessibilityAction(.escape) { expanded = false }
        .animation(reduceMotion ? nil : .snappy(duration: 0.3), value: selection)
    }

    @ViewBuilder
    private var controls: some View {
        BatteryViewPicker(inside: inside, onSelect: show(inside:))
        PartNames(parts: listedParts, selection: selection, onSelect: select)
        description
    }

    private var listedParts: [BatteryPart] {
        BatteryPart.all.filter { $0.group == (inside ? .inside : .power) }
    }

    // MARK: 3D view

    private var lessonViewport: some View {
        ZStack {
            BatteryBackdrop()
            // Only keep the 3D view alive while it is on or near the screen, so nothing renders
            // while the learner reads elsewhere in the lesson.
            if near {
                viewport(holds: !expanded, size: $lessonSize, roundButton("arrow.up.left.and.arrow.down.right", "Full screen") {
                    onInteract()
                    expanded = true
                })
            }
        }
        .frame(height: 340)
        .frame(maxWidth: .infinity)
        .clipShape(UnevenRoundedRectangle(topLeadingRadius: 17, topTrailingRadius: 17, style: .continuous))
        .trackNearScreen($near)
        // A fresh one for next time, which also frees this one's memory.
        .onChange(of: near) { if !near, !expanded { stage = BatteryStage() } }
        .onScrollVisibilityChange(threshold: 0.02) { visible = $0 }
        .onDisappear { visible = false }
    }

    private func viewport(holds: Bool, size: Binding<CGSize>, _ sizeButton: some View) -> some View {
        Color.clear
            .contentShape(Rectangle())
            .gesture(rotateGesture.simultaneously(with: zoomGesture))
            .simultaneousGesture(SpatialTapGesture().onEnded { tap(at: $0.location) })
            .background {
                BatteryStageView(stage: stage, holds: holds, target: target, onLoad: aim)
                    .allowsHitTesting(false)
            }
            .onGeometryChange(for: CGSize.self) { $0.size } action: { size.wrappedValue = $0 }
            .overlay {
                if let selection { PartLabel(part: selection, callout: scene.callout, size: size.wrappedValue) }
            }
            .clipped()
            .accessibilityElement()
            .accessibilityLabel(inside
                ? "Inside a car battery, with plates, separators and links in six cells"
                : "Engine bay with a battery, alternator, starter and fuse box")
            .accessibilityValue(selection.map { "\($0.title) selected" } ?? "No part selected")
            .accessibilityAction(named: "Reset view", resetView)
            .overlay(alignment: .topTrailing) {
                HStack(spacing: 8) {
                    roundButton("arrow.counterclockwise", "Reset view", action: resetView)
                    sizeButton
                }
                .padding(AGSpacing.cardPadding)
            }
    }

    private func roundButton(_ symbol: String, _ label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(icon: symbol)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(.white.opacity(0.85))
                .frame(width: 36, height: 36)
                .background(Circle().fill(Color(white: 0.2)))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }

    private var target: Battery3DScene.Target {
        .init(camera: camera, selection: selection, inside: inside, reduceMotion: reduceMotion,
              active: visible || expanded, size: viewportSize)
    }

    // MARK: Description

    private var description: some View {
        // Room for the longest description, so the card never jumps.
        ZStack(alignment: .topLeading) {
            ForEach(BatteryPart.all) { text(for: $0).hidden() }
            if let selection {
                text(for: selection)
                    .accessibilityElement(children: .combine)
            } else {
                Text(inside
                     ? "Tap a part to find it in the battery and see what it does."
                     : "Tap a part to find it in the engine bay and see what it does.")
                    .font(.quicksand(.medium, size: 13))
                    .foregroundStyle(Color.agMutedForeground)
            }
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
    }

    private func text(for part: BatteryPart) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(part.title)
                .font(.quicksand(.bold, size: 14))
                .foregroundStyle(Color.agForeground)
            Text(part.short)
                .font(.quicksand(.semibold, size: 13))
                .foregroundStyle(Color.agPrimary)
            Text(part.detail)
                .font(.quicksand(.medium, size: 13))
                .foregroundStyle(Color.agMutedForeground)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    // MARK: Interaction

    private var rotateGesture: some Gesture {
        DragGesture(minimumDistance: 4)
            .onChanged { value in
                if dragStart == nil { dragStart = camera; onInteract() }
                guard let start = dragStart else { return }
                camera.yaw = start.yaw + Float(value.translation.width) * 0.012
                camera.pitch = min(1.4, max(-0.25, start.pitch + Float(value.translation.height) * 0.008))
            }
            .onEnded { _ in dragStart = nil }
    }

    private var zoomGesture: some Gesture {
        MagnifyGesture()
            .onChanged { value in
                if zoomStart == nil { zoomStart = camera.zoom; onInteract() }
                guard let start = zoomStart else { return }
                camera.zoom = min(8, max(0.75, start * Float(value.magnification)))
            }
            .onEnded { _ in zoomStart = nil }
    }

    /// One tap picks a part. A second right after it resets the view, whatever it lands on,
    /// since the first tap has already set the model moving.
    private func tap(at point: CGPoint) {
        let isDouble = Date.now.timeIntervalSince(lastTap) < 0.3
        lastTap = isDouble ? .distantPast : .now
        if isDouble {
            resetView()
        } else if let part = scene.part(at: point, in: viewportSize) {
            select(part)
        }
    }

    /// Lights up a part and moves in on it, or goes back if it was already chosen.
    private func select(_ part: BatteryPart) {
        onInteract()
        if selection == part {
            resetView()
        } else {
            selection = part
            look(at: scene.view(for: part))
        }
    }

    private func show(inside newValue: Bool) {
        guard newValue != inside else { return }
        onInteract()
        inside = newValue
        resetView()
    }

    private func resetView() {
        selection = nil
        look(at: inside ? scene.insideView : .home)
    }

    /// Moves in on whatever was picked while the model was still loading.
    private func aim() {
        guard needsAim else { return }
        look(at: selection.map(scene.view(for:)) ?? (inside ? scene.insideView : .home))
    }

    /// Turns to a preset angle by the shortest way round.
    private func look(at view: BatteryCameraView) {
        needsAim = !Battery3DScene.isMeasured
        let turns = ((camera.yaw - view.yaw) / (2 * .pi)).rounded()
        camera = BatteryCameraView(yaw: view.yaw + turns * 2 * .pi, pitch: view.pitch, zoom: view.zoom)
    }
}

/// The live 3D view and its scene. Full screen borrows this same view from the lesson instead
/// of making its own, which would load the model twice. It is an ARView without the AR, since
/// a RealityView stops drawing when it is moved.
@MainActor
private final class BatteryStage {
    let scene = Battery3DScene()
    var onLoad: () -> Void = {}
    /// The one place allowed to show the view, so two can't pull it back and forth.
    weak var holder: UIView?

    private(set) lazy var view: ARView = {
        let view = ARView(frame: .zero, cameraMode: .nonAR, automaticallyConfigureSession: false)
        view.environment.background = .color(.clear)
        view.backgroundColor = .clear
        view.isOpaque = false
        view.isUserInteractionEnabled = false

        let spinner = UIActivityIndicatorView(style: .medium)
        spinner.color = .white
        spinner.autoresizingMask = [.flexibleTopMargin, .flexibleBottomMargin, .flexibleLeftMargin, .flexibleRightMargin]
        spinner.center = CGPoint(x: view.bounds.midX, y: view.bounds.midY)
        spinner.startAnimating()
        view.addSubview(spinner)

        Task { [weak self, weak view] in
            guard let self, let view else { return }
            await scene.attach(to: view)
            spinner.removeFromSuperview()
            onLoad()
        }
        return view
    }()
}

/// A place the live 3D view can sit. Only the one that `holds` it takes it.
private struct BatteryStageView: UIViewRepresentable {
    let stage: BatteryStage
    let holds: Bool
    let target: Battery3DScene.Target
    let onLoad: () -> Void

    func makeUIView(context: Context) -> Place { Place() }

    func updateUIView(_ place: Place, context: Context) {
        guard holds else { return }
        place.stage = stage
        stage.holder = place
        place.setNeedsLayout()
        stage.scene.target = target
        stage.onLoad = onLoad
    }

    /// Takes the 3D view in only once it has a size, so it is never laid out at zero, and lets
    /// go of it while it is off screen, since an ARView draws for as long as it is in a window.
    final class Place: UIView {
        var stage: BatteryStage?

        override func layoutSubviews() {
            super.layoutSubviews()
            guard let stage, stage.holder === self, window != nil, bounds.width > 0, bounds.height > 0 else { return }
            let model = stage.view    // Starts loading here, even if it isn't on screen yet.
            guard stage.scene.target.active else { return model.removeFromSuperview() }
            model.frame = bounds
            if model.superview !== self { addSubview(model) }
        }
    }
}

/// Shows its content over the whole app, as a layer on the window.
private struct WindowLayer<Content: View>: UIViewRepresentable {
    let isShown: Bool
    @ViewBuilder let content: Content

    func makeCoordinator() -> Coordinator { Coordinator() }
    func makeUIView(context: Context) -> UIView {
        let view = UIView()
        view.isUserInteractionEnabled = false
        return view
    }

    func updateUIView(_ anchor: UIView, context: Context) {
        if isShown {
            context.coordinator.show(content, in: anchor.window)
        } else {
            context.coordinator.hide(content)
        }
    }

    static func dismantleUIView(_ anchor: UIView, coordinator: Coordinator) { coordinator.hide(nil) }

    final class Coordinator {
        private var layer: UIHostingController<Content>?

        func show(_ content: Content, in window: UIWindow?) {
            if let layer {
                layer.rootView = content
                return
            }
            guard let window else { return }
            let layer = UIHostingController(rootView: content)
            self.layer = layer
            layer.view.frame = window.bounds
            layer.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            layer.view.accessibilityViewIsModal = true
            layer.view.alpha = 0
            window.addSubview(layer.view)
            UIView.animate(withDuration: 0.2) { layer.view.alpha = 1 }
            UIAccessibility.post(notification: .screenChanged, argument: layer.view)
        }

        /// Fades out showing `content`, which by now has given back whatever it borrowed.
        func hide(_ content: Content?) {
            guard let layer else { return }
            self.layer = nil
            if let content { layer.rootView = content }
            layer.view.isUserInteractionEnabled = false
            UIView.animate(withDuration: 0.2) { layer.view.alpha = 0 } completion: { _ in
                layer.view.removeFromSuperview()
                UIAccessibility.post(notification: .screenChanged, argument: nil)
            }
        }
    }
}

private struct BatteryBackdrop: View {
    var body: some View {
        LinearGradient(colors: [Color(white: 0.11), Color(white: 0.035)], startPoint: .top, endPoint: .bottom)
    }
}

/// The chosen part's name, with a line down to the part itself.
private struct PartLabel: View {
    let part: BatteryPart
    let callout: BatteryCallout
    let size: CGSize
    @State private var width: CGFloat = 0

    var body: some View {
        if let point = callout.point, CGRect(origin: .zero, size: size).contains(point) {
            let margin = width / 2 + 12
            let label = CGPoint(x: min(max(point.x - 56, margin), max(margin, size.width - margin)),
                                y: max(30, point.y - 46))
            ZStack {
                Path { path in
                    path.move(to: label)
                    path.addLine(to: point)
                }
                .stroke(.white, lineWidth: 1.5)
                Circle()
                    .fill(part.role.color)
                    .stroke(.white, lineWidth: 1.5)
                    .frame(width: 11, height: 11)
                    .position(point)
                Text(part.title)
                    .font(.quicksand(.bold, size: 13))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(part.role.color.mix(with: .black, by: 0.35)))
                    .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).stroke(.white, lineWidth: 1))
                    .fixedSize()
                    .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
                    .position(label)
            }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }
    }
}

/// A sideways-scrolling row of part names that keeps the chosen one in sight.
private struct PartNames: View {
    let parts: [BatteryPart]
    let selection: BatteryPart?
    let onSelect: (BatteryPart) -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var position = ScrollPosition(idType: String.self)

    var body: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 6) {
                ForEach(parts) { chip($0) }
            }
            .scrollTargetLayout()
            .padding(.horizontal, AGSpacing.cardPadding)
            .padding(.vertical, 1)
        }
        .scrollIndicators(.hidden)
        // Moves only this row. A ScrollViewReader would scroll the whole lesson too.
        .scrollPosition($position)
        // Lets names slide out under the edge of the card.
        .padding(.horizontal, -AGSpacing.cardPadding)
        .onChange(of: selection) { _, part in
            guard let part, parts.contains(part) else { return }
            withAnimation(reduceMotion ? nil : .snappy(duration: 0.3)) { position.scrollTo(id: part.id, anchor: .center) }
        }
        // A new list starts from its first name.
        .onChange(of: parts) { position.scrollTo(edge: .leading) }
    }

    private func chip(_ part: BatteryPart) -> some View {
        let selected = selection == part
        return Button { onSelect(part) } label: {
            HStack(spacing: 7) {
                Circle().fill(part.role.color).frame(width: 8, height: 8)
                Text(part.title)
                    .font(.quicksand(.semibold, size: 13))
                    .foregroundStyle(Color.agForeground)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
            .background(Capsule().fill(selected ? Color.agPrimary10 : Color.agMuted.opacity(0.55)))
            .overlay(Capsule().stroke(selected ? Color.agPrimary : .clear, lineWidth: 1))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityHint(part.detail)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// Two-option capsule switch matching the lesson's other segmented controls.
private struct BatteryViewPicker: View {
    let inside: Bool
    let onSelect: (Bool) -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Namespace private var namespace

    var body: some View {
        HStack(spacing: 0) {
            ForEach([false, true], id: \.self) { option in
                let selected = inside == option
                Button {
                    withAnimation(reduceMotion ? nil : .snappy(duration: 0.25)) { onSelect(option) }
                } label: {
                    Text(option ? "Inside the battery" : "Engine bay")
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
        Battery3DFigure().padding()
    }
    .background(Color.agBackground)
}
