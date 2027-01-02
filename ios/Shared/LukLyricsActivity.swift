import ActivityKit
import AppIntents
import Compression
import Foundation
import SwiftUI
import UIKit
#if LUK_G10_FIX && LUK_G12_FIX && LUK_LYRICS_DIAGNOSTICS
import OSLog
#endif

struct LukLyricsActivity: ActivityAttributes {
  struct IslandMotion: Codable, Hashable {
    let fraction: Double
    let duration: Double
    var startFraction: Double?
    var lineIndex: Int?
  }

  struct ContentState: Codable, Hashable {
    var title: String
    var artist: String
    var line: String
    var detail: String
    var playing: Bool
    var cardLyrics: Bool?
    var nextLine: String?
    var playback: Playback?
    var islandStart: Int?
    var islandCursor: Int?
    var islandMotion: IslandMotion?
    var lyricSchedule: Data? = nil
    var displayUntil: Date? = nil
#if LUK_G10_FIX
    var islandInterval: ClosedRange<Double>?
    var liveSamples: Bool?
#if LUK_G12_FIX
    var islandResumeFraction: Double?
#endif
#endif

    static let retired = Self(title: "", artist: "", line: "", detail: "", playing: false, displayUntil: .distantPast)

    var lockScreenText: String { line }

    func visibleLine(isStale: Bool, lockScreen: Bool = false) -> String {
      // 活动过期只能触发重采样，不能证明播放器已经唱到下一句。
      return lockScreen ? lockScreenText : line
    }

    static func compactParts(_ line: String) -> (leading: String?, trailing: String) {
      (nil, line.trimmingCharacters(in: .whitespacesAndNewlines))
    }

    static func minimalLine(_ line: String) -> String {
      line.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    // 最窄时每行三个字。每次最多向后移动两行，末页向前补齐。
    static let islandStep = 6

    static func islandText(_ text: String) -> String {
      text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    var lyricLabel: String {
      let text = Self.islandText(line)
      if !text.isEmpty { return text }
      let song = Self.islandText(title)
      return song.isEmpty ? "暂无歌词" : song
    }

    func islandWindow(columns: Int) -> ArraySlice<Character> {
      let text = Array(lyricLabel)
      let cursor = max(0, islandCursor ?? islandStart ?? 0)
      let start = max(0, min(cursor - (columns - 1) / 2, text.count - columns))
      return text.dropFirst(start).prefix(columns)
    }

    func islandRows(limited: Bool) -> [String] {
      let text = Self.islandText(line)
      let columns = limited ? Self.islandStep / 2 : 4
      let start = max(0, min(islandStart ?? 0, text.count - 2 * columns))
      let page = text.dropFirst(start).prefix(2 * columns)
      if page.count <= columns { return [String(page)] }
      let split = (page.count + 1) / 2
      return [String(page.prefix(split)), String(page.dropFirst(split))]
    }
  }

  struct Playback: Codable, Hashable {
    let playing: Bool
    let trackID: String?
    var interval: ClosedRange<Date>?
    var progress: Double?

    init(playing: Bool, position: Double, duration: Double, speed: Double, now: Date,
         previous: Playback? = nil) {
      self.playing = playing
      trackID = previous?.trackID ?? UUID().uuidString
      guard duration.isFinite, duration > 0, position.isFinite else { return }
      let elapsed = min(max(position, 0), duration)
      guard playing, speed.isFinite, speed > 0, elapsed < duration else {
        progress = elapsed / duration
        return
      }
      let start = now.addingTimeInterval(-elapsed / speed)
      let end = now.addingTimeInterval((duration - elapsed) / speed)
      // 让系统绘制进度。采样轻微抖动时复用原区间，避免每帧刷新实时活动。
      if let old = previous?.interval, abs(start.timeIntervalSince(old.lowerBound)) < 0.25,
         abs(end.timeIntervalSince(old.upperBound)) < 0.25 {
        interval = old
      } else {
        interval = start...end
      }
    }
  }
  let session: UUID
}

struct LukLyricsSchedule: Codable, Hashable {
  struct Line: Codable, Hashable {
    let time: Double
    let text: String

    init(time: Double, text: String) {
      self.time = time
      var visible = ""
      var bytes = 0
      for character in text {
        let count = String(character).utf8.count
        if bytes + count > 370 { break }
        visible.append(character)
        bytes += count
      }
      self.text = bytes == text.utf8.count ? text : visible + "…"
    }
  }

  let anchorDate: Date
  let anchorPosition: Double
  let speed: Double
  let offset: Double
  let duration: Double
  let initialLine: String
  let title: String
  let artist: String
  var lines: [Line]
  var truncatedAt: Double?
  // 时间表可能从歌曲中段截取，重复的歌词仍需按原行号区分。
  var firstLineIndex: Int?

  init(anchorDate: Date, anchorPosition: Double, speed: Double, offset: Double,
       duration: Double, initialLine: String, title: String, artist: String,
       lines: [Line], truncatedAt: Double? = nil) {
    func limited(_ value: String, to maximumBytes: Int) -> String {
      var result = ""
      var bytes = 0
      for character in value {
        let count = String(character).utf8.count
        if bytes + count > maximumBytes { break }
        result.append(character)
        bytes += count
      }
      return bytes == value.utf8.count ? value : result + "…"
    }
    self.anchorDate = anchorDate
    self.anchorPosition = anchorPosition
    self.speed = speed
    self.offset = offset
    self.duration = duration
    self.initialLine = limited(initialLine, to: 370)
    self.title = limited(title, to: 175)
    self.artist = limited(artist, to: 175)
    self.lines = lines
    self.truncatedAt = truncatedAt
  }

  private static let header: [UInt8] = [0x4c, 0x4d, 0x4c, 0x31]
  private static let maximumStateBytes = 3700

  static func fits(_ data: Data, in content: LukLyricsActivity.ContentState) -> Bool {
    var measured = content
    measured.lyricSchedule = data
    guard let encoded = try? JSONEncoder().encode(measured) else { return false }
    return encoded.count <= maximumStateBytes
  }

  func compressedData(for content: LukLyricsActivity.ContentState) -> Data? {
    // 至少保留本句。连本句都放不下时沿用原活动文字。
    var lower = 1
    var upper = lines.count
    var best: Data?
    while lower <= upper {
      let count = lower + (upper - lower) / 2
      var candidate = self
      candidate.lines = Array(lines.prefix(count))
      if count < lines.count { candidate.truncatedAt = lines[count].time }
      if let data = candidate.encode(), Self.fits(data, in: content) {
        best = data
        lower = count + 1
      } else {
        upper = count - 1
      }
    }
    return best
  }

  static func decode(_ data: Data?) -> Self? {
    guard let data, data.count > 8, data.starts(with: header) else { return nil }
    let rawCount = Int(data[4..<8].reduce(UInt32.zero) { ($0 << 8) | UInt32($1) })
    guard rawCount > 0, rawCount <= 512 * 1024 else { return nil }
    let compressed = data.dropFirst(8)
    var raw = Data(count: rawCount)
    let decodedCount = compressed.withUnsafeBytes { source in
      raw.withUnsafeMutableBytes { destination in
        guard let sourceAddress = source.bindMemory(to: UInt8.self).baseAddress,
              let destinationAddress = destination.bindMemory(to: UInt8.self).baseAddress else { return 0 }
        return compression_decode_buffer(destinationAddress, rawCount, sourceAddress, compressed.count,
                                         nil, COMPRESSION_LZFSE)
      }
    }
    guard decodedCount == rawCount,
          let schedule = try? PropertyListDecoder().decode(Self.self, from: raw) else { return nil }
    let ordered = zip(schedule.lines, schedule.lines.dropFirst()).allSatisfy {
      $0.0.time <= $0.1.time
    }
    guard
          schedule.anchorDate.timeIntervalSince1970.isFinite, schedule.anchorPosition.isFinite,
          schedule.speed.isFinite, schedule.speed >= 0, schedule.offset.isFinite,
          schedule.duration.isFinite, schedule.duration >= 0,
          (0...(Int.max - schedule.lines.count)).contains(schedule.firstLineIndex ?? 0),
          schedule.truncatedAt?.isFinite != false,
          schedule.lines.allSatisfy({ $0.time.isFinite && $0.text.utf8.count <= 380 }),
          ordered else { return nil }
    return schedule
  }

  private struct DisplayCursor {
    let lineIndex: Int
    let offset: Int
    let lowerBoundary: Date?
    let truncated: Bool
  }

  func line(at date: Date) -> String {
    let cursor = displayCursor(at: date, columns: nil)
    if cursor.truncated { return metadata }
    return cursor.lineIndex >= 0 ? lines[cursor.lineIndex].text : initialLine
  }

  func mediaPosition(at date: Date) -> Double {
    let elapsed = max(0, date.timeIntervalSince(anchorDate))
    let position = anchorPosition + elapsed * speed
    return duration > 0 ? min(max(0, position), duration) : max(0, position)
  }

  func islandWindow(at date: Date, columns: Int) -> String {
    let cursor = displayCursor(at: date, columns: columns)
    if cursor.truncated { return String(Self.islandText(metadata).prefix(columns)) }
    let value = cursor.lineIndex >= 0 ? lines[cursor.lineIndex].text : initialLine
    let text = Self.islandText(value)
    return String(text.dropFirst(cursor.offset).prefix(columns))
  }

