import ActivityKit
import AppIntents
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

// 以实际字宽移动整行，避免英文、标点和组合字符在逐格替换时跳动。
struct LukIslandPage: View {
  enum SizeClass {
    case limited, minimal, compact
  }

  let state: LukLyricsActivity.ContentState
  let sizeClass: SizeClass

  var body: some View {
    let text = state.lyricLabel
    let height: CGFloat = sizeClass == .limited ? 28 : 36
    let width: CGFloat = sizeClass == .compact ? 46 : height
    let viewport = width - 4
    let font = UIFont.systemFont(ofSize: 11.5, weight: .semibold)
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
    Text(verbatim: text)
      .font(Font(font)).lineLimit(1).fixedSize()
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
