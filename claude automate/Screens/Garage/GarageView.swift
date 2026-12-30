import SwiftUI
import Supabase

// Figma "Automate — Screens & Type": one vehicle (218:446), two (218:321), three (220:375), five (220:775).
// Two columns that grow by a row at a time. The header stays put while the cars scroll.
struct GarageView: View {
    @Environment(AppState.self) private var appState
    @State private var vehicleToDelete: Vehicle? = nil
    /// The car whose Delete option is showing.
    @State private var optionsId: UUID? = nil
    /// The car being held or dragged to a new spot.
    @State private var drag: GarageDrag? = nil
    @State private var gridWidth: CGFloat = 0
    @State private var scrollPosition = ScrollPosition()
    @State private var scroll = GarageScroll()

    var body: some View {
        VStack(spacing: 0) {
            header

            ScrollView {
                VStack(spacing: 0) {
                    if appState.vehicles.isEmpty {
                        garageEmptyState
                            .padding(.horizontal, 24)
                    } else {
                        parkingGrid
                            .padding(.horizontal, 18)

                        if appState.vehicles.count == 2 {
                            addVehicleBar
                                .padding(.horizontal, 18)
                                .padding(.top, 16)
                        }

                        nextServices
                            .padding(.top, nextServicesGap)
                    }
                }
                .padding(.top, GarageScroll.gridTop)
                .padding(.bottom, 32)
            }
            .scrollIndicators(.hidden)
            .scrollPosition($scrollPosition)
            .coordinateSpace(.named(GarageScroll.space))
            .onScrollGeometryChange(for: ScrollGeometry.self) { $0 } action: { _, geometry in
                scroll.offset = geometry.contentOffset.y
                scroll.height = geometry.containerSize.height
                scroll.maxOffset = geometry.contentSize.height + geometry.contentInsets.bottom - geometry.containerSize.height
                if drag?.isMoving == true { followFinger() } // the cars moved under a still finger
            }
            .task(id: drag?.isMoving) { await scrollNearEdges() }
        }
        .appBackground()
        .toolbar(.hidden, for: .navigationBar)
        .alert(
            "Delete \(vehicleToDelete?.fullDisplayName ?? "Vehicle")?",
            isPresented: Binding(
                get: { vehicleToDelete != nil },
                set: { if !$0 { vehicleToDelete = nil } }
            )
        ) {
            Button("Delete", role: .destructive) {
                if let vehicle = vehicleToDelete {
                    confirmDelete(vehicle)
                }
            }
            Button("Cancel", role: .cancel) {
                vehicleToDelete = nil
            }
        } message: {
            Text("This will permanently remove the vehicle and all its service history.")
        }
    }

    private func confirmDelete(_ vehicle: Vehicle) {
        vehicleToDelete = nil
        appState.removeVehicle(vehicle)
        Task { await SupabaseManager.softDeleteVehicle(id: vehicle.id) }
    }

    // MARK: - Header

    private var header: some View {
        HStack(alignment: .center) {
            VStack(alignment: .leading, spacing: 8) {
                Text("\(Text("My Garage"))\(Text(".").foregroundStyle(Color.garageDot))")
                    .font(.quicksand(.bold, size: 28))
                    .foregroundStyle(Color.garageTitle)

                if !appState.vehicles.isEmpty {
                    HStack(spacing: 6) {
                        Text(vehicleCountText)
                            .font(.quicksand(.semibold, size: 16))
                            .foregroundStyle(Color.garageMuted)
                        Rectangle()
                            .fill(Color.garageHairline)
                            .frame(width: 38, height: 0.625)
                    }
                }
            }

            Spacer(minLength: 12)

            HStack(spacing: 4) {
                Button { appState.showSettings = true } label: {
                    Image("garage-icon-settings")
                        .renderingMode(.template)
                        .resizable()
                        .scaledToFit()
                        .frame(width: 24, height: 24)
                        .foregroundStyle(Color.garageTitle)
                        .frame(width: 40, height: 40)
                        .contentShape(Circle())
                }
                .buttonStyle(ScaleButtonStyle())
                .opacity(0.7)
                .accessibilityLabel("Settings")

                // With fewer cars, the open bay or the "Add vehicle" bar is already on screen.
                if appState.vehicles.count >= 4 {
                    Button { appState.showAddVehicle = true } label: {
                        Image("garage-icon-plus")
                            .renderingMode(.template)
                            .foregroundStyle(Color.garageTitle)
                            .frame(width: 36, height: 36)
                            .background(Color.garageBay, in: Circle())
                            .overlay(Circle().strokeBorder(Color.black.opacity(0.25), lineWidth: 1))
                            .shadow(color: .black.opacity(0.1), radius: 1.5, y: 1)
                    }
                    .buttonStyle(ScaleButtonStyle())
                    .opacity(0.5)
                    .accessibilityLabel("Add vehicle")
                }
            }
        }
        .padding(.horizontal, 24)
        .padding(.top, 24)
        .padding(.bottom, 28)
    }

