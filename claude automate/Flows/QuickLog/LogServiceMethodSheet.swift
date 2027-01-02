import PhotosUI
import SwiftUI

/// "Log a service": scan a receipt or enter the details by hand
/// (Figma: Log service · Choose method, node 299:537).
struct LogServiceMethodSheet: View {
    let onClose: () -> Void
    let onManual: () -> Void
    /// Called with the photo or PDF the user took or picked.
    let onReceipt: (PendingDocument) -> Void

    @Environment(AppState.self) private var appState
    @State private var showPaywall = false
    /// What to do once the paywall has closed. nil if they just closed it.
    @State private var afterPaywall: AfterPaywall?
    @State private var showSources = false
    @State private var showPhotoPicker = false
    @State private var showFileImporter = false
    @State private var showCamera = false
    @State private var photoItems: [PhotosPickerItem] = []
    @State private var isLoadingPhoto = false
    @State private var receiptError: String?

    private enum AfterPaywall { case scan, manual }

    var body: some View {
        VStack(spacing: 0) {
            Capsule()
                .fill(Color(hex: "D1CEC7"))
                .frame(width: 40, height: 4)
                .padding(.top, 9)
                .accessibilityHidden(true)

            header
                .padding(.top, 16)

            VStack(spacing: 15) {
                scanCard
                manualCard
            }
            .padding(.top, 22)
        }
        .padding(.horizontal, 20)
        .padding(.bottom, 16)
        .photosPicker(
            isPresented: $showPhotoPicker, selection: $photoItems,
            maxSelectionCount: ReceiptReader.maxPages, selectionBehavior: .ordered, matching: .images
        )
        .onChange(of: photoItems) { _, items in
            guard !items.isEmpty else { return }
            photoItems = []
            Task { await loadPhotos(items) }
        }
        .fileImporter(isPresented: $showFileImporter, allowedContentTypes: [.pdf, .image]) { result in
            switch result {
            case .success(let url):
                do {
                    onReceipt(try PendingDocument(fileURL: url, category: .receipts))
                } catch {
                    receiptError = error.localizedDescription
                }
            case .failure(let error):
                receiptError = error.localizedDescription
                ErrorReporter.report(error, "A chosen file couldn't be opened", feature: .documents)
            }
        }
        .fullScreenCover(isPresented: $showCamera) {
            Group {
                if ReceiptScanner.isAvailable {
                    ReceiptScanner(onFinish: addPages)
                } else {
                    CameraCapture { addPages($0.map { [$0] } ?? []) }
                }
            }
            .ignoresSafeArea()
        }
        .alert(
            "Couldn’t add the receipt",
            isPresented: Binding(get: { receiptError != nil }, set: { if !$0 { receiptError = nil } })
        ) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(receiptError ?? "")
        }
    }

    private var header: some View {
        Text("Log a service")
            .font(.quicksandScaled(.medium, size: 20))
            .tracking(-0.45)
            .foregroundStyle(Color.theme.ink.opacity(0.9))
            .accessibilityAddTraits(.isHeader)
            .padding(.horizontal, 44) // clear the close button
            .frame(maxWidth: .infinity, minHeight: 36)
            .overlay(alignment: .trailing) {
                Button(action: onClose) {
                    Image(icon: "xmark")
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(Self.detailText)
                        .frame(width: 36, height: 36)
                        .background(Color.theme.surfaceAlt, in: Circle())
                        .contentShape(Rectangle().inset(by: -4))
                }
                .buttonStyle(ScaleButtonStyle())
                .accessibilityLabel("Close")
            }
    }

    private var scanCard: some View {
        MethodCard(
            icon: "camera.fill",
            iconColor: Color.theme.brand,
            iconFill: .agPrimary10,
            title: "Scan a receipt",
            detail: appState.freeScansLeft > 0
                ? "Take a photo or upload a receipt. We’ll fill in the details for you."
                : "Get unlimited receipt scans with Reevvv Plus.",
            fill: .agPrimary10,
            isLoading: isLoadingPhoto,
            freeScansLeft: appState.freeScansLeft
        ) {
            if appState.freeScansLeft > 0 { showSources = true } else { showPaywall = true }
        }
        .disabled(isLoadingPhoto)
        .fullScreenCover(isPresented: $showPaywall, onDismiss: {
            defer { afterPaywall = nil }
            switch afterPaywall {
            case .scan: showSources = true
            case .manual: onManual()
            case nil: break
            }
        }) {
            // Opened from a short sheet, a plain view is laid out under the status bar (see ReceiptScanFlow).
            NavigationStack {
                PaywallView(
                    reason: .noScansLeft,
                    onUnlock: { afterPaywall = .scan },
                    onEnterManually: { afterPaywall = .manual }
                )
                .toolbar(.hidden, for: .navigationBar)
            }
        }
        .confirmationDialog("Scan a receipt", isPresented: $showSources, titleVisibility: .visible) {
            if UIImagePickerController.isSourceTypeAvailable(.camera) {
                Button("Take Photo") { showCamera = true }
            }
            Button("Choose from Photos") { showPhotoPicker = true }
            Button("Choose File") { showFileImporter = true }
        }
    }

    private var manualCard: some View {
        MethodCard(
            icon: "pencil",
            iconColor: Self.detailText,
            iconFill: Color.theme.surfaceAlt,
            title: "Enter manually",
            detail: "Choose the services and enter the details yourself.",
            fill: Color.theme.card,
            border: Color.theme.border,
            action: onManual
        )
        .disabled(isLoadingPhoto)
    }

    private func addPages(_ pages: [UIImage]) {
        if !pages.isEmpty { onReceipt(PendingDocument(pages: pages, category: .receipts)) }
    }

    private func loadPhotos(_ items: [PhotosPickerItem]) async {
        isLoadingPhoto = true
        defer { isLoadingPhoto = false }
        var pages: [UIImage] = []
        var name: String?
        for item in items {
            // All or nothing: a visit with a page missing would be read wrong.
            guard let photo = try? await item.loadTransferable(type: PickedPhoto.self), let image = UIImage(data: photo.data) else {
                receiptError = items.count == 1 ? "That photo couldn’t be loaded. Try another one." : "One of those photos couldn’t be loaded. Try again."
                ErrorReporter.problem("A chosen photo couldn't be loaded", feature: .documents, details: ["from": "scanning a receipt"])
                return
            }
            pages.append(image)
            name = photo.name
        }
        var document = PendingDocument(pages: pages, category: .receipts)
        if pages.count == 1 { document.fileName = name }
        onReceipt(document)
    }

    fileprivate static let detailText = Color(hex: "47536A")
}