  func nextUpdate(after date: Date, columns: Int?) -> Date? {
    let cursor = displayCursor(at: date, columns: columns)
    guard !cursor.truncated else { return nil }
    let effectiveDate = max(date, anchorDate)

    var next: Date?
    if let columns, cursor.lineIndex >= 0,
       let boundary = scrollBoundary(for: cursor.lineIndex, offset: cursor.offset + 1, columns: columns),
       boundary > effectiveDate {
      next = boundary
    }

    let nextLineIndex = cursor.lineIndex + 1
    if nextLineIndex < lines.count, let boundary = wallDate(forLyricTime: lines[nextLineIndex].time),
       boundary > effectiveDate {
      next = min(next ?? boundary, boundary)
    }
    if let truncatedAt, let boundary = wallDate(forLyricTime: truncatedAt), boundary > effectiveDate {
      next = min(next ?? boundary, boundary)
    }
    return next
  }

  func previousUpdate(before date: Date, columns: Int?) -> Date? {
    guard speed > 0 else { return nil }
    let cursor = displayCursor(at: date, columns: columns)
    guard let boundary = cursor.lowerBoundary else { return nil }
    return Date(timeIntervalSinceReferenceDate: boundary.timeIntervalSinceReferenceDate.nextDown)
  }

  private func displayCursor(at date: Date, columns: Int?) -> DisplayCursor {
    let anchorIndex = lineIndex(atAnchor: anchorDate)
    let lineIndex = date <= anchorDate ? anchorIndex : lineIndex(after: anchorIndex, at: date)
    let effectiveDate = max(date, anchorDate)
    if let truncatedAt,
       (speed > 0 ? wallDate(forLyricTime: truncatedAt).map { $0 <= effectiveDate } ?? false
                  : lyricTime(at: anchorDate) >= truncatedAt) {
      let boundary = speed > 0 ? wallDate(forLyricTime: truncatedAt) : nil
      return DisplayCursor(lineIndex: lineIndex, offset: 0,
                           lowerBoundary: boundary.flatMap { $0 > anchorDate ? $0 : nil },
                           truncated: true)
    }

    guard speed > 0, lineIndex >= 0 else {
      return DisplayCursor(lineIndex: lineIndex, offset: 0, lowerBoundary: nil, truncated: false)
    }

    let offset: Int
    if let columns {
      offset = scrollOffset(for: lineIndex, columns: columns, at: effectiveDate)
    } else {
      offset = 0
    }
    let lowerBoundary: Date?
    if offset > 0, let columns {
      lowerBoundary = scrollBoundary(for: lineIndex, offset: offset, columns: columns)
    } else {
      lowerBoundary = nil
    }
    let lineBoundary = lineIndex > anchorIndex ? wallDate(forLyricTime: lines[lineIndex].time) : nil
    let visibleBoundary = [lineBoundary, lowerBoundary].compactMap { $0 }.max()
    return DisplayCursor(lineIndex: lineIndex, offset: offset,
                         lowerBoundary: date > anchorDate ? visibleBoundary.flatMap { $0 > anchorDate ? $0 : nil } : nil,
                         truncated: false)
  }

  private func lineIndex(atAnchor date: Date) -> Int {
    guard speed > 0 else { return upperBound(for: lyricTime(at: date)) - 1 }
    return lineIndex(after: -1, at: date)
  }

  private func lineIndex(after minimum: Int, at date: Date) -> Int {
    var lower = max(0, minimum + 1)
    var upper = lines.count
    while lower < upper {
      let middle = lower + (upper - lower) / 2
      if let boundary = wallDate(forLyricTime: lines[middle].time), boundary <= date {
        lower = middle + 1
      } else {
        upper = middle
      }
    }
    return max(minimum, lower - 1)
  }

  private func scrollOffset(for index: Int, columns: Int, at date: Date) -> Int {
    let maximumOffset = max(0, Self.islandText(lines[index].text).count - columns)
    var lower = 1
    var upper = maximumOffset + 1
    while lower < upper {
      let middle = lower + (upper - lower) / 2
      if let boundary = scrollBoundary(for: index, offset: middle, columns: columns), boundary <= date {
        lower = middle + 1
      } else {
        upper = middle
      }
    }
    return min(maximumOffset, lower - 1)
  }

  private func scrollBoundary(for index: Int, offset: Int, columns: Int) -> Date? {
    let maximumOffset = max(0, Self.islandText(lines[index].text).count - columns)
    guard offset > 0, offset <= maximumOffset, let end = endTime(for: index),
          end > lines[index].time else { return nil }
    let fraction = Double(offset) / Double(maximumOffset + 1)
    return wallDate(forLyricTime: lines[index].time + fraction * (end - lines[index].time))
  }

  private var metadata: String {
    if title.isEmpty { return artist.isEmpty ? initialLine : artist }
    return artist.isEmpty ? title : "\(title) · \(artist)"
  }

  private func lyricTime(at date: Date) -> Double {
    max(0, mediaPosition(at: date) + offset)
  }

  private func wallDate(forLyricTime time: Double) -> Date? {
    guard speed.isFinite, speed > 0, time.isFinite, offset.isFinite, anchorPosition.isFinite else { return nil }
    let position = max(0, time - offset)
    guard duration <= 0 || position <= duration else { return nil }
    let date = anchorDate.addingTimeInterval((position - anchorPosition) / speed)
    return date.timeIntervalSinceReferenceDate.isFinite ? date : nil
  }

  private func endTime(for index: Int) -> Double? {
    let naturalEnd: Double
    if index + 1 < lines.count {
      naturalEnd = lines[index + 1].time
    } else if let truncatedAt {
      naturalEnd = truncatedAt
    } else {
      guard duration > 0 else { return nil }
      naturalEnd = duration + offset
    }
    return duration > 0 ? min(naturalEnd, duration + offset) : naturalEnd
  }

  private func upperBound(for time: Double) -> Int {
    var lower = 0
    var upper = lines.count
    while lower < upper {
      let middle = lower + (upper - lower) / 2
      if lines[middle].time <= time { lower = middle + 1 } else { upper = middle }
    }
    return lower
  }

  private static func islandText(_ value: String) -> String {
    value.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
  }

  private func encode() -> Data? {
    let encoder = PropertyListEncoder()
    encoder.outputFormat = .binary
    guard let raw = try? encoder.encode(self), raw.count <= 512 * 1024 else { return nil }
    var compressed = Data(count: raw.count + max(1024, raw.count / 16))
    let compressedCapacity = compressed.count
    let compressedCount = raw.withUnsafeBytes { source in
      compressed.withUnsafeMutableBytes { destination in
        guard let sourceAddress = source.bindMemory(to: UInt8.self).baseAddress,
              let destinationAddress = destination.bindMemory(to: UInt8.self).baseAddress else { return 0 }
        return compression_encode_buffer(destinationAddress, compressedCapacity, sourceAddress, raw.count,
                                         nil, COMPRESSION_LZFSE)
      }
    }
    guard compressedCount > 0, let size = UInt32(exactly: raw.count) else { return nil }
    compressed.count = compressedCount
    var data = Data(Self.header)
    withUnsafeBytes(of: size.bigEndian) { data.append(contentsOf: $0) }
    data.append(compressed)
    return data
  }
}

extension LukLyricsActivity.ContentState {
  struct DisplaySegment {
    let text: String
    let start: Date?
    var end: Date?
    // nil 保留播放器发送的整行平移，只有后续没有新样本时才按预排位置接续。
    let fraction: Double?
#if LUK_G10_FIX
    var presentation: LukLyricsActivity.IslandMotion?
    var delay: TimeInterval = 0
#if LUK_G12_FIX
    var strip: IslandStrip?
    var slide: IslandSlide?
    var scheduledRow: Int?
#endif
#endif
  }

#if LUK_G10_FIX
#if LUK_G12_FIX
  static let islandTimerLimit = 48
  // 给远期换句和选格预留约一行的起步时间，避免几十秒后的进度也从本次取景开始走。
  static let islandWarmup: TimeInterval = 4

  // 一次内容更新只驱动当前短段。段末恢复日期条带，不依赖后续更新。
  struct IslandSlide {
    let from: Double
    let to: Double
    let delay: TimeInterval
    let duration: TimeInterval
    let end: Date

    init?(strip: IslandStrip, motion: LukLyricsActivity.IslandMotion, at date: Date) {
      guard motion.duration > 0 else { return nil }
      self.init(strip: strip, target: motion.fraction, at: date)
    }

    // 取景已跨段或跨行时，旧终点不再适用。用当前行的绝对日期重新选段。
    init?(scheduled strip: IslandStrip, at date: Date) {
      let start = strip.movement.lowerBound
      let span = strip.end.timeIntervalSince(start)
      guard span > 0, date < strip.end else { return nil }
      let segments = max(2, ceil(span / 1.65))
      let index = floor(max(0, date.timeIntervalSince(start)) / (span / segments))
      self.init(strip: strip, target: (index + 1) / segments, at: date)
      guard duration >= 0.8 else { return nil }
    }

    // 平移从暂停实测位置立即出发。绝对日期的衔接条带仍保留自己的上屏缓冲。
    init?(frozen: Double, target: Double, at date: Date, until deadline: Date) {
      let remaining = deadline.timeIntervalSince(date)
      guard frozen < target, (0.4...2).contains(remaining) else { return nil }
      from = frozen
      to = target
      delay = 0
      duration = remaining
      end = deadline
    }

    private init?(strip: IslandStrip, target: Double, at date: Date) {
      let start = strip.movement.lowerBound
      let span = strip.end.timeIntervalSince(start)
      guard span > 0, target > 0, target <= 1,
            date < start.addingTimeInterval(span * target) else { return nil }
      let elapsed = date.timeIntervalSince(start)
      delay = max(0, -elapsed)
      from = max(0, elapsed / span)
      // 交回日期条带时必须落在同一位置。奇数格的半句优先走到下一格，不能超过两秒。
      let count = Double(strip.count)
      let upper = (target * count).rounded(.up) / count
      to = delay + (upper - from) * span <= 2 ? upper : (target * count).rounded(.down) / count
      duration = (to - from) * span
      end = to == 1 ? strip.end : start.addingTimeInterval(to * span)
      guard duration > 0.001, delay + duration <= 2, end > date else { return nil }
    }
  }

