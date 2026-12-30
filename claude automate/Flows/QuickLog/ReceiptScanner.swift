import SwiftUI
import VisionKit

/// Apple's document scanner: finds the page's edges, straightens it, and takes several pages in a row.
struct ReceiptScanner: UIViewControllerRepresentable {
    /// The pages in order; empty when cancelled.
    let onFinish: ([UIImage]) -> Void
    @Environment(\.dismiss) private var dismiss

    static var isAvailable: Bool { VNDocumentCameraViewController.isSupported }

    func makeUIViewController(context: Context) -> VNDocumentCameraViewController {
        let scanner = VNDocumentCameraViewController()
        scanner.delegate = context.coordinator
        return scanner
    }

    func updateUIViewController(_ scanner: VNDocumentCameraViewController, context: Context) {}

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    final class Coordinator: NSObject, VNDocumentCameraViewControllerDelegate {
        let parent: ReceiptScanner
        init(_ parent: ReceiptScanner) { self.parent = parent }

        func documentCameraViewController(_ scanner: VNDocumentCameraViewController, didFinishWith scan: VNDocumentCameraScan) {
            finish((0..<min(scan.pageCount, ReceiptReader.maxPages)).map(scan.imageOfPage))
        }

        func documentCameraViewControllerDidCancel(_ scanner: VNDocumentCameraViewController) { finish([]) }

        func documentCameraViewController(_ scanner: VNDocumentCameraViewController, didFailWithError error: Error) { finish([]) }

        private func finish(_ pages: [UIImage]) {
            parent.dismiss()
            // Let the scanner finish closing before the next screen opens.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { self.parent.onFinish(pages) }
        }
    }
}
