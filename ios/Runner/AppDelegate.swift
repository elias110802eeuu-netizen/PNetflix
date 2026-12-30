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
