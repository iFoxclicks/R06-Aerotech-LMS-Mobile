import Flutter
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate {
  private var secureChannel: FlutterMethodChannel?
  private var protectionOn = false
  private var coverView: UIView?

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    GeneratedPluginRegistrant.register(with: self)

    // iOS cannot block screenshots, but it can tell us when the screen is
    // being recorded / mirrored and when a screenshot was taken.
    if let controller = window?.rootViewController as? FlutterViewController {
      let channel = FlutterMethodChannel(
        name: "r06/secure_screen",
        binaryMessenger: controller.binaryMessenger
      )
      secureChannel = channel
      channel.setMethodCallHandler { [weak self] call, result in
        switch call.method {
        case "enable":
          self?.protectionOn = true
          self?.refreshCover()
          result(nil)
        case "disable":
          self?.protectionOn = false
          self?.refreshCover()
          result(nil)
        case "isCaptured":
          result(UIScreen.main.isCaptured)
        default:
          result(FlutterMethodNotImplemented)
        }
      }
    }

    NotificationCenter.default.addObserver(
      self,
      selector: #selector(capturedChanged),
      name: UIScreen.capturedDidChangeNotification,
      object: nil
    )
    NotificationCenter.default.addObserver(
      self,
      selector: #selector(screenshotTaken),
      name: UIApplication.userDidTakeScreenshotNotification,
      object: nil
    )

    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  @objc private func capturedChanged() {
    refreshCover()
    secureChannel?.invokeMethod("captureChanged", arguments: UIScreen.main.isCaptured)
  }

  @objc private func screenshotTaken() {
    if protectionOn {
      secureChannel?.invokeMethod("screenshotTaken", arguments: nil)
    }
  }

  // Black cover over the whole window while protected content is on screen
  // and the screen is being recorded / mirrored.
  private func refreshCover() {
    let shouldCover = protectionOn && UIScreen.main.isCaptured
    if shouldCover {
      guard coverView == nil, let w = window else { return }
      let v = UIView(frame: w.bounds)
      v.backgroundColor = .black
      v.autoresizingMask = [.flexibleWidth, .flexibleHeight]
      w.addSubview(v)
      coverView = v
    } else {
      coverView?.removeFromSuperview()
      coverView = nil
    }
  }
}
