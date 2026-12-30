import AmplitudeSessionReplay
import SwiftUI

/// "Reading your receipt…", or what to do when it couldn't be read (Figma: Scanning receipt).
struct ReceiptReadingView: View {
    let document: PendingDocument
    let hasFailed: Bool
    let onCancel: () -> Void
    let onManual: () -> Void
    let onClose: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var page: UIImage?
    @State private var progress = 0.05
    @State private var lineIsLow = false

    var body: some View {
        VStack(spacing: 0) {
            ScanTitleBar(title: "Scan receipt", onClose: onClose)

            receipt
                .padding(.top, 24)

            Text(document.displayName)
                .font(.quicksandScaled(.bold, size: 15))
                .foregroundStyle(ScanStyle.muted)
                .lineLimit(1)
                .truncationMode(.middle)
                .padding(.top, 16)

            message
                .padding(.top, 32)
        }
        .padding(.horizontal, 20)
        .padding(.bottom, 16)
        .task {
            page = document.firstPage()
            withAnimation(.easeOut(duration: 9)) { progress = 0.92 }
            if !reduceMotion {
                withAnimation(.easeInOut(duration: 1.6).repeatForever(autoreverses: true)) { lineIsLow = true }
            }
        }
    }

    private var receipt: some View {
        document.table
            .overlay {
                if let page {
                    Image(uiImage: page)
                        .resizable()
                        .scaledToFit()
                        .clipShape(RoundedRectangle(cornerRadius: 3))
                        .shadow(color: .black.opacity(0.15), radius: 6, y: 4)
                        .padding(24)
                        .amp_setBlocked(true)
                }
            }
            .overlay {
                if !hasFailed {
                    GeometryReader { proxy in
                        Capsule()
                            .fill(ScanStyle.green)
                            .frame(height: 3)
                            .shadow(color: Color(hex: "1AB299").opacity(0.6), radius: 6)
                            .padding(.horizontal, 17)
                            .offset(y: proxy.size.height * (reduceMotion ? 0.48 : lineIsLow ? 0.9 : 0.1))
                    }
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 22))
            .frame(maxHeight: 459)
            .accessibilityElement()
            .accessibilityLabel("Your receipt")
    }

    @ViewBuilder
    private var message: some View {
        VStack(spacing: 8) {
            Text(hasFailed ? "We couldn’t read this" : "Reading your receipt…")
                .font(.quicksandScaled(.bold, size: 24))
                .foregroundStyle(ScanStyle.ink)
            Text(hasFailed
                 ? "Try a clearer photo, or enter the details yourself. We’ll keep this receipt with them."
                 : "Looking for services, mileage and costs.")
                .font(.quicksandScaled(.medium, size: 15))
                .foregroundStyle(ScanStyle.muted)
        }
        .multilineTextAlignment(.center)
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityElement(children: .combine)

        if hasFailed {
            VStack(spacing: 4) {
                ScanButton(title: "Enter manually", action: onManual)
                textButton("Try another receipt")
            }
            .padding(.top, 24)
        } else {
            Capsule()
                .fill(ScanStyle.track)
                .overlay(alignment: .leading) {
                    Capsule().fill(ScanStyle.green).frame(width: 254 * progress)
                }
                .frame(width: 254, height: 5)
                .padding(.top, 24)
                .accessibilityHidden(true)
            textButton("Cancel")
                .padding(.top, 24)
        }
    }

    private func textButton(_ title: String) -> some View {
        Button(action: onCancel) {
            Text(title)
                .font(.quicksandScaled(.bold, size: 16))
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .foregroundStyle(ScanStyle.green)
                .padding(.horizontal, 24)
                .frame(minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Shared pieces

struct ScanCloseButton: View {
    var fill = Color.clear
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(icon: "xmark")
                .font(.system(size: 16, weight: .medium))
                .foregroundStyle(ScanStyle.muted)
                .frame(width: 34, height: 34)
                .background(fill, in: Circle())
                .padding(5)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(-5)
        .accessibilityLabel("Close")
    }
}

struct ScanTitleBar: View {
    let title: String
    let onClose: () -> Void

    var body: some View {
        Text(title)
            .font(.quicksandScaled(.bold, size: 18))
            .foregroundStyle(ScanStyle.ink)
            .lineLimit(1)
            .truncationMode(.middle)
            .accessibilityAddTraits(.isHeader)
            .padding(.horizontal, 44)
            .frame(maxWidth: .infinity, minHeight: 44)
            .overlay(alignment: .trailing) { ScanCloseButton(action: onClose) }
    }
}

struct ScanButton: View {
    let title: String
    var fill = ScanStyle.green
    let action: () -> Void
    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.quicksandScaled(.bold, size: 17))
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity, minHeight: 54)
                .background(fill, in: RoundedRectangle(cornerRadius: 16))
                .opacity(isEnabled ? 1 : 0.4)
        }
        .buttonStyle(ScaleButtonStyle())
    }
}
