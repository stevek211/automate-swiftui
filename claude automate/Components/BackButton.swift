import SwiftUI
import UIKit

/// The app's one back button: a 44pt Liquid Glass circle with a 16pt chevron,
/// matching the toolbar back button on the sign-in screens.
///
/// Use `BackButton()` in screens that draw their own header, and
/// `.standardBackButton()` on screens that keep the navigation bar.
struct BackButton: View {
    /// Runs instead of `dismiss()` when set (e.g. stepping back inside a flow).
    var action: (() -> Void)? = nil

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        Button {
            if let action { action() } else { dismiss() }
        } label: {
            BackChevron()
                .frame(width: 44, height: 44)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .glassEffect(.regular.interactive(), in: .circle)
        .accessibilityLabel("Back")
    }
}

/// The chevron glyph shared by both back-button forms.
struct BackChevron: View {
    var body: some View {
        Image(systemName: "chevron.left")
            .font(.system(size: 16, weight: .medium))
            .foregroundStyle(Color.theme.ink)
    }
}

extension View {
    /// Replaces the system back button with the app's back button in the
    /// navigation bar. iOS draws the glass circle around toolbar items, so it
    /// looks the same as `BackButton`. Swipe-to-go-back keeps working.
    func standardBackButton(action: (() -> Void)? = nil) -> some View {
        modifier(StandardBackButtonModifier(action: action))
    }
}

private struct StandardBackButtonModifier: ViewModifier {
    var action: (() -> Void)?
    @Environment(\.dismiss) private var dismiss

    func body(content: Content) -> some View {
        content
            .navigationBarBackButtonHidden(true)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button {
                        if let action { action() } else { dismiss() }
                    } label: {
                        BackChevron()
                    }
                    .accessibilityLabel("Back")
                }
            }
    }
}

/// Hiding the system back button (or the whole navigation bar) turns off the
/// edge swipe that pops a screen. This keeps the swipe working on every
/// pushed screen.
extension UINavigationController: @retroactive UIGestureRecognizerDelegate {
    override open func viewDidLoad() {
        super.viewDidLoad()
        interactivePopGestureRecognizer?.delegate = self
    }

    public func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        viewControllers.count > 1
    }
}

// MARK: - Swipe back on presented screens and in-flow steps

extension View {
    /// Adds the left-edge swipe-back gesture to a screen whose Back button
    /// isn't a navigation pop: the root of a sheet or full-screen cover, or a
    /// step inside a flow. Pass the same `action` the Back button runs so the
    /// swipe has the same effect. Pushed screens get the system swipe already.
    ///
    /// The gesture only starts at the screen's left edge, so it doesn't steal
    /// scrolling, taps, or other drags.
    func swipeBack(isEnabled: Bool = true, action: @escaping () -> Void) -> some View {
        background(EdgeSwipeBackInstaller(isEnabled: isEnabled, action: action))
    }
}

/// Puts a `UIScreenEdgePanGestureRecognizer` on the hosting view controller's
/// view, so it only receives touches while this screen is the one on screen.
private struct EdgeSwipeBackInstaller: UIViewRepresentable {
    var isEnabled: Bool
    var action: () -> Void

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> AnchorView {
        let view = AnchorView()
        view.isUserInteractionEnabled = false
        view.coordinator = context.coordinator
        return view
    }

    func updateUIView(_ uiView: AnchorView, context: Context) {
        context.coordinator.action = action
        context.coordinator.recognizer.isEnabled = isEnabled
    }

    static func dismantleUIView(_ uiView: AnchorView, coordinator: Coordinator) {
        coordinator.detach()
    }

    final class AnchorView: UIView {
        weak var coordinator: Coordinator?

        override func didMoveToWindow() {
            super.didMoveToWindow()
            guard window != nil, let host = hostingView() else { return }
            coordinator?.attach(to: host)
        }

        /// The view of the nearest view controller above this one.
        private func hostingView() -> UIView? {
            var responder: UIResponder? = self
            while let next = responder?.next {
                if let controller = next as? UIViewController { return controller.view }
                responder = next
            }
            return nil
        }
    }

    final class Coordinator: NSObject {
        var action: () -> Void = {}
        let recognizer = UIScreenEdgePanGestureRecognizer()
        private weak var host: UIView?

        override init() {
            super.init()
            recognizer.edges = .left
            recognizer.addTarget(self, action: #selector(handle(_:)))
        }

        func attach(to view: UIView) {
            guard host !== view else { return }
            detach()
            view.addGestureRecognizer(recognizer)
            host = view
        }

        func detach() {
            host?.removeGestureRecognizer(recognizer)
            host = nil
        }

        @objc private func handle(_ gesture: UIScreenEdgePanGestureRecognizer) {
            guard gesture.state == .ended, let view = gesture.view else { return }
            let distance = gesture.translation(in: view).x
            let velocity = gesture.velocity(in: view).x
            // Same feel as the system swipe: a third of the way across, or a flick.
            if distance > view.bounds.width / 3 || (distance > 30 && velocity > 500) {
                action()
            }
        }

    }
}
