import SwiftUI

extension View {
    /// Tracks whether a view inside a vertical scroll view is on screen or within one screen's
    /// height of it. 3D figures use this to load before they scroll into sight and to let go
    /// only once they're well away, so the reader never catches one rebuilding.
    func trackNearScreen(_ isNear: Binding<Bool>) -> some View {
        modifier(NearScreen(isNear: isNear))
    }
}

private struct NearScreen: ViewModifier {
    @Binding var isNear: Bool
    @State private var inRange = false
    @State private var appeared = false

    func body(content: Content) -> some View {
        content
            .onGeometryChange(for: Bool.self) { proxy in
                guard let page = proxy.bounds(of: .scrollView(axis: .vertical))?.height else { return true }
                let frame = proxy.frame(in: .scrollView(axis: .vertical))
                return frame.maxY > -page && frame.minY < 2 * page
            } action: { inRange = $0 }
            .onAppear { appeared = true }
            .onDisappear { appeared = false }
            .onChange(of: inRange && appeared, initial: true) { _, near in isNear = near }
    }
}
