import ActivityKit
import SwiftUI
import WidgetKit

private struct PlayerEntry: TimelineEntry {
  let date: Date
  let snapshot: LukWidgetSnapshot?
}

private struct PlayerTimeline: TimelineProvider {
  func placeholder(in context: Context) -> PlayerEntry {
    PlayerEntry(date: .now, snapshot: nil)
  }
  func getSnapshot(in context: Context, completion: @escaping (PlayerEntry) -> Void) {
    completion(PlayerEntry(date: .now, snapshot: LukWidgetSnapshot.read()))
  }
  func getTimeline(in context: Context, completion: @escaping (Timeline<PlayerEntry>) -> Void) {
    completion(Timeline(entries: [PlayerEntry(date: .now, snapshot: LukWidgetSnapshot.read())],
                        policy: .after(Date().addingTimeInterval(15 * 60))))
  }
}

private struct Transport: View {
  let playing: Bool?
  var trackID: String?

  private func icon(_ name: String) -> some View {
    let size: CGFloat? = trackID == nil ? nil : 44
    return Image(systemName: name).frame(width: size, height: size).contentShape(Rectangle())
  }

  var body: some View {
    HStack(spacing: trackID == nil ? 12 : 24) {
      Button(intent: LukWidgetPlaybackIntent(.previous, trackID: trackID)) {
        icon("backward.end.fill")
      }.accessibilityLabel("上一首")
      Button(intent: LukWidgetPlaybackIntent(.toggle, trackID: trackID)) {
        icon(playing.map { $0 ? "pause.fill" : "play.fill" } ?? "playpause.fill")
      }.accessibilityLabel("播放或暂停")
      Button(intent: LukWidgetPlaybackIntent(.next, trackID: trackID)) {
        icon("forward.end.fill")
      }.accessibilityLabel("下一首")
    }.buttonStyle(.plain).font(.title3)
  }
}

private struct LukPlayerWidget: Widget {
  var body: some WidgetConfiguration {
    StaticConfiguration(kind: "LukMusicPlayer", provider: PlayerTimeline()) { entry in
      VStack(alignment: .leading, spacing: 8) {
        Text(entry.snapshot.flatMap { $0.title.isEmpty ? nil : $0.title } ?? "LukMusic")
          .font(.headline).lineLimit(2)
        if let artist = entry.snapshot?.artist, !artist.isEmpty {
          Text(artist).font(.caption).foregroundStyle(.secondary).lineLimit(1)
        } else {
          Text("打开播放器").font(.caption).foregroundStyle(.secondary)
        }
        Spacer(minLength: 0)
        Transport(playing: entry.snapshot?.playing)
      }.frame(maxWidth: .infinity, alignment: .leading)
        .containerBackground(.background, for: .widget)
        .widgetURL(URL(string: "lukmusic://player"))
    }.configurationDisplayName("LukMusic 播放器")
      .supportedFamilies([.systemSmall, .systemMedium])
  }
}

private struct LukLockLyrics: Widget {
  var body: some WidgetConfiguration {
    ActivityConfiguration(for: LukLyricsActivity.self) { _ in
      Color.clear
        .frame(height: 1)
        .activityBackgroundTint(.clear)
        .accessibilityHidden(true)
    } dynamicIsland: { context in
      let line = context.state.visibleLine(isStale: context.isStale)
      return DynamicIsland {
        DynamicIslandExpandedRegion(.leading) { Image(systemName: "music.note") }
        DynamicIslandExpandedRegion(.center) { Text(context.state.title).font(.caption).lineLimit(1) }
        DynamicIslandExpandedRegion(.bottom) { Text(line).lineLimit(3).minimumScaleFactor(0.85) }
      } compactLeading: {
#if compiler(>=6.4)
        if #available(iOS 27.0, *) {
          CompactLeadingLyrics(state: context.state)
        } else {
          Image(systemName: context.state.playing ? "waveform" : "pause.fill")
        }
#else
        Image(systemName: context.state.playing ? "waveform" : "pause.fill")
#endif
      } compactTrailing: {
#if compiler(>=6.4)
        if #available(iOS 27.0, *) {
          CompactTrailingLyrics(line: line)
        } else {
          IslandLyricText(line: line)
        }
#else
        IslandLyricText(line: line)
#endif
      } minimal: {
#if compiler(>=6.4)
        if #available(iOS 27.0, *) {
          MinimalLyrics(state: context.state)
        } else {
          SmallIslandLyrics(state: context.state, limited: false)
        }
#else
        SmallIslandLyrics(state: context.state, limited: false)
#endif
      }.contentMargins(.all, 0, for: .minimal)
        .contentMargins(.horizontal, 3, for: .compactLeading)
        .contentMargins(.horizontal, 3, for: .compactTrailing)
        .widgetURL(URL(string: "lukmusic://player"))
    }.contentMarginsDisabled()
  }
}

private struct IslandLyricText: View {
  let line: String
  var minimal = false
  var limited = false

  var body: some View {
    let text = minimal ? LukLyricsActivity.ContentState.minimalLine(line)
      : LukLyricsActivity.ContentState.compactParts(line).trailing
    // 双活动时优先用足最小岛高度。空间较窄时回缩到约 10.4 点，保留两行。
    let roomyMinimal = minimal && !limited
    let size: CGFloat = limited ? 10 : (roomyMinimal ? 13 : 11)
    Text(text)
      .font(.system(size: size, weight: minimal ? .semibold : .medium))
      .lineLimit(2).multilineTextAlignment(.center)
      .allowsTightening(true).minimumScaleFactor(roomyMinimal ? 0.8 : 0.94)
      .padding(.horizontal, minimal ? 1.5 : 0)
  }
}

private struct SmallIslandLyrics: View {
  let state: LukLyricsActivity.ContentState
  let limited: Bool

  var body: some View {
    if state.islandStart == nil {
      IslandLyricText(line: state.line, minimal: true, limited: limited)
    } else {
      let rows = state.islandRows(limited: limited)
      VStack(spacing: 0) {
        ForEach(rows.indices, id: \.self) { index in
          Text(verbatim: rows[index]).lineLimit(1).minimumScaleFactor(0.72)
        }
      }
      .font(.system(size: limited ? 10 : 11, weight: .semibold))
      .padding(.horizontal, 1.5)
      .accessibilityElement(children: .ignore)
      .accessibilityLabel(Text(state.line))
    }
  }
}

#if compiler(>=6.4)
@available(iOS 27.0, *)
private struct MinimalLyrics: View {
  @Environment(\.isDynamicIslandLimitedInWidth) private var limitedInWidth
  let state: LukLyricsActivity.ContentState

  var body: some View {
    SmallIslandLyrics(state: state, limited: limitedInWidth)
  }
}

@available(iOS 27.0, *)
private struct CompactLeadingLyrics: View {
  @Environment(\.isDynamicIslandLimitedInWidth) private var limitedInWidth
  let state: LukLyricsActivity.ContentState

  var body: some View {
    if limitedInWidth {
      SmallIslandLyrics(state: state, limited: true)
    } else {
      Image(systemName: state.playing ? "waveform" : "pause.fill")
    }
  }
}

@available(iOS 27.0, *)
private struct CompactTrailingLyrics: View {
  @Environment(\.isDynamicIslandLimitedInWidth) private var limitedInWidth
  let line: String

  var body: some View {
    if limitedInWidth {
      EmptyView()
    } else {
      IslandLyricText(line: line)
    }
  }
}
#endif

@main
struct LukMusicWidgets: WidgetBundle {
  var body: some Widget { LukPlayerWidget(); LukLockLyrics() }
}