  // N 步包含首尾共 N+1 个字位。进度从半步开始，最后一次过格恰好落在运动终点。
  struct IslandStrip {
    let count: Int
    var rows: Int { count / 2 + 1 }
    let movement: ClosedRange<Date>
    let interval: ClosedRange<Date>
    var end: Date { movement.upperBound }

    init(count: Int, movement: ClosedRange<Date>) {
      self.count = count
      self.movement = movement
      let halfStep = movement.upperBound.timeIntervalSince(movement.lowerBound) / Double(2 * count)
      interval = movement.lowerBound.addingTimeInterval(halfStep)...movement.upperBound.addingTimeInterval(halfStep)
    }

    // 条带晚于取景才上屏。向左补整步，让系统进度先运行，裁掉的长度与补时严格等速。
    func progress(at capture: Date) -> (start: Date, steps: Int) {
      let step = interval.upperBound.timeIntervalSince(interval.lowerBound) / Double(count)
      let wait = min(LukLyricsActivity.ContentState.islandWarmup, interval.lowerBound.timeIntervalSince(capture))
      // 每步 9 pt，连同可见的至多 24 步，极短行和远期行的原生布局最多 256 步。
      let lead = step > 0 ? min(232, max(1, ceil(wait / step) + 1)) : 1
      return (interval.lowerBound.addingTimeInterval(-lead * step), count + Int(lead))
    }

    func boundary(_ index: Int) -> Date {
      let duration = end.timeIntervalSince(movement.lowerBound)
      return movement.lowerBound.addingTimeInterval(duration * (Double(index) / Double(count)))
    }
  }

#if LUK_LYRICS_DIAGNOSTICS
  var islandTrace: String {
    "row=\(islandMotion?.lineIndex ?? -1) target=\(islandMotion?.fraction ?? -1) " +
      "clock=\(usesIslandClock) playing=\(playing) bytes=\(lyricSchedule?.count ?? 0) " +
      "until=\(displayUntil?.timeIntervalSinceReferenceDate ?? 0) resume=\(islandResumeFraction ?? -1)"
  }
#endif

  // 只延长系统重取视图的时间。播放器仍逐句补采，三种宽度都必须已排好整行运动和尾字。
  func islandClockDeadline(at date: Date, rowEnd: Date) -> Date? {
    guard usesIslandClock, liveSamples == true, let displayUntil, date < rowEnd,
          let plan = LukLyricsSchedule.decode(lyricSchedule),
          plan.matchesIslandRow(self, at: date, rowEnd: rowEnd) else { return nil }
    var commonEnd = displayUntil
    for columns in 2...4 {
      let parts = plan.segments(from: date, columns: columns, live: self, isStale: false)
      var index = 0
      var end = date
      while index + 1 < parts.count, parts[index].strip != nil,
            parts[index + 1].fraction == 1, let boundary = parts[index + 1].end,
            boundary <= commonEnd {
        end = boundary
        index += 2
      }
      guard index >= 4 else { return nil }
      commonEnd = end
    }
    return commonEnd
  }

  // 同句换段只在前台单开时触发平移。后台换句仍需交付新的实测行。
  func needsIslandSlide(after previous: Self) -> Bool {
    guard usesIslandClock, liveSamples == true, let motion = islandMotion, motion.duration > 0 else { return false }
    return motion.lineIndex != previous.islandMotion?.lineIndex || motion.fraction != previous.islandMotion?.fraction
  }

  // 同一实测行只允许位置字段不同。换句、译文、逐字区间、控制卡和重锚都必须交付。
  func matchesIslandRow(_ next: Self) -> Bool {
    guard usesIslandClock, liveSamples == true, let index = islandMotion?.lineIndex,
          next.islandMotion?.lineIndex == index else { return false }
    var comparable = next
    comparable.islandMotion = islandMotion
    comparable.islandResumeFraction = islandResumeFraction
    comparable.islandStart = islandStart
    comparable.islandCursor = islandCursor
    return comparable == self
  }

  // 没有整句确认时，仍须核对三种宽度在此刻都有运动。
  func coversIslandMotion(_ next: Self, at date: Date) -> Bool {
    guard matchesIslandRow(next), let index = islandMotion?.lineIndex,
          let plan = LukLyricsSchedule.decode(lyricSchedule),
          plan.speed > 0, plan.firstLineIndex != nil else { return false }
    return (2...4).allSatisfy { columns in
      let first = plan.segments(from: date, columns: columns, live: self, isStale: false, firstOnly: true).first
      return first?.strip != nil && first?.presentation?.lineIndex == index
    }
  }
#endif

  // 旧载荷没有实测区间或送样标记，仍按原有排程展示。
  var usesIslandClock: Bool {
#if LUK_G12_FIX
    playing && liveSamples != nil && islandInterval != nil
#else
    false
#endif
  }

  func renderSegments(at date: Date, columns: Int?, isStale: Bool) -> [DisplaySegment] {
    let parts = displaySegments(at: date, columns: columns, isStale: isStale)
    // 系统未必再次取景，不能把六秒后的换句替换成上一行的尾字。
    guard !usesIslandClock, liveSamples == true, !isStale, playing, let displayUntil,
          let terminal = parts.last, terminal.start == displayUntil else { return parts }
    // 只在换句点切开。预排中的同文重唱也从零开始，保留下一句和已开始的全部位置。
    let horizon = date.addingTimeInterval(6)
    let rows = parts.indices.dropFirst().filter { parts[$0].fraction == 0 }
    guard let cut = rows.dropFirst().first(where: { (parts[$0].start ?? date) > horizon }),
          cut < parts.count - 1 else { return parts }
    var near = Array(parts.prefix(cut))
    near[cut - 1].end = displayUntil
    near.append(terminal)
    return near
  }
#endif

  func displaySegments(at date: Date, columns: Int? = nil, isStale: Bool = false) -> [DisplaySegment] {
    let placeholder = columns == nil ? "打开播放器" : "♫"
    if let displayUntil, date >= displayUntil {
      return [DisplaySegment(text: placeholder, start: nil, end: nil, fraction: 0)]
    }
    var parts: [DisplaySegment]
    if playing, let schedule = LukLyricsSchedule.decode(lyricSchedule), schedule.speed > 0 {
      parts = schedule.segments(from: date, columns: columns, live: self, isStale: isStale)
#if LUK_G10_FIX
      if !usesIslandClock, let columns, let islandInterval {
        schedule.completeIslandLine(&parts, columns: columns, interval: islandInterval)
      }
#endif
    } else {
      parts = [DisplaySegment(text: lyricLabel, start: nil, end: nil, fraction: nil)]
    }
    // 系统可能只解档一次。把收尾段交给已有日期遮罩，应用停更时也能撤下歌名和歌词。
    guard let displayUntil, let last = parts.firstIndex(where: { ($0.end ?? .distantFuture) >= displayUntil })
      else { return parts }
    parts.removeSubrange((last + 1)...)
    parts[last].end = displayUntil
    parts.append(DisplaySegment(text: placeholder, start: displayUntil, end: nil, fraction: 0))
    return parts
  }
}

extension LukLyricsSchedule {
#if LUK_G10_FIX
#if LUK_G12_FIX
  fileprivate func matchesIslandRow(_ state: LukLyricsActivity.ContentState, at date: Date, rowEnd: Date) -> Bool {
    guard speed > 0, let firstLineIndex else { return false }
    let cursor = displayCursor(at: date, columns: nil)
    let index = cursor.lineIndex
    guard !cursor.truncated, lines.indices.contains(index), state.islandMotion?.lineIndex == firstLineIndex + index,
          let finish = endTime(for: index), finish > lines[index].time,
          let boundary = wallDate(forLyricTime: finish), abs(boundary.timeIntervalSince(rowEnd)) <= 0.35 else { return false }
    let detail = index + 1 < lines.count ? lines[index + 1].text : ""
    return state.line == lines[index].text && state.detail == detail && state.islandInterval == (lines[index].time...finish)
  }
#endif

  private func movementDates(_ interval: ClosedRange<Double>) -> ClosedRange<Date>? {
    let span = (interval.upperBound - interval.lowerBound) / speed
    guard span.isFinite, span > 0 else { return nil }
    let origin = anchorDate.addingTimeInterval((interval.lowerBound - offset - anchorPosition) / speed)
    let hold = min(0.18, span * 0.1)
    let start = origin.addingTimeInterval(hold)
    let stop = origin.addingTimeInterval(span - hold)
    guard start < stop else { return nil }
    return start...stop
  }

  // 实时活动可能合并数次提交。用组件取得本句的时刻衔接，动画最多覆盖接下来的两秒。
  private func presentation(of motion: LukLyricsActivity.IslandMotion, in window: ClosedRange<Date>,
                            at date: Date) -> LukLyricsActivity.IslandMotion {
    let moving = window.upperBound.timeIntervalSince(window.lowerBound)
    let elapsed = date.timeIntervalSince(window.lowerBound)
    let start = min(1, max(motion.startFraction ?? 0, elapsed / moving))
    let remaining = max(0, window.upperBound.timeIntervalSince(date))
    let target = remaining <= 2 ? 1 : min(1, start + (2 + min(0, elapsed)) / moving)
    return .init(fraction: target, duration: min(2, remaining), startFraction: start, lineIndex: motion.lineIndex)
  }

  private func islandSteps(distance: Int, duration: TimeInterval) -> Int {
    min(48, max(distance, Int(ceil(min(duration, 12) / 0.4))))
  }

