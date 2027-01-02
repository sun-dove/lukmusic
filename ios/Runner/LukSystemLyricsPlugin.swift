import ActivityKit
import AVKit
import Flutter
import WidgetKit
#if LUK_LYRICS_SCENE_DISCARD
// 单窗口下，只有本进程实际进入过前台的主场景可以留下断开快照。
struct LukLyricsSceneDiscard {
  typealias Item = (id: String, session: UUID, state: ActivityKit.ActivityState)

  private let processSession: UUID
  private var activeScene: (id: String, observedOpen: Bool, connectedForeground: Bool)?
  private var pending: (scene: String, ids: Set<String>, check: UUID?)?

  init(processSession: UUID) {
    self.processSession = processSession
  }

  mutating func willConnect(role: UISceneSession.Role) {
    guard role == .windowApplication else { return }
    invalidate()
  }

  mutating func invalidate() {
    pending = nil
    activeScene = nil
  }

  mutating func activate(_ id: String, role: UISceneSession.Role, observedOpen: Bool = false) {
    guard role == .windowApplication else { return }
    pending = nil
    let prior = activeScene?.id == id ? activeScene : nil
    activeScene = (id, observedOpen || prior?.observedOpen == true, prior?.connectedForeground == true)
  }

#if LUK_G12_FIX
  // 插件可能晚于首次前台通知注册。只能从唯一正在前台交互的主窗口补记。
  mutating func observeWindows(foreground: [String], open: Set<String>) {
    guard foreground.count == 1, let id = foreground.first else { return }
    activate(id, role: .windowApplication, observedOpen: open.contains(id))
    // 单独记录 connectedScenes 中实际活跃的主窗口，不能把即将进前台当作已经连接。
    activeScene?.connectedForeground = open.isEmpty || open.contains(id)
  }

  mutating func observeBackground(_ id: String, open: Set<String>) {
    guard activeScene?.id == id, open.contains(id) else { return }
    activeScene?.observedOpen = true
  }

  // 后台任务只给窗口补查和 end 留出执行时间。是否关闭仍由断开快照和 UIKit 决定。
  private(set) var cleanup: (ticket: UUID, activity: String, scene: String)?

  mutating func beginCleanup(_ id: String, local: Item, retiring: Set<String>) -> UUID? {
    guard cleanup == nil, let activeScene, activeScene.id == id,
          activeScene.observedOpen || activeScene.connectedForeground,
          ids(local: local, listed: [], retiring: retiring).contains(local.id) else { return nil }
    let ticket = UUID()
    cleanup = (ticket, local.id, id)
    return ticket
  }

  mutating func finishCleanup(_ ticket: UUID) -> Bool {
    guard cleanup?.ticket == ticket else { return false }
    // 仅依赖前台连接的复查不能跨过退后台的首秒。保留正式丢弃通知要用的快照。
    if pending?.check == ticket { pending?.check = nil }
    cleanup = nil
    return true
  }
#endif

  enum DisconnectResult: String {
    case unrelated, noActivity, unobserved, ready
  }

  @discardableResult
  mutating func disconnect(_ id: String, role: UISceneSession.Role, ids: Set<String>) -> DisconnectResult {
    guard role == .windowApplication, let activeScene, activeScene.id == id else { return .unrelated }
    self.activeScene = nil
    var check = activeScene.observedOpen && !ids.isEmpty ? UUID() : nil
#if LUK_G12_FIX
    // 3184 首进程在多次前台切换后仍未看到 openSessions。只为同一窗口本次退后台
    // 已获准的清理任务和唯一活动补查，断开本身不结束活动。归档或仍连接时继续保留。
    if check == nil, activeScene.connectedForeground, let cleanup, cleanup.scene == id,
       ids == [cleanup.activity] {
      check = cleanup.ticket
    }
#endif
    pending = (id, ids, check)
    if ids.isEmpty { return .noActivity }
    return check == nil ? .unobserved : .ready
  }

  mutating func take(_ id: String, role: UISceneSession.Role, current: Set<String>) -> Set<String> {
    guard role == .windowApplication, let pending, pending.scene == id else { return [] }
    self.pending = nil
    return pending.ids.intersection(current)
  }

  // 同一会话可再次连接并断开。排队的检查只对原断开快照有效。
  var pendingCheck: UUID? { pending?.check }

#if LUK_G12_FIX
  func pendingCheck(for scene: String) -> UUID? {
    pending?.scene == scene ? pending?.check : nil
  }
#endif

  func closedScene(for check: UUID, hasOpenWindow: Bool, hasConnectedWindow: Bool) -> String? {
    guard pendingCheck == check, !hasOpenWindow, !hasConnectedWindow else { return nil }
    return pending?.scene
  }

  func ids(local: Item?, listed: [Item], retiring: Set<String>) -> Set<String> {
    var result = Set<String>()
    func append(_ item: Item) {
      guard item.session == processSession,
            item.state == .active || item.state == .stale,
            !retiring.contains(item.id) else { return }
      result.insert(item.id)
    }
    if let local { append(local) }
    for item in listed where item.id != local?.id { append(item) }
    return result
  }
}

#if LUK_G12_FIX
// 同一进程的多个插件可能依次收到丢弃、代理终止和系统通知。每次重查句柄，在调用 end 前认领。
struct LukLyricsEndings {
  static let willTerminate = Notification.Name("LukMusic.LyricsWillTerminate")
  var terminating = false
  private var observed = Set<String>()
  private var started = Set<String>()

  // 本进程创建或接管的活动都经过 observe。分离句柄不等于活动已结束。
  mutating func observe(_ id: String) {
    observed.insert(id)
  }

  mutating func ended(_ id: String) {
    observed.remove(id)
  }

  func onlyLocal(_ id: String?) -> Bool {
    guard let id else { return false }
    return observed.count == 1 && observed.contains(id)
  }

  func hasStarted(_ id: String) -> Bool { started.contains(id) }

  mutating func claim(_ id: String) -> Bool {
    started.insert(id).inserted
  }

  mutating func finish(_ id: String, onDiscard: Bool = false) {
    ended(id)
    // 正式丢弃可能早于终止通知。即使系统还列出旧句柄，也不能再次结束同一 ID。
    if !terminating && !onDiscard { started.remove(id) }
  }
}
#endif

// UIKit 在主线程同步转交通知。重复注册时各插件分离自己的句柄，同一 ID 只提交一次。
final class LukLyricsDiscardEvent {
  static let notification = Notification.Name("LukMusic.LyricsSceneDiscard")
  let id: String
  let role: UISceneSession.Role
  private var claimed = Set<String>()

