import FlutterMacOS
import Sparkle

/// 홈페이지에서 받는 Mac 앱(DMG)의 자동 업데이트.
/// - 배포 스크립트(tool/mac_release.sh)가 Info.plist 에 SUFeedURL·SUPublicEDKey 를 넣은 빌드에서만 켠다.
///   그 키가 없는 빌드(개발·App Store 용)에서는 아무것도 하지 않는다.
/// - 새 버전 확인·알림·내려받기·설치·다시 실행은 Sparkle 이 한다(업데이트 파일은 EdDSA 서명을 확인한 뒤에만 설치).
public class MacUpdaterPlugin: NSObject, FlutterPlugin {
  private static var controller: SPUStandardUpdaterController?

  public static func register(with registrar: FlutterPluginRegistrar) {
    let channel = FlutterMethodChannel(name: "moneybook/updater", binaryMessenger: registrar.messenger)
    registrar.addMethodCallDelegate(MacUpdaterPlugin(), channel: channel)
    if controller == nil,
       Bundle.main.object(forInfoDictionaryKey: "SUFeedURL") != nil,
       Bundle.main.object(forInfoDictionaryKey: "SUPublicEDKey") != nil {
      controller = SPUStandardUpdaterController(startingUpdater: true, updaterDelegate: nil, userDriverDelegate: nil)
    }
  }

  public func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    switch call.method {
    case "enabled":
      result(Self.controller != nil)
    case "check":
      Self.controller?.checkForUpdates(nil)
      result(nil)
    default:
      result(FlutterMethodNotImplemented)
    }
  }
}