  // 在实时动画后插入尚未覆盖的部分，保留下一行至原截止的全部位置。
  fileprivate func completeIslandLine(_ parts: inout [LukLyricsActivity.ContentState.DisplaySegment],
                                      columns: Int, interval: ClosedRange<Double>, capacity: Int = 48) {
    guard capacity > 0, columns > 0, let first = parts.first, first.text.count > columns,
          let phase = first.presentation, phase.fraction < 1,
          let window = movementDates(interval), let end = first.end, window.upperBound < end else { return }
    let duration = window.upperBound.timeIntervalSince(window.lowerBound)
    let distance = 1 - phase.fraction
    let stops = islandSteps(distance: first.text.count - columns, duration: duration)
    let remaining = min(capacity, max(1, Int(ceil(distance * Double(stops)))))
    var tail = [LukLyricsActivity.ContentState.DisplaySegment]()
    for step in 1...remaining {
      let fraction = 1 - distance * Double(remaining - step) / Double(remaining)
      let boundary = window.lowerBound.addingTimeInterval(duration * fraction)
      if tail.isEmpty { parts[0].end = boundary } else { tail[tail.count - 1].end = boundary }
      tail.append(.init(text: first.text, start: boundary, end: end, fraction: fraction))
    }
    parts.insert(contentsOf: tail, at: 1)
  }
#endif

  fileprivate func segments(from date: Date, columns: Int?, live: LukLyricsActivity.ContentState, isStale: Bool,
                            firstOnly: Bool = false)
    -> [LukLyricsActivity.ContentState.DisplaySegment] {
    typealias Segment = LukLyricsActivity.ContentState.DisplaySegment
    let song = Self.islandText(title)
    let fallback = song.isEmpty ? "暂无歌词" : song
    let trackEnd = duration > 0 ? anchorDate.addingTimeInterval((duration - anchorPosition) / speed) : nil
    var parts: [Segment] = []
    var current = max(date, anchorDate)
    var start: Date?
    // 限制一个系统视图内的定时器数量。每次系统取新视图都从当时的播放位置重新铺排。
#if LUK_G10_FIX && LUK_G12_FIX
    var limit = LukLyricsActivity.ContentState.islandTimerLimit
#else
    let limit = 48
#endif
#if LUK_G10_FIX
    // 先给后续行保留换句和尾字，再用剩余位置细分当前行。超长排程优先保留近处的运动。
    let rowEnd = live.displayUntil.map { upperBound(for: lyricTime(at: $0)) } ?? lines.count
    func availableSteps(after index: Int) -> Int {
      let following = max(0, rowEnd - index - 1)
      let room = limit - parts.count - 1
      return max(0, room - max(following, min(2 * following, limit / 2)))
    }
#endif
    while parts.count < limit {
      if let trackEnd, current >= trackEnd { break }
      let cursor = displayCursor(at: current, columns: nil)
      let value = Self.islandText(line(at: current))
      let text = value.isEmpty ? fallback : value
      let end = nextUpdate(after: current, columns: nil) ?? (cursor.truncated ? nil : trackEnd)
      let matchesIndex = firstLineIndex.map { live.islandMotion?.lineIndex == $0 + cursor.lineIndex } ?? true
      let motion = parts.isEmpty && matchesIndex && live.lyricLabel == text ? live.islandMotion : nil
      // 旧载荷的当前行由 SwiftUI 平移。按日期选格的行在新旧取景中共用同一时钟。
      let useMotion = !isStale && (motion?.duration ?? 0) > 0
      var fraction: Double? = useMotion ? nil : motion?.fraction ?? 0
#if LUK_G10_FIX
      let window = motion != nil && columns != nil ? live.islandInterval.flatMap(movementDates) : nil
#endif
#if LUK_G10_FIX && LUK_G12_FIX
      var strip: LukLyricsActivity.ContentState.IslandStrip?
      let scheduleMovement = !useMotion || live.usesIslandClock
#else
      let scheduleMovement = !useMotion
#endif
      if scheduleMovement, let columns, columns > 0, text.count > columns, !cursor.truncated, cursor.lineIndex >= 0,
         let origin = wallDate(forLyricTime: lines[cursor.lineIndex].time),
         let finish = endTime(for: cursor.lineIndex), let until = wallDate(forLyricTime: finish), until > origin {
        // 实时动画未送达时，相邻位置最多移动一个可视区，窄岛也能读到长句中间的字。
        let span = until.timeIntervalSince(origin)
        let minimumStops = (text.count - 1) / columns
        // 长句在首尾之间补足中间位置，每两秒至多再细分两步。
        let pairs = min((text.count - columns) / 2, Int(min(span, 48) / 2))
        let standardStops = max(minimumStops, 2 * pairs)
#if LUK_G10_FIX
        var stops = standardStops
        let hold = min(0.18, span * 0.1)
        let fallbackWindow = origin.addingTimeInterval(hold)...until.addingTimeInterval(-hold)
        // 整行区间统一从两个绝对日期扣除停留时间，避免不同的浮点运算在边界选中相邻格。
        let wholeLine = live.usesIslandClock && live.islandInterval == (lines[cursor.lineIndex].time...finish)
        let wordWindow = wholeLine ? nil : window
        let timing = live.islandInterval == nil ? nil : wordWindow ?? fallbackWindow
        if live.usesIslandClock, let timing {
          let moving = timing.upperBound.timeIntervalSince(timing.lowerBound)
          if !useMotion, parts.isEmpty, moving > 0 {
            // 迟到时旧载荷可能已经跨行，从当前行的时钟接续，不能退到上一个离散位置。
            fraction = min(1, max(0, current.timeIntervalSince(timing.lowerBound) / moving))
          }
          let needed = islandSteps(distance: text.count - columns, duration: moving)
          stops = useMotion ? 0 : min(availableSteps(after: cursor.lineIndex), needed)
#if LUK_G12_FIX
          // 取景后可能过一段时间才上屏。即使从预排变为当前行，也沿用原行首和选格区间，
          // 避免从取景时的位置重新入场。仍按原预算保留行首、尾字和后续换句。
          let following = max(0, rowEnd - cursor.lineIndex - 1)
          let room = limit - parts.count - following
          // 在原有适用范围内加密位置，最多 24 格。
          let steps = min(16, needed)
          // 过期重取时仍沿用相同的进度区间，不能把已经显示的行退回离散位置。
          if let end, end > timing.upperBound, room >= 4,
             steps >= 4, text.count - columns <= steps, moving < Double(steps) * 0.5 {
            if current < timing.upperBound {
              start = origin
              strip = .init(count: min(24, steps * 2), movement: timing)
            } else {
              // 尾字已由定时段接替。重取时保留该段的起点，避免插入另一层当前行。
              start = timing.upperBound
              fraction = 1
            }
            stops = 0
          }
#endif
        } else if isStale, let motion, let window {
          let phase = presentation(of: motion, in: window, at: current)
          fraction = phase.startFraction ?? 0
        }
#else
        let stops = standardStops
#endif
        for step in stride(from: 1, through: stops, by: 1) {
          let target = Double(step) / Double(stops)
#if LUK_G10_FIX
          // 同文换行也从零开始。备用位置不得早于实时运动抵达相同位置的时刻。
          let boundary = timing.map {
            $0.lowerBound.addingTimeInterval($0.upperBound.timeIntervalSince($0.lowerBound) * target)
          } ?? origin.addingTimeInterval(span * Double(step) / Double(stops + 1))
#else
          let boundary = origin.addingTimeInterval(span * Double(step) / Double(stops + 1))
#endif
          if boundary <= current {
            fraction = max(fraction ?? 0, target)
          } else if target > (fraction ?? 0), parts.count + 1 < limit {
            parts.append(Segment(text: text, start: start, end: boundary, fraction: fraction))
            start = boundary
            fraction = target
          }
        }
      }
      var part = Segment(text: text, start: start, end: end, fraction: fraction)
#if LUK_G10_FIX
      if useMotion, let motion, let window {
        if live.usesIslandClock {
          // 锚定播放器已提交的段终点。同段重绘只缩短剩余时间，句首留白不能提前摊入运动。
          let moving = window.upperBound.timeIntervalSince(window.lowerBound)
          let elapsed = current.timeIntervalSince(window.lowerBound)
          let reading = min(1, max(motion.startFraction ?? 0, elapsed / moving))
          let target = max(reading, motion.fraction)
          part.delay = max(0, -elapsed)
          part.presentation = .init(fraction: target, duration: (target - reading) * moving,
                                    startFraction: reading, lineIndex: motion.lineIndex)
        } else {
          part.presentation = presentation(of: motion, in: window, at: current)
        }
      }
#endif
#if LUK_G10_FIX && LUK_G12_FIX
      let scheduledRow = lines.indices.contains(cursor.lineIndex) && !cursor.truncated
        ? firstLineIndex.map { $0 + cursor.lineIndex } : nil
      part.scheduledRow = scheduledRow
      if firstOnly {
        part.strip = strip
        return [part]
      }
      if let strip {
        part.strip = strip
        part.end = strip.end
        if live.liveSamples == true, let motion, useMotion, firstLineIndex != nil {
          part.slide = .init(strip: strip, motion: motion, at: current)
        }
        parts.append(part)
        limit -= 2
        part = Segment(text: text, start: strip.end, end: end, fraction: 1, scheduledRow: scheduledRow)
      }
#endif
      parts.append(part)
#if LUK_G10_FIX
      if live.usesIslandClock, part.presentation != nil, let interval = live.islandInterval, let columns {
        completeIslandLine(&parts, columns: columns, interval: interval,
                           capacity: availableSteps(after: cursor.lineIndex) + 1)
      }
#endif
      guard let end else { return parts }
      current = end
      start = end
    }
    parts.append(Segment(text: fallback, start: start, end: nil, fraction: 0))
    return parts
  }
}

// 实时活动的视图会被系统进程解档。仅交给系统普通文字和内建日期进度，
// 由相邻两句共用的时间边界切换可见区域，不依赖扩展定时器或自定义日期格式。
private struct LukLyricBoundary: View {
  let date: Date?
  let countsDown: Bool
  var horizontalScale: CGFloat = 1.5

