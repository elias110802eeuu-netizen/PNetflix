import AVFoundation
import AVKit

#if os(iOS)
  import Flutter
  import UIKit
#else
  import Cocoa
  import FlutterMacOS
#endif

/// Plays a video on an AirPlay screen. Used from lib/services/cast/air_play.dart.
///
/// The film is loaded here first, the system's list of screens comes next, and
/// it only starts once one of them has taken the picture. Shared by the iPhone
/// and Mac apps.
final class AirPlay: NSObject, AVRoutePickerViewDelegate {
  private let channel: FlutterMethodChannel
  private var player: AVPlayer?
  private var picker: AVRoutePickerView?
  private var observations: [NSKeyValueObservation] = []
  private var timeObserver: Any?
  private var isStarted = false
  private var isWaiting = false
  private var isPresenting = false

  /// The screen the system was already on has been tried: it may be a
  /// loudspeaker, which takes the sound and never the picture.
  private var hasTriedCurrent = false

  init(messenger: FlutterBinaryMessenger) {
    channel = FlutterMethodChannel(
      name: "com.pnetflix.app/airplay", binaryMessenger: messenger)
    super.init()
    channel.setMethodCallHandler { [weak self] call, result in
      self?.handle(call, result) ?? result(nil)
    }
  }

  private func handle(_ call: FlutterMethodCall, _ result: FlutterResult) {
    switch call.method {
    case "start":
      guard let info = call.arguments as? [String: Any],
        let url = (info["url"] as? String).flatMap(URL.init(string:))
      else {
        return result(FlutterError(code: "url", message: nil, details: nil))
      }
      start(url, at: info["position"] as? Double ?? 0, title: info["title"] as? String)
    case "play": player?.play()
    case "pause": player?.pause()
    case "seek":
      player?.seek(to: time(call.arguments as? Double ?? 0))
    case "stop": stop()
    case "cancel": if player != nil, !isStarted { end("cancelled") }
    default: return result(FlutterMethodNotImplemented)
    }
    result(nil)
  }

  private func time(_ seconds: Double) -> CMTime {
    CMTime(seconds: seconds, preferredTimescale: 600)
  }

  private func start(_ url: URL, at position: Double, title: String?) {
    stop()
    #if os(iOS)
      // Puts screens before loudspeakers in the system's list.
      let session = AVAudioSession.sharedInstance()
      try? session.setCategory(.playback, mode: .moviePlayback, policy: .longFormVideo)
      try? session.setActive(true)
    #endif
    let item = AVPlayerItem(url: url)
    if let title = title {
      let name = AVMutableMetadataItem()
      name.identifier = .commonIdentifierTitle
      name.value = title as NSString
      name.extendedLanguageTag = "und"
      #if os(iOS)
        item.externalMetadata = [name]
      #endif
    }
    let player = AVPlayer(playerItem: item)
    player.allowsExternalPlayback = true
    #if os(iOS)
      player.usesExternalPlaybackWhileExternalScreenIsActive = true
    #endif
    self.player = player

    observations = [
      item.observe(\.status) { [weak self] item, _ in
        DispatchQueue.main.async {
          guard let self = self, self.player === player else { return }
          if item.status == .failed {
            self.fail(item.error?.localizedDescription ?? "AirPlay")
          } else if item.status == .readyToPlay, !self.isStarted, self.picker == nil {
            player.seek(to: self.time(position)) { _ in
              DispatchQueue.main.async { self.choose(player) }
            }
          }
        }
      },
      player.observe(\.isExternalPlaybackActive) { [weak self] player, _ in
        DispatchQueue.main.async {
          guard let self = self, self.player === player else { return }
          if player.isExternalPlaybackActive {
            self.began(player)
          } else if self.isStarted {
            self.end("ended")
          }
        }
      },
    ]
    NotificationCenter.default.addObserver(
      self, selector: #selector(reachedEnd),
      name: .AVPlayerItemDidPlayToEndTime, object: item)
    NotificationCenter.default.addObserver(
      self, selector: #selector(broke(_:)),
      name: .AVPlayerItemFailedToPlayToEndTime, object: item)
  }

  // MARK: The system's list

  private var isOnAirPlay: Bool {
    #if os(iOS)
      return AVAudioSession.sharedInstance().currentRoute.outputs
        .contains { $0.portType == .airPlay }
    #else
      return false
    #endif
  }