  init(id: String, role: UISceneSession.Role) {
    self.id = id
    self.role = role
  }

  func claim(_ activityID: String) -> Bool {
    claimed.insert(activityID).inserted
  }
}
#endif
#if LUK_LYRICS_DIAGNOSTICS
import OSLog

enum LukLyricsTrace {
  private static let log = Logger(subsystem: "app.videomusic.player", category: "LukMusic.LyricsDiag61")

  // 直接写入统一日志。进程结束后，用同一活动 ID 对照系统服务的移除记录。
  static func record(_ phase: String, _ item: Activity<LukLyricsActivity>? = nil,
                     scene: UISceneSession? = nil, detail: String = "") {
    let uptime = DispatchTime.now().uptimeNanoseconds
    var fields = "\(phase) t=\(uptime) process=\(LukSystemLyricsPlugin.activitySession)"
    if let item {
      fields += " id=\(item.id) owner=\(item.attributes.session) state=\(item.activityState)"
    }
    if let scene {
      fields += " scene=\(scene.persistentIdentifier) role=\(scene.role.rawValue)"
    }
    log.notice("LukMusic.LyricsDiag61 \(fields, privacy: .public) \(detail, privacy: .public)")
  }
}
#endif

struct LukLyricsPublication {
  typealias Content = LukLyricsActivity.ContentState
  private(set) var committed: Content?
  private var pending: Content?
  private var pendingUntil: Date?
  private var generation = 0
  private var deadline: Date?
  private var retryAfter: Date?
#if LUK_G10_FIX && LUK_G12_FIX
  private var coveredMotion: Content?
  private var priorReport: (state: Content, expiry: Date)?
  private(set) var islandDeadline: Date?
#endif

  private static func displayWindow(scheduled: Bool) -> (lifetime: TimeInterval, step: TimeInterval) {
    scheduled ? (90, 15) : (30, 10)
  }

  static func displayDeadline(at date: Date, scheduled: Bool) -> Date {
    let window = displayWindow(scheduled: scheduled)
    let start = (date.timeIntervalSinceReferenceDate / window.step).rounded(.down) * window.step
    return Date(timeIntervalSinceReferenceDate: start + window.lifetime)
  }

  func nextDisplayDeadline(at date: Date, scheduled: Bool, playing: Bool, keepLyricsOnLock: Bool,
                           measured: Bool = false) -> Date {
#if LUK_G10_FIX && LUK_G12_FIX
    if #available(iOS 18.0, *), keepLyricsOnLock {
      // 从本轮播放或暂停的提交起算。等待回执时也复用截止，避免刚续播就跨过全局续期点。
      // 3208 退出时已经调用 end，系统仍保留了上一份歌词。连续实测播放每份最多
      // 显示 16 秒，剩余 10 秒时续期。只收回文字，不据此推断场景已关闭。
      let window = measured && scheduled && playing
        ? (lifetime: 16.0, step: 6.0) : Self.displayWindow(scheduled: scheduled)
      if let previous = pending ?? committed, previous.playing == playing,
         (previous.lyricSchedule != nil) == scheduled, let expiry = previous.displayUntil {
        let remaining = expiry.timeIntervalSince(date)
        if remaining > window.lifetime - window.step && remaining <= window.lifetime { return expiry }
      }
      return Date(timeIntervalSinceReferenceDate: date.timeIntervalSinceReferenceDate.rounded(.down) + window.lifetime)
    }
#endif
    return Self.displayDeadline(at: date, scheduled: scheduled)
  }

  mutating func request(_ next: Content, force: Bool = false) -> Int? {
    guard force || next != (pending ?? committed) else { return nil }
#if LUK_G10_FIX && LUK_G12_FIX
    coveredMotion = nil
    priorReport = nil
    islandDeadline = nil
#endif
    generation += 1
    pending = next
    return generation
  }

#if LUK_G10_FIX && LUK_G12_FIX
  private func confirmedIslandClock(_ reportedDate: Date?, at now: Date) -> Bool {
    guard let islandDeadline, let reportedDate, now < islandDeadline else { return false }
    return abs(reportedDate.timeIntervalSince(islandDeadline)) < 0.001
  }

  func canSampleIsland(reported: Content, reportedDate: Date?, at now: Date) -> Bool {
    guard pending == nil, let deadline, now < deadline, confirmedIslandClock(reportedDate, at: now) else { return false }
    return committed == reported
  }

  // 同步入口已经交付了这一行。退后台通知里不再同步读取 ActivityKit，逐句补采仍由原定时器负责。
  func coversBackgroundEntry(at now: Date, playing: Bool) -> Bool {
    guard let state = pending ?? committed, state.playing == playing,
          let deadline, now < deadline, let until = state.displayUntil, now < until else { return false }
    if !playing { return true }
    guard let islandDeadline else { return false }
    return now < islandDeadline
  }

  // 暂停续期只延长显示截止，系统仍可能回报上一份未到期的相同字位。
  private func samePause(_ state: Content, as reported: Content, at date: Date) -> Bool {
    guard let expiry = state.displayUntil, date < expiry else { return false }
    var visible = state
    visible.displayUntil = reported.displayUntil
    return matchesPausedPosition(visible, previous: reported)
  }

  // 续播送样与实际取景可相隔一秒以上。只把系统确认过的同曲、同句暂停位置带进本次排程。
  func resumingIsland(_ next: Content, reported: Content, at date: Date, force: Bool) -> Content {
    guard next.usesIslandClock, let data = next.lyricSchedule, let motion = next.islandMotion,
          let row = motion.lineIndex, let previous = pending ?? committed,
          previous.islandMotion?.lineIndex == row, previous.line == next.line,
          previous.title == next.title, previous.artist == next.artist,
          previous.playback?.trackID == next.playback?.trackID else { return next }
    var resumed = next
    if previous.playing {
      guard let frozen = previous.islandResumeFraction, previous.lyricSchedule == data,
            previous.islandMotion?.fraction == motion.fraction else { return next }
      resumed.islandResumeFraction = frozen
    } else {
      guard !force, let committed, let expiry = reported.displayUntil, date < expiry,
            samePause(committed, as: reported, at: date),
            pending == nil || samePause(previous, as: reported, at: date),
            let frozen = reported.islandMotion, (0...1).contains(frozen.fraction),
            next.liveSamples == true, motion.duration > 0, let start = motion.startFraction,
            motion.fraction > start else { return next }
      // 拖动后即便仍是同一句，也不能从拖动前的位置入场。
      let span = motion.duration / (motion.fraction - start)
      guard abs(start - frozen.fraction) * span <= 0.15 else { return next }
      resumed.islandResumeFraction = frozen.fraction
    }
    return resumed == previous || LukLyricsSchedule.fits(data, in: resumed) ? resumed : next
  }

  // 暂停时位置样本仍可能相差约 1 毫秒。始终与上一次确认的位置比，防止吞掉累计拖动。
  private func matchesPausedPosition(_ next: Content, previous: Content) -> Bool {
    guard !previous.playing, let frozen = previous.islandMotion, let motion = next.islandMotion,
          frozen.lineIndex != nil, frozen.duration == 0, abs(motion.fraction - frozen.fraction) <= 0.0005 else { return false }
    var comparable = next
    comparable.islandMotion = .init(fraction: frozen.fraction, duration: motion.duration,
                                    startFraction: motion.startFraction, lineIndex: motion.lineIndex)
    return comparable == previous
  }
