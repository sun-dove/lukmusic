import AVKit
import CoreMedia
import CoreText
import UIKit

private final class LukLyricsCanvas: UIView {
  override class var layerClass: AnyClass { AVSampleBufferDisplayLayer.self }
  var videoLayer: AVSampleBufferDisplayLayer { layer as! AVSampleBufferDisplayLayer }
}

final class LukLyricsPicture: NSObject, AVPictureInPictureControllerDelegate, AVPictureInPictureSampleBufferPlaybackDelegate {
  private var canvas = LukLyricsCanvas()
  private var layer: AVSampleBufferDisplayLayer { canvas.videoLayer }
  private var controller: AVPictureInPictureController?
  private weak var preview: UIViewController?
  private var observation: NSKeyValueObservation?
  private var desktopStartAttempts = 0
  private var inlineDesktop = false
  private var restoringInline = false
  private var closeRequested = false
  private var startTimeout: DispatchWorkItem?
  private var stopTimeout: DispatchWorkItem?
  private var pendingPause: DispatchWorkItem?
  private var timebase: CMTimebase?
  private var starting = false
  private var stopping = false
  var changed: ((String?) -> Void)?
  var command: ((String, Double?, @escaping (Bool) -> Void) -> Void)?
  var timeline: (() -> LukLyricsTimeline)?
  private(set) var active = false
  private(set) var desktopLyrics = false
  var hideDesktopInPlayer = false
  private var hiddenInline: Bool { inlineDesktop && hideDesktopInPlayer }
  var inlineHeight: CGFloat { inlineDesktop && !hiddenInline && !active ? canvas.bounds.height : 0 }
  var prepared: Bool { controller != nil }
  var possible: Bool { controller?.isPictureInPicturePossible == true }
  var phase: String {
    if stopping && restoringInline && !closeRequested { return "restoring" }
    if stopping { return "stopping" }
    if active { return "active" }
    if starting { return "starting" }
    if inlineDesktop && (possible || (hiddenInline && startTimeout == nil)) { return "inline" }
    if prepared { return possible ? "ready" : "preparing" }
    return "idle"
  }
  private(set) var frames = 0
  private struct Frame: Equatable {
    let title: String
    let row: LukLyricsDisplay
    let style: LukLyricsStyle
    let desktopCursor: Int?
    let desktopProgress: Double?
  }
  private var lastImage: Frame?
  private var sweepStart: (revision: Int, progress: Double)?
  private var fontPath: String?
  private var graphicsFont: CGFont?

  private func prepare() -> AVPictureInPictureController? {
    guard AVPictureInPictureController.isPictureInPictureSupported(), controller == nil else { return nil }
    var base: CMTimebase?
    guard CMTimebaseCreateWithSourceClock(allocator: kCFAllocatorDefault,
          sourceClock: CMClockGetHostTimeClock(), timebaseOut: &base) == noErr, let base else { return nil }
    timebase = base
    frames = 0
    layer.controlTimebase = base
    layer.videoGravity = .resizeAspect
    let source = AVPictureInPictureController.ContentSource(sampleBufferDisplayLayer: layer, playbackDelegate: self)
    let picture = AVPictureInPictureController(contentSource: source)
    picture.delegate = self
    controller = picture
    return picture
  }

  func showDesktop(from parent: UIViewController) -> Bool {
    prepareDesktop(from: parent, inline: false)
  }

  func prepareInlineDesktop(from parent: UIViewController) -> Bool {
    prepareDesktop(from: parent, inline: true)
  }

  static func placeDesktopCanvas(_ canvas: UIView, in container: UIView, behindPlayer: Bool) {
    // 保留 AVKit 的有尺寸、在窗内的视频源，切出播放器时系统可以继续自动弹出。
    if behindPlayer { container.insertSubview(canvas, at: 0) }
    else { container.addSubview(canvas) }
    canvas.isHidden = false
  }

  static func desktopCanvasFrame(in safe: CGRect, size: CGSize, bottomAligned: Bool) -> CGRect {
    let width = min(safe.width - 24, 400)
    let height = width * size.height / size.width
    return CGRect(x: safe.midX - width / 2, y: bottomAligned ? safe.maxY - height - 8 : safe.minY + 8,
                  width: width, height: height)
  }