    private var vehicleCountText: String {
        let count = appState.vehicles.count
        return "\(count) \(count == 1 ? "vehicle" : "vehicles")"
    }

    // MARK: - Cards

    /// With an odd number of cars the last row has a free spot, which holds the "Add vehicle" tile.
    private var hasOpenBay: Bool { !appState.vehicles.count.isMultiple(of: 2) }

    /// Space above "Next services". It tightens as cars fill the screen.
    private var nextServicesGap: CGFloat {
        switch appState.vehicles.count {
        case 1: 45
        case 2: 29
        default: 16
        }
    }

    private var parkingGrid: some View {
        let column = GridItem(.flexible(), spacing: 12)
        let vehicles = appState.vehicles
        return LazyVGrid(columns: [column, column], spacing: 12) {
            ForEach(Array(vehicles.enumerated()), id: \.element.id) { index, vehicle in
                GarageVehicleCard(vehicle: vehicle, index: index)
                    .opacity(drag?.id == vehicle.id ? 0 : 1) // its copy is under the finger
                    .confirmationDialog(vehicle.fullDisplayName, isPresented: Binding(
                        get: { optionsId == vehicle.id },
                        set: { if !$0, optionsId == vehicle.id { optionsId = nil } }
                    ), titleVisibility: .visible) {
                        Button("Delete", role: .destructive) { vehicleToDelete = vehicle }
                    }
                    .accessibilityActions {
                        if index > 0 {
                            Button("Move earlier") { move(vehicle.id, to: vehicles[index - 1].id) }
                        }
                        if index < vehicles.count - 1 {
                            Button("Move later") { move(vehicle.id, to: vehicles[index + 1].id) }
                        }
                        Button("Delete") { vehicleToDelete = vehicle }
                    }
            }
            if hasOpenBay {
                GarageOpenBay { appState.showAddVehicle = true }
            }
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { gridWidth = $0 }
        .overlay(alignment: .topLeading) { draggedCard }
        .gesture(GarageHoldGesture { state, finger in
            switch state {
            case .began: pickUp(at: finger)
            case .changed: dragTo(finger)
            default: letGo(cancelled: state != .ended)
            }
        })
    }

    // MARK: - Reordering
    // Hold a car and move it to change the order; hold and let go for its Delete option.

    /// The car under the finger. The real card stays hidden in its spot until this lands there.
    @ViewBuilder private var draggedCard: some View {
        if let drag, let index = appState.vehicles.firstIndex(where: { $0.id == drag.id }) {
            let spot = spotOrigin(index)
            GarageVehicleCard(vehicle: appState.vehicles[index], index: index)
                .frame(width: spotWidth)
                .scaleEffect(drag.isLanding ? 1 : 1.04)
                .shadow(color: .black.opacity(drag.isLanding ? 0 : 0.16), radius: 16, y: 10)
                .offset(x: drag.isLanding ? spot.x : drag.origin.x, y: drag.isLanding ? spot.y : drag.origin.y)
                .transition(.identity)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
    }

    private static let spacing: CGFloat = 12
    private var spotWidth: CGFloat { max(0, (gridWidth - Self.spacing) / 2) }

    private func spotOrigin(_ index: Int) -> CGPoint {
        CGPoint(x: CGFloat(index % 2) * (spotWidth + Self.spacing),
                y: CGFloat(index / 2) * (GarageVehicleCard.height + Self.spacing))
    }

    /// The spot at a point in the grid, counting the empty ones around it.
    private func spot(at point: CGPoint) -> Int {
        let row = max(0, Int(point.y / (GarageVehicleCard.height + Self.spacing)))
        return row * 2 + (point.x > gridWidth / 2 ? 1 : 0)
    }

    private func gridPoint(_ finger: CGPoint) -> CGPoint {
        CGPoint(x: finger.x - 18, y: finger.y + scroll.offset - GarageScroll.gridTop)
    }

    private func pickUp(at finger: CGPoint) {
        let point = gridPoint(finger), index = spot(at: point)
        guard appState.vehicles.indices.contains(index) else { return }
        let origin = spotOrigin(index)
        drag = GarageDrag(id: appState.vehicles[index].id, start: finger, finger: finger,
                          grab: CGSize(width: point.x - origin.x, height: point.y - origin.y), origin: origin)
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
    }

    private func dragTo(_ finger: CGPoint) {
        guard let current = drag, !current.isLanding else { return }
        drag?.finger = finger
        if hypot(finger.x - current.start.x, finger.y - current.start.y) > 10 { drag?.isMoving = true }
        followFinger()
    }

    /// Keeps the card under the finger, and gives it the spot the finger is over.
    private func followFinger() {
        guard let current = drag, !current.isLanding else { return }
        let point = gridPoint(current.finger)
        drag?.origin = CGPoint(x: point.x - current.grab.width, y: point.y - current.grab.height)
        guard current.isMoving, !appState.vehicles.isEmpty else { return }
        move(current.id, to: appState.vehicles[min(spot(at: point), appState.vehicles.count - 1)].id)
    }

    private func letGo(cancelled: Bool) {
        guard let current = drag, !current.isLanding else { return }
        withAnimation(.spring(duration: 0.3)) {
            drag?.isLanding = true
            drag?.isMoving = false
        } completion: {
            if drag?.token == current.token { drag = nil }
        }
        if !current.isMoving, !cancelled { optionsId = current.id }
    }

    /// Scrolls while a car is held near the top or bottom, to reach rows that are off screen.
    private func scrollNearEdges() async {
        while !Task.isCancelled, let current = drag, current.isMoving {
            let bottom = scroll.height - 150 // the tab bar covers the last part
            let speed = current.finger.y < 50 ? -6.0 : current.finger.y > bottom ? 6.0 : 0
            let target = min(max(0, scroll.offset + speed), max(0, scroll.maxOffset))
            if speed != 0, target != scroll.offset { scrollPosition.scrollTo(y: target) }
            try? await Task.sleep(for: .milliseconds(16))
        }
    }

    private func move(_ id: UUID, to otherId: UUID) {
        guard id != otherId else { return }
        withAnimation(.spring(duration: 0.3)) { appState.moveVehicle(id, to: otherId) }
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
    }

    private var addVehicleBar: some View {
        Button { appState.showAddVehicle = true } label: {
            HStack(spacing: 11) {
                Image("garage-icon-plus")
                    .renderingMode(.template)
                    .foregroundStyle(Color.garageTitle)
                Text("Add vehicle")
                    .font(.quicksand(.semibold, size: 16))
                    .foregroundStyle(Color.garageMuted)
            }
            .frame(maxWidth: .infinity)
            .frame(height: 50)
            .background(Color.garageBay, in: RoundedRectangle(cornerRadius: 17))
        }
        .buttonStyle(ScaleButtonStyle())
    }

    // MARK: - Next services

    private var nextServices: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Next services")
                .font(.quicksand(.semibold, size: 16))
                .foregroundStyle(Color.garageMuted)
                .padding(.leading, 4)
                .accessibilityAddTraits(.isHeader)

            VStack(spacing: 0) {
                ForEach(Array(appState.vehicles.enumerated()), id: \.element.id) { index, vehicle in
                    GarageServiceRow(vehicle: vehicle, index: index)
                        .overlay(alignment: .top) {
                            if index > 0 {
                                Rectangle()
                                    .fill(Color.garageBay)
                                    .frame(height: 1)
                                    .padding(.horizontal, 15)
                            }
                        }
                }
            }
            .background(Color.garageCardFill, in: RoundedRectangle(cornerRadius: 23))
        }
        .padding(.horizontal, 18)
    }

