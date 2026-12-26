import SwiftUI

/// A small square picture of the car, or a car symbol if there isn't one.
struct VehicleImageView: View {
    let vehicle: Vehicle
    var size: CGFloat = 56

    var body: some View {
        CarPhoto(vehicle: vehicle) { fallbackIcon }
            .frame(width: size, height: size)
            .accessibilityHidden(true) // always next to the car's name
    }

    private var fallbackIcon: some View {
        ZStack {
            RoundedRectangle(cornerRadius: size > 48 ? 14 : 10)
                .fill(Color.agPrimary10)
                .frame(width: size, height: size)
            Image(systemName: "car.fill")
                .font(.system(size: size * 0.38))
                .foregroundStyle(Color.agPrimary)
        }
    }
}

#Preview {
    VStack(spacing: 16) {
        VehicleImageView(
            vehicle: Vehicle(
                id: UUID(), year: 2021, make: "Toyota", model: "Camry",
                trim: nil, mileage: 30000, color: "White", vin: nil,
                healthScore: 90, lastService: nil, nextService: nil,
                maintenanceCurrent: 0, maintenanceTotal: 0,
                usage: [], conditions: [], annualMileage: nil
            ),
            size: 64
        )
        VehicleImageView(
            vehicle: Vehicle(
                id: UUID(), year: 2019, make: "Honda", model: "CR-V",
                trim: "EX-L", mileage: 47000, color: "Black", vin: nil,
                healthScore: 85, lastService: nil, nextService: nil,
                maintenanceCurrent: 0, maintenanceTotal: 0,
                usage: [], conditions: [], annualMileage: nil
            ),
            size: 48
        )
    }
    .padding()
}
