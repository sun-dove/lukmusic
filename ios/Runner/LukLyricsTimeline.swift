import Foundation

struct LukLyricsStyle: Equatable {
  let fontFamily: String?
  let fontFile: String?
  let fontSize: Double?
  let background: UInt32?
  let current: UInt32?
  let other: UInt32?
  let shadow: Double

  init(_ values: [String: Any] = [:]) {
    fontFamily = values["fontFamily"] as? String
    fontFile = values["fontFile"] as? String
    fontSize = (values["fontSize"] as? NSNumber)?.doubleValue
    background = (values["backgroundColor"] as? NSNumber)?.uint32Value
    current = (values["currentLineColor"] as? NSNumber)?.uint32Value
    other = (values["otherLineColor"] as? NSNumber)?.uint32Value
    shadow = (values["shadowOpacity"] as? NSNumber)?.doubleValue ?? 0
  }
}

struct LukLyricsDisplay: Equatable {
  let line: String
  let detail: String
  let highlightedLength: Int?
}

private struct LukLyricLine {
  let time: Double
  let text: String
  let translation: String
  let estimated: Bool
  private let cues: [(start: Double, end: Int, duration: Double)]

  init?(values: [String: Any]) {
    guard let text = values["text"] as? String, let time = values["time"] as? Double,
          time.isFinite else { return nil }
    self.time = time
    self.text = text
    self.translation = values["translation"] as? String ?? ""
    self.estimated = values["estimated"] as? Bool ?? false
    let string = text as NSString
    var cursor = 0
    var highlights: [(start: Double, end: Int, duration: Double)] = []
    for timing in values["words"] as? [[String: Any]] ?? [] {
      guard let word = timing["word"] as? String, let start = timing["start"] as? Double, start.isFinite,
            let duration = timing["duration"] as? Double, duration.isFinite else { continue }
      let visible = word.trimmingCharacters(in: .whitespacesAndNewlines)
      guard !visible.isEmpty else { continue }
      let range = string.range(of: visible, options: .literal, range: NSRange(location: cursor, length: string.length - cursor))
      guard range.location != NSNotFound else { continue }
      let matched = string.substring(with: range)
      let interval = max(0, duration) / Double(matched.count)
      cursor = range.location
      for (index, character) in matched.enumerated() {
        cursor += String(character).utf16.count
        let end = NSMaxRange(string.rangeOfComposedCharacterSequence(at: cursor - 1))
        highlights.append((start + interval * Double(index), end, interval))
      }
    }
    cues = highlights.sorted { $0.start == $1.start ? $0.end < $1.end : $0.start < $1.start }
  }

  func highlightedLength(at time: Double) -> Int? {
    guard !cues.isEmpty else { return nil }
    var low = 0, high = cues.count
    while low < high {
      let middle = (low + high) / 2
      if cues[middle].start <= time { low = middle + 1 } else { high = middle }
    }
    return low == 0 ? 0 : cues[low - 1].end
  }
}

struct LukLyricsTimeline {
  enum DesktopRenderMode: String { case line, timed, estimated }
  private(set) var desktopRenderMode: DesktopRenderMode?
  private(set) var revision = -1
  private(set) var key = ""
  private(set) var title = ""
  private(set) var artist = ""
  private(set) var duration = 0.0
  private(set) var speed = 0.0
  private(set) var playing = false
  private(set) var measuredLyrics = false
  private(set) var style = LukLyricsStyle()
  private(set) var position = 0.0
  private var desktopPosition = 0.0
  private var islandEntryPosition = 0.0
#if LUK_G10_FIX
  private var lastIslandSpeed: Double?
#endif
  private(set) var observedAt = 0.0
  private var sampleRequested = false
  private var offset = 0.0
  private var statusText = "暂无歌词"
  private var lines: [LukLyricLine] = []