    // MARK: - Empty State

    var garageEmptyState: some View {
        VStack(spacing: 16) {
            Spacer().frame(height: 24)

            Image("garage-icon-car")
                .renderingMode(.template)
                .resizable()
                .scaledToFit()
                .frame(width: 56, height: 56)
                .foregroundStyle(Color.garageInk.opacity(0.3))

            Text("No vehicles yet")
                .font(.quicksand(.bold, size: 20))
                .foregroundStyle(Color.garageInk)

            Text("Add your first car to get personalized maintenance tracking, service history, and more.")
                .font(.quicksand(.medium, size: 14))
                .foregroundStyle(Color.garageMuted)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 16)

            GaragePillButton(title: "Add Your Car") {
                appState.showAddVehicle = true
            }
            .padding(.top, 4)

            // Explore demo — opt-in only
            if !appState.isDemo {
                Button {
                    withAnimation(.spring(duration: 0.25)) {
                        appState.isDemo = true
                    }
                } label: {
                    HStack(spacing: 6) {
                        Image(icon: "eye.fill")
                            .font(.system(size: 12))
                        Text("Explore demo")
                            .font(.quicksand(.medium, size: 13))
                    }
                    .foregroundStyle(Color.garageMuted)
                }
                .buttonStyle(.plain)
            }

            Spacer().frame(height: 20)
        }
        .frame(maxWidth: .infinity)
    }
}

