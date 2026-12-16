import SwiftUI
import UIKit
import XCTest
@testable import Runner

final class LukSystemLyricsTests: XCTestCase {
  func testResumePublishesCurrentLineWithoutWaitingForOldUpdate() throws {
    let first = LukLyricsActivity.ContentState(title: "歌名", artist: "歌手", line: "第一句", detail: "第二句", playing: true)
    var next = first
    next.line = "第二句"
    next.detail = "第三句"
    var publication = LukLyricsPublication()
    let interrupted = try XCTUnwrap(publication.request(first))
    XCTAssertNil(publication.request(first))
    let resumed = try XCTUnwrap(publication.request(next, force: true))
    publication.finish(interrupted)
    XCTAssertNil(publication.committed)
    publication.finish(resumed)
    XCTAssertEqual(publication.committed, next)
    XCTAssertNil(publication.request(next))
    let repeated = try XCTUnwrap(publication.request(next, force: true))
    publication.reset()
    publication.finish(repeated)
    XCTAssertNil(publication.committed)
    XCTAssertNotNil(publication.request(next))
  }

  func testLockScreenLineMatchesPlayerAndLegacyActivity() throws {
    let legacy = Data(#"{"title":"歌名","artist":"歌手","line":"当前句","detail":"译文","playing":true}"#.utf8)
    var content = try JSONDecoder().decode(LukLyricsActivity.ContentState.self, from: legacy)
    XCTAssertNil(content.playback)
    XCTAssertEqual(content.lockScreenText, "当前句")
    content.cardLyrics = true
    XCTAssertEqual(content.lockScreenText, "当前句")
    XCTAssertEqual(content.line, "当前句")
    content.detail = "下一句"
    XCTAssertEqual(content.lockScreenText, "当前句")
    content.cardLyrics = false
    XCTAssertEqual(content.lockScreenText, "当前句")
    content.cardLyrics = true
    content.detail = ""
    XCTAssertEqual(content.lockScreenText, "当前句")
  }

  func testMinimalDynamicIslandKeepsCurrentLyricAvailableToSystemLayout() {
    XCTAssertEqual(LukLyricsActivity.ContentState.minimalLine(" 窝囊废 我自愿 "), "窝囊废 我自愿")
    XCTAssertEqual(LukLyricsActivity.ContentState.minimalLine("歌词"), "歌词")
    XCTAssertEqual(LukLyricsActivity.ContentState.minimalLine(" \n\t"), "")
  }

  func testPullingNotificationCenterDoesNotEndDesktopLyrics() {
    // iPhone 15 下拉只变更锁定值，侧键还会熄屏。点亮时等待真正解锁。
    let samples: [(Bool, Bool, Bool)] = [
      (false, false, false), (true, false, false), (false, false, false),
      (false, true, false), (true, true, true), (true, false, true), (false, false, false),
      (true, false, false), (true, true, true), (false, true, false),
    ]
    var waiting = false
    for (locked, blanked, expected) in samples {
      waiting = LukSystemLyricsPlugin.shouldRetire(locked: locked, blanked: blanked, waiting: waiting)
      XCTAssertEqual(waiting, expected)
      for available in [false, true] {
        XCTAssertFalse(LukSystemLyricsPlugin.suspendLyrics(keepOnLock: true, locked: waiting, protectedData: available))
        XCTAssertEqual(LukSystemLyricsPlugin.suspendLyrics(keepOnLock: false, locked: waiting, protectedData: available),
                       waiting || !available)
      }
    }
  }

  @MainActor
  func testRenderedIslandFitsCircularMask() throws {
    for sizeClass in [LukIslandPage.SizeClass.limited, .minimal, .compact] {
      let side = sizeClass == .limited ? 28 : 36
      for text in ["前奏", "别再说谎", "唱不完一首歌", "有离开自己的感觉", "周传雄 - 黄昏", "喜悲 我都 无所谓", "👩‍👩‍👧‍👦歌词"] {
        let state = LukLyricsActivity.ContentState(title: "", artist: "", line: text, detail: "", playing: true,
                                                  islandStart: 0)
        let page = LukIslandPage(state: state, sizeClass: sizeClass)
        let renderer = ImageRenderer(content: page.foregroundStyle(.white))
        renderer.scale = 3
        let image = try XCTUnwrap(renderer.cgImage)
        let size = side * 3
        XCTAssertEqual(image.width, sizeClass == .compact ? 46 * 3 : size)
        XCTAssertEqual(image.height, size)
        let context = try XCTUnwrap(CGContext(data: nil, width: image.width, height: size, bitsPerComponent: 8,
          bytesPerRow: image.width, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue))
        let bounds = CGRect(x: 0, y: 0, width: CGFloat(image.width), height: CGFloat(size))
        context.setFillColor(gray: 0, alpha: 1)
        context.fill(bounds)
        context.draw(image, in: bounds)
        let pixels = try XCTUnwrap(context.data).assumingMemoryBound(to: UInt8.self)
        let radius = Double(size) / 2
        var ink = 0, outside = 0
        for i in 0..<(size * image.width) where pixels[i] > 30 {
          ink += 1
          let y = Double(i / image.width) + 0.5 - radius
          if abs(y) > 21 { outside += 1 }
          if sizeClass != .compact && hypot(Double(i % image.width) + 0.5 - radius, y) >= radius - 1 { outside += 1 }
        }
        XCTAssertGreaterThan(ink, 80, text)
        XCTAssertEqual(outside, 0, text)
      }
    }
  }

  func testSmallIslandShowsTheEndOfTheSameMeasuredLine() throws {
    let text = "要多久才能把所有忘光"
    var timeline = LukLyricsTimeline()
    var packet: [String: Any] = ["key": "本地", "position": 2.0, "revision": 1,
      "measuredLyrics": true, "speed": 1.0, "lines": [
        ["time": 2.0, "text": text], ["time": 8.0, "text": "第二句"]]]
    XCTAssertTrue(timeline.update(packet, now: 100))
    var state = LukLyricsActivity.ContentState(title: "歌名", artist: "", line: text, detail: "", playing: true)
    XCTAssertNil(state.islandStart)
    state.islandStart = timeline.islandStart(for: timeline.activityDisplay(at: 110), at: 110)
    XCTAssertEqual(state.islandRows(limited: false), ["要多久才", "能把所有"])
    XCTAssertEqual(state.islandRows(limited: true), ["要多久", "才能把"])
    packet.removeValue(forKey: "lines")
    packet["revision"] = 2; packet["position"] = 6.2; packet["speed"] = 0.0
    XCTAssertTrue(timeline.update(packet, now: 112))
    state.islandStart = timeline.islandStart(for: timeline.activityDisplay(at: 140), at: 140)
    XCTAssertEqual(state.islandRows(limited: false), ["久才能把", "所有忘光"])
    XCTAssertEqual(state.islandRows(limited: true), ["能把所", "有忘光"])
    XCTAssertEqual(state.lockScreenText, text)
    XCTAssertEqual(state.visibleLine(isStale: true), text)
    packet["revision"] = 3; packet["position"] = 2.2
    XCTAssertTrue(timeline.update(packet, now: 141))
    XCTAssertEqual(timeline.islandStart(for: timeline.activityDisplay(at: 141), at: 141), 0)
    packet["revision"] = 4; packet["position"] = 8.0
    XCTAssertTrue(timeline.update(packet, now: 142))
    let next = timeline.activityDisplay(at: 142)
    XCTAssertEqual(next.line, "第二句")
    XCTAssertEqual(timeline.islandStart(for: next, at: 142), 0)
  }

  func testIslandFollowsExistingWordCuesAndKeepsWholeCharacters() {
    let text = "春风吹过山川👩‍👩‍👧‍👦和海洋"
    var timeline = LukLyricsTimeline()
    let packet: [String: Any] = ["key": "本地", "position": 1.0, "revision": 1, "speed": 1.0,
      "lines": [["time": 1.0, "text": text, "words": [
        ["word": "春风吹过山川", "start": 1.0, "duration": 1.0],
        ["word": "👩‍👩‍👧‍👦和海洋", "start": 2.0, "duration": 2.0]]],
        ["time": 20.0, "text": "很久之后"]]]
    XCTAssertTrue(timeline.update(packet, now: 100))
    let before = timeline.activityDisplay(at: 100.99)
    XCTAssertEqual(timeline.islandStart(for: before, at: 100.99), 0)
    let after = timeline.activityDisplay(at: 101)
    XCTAssertEqual(timeline.islandCursor(for: after, at: 101), 6)
    var state = LukLyricsActivity.ContentState(title: "歌名", artist: "", line: text, detail: "", playing: true)
    state.islandStart = timeline.islandStart(for: after, at: 101)
    XCTAssertEqual(state.islandRows(limited: false), ["吹过山川", "👩‍👩‍👧‍👦和海洋"])
    XCTAssertEqual(state.islandRows(limited: true), ["山川👩‍👩‍👧‍👦", "和海洋"])
    state.line = "短句"
    XCTAssertEqual(state.islandRows(limited: true), ["短句"])
  }

  func testStaleActivityDoesNotSkipAheadOfPlayback() throws {
    let legacy = Data(#"{"title":"歌名","artist":"歌手","line":"当前句","detail":"译文","playing":true}"#.utf8)
    var content = try JSONDecoder().decode(LukLyricsActivity.ContentState.self, from: legacy)
    XCTAssertEqual(content.visibleLine(isStale: true), "当前句")
    content.cardLyrics = true
    content.nextLine = "下一句"
    XCTAssertEqual(content.visibleLine(isStale: false), "当前句")
    XCTAssertEqual(content.visibleLine(isStale: false, lockScreen: true), "当前句")
    XCTAssertEqual(content.visibleLine(isStale: true), "当前句")
    XCTAssertEqual(content.visibleLine(isStale: true, lockScreen: true), "当前句")
    content.playing = false
    XCTAssertEqual(content.visibleLine(isStale: true), "当前句")
  }

  func testActivityWaitsForMeasuredPositionAcrossBufferingSeekAndOffset() {
    var timeline = LukLyricsTimeline()
    var packet: [String: Any] = ["revision": 1, "key": "同曲", "position": 3.0,
      "speed": 1.0, "measuredLyrics": true, "lines": [
        ["time": 2.0, "text": "首句"], ["time": 8.0, "text": "第二句"]]]
    XCTAssertTrue(timeline.update(packet, now: 100))
    XCTAssertEqual(timeline.activityDisplay(at: 110).line, "首句")
    packet.removeValue(forKey: "lines")
    packet["revision"] = 2; packet["position"] = 7.95; packet["speed"] = 0.0
    XCTAssertTrue(timeline.update(packet, now: 110))
    XCTAssertEqual(timeline.activityDisplay(at: 120).line, "首句")
    packet["revision"] = 3; packet["position"] = 8.25; packet["offset"] = -0.25
    XCTAssertTrue(timeline.update(packet, now: 120))
    XCTAssertEqual(timeline.activityDisplay(at: 120).line, "第二句")
    packet["revision"] = 4; packet["position"] = 3.0; packet["speed"] = 2.0
    XCTAssertTrue(timeline.update(packet, now: 121))
    XCTAssertEqual(timeline.activityDisplay(at: 129).line, "首句")
    packet["revision"] = 5; packet.removeValue(forKey: "measuredLyrics")
    XCTAssertTrue(timeline.update(packet, now: 130))
    XCTAssertEqual(timeline.activityDisplay(at: 133).line, "第二句")
  }

  func testMeasuredLineAndDeadlineUseTheSameMicrosecondAsThePlayer() throws {
    var timeline = LukLyricsTimeline()
    var packet: [String: Any] = ["revision": 1, "key": "同曲", "position": 2.299999,
      "speed": 1.0, "offset": -0.5, "measuredLyrics": true, "lines": [
        ["time": 1.0, "text": "首句"], ["time": 1.8, "text": "第二句"], ["time": 4.0, "text": "末句"]]]
    XCTAssertTrue(timeline.update(packet, now: 100))
    XCTAssertEqual(timeline.activityDisplay(at: 100).line, "首句")
    packet["revision"] = 2; packet["position"] = 2.3
    XCTAssertTrue(timeline.update(packet, now: 101))
    XCTAssertEqual(timeline.activityDisplay(at: 101).line, "第二句")
    XCTAssertEqual(try XCTUnwrap(timeline.nextLine(at: 101)).delay, 2.2, accuracy: 0.000001)
  }

  func testTimerCannotExtendTheStaleLineWhileWaitingForThePlayer() throws {
    var timeline = LukLyricsTimeline()
    var packet: [String: Any] = ["revision": 1, "key": "同曲", "position": 3.0,
      "speed": 1.0, "measuredLyrics": true, "lines": [
        ["time": 2.0, "text": "首句"], ["time": 8.0, "text": "第二句"], ["time": 12.0, "text": "末句"]]]
    XCTAssertTrue(timeline.update(packet, now: 100))
    for now in [100.0, 104.9, 105.1, 110.0] {
      XCTAssertEqual(timeline.activityDisplay(at: now).line, "首句")
      XCTAssertEqual(try XCTUnwrap(timeline.activityDeadline(at: now)), 105, accuracy: 0.000001)
    }
    XCTAssertFalse(timeline.takeSampleRequest(at: 104.999))
    XCTAssertTrue(timeline.takeSampleRequest(at: 105))
    XCTAssertFalse(timeline.takeSampleRequest(at: 105.01))
    XCTAssertFalse(timeline.takeSampleRequest(at: 110))
    packet["revision"] = 2; packet["position"] = 8.0
    XCTAssertTrue(timeline.update(packet, now: 111))
    XCTAssertEqual(timeline.activityDisplay(at: 111).line, "第二句")
    XCTAssertTrue(timeline.takeSampleRequest(at: 115))
    packet["revision"] = 3; packet["speed"] = 0.0
    XCTAssertTrue(timeline.update(packet, now: 116))
    XCTAssertNil(timeline.activityDeadline(at: 118))
    XCTAssertFalse(timeline.takeSampleRequest(at: 120))
    packet["revision"] = 4; packet["speed"] = 1.0; packet.removeValue(forKey: "measuredLyrics")
    XCTAssertTrue(timeline.update(packet, now: 120))
    XCTAssertNil(timeline.activityDeadline(at: 125))
    XCTAssertFalse(timeline.takeSampleRequest(at: 125))
  }

  func testMixedPlaybackProgressAndTransportDoNotShiftLyrics() throws {
    let now = Date(timeIntervalSince1970: 100)
    let first = LukLyricsActivity.Playback(playing: true, position: 8, duration: 40, speed: 2, now: now)
    let range = try XCTUnwrap(first.interval)
    XCTAssertNotNil(first.trackID)
    XCTAssertEqual(range.lowerBound, now.addingTimeInterval(-4))
    XCTAssertEqual(range.upperBound, now.addingTimeInterval(16))
    let next = LukLyricsActivity.Playback(playing: true, position: 10.02, duration: 40, speed: 2,
                                          now: now.addingTimeInterval(1), previous: first)
    XCTAssertEqual(next, first)
    let seek = LukLyricsActivity.Playback(playing: true, position: 2, duration: 40, speed: 2,
                                          now: now.addingTimeInterval(1), previous: first)
    XCTAssertNotEqual(seek, first)
    XCTAssertEqual(seek.trackID, first.trackID)
    let paused = LukLyricsActivity.Playback(playing: false, position: 10, duration: 40, speed: 0, now: now)
    XCTAssertNil(paused.interval)
    XCTAssertEqual(paused.progress, 0.25)
    XCTAssertFalse(paused.playing)
    let buffering = LukLyricsActivity.Playback(playing: true, position: 10, duration: 40, speed: 0, now: now)
    XCTAssertTrue(buffering.playing)
    XCTAssertNil(buffering.interval)
    XCTAssertEqual(buffering.progress, paused.progress)
    let unknown = LukLyricsActivity.Playback(playing: true, position: 3, duration: 0, speed: 1, now: now)
    XCTAssertNotEqual(unknown.trackID, first.trackID)
    XCTAssertNil(unknown.interval)
    XCTAssertNil(unknown.progress)
    var content = LukLyricsActivity.ContentState(title: "歌名", artist: "歌手", line: "首句", detail: "下一句", playing: true)
    content.playback = first
    XCTAssertEqual(content.lockScreenText, "首句")
    let data = try JSONEncoder().encode(content)
    XCTAssertEqual(try JSONDecoder().decode(LukLyricsActivity.ContentState.self, from: data), content)
  }

  func testNextLineDeadlineFollowsTheMediaClock() throws {
    let rows: [[String: Any]] = [
      ["time": 2.0, "text": "第一句", "translation": "译文"],
      ["time": 8.0, "text": "同拍前一条"], ["time": 8.0, "text": "第二句"],
      ["time": 15.0, "text": "超出曲长"],
    ]
    var timeline = LukLyricsTimeline()
    var state: [String: Any] = ["revision": 1, "key": "本地", "position": 0.0,
      "duration": 12.0, "speed": 2.0, "offset": -1.0, "lines": rows]
    XCTAssertTrue(timeline.update(state, now: 100))
    let intro = try XCTUnwrap(timeline.nextLine(at: 100))
    XCTAssertEqual(intro.line, "第一句")
    XCTAssertEqual(intro.delay, 1.5, accuracy: 0.001)
    let next = try XCTUnwrap(timeline.nextLine(at: 102))
    XCTAssertEqual(next.line, "第二句")
    XCTAssertEqual(next.delay, 2.5, accuracy: 0.001)
    XCTAssertEqual(timeline.display(at: 102 + next.delay).line, next.line)
    XCTAssertNil(timeline.nextLine(at: 105))
    state.removeValue(forKey: "lines")
    state["revision"] = 2; state["position"] = 2.0; state["speed"] = 0.0
    XCTAssertTrue(timeline.update(state, now: 106))
    XCTAssertNil(timeline.nextLine(at: 108))
    state["revision"] = 3; state["speed"] = 1.0; state["offset"] = 0.5
    XCTAssertTrue(timeline.update(state, now: 109))
    XCTAssertEqual(try XCTUnwrap(timeline.nextLine(at: 109)).delay, 5.5, accuracy: 0.001)
    state["revision"] = 4; state["key"] = "切歌"
    XCTAssertTrue(timeline.update(state, now: 110))
    XCTAssertNil(timeline.nextLine(at: 110))
  }

  func testDeadlineChangesAndSingleRetryForUnacknowledgedContent() throws {
    let old = LukLyricsActivity.ContentState(title: "同曲", artist: "", line: "旧句", detail: "", playing: true)
    var line = old
    line.line = "当前句"
    let now = Date(timeIntervalSince1970: 100)
    let due = now.addingTimeInterval(10)
    var updates = LukLyricsPublication()
    let first = try XCTUnwrap(updates.request(line, staleDate: due, reported: old, reportedDate: nil, now: now))
    XCTAssertNil(updates.request(line, staleDate: due, reported: old, reportedDate: nil, now: now))
    updates.finish(first)
    XCTAssertNil(updates.request(line, staleDate: due.addingTimeInterval(0.08), reported: old, reportedDate: nil, now: now))
    let retry = try XCTUnwrap(updates.request(line, staleDate: due, reported: old, reportedDate: nil,
                                               now: now.addingTimeInterval(3)))
    updates.finish(retry)
    XCTAssertNil(updates.request(line, staleDate: due, reported: old, reportedDate: nil, now: now.addingTimeInterval(6)))
    let later = due.addingTimeInterval(5)
    let seek = try XCTUnwrap(updates.request(line, staleDate: later, reported: line, reportedDate: due, now: now))
    updates.finish(seek)
    XCTAssertNil(updates.request(line, staleDate: later, reported: line, reportedDate: later,
                                 now: now.addingTimeInterval(4)))
    XCTAssertNotNil(updates.request(line, staleDate: nil, reported: line, reportedDate: later, now: now))
  }

  func testSlowActivityUpdateCoalescesShortLinesUntilCompletion() throws {
    let old = LukLyricsActivity.ContentState(title: "同曲", artist: "", line: "旧句", detail: "", playing: true)
    let start = Date(timeIntervalSince1970: 100)
    var updates = LukLyricsPublication()
    updates.restore(old, staleDate: nil)
    var current = old
    current.line = "第一句"
    let first = try XCTUnwrap(updates.request(current, staleDate: start.addingTimeInterval(1.75),
                                             reported: old, reportedDate: nil, now: start))
    let firstLine = current
    current.line = "第二句"
    XCTAssertNil(updates.request(current, staleDate: start.addingTimeInterval(2),
                                 reported: old, reportedDate: nil, now: start.addingTimeInterval(1.75)))
    current.line = "第三句"
    XCTAssertNil(updates.request(current, staleDate: nil, reported: old, reportedDate: nil,
                                 now: start.addingTimeInterval(2)))
    updates.finish(first)
    XCTAssertEqual(updates.committed, firstLine)
    let latest = try XCTUnwrap(updates.request(current, staleDate: nil, reported: firstLine,
                                              reportedDate: nil, now: start.addingTimeInterval(2.2)))
    updates.finish(latest)
    XCTAssertEqual(updates.committed, current)
  }

  func testHungActivityUpdateRetriesOnlyOnceAndIgnoresLateCompletion() throws {
    let old = LukLyricsActivity.ContentState(title: "同曲", artist: "", line: "旧句", detail: "", playing: true)
    var next = old
    next.line = "当前句"
    let start = Date(timeIntervalSince1970: 100)
    var updates = LukLyricsPublication()
    func send(_ seconds: Double) -> Int? {
      updates.request(next, staleDate: nil, reported: old, reportedDate: nil, now: start.addingTimeInterval(seconds))
    }
    let first = try XCTUnwrap(send(0))
    XCTAssertNil(send(2))
    let retry = try XCTUnwrap(send(5))
    updates.finish(first)
    XCTAssertNil(updates.committed)
    XCTAssertNil(send(10))
    next.title = "新歌"
    let latest = try XCTUnwrap(send(11))
    updates.finish(latest)
    updates.finish(retry)
    XCTAssertEqual(updates.committed, next)
  }

  func testPauseAndForcedTrackChangeCanReplaceSlowUpdates() throws {
    let old = LukLyricsActivity.ContentState(title: "同曲", artist: "", line: "旧句", detail: "", playing: true)
    var next = old
    let now = Date(timeIntervalSince1970: 100)
    var updates = LukLyricsPublication()
    let first = try XCTUnwrap(updates.request(old, staleDate: nil, reported: old, reportedDate: nil, now: now))
    next.playing = false
    let pause = try XCTUnwrap(updates.request(next, staleDate: nil, reported: old, reportedDate: nil, now: now))
    next.title = "新歌"
    let track = try XCTUnwrap(updates.request(next, staleDate: nil, reported: old, reportedDate: nil,
                                              now: now, force: true))
    updates.finish(pause)
    updates.finish(first)
    XCTAssertNil(updates.committed)
    updates.finish(track)
    XCTAssertEqual(updates.committed, next)
  }

  func testSeekWithinSameLineRetriesAnExpiredSystemDeadline() throws {
    let line = LukLyricsActivity.ContentState(title: "同曲", artist: "", line: "当前句", detail: "", playing: true,
                                              nextLine: "下一句")
    let now = Date(timeIntervalSince1970: 100)
    let old = now.addingTimeInterval(1)
    let due = now.addingTimeInterval(6)
    var updates = LukLyricsPublication()
    updates.restore(line, staleDate: old)
    let seek = try XCTUnwrap(updates.request(line, staleDate: due, reported: line, reportedDate: old, now: now))
    updates.finish(seek)
    let retry = try XCTUnwrap(updates.request(line, staleDate: due, reported: line, reportedDate: old,
                                               now: now.addingTimeInterval(3)))
    updates.finish(retry)
    XCTAssertNil(updates.request(line, staleDate: due, reported: line, reportedDate: old,
                                 now: now.addingTimeInterval(5)))
  }

  func testCompactIslandKeepsWholeLineOnTheRight() {
    for line in ["无所谓", "于是我学着欣赏平凡", "没必要的 吵吵 嚷嚷 夸张 只为能", "听我说👩‍👩‍👧‍👦再见e\u{301}了你", "one two three four"] {
      let parts = LukLyricsActivity.ContentState.compactParts(line)
      XCTAssertNil(parts.leading)
      XCTAssertEqual(parts.trailing, line)
    }
  }

  func testSingleLineLyricsMoveByWholeCharactersAndStayOnPause() {
    var state = LukLyricsActivity.ContentState(title: "歌名", artist: "", line: "别再说谎", detail: "", playing: true)
    XCTAssertEqual(String(state.islandWindow(columns: 4)), "别再说谎")
    state.islandCursor = 0
    XCTAssertEqual(String(state.islandWindow(columns: 3)), "别再说")
    state.islandCursor = 2
    XCTAssertEqual(String(state.islandWindow(columns: 3)), "再说谎")
    state.playing = false
    XCTAssertEqual(String(state.islandWindow(columns: 3)), "再说谎")
    XCTAssertEqual(String(state.islandWindow(columns: 4)), "别再说谎")
    state.line = "听我说👩‍👩‍👧‍👦再见e\u{301}了你"
    for columns in 2...4 {
      for index in state.line.indices {
        state.islandCursor = state.line.distance(from: state.line.startIndex, to: index)
        let window = state.islandWindow(columns: columns)
        XCTAssertEqual(window.count, columns)
        XCTAssertTrue(window.contains(state.line[index]))
      }
    }
    state.line = "  \n "
    XCTAssertEqual(state.lyricLabel, "歌名")
    state.title = ""
    XCTAssertFalse(state.lyricLabel.isEmpty)
    state.line = "唱不完\n一首歌"
    XCTAssertEqual(state.lyricLabel, "唱不完 一首歌")
    XCTAssertEqual(state.lockScreenText, state.line)
    state.islandCursor = nil
    state.islandStart = 6
    XCTAssertEqual(String(state.islandWindow(columns: 3)), "一首歌")
  }

  func testScrollingUsesOnlyTheCurrentMeasuredLine() {
    var timeline = LukLyricsTimeline()
    let text = "一二三四五六七八九十"
    var packet: [String: Any] = ["key": "同曲", "speed": 1.0, "measuredLyrics": true, "lines": [
      ["time": 2.0, "text": text], ["time": 12.0, "text": "第二句"]]]
    for (i, position) in [2.0, 3.0, 4.0, 5.0, 11.9, 3.0, 12.0].enumerated() {
      packet["position"] = position
      packet["revision"] = i + 1
      packet["speed"] = i == 3 ? 0.0 : 1.0
      XCTAssertTrue(timeline.update(packet, now: 100))
      let row = timeline.activityDisplay(at: 140)
      XCTAssertEqual(row.line, i == 6 ? "第二句" : text)
      XCTAssertEqual(timeline.islandCursor(for: row, at: 140), [0, 1, 2, 3, 9, 1, 0][i])
    }
  }

  @MainActor
  func testDesktopLyricsRenderOneReadableLine() throws {
    let line = "最后一片 繁花遮住 泪滑落的脸"
    XCTAssertEqual(LukLyricsPicture.desktopLine(line, cursor: 0), line)
    let long = "开头👩‍👩‍👧‍👦" + String(repeating: "春风吹过山川\n", count: 5) + "结尾"
    let first = LukLyricsPicture.desktopLine(long, cursor: 0)
    XCTAssertTrue(first.hasPrefix("开头👩‍👩‍👧‍👦"))
    XCTAssertFalse(first.contains("\n"))
    XCTAssertTrue(LukLyricsPicture.desktopLine(long, cursor: 1000).hasSuffix("结尾"))
    let size = LukLyricsPicture.desktopSize
    let format = UIGraphicsImageRendererFormat()
    format.scale = 1
    let rect = CGRect(origin: .zero, size: size)
    let rendered = UIGraphicsImageRenderer(size: size, format: format).image { _ in
      LukLyricsPicture.drawDesktop(line, in: rect)
    }
    let image = try XCTUnwrap(rendered.cgImage)
    XCTAssertGreaterThan(image.width / image.height, 8)
    let context = try XCTUnwrap(CGContext(data: nil, width: image.width, height: image.height, bitsPerComponent: 8,
      bytesPerRow: image.width, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue))
    context.draw(image, in: rect)
    let pixels = try XCTUnwrap(context.data).assumingMemoryBound(to: UInt8.self)
    let rows = (0..<image.height).filter { y in
      (0..<image.width).contains { x in pixels[y * image.width + x] > 160 }
    }
    XCTAssertGreaterThan(rows.count, image.height / 3)
    XCTAssertGreaterThan(try XCTUnwrap(rows.first), 5)
    XCTAssertLessThan(try XCTUnwrap(rows.last), image.height - 6)
  }

  func testNativeTimelineAcrossAppsAndSeek() {
    var timeline = LukLyricsTimeline()
    let rows: [[String: Any]] = (0...300).map { i in
      ["time": Double(i), "text": "第\(i)秒", "translation": "译\(i)"]
    }
    var state: [String: Any] = ["revision": 1, "key": "本地A", "position": 0.0,
      "duration": 360.0, "speed": 1.0, "offset": 0.0, "lines": rows]
    XCTAssertTrue(timeline.update(state, now: 11))
    XCTAssertEqual(timeline.display(at: 311).line, "第300秒")
    XCTAssertEqual(timeline.display(at: 311).detail, "译300")
    state.removeValue(forKey: "lines")
    state["revision"] = 2; state["position"] = 8.25; state["speed"] = 0.0
    XCTAssertTrue(timeline.update(state, now: 312))
    XCTAssertEqual(timeline.display(at: 400).line, "第8秒")
    state["revision"] = 3; state["position"] = 0.25; state["speed"] = 2.0; state["offset"] = 0.8
    XCTAssertTrue(timeline.update(state, now: 400))
    XCTAssertEqual(timeline.display(at: 401).line, "第3秒")
    state["revision"] = 2; state["key"] = "迟到歌曲"
    XCTAssertFalse(timeline.update(state, now: 402))
    XCTAssertEqual(timeline.key, "本地A")
    state["revision"] = 4; state["key"] = "本地B"; state["statusText"] = "正在载入歌词"
    XCTAssertTrue(timeline.update(state, now: 403))
    XCTAssertEqual(timeline.display(at: 403).line, "正在载入歌词")
  }

  func testWordTimingRespectsMediaOffsetAndWholeGraphemes() {
    let family = "👩‍👩‍👧‍👦"
    let text = "听\(family)好"
    let rows: [[String: Any]] = [
      ["time": 8.0, "text": text, "words": [
        ["word": " 听\(family)", "start": 8.5, "duration": 1.0],
        ["word": "好 ", "start": 10.0, "duration": 0.3],
      ]],
      ["time": 20.0, "text": "普通逐行歌词"],
    ]
    var timeline = LukLyricsTimeline()
    var state: [String: Any] = ["revision": 1, "key": "本地", "position": 8.0,
      "speed": 1.0, "offset": 0.25, "lines": rows, "style": ["fontSize": 31.0]]
    XCTAssertTrue(timeline.update(state, now: 100))
    XCTAssertEqual(timeline.style.fontSize, 31.0)
    XCTAssertEqual(timeline.display(at: 100).highlightedLength, 0)
    XCTAssertEqual(timeline.display(at: 100.25).highlightedLength, 1)
    XCTAssertEqual(timeline.display(at: 100.75).highlightedLength, 1 + family.utf16.count)
    XCTAssertEqual(timeline.display(at: 102).highlightedLength, text.utf16.count)
    XCTAssertNil(timeline.display(at: 112).highlightedLength)
    state.removeValue(forKey: "lines")
    state["revision"] = 2; state["position"] = 8.25; state["speed"] = 0.0; state["style"] = [String: Any]()
    XCTAssertTrue(timeline.update(state, now: 120))
    XCTAssertEqual(timeline.display(at: 300).highlightedLength, 1)
    XCTAssertNil(timeline.style.fontSize)
  }
}
