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
  private var pendingPause: DispatchWorkItem?
  private var timebase: CMTimebase?
  private var starting = false
  private var stopping = false
  var changed: ((String?) -> Void)?
  var command: ((String, Double?, @escaping (Bool) -> Void) -> Void)?
  var timeline: (() -> LukLyricsTimeline)?
  private(set) var active = false
  private(set) var desktopLyrics = false
  var prepared: Bool { controller != nil }
  var possible: Bool { controller?.isPictureInPicturePossible == true }
  var phase: String {
    if stopping { return "stopping" }
    if active { return "active" }
    if starting { return "starting" }
    if prepared { return possible ? "ready" : "preparing" }
    return "idle"
  }
  private(set) var frames = 0
  private struct Frame: Equatable {
    let title: String
    let row: LukLyricsDisplay
    let style: LukLyricsStyle
    let desktopCursor: Int?
  }
  private var lastImage: Frame?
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
    guard let window = parent.viewIfLoaded?.window, let picture = prepare() else { return false }
    desktopLyrics = true
    picture.requiresLinearPlayback = true
    // 用本次点击产生的可见横条作为过渡源，系统接管后放回应用内容下方。
    let safe = window.bounds.inset(by: window.safeAreaInsets)
    let width = min(safe.width - 24, 400)
    canvas.frame = CGRect(x: safe.midX - width / 2, y: safe.minY + 8, width: width,
                          height: width * Self.desktopSize.height / Self.desktopSize.width)
    canvas.isUserInteractionEnabled = false
    window.addSubview(canvas)
    refresh(force: true)
    observation = picture.observe(\.isPictureInPicturePossible, options: [.initial, .new]) { [weak self] picture, _ in
      DispatchQueue.main.async {
        guard let self, self.controller === picture, picture.isPictureInPicturePossible,
              !self.starting, !self.active, !self.stopping else { return }
        self.starting = true
        self.changed?(nil)
        picture.startPictureInPicture()
      }
    }
    DispatchQueue.main.asyncAfter(deadline: .now() + 8) { [weak self, weak picture] in
      guard let self, let picture, self.controller === picture, !self.active else { return }
      picture.stopPictureInPicture()
      self.releasePreview(self.stopping ? nil : "桌面歌词启动超时，请重试")
    }
    return true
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
    guard !stopping else { return }
    if active || starting {
      stopping = true
      changed?(nil)
      if active { controller?.stopPictureInPicture() }
    } else { releasePreview() }
  }

  private func releasePreview(_ error: String? = nil) {
    starting = false; stopping = false; active = false
    desktopLyrics = false
    pendingPause?.cancel(); pendingPause = nil
    observation = nil; controller?.delegate = nil; controller = nil
    preview?.dismiss(animated: true); preview = nil
    layer.flushAndRemoveImage(); canvas.removeFromSuperview(); layer.controlTimebase = nil
    // 旧预览的宽高约束和已结束的显示层均随本次会话释放。
    canvas = LukLyricsCanvas()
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
    let row = desktopLyrics ? timeline.activityDisplay(at: now) : timeline.display(at: now)
    let image = Frame(title: timeline.title, row: row, style: timeline.style,
                      desktopCursor: desktopLyrics ? timeline.islandCursor(for: row, at: now) : nil)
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
  private static let desktopFont = UIFont.systemFont(ofSize: 48, weight: .medium)
  private static let desktopPadding: CGFloat = 36

  static func desktopLine(_ line: String, cursor: Int) -> String {
    let text = LukLyricsActivity.ContentState.islandText(line)
    if text.isEmpty { return "暂无歌词" }
    // 一屏容纳约二十个汉字。首尾停稳，中间随实测进度平移完整字符。
    let capacity = 20
    guard text.count > capacity,
          (text as NSString).size(withAttributes: [.font: desktopFont]).width > desktopSize.width - 2 * desktopPadding
    else { return text }
    let center = min(max(0, cursor), text.count)
    let start = min(max(0, center - capacity / 2), text.count - capacity)
    return String(text.dropFirst(start).prefix(capacity)).trimmingCharacters(in: .whitespaces)
  }

  static func drawDesktop(_ line: String, in rect: CGRect) {
    guard let context = UIGraphicsGetCurrentContext() else { return }
    context.saveGState()
    defer { context.restoreGState() }
    context.setFillColor(UIColor(red: 0.16, green: 0.11, blue: 0.14, alpha: 1).cgColor)
    context.fill(rect)
    let text = NSAttributedString(string: line, attributes: [
      .font: desktopFont, .foregroundColor: UIColor.white,
    ])
    let size = text.size()
    let scale = min(1, (rect.width - 2 * desktopPadding) / max(1, size.width))
    context.translateBy(x: rect.midX, y: rect.midY)
    context.scaleBy(x: scale, y: scale)
    text.draw(at: CGPoint(x: -size.width / 2, y: -size.height / 2))
  }

  private func makeFrame(_ frame: Frame, at position: CMTime) -> CMSampleBuffer? {
    let w = desktopLyrics ? Int(Self.desktopSize.width) : 720
    let h = desktopLyrics ? Int(Self.desktopSize.height) : 304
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
    if let cursor = frame.desktopCursor {
      Self.drawDesktop(Self.desktopLine(frame.row.line, cursor: cursor), in: rect)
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

  func pictureInPictureControllerDidStartPictureInPicture(_ picture: AVPictureInPictureController) {
    guard controller === picture else { return }
    starting = false
    // 取消启动后即使系统仍回报成功，也不能触发灵动岛切换。
    active = !desktopLyrics || !stopping
    if stopping {
      picture.stopPictureInPicture()
    } else if desktopLyrics {
      observation = nil
      canvas.superview?.sendSubviewToBack(canvas)
    }
    changed?(nil)
  }
  func pictureInPictureControllerWillStopPictureInPicture(_ picture: AVPictureInPictureController) {
    guard controller === picture, desktopLyrics else { return }
    stopping = true
    pendingPause?.cancel()
    changed?(nil)
  }
  func pictureInPictureControllerDidStopPictureInPicture(_ picture: AVPictureInPictureController) {
    guard controller === picture else { return }
    releasePreview()
  }
  func pictureInPictureController(_ picture: AVPictureInPictureController, failedToStartPictureInPictureWithError error: Error) {
    guard controller === picture else { return }
    if desktopLyrics {
      releasePreview(stopping ? nil : error.localizedDescription)
    } else {
      releasePreview(); changed?(error.localizedDescription)
    }
  }
  func pictureInPictureController(_ picture: AVPictureInPictureController,
      restoreUserInterfaceForPictureInPictureStopWithCompletionHandler completion: @escaping (Bool) -> Void) {
    guard controller === picture else { completion(false); return }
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