  private func choose(_ player: AVPlayer) {
    guard self.player === player, picker == nil else { return }
    if isOnAirPlay, !hasTriedCurrent {
      hasTriedCurrent = true
      return wait(for: player)
    }

    let picker = AVRoutePickerView(frame: CGRect(x: 0, y: 0, width: 44, height: 44))
    picker.delegate = self
    self.picker = picker
    #if os(iOS)
      picker.prioritizesVideoDevices = true
      // There to be pressed, not to be seen: the app has its own button.
      picker.alpha = 0.02
      picker.isUserInteractionEnabled = false
      let window = UIApplication.shared.connectedScenes
        .compactMap { ($0 as? UIWindowScene)?.windows.first { $0.isKeyWindow } }.first
      guard let window = window else { return fail("window") }
      window.addSubview(picker)
      picker.center = window.center
      picker.layoutIfNeeded()
      guard let button: UIButton = Self.find(in: picker) else { return fail("picker") }
      button.sendActions(for: .touchUpInside)
      DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in
        guard let self = self, self.picker === picker, !self.isPresenting else { return }
        // Pressed for the viewer, and nothing opened: theirs to press.
        picker.frame.size = CGSize(width: 88, height: 88)
        picker.center = window.center
        picker.backgroundColor = UIColor(white: 0.1, alpha: 0.95)
        picker.layer.cornerRadius = 20
        picker.tintColor = .white
        picker.alpha = 1
        picker.isUserInteractionEnabled = true
      }
    #else
      picker.player = player
      picker.alphaValue = 0.02
      guard let view = NSApp.mainWindow?.contentView else { return fail("window") }
      view.addSubview(picker)
      picker.setFrameOrigin(NSPoint(x: view.bounds.midX - 22, y: view.bounds.midY - 22))
      picker.layoutSubtreeIfNeeded()
      guard let button: NSButton = Self.find(in: picker) else { return fail("picker") }
      button.performClick(nil)
    #endif
  }

  #if os(iOS)
    private static func find<T: UIView>(in view: UIView) -> T? {
      for child in view.subviews {
        if let found = child as? T ?? find(in: child) { return found }
      }
      return nil
    }
  #else
    private static func find<T: NSView>(in view: NSView) -> T? {
      for child in view.subviews {
        if let found = child as? T ?? find(in: child) { return found }
      }
      return nil
    }
  #endif

  func routePickerViewWillBeginPresentingRoutes(_ routePickerView: AVRoutePickerView) {
    isPresenting = true
  }

  func routePickerViewDidEndPresentingRoutes(_ routePickerView: AVRoutePickerView) {
    guard let player = player, !isStarted else { return }
    wait(for: player)
  }

  /// The choice takes a moment to reach the screen. Silent meanwhile, or the
  /// film would be heard here when nothing was chosen.
  private func wait(for player: AVPlayer, checks: Int = 0) {
    if checks == 0 {
      if isWaiting { return }
      isWaiting = true
      player.isMuted = true
      player.play()
    }
    guard self.player === player, !isStarted, isWaiting else { return }
    if player.isExternalPlaybackActive { return began(player) }
    #if os(iOS)
      // Five seconds: a television that was asleep takes some to answer.
      let isOver = checks >= 40 || (checks >= 20 && !isOnAirPlay)
    #else
      let isOver = checks >= 40
    #endif
    if isOver {
      // It was on a loudspeaker from before: the list has not been shown yet.
      if picker == nil {
        isWaiting = false
        player.pause()
        return choose(player)
      }
      // Something was chosen, and it takes no picture.
      return isOnAirPlay ? fail("AirPlay: no picture") : end("cancelled")
    }
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { [weak self] in
      self?.wait(for: player, checks: checks + 1)
    }
  }

  // MARK: On the screen

  private func began(_ player: AVPlayer) {
    guard !isStarted else { return }
    isStarted = true
    // It may have been left in sight for the viewer to press.
    picker?.removeFromSuperview()
    picker = nil
    player.isMuted = false
    player.play()
    timeObserver = player.addPeriodicTimeObserver(
      forInterval: time(0.5), queue: .main
    ) { [weak self] _ in self?.report() }
    report()
  }

  private func report() {
    guard let player = player, isStarted else { return }
    func seconds(_ t: CMTime?) -> Double {
      guard let s = t?.seconds, s.isFinite else { return 0 }
      return s
    }
    var info: [String: Any] = [
      "position": seconds(player.currentTime()),
      "duration": seconds(player.currentItem?.duration),
      "isPlaying": player.timeControlStatus != .paused,
    ]
    #if os(iOS)
      if let output = AVAudioSession.sharedInstance().currentRoute.outputs
        .first(where: { $0.portType == .airPlay })
      {
        info["receiver"] = output.portName
      }
    #endif
    channel.invokeMethod("progress", arguments: info)
  }

  @objc private func reachedEnd() { end("ended") }

  /// A piece that does not arrive, or that cannot be played. Said with its
  /// family and number: the description may carry the film's address.
  @objc private func broke(_ note: Notification) {
    let error = note.userInfo?[AVPlayerItemFailedToPlayToEndTimeErrorKey] as? NSError
    DispatchQueue.main.async { [weak self] in
      guard let self = self, self.player != nil else { return }
      self.fail(error.map { "\($0.domain) \($0.code)" } ?? "AirPlay")
    }
  }

  private func fail(_ reason: String) {
    stop()
    channel.invokeMethod("failed", arguments: ["reason": reason])
  }

  private func end(_ event: String) {
    stop()
    channel.invokeMethod(event, arguments: nil)
  }

  private func stop() {
    guard let player = player else { return }
    self.player = nil
    observations = []
    if let observer = timeObserver { player.removeTimeObserver(observer) }
    timeObserver = nil
    NotificationCenter.default.removeObserver(
      self, name: .AVPlayerItemDidPlayToEndTime, object: nil)
    NotificationCenter.default.removeObserver(
      self, name: .AVPlayerItemFailedToPlayToEndTime, object: nil)
    player.pause()
    player.replaceCurrentItem(with: nil)
    picker?.removeFromSuperview()
    picker = nil
    isStarted = false
    isWaiting = false
    isPresenting = false
    hasTriedCurrent = false
    #if os(iOS)
      try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .moviePlayback)
    #endif
  }
}