#endif

  mutating func request(_ next: Content, staleDate: Date?, reported: Content, reportedDate: Date?,
                        now: Date, force: Bool = false, preferIslandClock: Bool = false) -> Int? {
    // 定位或变速可能只改变换句时间。忽略普通采样抖动，避免每次计时都更新活动。
    func deadlineChanged(from previous: Date?) -> Bool {
      guard let previous, let staleDate else { return previous != staleDate }
      return abs(staleDate.timeIntervalSince(previous)) > 0.35 || (previous <= now && staleDate > now)
    }
    var changed = next != (pending ?? committed) || deadlineChanged(from: deadline)
#if LUK_G10_FIX && LUK_G12_FIX
    // 系统仍回报提交前的有效快照时，同句换段不能重新启动两秒补发窗口。
    // 只有已铺好整句的后台排程可以等，换行、换曲、重锚或过期仍立即交付。
    if preferIslandClock, pending == nil, let committed, let priorReport,
       reported == priorReport.state, reportedDate == priorReport.expiry, now < priorReport.expiry,
       let islandDeadline, now < islandDeadline, let staleDate, now < staleDate,
       !deadlineChanged(from: deadline), committed.matchesIslandRow(next) {
      changed = false
    }
    if !force, pending == nil, let committed, committed == reported, let staleDate, now < staleDate {
      if #available(iOS 18.0, *), deadline == staleDate, reportedDate == staleDate, committed.displayUntil == staleDate,
         matchesPausedPosition(next, previous: committed) { return nil }
      let newSlide = next.needsIslandSlide(after: committed)
      // 确认收到排程并不保证系统时钟一直在绘制。后台同句可沿用条带，
      // 实测换句则重新交付，不能一直等到显示截止续期才唤起下一次更新。
      if preferIslandClock || !newSlide, confirmedIslandClock(reportedDate, at: now), !deadlineChanged(from: deadline),
         committed.matchesIslandRow(next) { return nil }
      if !newSlide, islandDeadline == nil, next != committed, !deadlineChanged(from: deadline), !deadlineChanged(from: reportedDate),
         next == coveredMotion || committed.coversIslandMotion(next, at: now) {
        coveredMotion = next
        return nil
      }
    }
#endif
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
    let ticket = request(next, force: true)
#if LUK_G10_FIX && LUK_G12_FIX
    if let staleDate { islandDeadline = next.islandClockDeadline(at: now, rowEnd: staleDate) }
    // 前台起播也要记住提交前的回读。若此后转到后台，不能把同句的下一段当成首次交付。
    // 是否合并仍按收到下一次样本时的模式决定，前台平移不受影响。
    if islandDeadline != nil, reported != next, let reportedDate, now < reportedDate,
       let until = reported.displayUntil, now < until, reported.title == next.title, reported.artist == next.artist,
       reported.playback?.trackID == next.playback?.trackID {
      priorReport = (reported, reportedDate)
    }
#endif
    return ticket
  }

  mutating func finish(_ ticket: Int) {
    guard ticket == generation, let pending else { return }
    committed = pending
    self.pending = nil
    pendingUntil = nil
  }

  mutating func reset(_ content: Content? = nil) {
#if LUK_G10_FIX && LUK_G12_FIX
    coveredMotion = nil
    priorReport = nil
    islandDeadline = nil
#endif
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
  static let activitySession = UUID()
#if LUK_LYRICS_SCENE_DISCARD
  private var sceneDiscard = LukLyricsSceneDiscard(processSession: LukSystemLyricsPlugin.activitySession)
#if LUK_G12_FIX
  private static var endings = LukLyricsEndings()
  private var cleanupTask: UIBackgroundTaskIdentifier = .invalid
  private var cleanupTimer: Timer?
#endif
#endif

  private let channel: FlutterMethodChannel
  private let picture = LukLyricsPicture()
  private var timeline = LukLyricsTimeline()
  private var scheduleCache = LukActivityScheduleCache()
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
  private var snapshot: LukWidgetSnapshot?
  private var timer: Timer?
  private var message: String?
  private var ready = false
  private var authority = ""

  static func register(with registrar: FlutterPluginRegistrar) {
    let channel = FlutterMethodChannel(name: "ik.music/ios.systemLyrics", binaryMessenger: registrar.messenger())
    let plugin = LukSystemLyricsPlugin(channel)
    registrar.addMethodCallDelegate(plugin, channel: channel)
#if LUK_LYRICS_SCENE_DISCARD && LUK_G12_FIX
    registrar.addSceneDelegate(plugin)
#endif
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
      name: UIScene.willEnterForegroundNotification, object: nil)
    NotificationCenter.default.addObserver(self, selector: #selector(sceneActivated(_:)),
      name: UIScene.didActivateNotification, object: nil)
    NotificationCenter.default.addObserver(self, selector: #selector(terminating(_:)),
      name: UIApplication.willTerminateNotification, object: nil)
#if LUK_LYRICS_DIAGNOSTICS || LUK_LYRICS_SCENE_DISCARD
    NotificationCenter.default.addObserver(self, selector: #selector(sceneDisconnected(_:)),
      name: UIScene.didDisconnectNotification, object: nil)
#endif
#if LUK_LYRICS_SCENE_DISCARD
    NotificationCenter.default.addObserver(self, selector: #selector(sceneConnecting(_:)),
      name: UIScene.willConnectNotification, object: nil)
    NotificationCenter.default.addObserver(self, selector: #selector(sceneDiscarded(_:)),
      name: LukLyricsDiscardEvent.notification, object: nil)
#if LUK_G12_FIX
    NotificationCenter.default.addObserver(self, selector: #selector(terminating(_:)),
      name: LukLyricsEndings.willTerminate, object: nil)
    NotificationCenter.default.addObserver(self, selector: #selector(sceneDeactivating(_:)),
      name: UIScene.willDeactivateNotification, object: nil)
    observeForegroundWindow()
#endif
#if LUK_LYRICS_DIAGNOSTICS
    LukLyricsTrace.record("scene.discard.observer.ready")
#endif
#endif
#if LUK_LYRICS_DIAGNOSTICS
    LukLyricsTrace.record("plugin.observer.ready")
#endif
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
        self.refreshVisibleLyrics(preferSample: active)
      }
    }
    picture.command = { [weak self] action, value, completion in
      guard let self else { completion(false); return }
      self.command(action, value, completion)
    }
    retirePreviousProcessActivities()
  }