  mutating func update(_ values: [String: Any], now: Double) -> Bool {
    guard let next = values["revision"] as? Int, next > revision,
          let song = values["key"] as? String else { return false }
    let resetMotion = revision < 0 || song != key || values["discontinuity"] as? Bool == true
      || now - observedAt > 0.45
    revision = next
#if LUK_G10_FIX
    if song != key { lastIslandSpeed = nil }
#endif
    if song != key { lines.removeAll(); desktopRenderMode = nil; key = song }
    if let input = values["lines"] as? [[String: Any]] {
      desktopRenderMode = (values["desktopRenderMode"] as? String).flatMap(DesktopRenderMode.init(rawValue:))
      lines = input.enumerated().compactMap { index, item -> (Int, LukLyricLine)? in
        guard let line = LukLyricLine(values: item) else { return nil }
        return (index, line)
      }.sorted { a, b in a.1.time == b.1.time ? a.0 < b.0 : a.1.time < b.1.time }.map(\.1)
    }
    title = values["title"] as? String ?? ""
    artist = values["artist"] as? String ?? ""
    statusText = values["statusText"] as? String ?? "暂无歌词"
    position = max(0, values["position"] as? Double ?? 0)
    if resetMotion { islandEntryPosition = position }
    desktopPosition = values["desktopPosition"] as? Double ?? position
    duration = max(0, values["duration"] as? Double ?? 0)
    speed = max(0, values["speed"] as? Double ?? 0)
#if LUK_G10_FIX
    if speed.isFinite, speed > 0 { lastIslandSpeed = speed }
#endif
    playing = values["playing"] as? Bool ?? (speed > 0)
    measuredLyrics = values["measuredLyrics"] as? Bool ?? false
    if let appearance = values["style"] as? [String: Any] { style = LukLyricsStyle(appearance) }
    offset = values["offset"] as? Double ?? 0
    observedAt = now
    sampleRequested = false
    return true
  }

  func seconds(at now: Double) -> Double {
    let time = position + max(0, now - observedAt) * speed
    return duration > 0 ? min(time, duration) : time
  }

  private func firstIndex(after time: Double) -> Int {
    var low = 0, high = lines.count
    while low < high {
      let middle = (low + high) / 2
      if lines[middle].time <= time { low = middle + 1 } else { high = middle }
    }
    return low
  }

  private func lyricTime(_ position: Double) -> Double {
    let time = max(0, position + offset)
    // Flutter 的时间戳是整数微秒，浮点加减在恰好换句时可能少一个尾数。
    return measuredLyrics ? (time * 1_000_000).rounded() / 1_000_000 : time
  }

  func nextLine(at now: Double) -> (line: String, delay: TimeInterval)? {
    guard speed > 0 else { return nil }
    let position = seconds(at: now)
    let next = firstIndex(after: lyricTime(position))
    guard next < lines.count else { return nil }
    let start = lines[next].time - offset
    let delay = (start - position) / speed
    guard delay.isFinite, delay > 0, duration <= 0 || start <= duration else { return nil }
    // 同一时间戳的多条歌词以最后一条为准。
    let index = firstIndex(after: lines[next].time) - 1
    return (lines[index].text, delay)
  }

  func activityDisplay(at now: Double) -> LukLyricsDisplay {
    // 真实媒体时钟按句发来位置，禁止定时器在缓冲或回拖期间自行推进歌词。
    display(at: measuredLyrics ? observedAt : now)
  }

  func activityDeadline(at now: Double) -> Double? {
    let anchor = measuredLyrics ? observedAt : now
    return nextLine(at: anchor).map { anchor + $0.delay }
  }

  mutating func takeSampleRequest(at now: Double) -> Bool {
    // 过期通知和定时器可能同时到达，每次播放器同步只补采一次。
    guard measuredLyrics, !sampleRequested, let due = activityDeadline(at: now), now >= due else { return false }
    sampleRequested = true
    return true
  }

  func display(at now: Double) -> LukLyricsDisplay {
    let time = lyricTime(seconds(at: now))
    let low = firstIndex(after: time)
    guard low > 0 else {
      return LukLyricsDisplay(line: lines.isEmpty ? statusText : "前奏", detail: lines.first?.text ?? "", highlightedLength: nil)
    }
    let line = lines[low - 1]
    return LukLyricsDisplay(line: line.text,
      detail: !line.translation.isEmpty ? line.translation : (low < lines.count ? lines[low].text : ""),
      highlightedLength: line.estimated ? nil : line.highlightedLength(at: time))
  }
}

extension LukLyricsTimeline {
#if LUK_G10_FIX
  fileprivate func islandInterval(for index: Int) -> ClosedRange<Double>? {
    guard lines.indices.contains(index) else { return nil }
    let end = index + 1 < lines.count ? lines[index + 1].time : duration + offset
    guard end.isFinite, end > lines[index].time else { return nil }
    return lines[index].scrollRange(until: end)
  }

