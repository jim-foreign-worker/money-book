import CoreSpotlight
import Flutter
import UIKit
import UniformTypeIdentifiers
import UserNotifications
import Vision

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    // 앱을 보고 있을 때도 결제 계좌 잔액 부족 알림이 뜨게(flutter_local_notifications).
    UNUserNotificationCenter.current().delegate = self as? UNUserNotificationCenterDelegate
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    if let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "ReceiptOCR") {
      ReceiptOCR.register(with: registrar.messenger())
    }
    if let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "AppSearchIndex") {
      AppSearchIndex.register(with: registrar.messenger())
    }
  }
}

/// 영수증 글자 인식(Vision, 기기 안에서만). iOS 용 ML Kit 은 한국어를 못 읽어서 Mac 과 같이 Vision 을 쓴다.
/// Dart 쪽 ReceiptScanner 가 부른다. 결과: [{text, left, top, right, bottom}] — 0~1, 위가 0인 좌표.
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
    // Dart 쪽에서 방향을 바로잡아 저장한 사진이라 cgImage 를 그대로 읽는다.
    guard let cgImage = UIImage(contentsOfFile: path)?.cgImage else {
      return FlutterError(code: "unreadableImage", message: nil, details: nil)
    }
    let request = VNRecognizeTextRequest()
    request.recognitionLevel = .accurate
    request.usesLanguageCorrection = true
    let wanted = ["ko-KR", "vi-VN", "en-US"]
    if let supported = try? request.supportedRecognitionLanguages() {
      let languages = wanted.compactMap { code in supported.first { $0.hasPrefix(String(code.prefix(2))) } }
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

/// 기기 검색(Spotlight)에 앱을 찾는 말(가계부·용돈기입장 등)을 등록한다. Dart 쪽 AppSearch 가 부른다.
/// 누르면 앱이 열릴 뿐이고, 거래 같은 개인 기록은 넣지 않는다. 같은 id 라 다시 등록하면 바뀐다.
enum AppSearchIndex {
  static func register(with messenger: FlutterBinaryMessenger) {
    FlutterMethodChannel(name: "moneybook/search", binaryMessenger: messenger).setMethodCallHandler { call, result in
      guard call.method == "register",
            let keywords = (call.arguments as? [String: Any])?["keywords"] as? [String] else {
        result(FlutterMethodNotImplemented)
        return
      }
      index(keywords: keywords) { error in
        DispatchQueue.main.async {
          result(error.map { FlutterError(code: "indexFailed", message: $0.localizedDescription, details: nil) })
        }
      }
    }
  }

  static func index(keywords: [String], done: @escaping (Error?) -> Void) {
    guard CSSearchableIndex.isIndexingAvailable() else { return done(nil) }
    let info = CSSearchableItemAttributeSet(contentType: .content)
    info.title = Bundle.main.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String
    info.contentDescription = keywords.joined(separator: " · ")
    info.keywords = keywords
    let item = CSSearchableItem(uniqueIdentifier: "app", domainIdentifier: "app", attributeSet: info)
    item.expirationDate = .distantFuture  // 정하지 않으면 한 달 뒤 사라진다
    CSSearchableIndex.default().indexSearchableItems([item], completionHandler: done)
  }
}
