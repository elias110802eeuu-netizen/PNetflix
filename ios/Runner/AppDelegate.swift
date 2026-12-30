import Flutter
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  private var airPlay: AirPlay?

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)

    airPlay = AirPlay(messenger: engineBridge.applicationRegistrar.messenger())

    // An addon passed to someone. See lib/services/addon/addon_share.dart.
    let share = FlutterMethodChannel(
      name: "com.pnetflix.app/share",
      binaryMessenger: engineBridge.applicationRegistrar.messenger()
    )
    share.setMethodCallHandler { call, result in
      let window = UIApplication.shared.connectedScenes
        .compactMap { ($0 as? UIWindowScene)?.keyWindow }.first
      guard call.method == "text", let text = call.arguments as? String,
        var top = window?.rootViewController
      else {
        result(false)
        return
      }
      while let next = top.presentedViewController { top = next }
      let sheet = UIActivityViewController(activityItems: [text], applicationActivities: nil)
      // An iPad hangs the menu from a point on the screen.
      sheet.popoverPresentationController?.sourceView = top.view
      sheet.popoverPresentationController?.sourceRect = CGRect(
        x: top.view.bounds.midX, y: top.view.bounds.midY, width: 0, height: 0)
      top.present(sheet, animated: true)
      result(true)
    }

    // The player's brightness gesture. See lib/services/player/player_brightness.dart.
    let channel = FlutterMethodChannel(
      name: "com.pnetflix.app/brightness",
      binaryMessenger: engineBridge.applicationRegistrar.messenger()
    )
    channel.setMethodCallHandler { call, result in
      switch call.method {
      case "get":
        result(Double(UIScreen.main.brightness))
      case "set":
        if let value = call.arguments as? Double {
          UIScreen.main.brightness = CGFloat(value)
        }
        result(nil)
      default:
        result(FlutterMethodNotImplemented)
      }
    }
  }
}
