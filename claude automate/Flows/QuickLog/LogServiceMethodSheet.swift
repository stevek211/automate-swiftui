import PhotosUI
import SwiftUI

/// "Log a service": scan a receipt or enter the details by hand
/// (Figma: Log service · Choose method, node 299:537).
struct LogServiceMethodSheet: View {
    let onClose: () -> Void
    let onManual: () -> Void
    /// Called with the photo or PDF the user took or picked.
    let onReceipt: (PendingDocument) -> Void

    @State private var showSources = false
    @State private var showPhotoPicker = false
    @State private var showFileImporter = false
    @State private var showCamera = false
    @State private var photoItems: [PhotosPickerItem] = []
    @State private var isLoadingPhoto = false
    @State private var receiptError: String?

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
            .font(.quicksandScaled(.bold, size: 22))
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
            detail: "Take a photo or upload a receipt. We’ll fill in the details for you.",
            fill: Color(hex: "E5F2EC"),
            border: Color(hex: "E6E6E6"),
            isLoading: isLoadingPhoto
        ) { showSources = true }
        .disabled(isLoadingPhoto)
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
    let border: Color
    var isLoading = false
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
                    Text(title)
                        .font(.quicksandScaled(.bold, size: 18))
                        .foregroundStyle(Color.theme.ink)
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
            .background {
                shape.fill(fill)
                    .shadow(color: .black.opacity(0.25), radius: 2, y: 2)
            }
            .overlay(shape.strokeBorder(border, lineWidth: 1))
            .contentShape(shape)
        }
        .buttonStyle(ScaleButtonStyle())
    }
}