/// A photo from the library with its file name.
private struct PickedPhoto: Transferable {
    let data: Data
    /// nil when Photos gives a made-up name instead of one like "IMG_0482.HEIC".
    let name: String?

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(importedContentType: .image) { received in
            let name = received.file.lastPathComponent
            let isMadeUp = UUID(uuidString: String(name.prefix(36))) != nil
            return PickedPhoto(data: try Data(contentsOf: received.file), name: isMadeUp ? nil : name)
        }
    }
}

private struct MethodCard: View {
    let icon: String
    let iconColor: Color
    let iconFill: Color
    let title: String
    let detail: String
    let fill: Color
    var border: Color = .clear
    var isLoading = false
    /// Shown beside the title when set.
    var freeScansLeft: Int?
    let action: () -> Void

    private let shape = RoundedRectangle(cornerRadius: 18)

    var body: some View {
        Button(action: action) {
            HStack(spacing: 14) {
                Group {
                    if isLoading {
                        ProgressView()
                    } else {
                        Image(icon: icon)
                            .font(.system(size: 24))
                            .foregroundStyle(iconColor)
                    }
                }
                .frame(width: 52, height: 52)
                .background(iconFill, in: RoundedRectangle(cornerRadius: 12))

                VStack(alignment: .leading, spacing: 4) {
                    if let freeScansLeft {
                        ViewThatFits(in: .horizontal) {
                            HStack(spacing: 0) {
                                titleText
                                Spacer(minLength: 6)
                                FreeScansPill(left: freeScansLeft)
                            }
                            HStack(spacing: 0) { // narrow phones
                                titleText
                                Spacer(minLength: 6)
                                FreeScansPill(left: freeScansLeft, isCompact: true)
                            }
                            VStack(alignment: .leading, spacing: 4) { // large text
                                titleText
                                FreeScansPill(left: freeScansLeft, isCompact: true)
                            }
                        }
                    } else {
                        titleText
                    }
                    Text(detail)
                        .font(.quicksandScaled(.medium, size: 15))
                        .foregroundStyle(LogServiceMethodSheet.detailText)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.leading, 13)
            .padding(.trailing, 14)
            .padding(.vertical, 14)
            .frame(minHeight: 104)
            .background(fill, in: shape)
            .background(Color.theme.card, in: shape) // tinted fills sit on white, not the sheet color
            .overlay(shape.strokeBorder(border, lineWidth: 1))
            .contentShape(shape)
        }
        .buttonStyle(ScaleButtonStyle())
    }

    private var titleText: some View {
        Text(title)
            .font(.quicksandScaled(.semibold, size: 17))
            .tracking(-0.43)
            .foregroundStyle(Color.theme.ink)
    }
}

/// "3 free scans left": green, amber for the last one, gray when they're gone.
private struct FreeScansPill: View {
    let left: Int
    var isCompact = false

    var body: some View {
        Text(left == 0 ? "No free scans left" : "\(left) free scan\(left == 1 ? "" : "s") left")
            .font(.quicksandScaled(.bold, size: isCompact ? 12 : 13))
            .foregroundStyle(Color(hex: left == 0 ? "55585F" : left == 1 ? "87520B" : "216D63"))
            .lineLimit(1)
            .fixedSize() // never cut off; ViewThatFits moves it under the title instead
            .padding(.horizontal, isCompact ? 7 : 12)
            .frame(minWidth: isCompact ? nil : 138, minHeight: 25)
            .background(Color(hex: left == 0 ? "EEECE7" : left == 1 ? "FFF0D5" : "E4F2EE"), in: .capsule)
    }
}
