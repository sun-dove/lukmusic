import ActivityKit
import AVKit
import Flutter
import WidgetKit

struct LukLyricsPublication {
  typealias Content = LukLyricsActivity.ContentState
  private(set) var committed: Content?
  private var pending: Content?
  private var pendingUntil: Date?
  private var generation = 0
  private var deadline: Date?
  private var retryAfter: Date?

  mutating func request(_ next: Content, force: Bool = false) -> Int? {
    guard force || next != (pending ?? committed) else { return nil }
    generation += 1
    pending = next
    return generation
  }

  mutating func request(_ next: Content, staleDate: Date?, reported: Content, reportedDate: Date?,
                        now: Date, force: Bool = false) -> Int? {
    // 定位或变速可能只改变换句时间。忽略普通采样抖动，避免每次计时都更新活动。
    func deadlineChanged(from previous: Date?) -> Bool {
      guard let previous, let staleDate else { return previous != staleDate }
      return abs(staleDate.timeIntervalSince(previous)) > 0.35 || (previous <= now && staleDate > now)
    }
    let changed = next != (pending ?? committed) || deadlineChanged(from: deadline)
    // 句内平移可合并，不能让旧句的动画挡住真正的换句或系统恢复。
    if let pending, let pendingUntil, now < pendingUntil,
       !force, pending.playing == next.playing,
       pending.islandMotion?.lineIndex == next.islandMotion?.lineIndex,
       pending.line == next.line || (pending.islandMotion == nil && next.islandMotion == nil) { return nil }
    let retry = !changed && now >= (retryAfter ?? .distantFuture)
      && (reported != next || deadlineChanged(from: reportedDate))
    guard changed || retry || force else { return nil }
    // 系统可能在下拉时挂起首段回执。一个动画段后允许最新实测位置接替它。
    let movingLine = next.playing && next.islandMotion?.lineIndex != nil
    pendingUntil = now.addingTimeInterval(movingLine ? 1 : 5)
    deadline = staleDate
    // update 返回后系统可能仍保留旧句。每次只补发一次，并且只补当前句。
    retryAfter = retry ? nil : now.addingTimeInterval(2)
    return request(next, force: true)
  }

  mutating func finish(_ ticket: Int) {
    guard ticket == generation, let pending else { return }
    committed = pending
    self.pending = nil
    pendingUntil = nil
  }

  mutating func reset(_ content: Content? = nil) {
    generation += 1
    pending = nil
    pendingUntil = nil
    committed = content
    deadline = nil
    retryAfter = nil
  }

  mutating func restore(_ content: Content, staleDate: Date?) {
    reset(content)
    deadline = staleDate
  }
}

// 一个可见场景只交接一次。过期后等真正的屏幕切换，迟到的回调只处理原任务。
struct LukLyricsHandoff {
  enum Surface { case island, lockScreen }
  static let duration: TimeInterval = 24
  private var surface: Surface?
  private var generation = 0
  private var active = false

  mutating func begin(_ next: Surface) -> Int? {
    guard surface != next, surface != .lockScreen else { return nil }
    surface = next
    guard !active else { return nil }
    generation += 1
    active = true
    return generation
  }

  mutating func finish(expired: Int? = nil) -> Bool {
    if let expired {
      guard generation == expired else { return false }
    } else {
      surface = nil
    }
    guard active else { return false }
    active = false
    return true
  }
}

final class LukSystemLyricsPlugin: NSObject, FlutterPlugin {
  private let channel: FlutterMethodChannel
  private let picture = LukLyricsPicture()
  private var timeline = LukLyricsTimeline()
  private var activity: Activity<LukLyricsActivity>?
  private var observation: Task<Void, Never>?
  private var publication: Task<Void, Never>?
  private var updates = LukLyricsPublication()
  private var retiring = Set<String>()
  private var dismissed = false
  private var keepLyricsOnLock = false
  private var pendingRefresh: DispatchWorkItem?
  private var desktopActive = false
  private var inlineDesktop = false
  private var waitingForUnlock = false
  private var resumeAfterUnlock = false
#if LUK_PERSONAL_LYRICS
  private var screenToken: Int32?
  private var blankToken: Int32?
  private var handoff = LukLyricsHandoff()
  private var handoffTask: UIBackgroundTaskIdentifier = .invalid
#endif
  private var cardLyrics = false
  private var playback: LukLyricsActivity.Playback?
  private var activityLyricsSchedule: LukLyricsSchedule?
  private var activityLyricsScheduleData: Data?
  private var activityLyricsScheduleKey: String?
  private var snapshot: LukWidgetSnapshot?
  private var timer: Timer?
  private var message: String?
  private var ready = false
  private var authority = ""