// MARK: – Reordering
private struct GarageDrag {
    let token = UUID()
    let id: UUID
    /// Where the finger went down and where it is now, on screen.
    let start: CGPoint
    var finger: CGPoint
    /// Where on the card it's held.
    let grab: CGSize
    /// The card's corner in the grid.
    var origin: CGPoint
    var isMoving = false
    var isLanding = false
}

/// How far the garage is scrolled. Not observed, so scrolling doesn't redraw the screen.
private final class GarageScroll {
    static let space = "garage"
    static let gridTop: CGFloat = 4
    var offset: CGFloat = 0
    var height: CGFloat = 0
    var maxOffset: CGFloat = 0
}

/// A hold that then follows the finger. A quick swipe still scrolls and a tap still opens the car.
private struct GarageHoldGesture: UIGestureRecognizerRepresentable {
    let onChange: (UIGestureRecognizer.State, CGPoint) -> Void

    func makeUIGestureRecognizer(context: Context) -> UILongPressGestureRecognizer {
        let hold = UILongPressGestureRecognizer()
        hold.minimumPressDuration = 0.35
        hold.delegate = context.coordinator
        return hold
    }

    func makeCoordinator(converter: CoordinateSpaceConverter) -> Coordinator { Coordinator() }

    /// The cards are buttons, which would otherwise keep the touch: they wait until it's not a hold.
    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        func gestureRecognizer(_ hold: UIGestureRecognizer, shouldBeRequiredToFailBy other: UIGestureRecognizer) -> Bool {
            !(other is UIPanGestureRecognizer)
        }
    }

    func handleUIGestureRecognizerAction(_ recognizer: UILongPressGestureRecognizer, context: Context) {
        onChange(recognizer.state, context.converter.location(in: .named(GarageScroll.space)))
    }
}

// MARK: – Pill button ("Add Your Car")
/// Tan pill with a dark outline and a hard, unblurred drop shadow.
private struct GaragePillButton: View {
    let title: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.quicksand(.medium, size: 16))
                .foregroundStyle(Color.garageInk)
                .frame(width: 276, height: 44)
                .background(Color.garageGradientEnd, in: Capsule())
                .overlay(Capsule().strokeBorder(Color.garageInk, lineWidth: 1))
                .background(Capsule().fill(Color.black).offset(x: 3, y: 4))
        }
        .buttonStyle(ScaleButtonStyle())
    }
}

/// The number each car has in the garage: "01", "02"…
private func bayNumber(_ index: Int) -> some View {
    Text(String(format: "%02d", index + 1))
        .font(.anonymousPro(.regular, size: 13))
        .tracking(0.3)
        .foregroundStyle(Color.garageInk)
}

// MARK: – Garage Vehicle Card
/// A car in its numbered parking bay, with its year, make, model and mileage below.
struct GarageVehicleCard: View {
    let vehicle: Vehicle
    var index: Int = 0

    static let height: CGFloat = 280
    static let cornerRadius: CGFloat = 26

    var body: some View {
        NavigationLink(value: vehicle) {
            VStack(spacing: 0) {
                GarageParkingBay(vehicle: vehicle, index: index)
                    .padding([.top, .horizontal], 8)
                details
                    .padding(.top, 4)
                    .padding(.horizontal, 15)
                    .padding(.bottom, 15)
            }
            .frame(height: Self.height)
            .background(Color.garageCardFill)
            .clipShape(RoundedRectangle(cornerRadius: Self.cornerRadius))
            .shadow(color: Color.black.opacity(0.06), radius: 10, x: 0, y: 10)
        }
        .buttonStyle(ScaleButtonStyle())
        .accessibilityLabel("\(String(vehicle.year)) \(vehicle.make) \(vehicle.model), \(vehicle.mileage.formatted()) miles")
    }

