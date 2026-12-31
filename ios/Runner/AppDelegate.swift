import Flutter
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
#if LUK_LYRICS_SCENE_DISCARD && LUK_G12_FIX
  override func applicationWillTerminate(_ application: UIApplication) {
    // Flutter 3.47.5 的父类在此为空，插件由稍后的系统通知转发。先同步交付终止信号。
    NotificationCenter.default.post(name: LukLyricsSceneDiscard.willTerminate, object: application)
  }
#endif

#if LUK_LYRICS_DIAGNOSTICS || LUK_LYRICS_SCENE_DISCARD
  // Flutter 3.47.5 的父代理没有实现这个可选方法。场景断开仍走 FlutterSceneDelegate。
  override func application(_ application: UIApplication, didDiscardSceneSessions sessions: Set<UISceneSession>) {
    for session in sessions {
#if LUK_LYRICS_DIAGNOSTICS
      LukLyricsTrace.record("scene.discard.session", scene: session)
#endif
#if LUK_LYRICS_SCENE_DISCARD
      let event = LukLyricsDiscardEvent(id: session.persistentIdentifier, role: session.role)
      NotificationCenter.default.post(name: LukLyricsDiscardEvent.notification, object: event)
#endif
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