  static func register(with registrar: FlutterPluginRegistrar) {
    let channel = FlutterMethodChannel(name: "ik.music/ios.systemLyrics", binaryMessenger: registrar.messenger())
    let plugin = LukSystemLyricsPlugin(channel)
    registrar.addMethodCallDelegate(plugin, channel: channel)
  }

  private init(_ channel: FlutterMethodChannel) {
    self.channel = channel
    super.init()
    NotificationCenter.default.addObserver(self, selector: #selector(locked(_:)),
      name: UIApplication.protectedDataWillBecomeUnavailableNotification, object: nil)
    NotificationCenter.default.addObserver(self, selector: #selector(unlocked(_:)),
      name: UIApplication.protectedDataDidBecomeAvailableNotification, object: nil)
    NotificationCenter.default.addObserver(self, selector: #selector(enteredBackground(_:)),
      name: UIApplication.didEnterBackgroundNotification, object: nil)
    NotificationCenter.default.addObserver(self, selector: #selector(sceneEnteredBackground(_:)),
      name: UIScene.didEnterBackgroundNotification, object: nil)
    NotificationCenter.default.addObserver(self, selector: #selector(sceneActivated(_:)),
      name: UIScene.didActivateNotification, object: nil)
#if LUK_PERSONAL_LYRICS
    NotificationCenter.default.addObserver(self, selector: #selector(leavingPlayer(_:)),
      name: UIApplication.willResignActiveNotification, object: nil)
    NotificationCenter.default.addObserver(self, selector: #selector(playerActive(_:)),
      name: UIApplication.didBecomeActiveNotification, object: nil)
#endif
    picture.timeline = { [weak self] in self?.timeline ?? LukLyricsTimeline() }
    picture.changed = { [weak self] error in
      guard let self else { return }
      if let error { self.message = error }
      self.schedule(); self.notify()
      let active = self.picture.desktopLyrics && self.picture.active
      if self.desktopActive != active {
        self.desktopActive = active
        self.refreshVisibleLyrics()
      }
    }
    picture.command = { [weak self] action, value, completion in
      guard let self else { completion(false); return }
      self.command(action, value, completion)
    }
  }

#if LUK_PERSONAL_LYRICS
  deinit {
    let task = handoffTask
    if task != .invalid { DispatchQueue.main.async { UIApplication.shared.endBackgroundTask(task) } }
    if let screenToken { notify_cancel(screenToken) }
    if let blankToken { notify_cancel(blankToken) }
  }
#endif

  // 下拉通知中心也会置位 lockstate。真正锁定后再点亮，仍要等到解锁。
  static func shouldRetire(locked: Bool, blanked: Bool, waiting: Bool) -> Bool {
    locked && (blanked || waiting)
  }

  static func suspendLyrics(keepOnLock: Bool, locked: Bool, protectedData: Bool) -> Bool {
    !keepOnLock && (locked || !protectedData)
  }

  private var shouldSuspend: Bool {
    Self.suspendLyrics(keepOnLock: keepLyricsOnLock, locked: screenLocked,
                       protectedData: UIApplication.shared.isProtectedDataAvailable)
  }

#if LUK_PERSONAL_LYRICS
  @objc private func leavingPlayer(_ notification: Notification) {
    // 画中画可见时由系统维持前台，等通知中心实际遮住横条时再交接。
    guard !picture.desktopLyrics, screenFlag(blankToken) != true else { return }
    beginHandoff(.island)
  }

  @objc private func playerActive(_ notification: Notification) {
    if screenFlag(screenToken) != true { finishHandoff() }
  }