    private var details: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 0) {
                Text(String(vehicle.year))
                    .font(.anonymousPro(.regular, size: 15))
                    .tracking(3)
                    .frame(height: 21, alignment: .top)
                Text(vehicle.make)
                    .font(.quicksand(.medium, size: 16))
                    .tracking(0.8)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .frame(height: 21)
            }
            .padding(.trailing, 36) // clear of the arrow

            // Longer models ("Grand Cherokee") shrink to stay on one line.
            Text(vehicle.model)
                .font(.quicksand(.medium, size: 24))
                .tracking(1.2)
                .lineLimit(1)
                .minimumScaleFactor(0.5)
                .frame(height: 26)

            Spacer(minLength: 0)

            Text("\(vehicle.mileage.formatted()) mi")
                .font(.anonymousPro(.bold, size: 12))
                .foregroundStyle(Color.garageInk)
                .lineLimit(1)
        }
        .foregroundStyle(Color.garageCardText)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .overlay(alignment: .topTrailing) {
            Image("garage-icon-arrow")
                .renderingMode(.template)
                .frame(width: 30, height: 30)
                .overlay(Circle().strokeBorder(Color.garageInk, lineWidth: 1))
                .foregroundStyle(Color.garageInk)
        }
    }
}

// MARK: – Parking bay (striped wall, floor and the car from straight ahead)
private struct GarageParkingBay: View {
    let vehicle: Vehicle
    let index: Int

    /// Pictures are a square with the car 84% of its width and its tires 5% above the bottom edge,
    /// so at this size every car stands on the shadow and a tall truck still clears the number.
    private static let pictureSize: CGFloat = 146

    var body: some View {
        Color.garageBay
            .frame(height: 154)
            .overlay(alignment: .top) { wall }
            .overlay(alignment: .bottom) {
                Color.garageGradientTop.frame(height: 41)
            }
            .overlay(alignment: .top) {
                bayNumber(index)
                    .frame(width: 53, height: 21)
                    .background(Color.garageCardFill, in: RoundedRectangle(cornerRadius: 6))
                    .padding(.top, 12)
            }
            .overlay(alignment: .top) {
                Ellipse()
                    .fill(Color.garageInk.opacity(0.16))
                    .frame(height: 12)
                    .blur(radius: 2)
                    .padding(.horizontal, 11)
                    .padding(.top, 131)
            }
            .overlay(alignment: .top) {
                CarPhoto(vehicle: vehicle, angle: .illustration) {
                    Image("car-illustration")
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .opacity(0.5)
                        .frame(maxHeight: .infinity, alignment: .bottom)
                        .offset(y: 30) // the sketch has clear space below its wheels
                }
                .frame(width: Self.pictureSize, height: Self.pictureSize)
            }
            .clipShape(RoundedRectangle(cornerRadius: 20))
            .allowsHitTesting(false)
    }

    private var wall: some View {
        VStack(spacing: 13) {
            ForEach(0..<7, id: \.self) { _ in
                Color.garageCardFill.frame(height: 1)
            }
        }
        .padding(.top, 13)
    }
}

// MARK: – Open bay ("Add vehicle" tile)
private struct GarageOpenBay: View {
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 0) {
                Image("garage-icon-plus")
                    .renderingMode(.template)
                    .foregroundStyle(Color.garageTitle)
                    .frame(width: 49, height: 49)
                    .background(Color.garageBay, in: Circle())
                Text("Add vehicle")
                    .font(.quicksand(.semibold, size: 16))
                    .foregroundStyle(Color.garageMuted)
                    .padding(.top, 15)
                Text("Park another car")
                    .font(.anonymousPro(.regular, size: 13))
                    .tracking(0.3)
                    .foregroundStyle(Color.garageInk)
                    .padding(.top, 1)
            }
            .lineLimit(1)
            .minimumScaleFactor(0.8)
            .padding(.horizontal, 8)
            .frame(maxWidth: .infinity)
            .frame(height: GarageVehicleCard.height)
            .background(Color.garageGradientTop, in: shape)
            .overlay(shape.strokeBorder(Color.garageMuted, style: StrokeStyle(lineWidth: 1, dash: [6, 5])))
            .contentShape(shape)
        }
        .buttonStyle(ScaleButtonStyle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Add vehicle")
        .accessibilityAddTraits(.isButton)
    }

    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: GarageVehicleCard.cornerRadius) }
}