#if LUK_PERSONAL_LYRICS || (LUK_LYRICS_SCENE_DISCARD && LUK_G12_FIX)
  deinit {
#if LUK_LYRICS_SCENE_DISCARD && LUK_G12_FIX
    let cleanup = cleanupTask
    if cleanup != .invalid { DispatchQueue.main.async { UIApplication.shared.endBackgroundTask(cleanup) } }
#endif
#if LUK_PERSONAL_LYRICS
    let task = handoffTask
    if task != .invalid { DispatchQueue.main.async { UIApplication.shared.endBackgroundTask(task) } }
    if let screenToken { notify_cancel(screenToken) }
    if let blankToken { notify_cancel(blankToken) }
#endif
  }
#endif

  // 下拉通知中心也会置位 lockstate。真正锁定后再点亮，仍要等到解锁。
  static func shouldRetire(locked: Bool, blanked: Bool, waiting: Bool) -> Bool {
    locked && (blanked || waiting)
  }

  static func suspendLyrics(keepOnLock: Bool, locked: Bool, protectedData: Bool) -> Bool {
    !keepOnLock && (locked || !protectedData)
  }

  static func shouldRetireActivity(session: UUID, processSession: UUID = activitySession) -> Bool {
    session != processSession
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
#if LUK_LYRICS_SCENE_DISCARD && LUK_G12_FIX
    if Self.endings.terminating {
      if call.method == "sync" { result(false) } else { result(state) }
      return
    }
#endif
    let args = call.arguments as? [String: Any] ?? [:]
    switch call.method {
    case "ready":
      if let client = args["owner"] as? String, client != authority {
        authority = client; timeline = LukLyricsTimeline(); cardLyrics = false; playback = nil
      }
      scheduleCache = LukActivityScheduleCache()
      keepLyricsOnLock = args["keepLyricsOnLock"] as? Bool ?? false
#if LUK_PERSONAL_LYRICS
      inlineDesktop = args["inlineDesktopLyrics"] as? Bool == true
      picture.hideDesktopInPlayer = inlineDesktop && args["hideDesktopInPlayer"] as? Bool == true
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
      let previousMeasured = timeline.measuredLyrics
#if LUK_PERSONAL_LYRICS
      let hadPlayback = timeline.speed > 0
#endif
      guard args["owner"] as? String == authority,
            timeline.update(args, now: ProcessInfo.processInfo.systemUptime) else { result(false); return }
#if LUK_PERSONAL_LYRICS
      if !timeline.playing {
        finishHandoff()
      } else if !hadPlayback && timeline.speed > 0 && screenFlag(screenToken) == true && screenFlag(blankToken) != true {
        beginHandoff(.lockScreen)
      }
#endif
      if previousKey != timeline.key || previousMeasured != timeline.measuredLyrics ||
          args["lines"] != nil || args["discontinuity"] as? Bool == true || args["forcePublish"] as? Bool == true {
        scheduleCache = LukActivityScheduleCache()
      }
      cardLyrics = args["cardLyrics"] as? Bool ?? (previousKey == timeline.key && cardLyrics)
      if args["showTransport"] as? Bool == true && !timeline.key.isEmpty {
        playback = LukLyricsActivity.Playback(playing: timeline.playing, position: timeline.position,
          duration: timeline.duration, speed: timeline.speed, now: Date(),
          previous: previousKey == timeline.key ? playback : nil)
      } else {
        playback = nil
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
        if picture.prepared { picture.stop() }
        resumeAfterUnlock = false
#if LUK_LYRICS_DIAGNOSTICS
        LukLyricsTrace.record("end.emptyQueue", activity)
#endif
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
          let new = try Activity.request(attributes: LukLyricsActivity(session: Self.activitySession),
            content: currentContent(at: Date()), pushType: nil)
#if LUK_LYRICS_DIAGNOSTICS
          LukLyricsTrace.record("activity.request.created", new)
#endif
          observe(new); notify()
        } else {
          publish(force: true)
        }
        result(state)
      } catch { result(failure("live_failed", error.localizedDescription)) }
    case "stopLock":
      resumeAfterUnlock = false
#if LUK_LYRICS_DIAGNOSTICS
      LukLyricsTrace.record("end.stopLock", activity)
#endif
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
#if LUK_LYRICS_DIAGNOSTICS
    LukLyricsTrace.record("end.lockPolicy", activity)
#endif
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
#if LUK_LYRICS_DIAGNOSTICS
    LukLyricsTrace.record("application.background", activity)
#endif
    guard ready, activity != nil else { return }
#if LUK_G12_FIX
#if LUK_G10_FIX
    if keepLyricsOnLock, timeline.measuredLyrics, timer?.isValid == true,
       updates.coversBackgroundEntry(at: Date(), playing: timeline.speed > 0) {
#if LUK_LYRICS_DIAGNOSTICS
      LukLyricsTrace.record("application.background.covered")
#endif
      return
    }
#endif
    publish()
#if LUK_LYRICS_DIAGNOSTICS
    LukLyricsTrace.record("application.background.published")
#endif
#else
    publish(force: true)
#endif
  }

  @objc private func terminating(_ notification: Notification) {
#if LUK_LYRICS_SCENE_DISCARD && LUK_G12_FIX
    Self.endings.terminating = true
    sceneDiscard.invalidate()
#endif
#if LUK_LYRICS_DIAGNOSTICS
    LukLyricsTrace.record("plugin.willTerminate", activity, detail: "source=\(notification.name.rawValue)")
#endif
    ready = false
    resumeAfterUnlock = false
#if LUK_LYRICS_SCENE_DISCARD && LUK_G12_FIX
    endActivity(terminating: true)
#else
    endActivity()
#endif
  }