  var body: some View {
    if let date {
      let interval = date.addingTimeInterval(-0.05)...date
      ProgressView(timerInterval: interval, countsDown: countsDown) {
        EmptyView()
      } currentValueLabel: {
        EmptyView()
      }
      .progressViewStyle(.linear)
      .labelsHidden()
      .tint(.white)
      .background(Color.black)
      .compositingGroup()
      .brightness(-0.25)
      .contrast(30)
      .luminanceToAlpha()
      .scaleEffect(x: countsDown ? -horizontalScale : horizontalScale, y: 40)
      .id(date)
      .transition(.identity)
    } else {
      Color.white
    }
  }
}

#if LUK_G10_FIX && LUK_G12_FIX
// 近处的进度在归档时已经运行。远期行提前预热，截止占位从取景起就保留。
struct LukIslandBoundary: View {
  let date: Date?
  let capturedAt: Date
  var terminal = false
  @Environment(\.displayScale) private var scale

  var interval: ClosedRange<Date>? {
    guard let date, date > capturedAt else { return nil }
    let warmup = LukLyricsActivity.ContentState.islandWarmup
    let anchor = terminal ? capturedAt : max(capturedAt, date.addingTimeInterval(-warmup))
    let start = anchor.addingTimeInterval(-0.25)
    return start...date.addingTimeInterval(date.timeIntervalSince(start))
  }

  var body: some View {
    if let interval {
      let pixel = 1 / max(1, scale)
      // 近处的进度每秒至少走 20 pt。远期行也只合成中央 20 pt 宽的原生进度。
      let duration = interval.upperBound.timeIntervalSince(interval.lowerBound)
      let halfWidth = CGFloat(min(640, max(10, ceil(duration * 10))))
      ProgressView(timerInterval: interval, countsDown: false) {
        EmptyView()
      } currentValueLabel: { EmptyView() }
        .progressViewStyle(.linear)
        .labelsHidden()
        .tint(.white)
        .frame(width: 2 * halfWidth + pixel, height: 8)
        .frame(width: 20 + pixel, height: 8)
        .clipped()
        .background(Color.black)
        .compositingGroup()
        .brightness(-0.25)
        .contrast(30)
        .luminanceToAlpha()
        // 保留进度条的正常布局高度。只从中央一列取样，避免交界时左右各露半句。
        .mask {
          Path(CGRect(x: 10, y: 0, width: pixel, height: 8))
            .fill(.white, style: FillStyle(antialiased: false))
        }
        .compositingGroup()
        .scaleEffect(x: 256 / pixel, y: 40)
        .id(date)
        .transition(.identity)
    } else {
      Color.white
    }
  }
}
#endif

struct LukTimedLyrics<Content: View>: View {
  let state: LukLyricsActivity.ContentState
  var columns: Int? = nil
  var isStale = false
  @ViewBuilder var content: (LukLyricsActivity.ContentState.DisplaySegment) -> Content

  var body: some View {
#if LUK_G10_FIX
    let segments = state.renderSegments(at: .now, columns: columns, isStale: isStale)
#else
    let segments = state.displaySegments(at: .now, columns: columns, isStale: isStale)
#endif
    if segments.count == 1, let only = segments.first {
      content(only)
    } else {
      ZStack(alignment: columns == nil ? .leading : .center) {
        ForEach(segments.indices, id: \.self) { index in
          let part = segments[index]
          content(part)
            .mask { LukLyricBoundary(date: part.start, countsDown: false) }
            .mask { LukLyricBoundary(date: part.end, countsDown: true) }
            .transition(.identity)
        }
      }
      .accessibilityElement(children: .ignore)
      .accessibilityLabel(Text(verbatim: segments.first?.text ?? state.lyricLabel))
    }
  }
}

// 以实际字宽移动整行，避免英文、标点和组合字符在逐格替换时跳动。
struct LukIslandPage: View {
  enum SizeClass {
    case limited, minimal, compact

    var scheduledColumns: Int {
      switch self {
      case .limited: return 2
      case .minimal: return 3
      case .compact: return 4
      }
    }
  }

  let state: LukLyricsActivity.ContentState
  let sizeClass: SizeClass
  var isStale = false

  private let font = UIFont.systemFont(ofSize: 9.5, weight: .medium)
#if LUK_G10_FIX && LUK_G12_FIX
  typealias Segment = LukLyricsActivity.ContentState.DisplaySegment
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @Environment(\.isLuminanceReduced) private var reducedLuminance
#endif

#if LUK_G10_FIX && LUK_G12_FIX && LUK_LYRICS_DIAGNOSTICS
  private static let log = Logger(subsystem: "app.videomusic.player", category: "LukMusic.LyricsDiag61")

  // 取景时间与播放器提交时间分开记录。日期进度是此刻的理论值，实际位置以画面为准。
  private func trace(_ parts: [Segment], at date: Date, layers: PlaybackLayers) {
    let positions = layers.positions
    let columns = sizeClass.scheduledColumns
    let strip = parts.first?.strip
    let start = strip?.interval.lowerBound.timeIntervalSinceReferenceDate ?? 0
    let stop = strip?.interval.upperBound.timeIntervalSinceReferenceDate ?? 0
    let next = parts.first?.end?.timeIntervalSinceReferenceDate ?? 0
    let detail = "t=\(date.timeIntervalSinceReferenceDate) cols=\(columns) stale=\(isStale) " +
      "parts=\(parts.count) cells=\(strip?.count ?? 0) from=\(start) to=\(stop) next=\(next) " +
      "slide=\(parts.first?.slide?.duration ?? 0) slideEnd=\(parts.first?.slide?.end.timeIntervalSinceReferenceDate ?? 0) " +
      "scheduledRow=\(parts.first?.scheduledRow ?? -1) direct=\(positions.count) first=\(positions.last?.fraction ?? -1) " +
      "sliding=\(layers.slide != nil) nextSlide=\(layers.slide != nil && parts.first?.scheduledRow != state.islandMotion?.lineIndex) " +
      "resumeSlide=\(layers.resumeSlide != nil) lateSlide=\(layers.slide != nil && parts.first?.slide == nil) " +
      "catchUp=\(layers.resume?.duration ?? 0) opening=0 clocks=\(layers.clockCount) strips=\(layers.stripCount) " +
      "capturedFirst=\(layers.resume?.capturedFraction ?? -1) bridgeSteps=\(layers.resume?.bridge.count ?? 0) " +
      "bridgeEnd=\(layers.resume?.bridge.end.timeIntervalSinceReferenceDate ?? 0) " +
      "reveal=\(layers.projectionStart?.timeIntervalSinceReferenceDate ?? 0) fixed=\(layers.fixed.count) " +
      "reduceMotion=\(reduceMotion) reducedLuminance=\(reducedLuminance)"
    Self.log.notice("LukMusic.LyricsDiag61 island.render \(state.islandTrace, privacy: .public) \(detail, privacy: .public)")
  }
#endif

  var body: some View {
    let height: CGFloat = sizeClass == .limited ? 28 : 36
    let width: CGFloat = sizeClass == .compact ? 46 : height
    let viewport = width - 4
#if LUK_G10_FIX && LUK_G12_FIX
    let date = Date.now
    let segments = state.renderSegments(at: date, columns: sizeClass.scheduledColumns, isStale: isStale)
    let layers = PlaybackLayers(state: state, segments: segments, at: date, isStale: isStale,
                                animated: !reduceMotion && !reducedLuminance)
    let slide = layers.opening
    let scheduledStart = layers.scheduledStart
#if LUK_LYRICS_DIAGNOSTICS
    let _ = trace(segments, at: date, layers: layers)
#endif
#elseif LUK_G10_FIX
    let segments = state.renderSegments(at: .now, columns: sizeClass.scheduledColumns, isStale: isStale)
#else
    let segments = state.displaySegments(at: .now, columns: sizeClass.scheduledColumns, isStale: isStale)
#endif
    ZStack {
#if !(LUK_G10_FIX && LUK_G12_FIX)
      let scheduledStart = 1
#endif
      if scheduledStart == 1, let current = segments.first {
        currentLine(current, viewport: viewport)
#if LUK_G10_FIX && LUK_G12_FIX
          // 外层 frame 也要立即撤下，避免系统给整个暂停行补上淡出。
          .transition(.identity)
#endif
      }
#if LUK_G10_FIX && LUK_G12_FIX
      // 由常驻容器为整次换段指定时长。只给非对称过渡的入场分支设置动画时，
      // 外层较短的更新动画仍可能提前结束位移。同段重绘不改变终点，也不重新入场。
      ZStack(alignment: .leading) {
        if let slide, let part = segments.first {
          let distance = overflow(part.text, viewport: viewport)
          let travel = distance * CGFloat(slide.to - slide.from)
          lyricText(part.text)
            .offset(x: distance > 0 ? -distance * CGFloat(slide.to) : 0)
            .frame(width: viewport, height: 13, alignment: distance > 0 ? .leading : .center)
            .id(slide.end)
            .transition(.asymmetric(insertion: .offset(x: travel, y: 0), removal: .identity))
        }
      }
      .frame(width: viewport, height: 13)
      .animation(slide.map { Animation.linear(duration: $0.duration).delay($0.delay) }, value: slide?.end)
      // 播放接管视口时先盖住暂停字形。黑底独立于平移和交接遮罩，迟到时也立即生效。
      .background(scheduledStart == 0 ? Color.black : Color.clear)
      .animation(nil, value: scheduledStart)

      playbackLayers(layers, viewport: viewport)
        .foregroundStyle(.white)
        .transition(.identity)
#else
      ZStack {
        ForEach(segments.dropFirst(scheduledStart), id: \.start) { part in
          scheduledLine(part, viewport: viewport)
            .background(Color.black)
#if LUK_G10_FIX
            .mask {
              scheduledBoundary(part.start)
            }
#else
            .mask { LukLyricBoundary(date: part.start, countsDown: false, horizontalScale: 120) }
#endif
            .transition(.identity)
        }
      }
      .transition(.identity)
#endif
    }
    .clipped()
#if LUK_G10_FIX && LUK_G12_FIX
    // 已过期的重取只有一个静态音符，也要挡住整块旧歌词。
    .background(Color.black)
    // 系统刷新整份播放排程时也不能给不同句子补淡变。内层只显式驱动位移。
    .compositingGroup()
    .transition(.identity)
    .animation(nil, value: state.playing)
    .transaction { transaction in
      if state.usesIslandClock { transaction.animation = nil }
    }
#endif
    .frame(width: width, height: height)
    .clipShape(Capsule().inset(by: 0.7))
    .accessibilityElement(children: .ignore)
    .accessibilityLabel(Text(verbatim: segments.first?.text ?? state.lyricLabel))
  }

#if LUK_G10_FIX && LUK_G12_FIX
  // 每行只用一套日期进度。剩余不超过三个位置时直接画字，省去整行选格和投影。
  // 数组按时间倒序保存，末项是最近的可见位置。
  struct PlaybackLayers {
    let capturedAt: Date
    let scheduledStart: Int
    let slide: LukLyricsActivity.ContentState.IslandSlide?
    let resume: Resume?
    let resumeSlide: LukLyricsActivity.ContentState.IslandSlide?
    let handoff: Date?
    let positions: [Segment]
    let projected: ArraySlice<Segment>
    let fixed: ArraySlice<Segment>

