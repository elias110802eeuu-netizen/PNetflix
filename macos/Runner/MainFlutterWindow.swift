import Cocoa
import FlutterMacOS

class MainFlutterWindow: NSWindow {
  private var airPlay: AirPlay?

  override func awakeFromNib() {
    let flutterViewController = FlutterViewController()
    let windowFrame = self.frame
    self.contentViewController = flutterViewController
    self.setFrame(windowFrame, display: true)

    // Enforce a minimum window size so the layout never collapses on resize.
    // Matches the Windows runner's kMinWindowWidth/kMinWindowHeight.
    self.contentMinSize = NSSize(width: 360, height: 480)

    RegisterGeneratedPlugins(registry: flutterViewController)
    airPlay = AirPlay(messenger: flutterViewController.engine.binaryMessenger)

    super.awakeFromNib()
  }
}