#if LUK_LYRICS_DIAGNOSTICS || LUK_LYRICS_SCENE_DISCARD
  @objc private func sceneDisconnected(_ notification: Notification) {
    guard let scene = notification.object as? UIScene else { return }
    handleDisconnect(scene, source: "notification")
  }

  private func handleDisconnect(_ scene: UIScene, source: String) {
    guard scene is UIWindowScene, scene.session.role == .windowApplication else { return }
#if LUK_LYRICS_DIAGNOSTICS
    LukLyricsTrace.record("scene.disconnect.begin", scene: scene.session, detail: "source=\(source)")
#endif
#if LUK_LYRICS_SCENE_DISCARD
#if LUK_G12_FIX
    // 代理和系统通知可能先后到达。重复通知只复查第一次冻结的活动集合。
    if let check = sceneDiscard.pendingCheck(for: scene.session.persistentIdentifier) {
      recheckClosedScene(check, source: source)
      return
    }
#endif
    let ids = sceneActivityIDs(otherSceneActivities())
    let result = sceneDiscard.disconnect(scene.session.persistentIdentifier, role: scene.session.role, ids: ids)
#endif
#if LUK_LYRICS_DIAGNOSTICS
#if LUK_LYRICS_SCENE_DISCARD && LUK_G12_FIX
    LukLyricsTrace.record("scene.disconnected", activity, scene: scene.session,
      detail: "ids=\(ids.count) check=\(sceneDiscard.pendingCheck != nil) open=\(openWindowIDs.count) result=\(result.rawValue)")
#else
    LukLyricsTrace.record("scene.disconnected", activity, scene: scene.session)
#endif
#endif
#if LUK_LYRICS_SCENE_DISCARD && LUK_G12_FIX
    guard result == .ready, let check = sceneDiscard.pendingCheck else { return }
    // 断开通知发出时，UIKit 可能已经移除了最后的会话。不要把首次检查推迟到下轮主队列。
    recheckClosedScene(check, source: "disconnect")
    guard sceneDiscard.pendingCheck == check else { return }
    // 主队列在退出前可能不再排空，当前 run loop 仍有机会处理 UIKit 更新后的窗口集合。
    RunLoop.main.perform(inModes: [.common]) { [weak self] in
      self?.recheckClosedScene(check, source: "runLoop")
    }
    // perform 可能仍在 UIKit 更新会话集合之前。取本轮尾部的状态，不等下一次主队列调度。
    let phases = CFRunLoopActivity.beforeWaiting.rawValue | CFRunLoopActivity.exit.rawValue
    let observer = CFRunLoopObserverCreateWithHandler(nil, phases, false, 0) { [weak self] _, phase in
      guard let self, self.sceneDiscard.pendingCheck == check else { return }
      self.recheckClosedScene(check, source: phase == .exit ? "loopExit" : "beforeWaiting")
    }
    CFRunLoopAddObserver(CFRunLoopGetMain(), observer, CFRunLoopMode.commonModes)
    DispatchQueue.main.async { [weak self] in self?.recheckClosedScene(check, source: "main") }
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.02) { [weak self] in
      self?.recheckClosedScene(check, source: "delayed")
    }
    if let cleanup = sceneDiscard.cleanup {
      for delay in [0.08, 0.25] {
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
          guard let self, self.sceneDiscard.cleanup?.ticket == cleanup.ticket,
                self.sceneDiscard.pendingCheck == check else { return }
          self.recheckClosedScene(check, source: "cleanup")
        }
      }
    }
#if LUK_LYRICS_DIAGNOSTICS
    LukLyricsTrace.record("scene.discard.queued", activity, detail: "checkID=\(check)")
#endif
#endif
  }

#endif
#if LUK_LYRICS_SCENE_DISCARD
  @objc private func sceneConnecting(_ notification: Notification) {
    guard let scene = notification.object as? UIWindowScene else { return }
    sceneDiscard.willConnect(role: scene.session.role)
#if LUK_G12_FIX
    if scene.session.role == .windowApplication, let cleanup = sceneDiscard.cleanup {
      finishSceneCleanup(cleanup.ticket, reason: "connect")
    }
#endif
  }

  private func otherSceneActivities() -> [Activity<LukLyricsActivity>] {
#if LUK_G12_FIX
    // 单活动时本地句柄已足够。缺少句柄或存在其他候选时仍向系统复核。
    if Self.endings.onlyLocal(activity?.id) { return [] }
#endif
    return Activity<LukLyricsActivity>.activities
  }

  private func sceneActivityIDs(_ listed: [Activity<LukLyricsActivity>]) -> Set<String> {
    func item(_ value: Activity<LukLyricsActivity>) -> LukLyricsSceneDiscard.Item {
      (value.id, value.attributes.session, value.activityState)
    }
    return sceneDiscard.ids(local: activity.map(item), listed: listed.map(item), retiring: retiring)
  }

  @objc private func sceneDiscarded(_ notification: Notification) {
    guard let event = notification.object as? LukLyricsDiscardEvent, event.role == .windowApplication else { return }
    let listed = otherSceneActivities()
    let currentIDs = sceneActivityIDs(listed)
    var matched = sceneDiscard.take(event.id, role: event.role, current: currentIDs)
#if LUK_G12_FIX
    // 系统丢弃原会话时仍可能列出它自己。其他主窗口仍在使用活动时只消费旧快照。
    if !matched.isEmpty, openWindowIDs.contains(where: { $0 != event.id }) ||
      UIApplication.shared.connectedScenes.contains(where: {
        $0.session.role == .windowApplication && $0.session.persistentIdentifier != event.id
      }) {
      matched.removeAll()
    }
#endif
#if LUK_LYRICS_DIAGNOSTICS
    LukLyricsTrace.record("scene.discard.checked", activity, detail: "scene=\(event.id) matched=\(matched.count)")
#endif
    guard !matched.isEmpty else { return }
    // 只撤销匹配句柄的观察和发布。新句柄及其解锁恢复意图继续由原流程管理。
    if let current = activity, matched.remove(current.id) != nil {
      resumeAfterUnlock = false
      detachActivity()
      if event.claim(current.id) { retire(current, onDiscard: true) }
      notify()
    }
    for item in listed where matched.contains(item.id) && event.claim(item.id) {
      retire(item, onDiscard: true)
    }
  }

