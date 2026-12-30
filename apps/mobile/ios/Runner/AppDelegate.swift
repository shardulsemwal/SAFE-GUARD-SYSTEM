import Flutter
import UIKit
import AVFoundation
import CoreHaptics

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  private var alertPlayer: AVAudioPlayer?
  private var hapticEngine: CHHapticEngine?
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    let channel = FlutterMethodChannel(name: "safeguard/verification_feedback", binaryMessenger: engineBridge.applicationRegistrar.messenger())
    channel.setMethodCallHandler { [weak self] call, result in
      switch call.method {
      case "start":
        self?.startVerificationFeedback()
        result(nil)
      case "stop":
        self?.stopVerificationFeedback()
        result(nil)
      default:
        result(FlutterMethodNotImplemented)
      }
    }
    let queueChannel = FlutterMethodChannel(name: "safeguard/synthetic_queue", binaryMessenger: engineBridge.applicationRegistrar.messenger())
    queueChannel.setMethodCallHandler { call, result in
      guard call.method == "excludeFromBackup", let path = call.arguments as? String else {
        result(FlutterMethodNotImplemented)
        return
      }
      do {
        var url = URL(fileURLWithPath: path, isDirectory: true)
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try url.setResourceValues(values)
        result(nil)
      } catch {
        result(FlutterError(code: "STORAGE_UNAVAILABLE", message: "Unable to protect test queue", details: nil))
      }
    }
  }

  private func startVerificationFeedback() {
    stopVerificationFeedback()
    guard UIApplication.shared.applicationState == .active else { return }
    let key = FlutterDartProject.lookupKey(forAsset: "assets/verification_alert.wav")
    if let path = Bundle.main.path(forResource: key, ofType: nil) {
      do {
        try AVAudioSession.sharedInstance().setCategory(.ambient, mode: .default, options: [.mixWithOthers])
        try AVAudioSession.sharedInstance().setActive(true)
        let player = try AVAudioPlayer(contentsOf: URL(fileURLWithPath: path))
        player.numberOfLoops = -1
        player.prepareToPlay()
        player.play()
        alertPlayer = player
      } catch { alertPlayer = nil }
    }
    if CHHapticEngine.capabilitiesForHardware().supportsHaptics {
      do {
        let engine = try CHHapticEngine()
        try engine.start()
        let intensity = CHHapticEventParameter(parameterID: .hapticIntensity, value: 0.8)
        let sharpness = CHHapticEventParameter(parameterID: .hapticSharpness, value: 0.5)
        let event = CHHapticEvent(eventType: .hapticContinuous, parameters: [intensity, sharpness], relativeTime: 0, duration: 10)
        let pattern = try CHHapticPattern(events: [event], parameters: [])
        let player = try engine.makePlayer(with: pattern)
        try player.start(atTime: 0)
        hapticEngine = engine
      } catch { hapticEngine = nil }
    }
  }

  private func stopVerificationFeedback() {
    alertPlayer?.stop()
    alertPlayer = nil
    hapticEngine?.stop(completionHandler: nil)
    hapticEngine = nil
  }

  override func applicationWillResignActive(_ application: UIApplication) {
    stopVerificationFeedback()
    super.applicationWillResignActive(application)
  }
}
