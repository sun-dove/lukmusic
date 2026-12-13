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
      .description("打开正在播放，或控制上一首、播放暂停和下一首。")
      .supportedFamilies([.systemSmall, .systemMedium])
  }
}

private struct LukLockLyrics: Widget {
  var body: some WidgetConfiguration {
    ActivityConfiguration(for: LukLyricsActivity.self) { context in
      let state = context.state
      let line = state.visibleLine(isStale: context.isStale, lockScreen: true)
      VStack(spacing: 7) {
        if let playback = state.playback {
          HStack(spacing: 12) {
            Image(systemName: "music.note").font(.title2)
              .frame(width: 42, height: 42)
              .background(Color.secondary.opacity(0.16), in: RoundedRectangle(cornerRadius: 8))
              .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
              Text(line).font(.headline).lineLimit(1).minimumScaleFactor(0.8)
              Text([state.artist, state.title].filter { !$0.isEmpty }.joined(separator: " / "))
                .font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
            }.frame(maxWidth: .infinity, alignment: .leading)
          }
          if let interval = playback.interval {
            ProgressView(timerInterval: interval, countsDown: false) {
              EmptyView()
            } currentValueLabel: {
              EmptyView()
            }
          } else if let progress = playback.progress {
            ProgressView(value: progress)
          }
          Transport(playing: playback.playing, trackID: playback.trackID)
        } else {
          Label(line, systemImage: state.playing ? "waveform" : "pause.fill")
            .font(.subheadline).lineLimit(1)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
      }
      .padding(.horizontal).padding(.vertical, 10)
      .widgetURL(URL(string: "lukmusic://player"))
    } dynamicIsland: { context in
      let line = context.state.visibleLine(isStale: context.isStale)
      return DynamicIsland {
        DynamicIslandExpandedRegion(.leading) { Image(systemName: "music.note") }
        DynamicIslandExpandedRegion(.center) { Text(context.state.title).font(.caption).lineLimit(1) }
        DynamicIslandExpandedRegion(.bottom) { Text(line).lineLimit(3).minimumScaleFactor(0.85) }
      } compactLeading: {
        Image(systemName: context.state.playing ? "waveform" : "pause.fill")
      } compactTrailing: {
        Text(LukLyricsActivity.ContentState.compactParts(line).trailing)
          .font(.caption2).lineLimit(2).allowsTightening(true).minimumScaleFactor(0.8)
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