#if LUK_G12_FIX
  private var openWindowIDs: Set<String> {
    Set(UIApplication.shared.openSessions.compactMap {
      $0.role == .windowApplication ? $0.persistentIdentifier : nil
    })
  }

  private func observeForegroundWindow() {
    let foreground = UIApplication.shared.connectedScenes.compactMap { scene -> String? in
      guard scene is UIWindowScene, scene.session.role == .windowApplication,
            scene.activationState == .foregroundActive else { return nil }
      return scene.session.persistentIdentifier
    }
    let open = openWindowIDs
    sceneDiscard.observeWindows(foreground: foreground, open: open)
#if LUK_LYRICS_DIAGNOSTICS
    LukLyricsTrace.record("scene.windows", activity,
      detail: "foreground=\(foreground.count) open=\(open.count) matched=\(foreground.contains(where: open.contains))")
#endif
  }

  @objc private func sceneDeactivating(_ notification: Notification) {
    // 系统可能在进入后台前就撤下打开记录。只补记已激活的同一主窗口，不在这里结束活动。
    guard let scene = notification.object as? UIWindowScene, scene.session.role == .windowApplication else { return }
    observeForegroundWindow()
    sceneDiscard.observeBackground(scene.session.persistentIdentifier, open: openWindowIDs)
  }

  // 播放交接在暂停或画中画时可能根本没启动，且 detachActivity 会在 end 之前释放它。
  // 只覆盖这次退后台的首秒。普通后台、过期或重连均不构成结束实时活动的依据。
  private func beginSceneCleanup(_ scene: UISceneSession) {
    guard let activity, let ticket = sceneDiscard.beginCleanup(scene.persistentIdentifier,
      local: (activity.id, activity.attributes.session, activity.activityState), retiring: retiring) else { return }
    cleanupTask = UIApplication.shared.beginBackgroundTask(withName: "LukMusic.LyricsCleanup") { [weak self] in
      self?.finishSceneCleanup(ticket, reason: "expired")
    }
#if LUK_LYRICS_DIAGNOSTICS
    LukLyricsTrace.record("scene.cleanup.begin", activity, scene: scene,
      detail: "granted=\(cleanupTask != .invalid) playing=\(timeline.speed > 0) desktop=\(picture.desktopLyrics)")
#endif
    guard cleanupTask != .invalid else {
      finishSceneCleanup(ticket, reason: "denied")
      return
    }
    // 断开后 Flutter 可能先释放插件。保留观察者至票据失效，重连时立即解除持有。
    let timer = Timer(timeInterval: 1, repeats: false) { _ in
      self.finishSceneCleanup(ticket, reason: "timeout")
    }
    cleanupTimer = timer
    RunLoop.main.add(timer, forMode: .common)
  }

  private func finishSceneCleanup(_ ticket: UUID, reason: String) {
    guard sceneDiscard.finishCleanup(ticket) else { return }
    cleanupTimer?.invalidate()
    cleanupTimer = nil
    let task = cleanupTask
    cleanupTask = .invalid
#if LUK_LYRICS_DIAGNOSTICS
    LukLyricsTrace.record("scene.cleanup.finish", activity, detail: "reason=\(reason)")
#endif
    if task != .invalid { UIApplication.shared.endBackgroundTask(task) }
  }

  private func recheckClosedScene(_ check: UUID, source: String) {
#if LUK_LYRICS_DIAGNOSTICS
    LukLyricsTrace.record("scene.discard.enter", activity, detail: "checkID=\(check) source=\(source)")
#endif
    guard sceneDiscard.pendingCheck == check else {
#if LUK_LYRICS_DIAGNOSTICS
      LukLyricsTrace.record("scene.discard.rejected", activity, detail: "checkID=\(check) reason=invalidated")
#endif
      return
    }
    let app = UIApplication.shared
    let open = app.openSessions.contains { $0.role == .windowApplication }
    let connected = app.connectedScenes.contains { $0.session.role == .windowApplication }
    let scene = sceneDiscard.closedScene(for: check, hasOpenWindow: open, hasConnectedWindow: connected)
#if LUK_LYRICS_DIAGNOSTICS
    LukLyricsTrace.record("scene.discard.recheck", activity,
      detail: "open=\(open) connected=\(connected) closed=\(scene != nil) checkID=\(check) source=\(source)")
#endif
    // 同步复用系统丢弃通知的匹配与认领。各观察者分离自己的句柄，同一活动只提交一次。
    guard let scene else { return }
    let event = LukLyricsDiscardEvent(id: scene, role: .windowApplication)
    NotificationCenter.default.post(name: LukLyricsDiscardEvent.notification, object: event)
  }