    var projectionStart: Date? { positions.first?.end ?? handoff }
    var stripCount: Int { projected.compactMap(\.strip).count + (resume == nil ? 0 : 1) }
    var clockCount: Int {
      let rows = positions.count + projected.count + fixed.count
      return rows + stripCount - (rows > 0 && (handoff == nil || slide != nil) ? 1 : 0)
    }
    var fixedStart: Date? { projected.isEmpty ? projectionStart : fixed.last?.start }
    var opening: LukLyricsActivity.ContentState.IslandSlide? { resumeSlide ?? slide }
    var remainingRows: ArraySlice<Segment> { projected.dropLast(slide == nil ? 0 : 1) }
    var remainingStart: Date? { slide == nil ? projectionStart : remainingRows.last?.start }

    @MainActor
    init(state: LukLyricsActivity.ContentState, segments: [Segment], at date: Date, isStale: Bool, animated: Bool) {
      capturedAt = date
      let onClock = state.usesIslandClock && segments.first?.start != nil
      scheduledStart = onClock ? 0 : 1
      let scheduled = segments.dropFirst(scheduledStart)
      let layers = LukIslandPage.projectedSegments(scheduled)
      // 每层一个起点，另加选格进度。没有衔接或平移时首层立即可见，省下一个起点。
      let clocks = layers.count + layers.compactMap(\.strip).count
      let spare = LukLyricsActivity.ContentState.islandTimerLimit - clocks
      resume = animated && !isStale && onClock && spare >= 1 ? Resume(state: state, layers: layers, at: date) : nil
      if let resume {
        resumeSlide = .init(frozen: resume.fraction, target: resume.target, at: date, until: resume.bridge.end)
      } else {
        resumeSlide = nil
      }
      // 系统省略入场动画时直接展示原条带。迟到一格以上但余时足够时也可从当前进度平移。
      if animated, !isStale, resume == nil, let candidate = segments.first?.slide, let strip = segments.first?.strip,
         candidate.end <= (state.displayUntil ?? .distantFuture),
         candidate.duration >= 0.8 || candidate.from - (state.islandMotion?.startFraction ?? 0) < 1 / Double(strip.count) {
        slide = candidate
      } else if animated, onClock, !isStale, resume == nil, state.liveSamples == true,
                let motion = state.islandMotion, let submitted = motion.lineIndex, let current = segments.first,
                let row = current.scheduledRow, let strip = current.strip,
                row > submitted || (row == submitted && motion.duration > 0 &&
                  date >= strip.movement.lowerBound.addingTimeInterval(
                    strip.end.timeIntervalSince(strip.movement.lowerBound) * motion.fraction)) {
        let next = LukLyricsActivity.ContentState.IslandSlide(scheduled: strip, at: date)
        slide = next.flatMap { $0.end <= (state.displayUntil ?? .distantFuture) ? $0 : nil }
      } else {
        slide = nil
      }
      let start = resume?.bridge.end ?? slide?.end ?? (onClock ? nil : scheduled.first?.start)
      handoff = start
      // 只排一次。3128 会把多余的时钟全用来重画已有条带的句首，另加一层交接遮罩。
      // 平移交接不能只保留终点。首次直接挂载和跳过动画时仍需当前行的完整条带。
      let visible = resume?.positions ?? (onClock && slide == nil
        ? LukIslandPage.foregroundPositions(in: layers, at: date, handoff: start) : [])
      // 一个条带原占起点和选格两个时钟。续播多用一个时钟，第三个直绘位置只能用余量。
      let extra = spare + (start == nil ? 1 : 0) - (resume == nil ? 0 : 1)
      positions = visible.count <= min(3, 2 + extra) ? visible : []
      let remaining = layers.dropLast(positions.isEmpty ? 0 : 1)
      // 末个运动行以后的固定歌词和到期占位只需要一行高，不参与整张位置表的投影。
      let split = remaining.firstIndex { $0.strip != nil } ?? remaining.endIndex
      projected = remaining[split...]
      fixed = remaining[..<split]
    }
  }

  func playbackLayers(_ layers: PlaybackLayers, viewport: CGFloat) -> some View {
    ZStack {
      // 系统执行入场动画时让出视口给下层的连续平移。若直接挂载最终布局，
      // 不透明的日期条带立即盖住平移终点，仍能独立从暂停位置向前走。
      ZStack {
        if let resume = layers.resume, let current = resume.positions.last {
          let distance = overflow(current.text, viewport: viewport)
          let travel = distance * CGFloat(resume.target - resume.fraction)
          LukIslandProjection(viewport: viewport, rows: resume.bridge.rows) {
            LukIslandStrip(strip: resume.bridge, viewport: viewport, distance: travel, capturedAt: layers.capturedAt) {
              lyricText(current.text).offset(x: -distance * CGFloat(resume.fraction))
            }
          }
          .background(Color.black)
          .id(resume.bridge.end)
          .transition(.asymmetric(insertion: .offset(x: 2 * viewport, y: 0), removal: .identity))
        } else if let slide = layers.slide, let row = layers.projected.last {
          // 以前直到交接才揭开首行，系统跳过动画时会先看到静止终点。
          // 只在动画确实执行时让位。直接挂载时从首帧就按日期选格。
          scheduledLine(row, viewport: viewport, capturedAt: layers.capturedAt)
            .clipped()
            .background(Color.black)
            .id(slide.end)
            .transition(.asymmetric(insertion: .offset(x: 2 * viewport, y: 0), removal: .identity))
        }
      }
      .animation(layers.opening.map { Animation.linear(duration: 0.001).delay($0.delay + $0.duration) },
                 value: layers.opening?.end)
      if let current = layers.positions.last {
        let distance = overflow(current.text, viewport: viewport)
        LukIslandPositions(positions: layers.positions, firstStart: layers.handoff, capturedAt: layers.capturedAt) {
          fixedLine($0, distance: distance, viewport: viewport)
        }
      }
      if !layers.remainingRows.isEmpty {
        projectedLayers(layers.remainingRows, viewport: viewport, firstStart: layers.remainingStart,
                        capturedAt: layers.capturedAt)
      }
      if !layers.fixed.isEmpty {
        LukIslandPositions(positions: Array(layers.fixed), firstStart: layers.fixedStart,
                           capturedAt: layers.capturedAt) { part in
          fixedLine(part, distance: overflow(part.text, viewport: viewport), viewport: viewport)
        }
      }
    }
  }

  // 排程单独记录尾字供截止、重取和无运动的行使用。已有条带时末格保留到换句。
  static func projectedSegments(_ parts: ArraySlice<Segment>) -> [Segment] {
    var layers: [Segment] = []
    for var part in parts.reversed() {
      if let strip = part.strip, let tail = layers.last, tail.start == strip.end,
         tail.fraction == 1, tail.scheduledRow == part.scheduledRow, tail.text == part.text {
        part.end = tail.end
        layers.removeLast()
      }
      layers.append(part)
    }
    return layers
  }

  struct Resume {
    let fraction: Double
    let capturedFraction: Double
    let target: Double
    let bridge: LukLyricsActivity.ContentState.IslandStrip
    let positions: [Segment]
    var duration: TimeInterval { bridge.end.timeIntervalSince(bridge.movement.lowerBound) }

