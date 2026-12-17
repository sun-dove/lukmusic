import ActivityKit
import AppIntents
import Compression
import Foundation
import SwiftUI
import UIKit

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

    var lockScreenText: String { line }
    var showsIslandLyrics: Bool { playing }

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

  func compressedData(for content: LukLyricsActivity.ContentState) -> Data? {
    var lower = 0
    var upper = lines.count
    var best: Data?
    var bestCount = -1

    while lower <= upper {
      let count = lower + (upper - lower) / 2
      var candidate = self
      candidate.lines = Array(lines.prefix(count))
      candidate.truncatedAt = count < lines.count ? lines[count].time : nil
      guard let data = candidate.encode() else {
        upper = count - 1
        continue
      }
      var measured = content
      measured.lyricSchedule = data
      let size = (try? JSONEncoder().encode(measured).count) ?? Int.max
      if size <= Self.maximumStateBytes {
        best = data
        bestCount = count
        lower = count + 1
      } else {
        upper = count - 1
      }
    }

    guard bestCount >= 0 else { return nil }
    var count = bestCount + 1
    while count <= lines.count {
      var candidate = self
      candidate.lines = Array(lines.prefix(count))
      candidate.truncatedAt = count < lines.count ? lines[count].time : nil
      guard let data = candidate.encode() else { break }
      var measured = content
      measured.lyricSchedule = data
      guard let encodedState = try? JSONEncoder().encode(measured),
            encodedState.count <= Self.maximumStateBytes else { break }
      best = data
      count += 1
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
          schedule.truncatedAt?.isFinite != false,
          schedule.lines.allSatisfy({ $0.time.isFinite && $0.text.utf8.count <= 380 }),
          ordered else { return nil }
    return schedule
  }

  func line(at date: Date) -> String {
    let time = lyricTime(at: date)
    if let truncatedAt, time >= truncatedAt { return metadata }
    let index = upperBound(for: time) - 1
    return index >= 0 ? lines[index].text : initialLine
  }

  func mediaPosition(at date: Date) -> Double {
    let elapsed = max(0, date.timeIntervalSince(anchorDate))
    let position = anchorPosition + elapsed * speed
    return duration > 0 ? min(max(0, position), duration) : max(0, position)
  }

  func islandWindow(at date: Date, columns: Int) -> String {
    let time = lyricTime(at: date)
    if let truncatedAt, time >= truncatedAt { return metadata }
    let index = upperBound(for: time) - 1
    guard index >= 0 else { return String(Self.islandText(initialLine).prefix(columns)) }
    let text = Self.islandText(lines[index].text)
    let maximumOffset = max(0, text.count - columns)
    guard maximumOffset > 0, let end = endTime(for: index), end > lines[index].time else {
      return String(text.prefix(columns))
    }
    let progress = min(1, max(0, (time - lines[index].time) / (end - lines[index].time)))
    let offset = min(maximumOffset, Int(progress * Double(maximumOffset)))
    return String(text.dropFirst(offset).prefix(columns))
  }

  func nextUpdate(after date: Date, columns: Int?) -> Date? {
    let time = lyricTime(at: date)
    let index = upperBound(for: time) - 1
    let nextLineTime = index + 1 < lines.count ? lines[index + 1].time : truncatedAt
    let lineChange = nextLineTime.flatMap(wallDate(forLyricTime:))
    guard let columns, index >= 0,
          Self.islandText(lines[index].text).count > columns,
          let end = endTime(for: index), end > lines[index].time else { return lineChange }
    let maximumOffset = Self.islandText(lines[index].text).count - columns
    let progress = min(1, max(0, (time - lines[index].time) / (end - lines[index].time)))
    let currentOffset = min(maximumOffset, Int(floor(progress * Double(maximumOffset) + 1e-9)))
    guard currentOffset < maximumOffset else { return lineChange }
    let nextFraction = Double(currentOffset + 1) / Double(maximumOffset)
    let nextTime = lines[index].time + nextFraction * (end - lines[index].time)
    guard let scrollDate = wallDate(forLyricTime: nextTime) else { return lineChange }
    return min(lineChange ?? scrollDate, scrollDate)
  }

  func previousUpdate(before date: Date, columns: Int?) -> Date? {
    guard speed > 0 else { return nil }
    let time = lyricTime(at: date)
    var previous: Date?
    func include(_ lyricTime: Double) {
      guard let candidate = wallDate(forLyricTime: lyricTime), candidate < date else { return }
      if let previous, previous >= candidate { return }
      previous = candidate
    }
    if let truncatedAt, time >= truncatedAt {
      include(truncatedAt)
      return previous
    }
    let index = upperBound(for: time) - 1
    guard index >= 0 else { return nil }
    include(lines[index].time)
    guard let columns, Self.islandText(lines[index].text).count > columns,
          let end = endTime(for: index), end > lines[index].time else { return previous }
    let maximumOffset = Self.islandText(lines[index].text).count - columns
    let progress = min(1, max(0, (time - lines[index].time) / (end - lines[index].time)))
    let currentOffset = min(maximumOffset, Int(floor(progress * Double(maximumOffset) + 1e-9)))
    guard currentOffset > 0 else { return previous }
    include(lines[index].time + Double(currentOffset) / Double(maximumOffset) * (end - lines[index].time))
    return previous
  }

  private var metadata: String {
    if title.isEmpty { return artist.isEmpty ? initialLine : artist }
    return artist.isEmpty ? title : "\(title) · \(artist)"
  }

  private func lyricTime(at date: Date) -> Double {
    max(0, mediaPosition(at: date) + offset)
  }

  private func wallDate(forLyricTime time: Double) -> Date? {
    guard speed > 0 else { return nil }
    let position = max(0, time - offset)
    let date = anchorDate.addingTimeInterval((position - anchorPosition) / speed)
    return date > anchorDate ? date : nil
  }

  private func endTime(for index: Int) -> Double? {
    if index + 1 < lines.count { return lines[index + 1].time }
    guard duration > 0 else { return nil }
    return max(lines[index].time, duration + offset)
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
    var encoder = PropertyListEncoder()
    encoder.outputFormat = .binary
    guard let raw = try? encoder.encode(self) else { return nil }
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

@available(iOS 18.0, *)
struct LukLyricsTimeFormatStyle: DiscreteFormatStyle {
  typealias FormatInput = Date
  typealias FormatOutput = String

  let schedule: LukLyricsSchedule
  let columns: Int?

  func format(_ value: Date) -> String {
    if let columns { return schedule.islandWindow(at: value, columns: columns) }
    return schedule.line(at: value)
  }

  func discreteInput(after input: Date) -> Date? {
    schedule.nextUpdate(after: input, columns: columns)
  }

  func discreteInput(before input: Date) -> Date? {
    schedule.previousUpdate(before: input, columns: columns)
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

  var body: some View {
    let text = state.lyricLabel
    let schedule = LukLyricsSchedule.decode(state.lyricSchedule)
    let height: CGFloat = sizeClass == .limited ? 28 : 36
    let width: CGFloat = sizeClass == .compact ? 46 : height
    let viewport = width - 4
    let font = UIFont.systemFont(ofSize: 10, weight: .medium)
    let textWidth = ceil((text as NSString).size(withAttributes: [.font: font]).width)
    let distance = max(0, textWidth - viewport)
    let legacy = Double(state.islandCursor ?? state.islandStart ?? 0) / Double(max(1, text.count - 1))
    let fraction = min(1, max(0, state.islandMotion?.fraction ?? legacy))
    let duration = state.playing ? state.islandMotion?.duration ?? 0 : 0
    // 系统可能合并句首与首段更新。插入新行时从本段起点移入，后续段沿用整行平移。
    let travel = distance * CGFloat(fraction - (state.islandMotion?.startFraction ?? fraction))
    let entry: AnyTransition = duration > 0 && travel > 0
      ? .offset(x: travel, y: 0).animation(.linear(duration: duration)) : .identity
    let fade = min(0.14, 4 / viewport)
    Group {
      if #available(iOS 18.0, *), let schedule {
        Text(.currentDate, format: LukLyricsTimeFormatStyle(schedule: schedule,
                                                           columns: sizeClass.scheduledColumns))
          .contentTransition(.interpolate)
          .frame(width: viewport, height: 13, alignment: .center)
      } else {
        Text(verbatim: text)
          .contentTransition(.identity)
          .offset(x: -distance * CGFloat(fraction))
          .animation(duration > 0 ? .linear(duration: duration) : nil, value: fraction)
          .id("\(state.islandMotion?.lineIndex ?? -1):\(state.line)")
          .transition(AnyTransition.asymmetric(insertion: entry, removal: .identity))
          .frame(width: viewport, height: 13, alignment: distance > 0 ? .leading : .center)
          .mask(LinearGradient(stops: [
            .init(color: distance > 0 && fraction > 0 ? .clear : .white, location: 0),
            .init(color: .white, location: fade),
            .init(color: .white, location: 1 - fade),
            .init(color: distance > 0 && fraction < 1 ? .clear : .white, location: 1),
          ], startPoint: .leading, endPoint: .trailing))
      }
    }
      .font(Font(font)).lineLimit(1).fixedSize()
      .clipped()
      .frame(width: width, height: height)
      .clipShape(Capsule().inset(by: 0.7))
      .accessibilityLabel(Text(verbatim: text))
  }
}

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
