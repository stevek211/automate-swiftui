// Copies photos without their metadata, with gray boxes over anyone in the background. Used by prepare.py.
import AppKit

struct Job: Decodable { let from: String; let to: String; let boxes: [[Double]] } // x, y, width, height from the top left

for job in try JSONDecoder().decode([Job].self, from: FileHandle.standardInput.readDataToEndOfFile()) {
    let photo = NSBitmapImageRep(data: try Data(contentsOf: URL(fileURLWithPath: job.from)))!.cgImage!
    let w = photo.width, h = photo.height
    let canvas = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                           space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
    canvas.draw(photo, in: CGRect(x: 0, y: 0, width: w, height: h))
    canvas.setFillColor(CGColor(gray: 0.5, alpha: 1))
    for b in job.boxes { canvas.fill(CGRect(x: b[0], y: Double(h) - b[1] - b[3], width: b[2], height: b[3])) }
    let jpeg = NSBitmapImageRep(cgImage: canvas.makeImage()!).representation(using: .jpeg, properties: [.compressionFactor: 0.9])!
    try jpeg.write(to: URL(fileURLWithPath: job.to))
}