  private func prepareDesktop(from parent: UIViewController, inline: Bool) -> Bool {
    guard let window = parent.viewIfLoaded?.window, let picture = prepare() else { return false }
    desktopLyrics = true
    inlineDesktop = inline
    desktopStartAttempts = 0
    picture.requiresLinearPlayback = true
    if inline {
      picture.canStartPictureInPictureAutomaticallyFromInline = true
#if LUK_PERSONAL_LYRICS
      // 个人预览仅在系统支持精简样式时隐藏横条中央的播放控件。
      if picture.responds(to: NSSelectorFromString("setControlsStyle:")) {
        picture.setValue(1, forKey: "controlsStyle")
      }
#endif
    }
    let safe = window.bounds.inset(by: window.safeAreaInsets)
    let bottomAligned = inline && !hiddenInline
    canvas.frame = Self.desktopCanvasFrame(in: safe, size: desktopFrameSize, bottomAligned: bottomAligned)
    if inline {
      canvas.autoresizingMask = [bottomAligned ? .flexibleTopMargin : .flexibleBottomMargin,
                                 .flexibleLeftMargin, .flexibleRightMargin]
      canvas.layer.cornerRadius = 8
      canvas.clipsToBounds = true
    }
    canvas.isUserInteractionEnabled = false
    Self.placeDesktopCanvas(canvas, in: window, behindPlayer: hiddenInline)
    refresh(force: true)
    observation = picture.observe(\.isPictureInPicturePossible, options: [.initial, .new]) { [weak self] picture, _ in
      // 首帧入队时 AVKit 可能连续报告可用、不可用、可用。等状态稳定后再请求。
      DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { [weak self, weak picture] in
        guard let self, let picture, self.controller === picture else { return }
        if inline {
          if !self.active && !self.starting && !self.stopping { self.changed?(nil) }
        } else {
          self.startDesktopWhenReady(picture)
        }
      }
    }
    watchStart(picture)
    return true
  }

  private func watchStart(_ picture: AVPictureInPictureController) {
    startTimeout?.cancel()
    let timeout = DispatchWorkItem { [weak self, weak picture] in
      guard let self, let picture, self.controller === picture, !self.active else { return }
      // 前台已经准备好的横条可以一直等待，不计入系统启动耗时。
      if self.inlineDesktop && !self.starting,
         self.possible || self.canvas.window?.windowScene?.activationState != .foregroundActive { return }
      picture.stopPictureInPicture()
      self.releasePreview(self.stopping ? nil : "桌面歌词启动超时，请重试")
    }
    startTimeout = timeout
    DispatchQueue.main.asyncAfter(deadline: .now() + 8, execute: timeout)
  }

  func presentDesktop() -> Bool {
    guard inlineDesktop, let picture = controller, possible, !active, !starting, !stopping else { return false }
    starting = true
    watchStart(picture)
    picture.startPictureInPicture()
    return true
  }

  static func shouldReturnOnForeground(hidden: Bool, state: UIScene.ActivationState) -> Bool {
    // willEnterForeground 发出时场景仍可能处于后台，只有可见内嵌条需要等待激活。
    hidden || state == .foregroundActive
  }

  func returnToInline(in scene: UIWindowScene) {
    guard inlineDesktop, canvas.window?.windowScene === scene,
          Self.shouldReturnOnForeground(hidden: hiddenInline, state: scene.activationState),
          let picture = controller, !closeRequested else { return }
    if hiddenInline { canvas.superview?.sendSubviewToBack(canvas) }
    guard active || starting || stopping || picture.isPictureInPictureActive else {
      if !hiddenInline { watchStart(picture) }
      return
    }
    restoringInline = true
    // AVKit 收窗期间临时撤掉可见的返回目标，didStop 后再恢复窗内视频源。
    if hiddenInline { canvas.isHidden = true }
    guard !stopping else { return }
    watchStop(picture)
    if picture.isPictureInPictureActive { picture.stopPictureInPicture() }
  }