// MARK: – Next service row
/// The next thing one car needs. Opens the car's page.
private struct GarageServiceRow: View {
    @Environment(AppState.self) private var appState
    let vehicle: Vehicle
    let index: Int

    var body: some View {
        let next = GarageNextService(vehicle: vehicle, appState: appState)
        NavigationLink(value: vehicle) {
            HStack(spacing: 13) {
                bayNumber(index)
                    .frame(width: 37, height: 37)
                    .background(Color.garageBay, in: RoundedRectangle(cornerRadius: 12))

                VStack(alignment: .leading, spacing: 7) {
                    Text(next.title)
                        .font(.quicksand(.semibold, size: 16))
                        .foregroundStyle(Color.garageMuted)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                    Text(vehicle.model)
                        .font(.anonymousPro(.regular, size: 13))
                        .tracking(0.3)
                        .foregroundStyle(Color.garageInk)
                        .lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                if let due = next.due {
                    Text(due)
                        .font(.anonymousPro(.bold, size: 12))
                        .foregroundStyle(next.isOverdue ? Color.agDestructive : Color.garageInk)
                        .fixedSize()
                }
            }
            .padding(.leading, 15)
            .padding(.trailing, 19)
            .padding(.vertical, 12)
            .frame(minHeight: 72)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel([vehicle.model, next.title, next.due].compactMap { $0 }.joined(separator: ", "))
        .accessibilityAddTraits(.isButton)
    }
}

/// What a car needs next, from the same statuses as Home: the earliest mileage something is due,
/// then anything without a record, then why there's nothing to show.
private struct GarageNextService {
    let title: String
    var due: String?
    var isOverdue = false

    init(vehicle: Vehicle, appState: AppState) {
        let items = appState.maintenanceItems(for: vehicle.id)
        if let item = items.filter({ $0.dueMileage != nil }).min(by: { $0.dueMileage! < $1.dueMileage! }),
           let dueMileage = item.dueMileage {
            let left = dueMileage - vehicle.mileage
            let distance = "\(item.isEstimate == true ? "~" : "")\(abs(left).formatted()) mi"
            title = item.name
            due = left > 0 ? "In \(distance)" : left == 0 ? "Due now" : "\(distance) overdue"
            isOverdue = left < 0
        } else if let item = items.first(where: { $0.status == .noRecord }) {
            title = item.name
            due = "To check"
        } else {
            title = appState.statusWhenNothingIsDue(for: vehicle.id)
        }
    }
}

// MARK: – Maintenance Item Row
struct MaintenanceItemRow: View {
    let item: MaintenanceItem

    var statusColor: Color { Color.statusColor(item.status) }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(item.name)
                    .font(.quicksandScaled(.semibold, size: 14))
                    .foregroundStyle(Color.agForeground)
                Spacer()
                Text(item.status.rawValue)
                    .font(.quicksandScaled(.semibold, size: 11))
                    .foregroundStyle(statusColor)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 2)
                    .background(statusColor.opacity(0.1))
                    .clipShape(Capsule())
            }

            Text(item.description)
                .font(.quicksandScaled(.regular, size: 12))
                .foregroundStyle(Color.agMutedForeground)
                .lineLimit(1)

            HStack(spacing: 12) {
                if let dueDate = item.dueDate {
                    Label(dueDate.formatted(.dateTime.month(.abbreviated).day()), icon: "calendar")
                        .font(.quicksandScaled(.regular, size: 11))
                        .foregroundStyle(Color.agMutedForeground)
                }
                if let dueMileage = item.dueMileage {
                    Label("\(dueMileage.formatted()) mi", icon: "speedometer")
                        .font(.quicksandScaled(.regular, size: 11))
                        .foregroundStyle(Color.agMutedForeground)
                }
                Spacer()
                Text(item.estimatedCostDisplay)
                    .font(.quicksandScaled(.regular, size: 11))
                    .foregroundStyle(Color.agMutedForeground)
            }
        }
        .padding(16)
        .background(Color.agCard)
        .clipShape(RoundedRectangle(cornerRadius: 16))
        .overlay(
            RoundedRectangle(cornerRadius: 16)
                .strokeBorder(Color.agBorder, lineWidth: 1)
        )
    }
}

#Preview {
    NavigationStack {
        GarageView()
    }
    .environment(AppState())
}
