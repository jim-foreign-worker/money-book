import CoreGraphics
import Foundation
import ImageIO
import MoneyBookCore
import Vision

/// 영수증 사진 한 장을 읽은 결과. 입력 화면에 미리 채워 보여 주고, 저장은 사용자가 한다.
struct ReceiptScan: Identifiable {
    let id = UUID()
    /// 입력 화면에 보여 줄 작은 미리보기(JPEG).
    let thumbnail: Data?
    /// 거래에 첨부할 영수증 사진(줄인 JPEG).
    let photo: PhotoTools.Prepared?
    let lines: [String]
    let draft: ReceiptDraft
}

enum ReceiptScanError: LocalizedError {
    case unreadableImage

    var errorDescription: String? {
        switch self {
        case .unreadableImage: String(localized: "사진을 열 수 없습니다.")
        }
    }
}

/// 기기 안에서만 글자를 읽는다(Vision). 사진은 밖으로 보내지 않는다.
enum ReceiptScanner {
    static func scan(imageData: Data, today: LocalDay = LocalDay(Date())) async throws -> ReceiptScan {
        guard let image = loadImage(imageData, maxPixel: 3000) else { throw ReceiptScanError.unreadableImage }
        let lines = try await recognizeLines(in: image)
        let draft = ReceiptParser.parse(lines: lines, today: today)
        return ReceiptScan(thumbnail: thumbnail(imageData), photo: PhotoTools.prepare(imageData), lines: lines, draft: draft)
    }

    /// 사진 방향(EXIF)을 바로잡고 긴 변을 maxPixel 이하로 줄인다.
    static func loadImage(_ data: Data, maxPixel: Int) -> CGImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixel,
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
    }

    private static func thumbnail(_ data: Data) -> Data? {
        guard let image = loadImage(data, maxPixel: 600) else { return nil }
        let output = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(output, "public.jpeg" as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(destination, image, [kCGImageDestinationLossyCompressionQuality: 0.7] as CFDictionary)
        return CGImageDestinationFinalize(destination) ? output as Data : nil
    }

    /// 글자 조각을 같은 높이끼리 한 줄로 합친다("합계 ........ 14,000"이 한 줄이 되도록).
    static func recognizeLines(in image: CGImage) async throws -> [String] {
        var request = RecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = true
        let wanted = ["ko", "vi", "en"]
        let supported = request.supportedRecognitionLanguages
        let languages = wanted.compactMap { code in supported.first { $0.languageCode?.identifier == code } }
        if !languages.isEmpty { request.recognitionLanguages = languages }

        let observations = try await request.perform(on: image)
        let pieces: [(text: String, rect: CGRect)] = observations.compactMap { observation in
            guard let text = observation.topCandidates(1).first?.string, !text.isEmpty else { return nil }
            return (text, observation.boundingBox.cgRect)
        }
        return groupIntoLines(pieces)
    }

    /// Vision 좌표는 왼쪽 아래가 원점(0~1). 위에서 아래로, 같은 줄 안에서는 왼쪽부터.
    static func groupIntoLines(_ pieces: [(text: String, rect: CGRect)]) -> [String] {
        let sorted = pieces.sorted { $0.rect.midY > $1.rect.midY }
        var lines: [[(text: String, rect: CGRect)]] = []
        for piece in sorted {
            if let last = lines.last?.last,
               abs(last.rect.midY - piece.rect.midY) < min(last.rect.height, piece.rect.height) * 0.6 {
                lines[lines.count - 1].append(piece)
            } else {
                lines.append([piece])
            }
        }
        return lines.map { line in line.sorted { $0.rect.minX < $1.rect.minX }.map(\.text).joined(separator: " ") }
    }
}