  private func startDesktopWhenReady(_ picture: AVPictureInPictureController) {
    guard controller === picture, desktopLyrics, !stopping, !active, !starting,
          picture.isPictureInPicturePossible, desktopStartAttempts < 2 else { return }
    desktopStartAttempts += 1
    starting = true
    changed?(nil)
    picture.startPictureInPicture()
    // 启动被系统静默忽略时不会收到 willStart，也不会收到失败回调。
    DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self, weak picture] in
      guard let self, let picture, self.controller === picture, self.observation != nil,
            !picture.isPictureInPictureActive else { return }
      if self.stopping { self.releasePreview(); return }
      self.starting = false
      self.startDesktopWhenReady(picture)
    }
  }

  func show(from parent: UIViewController) -> Bool {
    guard let picture = prepare() else { return false }
    let panel = UIViewController()
    panel.view.backgroundColor = .systemBackground
    let start = UIButton(type: .system, primaryAction: UIAction(title: "开启画中画歌词") { [weak self] _ in
      guard let self, self.possible, !self.starting else { return }
      self.starting = true
      self.changed?(nil)
      self.controller?.startPictureInPicture()
    })
    let close = UIButton(type: .system, primaryAction: UIAction(title: "返回播放器") { [weak self] _ in self?.stop() })
    let stack = UIStackView(arrangedSubviews: [canvas, start, close])
    stack.axis = .vertical; stack.spacing = 14; stack.translatesAutoresizingMaskIntoConstraints = false
    panel.view.addSubview(stack)
    NSLayoutConstraint.activate([
      stack.leadingAnchor.constraint(equalTo: panel.view.safeAreaLayoutGuide.leadingAnchor, constant: 20),
      stack.trailingAnchor.constraint(equalTo: panel.view.safeAreaLayoutGuide.trailingAnchor, constant: -20),
      stack.centerYAnchor.constraint(equalTo: panel.view.centerYAnchor),
      canvas.heightAnchor.constraint(equalTo: canvas.widthAnchor, multiplier: 0.42),
    ])
    panel.modalPresentationStyle = .formSheet
    panel.isModalInPresentation = true
    preview = panel
    start.isEnabled = false
    observation = picture.observe(\.isPictureInPicturePossible, options: [.initial, .new]) { [weak self, weak start] picture, _ in
      DispatchQueue.main.async {
        start?.isEnabled = picture.isPictureInPicturePossible
        start?.setTitle(picture.isPictureInPicturePossible ? "开启画中画歌词" : "系统暂时无法开启画中画", for: .normal)
        self?.changed?(nil)
      }
    }
    parent.present(panel, animated: true) { [weak self] in self?.refresh(force: true) }
    return true
  }

  func stop() {
    closeRequested = true
    restoringInline = false
    guard let picture = controller, active || starting || stopping || picture.isPictureInPictureActive else {
      releasePreview()
      return
    }
    watchStop(picture)
    if picture.isPictureInPictureActive { picture.stopPictureInPicture() }
  }

  enum CloseAction: Equatable { case retry, release, resumeInline }

  static func shouldRestoreInline(hidden: Bool, state: UIScene.ActivationState?,
                                  restoring: Bool, closeRequested: Bool) -> Bool {
    // 系统可能先通知收窗，再发送场景激活通知。在桌面点关闭仍按主动结束处理。
    !closeRequested && (restoring || (hidden && (state == .foregroundInactive || state == .foregroundActive)))
  }

  static func shouldRestorePictureInPictureUserInterface(hidden: Bool, state: UIScene.ActivationState?,
                                                          restoring: Bool, closeRequested: Bool) -> Bool {
    !(hidden && shouldRestoreInline(hidden: hidden, state: state, restoring: restoring,
                                    closeRequested: closeRequested))
  }

  private var shouldResumeInline: Bool {
    Self.shouldRestoreInline(hidden: hiddenInline, state: canvas.window?.windowScene?.activationState,
                             restoring: restoringInline, closeRequested: closeRequested)
  }

  static func closeAction(restore: Bool, active: Bool, retried: Bool) -> CloseAction {
    if active { return retried ? .release : .retry }
    return restore ? .resumeInline : .release
  }

  private func watchStop(_ picture: AVPictureInPictureController, retried: Bool = false) {
    guard stopTimeout == nil else { return }
    restoringInline = shouldResumeInline
    stopping = true
    pendingPause?.cancel()
    startTimeout?.cancel(); startTimeout = nil
    let timeout = DispatchWorkItem { [weak self, weak picture] in
      guard let self, let picture, self.controller === picture, self.stopping else { return }
      self.finishStop(picture, stillActive: picture.isPictureInPictureActive, retried: retried)
    }
    stopTimeout = timeout
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.8, execute: timeout)
    changed?(nil)
  }

  private func finishStop(_ picture: AVPictureInPictureController, stillActive: Bool, retried: Bool) {
    stopTimeout?.cancel(); stopTimeout = nil
    let restore = shouldResumeInline
    switch Self.closeAction(restore: restore, active: stillActive, retried: retried) {
    case .retry:
      // 系统有时在前台切换期间忽略首次收窗请求，最多再试一次。
      watchStop(picture, retried: true)
      if inlineDesktop { picture.canStartPictureInPictureAutomaticallyFromInline = false }
      picture.stopPictureInPicture()
    case .release:
      if hiddenInline && restore && stillActive {
        // 收窗回调迟到时保留系统会话，等待真正的 didStop，避免误关开关。
        canvas.isHidden = false
        picture.canStartPictureInPictureAutomaticallyFromInline = true
        active = true; stopping = false; starting = false
        changed?(nil)
        return
      }
      releasePreview()
    case .resumeInline:
      restoringInline = false
      active = false; stopping = false; starting = false
      picture.canStartPictureInPictureAutomaticallyFromInline = true
      if let window = canvas.superview {
        Self.placeDesktopCanvas(canvas, in: window, behindPlayer: hiddenInline)
      }
      refresh(force: true)
      if !hiddenInline { watchStart(picture) }
      changed?(nil)
    }
  }

  private func releasePreview(_ error: String? = nil) {
    starting = false; stopping = false; active = false
    startTimeout?.cancel(); startTimeout = nil
    stopTimeout?.cancel(); stopTimeout = nil
    inlineDesktop = false; restoringInline = false; closeRequested = false
    desktopLyrics = false
    pendingPause?.cancel(); pendingPause = nil
    observation = nil; controller?.delegate = nil
    controller?.contentSource = nil
    controller = nil
    preview?.dismiss(animated: true); preview = nil
    layer.flushAndRemoveImage(); canvas.removeFromSuperview(); layer.controlTimebase = nil
    // 旧预览的宽高约束和已结束的显示层均随本次会话释放。
    canvas = LukLyricsCanvas()
    sweepStart = nil
    timebase = nil; lastImage = nil; graphicsFont = nil; fontPath = nil; changed?(error)
  }

  func refresh(force: Bool = false) {
    guard let controller, let timebase, let timeline = timeline?() else { return }
    let now = ProcessInfo.processInfo.systemUptime
    let pos = CMTime(seconds: timeline.seconds(at: now), preferredTimescale: 600)
    if force || abs(CMTimebaseGetTime(timebase).seconds - pos.seconds) > 0.15 {
      CMTimebaseSetTime(timebase, time: pos)
    }
    if CMTimebaseGetRate(timebase) != timeline.speed {
      CMTimebaseSetRate(timebase, rate: timeline.speed)
    }
    let row = desktopLyrics ? timeline.desktopDisplay(at: now) : timeline.display(at: now)
    var progress = desktopLyrics ? timeline.desktopProgress(for: row, at: now) : nil
    if timeline.desktopRenderMode == nil, let target = progress, timeline.measuredLyrics, timeline.speed > 0, !force,
       let previous = lastImage, previous.row.line == row.line, let prior = previous.desktopProgress,
       target > prior {
      // 只在两次已收到的实测位置之间补帧，回拖、停播或换句立即落到新位置。
      if sweepStart?.revision != timeline.revision { sweepStart = (timeline.revision, prior) }
      let start = sweepStart?.progress ?? prior
      progress = start + (target - start) * min(1, max(0, now - timeline.observedAt) / 0.15)
    }
    let image = Frame(title: timeline.title, row: row, style: timeline.style,
                      desktopCursor: desktopLyrics && progress == nil ? timeline.islandCursor(for: row, at: now) : nil,
                      desktopProgress: progress)
    if force { controller.invalidatePlaybackState() }
    guard force || lastImage != image || layer.status == .failed else { return }
    if force || layer.status == .failed { layer.flush() }
    guard let sample = makeFrame(image, at: pos) else { return }
    layer.enqueue(sample)
    frames += 1
    lastImage = image
  }

  private func color(_ argb: UInt32?, fallback: UIColor) -> UIColor {
    guard let argb else { return fallback }
    func channel(_ shift: UInt32) -> CGFloat { CGFloat((argb >> shift) & 255) / 255 }
    return UIColor(red: channel(16), green: channel(8), blue: channel(0), alpha: channel(24))
  }

  private func font(_ style: LukLyricsStyle, size: CGFloat, bold: Bool) -> UIFont {
    if style.fontFile != fontPath {
      fontPath = style.fontFile
      graphicsFont = fontPath.flatMap { CGDataProvider(url: URL(fileURLWithPath: $0) as CFURL) }.flatMap { CGFont($0) }
    }
    if let graphicsFont { return CTFontCreateWithGraphicsFont(graphicsFont, size, nil, nil) as UIFont }
    if let family = style.fontFamily,
       let selected = UIFont(name: family == "IkPingFangSC" ? "PingFangSC-Regular" : family, size: size) { return selected }
    return .systemFont(ofSize: size, weight: bold ? .bold : .regular)
  }

  static let desktopSize = CGSize(width: 1080, height: 96)
  private static let desktopPadding: CGFloat = 36
  private static let defaultDesktop = DesktopStyle([:])
  private var desktopStyle = LukLyricsPicture.defaultDesktop
  var desktopFrameSize: CGSize { desktopStyle.size }

  private struct DesktopStyle: Equatable {
    let size: CGSize
    let font: UIFont
    let background: UIColor
    let current: UIColor
    let remaining: UIColor

    init(_ values: [String: Any]) {
      let value = (values["scale"] as? NSNumber)?.doubleValue ?? 1
      let scale = CGFloat(value.isFinite ? min(1.3, max(0.8, value)) : 1)
      let base = LukLyricsPicture.desktopSize
      size = CGSize(width: base.width, height: 2 * (base.height * scale / 2).rounded())
      font = .systemFont(ofSize: 48 * scale, weight: .medium)

      // 视频帧不透明。把带透明度的颜色覆在原横条底色上，再由实际亮度选字色。
      let argb = (values["backgroundColor"] as? NSNumber)?.uint32Value ?? 0
      let alpha = CGFloat(argb >> 24) / 255
      func channel(_ shift: UInt32, over base: CGFloat) -> CGFloat {
        alpha * CGFloat((argb >> shift) & 255) / 255 + (1 - alpha) * base
      }
      let red = channel(16, over: 0.16), green = channel(8, over: 0.11), blue = channel(0, over: 0.14)
      background = UIColor(red: red, green: green, blue: blue, alpha: 1)
      func linear(_ value: CGFloat) -> CGFloat {
        value <= 0.04045 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4)
      }
      let luminance = 0.2126 * linear(red) + 0.7152 * linear(green) + 0.0722 * linear(blue)
      // 预设深底用金黄和冰蓝。中间亮度收窄色阶，保证两种字与背景均有 4.5:1 对比度。
      if luminance < 0.145 {
        current = UIColor(red: 1, green: 0.94, blue: 0.21, alpha: 1)
        remaining = UIColor(red: 0.8, green: 0.96, blue: 1, alpha: 1)
      } else if luminance < 0.176 {
        current = UIColor(red: 1, green: 1, blue: 0.78, alpha: 1)
        remaining = UIColor(red: 0.93, green: 1, blue: 1, alpha: 1)
      } else if luminance < 0.183 {
        current = .black
        remaining = .white
      } else {
        current = .black
        remaining = luminance < 0.26 ? UIColor(red: 0, green: 0, blue: 0.16, alpha: 1)
          : UIColor(red: 0.05, green: 0.1, blue: 0.4, alpha: 1)
      }
    }
  }

  func setDesktopStyle(_ values: [String: Any]) {
    let next = DesktopStyle(values)
    guard next != desktopStyle else { return }
    desktopStyle = next
    guard desktopLyrics else { return }
    let bottom = canvas.frame.maxY
    canvas.frame.size.height = canvas.frame.width * next.size.height / next.size.width
    if inlineDesktop && !hiddenInline { canvas.frame.origin.y = bottom - canvas.frame.height }
    lastImage = nil
    refresh()
    if inlineDesktop && !active { changed?(nil) }
  }

  static func desktopLine(_ line: String, cursor: Int) -> String {
    let window = desktopWindow(line, cursor: cursor, font: defaultDesktop.font)
    return window.isEmpty ? "暂无歌词" : String(window)
  }

  private static func desktopWindow(_ line: String, cursor: Int, font: UIFont) -> Substring {
    let text = LukLyricsActivity.ContentState.islandText(line)
    let width = desktopSize.width - 2 * desktopPadding
    let capacity = Int(width / font.pointSize) - 1
    guard text.count > capacity,
          (text as NSString).size(withAttributes: [.font: font]).width > width else { return text[...] }
    let center = min(max(0, cursor), text.count)
    let start = min(max(0, center - capacity / 2), text.count - capacity)
    var window = text.dropFirst(start).prefix(capacity)
    if window.first == " " { window.removeFirst() }
    if window.last == " " { window.removeLast() }
    return window
  }

  func desktopText(_ row: LukLyricsDisplay, cursor: Int) -> NSAttributedString {
    let window = Self.desktopWindow(row.line, cursor: cursor, font: desktopStyle.font)
    let text = NSMutableAttributedString(string: window.isEmpty ? "暂无歌词" : String(window), attributes: [
      .font: desktopStyle.font, .foregroundColor: desktopStyle.current,
    ])
    guard let length = row.highlightedLength, !window.isEmpty else { return text }
    // 原时间轴提供的是原句 UTF-16 位置。折叠空白后再减掉横向移出的前缀。
    let sung = String(decoding: row.line.utf16.prefix(max(0, length)), as: UTF16.self)
    let end = LukLyricsActivity.ContentState.islandText(sung).utf16.count
    let start = window.startIndex.utf16Offset(in: window.base)
    let count = min(text.length, max(0, end - start))
    if count < text.length {
      text.addAttribute(.foregroundColor, value: desktopStyle.remaining,
                        range: NSRange(location: count, length: text.length - count))
    }
    return text
  }

  func drawDesktopRow(_ row: LukLyricsDisplay, cursor: Int, in rect: CGRect) {
    Self.drawDesktop(desktopText(row, cursor: cursor), background: desktopStyle.background, in: rect)
  }

  func drawDesktopSweep(_ line: String, progress: Double, in rect: CGRect) {
    let text = LukLyricsActivity.ContentState.islandText(line)
    guard !text.isEmpty, let context = UIGraphicsGetCurrentContext() else {
      drawDesktopRow(LukLyricsDisplay(line: line, detail: "", highlightedLength: nil), cursor: 0, in: rect)
      return
    }
    let label = NSMutableAttributedString(string: text, attributes: [
      .font: desktopStyle.font, .foregroundColor: desktopStyle.remaining,
    ])
    // 用整句排版所得的字形位置裁剪高亮层，保留英文比例字宽及组合字符。
    let layout = CTLineCreateWithAttributedString(label as CFAttributedString)
    let completed = min(text.count, max(0, Int(progress)))
    let index = text.index(text.startIndex, offsetBy: completed)
    let next = index == text.endIndex ? index : text.index(after: index)
    let left = CTLineGetOffsetForStringIndex(layout, index.utf16Offset(in: text), nil)
    let right = CTLineGetOffsetForStringIndex(layout, next.utf16Offset(in: text), nil)
    let edge = left + (right - left) * CGFloat(progress - Double(completed))
    let viewport = rect.insetBy(dx: Self.desktopPadding, dy: 0)
    let size = label.size()
    let shift = min(max(0, size.width - viewport.width), max(0, edge - viewport.width / 2))
    let origin = CGPoint(x: viewport.minX - shift, y: rect.midY - size.height / 2)
    context.saveGState()
    defer { context.restoreGState() }
    context.setFillColor(desktopStyle.background.cgColor)
    context.fill(rect)
    context.clip(to: viewport)
    label.draw(at: origin)
    context.clip(to: CGRect(x: origin.x, y: rect.minY, width: edge, height: rect.height))
    label.addAttribute(.foregroundColor, value: desktopStyle.current, range: NSRange(location: 0, length: label.length))
    label.draw(at: origin)
  }

  static func drawDesktop(_ line: String, in rect: CGRect) {
    let text = NSAttributedString(string: line, attributes: [
      .font: defaultDesktop.font, .foregroundColor: defaultDesktop.current,
    ])
    drawDesktop(text, background: defaultDesktop.background, in: rect, centered: true)
  }

  private static func drawDesktop(_ text: NSAttributedString, background: UIColor, in rect: CGRect,
                                  centered: Bool = false) {
    guard let context = UIGraphicsGetCurrentContext() else { return }
    context.saveGState()
    defer { context.restoreGState() }
    context.setFillColor(background.cgColor)
    context.fill(rect)
    let size = text.size()
    let scale = min(1, (rect.width - 2 * desktopPadding) / max(1, size.width))
    context.translateBy(x: centered ? rect.midX : rect.minX + desktopPadding, y: rect.midY)
    context.scaleBy(x: scale, y: scale)
    text.draw(at: CGPoint(x: centered ? -size.width / 2 : 0, y: -size.height / 2))
  }

  private func makeFrame(_ frame: Frame, at position: CMTime) -> CMSampleBuffer? {
    let w = desktopLyrics ? Int(desktopFrameSize.width) : 720
    let h = desktopLyrics ? Int(desktopFrameSize.height) : 304
    var buffer: CVPixelBuffer?
    let attrs = [kCVPixelBufferIOSurfacePropertiesKey as String: [:] as [String: Any]]
    guard CVPixelBufferCreate(nil, w, h, kCVPixelFormatType_32BGRA, attrs as CFDictionary, &buffer) == kCVReturnSuccess,
          let buffer else { return nil }
    CVPixelBufferLockBaseAddress(buffer, [])
    guard let context = CGContext(data: CVPixelBufferGetBaseAddress(buffer), width: w, height: h,
      bitsPerComponent: 8, bytesPerRow: CVPixelBufferGetBytesPerRow(buffer), space: CGColorSpaceCreateDeviceRGB(),
      bitmapInfo: CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.premultipliedFirst.rawValue) else {
      CVPixelBufferUnlockBaseAddress(buffer, []); return nil
    }
    let rect = CGRect(x: 0, y: 0, width: CGFloat(w), height: CGFloat(h))
    context.translateBy(x: 0, y: CGFloat(h)); context.scaleBy(x: 1, y: -1)
    UIGraphicsPushContext(context)
    if let progress = frame.desktopProgress {
      drawDesktopSweep(frame.row.line, progress: progress, in: rect)
    } else if let cursor = frame.desktopCursor {
      drawDesktopRow(frame.row, cursor: cursor, in: rect)
    } else {
      drawPreview(frame, in: rect, context: context)
    }
    UIGraphicsPopContext(); CVPixelBufferUnlockBaseAddress(buffer, [])
    var format: CMVideoFormatDescription?
    guard CMVideoFormatDescriptionCreateForImageBuffer(allocator: nil, imageBuffer: buffer, formatDescriptionOut: &format) == noErr,
          let format else { return nil }
    var timing = CMSampleTimingInfo(duration: .invalid, presentationTimeStamp: position, decodeTimeStamp: .invalid)
    var sample: CMSampleBuffer?
    guard CMSampleBufferCreateReadyWithImageBuffer(allocator: nil, imageBuffer: buffer, formatDescription: format,
          sampleTiming: &timing, sampleBufferOut: &sample) == noErr, let sample else { return nil }
    if let attachments = CMSampleBufferGetSampleAttachmentsArray(sample, createIfNecessary: true) {
      let dict = unsafeBitCast(CFArrayGetValueAtIndex(attachments, 0), to: CFMutableDictionary.self)
      CFDictionarySetValue(dict, Unmanaged.passUnretained(kCMSampleAttachmentKey_DisplayImmediately).toOpaque(),
                           Unmanaged.passUnretained(kCFBooleanTrue).toOpaque())
    }
    return sample
  }

  private func drawPreview(_ frame: Frame, in rect: CGRect, context: CGContext) {
    context.setFillColor(UIColor.black.cgColor)
    context.fill(rect)
    context.setFillColor(color(frame.style.background, fallback: UIColor(white: 0.08, alpha: 1)).cgColor)
    context.fill(rect)
    let paragraph = NSMutableParagraphStyle(); paragraph.alignment = .center; paragraph.lineBreakMode = .byTruncatingTail
    let primary = color(frame.style.current, fallback: .white)
    let secondary = color(frame.style.other, fallback: UIColor(white: 0.68, alpha: 1))
    let size = CGFloat(max(14, min(48, frame.style.fontSize ?? 24))) * 2
    let shadow = NSShadow()
    shadow.shadowColor = UIColor.black.withAlphaComponent(CGFloat(frame.style.shadow))
    shadow.shadowBlurRadius = 3
    shadow.shadowOffset = CGSize(width: 0, height: 1)
    let strings = [frame.title, frame.row.line, frame.row.detail]
    for (i, rect) in [CGRect(x: 20, y: 17, width: 680, height: 35),
                      CGRect(x: 20, y: 68, width: 680, height: 140),
                      CGRect(x: 20, y: 223, width: 680, height: 65)].enumerated() {
      let style: [NSAttributedString.Key: Any] = [
        .font: font(frame.style, size: [26, size, min(40, size * 0.65)][i], bold: i == 1),
        .foregroundColor: i == 1 && frame.row.highlightedLength == nil ? primary : secondary,
        .paragraphStyle: paragraph,
        .shadow: shadow,
      ]
      let text = NSMutableAttributedString(string: strings[i], attributes: style)
      if i == 1, let length = frame.row.highlightedLength, length > 0 {
        text.addAttribute(.foregroundColor, value: primary, range: NSRange(location: 0, length: length))
      }
      text.draw(with: rect, options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine], context: nil)
    }
  }

  func pictureInPictureControllerWillStartPictureInPicture(_ picture: AVPictureInPictureController) {
    guard controller === picture, desktopLyrics, !stopping else { return }
    if inlineDesktop {
      starting = true
      watchStart(picture)
      changed?(nil)
    } else {
      observation = nil
    }
  }
  func pictureInPictureControllerDidStartPictureInPicture(_ picture: AVPictureInPictureController) {
    guard controller === picture else { return }
    startTimeout?.cancel(); startTimeout = nil
    starting = false
    // 取消启动后即使系统仍回报成功，也不能触发灵动岛切换。
    active = !desktopLyrics || !stopping
    if stopping || restoringInline {
      watchStop(picture)
      picture.stopPictureInPicture()
    } else if desktopLyrics {
      if !inlineDesktop { observation = nil }
      canvas.superview?.sendSubviewToBack(canvas)
    }
    changed?(nil)
  }
  func pictureInPictureControllerWillStopPictureInPicture(_ picture: AVPictureInPictureController) {
    guard controller === picture, desktopLyrics else { return }
    watchStop(picture)
  }
  func pictureInPictureControllerDidStopPictureInPicture(_ picture: AVPictureInPictureController) {
    guard controller === picture, stopping || (active && !picture.isPictureInPictureActive) else { return }
    finishStop(picture, stillActive: false, retried: false)
  }
  func pictureInPictureController(_ picture: AVPictureInPictureController, failedToStartPictureInPictureWithError error: Error) {
    guard controller === picture else { return }
    if hiddenInline && restoringInline && !closeRequested {
      finishStop(picture, stillActive: false, retried: false)
    } else if desktopLyrics {
      releasePreview(stopping ? nil : error.localizedDescription)
    } else {
      releasePreview(); changed?(error.localizedDescription)
    }
  }
  func pictureInPictureController(_ picture: AVPictureInPictureController,
      restoreUserInterfaceForPictureInPictureStopWithCompletionHandler completion: @escaping (Bool) -> Void) {
    guard controller === picture else { completion(false); return }
    if inlineDesktop {
      let restoreUserInterface = Self.shouldRestorePictureInPictureUserInterface(
        hidden: hiddenInline, state: canvas.window?.windowScene?.activationState,
        restoring: restoringInline, closeRequested: closeRequested)
      restoringInline = !closeRequested
      watchStop(picture)
      completion(restoreUserInterface)
      return
    }
    preview?.dismiss(animated: false)
    guard let command else { completion(false); return }
    command("open", nil, completion)
  }
  func pictureInPictureController(_ picture: AVPictureInPictureController, setPlaying playing: Bool) {
    guard controller === picture else { return }
    pendingPause?.cancel()
    guard desktopLyrics else {
      command?(playing ? "play" : "pause", nil, { _ in })
      return
    }
    guard active, !stopping else { return }
    if playing { command?("play", nil, { _ in }); return }
    // 系统关闭浮窗时也可能先请求暂停。等关闭回调有机会取消，再转交真实的暂停操作。
    let key = timeline?().key
    let pause = DispatchWorkItem { [weak self, weak picture] in
      guard let self, let picture, self.controller === picture, !self.stopping,
            picture.isPictureInPictureActive, !picture.isPictureInPictureSuspended, self.timeline?().key == key else { return }
      self.command?("pause", nil, { _ in })
    }
    pendingPause = pause
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.15, execute: pause)
  }
  func pictureInPictureControllerTimeRangeForPlayback(_ picture: AVPictureInPictureController) -> CMTimeRange {
    // 桌面横条只显示实时字幕，不向系统再注册一条可拖动的视频进度。
    if desktopLyrics { return CMTimeRange(start: .zero, duration: .positiveInfinity) }
    guard let duration = timeline?().duration, duration > 0 else { return CMTimeRange(start: .zero, duration: .positiveInfinity) }
    return CMTimeRange(start: .zero, duration: CMTime(seconds: duration, preferredTimescale: 600))
  }
  func pictureInPictureControllerIsPlaybackPaused(_ picture: AVPictureInPictureController) -> Bool { (timeline?().speed ?? 0) == 0 }
  func pictureInPictureController(_ picture: AVPictureInPictureController, didTransitionToRenderSize newRenderSize: CMVideoDimensions) {}
  func pictureInPictureController(_ picture: AVPictureInPictureController, skipByInterval interval: CMTime,
                                  completion completionHandler: @escaping () -> Void) {
    guard let command, let timeline = timeline?(), interval.seconds.isFinite else { completionHandler(); return }
    let position = max(0, timeline.seconds(at: ProcessInfo.processInfo.systemUptime) + interval.seconds)
    command("seek", timeline.duration > 0 ? min(timeline.duration, position) : position) { _ in completionHandler() }
  }
}
