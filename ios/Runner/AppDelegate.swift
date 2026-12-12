import UIKit
import Flutter
import AVFoundation
import AudioToolbox
import GameController
import Photos

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  private let channelName = "com.kk.remote/platform"
  private var linkChannel: FlutterMethodChannel?
  private var initialLink: String?

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    if let launchUrl = launchOptions?[.url] as? URL {
      initialLink = launchUrl.absoluteString
    }
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  override func application(
    _ app: UIApplication,
    open url: URL,
    options: [UIApplication.OpenURLOptionsKey: Any] = [:]
  ) -> Bool {
    linkChannel?.invokeMethod("onDeepLink", arguments: url.absoluteString)
    return super.application(app, open: url, options: options)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)

    if let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "LiquidGlassTabBarPlugin") {
      registrar.register(
        LiquidTabBarFactory(messenger: registrar.messenger()),
        withId: "kk/liquid_tab_bar"
      )
    }

    let channel = FlutterMethodChannel(
      name: channelName,
      binaryMessenger: engineBridge.applicationRegistrar.messenger()
    )
    linkChannel = channel
    channel.setMethodCallHandler { [weak self] call, result in
      self?.handle(call: call, result: result)
    }
  }

  private func handle(call: FlutterMethodCall, result: @escaping FlutterResult) {
    switch call.method {
    case "isSupported":
      let args = call.arguments as? [String: Any]
      let feature = args?["feature"] as? String ?? ""
      switch feature {
      case "gamepad":
        result(true)
      case "backgroundAudio":
        // iOS 通过 Info.plist 的 audio 后台模式 + AVAudioSession 在后台保持双向语音。
        result(true)
      case "pip", "cast", "recording", "foreground":
        // 画中画与投屏需要接入底层视频渲染层后启用，此处保留完整调用路径。
        result(false)
      default:
        result(false)
      }
    case "enterPictureInPicture", "startCast", "startScreenRecording":
      result(false)
    case "exitPictureInPicture", "stopCast", "stopScreenRecording":
      result(nil)
    case "setPipAspect", "setPipAutoEnter":
      // iOS 不支持第三方悬浮视频窗，参数直接忽略。
      result(nil)
    case "configureBackgroundAudio":
      let args = call.arguments as? [String: Any]
      let enabled = args?["enabled"] as? Bool ?? false
      result(configureBackgroundAudio(enabled: enabled))
    case "listGamepads":
      let controllers = GCController.controllers()
      let list: [[String: Any]] = controllers.map { controller in
        let name = controller.vendorName ?? "MFi Controller"
        return [
          "id": controller.playerIndex.rawValue,
          "name": name,
          "descriptor": controller.productCategory,
          "type": "gamepad",
        ]
      }
      result(list)
    case "vibrate":
      AudioServicesPlaySystemSound(kSystemSoundID_Vibrate)
      result(true)
    case "setKeepScreenOn":
      let args = call.arguments as? [String: Any]
      UIApplication.shared.isIdleTimerDisabled = args?["enabled"] as? Bool ?? false
      result(true)
    case "startForegroundService", "stopForegroundService":
      result(false)
    case "canUseFullScreenIntent":
      // iOS 无全屏通知权限概念，始终允许本地通知提醒。
      result(true)
    case "saveImageToGallery":
      saveImageToGallery(call: call, result: result)
    case "getInitialLink":
      result(initialLink)
      initialLink = nil
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  /// 会话期间把音频会话切到「播放+录音」并允许后台运行，保证切后台后双向语音不中断。
  private func configureBackgroundAudio(enabled: Bool) -> Bool {
    let session = AVAudioSession.sharedInstance()
    do {
      if enabled {
        try session.setCategory(
          .playAndRecord,
          mode: .voiceChat,
          options: [.allowBluetooth, .defaultToSpeaker]
        )
        try session.setActive(true, options: [])
      } else {
        try session.setActive(false, options: [.notifyOthersOnDeactivation])
      }
      return true
    } catch {
      NSLog("KKRemote configureBackgroundAudio failed: \(error)")
      return false
    }
  }

  private func saveImageToGallery(call: FlutterMethodCall, result: @escaping FlutterResult) {
    guard
      let args = call.arguments as? [String: Any],
      let path = args["path"] as? String,
      let image = UIImage(contentsOfFile: path)
    else {
      result(false)
      return
    }
    PHPhotoLibrary.requestAuthorization(for: .addOnly) { status in
      guard status == .authorized || status == .limited else {
        DispatchQueue.main.async { result(false) }
        return
      }
      PHPhotoLibrary.shared().performChanges({
        PHAssetChangeRequest.creationRequestForAsset(from: image)
      }) { success, _ in
        DispatchQueue.main.async { result(success) }
      }
    }
  }
}
