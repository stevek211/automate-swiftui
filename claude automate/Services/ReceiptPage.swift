import CoreGraphics
import CoreImage
import Foundation
import ImageIO
import PDFKit
import UniformTypeIdentifiers

/// Gets a picture of a receipt ready to be read.
nonisolated enum ReceiptPage {

    /// The pages to send to OpenAI, sized the way evals/receipt-tests/compare tested them.
    @concurrent static func jpegs(of source: ReceiptReader.Source) async -> [Data] {
        switch source {
        case .photos(let photos, let orientation):
            return photos.prefix(ReceiptReader.maxPages).compactMap { jpeg($0, orientation: orientation, longestSide: 2400) }
        case .pdf(let data):
            guard let document = PDFDocument(data: data) else { return [] }
            return (0..<min(document.pageCount, ReceiptReader.maxPages)).compactMap { index in
                document.page(at: index).flatMap(ReceiptReader.picture).flatMap { jpeg($0, longestSide: 2400) }
            }
        }
    }

    /// A fresh JPEG, upright. It carries no location, time or camera details from the original.
    static func jpeg(_ image: CGImage, orientation: CGImagePropertyOrientation = .up, longestSide: Double, quality: Double = 0.85) -> Data? {
        var picture = CIImage(cgImage: image).oriented(orientation)
        let scale = min(1, longestSide / max(picture.extent.width, picture.extent.height))
        if scale < 1 { picture = picture.applyingFilter("CILanczosScaleTransform", parameters: ["inputScale": scale]) }
        let data = NSMutableData()
        guard let small = CIContext().createCGImage(picture, from: picture.extent.integral, format: .RGBA8, colorSpace: CGColorSpace(name: CGColorSpace.sRGB)),
              let destination = CGImageDestinationCreateWithData(data, UTType.jpeg.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(destination, small, [kCGImageDestinationLossyCompressionQuality: quality] as CFDictionary)
        return CGImageDestinationFinalize(destination) ? data as Data : nil
    }
}
