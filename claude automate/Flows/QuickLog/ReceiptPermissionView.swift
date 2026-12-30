import SwiftUI

/// Asked once, before the first receipt is sent anywhere. Settings can change it later.
struct ReceiptPermissionView: View {
    /// true to use OpenAI, false to keep receipts on the phone.
    let onChoice: (Bool) -> Void
    let onClose: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            ScanTitleBar(title: "Scan receipt", onClose: onClose)
                .padding(.horizontal, 20)

            ScrollView {
                VStack(spacing: 0) {
                    Image(icon: "doc.text.magnifyingglass")
                        .font(.system(size: 32))
                        .foregroundStyle(ScanStyle.green)
                        .frame(width: 72, height: 72)
                        .background(ScanStyle.green.opacity(0.1), in: Circle())
                        .accessibilityHidden(true)

                    VStack(spacing: 8) {
                        Text("Read receipts with OpenAI?")
                            .font(.quicksandScaled(.bold, size: 24))
                            .foregroundStyle(ScanStyle.ink)
                            .accessibilityAddTraits(.isHeader)
                        Text("It gets more of your receipt right than your iPhone can on its own.")
                            .font(.quicksandScaled(.medium, size: 15))
                            .foregroundStyle(ScanStyle.muted)
                    }
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 20)

                    VStack(alignment: .leading, spacing: 18) {
                        point("doc.text", "Every receipt you scan is sent to OpenAI. Receipts can show your name, address and VIN.")
                        point("clock", "OpenAI may keep them for up to 30 days to check for misuse. It says it doesn’t train on them. We don’t keep a copy on our server.")
                        point("gearshape", "You can change this anytime in Settings.")
                    }
                    .padding(18)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .scanCard()
                    .padding(.top, 28)
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 24)
            }
            .scrollBounceBehavior(.basedOnSize)

            VStack(spacing: 4) {
                ScanButton(title: "Allow") { onChoice(true) }
                Button { onChoice(false) } label: {
                    Text("Only on this iPhone")
                        .font(.quicksandScaled(.bold, size: 16))
                        .foregroundStyle(ScanStyle.green)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 16)
        }
    }

    private func point(_ icon: String, _ text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Image(icon: icon)
                .font(.system(size: 18))
                .foregroundStyle(ScanStyle.green)
                .frame(width: 24)
                .accessibilityHidden(true)
            Text(text)
                .font(.quicksandScaled(.medium, size: 15))
                .foregroundStyle(ScanStyle.ink)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}