    @MainActor
    init?(state: LukLyricsActivity.ContentState, layers: [Segment], at date: Date) {
      guard state.liveSamples == true, let frozen = state.islandResumeFraction, (0...1).contains(frozen),
            let current = layers.last, let strip = current.strip, let end = current.end,
            let row = state.islandMotion?.lineIndex, current.scheduledRow == row,
            current.text == state.lyricLabel, end.timeIntervalSince(date) >= 0.4 else { return nil }
      let available = LukIslandPage.foregroundPositions(in: layers, at: date, handoff: nil)
      guard let first = available.last?.fraction, first - frozen > 1 / Double(strip.count) else { return nil }

      // 取约 0.9 秒后的首个原定步界，接近行末时接到尾字。
      let aim = date.addingTimeInterval(0.9)
      let index = available.lastIndex { ($0.start ?? .distantPast) >= aim } ?? 0
      guard let handoff = available[index].start, let to = available[index].fraction else { return nil }
      let remaining = handoff.timeIntervalSince(date)
      let frame = 1.0 / 20
      guard remaining >= 4 * frame else { return nil }

      // 按取景到上屏最多 330 ms、相邻画面相隔 50 ms 回放。常规衔接每帧最多两步，
      // 离交接太近时改为每帧一步，保留至少四步。进度在预留时间内已运行。
      let dense = remaining >= 0.33 - frame + Double(strip.count) * frame / 2
      var delay = min(remaining - 4 * frame, 0.33 - (dense ? frame : 2 * frame))
      if dense {
        // 按实际追赶距离反推起步时间。330 ms 内最多追上原行两格，
        // 暂停位置只落后少量时不必同样等 280 ms 才开始走。
        let travel = (to - frozen) * Double(strip.count)
        delay = travel * 0.33 <= 2 * remaining ? 0
          : min(delay, (travel * 0.33 - 2 * remaining) / (travel - 2))
      }
      let steps = dense ? strip.count : max(4, Int((remaining - delay) / frame))
      fraction = frozen
      capturedFraction = first
      target = to
      bridge = .init(count: steps, movement: date.addingTimeInterval(delay)...handoff)
      positions = Array(available[...index])
    }
  }

  // 仅计算当前行还可见的字位和日期，供续播选择交接点。长段始终由原条带绘制。
  static func foregroundPositions(in layers: [Segment], at date: Date, handoff: Date?) -> [Segment] {
    guard let row = layers.last, let start = row.start, let end = row.end else { return [] }
    let visible = max(date, handoff ?? date)
    // 恰在尾字重取时，让它留在普通视口，不随下一行一起投影。
    guard let strip = row.strip else {
      if row.fraction == 1, end > visible, layers.dropLast().last?.strip != nil { return [row] }
      return []
    }
    guard end > strip.end else { return [] }
    var next = end
    var positions: [Segment] = []
    for index in (0...strip.count).reversed() {
      if next <= visible { break }
      let fraction = Double(index) / Double(strip.count)
      let boundary = index == 0 ? start : strip.boundary(index)
      positions.append(Segment(text: row.text, start: boundary, end: next, fraction: fraction,
                               scheduledRow: row.scheduledRow))
      next = boundary
    }
    return positions
  }

  // 每行先选字位，再用视口大小的实底和日期遮罩换句。首行的平移或续播交接
  // 只控制这一行，即使它尚未揭开，后续行也能按自己的起点独立盖住旧字。
  func projectedLayers(_ layers: ArraySlice<Segment>, viewport: CGFloat, firstStart: Date? = nil,
                       capturedAt: Date = .now) -> some View {
    LukIslandPositions(positions: Array(layers), firstStart: firstStart, capturedAt: capturedAt) { part in
      scheduledLine(part, viewport: viewport, capturedAt: capturedAt)
    }
    .foregroundStyle(.white)
  }
#endif

#if LUK_G10_FIX && !LUK_G12_FIX
  @ViewBuilder
  private func scheduledBoundary(_ date: Date?) -> some View {
    if state.islandInterval != nil, let start = date {
      ProgressView(timerInterval: start.addingTimeInterval(-0.05)...start, countsDown: false) {
        EmptyView()
      } currentValueLabel: { EmptyView() }
        .progressViewStyle(.linear)
        .tint(.white)
        .contrast(30)
        .luminanceToAlpha()
        .scaleEffect(x: 120, y: 40)
    } else {
      LukLyricBoundary(date: date, countsDown: false, horizontalScale: 120)
    }
  }
#endif

  private func currentLine(_ part: LukLyricsActivity.ContentState.DisplaySegment, viewport: CGFloat) -> some View {
    let text = part.text
    let distance = overflow(text, viewport: viewport)
    let legacy = Double(state.islandCursor ?? state.islandStart ?? 0) / Double(max(1, text.count - 1))
#if LUK_G10_FIX
    let submitted = part.presentation ?? state.islandMotion
    let fraction = min(1, max(0, part.fraction ?? submitted?.fraction ?? legacy))
    let motion = state.playing && !isStale && part.fraction == nil ? submitted : nil
#else
    let fraction = min(1, max(0, part.fraction ?? state.islandMotion?.fraction ?? legacy))
    let motion = state.playing && !isStale && part.fraction == nil ? state.islandMotion : nil
#endif
    let duration = motion?.duration ?? 0
#if LUK_G10_FIX
    let animation = part.delay > 0 ? Animation.linear(duration: duration).delay(part.delay) : .linear(duration: duration)
#else
    let animation = Animation.linear(duration: duration)
#endif
    // 正常样本复用排程锚点。暂停及拖动会更换锚点，重入时从新位置继续平移。
    let travel = distance * CGFloat(fraction - (motion?.startFraction ?? fraction))
    let entry: AnyTransition = duration > 0 && travel > 0
      ? .offset(x: travel, y: 0).animation(animation) : .identity
    let anchor = LukLyricsSchedule.decode(state.lyricSchedule)?.anchorDate.timeIntervalSinceReferenceDate ?? 0
    let track = state.playback?.trackID ?? "\(state.title):\(state.artist)"
    let row = state.islandMotion?.lineIndex ?? -1
#if LUK_G10_FIX
    let segment = part.presentation == nil ? "" : ":\(state.islandMotion?.fraction ?? 0)"
#endif
    return lyricText(text)
      .offset(x: -distance * CGFloat(fraction))
      .animation(duration > 0 ? animation : nil, value: fraction)
#if LUK_G10_FIX
      // 系统按视图身份触发入场位移。同一动画段的重复归档保持身份稳定。
      .id("\(track):\(row):\(text):\(anchor):\(state.playing):\(isStale)\(segment)")
#else
      .id("\(track):\(row):\(text):\(anchor):\(state.playing):\(isStale)")
#endif
      .transition(AnyTransition.asymmetric(insertion: entry, removal: .identity))
      .frame(width: viewport, height: 13, alignment: distance > 0 ? .leading : .center)
  }

  @ViewBuilder
  private func scheduledLine(_ part: LukLyricsActivity.ContentState.DisplaySegment, viewport: CGFloat,
                             capturedAt: Date = .now) -> some View {
    let distance = overflow(part.text, viewport: viewport)
#if LUK_G10_FIX && LUK_G12_FIX
    if let strip = part.strip, distance > 0 {
      LukIslandProjection(viewport: viewport, rows: strip.rows) {
        LukIslandStrip(strip: strip, viewport: viewport, distance: distance, capturedAt: capturedAt) {
          lyricText(part.text)
        }
      }
    } else {
      fixedLine(part, distance: distance, viewport: viewport)
    }
#else
    fixedLine(part, distance: distance, viewport: viewport)
#endif
  }

  private func fixedLine(_ part: LukLyricsActivity.ContentState.DisplaySegment, distance: CGFloat, viewport: CGFloat) -> some View {
    lyricText(part.text)
      .offset(x: -distance * CGFloat(min(1, max(0, part.fraction ?? 0))))
      .frame(width: viewport, height: 13, alignment: distance > 0 ? .leading : .center)
  }

  private func overflow(_ text: String, viewport: CGFloat) -> CGFloat {
    max(0, ceil((text as NSString).size(withAttributes: [.font: font]).width) - viewport)
  }

  private func lyricText(_ text: String) -> some View {
    Text(verbatim: text)
      .font(Font(font)).lineLimit(1).fixedSize()
      .contentTransition(.identity)
  }
}

#if LUK_G10_FIX && LUK_G12_FIX
// 在视口内同时切换整句文字和实底，首个直绘位置也能从续播条带按时接管。
struct LukIslandPositions<Content: View>: View {
  let positions: [LukLyricsActivity.ContentState.DisplaySegment]
  var firstStart: Date? = nil
  let capturedAt: Date
  @ViewBuilder var content: (LukLyricsActivity.ContentState.DisplaySegment) -> Content

  var body: some View {
    ZStack {
      ForEach(positions.reversed(), id: \.start) { part in
        let boundary = part.start == positions.last?.start ? firstStart : part.start
        content(part)
          .clipped()
          .background(Color.black)
          .mask { LukIslandBoundary(date: boundary, capturedAt: capturedAt, terminal: part.end == nil) }
          .transition(.identity)
      }
    }
    .transition(.identity)
  }
}

private enum LukIslandGrid {
  // 每格两个 9 pt 的取样区，奇偶列均按整点平移。文字仍居中放在前 17 pt。
  static let pitch: CGFloat = 18
  static let cellHeight = pitch - 1
}

// 只把本行选中的格子投回唯一视口。
struct LukIslandProjection<Content: View>: View {
  let viewport: CGFloat
  let rows: Int
  @ViewBuilder var content: () -> Content
  @Environment(\.layoutDirection) private var direction

