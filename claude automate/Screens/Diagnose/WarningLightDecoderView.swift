import SwiftUI

struct WarningLightDecoderView: View {
    @Environment(AppState.self) private var appState
    @State private var searchText = ""
    @State private var selectedLight: DiagnosticLight?

    var filteredLights: [DiagnosticLight] {
        if searchText.isEmpty { return appState.diagnosticLights }
        return appState.diagnosticLights.filter {
            $0.name.localizedCaseInsensitiveContains(searchText)
        }
    }

    var groupedLights: [(String, [DiagnosticLight])] {
        let grouped = Dictionary(grouping: filteredLights, by: { $0.category.rawValue })
        return grouped.sorted { $0.key < $1.key }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: AGSpacing.xl) {
                ForEach(groupedLights, id: \.0) { category, lights in
                    VStack(alignment: .leading, spacing: AGSpacing.md) {
                        Text(category)
                            .font(.quicksandScaled(.semibold, size: 18))
                            .foregroundStyle(Color.agForeground)

                        LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())], spacing: AGSpacing.md) {
                            ForEach(lights) { light in
                                Button {
                                    selectedLight = light
                                } label: {
                                    VStack(spacing: AGSpacing.sm) {
                                        Image(systemName: light.iconName)
                                            .font(.system(size: 24))
                                            .foregroundStyle(Color.severityColor(light.severity))
                                            .frame(width: 48, height: 48)
                                            .background(Color.severityColor(light.severity).opacity(0.1))
                                            .clipShape(Circle())

                                        Text(light.name)
                                            .font(.quicksandScaled(.medium, size: 12))
                                            .foregroundStyle(Color.agForeground)
                                            .multilineTextAlignment(.center)
                                            .lineLimit(2)
                                    }
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, AGSpacing.sm)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }
            }
            .padding(AGSpacing.screenPadding)
        }
        .appBackground()
        .navigationTitle("Warning Lights")
        .navigationBarTitleDisplayMode(.inline)
        .standardBackButton()
        .tracksScreen("Warning Lights")
        .searchable(text: $searchText, prompt: "Search warning lights")
        .sheet(item: $selectedLight) { light in
            DiagnosticLightDetailView(light: light)
                .tracksView(.warningLightViewed(name: light.name))
        }
    }
}

struct DiagnosticLightDetailView: View {
    let light: DiagnosticLight
    @Environment(\.dismiss) private var dismiss
    @State private var wontStartSymptom: WontStartSymptom?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: AGSpacing.xl) {
                    // Header
                    HStack(spacing: AGSpacing.lg) {
                        Image(systemName: light.iconName)
                            .font(.system(size: 36))
                            .foregroundStyle(Color.severityColor(light.severity))
                            .frame(width: 64, height: 64)
                            .background(Color.severityColor(light.severity).opacity(0.1))
                            .clipShape(Circle())

                        VStack(alignment: .leading, spacing: AGSpacing.xs) {
                            Text(light.name)
                                .font(.quicksandScaled(.semibold, size: 20))
                                .foregroundStyle(Color.agForeground)
                            StatusPill(text: light.severity.rawValue, color: Color.severityColor(light.severity))
                        }
                    }

                    // Description
                    VStack(alignment: .leading, spacing: AGSpacing.sm) {
                        Text("What it means")
                            .font(.quicksandScaled(.semibold, size: 16))
                        Text(light.description)
                            .font(.quicksandScaled(.regular, size: 15))
                            .foregroundStyle(Color.agMutedForeground)
                    }

                    // Action
                    VStack(alignment: .leading, spacing: AGSpacing.sm) {
                        Text("What to do")
                            .font(.quicksandScaled(.semibold, size: 16))
                        Text(light.action)
                            .font(.quicksandScaled(.regular, size: 15))
                            .foregroundStyle(Color.agMutedForeground)
                    }

                    if light.name == "Battery / Charging", let guide = WontStartGuide.shared,
                       let symptom = guide.symptom(id: "battery_light") {
                        Button("What should I do?") {
                            AnalyticsService.shared.track(.wontStartSymptomSelected(symptomId: symptom.id))
                            wontStartSymptom = symptom
                        }
                        .buttonStyle(PrimaryButtonStyle())
                        .navigationDestination(item: $wontStartSymptom) { WontStartResultView(guide: guide, symptom: $0) }
                    }

                    // Estimated cost
                    HStack {
                        Text("Estimated Cost")
                            .font(.quicksandScaled(.semibold, size: 16))
                        Spacer()
                        Text(light.estimatedCost)
                            .font(.quicksandScaled(.semibold, size: 18))
                            .foregroundStyle(Color.agPrimary)
                    }
                    .cardStyle()

                    // Common causes
                    VStack(alignment: .leading, spacing: AGSpacing.md) {
                        Text("Common Causes")
                            .font(.quicksandScaled(.semibold, size: 16))
                        ForEach(light.causes, id: \.self) { cause in
                            HStack(spacing: AGSpacing.md) {
                                Image(systemName: "circle.fill")
                                    .font(.system(size: 6))
                                    .foregroundStyle(Color.agMutedForeground)
                                Text(cause)
                                    .font(.quicksandScaled(.regular, size: 15))
                                    .foregroundStyle(Color.agForeground)
                            }
                        }
                    }
                }
                .padding(AGSpacing.screenPadding)
            }
            .appBackground()
            .navigationTitle(light.name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }
                }
            }
            .learnDestinations()
        }
    }
}

struct StatusPill: View {
    let text: String
    let color: Color

    var body: some View {
        Text(text)
            .font(.quicksandScaled(.regular, size: 11))
            .foregroundStyle(color)
            .padding(.horizontal, AGSpacing.sm)
            .padding(.vertical, AGSpacing.xs)
            .background(color.opacity(0.1))
            .clipShape(Capsule())
    }
}

#Preview {
    NavigationStack {
        WarningLightDecoderView()
    }
    .environment(AppState())
}
