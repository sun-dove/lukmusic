import ActivityKit
import AppIntents
import Foundation
import SwiftUI

struct LukLyricsActivity: ActivityAttributes {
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

    var wideParts: (leading: String?, trailing: String) {
      guard let islandStart else { return Self.compactParts(line) }
      let text = Self.islandText(line)
      guard text.count > 4 else { return (nil, text) }
      // 紧凑岛两端各两行，每行至多五字。复用小岛进度，整段仍能放下时保持原位。
      let stride = 3 * Self.islandStep
      let start = max(0, min(islandStart / stride * stride, text.count - 20))
      let page = Array(text.dropFirst(start).prefix(20))
      let middle = (page.count + 1) / 2
      let split = [middle, middle - 1, middle + 1, middle - 2, middle + 2].first { index in
        index > 0 && index < page.count && index <= 10 && page.count - index <= 10
          && page[index - 1].isWhitespace
      } ?? middle
      return (String(page.prefix(split)), String(page.dropFirst(split)))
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

// 最小岛按圆形裁切。外层保持直径，内层矩形的四角都要在圆内。
struct LukIslandPage: View {
  let state: LukLyricsActivity.ContentState
  let limited: Bool

  var body: some View {
    let rows = state.islandRows(limited: limited)
    let side: CGFloat = limited ? 28 : 36
    let width: CGFloat = limited ? 20 : 28
    let rowHeight: CGFloat = limited ? 8 : 10
    VStack(spacing: 0) {
      ForEach(rows.indices, id: \.self) { index in
        Text(verbatim: rows[index])
          .font(.system(size: rowHeight, weight: .medium))
          .lineLimit(1).minimumScaleFactor(0.6)
          .frame(width: width, height: rowHeight)
      }
    }
    .frame(width: side, height: side)
    .accessibilityElement(children: .ignore)
    .accessibilityLabel(Text(state.line))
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