  fileprivate func islandPresentation(for index: Int, range: ClosedRange<Double>) -> LukLyricsActivity.IslandMotion? {
    guard measuredLyrics, let rate = lastIslandSpeed,
          LukLyricsActivity.ContentState.islandText(lines[index].text).count > 2 else { return nil }
    let span = (range.upperBound - range.lowerBound) / rate
    let hold = min(0.18, span * 0.1)
    let moving = span - 2 * hold
    guard moving.isFinite, moving > 0 else { return nil }
    let elapsed = (lyricTime(position) - range.lowerBound) / rate
    let progress = min(1, max(0, (elapsed - hold) / moving))
    let entry = ((lyricTime(islandEntryPosition) - range.lowerBound) / rate - hold) / moving
    if speed == 0 || elapsed < 0 || (entry >= 1 && progress >= 1) {
      return .init(fraction: progress, duration: 0, lineIndex: index)
    }
    // 行首停留与第一段共用一次提交。每个段内保持稳定，只在重入时从实测位置接上。
    let steps = max(2, ceil(moving / 1.95))
    let target = min(steps, floor(progress * steps) + 1)
    let start = max((target - 1) / steps, min(entry, progress))
    return .init(fraction: target / steps, duration: (target / steps - start) * moving,
                 startFraction: start, lineIndex: index)
  }
#endif

#if LUK_G10_TRACE
  func islandTimingTrace() -> String {
    let time = lyricTime(position)
    let next = firstIndex(after: time)
    let clock = "measured=\(measuredLyrics) offset=\(offset) lyricTime=\(time) sampleRow=\(next - 1)"
    guard next > 0 else { return clock }
    let line = lines[next - 1]
    let end = next < lines.count ? lines[next].time : duration + offset
    guard end.isFinite, end > line.time else { return clock }
    let interval = line.scrollRange(until: end)
    return clock + " rowStart=\(line.time) rowEnd=\(end) first=\(interval.lowerBound) last=\(interval.upperBound)"
      + " characters=\(LukLyricsActivity.ContentState.islandText(line.text).count)"
  }
#endif

  // 只在已选中的本句内计算横移。实测模式下，即使计时器晚到也不能跨句。
  func islandMotion(for row: LukLyricsDisplay, at now: Double) -> LukLyricsActivity.IslandMotion? {
    let time = lyricTime(seconds(at: measuredLyrics ? observedAt : now))
    let next = firstIndex(after: time)
    guard next > 0, lines[next - 1].text == row.line else { return nil }
    let index = next - 1
    guard LukLyricsActivity.ContentState.islandText(row.line).count > 2 else {
      return .init(fraction: 0, duration: 0, lineIndex: index)
    }
    let line = lines[index]
    let end = next < lines.count ? lines[next].time : duration + offset
    guard end.isFinite, end > line.time else { return nil }
    let range = line.scrollRange(until: end)
    let length = range.upperBound - range.lowerBound
    let elapsed = min(length, max(0, time - range.lowerBound))
    guard speed > 0, speed.isFinite else {
      return .init(fraction: elapsed / length, duration: 0, lineIndex: index)
    }

    // 首尾各留一点阅读时间，段内由 SwiftUI 插值，播放器的细粒度采样不逐帧提交给系统。
    let span = length / speed
    let hold = min(0.18, span * 0.1)
    let moving = span - 2 * hold
    let progress = elapsed / speed - hold
    guard progress > 0 else { return .init(fraction: 0, duration: 0, lineIndex: index) }
    // 短句也保留中间位置，避免首个播放样本直接显示句尾。
    let steps = max(2, ceil(moving / 1.65))
    let interval = moving / steps
    let target = min(steps, floor(progress / interval) + 1)
    // 留出下一次实测样本的送达时间，末段在句尾前停稳。
    let duration = target < steps ? min(1.9, interval + min(0.15, interval * 0.15)) : interval
    // 定位或断更恢复可能落在一段的中间。固定这次进入的位置，同段后续采样沿用它。
    let entry = (lyricTime(islandEntryPosition) - range.lowerBound) / speed - hold
    let missed = entry - (target - 1) * interval
    if missed > 0.25, entry <= progress, missed <= interval {
      return .init(fraction: target / steps, duration: max(0, duration - missed),
                   startFraction: entry / moving, lineIndex: index)
    }
    return .init(fraction: target / steps, duration: duration,
                 startFraction: (target - 1) / steps, lineIndex: index)
  }

  // 只决定当前句中哪个字居中。暂停、缓冲和缺少样本时与原选句使用同一位置。
  func islandCursor(for row: LukLyricsDisplay, at now: Double) -> Int {
    typealias Content = LukLyricsActivity.ContentState
    if let length = row.highlightedLength {
      let sung = String(decoding: row.line.utf16.prefix(length), as: UTF16.self)
      return max(0, Content.islandText(sung).count - 1)
    }
    let time = lyricTime(seconds(at: measuredLyrics ? observedAt : now))
    let next = firstIndex(after: time)
    guard next > 0, lines[next - 1].text == row.line else { return 0 }
    let start = lines[next - 1].time
    let end = next < lines.count ? lines[next].time : duration + offset
    guard end > start, end.isFinite, time.isFinite else { return 0 }
    let count = Content.islandText(row.line).count
    let fraction = min(1, max(0, (time - start) / (end - start)))
    return max(0, min(count - 1, Int(fraction * Double(count))))
  }

