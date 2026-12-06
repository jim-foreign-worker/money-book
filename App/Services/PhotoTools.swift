import CoreGraphics
import Foundation
import ImageIO

/// 첨부 사진 준비: 방향을 바로잡고 줄여서 JPEG으로 저장한다(원본 그대로 두면 iCloud 용량을 많이 쓴다).
enum PhotoTools {
    static let fullPixel = 2048
    static let thumbnailPixel = 300

    struct Prepared: Sendable {
        let full: Data
        let thumbnail: Data
    }

    static func prepare(_ data: Data) -> Prepared? {
        guard let full = jpeg(data, maxPixel: fullPixel, quality: 0.8),
              let thumbnail = jpeg(data, maxPixel: thumbnailPixel, quality: 0.7) else { return nil }
        return Prepared(full: full, thumbnail: thumbnail)
    }

    static func jpeg(_ data: Data, maxPixel: Int, quality: Double) -> Data? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixel,
        ]
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }
        let output = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(output, "public.jpeg" as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(destination, image, [kCGImageDestinationLossyCompressionQuality: quality] as CFDictionary)
        return CGImageDestinationFinalize(destination) ? output as Data : nil
    }
}
