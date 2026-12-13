import ActivityKit
import AppIntents
import Foundation

struct LukLyricsActivity: ActivityAttributes {
  struct ContentState: Codable, Hashable {
    var title: String
    var artist: String
    var line: String
    var detail: String
    var playing: Bool
    var cardLyrics: Bool?
    var nextLine: String?

    var lockScreenText: String {
      cardLyrics == true && !detail.isEmpty ? detail : line
    }

    func visibleLine(isStale: Bool, lockScreen: Bool = false) -> String {
      if isStale, playing, let nextLine { return nextLine }
      return lockScreen ? lockScreenText : line
    }

    static func compactParts(_ line: String) -> (leading: String?, trailing: String) {
      let text = line.trimmingCharacters(in: .whitespacesAndNewlines)
      // 用半角估算两侧宽度，优先从靠近中点的空格或标点处断开。
      let width = text.reduce(0) { $0 + ($1.isASCII ? 1 : 2) }
      guard width > 12 else { return (nil, text) }
      var split = text.startIndex
      var left = 0, best = Int.max
      for index in text.indices.dropFirst() {
        let previous = text[text.index(before: index)]
        left += previous.isASCII ? 1 : 2
        let boundary = previous.isWhitespace || previous.isPunctuation || text[index].isWhitespace
        let cost = abs(width - 2 * left) + (boundary ? 0 : 4)
        // 两种分法同样均衡时，左侧多放一个字。
        if cost <= best {
          best = cost
          split = index
        }
      }
      return (text[..<split].trimmingCharacters(in: .whitespacesAndNewlines),
              text[split...].trimmingCharacters(in: .whitespacesAndNewlines))
    }
  }
  let session: UUID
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
  init() {}
  init(_ action: LukPlaybackAction) { self.action = action }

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
    try await command(action.rawValue)
    return .result()
  }
}

#if !LUK_WIDGET_EXTENSION
extension LukWidgetPlaybackIntent: ForegroundContinuableIntent {}
#endif
