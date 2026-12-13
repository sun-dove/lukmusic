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
  var body: some View {
    HStack(spacing: 12) {
      Button(intent: LukWidgetPlaybackIntent(.previous)) {
        Image(systemName: "backward.end.fill")
      }.accessibilityLabel("上一首")
      Button(intent: LukWidgetPlaybackIntent(.toggle)) {
        Image(systemName: playing.map { $0 ? "pause.fill" : "play.fill" } ?? "playpause.fill")
      }.accessibilityLabel("播放或暂停")
      Button(intent: LukWidgetPlaybackIntent(.next)) {
        Image(systemName: "forward.end.fill")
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
      .description("打开正在播放，或控制上一首、播放暂停和下一首。")
      .supportedFamilies([.systemSmall, .systemMedium])
  }
}

private struct LukLockLyrics: Widget {
  private func compactText(_ text: String) -> some View {
    Text(text).font(.caption2).lineLimit(2).allowsTightening(true).minimumScaleFactor(0.8)
  }

  var body: some WidgetConfiguration {
    ActivityConfiguration(for: LukLyricsActivity.self) { context in
      Label(context.state.visibleLine(isStale: context.isStale, lockScreen: true),
            systemImage: context.state.playing ? "waveform" : "pause.fill")
        .font(.subheadline).lineLimit(1)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal).padding(.vertical, 10)
        .widgetURL(URL(string: "lukmusic://player"))
    } dynamicIsland: { context in
      let line = context.state.visibleLine(isStale: context.isStale)
      let parts = LukLyricsActivity.ContentState.compactParts(line)
      return DynamicIsland {
        DynamicIslandExpandedRegion(.leading) { Image(systemName: "music.note") }
        DynamicIslandExpandedRegion(.center) { Text(context.state.title).font(.caption).lineLimit(1) }
        DynamicIslandExpandedRegion(.bottom) { Text(line).lineLimit(3).minimumScaleFactor(0.85) }
      } compactLeading: {
        if let left = parts.leading {
          compactText(left)
        } else {
          Image(systemName: context.state.playing ? "waveform" : "pause.fill")
        }
      } compactTrailing: {
        compactText(parts.trailing)
      } minimal: {
        Image(systemName: "music.note")
      }.widgetURL(URL(string: "lukmusic://player"))
    }
  }
}

@main
struct LukMusicWidgets: WidgetBundle {
  var body: some Widget { LukPlayerWidget(); LukLockLyrics() }
}