  // 只换最小岛内的片段。输入是已经选好的当前句，不能由墙钟推进实测位置。
  func islandStart(for row: LukLyricsDisplay, at now: Double) -> Int {
    typealias Content = LukLyricsActivity.ContentState
    let step = Content.islandStep
    let count = Content.islandText(row.line).count
    guard count > step else { return 0 }
    if let length = row.highlightedLength {
      let sung = String(decoding: row.line.utf16.prefix(length), as: UTF16.self)
      let cursor = max(0, Content.islandText(sung).count - 1)
      return cursor / step * step
    }
    let time = lyricTime(seconds(at: measuredLyrics ? observedAt : now))
    let next = firstIndex(after: time)
    guard next > 0, lines[next - 1].text == row.line else { return 0 }
    let start = lines[next - 1].time
    let end = next < lines.count ? lines[next].time : duration + offset
    guard end > start, end.isFinite, time.isFinite else { return 0 }
    let pages = (count + step - 1) / step
    let fraction = min(1, max(0, (time - start) / (end - start)))
    return min(pages - 1, Int(fraction * Double(pages))) * step
  }
}

private extension LukLyricLine {
  func scrollRange(until end: Double) -> ClosedRange<Double> {
    // 尾字后有间奏时让句尾停留。无逐字时间的行使用原句区间。
    guard !estimated, let first = cues.first, let last = cues.last, first.start >= time,
          last.start > first.start, last.start < end else { return time...end }
    return first.start...last.start
  }

  func desktopWordProgress(at time: Double, through end: Int) -> Double {
    guard end > 0, let cue = cues.last(where: { $0.start <= time && $0.end == end }) else { return 0 }
    let sung = String(decoding: text.utf16.prefix(end), as: UTF16.self)
    let count = LukLyricsActivity.ContentState.islandText(sung).count
    let fraction = cue.duration > 0 ? min(1, (time - cue.start) / cue.duration) : 1
    return max(0, Double(count) - 1 + fraction)
  }
}

extension LukLyricsTimeline {
  func desktopDisplay(at now: Double) -> LukLyricsDisplay {
    let row = activityDisplay(at: now)
    guard desktopRenderMode == .line else { return row }
    return LukLyricsDisplay(line: row.line, detail: row.detail, highlightedLength: nil)
  }

  // 返回折叠空白后的完整字符数和当前字内进度，仅供桌面横条绘制。
  func desktopProgress(for row: LukLyricsDisplay, at now: Double) -> Double? {
    let time = lyricTime(seconds(at: measuredLyrics ? observedAt : now))
    let next = firstIndex(after: time)
    guard next > 0, lines[next - 1].text == row.line else { return nil }
    let line = lines[next - 1]
    if let mode = desktopRenderMode {
      guard mode != .line else { return nil }
      // 与 IkPlaybackClockSnapshot 一样最多补 250 毫秒，只在当前实测句内寻找字时。
      let frame = desktopPosition + max(0, now - observedAt) * speed
      let limit = max(desktopPosition, seconds(at: observedAt + 0.25))
      let frameTime = measuredLyrics ? lyricTime(min(frame, limit)) : time
      let wordTime = next < lines.count ? min(frameTime, lines[next].time) : frameTime
      guard let end = line.highlightedLength(at: wordTime) else { return nil }
      return line.desktopWordProgress(at: wordTime, through: end)
    }
    if let end = row.highlightedLength { return line.desktopWordProgress(at: time, through: end) }
    // 无时间戳的文档由播放器以单行零秒传入。
    guard lines.count > 1 || line.time > 0 else { return nil }
    let end = next < lines.count ? lines[next].time : duration + offset
    guard end.isFinite, end > line.time else { return nil }
    let count = LukLyricsActivity.ContentState.islandText(row.line).count
    return Double(count) * min(1, (time - line.time) / (end - line.time))
  }
}

