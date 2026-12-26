import Flutter
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
#if LUK_LYRICS_DIAGNOSTICS
  // Flutter 3.47.5 的父代理没有实现这个可选方法。场景断开仍走 FlutterSceneDelegate。
  override func application(_ application: UIApplication, didDiscardSceneSessions sessions: Set<UISceneSession>) {
    for session in sessions {
      LukLyricsTrace.record("scene.discard.session", scene: session)
    }
  }

#endif
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    if let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "LxSandboxPlugin") {
      LxSandboxPlugin.register(with: registrar)
    }
    if let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "LukSystemLyricsPlugin") {
      LukSystemLyricsPlugin.register(with: registrar)
    }
    if let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "LukFilesBridge") {
      LukFilesBridge.register(with: registrar)
    }
    if let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "LukMusicFavoritePlugin") {
      LukMusicFavoritePlugin.register(with: registrar)
    }
  }
}