  private func beginHandoff(_ surface: LukLyricsHandoff.Surface) {
    guard ready, keepLyricsOnLock, activity != nil, !timeline.key.isEmpty, timeline.speed > 0,
          let ticket = handoff.begin(surface) else { return }
    handoffTask = UIApplication.shared.beginBackgroundTask(withName: "LukMusic.LyricsHandoff") { [weak self] in
      self?.finishHandoff(expired: ticket)
    }
    guard handoffTask != .invalid else { finishHandoff(expired: ticket); return }
    DispatchQueue.main.asyncAfter(deadline: .now() + LukLyricsHandoff.duration) { [weak self] in
      self?.finishHandoff(expired: ticket)
    }
  }

  private func finishHandoff(expired: Int? = nil) {
    guard handoff.finish(expired: expired), handoffTask != .invalid else { return }
    let task = handoffTask
    handoffTask = .invalid
    UIApplication.shared.endBackgroundTask(task)
  }

  private func observeScreen(_ name: String) -> Int32? {
    var token: Int32 = 0
    let status = notify_register_dispatch(name, &token, .main) { [weak self] _ in
      guard let self else { return }
      if self.keepLyricsOnLock {
        if self.screenFlag(self.blankToken) == true {
          self.finishHandoff()
          return
        }
        if self.screenFlag(self.screenToken) == true {
          self.beginHandoff(.lockScreen)
        } else {
          self.finishHandoff()
        }
        self.refreshVisibleLyrics()
      } else if self.screenLocked {
        self.retireForLock()
      } else if self.waitingForUnlock && UIApplication.shared.isProtectedDataAvailable {
        self.resumeAfterScreenUnlock()
      }
    }
    return status == NOTIFY_STATUS_OK ? token : nil
  }

  private func screenFlag(_ token: Int32?) -> Bool? {
    var value: UInt64 = 0
    guard let token, notify_get_state(token, &value) == NOTIFY_STATUS_OK else { return nil }
    return value == 1
  }
#endif

  private var screenLocked: Bool {
#if LUK_PERSONAL_LYRICS
    guard let locked = screenFlag(screenToken) else { return false }
    return Self.shouldRetire(locked: locked, blanked: screenFlag(blankToken) == true, waiting: waitingForUnlock)
#else
    return false
#endif
  }

  private func command(_ name: String, _ value: Double?, _ completion: @escaping (Bool) -> Void) {
    guard ready else { completion(false); return }
    var finished = false
    func finish(_ accepted: Bool) {
      guard !finished else { return }
      finished = true; completion(accepted)
    }
    var data: [String: Any] = ["action": name, "key": timeline.key]
    if let value { data["position"] = value }
    channel.invokeMethod("command", arguments: data) { finish(($0 as? Bool) == true) }
    DispatchQueue.main.asyncAfter(deadline: .now() + 8) { finish(false) }
  }

  private var state: [String: Any] {
    ["pipSupported": AVPictureInPictureController.isPictureInPictureSupported(),
     "pipPrepared": picture.prepared, "pipActive": picture.active,
     "desktopLyrics": picture.desktopLyrics, "inlineHeight": Double(picture.inlineHeight),
     "pipPossible": picture.possible, "pipPhase": picture.phase, "frames": picture.frames,
     "revision": timeline.revision, "position": timeline.seconds(at: ProcessInfo.processInfo.systemUptime),
     "lockAllowed": ActivityAuthorizationInfo().areActivitiesEnabled,
     "waitingForUnlock": waitingForUnlock || (resumeAfterUnlock && !retiring.isEmpty),
     "resumeAfterUnlock": resumeAfterUnlock,
     "lockActive": activity != nil, "dismissed": dismissed, "message": message ?? ""]
  }
  private func notify() { if ready { channel.invokeMethod("state", arguments: state) } }

