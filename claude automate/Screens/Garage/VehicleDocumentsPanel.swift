import SwiftUI
import PDFKit
import PhotosUI
import QuickLook
import QuickLookThumbnailing
import UniformTypeIdentifiers

// MARK: - Documents panel (Maintenance → Documents, Figma 621:1568)

struct VehicleDocumentsPanel: View {
    @Environment(AppState.self) private var appState
    let vehicle: Vehicle

    /// nil = "All".
    @State private var filter: DocumentCategory?
    @State private var showSourcePicker = false
    @State private var showPhotoPicker = false
    @State private var showFileImporter = false
    @State private var showCamera = false
    @State private var photoItem: PhotosPickerItem?
    @State private var pending: PendingDocument?
    @State private var editing: VehicleDocument?
    @State private var previewURL: URL?
    @State private var confirmDelete: VehicleDocument?
    @State private var importError: String?

    private var allDocuments: [VehicleDocument] { appState.documents(for: vehicle.id) }

    private var shown: [VehicleDocument] {
        guard let filter else { return allDocuments }
        return allDocuments.filter { $0.category == filter }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            categoryChips

            if allDocuments.isEmpty {
                emptyState
            } else {
                documentList
            }
        }
        .tracksScreen("Documents")
        .confirmationDialog("Add a document", isPresented: $showSourcePicker, titleVisibility: .visible) {
            if UIImagePickerController.isSourceTypeAvailable(.camera) {
                Button("Take Photo") { showCamera = true }
            }
            Button("Choose from Photos") { showPhotoPicker = true }
            Button("Choose File") { showFileImporter = true }
        }
        .photosPicker(isPresented: $showPhotoPicker, selection: $photoItem, matching: .images)
        .onChange(of: photoItem) { _, item in
            guard let item else { return }
            photoItem = nil
            Task { await importPhoto(item) }
        }
        .fileImporter(isPresented: $showFileImporter, allowedContentTypes: [.pdf, .image]) { result in
            importFile(result)
        }
        .fullScreenCover(isPresented: $showCamera) {
            CameraCapture { image in
                if let image { pending = PendingDocument(image: image, category: filter) }
            }
            .ignoresSafeArea()
        }
        .sheet(item: $pending) { pending in
            DocumentDetailsSheet(mode: .new(pending), vehicle: vehicle)
        }
        .sheet(item: $editing) { document in
            DocumentDetailsSheet(mode: .edit(document), vehicle: vehicle)
        }
        .quickLookPreview($previewURL)
        .alert(
            "Delete this document?",
            isPresented: Binding(get: { confirmDelete != nil }, set: { if !$0 { confirmDelete = nil } }),
            presenting: confirmDelete
        ) { document in
            Button("Delete", role: .destructive) {
                withAnimation(.snappy) { appState.deleteDocument(document) }
            }
            Button("Cancel", role: .cancel) {}
        } message: { document in
            Text("“\(deleteName(document))” will be removed from this phone. This can’t be undone.")
        }
        .alert(
            "Couldn’t add that file",
            isPresented: Binding(get: { importError != nil }, set: { if !$0 { importError = nil } })
        ) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(importError ?? "")
        }
    }

    /// Receipts from the same shop share a name, so the date says which one this is.
    private func deleteName(_ document: VehicleDocument) -> String {
        guard let date = appState.serviceDate(for: document) else { return document.title }
        return "\(document.title) · \(date.formatted(date: .abbreviated, time: .omitted))"
    }

    // MARK: Category chips

    private var categoryChips: some View {
        FlowLayout(spacing: 8) {
            chip(icon: "doc-icon-all", label: "All", count: allDocuments.count, selected: filter == nil) {
                filter = nil
            }
            ForEach(DocumentCategory.allCases) { category in
                chip(
                    icon: category.iconName,
                    label: category.rawValue,
                    count: allDocuments.filter { $0.category == category }.count,
                    selected: filter == category
                ) {
                    filter = category
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func chip(
        icon: String, label: String, count: Int, selected: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button {
            withAnimation(.snappy(duration: 0.2)) { action() }
        } label: {
            HStack(spacing: 6) {
                Image(icon)
                    .renderingMode(.template)
                    .frame(width: 16, height: 16)
                Text(label)
                    .font(.quicksandScaled(.semibold, size: 13))
                Text("\(count)")
                    .font(.quicksandScaled(.semibold, size: 12))
                    .monospacedDigit()
            }
            .foregroundStyle(selected ? Color.vdSurface : Color.vdMuted)
            .padding(.horizontal, 13)
            .padding(.vertical, 8)
            .frame(minHeight: 40)
            .background(selected ? Color.vdAccent : Color.vdPage, in: RoundedRectangle(cornerRadius: 17))
            .overlay(
                RoundedRectangle(cornerRadius: 17)
                    .strokeBorder(selected ? Color.vdAccent : Color.vdBorder, lineWidth: 1)
            )
            .contentShape(RoundedRectangle(cornerRadius: 17))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(label), \(count)")
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    // MARK: Empty state

    private var emptyState: some View {
        Button { showSourcePicker = true } label: {
            VStack(spacing: 12) {
                uploadBadge
                VStack(spacing: 6) {
                    Text(filter?.emptyMessage ?? "No documents yet")
                        .font(.quicksandScaled(.semibold, size: 15))
                        .foregroundStyle(Color.vdInk)
                    Text("Snap a photo or upload a PDF. We’ll keep it safe and easy to find.")
                        .font(.quicksandScaled(.regular, size: 12))
                        .foregroundStyle(Color.vdMuted)
                        .multilineTextAlignment(.center)
                        .lineSpacing(3)
                        .frame(maxWidth: 200)
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.horizontal, 16.625)
            .padding(.vertical, 32.625)
            .background(Color.vdTrack.opacity(0.4), in: RoundedRectangle(cornerRadius: 17))
            .overlay(dashedBorder(cornerRadius: 17))
            .contentShape(RoundedRectangle(cornerRadius: 17))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(filter.map { "Upload a document to \($0.rawValue)" } ?? "Upload a document")
    }

    private var uploadBadge: some View {
        Image("doc-icon-upload")
            .renderingMode(.template)
            .foregroundStyle(Color.vdAccent)
            .frame(width: 20, height: 20)
            .frame(width: 48, height: 48)
            .background(Color.vdPage, in: Circle())
            .shadow(color: .black.opacity(0.05), radius: 0.5, x: 0, y: 1)
    }

    private func dashedBorder(cornerRadius: CGFloat) -> some View {
        RoundedRectangle(cornerRadius: cornerRadius)
            .strokeBorder(Color.vdBorder, style: StrokeStyle(lineWidth: 1, dash: [4, 3]))
    }

    // MARK: List

    private var documentList: some View {
        VStack(alignment: .leading, spacing: 12) {
            if shown.isEmpty, let filter {
                Text("\(filter.emptyMessage).")
                    .font(.quicksandScaled(.medium, size: 13))
                    .foregroundStyle(Color.vdMuted)
            }

            ForEach(shown) { document in
                DocumentRow(
                    document: document, serviceDate: appState.serviceDate(for: document),
                    fileURL: appState.fileURL(for: document)
                ) {
                    previewURL = appState.fileURL(for: document)
                    AnalyticsService.shared.track(.documentOpened(category: document.category.rawValue))
                }
                .contextMenu {
                    Button("Edit Details", icon: "pencil") { editing = document }
                    ShareLink(item: appState.fileURL(for: document)) {
                        Label("Share", icon: "square.and.arrow.up")
                    }
                    Button("Delete", icon: "trash", role: .destructive) { confirmDelete = document }
                }
            }

            addRow
        }
    }

    private var addRow: some View {
        Button { showSourcePicker = true } label: {
            HStack(spacing: 8) {
                Image("doc-icon-upload")
                    .renderingMode(.template)
                    .resizable()
                    .frame(width: 16, height: 16)
                Text(filter?.addLabel ?? "Add a document")
                    .font(.quicksandScaled(.semibold, size: 15))
            }
            .foregroundStyle(Color.vdAccent)
            .frame(maxWidth: .infinity)
            .frame(minHeight: 52)
            .background(Color.vdTrack.opacity(0.4), in: RoundedRectangle(cornerRadius: 17))
            .overlay(dashedBorder(cornerRadius: 17))
            .contentShape(RoundedRectangle(cornerRadius: 17))
        }
        .buttonStyle(.plain)
    }

    // MARK: Importing

    private func importPhoto(_ item: PhotosPickerItem) async {
        guard let data = try? await item.loadTransferable(type: Data.self),
              let image = UIImage(data: data) else {
            importError = "That photo couldn’t be loaded. Try another one."
            ErrorReporter.problem("A chosen photo couldn't be loaded", feature: .documents, details: ["from": "documents"])
            return
        }
        pending = PendingDocument(image: image, category: filter)
    }

    private func importFile(_ result: Result<URL, Error>) {
        guard case .success(let url) = result else { return }
        do {
            pending = try PendingDocument(fileURL: url, category: filter)
        } catch {
            importError = error.localizedDescription
        }
    }
}

// MARK: - Row

private struct DocumentRow: View {
    let document: VehicleDocument
    /// Receipts only. nil when it isn't known.
    let serviceDate: Date?
    let fileURL: URL
    let onOpen: () -> Void

    private var isReceipt: Bool { document.category == .receipts }

    private var dateText: String {
        let date = (serviceDate ?? document.addedAt).formatted(date: .abbreviated, time: .omitted)
        return serviceDate == nil ? "Added \(date)" : "Serviced \(date)"
    }

    var body: some View {
        Button(action: onOpen) {
            HStack(spacing: 12) {
                DocumentThumbnail(url: fileURL, kind: document.kind, category: document.category)
                    .frame(width: 44, height: 44)

                VStack(alignment: .leading, spacing: 5) {
                    Text(document.title)
                        .font(.quicksandScaled(.semibold, size: 16))
                        .foregroundStyle(Color.vdInk)
                        .lineLimit(isReceipt ? 2 : 1)
                    Text(dateText)
                        .font(.quicksandScaled(.medium, size: 13))
                        .foregroundStyle(Color.vdMuted)
                        // A receipt's date is never cut off, even at the largest text sizes.
                        .lineLimit(isReceipt ? nil : 1)
                }
                .multilineTextAlignment(.leading)
                // The card grows to fit a receipt's name when it wraps.
                .fixedSize(horizontal: false, vertical: true)

                Spacer(minLength: 0)

                Image("vehicle-icon-chevron")
                    .renderingMode(.template)
                    .foregroundStyle(Color.vdMuted)
                    .frame(width: 16, height: 16)
            }
            .padding(.horizontal, 17)
            .padding(.vertical, 16)
            .background(Color.vdSurface, in: RoundedRectangle(cornerRadius: 17))
            .overlay(RoundedRectangle(cornerRadius: 17).strokeBorder(Color.vdBorder, lineWidth: 1))
            .contentShape(RoundedRectangle(cornerRadius: 17))
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityHint("Opens the document")
    }
}

/// QuickLook thumbnail of the saved file, with a category icon while it loads.
struct DocumentThumbnail: View {
    let url: URL
    let kind: VehicleDocument.Kind
    let category: DocumentCategory
    @Environment(\.displayScale) private var scale
    @State private var image: UIImage?

    var body: some View {
        // The background color sets the size; the photo fills it as an overlay so a
        // wide image can't push the thumbnail past its frame.
        Color.vdSurface
            .overlay {
                if let image {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFill()
                } else {
                    Image(category.iconName)
                        .renderingMode(.template)
                        .foregroundStyle(Color.vdMuted)
                        .frame(width: 16, height: 16)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 12))
        .overlay(alignment: .bottomTrailing) {
            if kind == .pdf {
                Text("PDF")
                    .font(.quicksand(.bold, size: 11))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 4)
                    .padding(.vertical, 1)
                    .background(Color.vdAccent, in: RoundedRectangle(cornerRadius: 4))
                    .padding(3)
            }
        }
        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Color.vdBorder, lineWidth: 1))
        .task(id: url) {
            let request = QLThumbnailGenerator.Request(
                fileAt: url, size: CGSize(width: 44, height: 44), scale: scale, representationTypes: .thumbnail
            )
            image = try? await QLThumbnailGenerator.shared.generateBestRepresentation(for: request).uiImage
        }
    }
}

// MARK: - Pending upload

struct PendingDocument: Identifiable {
    let id = UUID()
    let data: Data
    let kind: VehicleDocument.Kind
    let preview: UIImage?
    let suggestedTitle: String?
    let category: DocumentCategory?
    /// The original file's name, such as "IMG_0482.jpg", when it's known.
    var fileName: String?

    init(data: Data, kind: VehicleDocument.Kind, suggestedTitle: String? = nil, category: DocumentCategory?) {
        self.data = data
        self.kind = kind
        self.preview = nil
        self.suggestedTitle = suggestedTitle
        self.category = category
    }

    /// Downscales big photos and stores them as JPEG.
    init(image: UIImage, suggestedTitle: String? = nil, category: DocumentCategory?) {
        let resized = image.resized(maxDimension: 2400)
        self.data = resized.jpegData(compressionQuality: 0.8) ?? Data()
        self.kind = .image
        self.preview = resized
        self.suggestedTitle = suggestedTitle
        self.category = category
    }

    /// Photos of one document, in order. Several are kept together as a PDF.
    init(pages: [UIImage], category: DocumentCategory?) {
        guard pages.count > 1 else {
            self.init(image: pages.first ?? UIImage(), category: category)
            return
        }
        let document = PDFDocument()
        for image in pages {
            guard let page = PDFPage(image: image.resized(maxDimension: 2400), options: [.compressionQuality: 0.8]) else { continue }
            document.insert(page, at: document.pageCount)
        }
        self.init(data: document.dataRepresentation() ?? Data(), kind: .pdf, category: category)
    }
}

extension PendingDocument {
    enum FileError: LocalizedError {
        case unreadable, unsupported

        var errorDescription: String? {
            switch self {
            case .unreadable: return "That file couldn’t be read."
            case .unsupported: return "Only photos and PDFs can be added."
            }
        }
    }

    /// Reads a photo or PDF picked from Files.
    init(fileURL url: URL, category: DocumentCategory?) throws {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }

        let data: Data
        do {
            data = try Data(contentsOf: url)
        } catch {
            ErrorReporter.report(error, "A chosen file couldn't be opened", feature: .documents)
            throw FileError.unreadable
        }
        let name = url.deletingPathExtension().lastPathComponent
        if UTType(filenameExtension: url.pathExtension)?.conforms(to: .pdf) == true {
            self.init(data: data, kind: .pdf, suggestedTitle: name, category: category)
        } else if let image = UIImage(data: data) {
            self.init(image: image, suggestedTitle: name, category: category)
        } else {
            throw FileError.unsupported
        }
        fileName = url.lastPathComponent
    }
}

private extension UIImage {
    /// Upright, and no bigger than this.
    func resized(maxDimension: CGFloat) -> UIImage {
        let longest = max(size.width, size.height)
        guard longest > maxDimension || imageOrientation != .up else { return self }
        let ratio = min(1, maxDimension / longest)
        let target = CGSize(width: size.width * ratio, height: size.height * ratio)
        let format = UIGraphicsImageRendererFormat.default()
        format.scale = 1
        return UIGraphicsImageRenderer(size: target, format: format).image { _ in
            draw(in: CGRect(origin: .zero, size: target))
        }
    }
}

// MARK: - Name + category sheet (new upload or edit)

struct DocumentDetailsSheet: View {
    enum Mode {
        case new(PendingDocument)
        case edit(VehicleDocument)
    }

    @Environment(AppState.self) private var appState
    @Environment(\.dismiss) private var dismiss
    let mode: Mode
    let vehicle: Vehicle

    @State private var title = ""
    @State private var category: DocumentCategory = .receipts
    @State private var serviceDate: Date?
    @State private var showDatePicker = false
    @FocusState private var nameFocused: Bool
    @State private var detent: PresentationDetent = .medium
    @State private var saveFailed = false

    private var isNew: Bool { if case .new = mode { return true } else { return false } }
    private var trimmedTitle: String { title.trimmingCharacters(in: .whitespacesAndNewlines) }

    /// A receipt saved with a logged service uses that service's date, so it isn't asked for here.
    private var asksServiceDate: Bool {
        guard category == .receipts else { return false }
        if case .edit(let document) = mode { return appState.serviceLog(forReceipt: document) == nil }
        return true
    }

    private var canSave: Bool {
        !trimmedTitle.isEmpty && !(isNew && asksServiceDate && serviceDate == nil)
    }

    var body: some View {
        FormSheetScaffold(
            eyebrow: isNew ? "Add document" : "Edit document",
            title: vehicle.displayName,
            canSave: canSave,
            onClose: { dismiss() },
            onSave: save
        ) {
            VStack(alignment: .leading, spacing: 20) {
                if case .new(let pending) = mode {
                    preview(pending)
                }

                FormSheetField(label: "Name *") {
                    FormSheetTextField(
                        placeholder: category == .receipts ? "e.g. QuickLube Express" : "e.g. Insurance card",
                        text: $title
                    )
                    .focused($nameFocused)
                }

                FormSheetField(label: "Category") {
                    FormSheetMenuField(selection: $category, options: DocumentCategory.allCases) { $0.rawValue }
                }

                if asksServiceDate { serviceDateField }

                if isNew {
                    FormSheetHint(text: "Stored on this phone only.")
                }
            }
        }
        .presentationDetents([.medium, .large], selection: $detent)
        .onAppear(perform: prefill)
        // Full height for the service date, which would otherwise be out of sight below.
        .onChange(of: asksServiceDate) { _, asks in
            if asks { detent = .large }
        }
        .alert("Couldn’t save the document", isPresented: $saveFailed) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("There may not be enough free space on this phone.")
        }
    }

    private var serviceDateField: some View {
        VStack(alignment: .leading, spacing: 12) {
            FormSheetField(label: isNew ? "Service date *" : "Service date") {
                Button {
                    nameFocused = false // the keyboard would cover the calendar
                    // The calendar opens on today, so today counts as picked until it's changed.
                    if serviceDate == nil { serviceDate = .now }
                    withAnimation(.snappy) { showDatePicker.toggle() }
                } label: {
                    Text(serviceDate?.formatted(date: .abbreviated, time: .omitted) ?? "Choose a date")
                        .font(.quicksand(.regular, size: 17))
                        .foregroundStyle(serviceDate == nil ? FormSheetStyle.labelColor : ServicePlanPalette.textPrimary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Service date, \(serviceDate?.formatted(date: .long, time: .omitted) ?? "not chosen")")
            }

            if showDatePicker {
                DatePicker("Service date", selection: Binding(
                    get: { serviceDate ?? .now },
                    set: { date in
                        serviceDate = date
                        withAnimation(.snappy) { showDatePicker = false }
                    }
                ), in: ...Date.now, displayedComponents: .date)
                .datePickerStyle(.graphical)
                .labelsHidden()
                .tint(ServicePlanPalette.teal)
            }
        }
    }

    @ViewBuilder
    private func preview(_ pending: PendingDocument) -> some View {
        Group {
            if let image = pending.preview {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
            } else {
                VStack(spacing: 6) {
                    Image(icon: "doc.richtext")
                        .font(.system(size: 28, weight: .light))
                    Text("PDF")
                        .font(.quicksand(.semibold, size: 12))
                }
                .foregroundStyle(Color.vdMuted)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Color.vdTrack)
            }
        }
        .frame(maxWidth: .infinity)
        .frame(height: 140)
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Color.vdBorder, lineWidth: 1))
        .accessibilityHidden(true)
    }

    private func prefill() {
        switch mode {
        case .new(let pending):
            category = pending.category ?? .receipts
            title = pending.suggestedTitle ?? ""
        case .edit(let document):
            category = document.category
            title = document.title
            serviceDate = document.serviceDate
        }
        if asksServiceDate { detent = .large }
    }

    private func save() {
        switch mode {
        case .new(let pending):
            let added = appState.addDocument(
                vehicleId: vehicle.id, title: trimmedTitle, category: category,
                kind: pending.kind, data: pending.data, serviceDate: category == .receipts ? serviceDate : nil
            )
            if added == nil { saveFailed = true; return }
        case .edit(var document):
            document.title = trimmedTitle
            document.category = category
            if asksServiceDate { document.serviceDate = serviceDate }
            appState.updateDocument(document)
        }
        dismiss()
    }
}

// MARK: - Camera

struct CameraCapture: UIViewControllerRepresentable {
    let onFinish: (UIImage?) -> Void
    @Environment(\.dismiss) private var dismiss

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let picker = UIImagePickerController()
        picker.sourceType = .camera
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ uiViewController: UIImagePickerController, context: Context) {}

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        let parent: CameraCapture
        init(_ parent: CameraCapture) { self.parent = parent }

        func imagePickerController(
            _ picker: UIImagePickerController,
            didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]
        ) {
            let image = info[.originalImage] as? UIImage
            parent.dismiss()
            // Let the camera finish closing before the details sheet opens.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { self.parent.onFinish(image) }
        }

        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) {
            parent.dismiss()
        }
    }
}