#endif
#endif
  @objc private func sceneEnteredBackground(_ notification: Notification) {
#if LUK_LYRICS_SCENE_DISCARD && LUK_G12_FIX
    if let scene = notification.object as? UIWindowScene, scene.session.role == .windowApplication {
      let open = openWindowIDs
      sceneDiscard.observeBackground(scene.session.persistentIdentifier, open: open)
#if LUK_LYRICS_DIAGNOSTICS
      LukLyricsTrace.record("scene.background.windows", activity, scene: scene.session,
        detail: "open=\(open.count) matched=\(open.contains(scene.session.persistentIdentifier))")
#endif
      beginSceneCleanup(scene.session)
    }
#endif
#if LUK_LYRICS_DIAGNOSTICS
    LukLyricsTrace.record("scene.background", activity, scene: (notification.object as? UIScene)?.session)
#endif
    // 画中画仍在前台时，播放器所在场景可先于应用进入后台。
    guard desktopActive || picture.desktopLyrics, let scene = notification.object as? UIWindowScene,
          scene.session.role == .windowApplication else { return }
    refreshVisibleLyrics(preferSample: true)
  }

  @objc private func sceneActivated(_ notification: Notification) {
    guard let scene = notification.object as? UIWindowScene else { return }
#if LUK_LYRICS_SCENE_DISCARD
#if LUK_G12_FIX
    let open = openWindowIDs.contains(scene.session.persistentIdentifier)
    sceneDiscard.activate(scene.session.persistentIdentifier, role: scene.session.role, observedOpen: open)
    if scene.session.role == .windowApplication, notification.name == UIScene.didActivateNotification {
      observeForegroundWindow()
    }
    if scene.session.role == .windowApplication, let cleanup = sceneDiscard.cleanup {
      finishSceneCleanup(cleanup.ticket, reason: "foreground")
    }
#else
    sceneDiscard.activate(scene.session.persistentIdentifier, role: scene.session.role)
#endif
#endif
#if LUK_LYRICS_DIAGNOSTICS
    LukLyricsTrace.record("scene.foreground", activity, scene: scene.session, detail: notification.name.rawValue)
#endif
    picture.returnToInline(in: scene)
  }

  private func refreshVisibleLyrics(preferSample: Bool = false) {
    guard keepLyricsOnLock, ready, activity != nil else { return }
#if LUK_G10_FIX && LUK_G12_FIX
    // 桌面条启动和主窗口退后台可能同时到达。补采不能取消锁屏等场景要求的完整刷新。
    if preferSample, pendingRefresh != nil { return }
#endif
    pendingRefresh?.cancel()
    let work = DispatchWorkItem { [weak self] in
      guard let self else { return }
      self.pendingRefresh = nil
      guard self.ready, self.activity != nil, self.keepLyricsOnLock else { return }
#if LUK_G10_FIX && LUK_G12_FIX
      if preferSample, self.timeline.measuredLyrics, self.timeline.speed > 0,
         let activity = self.activity, activity.activityState == .active {
        let content = activity.content
        // 已确认的当前行仍在播放时，补采实测位置。换行、变速、偏差过大仍走普通发布。
        if self.updates.canSampleIsland(reported: content.state, reportedDate: content.staleDate, at: Date()) {
#if LUK_LYRICS_DIAGNOSTICS
          LukLyricsTrace.record("activity.desktop.sample", activity)
#endif
          self.channel.invokeMethod("sample", arguments: ["key": self.timeline.key])
          return
        }
      }
#endif
      self.channel.invokeMethod("refresh", arguments: [:])
    }
    pendingRefresh = work
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.25, execute: work)
  }

  private func restoreActivity() {
    retirePreviousProcessActivities()
    guard !waitingForUnlock else { return }
    func usable(_ item: Activity<LukLyricsActivity>) -> Bool {
      !Self.shouldRetireActivity(session: item.attributes.session) && !retiring.contains(item.id)
        && (item.activityState == .active || item.activityState == .stale)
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

  private func retirePreviousProcessActivities() {
    // 新进程没有继续播放旧会话；保留同进程前后台切换时仍在使用的活动。
    for item in Activity<LukLyricsActivity>.activities where Self.shouldRetireActivity(session: item.attributes.session) {
#if LUK_LYRICS_DIAGNOSTICS
      LukLyricsTrace.record("end.previousProcess", item)
#endif
      retire(item)
    }
  }

  private func observe(_ current: Activity<LukLyricsActivity>) {
#if LUK_LYRICS_SCENE_DISCARD && LUK_G12_FIX
    Self.endings.observe(current.id)
    observeForegroundWindow()
#endif
    publication?.cancel(); publication = nil
    updates.restore(current.content.state, staleDate: current.content.staleDate)
    dismissed = false
    resumeAfterUnlock = false
    activity = current
    observation?.cancel()
    observation = Task { @MainActor [weak self] in
      for await status in current.activityStateUpdates {
#if LUK_LYRICS_DIAGNOSTICS
        LukLyricsTrace.record("activity.state", current, detail: "event=\(status)")
#endif
        guard !Task.isCancelled, let self, self.activity?.id == current.id else { return }
        if status == .ended || status == .dismissed {
#if LUK_LYRICS_SCENE_DISCARD && LUK_G12_FIX
          Self.endings.ended(current.id)
#endif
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

  private func endActivity(terminating: Bool = false) {
#if LUK_LYRICS_DIAGNOSTICS
    LukLyricsTrace.record("end.local", activity)
#endif
    // 系统枚举和本地句柄可能暂时不一致，两边都要收回。retire 按活动 ID 去重。
    if let current = activity {
      detachActivity()
      retire(current, onDiscard: terminating)
    }
    for item in Activity<LukLyricsActivity>.activities {
#if LUK_LYRICS_DIAGNOSTICS
      LukLyricsTrace.record("end.enumerated", item)
#endif
      retire(item, onDiscard: terminating)
    }
#if LUK_LYRICS_DIAGNOSTICS
    LukLyricsTrace.record("end.enumerationComplete")
#endif
    notify()
  }

  @discardableResult
  static func submitRetirement(onDiscard: Bool, _ end: @escaping @MainActor () async -> Void) -> Task<Void, Never> {
#if LUK_LYRICS_SCENE_DISCARD && LUK_G12_FIX && compiler(>=6.2)
    // 丢弃回调里直接执行到首次挂起，避免排在退后台的更新回执之后。不能在此等待系统返回。
    if onDiscard, #available(iOS 26.0, *) {
      return Task.immediate(operation: end)
    }
#endif
    return Task { @MainActor in await end() }
  }

  private func retire(_ old: Activity<LukLyricsActivity>, onDiscard: Bool = false) {
#if LUK_LYRICS_DIAGNOSTICS
    LukLyricsTrace.record("retire.candidate", old, detail: "inFlight=\(retiring.contains(old.id))")
#endif
#if LUK_LYRICS_SCENE_DISCARD && LUK_G12_FIX
    // 终止时允许接管还排在主队列、尚未调用 end 的普通关闭。
    guard !Self.endings.hasStarted(old.id), old.activityState != .dismissed,
          retiring.insert(old.id).inserted || Self.endings.terminating else { return }
#else
    guard old.activityState != .dismissed, retiring.insert(old.id).inserted else { return }
#endif
#if LUK_LYRICS_DIAGNOSTICS
    LukLyricsTrace.record("retire.submitted", old, detail: "discard=\(onDiscard)")
#endif
    Self.submitRetirement(onDiscard: onDiscard) { [weak self] in
#if LUK_LYRICS_SCENE_DISCARD && LUK_G12_FIX
      guard Self.endings.claim(old.id) else {
        self?.retiring.remove(old.id)
        return
      }
#endif
#if LUK_LYRICS_DIAGNOSTICS
      LukLyricsTrace.record("retire.task.begin", old)
      LukLyricsTrace.record("activity.end.call", old)
#endif
      await old.end(ActivityContent(state: .retired, staleDate: nil), dismissalPolicy: .immediate)
#if LUK_LYRICS_SCENE_DISCARD && LUK_G12_FIX
      Self.endings.finish(old.id, onDiscard: onDiscard)
#endif
#if LUK_LYRICS_DIAGNOSTICS
      LukLyricsTrace.record("activity.end.return", old)
#endif
      guard let self else { return }
      self.retiring.remove(old.id)
#if LUK_LYRICS_SCENE_DISCARD && LUK_G12_FIX
      if let cleanup = self.sceneDiscard.cleanup, cleanup.activity == old.id {
        self.finishSceneCleanup(cleanup.ticket, reason: "end")
      }
#endif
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
    let now = ProcessInfo.processInfo.systemUptime
    let row = timeline.activityDisplay(at: now)
    var deadline = timeline.activityDeadline(at: now).map { timestamp.addingTimeInterval($0 - now) }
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
      line: line, detail: visible(row.detail), playing: timeline.speed > 0,
      cardLyrics: cardLyrics, playback: playback,
      islandStart: cursor.map { $0 / step * step } ?? timeline.islandStart(for: row, at: now),
      islandCursor: cursor ?? timeline.islandCursor(for: row, at: now), islandMotion: motion)
    if #available(iOS 18.0, *), keepLyricsOnLock, state.playing {
      // 压缩前计入新字段的大小，避免长歌超出实时活动的内容上限。
      state.displayUntil = updates.nextDisplayDeadline(at: timestamp, scheduled: true, playing: state.playing,
                                                      keepLyricsOnLock: keepLyricsOnLock, measured: timeline.measuredLyrics)
      scheduleCache.attach(to: &state, timeline: timeline, uptime: now, date: timestamp)
      if state.lyricSchedule != nil, let fallback = timeline.islandFallbackDeadline(at: now) {
        let due = timestamp.addingTimeInterval(fallback - now)
        deadline = min(deadline ?? due, due)
      }
    } else {
      scheduleCache = LukActivityScheduleCache()
    }
    if state.lyricSchedule == nil {
      state.displayUntil = updates.nextDisplayDeadline(at: timestamp, scheduled: false, playing: state.playing,
                                                      keepLyricsOnLock: keepLyricsOnLock)
    }
#if LUK_G10_FIX
    if #available(iOS 18.0, *), keepLyricsOnLock {
      state.attachIslandInterval(from: timeline, at: now)
      // 近期视图按换句截止补取。播放器停送后，已有定时器交付整份排程。
      if let live = state.liveSamples {
        deadline = live ? timeline.activityDeadline(at: now).map { timestamp.addingTimeInterval($0 - now) } : state.displayUntil
      }
    }
#endif
    // 逐句截止仍用于补采播放器位置。长句、无歌词和暂停时也给系统一个收尾时机。
    if let until = state.displayUntil { deadline = min(deadline ?? until, until) }
    return ActivityContent(state: state, staleDate: deadline)
  }

  private func publish(force: Bool = false) {
#if LUK_LYRICS_SCENE_DISCARD && LUK_G12_FIX
    guard !Self.endings.terminating else { return }
#endif
    guard let current = activity, !timeline.key.isEmpty else { return }
    guard !shouldSuspend else { retireForLock(); return }
    if timeline.takeSampleRequest(at: ProcessInfo.processInfo.systemUptime) {
      channel.invokeMethod("sample", arguments: ["key": timeline.key])
      return
    }
    let timestamp = Date()
    let sample = currentContent(at: timestamp)
    let reported = current.content
#if LUK_G10_FIX && LUK_G12_FIX
    let preferIslandClock = picture.desktopLyrics || UIApplication.shared.applicationState != .active
    let state = updates.resumingIsland(sample.state, reported: reported.state, at: timestamp, force: force)
#else
    let preferIslandClock = false
    let state = sample.state
#endif
    guard let ticket = updates.request(state, staleDate: sample.staleDate,
      reported: reported.state, reportedDate: reported.staleDate, now: timestamp, force: force,
      preferIslandClock: preferIslandClock) else { return }
#if LUK_G10_FIX && LUK_G12_FIX
    let content = ActivityContent(state: state, staleDate: updates.islandDeadline ?? sample.staleDate)
#else
    let content = sample
#endif
    publication?.cancel()
    publication = Task { @MainActor [weak self] in
      guard !Task.isCancelled, self?.activity?.id == current.id else { return }
#if LUK_LYRICS_DIAGNOSTICS
#if LUK_G10_FIX && LUK_G12_FIX
      LukLyricsTrace.record("activity.update.call", current,
        detail: "ticket=\(ticket) date=\(timestamp.timeIntervalSinceReferenceDate) \(content.state.islandTrace) " +
          "staleAt=\(content.staleDate?.timeIntervalSinceReferenceDate ?? 0) preferClock=\(preferIslandClock) force=\(force) " +
          "echoRow=\(reported.state.islandMotion?.lineIndex ?? -1) echoTarget=\(reported.state.islandMotion?.fraction ?? -1) " +
          "echoPlaying=\(reported.state.playing) echoUntil=\(reported.state.displayUntil?.timeIntervalSinceReferenceDate ?? 0)")
#else
      LukLyricsTrace.record("activity.update.call", current, detail: "ticket=\(ticket)")
#endif
#endif
      if #available(iOS 17.2, *) {
        await current.update(content, timestamp: timestamp)
      } else {
        await current.update(content)
      }
#if LUK_LYRICS_DIAGNOSTICS
      LukLyricsTrace.record("activity.update.return", current, detail: "ticket=\(ticket)")
#endif
#if LUK_LYRICS_SCENE_DISCARD && LUK_G12_FIX
      // 取消的是更新票号。窗口检查仍以断开快照和当前所有权为准。
      if let check = self?.sceneDiscard.pendingCheck { self?.recheckClosedScene(check, source: "update") }
#endif
      guard !Task.isCancelled, let self, self.activity?.id == current.id else { return }
      self.updates.finish(ticket)
      self.publication = nil
      // 等待期间可能跨过多句，直接发布最新播放器样本。
      self.publish()
    }
  }
}

#if LUK_LYRICS_SCENE_DISCARD && LUK_G12_FIX
extension LukSystemLyricsPlugin: FlutterSceneLifeCycleDelegate {
  func sceneDidDisconnect(_ scene: UIScene) {
    handleDisconnect(scene, source: "flutter")
  }
}
#endif