  func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    let args = call.arguments as? [String: Any] ?? [:]
    switch call.method {
    case "ready":
      if let client = args["owner"] as? String, client != authority {
        authority = client; timeline = LukLyricsTimeline(); cardLyrics = false; playback = nil
      }
      keepLyricsOnLock = args["keepLyricsOnLock"] as? Bool ?? false
#if LUK_PERSONAL_LYRICS
      inlineDesktop = args["inlineDesktopLyrics"] as? Bool == true
      if !keepLyricsOnLock || timeline.key.isEmpty { finishHandoff() }
      if screenToken == nil { screenToken = observeScreen("com.apple.springboard.lockstate") }
      if blankToken == nil { blankToken = observeScreen("com.apple.springboard.hasBlankedScreen") }
#endif
      if shouldSuspend {
        retireForLock()
      } else if keepLyricsOnLock || UIApplication.shared.applicationState == .active {
        waitingForUnlock = false
      }
      ready = true
      if !keepLyricsOnLock {
        activityLyricsSchedule = nil
        activityLyricsScheduleData = nil
        activityLyricsScheduleKey = nil
      }
      Task { @MainActor [weak self] in
        LukWidgetPlayback.currentTrackID = { [weak self] in self?.playback?.trackID }
        LukWidgetPlayback.command = { [weak self] action in
          guard let self, self.ready else { throw LukPlaybackError.unavailable }
          let accepted: Bool = await withCheckedContinuation { continuation in
            self.command(action, nil) { continuation.resume(returning: $0) }
          }
          if !accepted { throw LukPlaybackError.noTrack }
        }
      }
      restoreActivity()
      result(state)
    case "state":
      restoreActivity()
      result(state)
    case "sync":
      let previousKey = timeline.key
      let previousTitle = timeline.title
      let previousArtist = timeline.artist
      let previousDuration = timeline.duration
      let previousSpeed = timeline.speed
      let previousMeasured = timeline.measuredLyrics
      let syncUptime = ProcessInfo.processInfo.systemUptime
      let syncDate = Date()
#if LUK_PERSONAL_LYRICS
      let hadPlayback = timeline.speed > 0
#endif
      guard args["owner"] as? String == authority,
            timeline.update(args, now: syncUptime) else { result(false); return }
#if LUK_PERSONAL_LYRICS
      if !timeline.playing {
        finishHandoff()
      } else if !hadPlayback && timeline.speed > 0 && screenFlag(screenToken) == true && screenFlag(blankToken) != true {
        beginHandoff(.lockScreen)
      }
#endif
      cardLyrics = args["cardLyrics"] as? Bool ?? (previousKey == timeline.key && cardLyrics)
      if args["showTransport"] as? Bool == true && !timeline.key.isEmpty {
        playback = LukLyricsActivity.Playback(playing: timeline.playing, position: timeline.position,
          duration: timeline.duration, speed: timeline.speed, now: Date(),
          previous: previousKey == timeline.key ? playback : nil)
      } else {
        playback = nil
      }
      if keepLyricsOnLock && Self.activityLyricsScheduleNeedsReanchor(args, timeline: timeline,
          previousKey: previousKey, previousScheduleKey: activityLyricsScheduleKey,
          previousTitle: previousTitle, previousArtist: previousArtist,
          previousDuration: previousDuration, previousSpeed: previousSpeed,
          previousMeasured: previousMeasured, schedule: activityLyricsSchedule, at: syncDate) {
        updateActivityLyricsSchedule(at: syncDate, uptime: syncUptime)
      }
      let home = LukWidgetSnapshot(title: timeline.title, artist: timeline.artist, playing: timeline.playing)
      if snapshot != home {
        snapshot = home
        if let file = LukWidgetSnapshot.file, let data = try? JSONEncoder().encode(home) {
          do {
            try data.write(to: file, options: .atomic)
            WidgetCenter.shared.reloadTimelines(ofKind: "LukMusicPlayer")
          } catch { snapshot = nil }
        }
      }
      if timeline.key.isEmpty {
        activityLyricsSchedule = nil
        activityLyricsScheduleData = nil
        activityLyricsScheduleKey = nil
        if picture.prepared { picture.stop() }
        resumeAfterUnlock = false
        endActivity()
      } else {
        picture.refresh(force: args["discontinuity"] as? Bool == true)
        publish(force: previousKey != timeline.key || args["forcePublish"] as? Bool == true)
      }
      result(true)
    case "startPicture", "startDesktopLyrics":
      message = nil
      let desktop = call.method == "startDesktopLyrics"
      guard !timeline.key.isEmpty else { result(failure("no_song", "请先选择歌曲")); return }
      guard let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first(where: {
        $0.activationState == .foregroundActive
      }), var view = scene.windows.first(where: \.isKeyWindow)?.rootViewController else {
        result(failure("foreground", desktop ? "请在 LukMusic 前台打开桌面歌词" : "请在 LukMusic 前台打开画中画")); return
      }
      while let top = view.presentedViewController { view = top }
      if desktop { picture.setDesktopStyle(args) }
      let opened: Bool
      if desktop && inlineDesktop {
        opened = picture.prepareInlineDesktop(from: view)
      } else {
        opened = desktop ? picture.showDesktop(from: view) : picture.show(from: view)
      }
      guard opened else {
        result(failure("pip_unavailable", desktop ? "暂时无法开启桌面歌词，请重试" : "当前设备无法准备画中画")); return
      }
      schedule(); result(state)
    case "presentDesktopLyrics":
      message = nil
      guard UIApplication.shared.applicationState == .active, picture.presentDesktop() else {
        result(failure("pip_unavailable", "暂时无法弹出桌面歌词，请重试")); return
      }
      result(state)
    case "setDesktopLyricsStyle":
      picture.setDesktopStyle(args)
      result(true)
    case "stopPicture": picture.stop(); result(state)
    case "startLock":
      message = nil
      guard !timeline.key.isEmpty else { result(failure("no_song", "请先选择歌曲")); return }
      if !keepLyricsOnLock && screenLocked { retireForLock() }
      guard !waitingForUnlock, UIApplication.shared.isProtectedDataAvailable,
            !resumeAfterUnlock || retiring.isEmpty else {
        result(state); return
      }
      guard ActivityAuthorizationInfo().areActivitiesEnabled else {
        result(failure("live_disabled", "请在系统设置中允许 LukMusic 实时活动")); return
      }
      restoreActivity()
      do {
        if activity == nil {
          guard UIApplication.shared.applicationState == .active else {
            result(failure("foreground", "请在 LukMusic 前台开启桌面歌词")); return
          }
          let new = try Activity.request(attributes: LukLyricsActivity(session: UUID()),
            content: currentContent(at: Date()), pushType: nil)
          observe(new); notify()
        } else {
          publish(force: true)
        }
        result(state)
      } catch { result(failure("live_failed", error.localizedDescription)) }
    case "stopLock":
      resumeAfterUnlock = false
      endActivity(); result(state)
    default: result(FlutterMethodNotImplemented)
    }
  }

  private func failure(_ code: String, _ text: String) -> FlutterError {
    message = text; notify(); return FlutterError(code: code, message: text, details: nil)
  }

  @objc private func locked(_ notification: Notification) {
    retireForLock()
  }

  private func retireForLock() {
    // 锁屏卡和灵动岛共享一条实时活动。展示歌词时，锁定不会被当作用户关闭。
    guard !keepLyricsOnLock, !waitingForUnlock else { return }
    waitingForUnlock = true
    if activity?.activityState == .dismissed {
      dismissed = true
    }
    // 锁屏与灵动岛共用活动。普通返回主屏时仍由原句柄继续发布。
    if let current = activity {
      resumeAfterUnlock = !dismissed && (current.activityState == .active || current.activityState == .stale)
    }
    endActivity()
  }

  @objc private func unlocked(_ notification: Notification) {
    guard keepLyricsOnLock || !screenLocked else { return }
    resumeAfterScreenUnlock()
  }

  private func resumeAfterScreenUnlock() {
    waitingForUnlock = false
    guard ready else { return }
    restoreActivity()
    notify()
    publish()
    channel.invokeMethod("refresh", arguments: [:])
  }

  @objc private func enteredBackground(_ notification: Notification) {
    guard ready, activity != nil else { return }
    publish(force: true)
  }

  @objc private func sceneEnteredBackground(_ notification: Notification) {
    // 画中画仍在前台时，播放器所在场景可先于应用进入后台。
    guard desktopActive || picture.desktopLyrics, let scene = notification.object as? UIWindowScene,
          scene.session.role == .windowApplication else { return }
    refreshVisibleLyrics()
  }

  @objc private func sceneActivated(_ notification: Notification) {
    guard let scene = notification.object as? UIWindowScene else { return }
    picture.returnToInline(in: scene)
  }

  private func refreshVisibleLyrics() {
    guard keepLyricsOnLock, ready, activity != nil else { return }
    pendingRefresh?.cancel()
    let work = DispatchWorkItem { [weak self] in
      guard let self, self.activity != nil, self.keepLyricsOnLock else { return }
      self.pendingRefresh = nil
      self.channel.invokeMethod("refresh", arguments: [:])
    }
    pendingRefresh = work
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.25, execute: work)
  }

  private func restoreActivity() {
    guard !waitingForUnlock else { return }
    func usable(_ item: Activity<LukLyricsActivity>) -> Bool {
      !retiring.contains(item.id) && (item.activityState == .active || item.activityState == .stale)
    }
    if activity?.activityState == .dismissed { dismissed = true }
    // 解锁时系统的活动列表可能暂时为空。保留有效句柄及其进行中的更新。
    if let current = activity, usable(current) {
      if observation == nil { observe(current) }
    } else if let existing = Activity<LukLyricsActivity>.activities.first(where: usable) {
      observe(existing)
    } else if activity != nil {
      detachActivity()
    }
    schedule()
  }

  private func observe(_ current: Activity<LukLyricsActivity>) {
    publication?.cancel(); publication = nil
    updates.restore(current.content.state, staleDate: current.content.staleDate)
    dismissed = false
    resumeAfterUnlock = false
    activity = current
    observation?.cancel()
    observation = Task { @MainActor [weak self] in
      for await status in current.activityStateUpdates {
        guard !Task.isCancelled, let self, self.activity?.id == current.id else { return }
        if status == .ended || status == .dismissed {
          self.dismissed = status == .dismissed
          self.detachActivity(); self.notify(); return
        }
        if status == .stale { self.publish() }
      }
    }
    schedule()
  }

  private func detachActivity() {
#if LUK_PERSONAL_LYRICS
    finishHandoff()
#endif
    activity = nil
    pendingRefresh?.cancel(); pendingRefresh = nil
    observation?.cancel(); observation = nil
    publication?.cancel(); publication = nil
    updates.reset()
    schedule()
  }

  private func endActivity() {
    // 系统枚举和本地句柄可能暂时不一致，两边都要收回。retire 按活动 ID 去重。
    if let current = activity {
      detachActivity()
      retire(current)
    }
    for item in Activity<LukLyricsActivity>.activities {
      retire(item)
    }
    notify()
  }

  private func retire(_ old: Activity<LukLyricsActivity>) {
    guard old.activityState != .dismissed, retiring.insert(old.id).inserted else { return }
    Task { @MainActor [weak self] in
      await old.end(nil, dismissalPolicy: .immediate)
      guard let self else { return }
      self.retiring.remove(old.id)
      if self.resumeAfterUnlock && !self.waitingForUnlock && self.retiring.isEmpty {
        self.notify()
        self.channel.invokeMethod("refresh", arguments: [:])
      }
    }
  }

  private func schedule() {
    let needed = picture.prepared || activity != nil
    if !needed { timer?.invalidate(); timer = nil; return }
    let interval = picture.prepared ? 0.05 : 0.25
    guard timer?.isValid != true || timer?.timeInterval != interval else { return }
    timer?.invalidate()
    let ticker = Timer(timeInterval: interval, repeats: true) { [weak self] _ in
      self?.picture.refresh(); self?.publish()
    }
    ticker.tolerance = interval / 5
    timer = ticker; RunLoop.main.add(ticker, forMode: .common)
  }

  private func currentContent(at timestamp: Date) -> ActivityContent<LukLyricsActivity.ContentState> {
    currentContent(at: timestamp, includeSchedule: true)
  }

  private func currentContent(at timestamp: Date, includeSchedule: Bool) -> ActivityContent<LukLyricsActivity.ContentState> {
    let now = ProcessInfo.processInfo.systemUptime
    let row = timeline.activityDisplay(at: now)
    let deadline = timeline.activityDeadline(at: now).map { timestamp.addingTimeInterval($0 - now) }
    // ActivityKit 动态数据有容量上限；歌词时间轴本身保留全部行。
    func visible(_ text: String) -> String {
      guard text.utf8.count > 380 else { return text }
      var result = "", bytes = 0
      for char in text {
        let count = String(char).utf8.count
        if bytes + count > 370 { break }
        result.append(char); bytes += count
      }
      return result + "…"
    }
    let line = visible(row.line)
    let motion = keepLyricsOnLock ? timeline.islandMotion(for: row, at: now) : nil
    // 兼容旧组件的两个字段与动画段一起变化，避免每个字都触发实时活动重绘。
    let cursor = motion.map { Int($0.fraction * Double(max(0, line.count - 1))) }
    let step = LukLyricsActivity.ContentState.islandStep
    var state = LukLyricsActivity.ContentState(title: visible(timeline.title), artist: visible(timeline.artist),
      line: line, detail: visible(row.detail), playing: timeline.playing,
      cardLyrics: cardLyrics, playback: playback,
      islandStart: cursor.map { $0 / step * step } ?? timeline.islandStart(for: row, at: now),
      islandCursor: cursor ?? timeline.islandCursor(for: row, at: now), islandMotion: motion)
    state.lyricSchedule = includeSchedule && keepLyricsOnLock ? activityLyricsScheduleData : nil
    return ActivityContent(state: state, staleDate: deadline)
  }

  private static func activityLyricsScheduleNeedsReanchor(
    _ args: [String: Any], timeline: LukLyricsTimeline, previousKey: String,
    previousScheduleKey: String?,
    previousTitle: String, previousArtist: String, previousDuration: Double,
    previousSpeed: Double, previousMeasured: Bool, schedule: LukLyricsSchedule?, at date: Date
  ) -> Bool {
    guard !timeline.key.isEmpty else { return false }
    if previousKey != timeline.key || previousTitle != timeline.title ||
        previousArtist != timeline.artist || previousDuration != timeline.duration ||
        previousSpeed != timeline.speed || previousMeasured != timeline.measuredLyrics ||
        args["discontinuity"] as? Bool == true || args["forcePublish"] as? Bool == true ||
        args["lines"] != nil { return true }
    guard previousScheduleKey != timeline.key else {
      guard let schedule else { return false }
      return abs(schedule.mediaPosition(at: date) - timeline.position) > 0.75
    }
    return true
  }

  private func updateActivityLyricsSchedule(at date: Date, uptime: Double) {
    activityLyricsScheduleKey = timeline.key
    guard let schedule = timeline.activitySchedule(at: uptime, date: date) else {
      activityLyricsSchedule = nil
      activityLyricsScheduleData = nil
      return
    }
    let state = currentContent(at: date, includeSchedule: false).state
    guard let data = schedule.compressedData(for: state) else {
      activityLyricsSchedule = nil
      activityLyricsScheduleData = nil
      return
    }
    activityLyricsSchedule = schedule
    activityLyricsScheduleData = data
  }

  private func publish(force: Bool = false) {
    guard let current = activity, !timeline.key.isEmpty else { return }
    guard !shouldSuspend else { retireForLock(); return }
    if timeline.takeSampleRequest(at: ProcessInfo.processInfo.systemUptime) {
      channel.invokeMethod("sample", arguments: ["key": timeline.key])
      return
    }
    let timestamp = Date()
    let content = currentContent(at: timestamp)
    let reported = current.content
    guard let ticket = updates.request(content.state, staleDate: content.staleDate,
      reported: reported.state, reportedDate: reported.staleDate, now: timestamp, force: force) else { return }
    publication?.cancel()
    publication = Task { @MainActor [weak self] in
      guard !Task.isCancelled, self?.activity?.id == current.id else { return }
      if #available(iOS 17.2, *) {
        await current.update(content, timestamp: timestamp)
      } else {
        await current.update(content)
      }
      guard !Task.isCancelled, let self, self.activity?.id == current.id else { return }
      self.updates.finish(ticket)
      self.publication = nil
      // 等待期间可能跨过多句，直接发布最新播放器样本。
      self.publish()
    }
  }
}