  var body: some View {
    let pitch = LukIslandGrid.pitch
    let step = rows > 8 ? pitch : -pitch
    let four = content()
      .compositingGroup()
      .shadow(color: .white, radius: 0, y: step)
      .compositingGroup()
      .shadow(color: .white, radius: 0, y: 2 * step)
    Group {
      if rows > 8 {
        four.compositingGroup()
          .shadow(color: .white, radius: 0, y: 4 * pitch)
          .compositingGroup()
          .shadow(color: .white, radius: 0, y: -8 * pitch)
          .offset(y: -7 * pitch)
      } else if rows > 4 {
        four.compositingGroup()
          .shadow(color: .white, radius: 0, y: -4 * pitch)
      } else {
        four
      }
    }
    .frame(height: LukIslandGrid.cellHeight, alignment: .top)
    .clipped()
    .compositingGroup()
    .shadow(color: .white, radius: 0, x: direction == .leftToRight ? -viewport : viewport)
    .frame(width: viewport, height: 13, alignment: .leading)
    .clipped()
  }
}

// 奇偶字位分列铺排，整行共用一条日期进度，避免跨列、到尾时两套时钟各选一格。
struct LukIslandStrip<Content: View>: View {
  let strip: LukLyricsActivity.ContentState.IslandStrip
  let viewport: CGFloat
  let distance: CGFloat
  var capturedAt: Date = .now
  @ViewBuilder var content: () -> Content
  @Environment(\.layoutDirection) private var direction
  @Environment(\.displayScale) private var scale
  static var pitch: CGFloat { LukIslandGrid.pitch }
  private var pitch: CGFloat { Self.pitch }
  private var rows: Int { strip.rows }

  var body: some View {
    HStack(alignment: .top, spacing: 0) {
      column(first: 0, count: rows)
      column(first: 1, count: strip.count + 1 - rows)
    }
    .mask { selectedRow }
  }

  private func column(first: Int, count: Int) -> some View {
    // 同列每格跨两个字位。超过八格时从第九格向上复制，最远只投八格。
    let step = -distance / CGFloat(strip.count)
    let advance = 2 * step
    // 多次复制若落在小数像素上，每一层都会再插值一次。按整组的末格对齐像素，
    // 相邻两组只取累计位移的差，避免把单步取整误差累加到尾字。
    let pixels = max(1, scale)
    func aligned(_ value: CGFloat) -> CGFloat { (value * pixels).rounded() / pixels }
    let dx = direction == .leftToRight ? advance : -advance
    let pair = aligned(dx)
    let fourShift = aligned(3 * dx)
    let eightShift = aligned(7 * dx)
    let origin: CGFloat = count > 8 ? 8 : 0
    let four = content()
      .frame(width: viewport + distance, height: 13, alignment: .leading)
      .clipped()
      .frame(height: LukIslandGrid.cellHeight)
      .compositingGroup()
      .shadow(color: .white, radius: 0, x: pair, y: pitch)
      .compositingGroup()
      .shadow(color: .white, radius: 0, x: fourShift - pair, y: 2 * pitch)
    return Group {
      if count > 8 {
        four.compositingGroup()
          .shadow(color: .white, radius: 0, x: eightShift - fourShift, y: 4 * pitch)
          .compositingGroup()
          .shadow(color: .white, radius: 0, x: -aligned(8 * dx), y: -8 * pitch)
      } else if count > 4 {
        four.compositingGroup()
          .shadow(color: .white, radius: 0, x: eightShift - fourShift, y: 4 * pitch)
      } else {
        four
      }
    }
    .offset(x: aligned(CGFloat(first) * step) + aligned(origin * advance), y: origin * pitch)
    .frame(width: viewport, height: CGFloat(count) * pitch, alignment: .topLeading)
    .clipped()
  }

  private var selectedRow: some View {
    // 进度每步走半格。第二列的取样点比第一列晚半格，整张遮罩只需一列的高度。
    let dx = direction == .leftToRight ? viewport : -viewport
    let pixel = 1 / max(1, scale)
    let center = selection
      .compositingGroup()
      .shadow(color: .white, radius: 0, x: dx, y: -pitch / 2)
      .offset(y: (pitch / 2 - 1) / 2)
      .frame(width: 2 * viewport, height: CGFloat(rows) * pitch, alignment: .topLeading)
      .clipped()
      .mask { rowSamples(offset: scale >= 3 ? pixel : 0, height: pixel) }
    // 3 倍屏的 1 pt 有三行，换格时边缘可能停在其间。只复制一个物理行，补满整点再铺高。
    return Group {
      if scale >= 3 {
        center.compositingGroup()
          .shadow(color: .white, radius: 0, y: -pixel)
          .compositingGroup()
          .shadow(color: .white, radius: 0, y: 2 * pixel)
          .mask { rowSamples(offset: 0, height: 1) }
      } else if scale >= 2 {
        center.compositingGroup()
          .shadow(color: .white, radius: 0, y: pixel)
      } else {
        center
      }
    }
    .compositingGroup()
    .shadow(color: .white, radius: 0, y: -1)
    .compositingGroup()
    .shadow(color: .white, radius: 0, y: -2)
    .compositingGroup()
    .shadow(color: .white, radius: 0, y: -4)
    .compositingGroup()
    .shadow(color: .white, radius: 0, y: 8)
  }

  private func rowSamples(offset: CGFloat, height: CGFloat) -> some View {
    Path { path in
      for index in 0..<rows {
        let y = CGFloat(index) * pitch + (LukIslandGrid.cellHeight - 1) / 2 + offset
        path.addRect(CGRect(x: 0, y: y, width: 2 * viewport, height: height))
      }
    }.fill(.white, style: FillStyle(antialiased: false))
  }

  private var selection: some View {
    let slot = pitch / 2
    let length = slot * CGFloat(strip.count)
    let progress = strip.progress(at: capturedAt)
    // 黑色进度遮住自己的白色投影，仅露出末端一格。顶部补首格，底部接住满进度的尾字。
    return VStack(spacing: 0) {
      Color.white.frame(height: slot)
      ProgressView(timerInterval: progress.start...strip.interval.upperBound, countsDown: false) {
        EmptyView()
      } currentValueLabel: { EmptyView() }
        .progressViewStyle(.linear)
        .labelsHidden()
        .tint(.white)
        .frame(width: slot * CGFloat(progress.steps), height: 8)
        .frame(width: length, alignment: .trailing)
        .clipped()
        .environment(\.colorScheme, .dark)
        .background(Color.black)
        .compositingGroup()
        // 在亮度转为透明度之前处理临界灰度，随后只对同一份透明度取相邻格的差。
        .brightness(-0.0625)
        .contrast(30)
        .luminanceToAlpha()
        .scaleEffect(y: 40)
        .rotationEffect(.degrees(90))
        .frame(width: viewport, height: length)
        .clipped()
        .environment(\.layoutDirection, .leftToRight)
      Color.clear.frame(height: slot)
    }
    .frame(width: viewport)
    .colorMultiply(.black)
    .compositingGroup()
    .shadow(color: .white, radius: 0, y: slot)
    // 两个半透明进度相减仍会留下灰带。在复制格心前只保留亮边，避免放大残影。
    .background(Color.black)
    .compositingGroup()
    .contrast(30)
    .luminanceToAlpha()
    .frame(height: length + slot, alignment: .bottom)
    .clipped()
  }
}
#endif

struct LukWidgetSnapshot: Codable, Equatable {
  let title: String
  let artist: String
  let playing: Bool

  static var file: URL? {
    guard let group = Bundle.main.object(forInfoDictionaryKey: "LukMusicAppGroupIdentifier") as? String, group.hasPrefix("group."),
          let root = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group)
    else { return nil }
    return root.appendingPathComponent("luk-widget-playback.json")
  }

  static func read() -> Self? {
    guard let file, let data = try? Data(contentsOf: file) else { return nil }
    return try? JSONDecoder().decode(Self.self, from: data)
  }
}

enum LukPlaybackAction: String, AppEnum {
  case previous, toggle, next
  static var typeDisplayRepresentation = TypeDisplayRepresentation(name: "播放操作")
  static var caseDisplayRepresentations: [Self: DisplayRepresentation] = [
    .previous: "上一首", .toggle: "播放或暂停", .next: "下一首",
  ]
}

@MainActor
enum LukWidgetPlayback {
  // AudioPlaybackIntent 在宿主进程执行。Flutter 准备好后才交付控制命令。
  static var command: ((String) async throws -> Void)?
  static var currentTrackID: (() -> String?)?
}

enum LukPlaybackError: LocalizedError {
  case unavailable, noTrack
  var errorDescription: String? {
    switch self {
    case .unavailable: return "播放器尚未就绪，请打开 LukMusic 后重试。"
    case .noTrack: return "没有可操作的歌曲，请先选择歌曲。"
    }
  }
}

struct LukWidgetPlaybackIntent: AudioPlaybackIntent {
  static var title: LocalizedStringResource = "控制 LukMusic 播放"
  @Parameter(title: "操作") var action: LukPlaybackAction
  @Parameter(title: "当前曲目标识") var trackID: String?
  init() {}
  init(_ action: LukPlaybackAction) { self.action = action }
  init(_ action: LukPlaybackAction, trackID: String?) {
    self.init(action)
    self.trackID = trackID
  }

  @MainActor
  func perform() async throws -> some IntentResult {
    #if !LUK_WIDGET_EXTENSION
    if LukWidgetPlayback.command == nil {
      try await requestToContinueInForeground("打开 LukMusic 以恢复播放器")
      for _ in 0..<50 where LukWidgetPlayback.command == nil {
        try await Task.sleep(nanoseconds: 100_000_000)
      }
    }
    #endif
    guard let command = LukWidgetPlayback.command else { throw LukPlaybackError.unavailable }
    if let trackID, LukWidgetPlayback.currentTrackID?() != trackID { throw LukPlaybackError.noTrack }
    try await command(action.rawValue)
    return .result()
  }
}

#if !LUK_WIDGET_EXTENSION
extension LukWidgetPlaybackIntent: ForegroundContinuableIntent {}
#endif
