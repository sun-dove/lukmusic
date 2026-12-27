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

private func activityLyricsText(_ state: LukLyricsActivity.ContentState) -> some View {
  LukTimedLyrics(state: state) { part in
    Text(verbatim: part.text)
      .contentTransition(.identity)
      .frame(maxWidth: .infinity, alignment: .leading)
  }
}

#if LUK_G10_FIX
private func activityLyricsText(_ state: LukLyricsActivity.ContentState, isStale: Bool) -> some View {
  LukTimedLyrics(state: state, isStale: isStale) { part in
    Text(verbatim: part.text)
      .contentTransition(.identity)
      .frame(maxWidth: .infinity, alignment: .leading)
  }
}
#endif

private struct LukLockLyrics: Widget {
  var body: some WidgetConfiguration {
    ActivityConfiguration(for: LukLyricsActivity.self) { context in
      Label {
#if LUK_G10_FIX
        activityLyricsText(context.state, isStale: context.isStale)
#else
        activityLyricsText(context.state)
#endif
      } icon: {
        Image(systemName: "waveform")
      }
        .font(.subheadline).lineLimit(1)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal).padding(.vertical, 10)
        .widgetURL(URL(string: "lukmusic://player"))
    } dynamicIsland: { context in
      DynamicIsland {
        DynamicIslandExpandedRegion(.bottom) {
#if LUK_G10_FIX
          activityLyricsText(context.state, isStale: context.isStale)
            .font(.headline).lineLimit(1).minimumScaleFactor(0.9)
#else
          activityLyricsText(context.state)
            .font(.headline).lineLimit(1).minimumScaleFactor(0.9)
#endif
        }
      } compactLeading: {
        IslandLyrics(state: context.state, sizeClass: .compact, isStale: context.isStale)
      } compactTrailing: {
        EmptyView()
      } minimal: {
        IslandLyrics(state: context.state, sizeClass: .minimal, isStale: context.isStale)
      }.contentMargins(.all, 0, for: .minimal)
        .contentMargins(.horizontal, 3, for: .compactLeading)
        .contentMargins(.horizontal, 0, for: .compactTrailing)
        .widgetURL(URL(string: "lukmusic://player"))
    }.contentMarginsDisabled()
  }
}

private struct IslandLyrics: View {
  let state: LukLyricsActivity.ContentState
  let sizeClass: LukIslandPage.SizeClass
  let isStale: Bool

  var body: some View {
#if compiler(>=6.4)
    if #available(iOS 27.0, *) {
      WidthAwareIslandLyrics(state: state, sizeClass: sizeClass, isStale: isStale)
    } else {
      LukIslandPage(state: state, sizeClass: sizeClass, isStale: isStale)
    }
#else
    LukIslandPage(state: state, sizeClass: sizeClass, isStale: isStale)
#endif
  }
}

#if compiler(>=6.4)
@available(iOS 27.0, *)
private struct WidthAwareIslandLyrics: View {
  @Environment(\.isDynamicIslandLimitedInWidth) private var limitedInWidth
  let state: LukLyricsActivity.ContentState
  let sizeClass: LukIslandPage.SizeClass
  let isStale: Bool

  var body: some View {
    LukIslandPage(state: state, sizeClass: limitedInWidth ? .limited : sizeClass, isStale: isStale)
  }
}
#endif

@main
struct LukMusicWidgets: WidgetBundle {
  var body: some Widget { LukPlayerWidget(); LukLockLyrics() }
}