extension LukLyricsTimeline {
  func activitySchedule(at uptime: Double, date: Date) -> LukLyricsSchedule? {
    guard !lines.isEmpty else { return nil }
    let time = lyricTime(position)
    let firstIncluded = max(0, firstIndex(after: time) - 1)
    let sampleDate = date.addingTimeInterval(observedAt - uptime)
    var schedule = LukLyricsSchedule(anchorDate: sampleDate, anchorPosition: position,
      speed: speed, offset: offset, duration: duration, initialLine: activityDisplay(at: uptime).line,
      title: title, artist: artist,
      lines: lines.dropFirst(firstIncluded).map { .init(time: $0.time, text: $0.text) })
    schedule.firstLineIndex = firstIncluded
    return schedule
  }

  // 与实测动画共用本句的字级区间。按段终点安排接续，计时器不能延长旧段。
  func islandFallbackDeadline(at now: Double) -> Double? {
    let row = activityDisplay(at: now)
    guard speed > 0, let motion = islandMotion(for: row, at: now),
          let index = motion.lineIndex, motion.fraction < 1,
          LukLyricsActivity.ContentState.islandText(row.line).count > 2 else { return nil }
    let end = index + 1 < lines.count ? lines[index + 1].time : duration + offset
    let range = lines[index].scrollRange(until: end)
    let span = (range.upperBound - range.lowerBound) / speed
    let hold = min(0.18, span * 0.1)
    let target = hold + (span - 2 * hold) * motion.fraction
    // 给下一个 200 毫秒位置样本和系统提交留出余量。
    return observedAt + (range.lowerBound - lyricTime(position)) / speed + target + 0.45
  }

  fileprivate func canReuse(_ schedule: LukLyricsSchedule, at sample: Date) -> Bool {
    guard schedule.speed == speed, schedule.offset == offset, schedule.duration == duration,
          abs(schedule.mediaPosition(at: sample) - position) <= 0.25 else { return false }
    guard let end = schedule.truncatedAt else { return true }
    // 在最后一批歌词用尽之前续排。当前句还没换时，重复压缩得不到更多空间。
    let time = lyricTime(position)
    if time >= end { return false }
    return end - time > 15 * speed || time < (schedule.lines.dropFirst().first?.time ?? end)
  }
}

#if LUK_G10_FIX
extension LukLyricsActivity.ContentState {
  func isCoveredSample(after previous: Self) -> Bool {
    guard playing, previous.playing, islandInterval != nil, previous.islandInterval != nil,
          title == previous.title, artist == previous.artist, playback == previous.playback,
          cardLyrics == previous.cardLyrics, let lyricSchedule, lyricSchedule == previous.lyricSchedule,
          let index = islandMotion?.lineIndex, let prior = previous.islandMotion?.lineIndex,
          index == prior || index == prior + 1,
          let schedule = LukLyricsSchedule.decode(lyricSchedule), schedule.lines.count >= 12,
          let first = schedule.firstLineIndex, index >= first, schedule.lines.indices.contains(index - first)
          else { return false }
    return schedule.lines[index - first].text == line
  }

  mutating func attachIslandInterval(from timeline: LukLyricsTimeline) {
    guard timeline.measuredLyrics, let index = islandMotion?.lineIndex,
          let interval = timeline.islandInterval(for: index) else { return }
    var updated = self
    if let motion = timeline.islandPresentation(for: index, range: interval) {
      updated.islandMotion = motion
      let cursor = Int(motion.fraction * Double(max(0, line.count - 1)))
      updated.islandCursor = cursor
      updated.islandStart = cursor / Self.islandStep * Self.islandStep
    }
    if !playing { self = updated; return }
    guard let lyricSchedule else { return }
    // 先保留原来能压入的全部行，剩余空间足够才附带当前句的原始首尾词时。
    updated.islandInterval = interval
    if LukLyricsSchedule.fits(lyricSchedule, in: updated) { self = updated }
  }
}
#endif

struct LukActivityScheduleCache {
  private var schedule: LukLyricsSchedule?
  private var data: Data?
  private var previous: LukLyricsActivity.ContentState?

  mutating func attach(to state: inout LukLyricsActivity.ContentState, timeline: LukLyricsTimeline,
                       uptime: Double, date: Date) {
    let sample = date.addingTimeInterval(timeline.observedAt - uptime)
    if let schedule, let data, timeline.canReuse(schedule, at: sample),
       previous == state || LukLyricsSchedule.fits(data, in: state) {
      previous = state
      state.lyricSchedule = data
      return
    }
    // 只缓存真正编码成功的范围，长曲可能只放得下前几段。
    guard let plan = timeline.activitySchedule(at: uptime, date: date),
          let encoded = plan.compressedData(for: state),
          let decoded = LukLyricsSchedule.decode(encoded) else {
      self = Self()
      return
    }
    previous = state
    schedule = decoded
    data = encoded
    state.lyricSchedule = encoded
  }
}
