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
    var islandCursor: Int?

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

// 用稳定的字符位置做横向过渡，系统缩小岛时只减少字数。
struct LukIslandPage: View {
  enum SizeClass {
    case limited, minimal, compact
  }

  let state: LukLyricsActivity.ContentState
  let sizeClass: SizeClass

  var body: some View {
    let columns = sizeClass == .compact ? 4 : sizeClass == .minimal ? 3 : 2
    let pitch: CGFloat = sizeClass == .minimal ? 10.5 : 11
    let height: CGFloat = sizeClass == .limited ? 28 : 36
    let window = state.islandWindow(columns: columns)
    HStack(spacing: 0) {
      ForEach(window.indices, id: \.self) { index in
        Text(verbatim: String(window[index]))
          .font(.system(size: pitch, weight: .semibold))
          .lineLimit(1).fixedSize()
          .frame(width: pitch)
          .transition(.push(from: .trailing))
      }
    }
    .animation(.linear(duration: 0.18), value: window.startIndex)
    .id(state.line)
    .frame(width: sizeClass == .compact ? 46 : height, height: height)
    .clipped()
    .accessibilityElement(children: .ignore)
    .accessibilityLabel(Text(verbatim: state.lyricLabel))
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
