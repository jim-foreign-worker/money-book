import Cocoa
import FlutterMacOS
import Vision

class MainFlutterWindow: NSWindow {
  override func awakeFromNib() {
    let flutterViewController = FlutterViewController()
    let windowFrame = self.frame
    self.contentViewController = flutterViewController
    self.setFrame(windowFrame, display: true)

    RegisterGeneratedPlugins(registry: flutterViewController)
    ReceiptOCR.register(with: flutterViewController.engine.binaryMessenger)

    super.awakeFromNib()
  }
}

/// 영수증 글자 인식(Vision, 기기 안에서만). Dart 쪽 ReceiptScanner 가 부른다.
/// 결과: [{text, left, top, right, bottom}] — 0~1, 위가 0인 좌표.
enum ReceiptOCR {
  static func register(with messenger: FlutterBinaryMessenger) {
    let channel = FlutterMethodChannel(name: "moneybook/ocr", binaryMessenger: messenger)
    channel.setMethodCallHandler { call, result in
      guard call.method == "recognize",
            let path = (call.arguments as? [String: Any])?["path"] as? String else {
        result(FlutterMethodNotImplemented)
        return
      }
      DispatchQueue.global(qos: .userInitiated).async {
        let output = recognize(path: path)
        DispatchQueue.main.async { result(output) }
      }
    }
  }

  private static func recognize(path: String) -> Any {
    guard let image = NSImage(contentsOfFile: path),
          let cgImage = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
      return FlutterError(code: "unreadableImage", message: nil, details: nil)
    }
    let request = VNRecognizeTextRequest()
    request.recognitionLevel = .accurate
    request.usesLanguageCorrection = true
    let wanted = ["ko-KR", "vi-VN", "en-US"]
    if let supported = try? request.supportedRecognitionLanguages() {
      let languages = wanted.filter { code in supported.contains { $0.hasPrefix(String(code.prefix(2))) } }
        .compactMap { code in supported.first { $0.hasPrefix(String(code.prefix(2))) } }
      if !languages.isEmpty { request.recognitionLanguages = languages }
    }
    do {
      try VNImageRequestHandler(cgImage: cgImage).perform([request])
    } catch {
      return FlutterError(code: "recognitionFailed", message: error.localizedDescription, details: nil)
    }
    return (request.results ?? []).compactMap { observation -> [String: Any]? in
      guard let text = observation.topCandidates(1).first?.string, !text.isEmpty else { return nil }
      let box = observation.boundingBox  // 왼쪽 아래 원점
      return ["text": text, "left": box.minX, "top": 1 - box.maxY, "right": box.maxX, "bottom": 1 - box.minY]
    }
  }
}
