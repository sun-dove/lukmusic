#if LUK_LYRICS_SCENE_DISCARD
import ActivityKit
#endif
import Foundation
import SwiftUI
import UIKit
import XCTest
@testable import Runner

final class LukSystemLyricsTests: XCTestCase {
#if LUK_G10_FIX
  private let recordingDate = Date(timeIntervalSinceReferenceDate: 900_000_000)
  private let recordedRows: [(Double, String)] = [
    (27, "甲起点星空风车石桥海湾山谷甲尾"), (34.10, "乙红灯蓝伞 车站邮局广场乙尾"),
    (37.32, "丙白云路牌小船咖啡时钟丙尾"), (40.54, "丁松木柳树石阶台灯小河丁尾"),
    (44.10, "戊竹林麦田风筝木屋湖面戊尾"),
  ]

  // 真机静音样本在戊行后仍有 43 句，会和当前行共用同一份视图的位置。
  private var fullRecording: [(Double, String)] {
    let intro: [(Double, String)] = [
      (0, "测试起点零秒等待下一行显示"), (9, "准备观察本地文字向左移动"),
      (16, "第一组从屏幕右侧开始进入"), (22, "下一组文字进入计划时段"),
    ]
    let later = stride(from: 48, through: 216, by: 4).map { (Double($0), "第\($0)秒滚动方向和持续时间检查") }
    return intro + recordedRows + later
  }

  private func recordedState(at position: Double, pausedFor: Double = 0, fullTrack: Bool = false,
                             origin: Date? = nil, firstSampleAt: Double? = nil) throws -> LukLyricsActivity.ContentState {
    let recordingDate = origin ?? self.recordingDate
    var timeline = LukLyricsTimeline()
    var cache = LukActivityScheduleCache()
    let rows = fullTrack ? fullRecording : recordedRows
    let lines = rows.map { ["time": $0.0, "text": $0.1] as [String: Any] }
    func sample(_ time: Double, _ elapsed: Double, rate: Double = 1) -> LukLyricsActivity.ContentState {
      var packet: [String: Any] = ["key": "测试", "revision": timeline.revision + 1,
        "title": fullTrack ? "LM628Pulse" : "验收", "position": time,
        "duration": fullTrack ? 218.0 : 48.0, "speed": rate, "measuredLyrics": true]
      if timeline.revision < 0 { packet["lines"] = lines }
      XCTAssertTrue(timeline.update(packet, now: elapsed))
      let date = recordingDate.addingTimeInterval(elapsed)
      let row = timeline.activityDisplay(at: elapsed)
      var state = LukLyricsActivity.ContentState(title: timeline.title, artist: "", line: row.line, detail: row.detail,
        playing: rate > 0, islandMotion: timeline.islandMotion(for: row, at: elapsed),
        displayUntil: LukLyricsPublication.displayDeadline(at: date, scheduled: rate > 0))
      if rate > 0 {
        cache.attach(to: &state, timeline: timeline, uptime: elapsed, date: date)
      } else {
        cache = LukActivityScheduleCache()
      }
      state.attachIslandInterval(from: timeline, at: elapsed)
      XCTAssertEqual(state.liveSamples, rate > 0 ? true : nil)
      return state
    }
    if let firstSampleAt {
      let resumed = sample(firstSampleAt, firstSampleAt)
      return position == firstSampleAt ? resumed : sample(position, position)
    }
    var state = sample(30, 30)
    if pausedFor > 0 {
      let frozen = sample(34, 34, rate: 0)
      let end = recordingDate.addingTimeInterval(34 + pausedFor)
      XCTAssertFalse(frozen.playing)
      XCTAssertEqual(frozen.islandMotion?.fraction, 1)
      XCTAssertEqual(frozen.renderSegments(at: end, columns: 3, isStale: false).first?.text, recordedRows[0].1)
      state = sample(34, 34 + pausedFor)
    }
    let start = pausedFor > 0 ? 34.0 : 30.0
    for tick in 1...90 {
      let time = start + Double(tick) / 5
      if time > position { break }
      state = sample(time, time + pausedFor)
    }
    XCTAssertNotNil(state.islandInterval)
    return state
  }

  func testRecordedFirstArchiveKeepsAllFiveRowsAndCutoff() throws {
    let first = try recordedState(at: 30)
    let expiry = try XCTUnwrap(first.displayUntil).timeIntervalSince(recordingDate)
    XCTAssertEqual(expiry, 120)
    for columns in [nil, 2, 3, 4] as [Int?] {
      let archive = first.renderSegments(at: recordingDate.addingTimeInterval(30), columns: columns, isStale: false)
      let times = [30.0, 34.099, 34.10, 37.319, 37.32, 40.54, 44.10, 47.999, 48, expiry - 0.01, expiry]
      let shown = times.map { time -> [String] in
        let date = recordingDate.addingTimeInterval(time)
        return archive.filter { ($0.start ?? .distantPast) <= date && date < ($0.end ?? .distantFuture) }.map(\.text)
      }
      let rows = recordedRows.map { $0.1 }
      XCTAssertEqual(shown, [[rows[0]], [rows[0]], [rows[1]], [rows[1]], [rows[2]], [rows[3]], [rows[4]],
                             [rows[4]], ["验收"], ["验收"], [columns == nil ? "打开播放器" : "♫"]],
                     "列数 \(String(describing: columns))，末行 \(archive.dropLast().last?.text ?? "")，截止 \(expiry)")
      XCTAssertEqual(archive.last?.start, first.displayUntil)
      for (before, after) in zip(archive, archive.dropFirst()) { XCTAssertEqual(before.end, after.start) }
    }
  }

  func testRecordedRepeatedDeliveryKeepsTheSameMotionDeadline() throws {
    // 同一载荷被重新取景时，不能把已有动画每隔 200 毫秒重新推到两秒以后。
    let state = try recordedState(at: 34.4)
    let start = recordingDate.addingTimeInterval(34.4)
    let first = try XCTUnwrap(state.renderSegments(at: start, columns: 3, isStale: false).first?.presentation)
    var previous = first
    for tick in 1...5 {
      let elapsed = Double(tick) / 5
      let current = state.renderSegments(at: start.addingTimeInterval(elapsed), columns: 3, isStale: false)
      let motion = try XCTUnwrap(current.first?.presentation)
      XCTAssertEqual(motion.fraction, first.fraction, accuracy: 0.000001, "重绘 \(elapsed) 秒")
      XCTAssertEqual(motion.duration + elapsed, first.duration, accuracy: 0.000001, "重绘 \(elapsed) 秒")
      let reading = try XCTUnwrap(motion.startFraction)
      XCTAssertGreaterThanOrEqual(reading, try XCTUnwrap(previous.startFraction))
      XCTAssertEqual(reading, (0.12 + elapsed) / 2.86, accuracy: 0.000001)
      previous = motion
    }
  }

  func testRecordedMotionAcrossFirstLiveAndLateArchives() throws {
    try checkRecordedMotion(fullTrack: false)
#if LUK_G12_FIX
    try checkRecordedMotion(fullTrack: true)
    try checkDelayedIslandDelivery()
#endif
  }

  private func recordedPosition(_ part: LukLyricsActivity.ContentState.DisplaySegment,
                                shownAt: Date, now: Date) throws -> Double {
#if LUK_G12_FIX
    if let strip = part.strip {
      let span = strip.interval.upperBound.timeIntervalSince(strip.interval.lowerBound)
      let progress = min(1, max(0, now.timeIntervalSince(strip.interval.lowerBound) / span))
      return (progress * Double(strip.count)).rounded() / Double(strip.count)
    }
#endif
    if let motion = part.presentation, let start = motion.startFraction, motion.duration > 0 {
      let elapsed = max(0, now.timeIntervalSince(shownAt) - part.delay)
      return start + (motion.fraction - start) * min(1, elapsed / motion.duration)
    }
    return try XCTUnwrap(part.fraction ?? part.presentation?.fraction)
  }

#if LUK_G12_FIX
  func testRecordedIslandReusesOnlyCompleteAcknowledgedRows() throws {
    for fullTrack in [false, true] {
      for pause in [0.0, 8.0] {
        let origin = recordingDate.addingTimeInterval(pause)
        let initial = pause == 0 ? 30.0 : 34.4
        let first = try recordedState(at: initial, pausedFor: pause, fullTrack: fullTrack)
        let start = origin.addingTimeInterval(initial)
        let due = origin.addingTimeInterval(pause == 0 ? 34.10 : 37.32)
        var updates = LukLyricsPublication()
        let ticket = try XCTUnwrap(updates.request(first, staleDate: due, reported: .retired,
          reportedDate: nil, now: start))
        updates.finish(ticket)
        let end = updates.islandDeadline ?? due
        XCTAssertGreaterThanOrEqual(end, origin.addingTimeInterval(48))
        for columns in 2...4 {
          let archive = first.renderSegments(at: start, columns: columns, isStale: false)
          for part in archive where (part.start ?? start) < end {
            XCTAssertTrue(part.strip != nil || part.fraction == 1, "不能越过缺少运动的行")
          }
          XCTAssertTrue(archive.contains { $0.end == end && $0.fraction == 1 })
          let tail = origin.addingTimeInterval(47.94)
          let previous = try XCTUnwrap(archive.last { ($0.start ?? start) <= tail })
          XCTAssertEqual(previous.fraction, 1)
          for stale in [false, true] {
            let late = try XCTUnwrap(first.renderSegments(at: tail, columns: columns, isStale: stale).first)
            XCTAssertEqual(late.start, previous.start, "戊尾重取必须保持原图层身份")
            XCTAssertEqual(late.end, previous.end)
            XCTAssertEqual(late.fraction, 1)
          }
        }

        func request(_ state: LukLyricsActivity.ContentState, at time: Double, due: Double,
                     force: Bool = false, reported: Bool = true, acknowledged: Date? = nil) -> Int? {
          var copy = updates
          return copy.request(state, staleDate: origin.addingTimeInterval(due),
            reported: reported ? first : .retired, reportedDate: acknowledged ?? end,
            now: origin.addingTimeInterval(time), force: force)
        }
        // 即使旧视图含有整句，下一段平移也必须交付。同一段普通采样仍合并。
        for (time, boundary) in [(34.6, 37.32), (35.8, 37.32), (37.6, 40.54), (41.0, 44.10), (42.6, 44.10)] {
          var next = try recordedState(at: time, pausedFor: pause, fullTrack: fullTrack)
          // 单独验证同一份排程，截止续期另测。
          next.displayUntil = first.displayUntil
          XCTAssertEqual(next.lyricSchedule, first.lyricSchedule)
          if next == first {
            XCTAssertNil(request(next, at: time, due: boundary))
          } else {
            XCTAssertNotNil(request(next, at: time, due: boundary))
          }
          XCTAssertNotNil(request(next, at: time, due: boundary, force: true))
          if next == first {
            // 续播后第一个位置样本还在原段内，沿用未满两秒不重试的约定。
            XCTAssertLessThan(time - initial, 2)
            XCTAssertNil(request(next, at: time, due: boundary, reported: false))
            XCTAssertNil(request(next, at: time, due: boundary, acknowledged: due))
          } else {
            XCTAssertNotNil(request(next, at: time, due: boundary, reported: false))
            XCTAssertNotNil(request(next, at: time, due: boundary, acknowledged: due))
          }
          XCTAssertNotNil(request(next, at: time, due: boundary + 1))
          var changed = next
          changed.islandInterval = time...(boundary - 0.3)
          XCTAssertNotNil(request(changed, at: time, due: boundary))
          changed = next
          changed.playing = false
          XCTAssertNotNil(request(changed, at: time, due: boundary))
          changed = next
          changed.detail += "译"
          XCTAssertNotNil(request(changed, at: time, due: boundary))
          changed = next
          changed.displayUntil = first.displayUntil?.addingTimeInterval(15)
          XCTAssertNotNil(request(changed, at: time, due: boundary))
        }
      }
    }
  }

  func testRecordedIslandPublishesNewSlidesAndCoalescesRepeatedSamples() throws {
    let old = try recordedState(at: 34.4, fullTrack: true)
    let sample = try recordedState(at: 36.2, fullTrack: true)
    let now = recordingDate.addingTimeInterval(36.2)
    let end = recordingDate.addingTimeInterval(37.32)
    var next = old
    next.islandMotion = sample.islandMotion
    next.islandStart = sample.islandStart
    next.islandCursor = sample.islandCursor
    XCTAssertNotEqual(old.islandMotion, next.islandMotion)

    func request(_ value: LukLyricsActivity.ContentState, after previous: LukLyricsActivity.ContentState,
                 acknowledged: Bool = true, force: Bool = false, deadline: Date? = nil) -> Int? {
      var updates = LukLyricsPublication()
      updates.restore(previous, staleDate: end)
      return updates.request(value, staleDate: deadline ?? end,
        reported: acknowledged ? previous : .retired, reportedDate: end, now: now, force: force)
    }
    XCTAssertNotNil(request(next, after: old))
    XCTAssertNil(request(next, after: next))
    var sameSlide = next
    sameSlide.islandCursor = old.islandCursor
    XCTAssertNotEqual(sameSlide, next)
    XCTAssertNil(request(sameSlide, after: next))
    XCTAssertNotNil(request(next, after: old, acknowledged: false))
    XCTAssertNotNil(request(next, after: old, force: true))
    XCTAssertNotNil(request(next, after: old, deadline: end.addingTimeInterval(1)))
    XCTAssertNotNil(request(try recordedState(at: 37.6, fullTrack: true), after: old))
    var changed = next
    changed.playing = false
    XCTAssertNotNil(request(changed, after: old))
    changed = next
    changed.detail += "译"
    XCTAssertNotNil(request(changed, after: old))
    changed = next
    changed.liveSamples = false
    XCTAssertNotNil(request(changed, after: old))
    changed = next
    changed.islandInterval = 34.2...36.8
    XCTAssertNotNil(request(changed, after: old))
    var legacy = old
    legacy.liveSamples = nil
    next.liveSamples = nil
    XCTAssertNotNil(request(next, after: legacy))
    legacy.liveSamples = true
    next.liveSamples = true
    legacy.lyricSchedule = nil
    next.lyricSchedule = nil
    XCTAssertNotNil(request(next, after: legacy))
  }

  func testBackgroundIslandReusesOnlyTheSameConfirmedRow() throws {
    for pause in [0.0, 8.0] {
      let origin = recordingDate.addingTimeInterval(pause)
      let initial = pause == 0 ? 30.0 : 34.4
      let start = origin.addingTimeInterval(initial)
      let due = origin.addingTimeInterval(pause == 0 ? 34.10 : 37.32)
      let first = try recordedState(at: initial, pausedFor: pause, fullTrack: true)
      var updates = LukLyricsPublication()
      let ticket = try XCTUnwrap(updates.request(first, staleDate: due, reported: .retired,
        reportedDate: nil, now: start, preferIslandClock: true))
      updates.finish(ticket)
      let horizon = try XCTUnwrap(updates.islandDeadline)
      XCTAssertGreaterThanOrEqual(horizon, origin.addingTimeInterval(48))
      for columns in 2...4 {
        let segments = first.renderSegments(at: start, columns: columns, isStale: false)
        let row = try XCTUnwrap(segments.first { $0.text == recordedRows[1].1 })
        let count = try XCTUnwrap(row.strip?.count)
        // 2968 的乙行位移约 275 px，即使漏一格也不能跳过一个 28.5 px 的字。
        XCTAssertLessThanOrEqual(2 * 275.0 / Double(count), 28.5)
      }
      for (position, finish) in [(35.8, 37.32), (37.6, 40.54), (41.0, 44.10), (44.6, 48.0)] {
        var next = try recordedState(at: position, pausedFor: pause, fullTrack: true)
        next.displayUntil = first.displayUntil
        let now = origin.addingTimeInterval(position)
        let end = origin.addingTimeInterval(finish)
        func request(_ state: LukLyricsActivity.ContentState, reported: Date? = nil, force: Bool = false) -> Int? {
          var copy = updates
          return copy.request(state, staleDate: end, reported: first, reportedDate: reported ?? horizon,
            now: now, force: force, preferIslandClock: true)
        }
        XCTAssertNotNil(request(next, reported: due))
        XCTAssertNotNil(request(next, force: true))
        var changed = next
        changed.playing = false
        XCTAssertNotNil(request(changed))
        changed = next
        changed.displayUntil = horizon.addingTimeInterval(90)
        XCTAssertNotNil(request(changed))
        changed = next
        changed.islandInterval = position...finish
        XCTAssertNotNil(request(changed))
        changed = next
        changed.detail += "译"
        XCTAssertNotNil(request(changed))
        if next.islandMotion?.lineIndex == first.islandMotion?.lineIndex {
          XCTAssertNil(request(next), "同一行已确认的条带不应在 \(position) 秒被换掉")
        } else {
          XCTAssertNotNil(request(next), "实测换句必须交付 \(position)")
        }
      }
    }
  }

  func testBackgroundIslandDeliversEachMeasuredRowOnce() throws {
    // 2976 的两段主屏静止都跨了多个实测换句。固定同一份排程和截止，
    // 即使系统已经确认远期条带，也不能从甲直接合并到戊。
    for pause in [0.0, 8.0] {
      let origin = recordingDate.addingTimeInterval(pause)
      let initial = pause == 0 ? 30.0 : 34.4
      let first = try recordedState(at: initial, pausedFor: pause, fullTrack: true)
      var updates = LukLyricsPublication()
      var delivered = [Int]()
      var reported = LukLyricsActivity.ContentState.retired
      var reportedDate: Date?
      for tick in Int(initial * 5)..<240 {
        let position = Double(tick) / 5
        let now = origin.addingTimeInterval(position)
        let row = try XCTUnwrap(fullRecording.lastIndex { $0.0 <= position })
        let end = origin.addingTimeInterval(fullRecording[row + 1].0)
        var next = try recordedState(at: position, pausedFor: pause, fullTrack: true)
        next.displayUntil = first.displayUntil
        XCTAssertEqual(next.lyricSchedule, first.lyricSchedule)
        let ticket = updates.request(next, staleDate: end, reported: reported, reportedDate: reportedDate,
                                     now: now, preferIslandClock: true)
        if delivered.last == row {
          XCTAssertNil(ticket, "同句重复交付 \(position)")
        } else {
          updates.finish(try XCTUnwrap(ticket, "漏交换句 \(position)"))
          reported = next
          reportedDate = updates.islandDeadline ?? end
          delivered.append(row)
        }
        for columns in 2...4 {
          let active = try XCTUnwrap(reported.renderSegments(at: now, columns: columns, isStale: false).first)
          XCTAssertEqual(active.scheduledRow, row)
          XCTAssertEqual(active.text, fullRecording[row].1)
          XCTAssertTrue(active.strip != nil || active.fraction == 1)
        }
      }
      XCTAssertEqual(delivered, pause == 0 ? [4, 5, 6, 7, 8] : [5, 6, 7, 8])
      print("后台每 200 毫秒送样，暂停 \(pause) 秒，交付行 \(delivered)")
    }
  }

  func testRecordedResumeKeepsDeadlineThroughTheFirstMeasuredRow() throws {
    // 3064 双开切换器续播。用日志中的丙行运动终点减去 40.36 秒还原播放锚点。
    let origin = Date(timeIntervalSinceReferenceDate: 820_317_399.1243117)
    let resume = Date(timeIntervalSinceReferenceDate: 820_317_433.415854)
    let nextSample = Date(timeIntervalSinceReferenceDate: 820_317_435.011571)
    let nextRow = Date(timeIntervalSinceReferenceDate: 820_317_436.493006)
    var updates = LukLyricsPublication()
    var timeline = LukLyricsTimeline()
    var cache = LukActivityScheduleCache()
    func sample(_ date: Date, playing: Bool = true) -> LukLyricsActivity.ContentState {
      let now = date.timeIntervalSince(origin)
      var packet: [String: Any] = ["key": "测试", "revision": timeline.revision + 1, "title": "LM628Pulse",
        "position": playing ? now : 34.2, "duration": 218.0, "speed": playing ? 1.0 : 0.0, "measuredLyrics": true]
      if timeline.revision < 0 {
        packet["lines"] = fullRecording.map { ["time": $0.0, "text": $0.1] as [String: Any] }
      }
      XCTAssertTrue(timeline.update(packet, now: now))
      let row = timeline.activityDisplay(at: now)
      var state = LukLyricsActivity.ContentState(title: timeline.title, artist: "", line: row.line, detail: row.detail,
        playing: playing, islandMotion: timeline.islandMotion(for: row, at: now),
        displayUntil: updates.nextDisplayDeadline(at: date, scheduled: playing, playing: playing,
          keepLyricsOnLock: true, measured: timeline.measuredLyrics))
      if playing { cache.attach(to: &state, timeline: timeline, uptime: now, date: date) }
      state.attachIslandInterval(from: timeline, at: now)
      return state
    }

    let paused = sample(Date(timeIntervalSinceReferenceDate: 820_317_417.502058), playing: false)
    XCTAssertEqual(paused.line, recordedRows[1].1)
    XCTAssertEqual(paused.displayUntil?.timeIntervalSinceReferenceDate, 820_317_447)
    updates.restore(paused, staleDate: paused.displayUntil)
    XCTAssertEqual(sample(Date(timeIntervalSinceReferenceDate: 820_317_420.007765), playing: false).displayUntil,
                   paused.displayUntil)
    let renewed = sample(Date(timeIntervalSinceReferenceDate: 820_317_427), playing: false)
    XCTAssertEqual(renewed.displayUntil?.timeIntervalSinceReferenceDate, 820_317_457)
    let pending = try XCTUnwrap(updates.request(renewed))
    XCTAssertEqual(sample(Date(timeIntervalSinceReferenceDate: 820_317_430.07029), playing: false).displayUntil,
                   renewed.displayUntil)
    let first = sample(resume)
    let due = origin.addingTimeInterval(37.32)
    XCTAssertEqual(first.displayUntil?.timeIntervalSinceReferenceDate, 820_317_449)
    XCTAssertEqual(first.islandMotion?.fraction, 0.5)
    let ticket = try XCTUnwrap(updates.request(first, staleDate: due, reported: paused,
      reportedDate: paused.displayUntil, now: resume, preferIslandClock: true))
    let horizon = try XCTUnwrap(updates.islandDeadline)
    let repeated = sample(nextSample)
    XCTAssertEqual(repeated.islandMotion?.fraction, 1)
    XCTAssertEqual(repeated.lyricSchedule, first.lyricSchedule)
    XCTAssertEqual(repeated.displayUntil, first.displayUntil)
    updates.finish(ticket)
    updates.finish(pending)
    XCTAssertEqual(updates.committed, first)
    XCTAssertNil(updates.request(repeated, staleDate: due, reported: first, reportedDate: horizon,
                                 now: nextSample, preferIslandClock: true))
    let third = sample(nextRow)
    XCTAssertEqual(third.line, recordedRows[2].1)
    XCTAssertEqual(third.displayUntil, first.displayUntil)
    let changed = try XCTUnwrap(updates.request(third, staleDate: origin.addingTimeInterval(40.54),
      reported: first, reportedDate: horizon, now: nextRow, preferIslandClock: true))
    updates.finish(changed)
    XCTAssertEqual(updates.committed, third)
    let built = Date(timeIntervalSinceReferenceDate: 820_317_439.008623)
    XCTAssertEqual(built.timeIntervalSince(resume), 5.592769, accuracy: 0.000001)
    for archive in [first, third] {
      let current = try XCTUnwrap(archive.renderSegments(at: built, columns: 3, isStale: false).first)
      XCTAssertEqual(current.scheduledRow, 6)
      XCTAssertNil(current.slide)
      XCTAssertEqual(current.strip?.count, 20)
      XCTAssertEqual(try XCTUnwrap(current.strip?.end).timeIntervalSince(origin), 40.36, accuracy: 0.000001)
    }
  }

  func testRecordedPauseDriftAndDesktopResamplingRequireConfirmation() throws {
    // 3072 双开主屏 147→148→149、切换器 199→200→201。暂停样本仅相差 1 毫秒。
    let cases = [
      (0.03146853146853009, 0.03181818181818211, 820_339_798.524922, 820_339_822.0),
      (0.0398601398601388, 0.040209790209790826, 820_339_568.417993, 820_339_592.0),
    ]
    var updates = LukLyricsPublication()
    for (before, after, time, until) in cases {
      let date = Date(timeIntervalSinceReferenceDate: time)
      let expiry = Date(timeIntervalSinceReferenceDate: until)
      let paused = LukLyricsActivity.ContentState(title: "LM628Pulse", artist: "", line: recordedRows[1].1,
        detail: recordedRows[2].1, playing: false, islandStart: 0, islandCursor: 0,
        islandMotion: .init(fraction: before, duration: 0, lineIndex: 5), displayUntil: expiry)
      updates.restore(paused, staleDate: expiry)
      var drift = paused
      drift.islandMotion = .init(fraction: after, duration: 0, lineIndex: 5)
      func request(_ next: LukLyricsActivity.ContentState, force: Bool = false, confirmed: Bool = true) -> Int? {
        var copy = updates
        return copy.request(next, staleDate: expiry, reported: confirmed ? paused : .retired,
                            reportedDate: expiry, now: date, force: force, preferIslandClock: true)
      }
      XCTAssertNil(request(drift))
      XCTAssertNotNil(request(drift, force: true))
      XCTAssertNotNil(request(drift, confirmed: false))
      var other = drift
      other.islandMotion = .init(fraction: after + (after - before), duration: 0, lineIndex: 5)
      XCTAssertNotNil(request(other))
      other.islandMotion = .init(fraction: after, duration: 0, lineIndex: 6)
      XCTAssertNotNil(request(other))
      other = drift
      other.displayUntil = expiry.addingTimeInterval(10)
      XCTAssertNotNil(request(other))
      other = drift
      other.detail += "译"
      XCTAssertNotNil(request(other))
      XCTAssertFalse(updates.canSampleIsland(reported: paused, reportedDate: expiry, at: date))
    }

    // 149 的最后一组取景尚未结束，约 1.78 秒后发生同句刷新。补采必须沿用已确认的排程。
    let origin = Date(timeIntervalSinceReferenceDate: 820_339_534.2402745)
    let resume = Date(timeIntervalSinceReferenceDate: 820_339_568.720244)
    let refresh = Date(timeIntervalSinceReferenceDate: 820_339_570.496911)
    let change = origin.addingTimeInterval(37.32)
    let start = resume.timeIntervalSince(origin)
    let paused = try XCTUnwrap(updates.committed)
    var first = try recordedState(at: start, fullTrack: true, origin: origin, firstSampleAt: start)
    first.displayUntil = Date(timeIntervalSinceReferenceDate: 820_339_658)
    let ticket = try XCTUnwrap(updates.request(first, staleDate: change, reported: paused,
      reportedDate: paused.displayUntil, now: resume, preferIslandClock: true))
    let horizon = try XCTUnwrap(updates.islandDeadline)
    XCTAssertFalse(updates.canSampleIsland(reported: first, reportedDate: horizon, at: resume))
    updates.finish(ticket)
    XCTAssertTrue(updates.canSampleIsland(reported: first, reportedDate: horizon, at: refresh))
    XCTAssertFalse(updates.canSampleIsland(reported: first, reportedDate: change, at: refresh))
    XCTAssertFalse(updates.canSampleIsland(reported: paused, reportedDate: horizon, at: refresh))
    XCTAssertFalse(updates.canSampleIsland(reported: first, reportedDate: horizon, at: change))
    var sampled = try recordedState(at: refresh.timeIntervalSince(origin), fullTrack: true,
                                    origin: origin, firstSampleAt: start)
    sampled.displayUntil = first.displayUntil
    XCTAssertEqual(sampled.islandMotion?.fraction, 1)
    XCTAssertEqual(sampled.lyricSchedule, first.lyricSchedule)
    XCTAssertNil(updates.request(sampled, staleDate: change, reported: first, reportedDate: horizon,
                                 now: refresh, preferIslandClock: true))
    XCTAssertNotNil(updates.request(sampled, staleDate: change, reported: first, reportedDate: horizon,
                                    now: refresh, force: true, preferIslandClock: true))
  }

  func testRecordedPauseRenewalAcceptsOnlyTheSameUnexpiredPosition() throws {
    // 3112 切换器 380～385。模拟系统仍回报续期前的暂停票，同时保留拖动和换曲保护。
    typealias State = LukLyricsActivity.ContentState
    let origin = Date(timeIntervalSinceReferenceDate: 820_395_869.6471951)
    let date = Date(timeIntervalSinceReferenceDate: 820_395_903.948071)
    let position = date.timeIntervalSince(origin)
    var playing = try recordedState(at: position, fullTrack: true, origin: origin, firstSampleAt: position)
    playing.displayUntil = Date(timeIntervalSinceReferenceDate: 820_395_993)
    let paused = State(title: playing.title, artist: "", line: playing.line, detail: playing.detail, playing: false,
      islandStart: 0, islandCursor: 0, islandMotion: .init(fraction: 0, duration: 0, lineIndex: 5),
      displayUntil: Date(timeIntervalSinceReferenceDate: 820_395_918))
    var renewed = paused
    renewed.displayUntil = Date(timeIntervalSinceReferenceDate: 820_395_928)
    var updates = LukLyricsPublication()
    updates.restore(paused, staleDate: paused.displayUntil)
    let ticket = try XCTUnwrap(updates.request(renewed, staleDate: renewed.displayUntil, reported: paused,
      reportedDate: paused.displayUntil, now: date.addingTimeInterval(-1.886163), force: true))
    func resume(_ report: State) -> Double? {
      updates.resumingIsland(playing, reported: report, at: date, force: false).islandResumeFraction
    }
    XCTAssertEqual(resume(paused), 0)
    updates.finish(ticket)
    XCTAssertEqual(resume(paused), 0)
    XCTAssertEqual(resume(renewed), 0)
    XCTAssertTrue(updates.coversBackgroundEntry(at: date, playing: false))
    XCTAssertFalse(updates.coversBackgroundEntry(at: date, playing: true))
    XCTAssertNil(updates.resumingIsland(playing, reported: paused, at: date, force: true).islandResumeFraction)
    var old = paused
    old.displayUntil = date
    XCTAssertNil(resume(old))
    old = paused
    old.islandMotion = .init(fraction: 0.46095, duration: 0, lineIndex: 5)
    XCTAssertNil(resume(old))
    old = paused
    old.detail += "译"
    XCTAssertNil(resume(old))
    old = paused
    old.islandMotion = .init(fraction: 0, duration: 0, lineIndex: 6)
    XCTAssertNil(resume(old))
    old = paused
    old.playback = .init(playing: false, position: position, duration: 218, speed: 0, now: date)
    XCTAssertNil(resume(old))
    let pending = try XCTUnwrap(updates.request(old))
    XCTAssertNil(resume(paused))
    updates.finish(pending)
    XCTAssertNil(resume(old))
  }

  func testRecordedDelayedIslandEchoPreservesTheRetryAndEveryMeasuredRow() throws {
    // 3112 的 322～330 在首份三列播放取景前已全部返回。重放回读一直落后这一种输入。
    let origin = Date(timeIntervalSinceReferenceDate: 820_395_681.0951859)
    let start = Date(timeIntervalSinceReferenceDate: 820_395_711.732614)
    let first = start.timeIntervalSince(origin)
    let paused = LukLyricsActivity.ContentState(title: "LM628Pulse", artist: "", line: recordedRows[0].1,
      detail: recordedRows[1].1, playing: false,
      islandMotion: .init(fraction: 0.5047477744807122, duration: 0, lineIndex: 4),
      displayUntil: Date(timeIntervalSinceReferenceDate: 820_395_732))
    var updates = LukLyricsPublication()
    updates.restore(paused, staleDate: paused.displayUntil)
    var rows: [Int] = []
    for delay in [0.0, 1.701142, 2.01, 3.0, 3.490596, 5.200004, 6.700072, 8.502316, 9.936631, 11.800711, 13.491276] {
      let now = start.addingTimeInterval(delay)
      let position = now.timeIntervalSince(origin)
      var state = try recordedState(at: position, fullTrack: true, origin: origin, firstSampleAt: first)
      state.displayUntil = Date(timeIntervalSinceReferenceDate: 820_395_801)
      let row = try XCTUnwrap(state.islandMotion?.lineIndex)
      let due = origin.addingTimeInterval(fullRecording[row + 1].0)
      let next = updates.resumingIsland(state, reported: paused, at: now, force: false)
      if delay == 0 { XCTAssertEqual(next.islandResumeFraction, paused.islandMotion?.fraction) }
      if delay == 1.701142 {
        XCTAssertEqual(next.islandMotion?.fraction, 1)
        for change in ["force", "deadline", "detail", "report", "foreground"] {
          var copy = updates
          var sample = next
          if change == "detail" { sample.detail += "译" }
          let end = change == "deadline" ? due.addingTimeInterval(1) : due
          let report = change == "report" ? LukLyricsActivity.ContentState.retired : paused
          XCTAssertNotNil(copy.request(sample, staleDate: end, reported: report, reportedDate: report.displayUntil,
            now: now, force: change == "force", preferIslandClock: change != "foreground"), change)
        }
      }
      let ticket = updates.request(next, staleDate: due, reported: paused, reportedDate: paused.displayUntil,
        now: now, preferIslandClock: true)
      if rows.last != row || delay == 2.01 {
        updates.finish(try XCTUnwrap(ticket, "漏交 \(delay)"))
        rows.append(row)
      } else {
        XCTAssertNil(ticket, "旧回读重复启动交付 \(delay)")
      }
      XCTAssertTrue(updates.coversBackgroundEntry(at: now, playing: true))
      XCTAssertFalse(updates.coversBackgroundEntry(at: due, playing: true))
    }
    XCTAssertEqual(rows, [4, 4, 5, 6, 7, 8])
    updates.reset()
    XCTAssertFalse(updates.coversBackgroundEntry(at: start, playing: true))
    print("3112 延迟回读，含一次补发 \(rows)")
  }

  func testRecordedModeSwitchKeepsRetryWhenEchoIsAnOlderPause() throws {
    // 3128 加测 374～382 票。先定位到甲，起播后从前台转到后台，系统仍回读第 12 行暂停。
    let origin = Date(timeIntervalSinceReferenceDate: 820_496_042.2622939)
    let start = Date(timeIntervalSinceReferenceDate: 820_496_073.021722)
    let first = start.timeIntervalSince(origin)
    let old = LukLyricsActivity.ContentState(title: "LM628Pulse", artist: "", line: fullRecording[12].1,
      detail: fullRecording[13].1, playing: false,
      islandMotion: .init(fraction: 0.23763736263736313, duration: 0, lineIndex: 12),
      displayUntil: Date(timeIntervalSinceReferenceDate: 820_496_086))
    var updates = LukLyricsPublication()
    updates.restore(old, staleDate: old.displayUntil)
    var paused = old
    paused.line = recordedRows[0].1
    paused.detail = recordedRows[1].1
    paused.displayUntil = Date(timeIntervalSinceReferenceDate: 820_496_096)
    for (time, fraction) in [(820_496_066.063726, 0.8191394658753709), (820_496_068.27256, 0.8191394658753709),
                             (820_496_069.250822, 0.5250741839762612), (820_496_071.287163, 0.5250741839762612)] {
      paused.islandMotion = .init(fraction: fraction, duration: 0, lineIndex: 4)
      let ticket = try XCTUnwrap(updates.request(paused, staleDate: paused.displayUntil, reported: old,
        reportedDate: old.displayUntil, now: Date(timeIntervalSinceReferenceDate: time)))
      updates.finish(ticket)
    }
    var delivered: [Int] = []
    for delay in [0.0, 1.500715, 2.01, 2.5, 3.400815, 5.500106, 6.601185] {
      let now = start.addingTimeInterval(delay)
      var state = try recordedState(at: now.timeIntervalSince(origin), fullTrack: true, origin: origin, firstSampleAt: first)
      state.displayUntil = Date(timeIntervalSinceReferenceDate: 820_496_163)
      let row = try XCTUnwrap(state.islandMotion?.lineIndex)
      let due = origin.addingTimeInterval(fullRecording[row + 1].0)
      let next = updates.resumingIsland(state, reported: old, at: now, force: false)
      XCTAssertNil(next.islandResumeFraction)
      if delay == 1.500715 {
        XCTAssertEqual(next.islandMotion?.fraction, 1)
        var foreground = updates
        XCTAssertNotNil(foreground.request(next, staleDate: due, reported: old, reportedDate: old.displayUntil, now: now))
      }
      let ticket = updates.request(next, staleDate: due, reported: old, reportedDate: old.displayUntil,
                                   now: now, preferIslandClock: delay > 0)
      if delivered.last != row || delay == 2.01 || delay == 5.500106 {
        updates.finish(try XCTUnwrap(ticket, "漏交 \(delay)"))
        delivered.append(row)
      } else {
        XCTAssertNil(ticket, "切换模式重启了补发窗口 \(delay)")
      }
      XCTAssertFalse(updates.canSampleIsland(reported: old, reportedDate: old.displayUntil, at: now))
    }
    XCTAssertEqual(delivered, [4, 4, 5, 5, 6])
    print("3128 旧暂停回读，第 4、5 行各补发一次，交付 \(delivered)")
  }

  @MainActor
  func testRecordedArchiveSharesOneClockPerMovingRowAcrossRetakes() throws {
    // 3128 单开主屏首次衔接。用三列进度的起点减半步和甲行起点还原媒体时钟。
    let capture = Date(timeIntervalSinceReferenceDate: 820_494_872.084679)
    let origin = Date(timeIntervalSinceReferenceDate: 820_494_867.6915407 - 6.74 / 48 - 27.18)
    let position = 27.18 + 0.5250741839762612 * 6.74
    var state = try recordedState(at: position, fullTrack: true, origin: origin, firstSampleAt: position)
    state.islandResumeFraction = 0.5250741839762612
    state.displayUntil = Date(timeIntervalSinceReferenceDate: 820_494_961)
    for columns in 2...4 {
      var maximum = 0
      for time in [capture.timeIntervalSince(origin), 34.07, 34.2, 37.6, 40.71, 41.72, 42.55, 43.90, 46.0] {
        let date = origin.addingTimeInterval(time)
        for (stale, animated) in [(false, true), (false, false), (true, true)] {
          let parts = state.renderSegments(at: date, columns: columns, isStale: stale)
          let page = LukIslandPage.PlaybackLayers(state: state, segments: parts, at: date, isStale: stale, animated: animated)
          let active = page.projected.compactMap { $0.scheduledRow }
          XCTAssertEqual(Set(active).count, active.count)
          XCTAssertTrue(page.positions.allSatisfy { $0.scheduledRow != page.projected.last?.scheduledRow })
          XCTAssertLessThanOrEqual(page.positions.count, 3)
          XCTAssertLessThanOrEqual(page.clockCount, 34)
          maximum = max(maximum, page.clockCount)
          XCTAssertEqual(page.fixed.first?.start, state.displayUntil)
          XCTAssertEqual(page.fixed.first?.text, "♫")
          XCTAssertEqual(page.fixed.last?.start, page.projected.first?.end)
          if time < 34, columns == 3, animated, !stale {
            let bridge = try XCTUnwrap(page.resume)
            XCTAssertEqual(bridge.capturedFraction, 16.0 / 24)
            XCTAssertEqual(bridge.target, 20.0 / 24)
            XCTAssertEqual(bridge.bridge.end.timeIntervalSinceReferenceDate, 820_494_873.1677909, accuracy: 0.000002)
          }
          // 丁行原先可能先补绘、再换条带。核对前一份排程和重取位置每一步的日期。
          if time < 43 {
            let fourth = try XCTUnwrap(page.projected.first { $0.scheduledRow == 7 })
            let strip = try XCTUnwrap(fourth.strip)
            XCTAssertEqual(strip.movement.lowerBound.timeIntervalSince(origin), 40.72, accuracy: 0.000001)
            XCTAssertEqual(strip.end.timeIntervalSince(origin), 43.92, accuracy: 0.000001)
            for step in 0...strip.count {
              let elapsed = strip.boundary(step).timeIntervalSince(origin)
              XCTAssertEqual(elapsed, 40.72 + 3.2 * Double(step) / Double(strip.count), accuracy: 0.000001)
            }
          }
        }
      }
      print("3128 \(columns) 列，9 次取景 × 3 种显示，最多 \(maximum) 个时钟")
    }
  }

  @MainActor
  func testRecordedPartialOpeningCatchesUpAndHandsOffToTheSameStrip() throws {
    // 184→185 两次取景相差 64 毫秒。过去会从补绘切到直绘，现在始终使用同一行钟。
    let origin = Date(timeIntervalSinceReferenceDate: 820_395_007.8144192)
    let submitted = Date(timeIntervalSinceReferenceDate: 820_395_042.03491)
    let date = submitted.addingTimeInterval(0.690425)
    let position = submitted.timeIntervalSince(origin)
    var state = try recordedState(at: position, fullTrack: true, origin: origin, firstSampleAt: position)
    state.displayUntil = Date(timeIntervalSinceReferenceDate: 820_395_132)
    state.islandResumeFraction = 0
    func layers(at date: Date, animated: Bool = true, stale: Bool = false) -> LukIslandPage.PlaybackLayers {
      let parts = state.renderSegments(at: date, columns: 3, isStale: stale)
      return .init(state: state, segments: parts, at: date, isStale: stale, animated: animated)
    }
    let quiet = layers(at: date, animated: false)
    let old = layers(at: date, stale: true)
    let first = layers(at: date)
    let retaken = layers(at: date.addingTimeInterval(0.064237))
    let strip = try XCTUnwrap(first.projected.last?.strip)
    let resume = try XCTUnwrap(first.resume)
    let later = try XCTUnwrap(retaken.resume)
    XCTAssertEqual(strip.count, 22)
    XCTAssertEqual(resume.capturedFraction, 4.0 / 22)
    XCTAssertEqual(resume.fraction, 0)
    XCTAssertNil(first.slide)
    XCTAssertEqual(first.handoff, strip.boundary(12))
    XCTAssertEqual(resume.bridge.end, first.handoff)
    XCTAssertEqual(resume.target, 12.0 / 22)
    XCTAssertEqual(later.capturedFraction, 5.0 / 22)
    XCTAssertEqual(later.fraction, resume.fraction)
    XCTAssertEqual(retaken.handoff, strip.boundary(13))
    for page in [first, retaken, quiet, old] {
      XCTAssertTrue(page.positions.isEmpty)
      XCTAssertEqual(page.projected.last?.scheduledRow, 5)
      XCTAssertEqual(page.projected.last?.strip?.interval, strip.interval)
      XCTAssertEqual(page.projectionStart, page.handoff)
      XCTAssertEqual(page.projected.dropLast().last?.start, origin.addingTimeInterval(37.32))
      XCTAssertLessThanOrEqual(page.clockCount, 34)
      if page.resume == nil {
        XCTAssertNil(page.slide)
        XCTAssertNil(page.projectionStart)
      }
    }
    XCTAssertNil(quiet.resume)
    XCTAssertNil(old.resume)
    for part in later.positions {
      let original = try XCTUnwrap(resume.positions.first { $0.start == part.start })
      XCTAssertEqual(original.end, part.end)
      XCTAssertEqual(original.fraction, part.fraction)
    }
    print("3112 乙行第 4、5 步取景，衔接到第 12、13 步后共用原条带，时钟 \(first.clockCount)、\(retaken.clockCount)")
  }

  @MainActor
  private func resumedPosition(_ resume: LukIslandPage.Resume, captured: Date, at now: Date) throws -> Double {
    let strip = resume.bridge
    if now >= strip.end {
      return try XCTUnwrap(resume.positions.last { ($0.end ?? .distantPast) > now }?.fraction)
    }
    // 按实际加长的系统进度计算可见字位。上屏时没有 SwiftUI 入场插值也必须能独立推进。
    let progress = strip.progress(at: captured)
    let length = strip.interval.upperBound.timeIntervalSince(progress.start)
    let filled = Double(progress.steps) * now.timeIntervalSince(progress.start) / length
    let index = max(0, (filled - Double(progress.steps - strip.count)).rounded())
    return resume.fraction + (resume.target - resume.fraction) * index / Double(strip.count)
  }

  @MainActor
  func testRecordedLateResumeBoundsMovementAcrossDeliveryTimes() throws {
    // 3112 的 385 票及 3120 双开主屏迟到的第 16 步。先按提交延迟，再按取景进度还原。
    let late = 820_459_075.084395 - (820_459_073.0261538 - 0.065)
    for (position, lag, index) in [(34.3008759, 2.000901, 15), (34.28, 2.108420, 16), (34.28, late, 16)] {
      let captured = recordingDate.addingTimeInterval(position + lag)
      var state = try recordedState(at: position, fullTrack: true, firstSampleAt: position)
      state.islandResumeFraction = 0
      let segments = state.renderSegments(at: captured, columns: 3, isStale: false)
      let layers = LukIslandPage.PlaybackLayers(state: state, segments: segments, at: captured, isStale: false, animated: true)
      let resume = try XCTUnwrap(layers.resume)
      XCTAssertEqual(resume.capturedFraction, Double(index) / 22)
      XCTAssertEqual(resume.target, 1)
      XCTAssertEqual(resume.bridge.count, index == 16 ? 10 : 22)
      XCTAssertEqual(resume.bridge.end.timeIntervalSince(recordingDate), 37.14, accuracy: 0.000001)
      let change = try XCTUnwrap(layers.projectionStart)
      XCTAssertEqual(change, layers.projected.last?.start)
      XCTAssertEqual(layers.projected.last?.scheduledRow, 6)
      XCTAssertEqual(change, recordingDate.addingTimeInterval(position).addingTimeInterval(37.32 - position))
      XCTAssertEqual(change.timeIntervalSince(recordingDate), 37.32, accuracy: 0.000001)
      for rate in [60.0, 30.0, 24.0, 20.0] {
        var largest = 0.0
        var smallest = Double.infinity
        for delay in 0...330 {
          let mounted = captured.addingTimeInterval(Double(delay) / 1_000)
          let span = resume.bridge.end.timeIntervalSince(mounted)
          var previous = 0.0
          for frame in 0...Int(ceil(span * rate)) {
            let now = mounted.addingTimeInterval(Double(frame) / rate)
            let x = 282 * (try resumedPosition(resume, captured: captured, at: now))
            largest = max(largest, x - previous)
            smallest = min(smallest, x - previous)
            previous = x
          }
          XCTAssertEqual(previous, 282)
        }
        print("乙行第 \(index) 步，延时 \(lag)，模拟 \(rate) Hz，331 种上屏延迟，最小 \(smallest)，最大 \(largest) px")
        XCTAssertGreaterThanOrEqual(smallest, 0)
        XCTAssertLessThanOrEqual(largest, 28.5)
      }
    }
  }

  @MainActor
  func testRecordedLateSlidesDoNotLeaveAnEarlierTargetBehindTheNextRow() throws {
    // 3136 双开主屏丙后看见乙 11/22，切回单开乙后看见甲 18/24。
    // 用进度初值减半步还原两次取景。确认平移候选确实存在，再核对最终交付层。
    let samples: [(Double, Double, Double, Int, Double)] = [
      (34.2, 820_513_300.2462639 - 2.86 / 44 - 34.28, 820_513_300.87984, 5, 0.5),
      (30.8, 820_513_531.2446691 - 6.74 / 48 - 27.18, 820_513_536.118325, 4, 0.75),
    ]
    for (sample, anchor, time, row, target) in samples {
      let origin = Date(timeIntervalSinceReferenceDate: anchor)
      let capture = Date(timeIntervalSinceReferenceDate: time)
      let state = try recordedState(at: sample, fullTrack: true, origin: origin)
      let change = origin.addingTimeInterval(fullRecording[row + 1].0)
      for columns in 2...4 {
        let parts = state.renderSegments(at: capture, columns: columns, isStale: false)
        let candidate = try XCTUnwrap(parts.first?.slide)
        XCTAssertEqual(candidate.to, target)
        XCTAssertGreaterThan(candidate.end, capture)
        let page = LukIslandPage.PlaybackLayers(state: state, segments: parts, at: capture, isStale: false, animated: true)
        XCTAssertNil(page.slide)
        XCTAssertNil(page.handoff)
        XCTAssertNil(page.projectionStart)
        XCTAssertTrue(page.positions.isEmpty)
        XCTAssertEqual(page.projected.last?.scheduledRow, row)
        XCTAssertEqual(page.projected.last?.end, change)
        XCTAssertEqual(page.projected.dropLast().last?.start, change)
        XCTAssertEqual(page.projected.dropLast().last?.scheduledRow, row + 1)
        let now = origin.addingTimeInterval(sample)
        let early = state.renderSegments(at: now, columns: columns, isStale: false)
        let timely = LukIslandPage.PlaybackLayers(state: state, segments: early, at: now, isStale: false, animated: true)
        XCTAssertNotNil(timely.slide)
        XCTAssertEqual(timely.handoff, candidate.end)
        print("3136 \(columns) 列，\(row) 行，旧平移余时 \(candidate.end.timeIntervalSince(capture))，迟到取景直接沿用条带")
      }
    }
  }

  @MainActor
  func testRecordedNextRowSlideStartsAtCaptureAndReturnsToTheSameStrip() throws {
    // 3184 双开居中续播补测，第 208 票仍为丙，三列取景已到丁。录像丁 3 → 12。
    let origin = Date(timeIntervalSinceReferenceDate: 820_549_235.4322155 - 3.2 / 40 - 40.72)
    let capture = Date(timeIntervalSinceReferenceDate: 820_549_235.697416)
    let sample = 820_549_231.998602 - origin.timeIntervalSinceReferenceDate
    let state = try recordedState(at: sample, fullTrack: true, origin: origin, firstSampleAt: 34.28)
    XCTAssertEqual(state.islandMotion?.lineIndex, 6)
    for columns in 2...4 {
      func page(at date: Date, stale: Bool = false, animated: Bool = true) -> LukIslandPage.PlaybackLayers {
        let parts = state.renderSegments(at: date, columns: columns, isStale: stale)
        return .init(state: state, segments: parts, at: date, isStale: stale, animated: animated)
      }
      let first = page(at: capture)
      let row = try XCTUnwrap(first.projected.last)
      XCTAssertEqual(row.scheduledRow, 7)
      XCTAssertNil(row.slide, "上一行的位移不能沿用")
      let strip = try XCTUnwrap(row.strip)
      let slide = try XCTUnwrap(first.slide)
      XCTAssertEqual(slide.from, capture.timeIntervalSince(strip.movement.lowerBound) / 3.2, accuracy: 0.000001)
      XCTAssertEqual(slide.to, 0.5)
      XCTAssertEqual(slide.delay, 0)
      XCTAssertEqual(slide.duration, 1.2547995, accuracy: 0.000002)
      XCTAssertEqual(slide.end, strip.boundary(strip.count / 2))
      XCTAssertEqual(first.projectionStart, slide.end)
      XCTAssertEqual(first.projected.dropLast().last?.start, row.end)
      XCTAssertEqual(first.fixed.first?.start, state.displayUntil)
      XCTAssertLessThanOrEqual(first.clockCount, LukLyricsActivity.ContentState.islandTimerLimit)
      let retake = try XCTUnwrap(page(at: capture.addingTimeInterval(0.25)).slide)
      XCTAssertEqual(retake.end, slide.end)
      XCTAssertEqual(retake.from - slide.from, 0.25 / 3.2, accuracy: 0.000001)
      let tail = try XCTUnwrap(page(at: origin.addingTimeInterval(42.55)).slide)
      XCTAssertEqual(tail.end, strip.end)
      XCTAssertEqual(tail.to, 1)
      XCTAssertNil(page(at: capture, stale: true).slide)
      XCTAssertNil(page(at: capture, animated: false).slide)
      XCTAssertNil(page(at: slide.end.addingTimeInterval(-0.2)).slide)
      XCTAssertNil(page(at: strip.end).slide)
      let fifth = page(at: origin.addingTimeInterval(44.6))
      let fifthStrip = try XCTUnwrap(fifth.projected.last?.strip)
      XCTAssertEqual(fifth.projected.last?.scheduledRow, 8)
      let fifthSlide = try XCTUnwrap(fifth.slide)
      XCTAssertGreaterThan(fifthSlide.end, strip.end)
      XCTAssertEqual(fifthSlide.end, fifthStrip.boundary(Int(ceil(Double(fifthStrip.count) / 3))))
      print("3184 \(columns) 列，丁行从 \(slide.from) 平移至 \(slide.to)，余时 \(slide.duration)")
    }
  }

  @MainActor
  func testRecordedLateCaptureMovesPastExpiredTargetsWithoutMovingRowBoundaries() throws {
    // 3192 双开主屏的乙、居中补录的戊。后一次提交还是丙，取景已经跨了两行。
    let cases: [(Double, Double, Double, Int, Int)] = [
      (34.2, 34.28, 1.651, 5, 5),
      (37.6, 44.28, 820_576_721.765681 - (820_576_719.4047014 - 3.54 / 40), 6, 8),
    ]
    for (sample, start, elapsed, submitted, row) in cases {
      let state = try recordedState(at: sample, fullTrack: true, firstSampleAt: 30.4)
      XCTAssertEqual(state.islandMotion?.lineIndex, submitted)
      let date = recordingDate.addingTimeInterval(start + elapsed)
      for columns in 2...4 {
        func page(_ date: Date, stale: Bool = false, animated: Bool = true) -> LukIslandPage.PlaybackLayers {
          let parts = state.renderSegments(at: date, columns: columns, isStale: stale)
          return .init(state: state, segments: parts, at: date, isStale: stale, animated: animated)
        }
        let layers = page(date)
        let part = try XCTUnwrap(layers.projected.last)
        XCTAssertEqual(part.scheduledRow, row)
        XCTAssertNil(part.slide)
        let strip = try XCTUnwrap(part.strip)
        let movement = try XCTUnwrap(layers.slide)
        XCTAssertEqual(movement.to, 1)
        XCTAssertEqual(movement.end, strip.end)
        XCTAssertEqual(movement.duration, strip.end.timeIntervalSince(date), accuracy: 0.000001)
        XCTAssertEqual(movement.from, elapsed / (row == 5 ? 2.86 : 3.54), accuracy: 0.000001)
        XCTAssertEqual(layers.handoff, strip.end)
        XCTAssertEqual(layers.projected.dropLast().last?.start, part.end)
        XCTAssertEqual(layers.fixed.first?.start, state.displayUntil)
        XCTAssertLessThanOrEqual(layers.clockCount, LukLyricsActivity.ContentState.islandTimerLimit)
        let retake = try XCTUnwrap(page(date.addingTimeInterval(0.1)).slide)
        XCTAssertEqual(retake.end, strip.end)
        XCTAssertGreaterThan(retake.from, movement.from)
        XCTAssertNil(page(date, stale: true).slide)
        XCTAssertNil(page(date, animated: false).slide)
        XCTAssertNil(page(strip.end.addingTimeInterval(-0.7)).slide)
        print("3192 \(columns) 列，提交 \(submitted)，取景 \(row)，从 \(movement.from) 平移至尾字，余时 \(movement.duration)")
      }
    }
  }

  @MainActor
  func testRecordedResumeInterpolatesFromEchoAndKeepsClockFallback() throws {
    // 3192 单开主屏续播，三列取景已超过乙行中点。保留不执行过渡时的独立条带。
    let frozen = 0.0632867132867123
    let position = 34.28 + frozen * 2.86
    let origin = Date(timeIntervalSinceReferenceDate: 820_576_271.784268 - 2.86 / 44 - 34.28)
    let date = Date(timeIntervalSinceReferenceDate: 820_576_273.248524)
    var state = try recordedState(at: position, fullTrack: true, origin: origin, firstSampleAt: position)
    state.islandResumeFraction = frozen
    for columns in 2...4 {
      let parts = state.renderSegments(at: date, columns: columns, isStale: false)
      let layers = LukIslandPage.PlaybackLayers(state: state, segments: parts, at: date, isStale: false, animated: true)
      let bridge = try XCTUnwrap(layers.resume)
      let motion = try XCTUnwrap(layers.resumeSlide)
      XCTAssertEqual(motion.delay, 0)
      XCTAssertEqual(motion.from, frozen)
      XCTAssertEqual(motion.to, bridge.target)
      XCTAssertEqual(motion.end, bridge.bridge.end)
      XCTAssertEqual(motion.end, layers.handoff)
      XCTAssertEqual(motion.duration, motion.end.timeIntervalSince(date), accuracy: 0.000001)
      XCTAssertGreaterThan(bridge.bridge.movement.lowerBound, date)
      XCTAssertEqual(try resumedPosition(bridge, captured: date, at: date), frozen)
      XCTAssertEqual(try resumedPosition(bridge, captured: date, at: motion.end), motion.to)
      if columns == 3 {
        XCTAssertEqual(motion.end.timeIntervalSinceReferenceDate, 820_576_274.189268, accuracy: 0.000002)
      }
      for (stale, animated) in [(true, true), (false, false)] {
        let quiet = LukIslandPage.PlaybackLayers(state: state, segments: parts, at: date, isStale: stale, animated: animated)
        XCTAssertNil(quiet.resumeSlide)
      }
      print("3192 续播 \(columns) 列，平移 \(motion.from) → \(motion.to)，时长 \(motion.duration)，条带 \(bridge.bridge.count) 步")
    }
  }

  @MainActor
  func testRecordedQuitBoundsMeasuredLyricsAndRenewsWithoutClosingTheActivity() throws {
    // 3208 重开单开播放的第 3 至 10 票。按退出请求的整秒内偏移还原每次提交。
    let quit = Date(timeIntervalSinceReferenceDate: 900_000_000.886467)
    var updates = LukLyricsPublication()
    var state = try recordedState(at: 44.2, fullTrack: true, origin: quit.addingTimeInterval(-47.046094))
    let legacy = updates.nextDisplayDeadline(at: quit.addingTimeInterval(-1.871128), scheduled: true,
                                             playing: true, keepLyricsOnLock: true)
    XCTAssertEqual(legacy.timeIntervalSince(quit), 88.113533, accuracy: 0.000001)
    for offset in [-16.392422, -14.491788, -12.791411, -11.085511, -9.612429, -6.391102, -2.789303, -1.871128] {
      let now = quit.addingTimeInterval(offset)
      let until = updates.nextDisplayDeadline(at: now, scheduled: true, playing: true,
                                              keepLyricsOnLock: true, measured: true)
      XCTAssertGreaterThan(until.timeIntervalSince(now), 10)
      XCTAssertLessThanOrEqual(until.timeIntervalSince(now), 16)
      state.displayUntil = until
      updates.restore(state, staleDate: until)
    }
    let end = try XCTUnwrap(state.displayUntil)
    XCTAssertEqual(end.timeIntervalSince(quit), 13.113533, accuracy: 0.000001)
    let next = updates.nextDisplayDeadline(at: end.addingTimeInterval(-10), scheduled: true, playing: true,
                                           keepLyricsOnLock: true, measured: true)
    XCTAssertGreaterThan(next, end)
    for columns in [nil, 2, 3, 4] as [Int?] {
      let placeholder = columns == nil ? "打开播放器" : "♫"
      let first = state.renderSegments(at: quit, columns: columns, isStale: false)
      XCTAssertEqual(first.last?.start, end)
      XCTAssertEqual(first.last?.text, placeholder)
      for stale in [false, true] {
        XCTAssertEqual(state.renderSegments(at: end, columns: columns, isStale: stale).map(\.text), [placeholder])
        var renewed = state
        renewed.displayUntil = next
        XCTAssertNotEqual(renewed.renderSegments(at: end, columns: columns, isStale: stale).first?.text, placeholder)
      }
    }
    print("3208 退出请求到第十票显示截止，原值 88.113533 秒，回放 \(end.timeIntervalSince(quit)) 秒")
  }

  @MainActor
  func testRecordedDelayedFirstStripStaysVisibleWithoutInsertion() throws {
    let origin = recordingDate
    let date = origin.addingTimeInterval(34.68)
    var state = try recordedState(at: 34.2, fullTrack: true)
    state.displayUntil = origin.addingTimeInterval(50)
    for columns in 2...4 {
      let segments = state.renderSegments(at: date, columns: columns, isStale: false)
      let page = LukIslandPage.PlaybackLayers(state: state, segments: segments, at: date, isStale: false, animated: true)
      let slide = try XCTUnwrap(page.slide)
      let strip = try XCTUnwrap(page.projected.last?.strip)
      XCTAssertEqual(slide.from, 0.4 / 2.86, accuracy: 0.000001)
      XCTAssertGreaterThan(slide.duration, 0.8)
      XCTAssertEqual(try XCTUnwrap(page.remainingStart).timeIntervalSince(origin), 37.32, accuracy: 0.000001)
      XCTAssertEqual(page.remainingRows.last?.scheduledRow, 6)
      XCTAssertEqual(page.remainingRows.count + 1, page.projected.count)
      XCTAssertLessThanOrEqual(page.clockCount, 14)
      XCTAssertTrue(page.positions.isEmpty)
      XCTAssertLessThan(date, strip.end)
      var resumed = state
      resumed.islandResumeFraction = 0
      let layers = LukIslandPage.PlaybackLayers(state: resumed, segments: segments, at: date, isStale: false, animated: true)
      let resume = try XCTUnwrap(layers.resume)
      XCTAssertLessThan(resume.bridge.movement.lowerBound.timeIntervalSince(date), 0.24)
      let mounted = date.addingTimeInterval(0.33)
      let progress = try resumedPosition(resume, captured: date, at: mounted)
      XCTAssertGreaterThan(progress, 0)
      XCTAssertLessThanOrEqual(progress * Double(strip.count), 2.000001)
      XCTAssertEqual(layers.remainingStart, layers.projectionStart)
    }
  }

  @MainActor
  func testRecordedDistantRowsWarmUpWithoutChangingTheVisibleStep() throws {
    // 3136 双开居中续播补测。首份乙行与后来交付丙行、实际取景已到丁行的两份视图。
    let origin = Date(timeIntervalSinceReferenceDate: 820_513_709.818308 - 3.2 / 40 - 40.72)
    let first = Date(timeIntervalSinceReferenceDate: 820_513_704.433952)
    let late = Date(timeIntervalSinceReferenceDate: 820_513_711.85106)
    for columns in 2...4 {
      var intervals = [ClosedRange<Date>]()
      for (sample, capture) in [(34.28, first), (37.6, late)] {
        let state = try recordedState(at: sample, fullTrack: true, origin: origin, firstSampleAt: 34.28)
        let parts = state.renderSegments(at: capture, columns: columns, isStale: false)
        let page = LukIslandPage.PlaybackLayers(state: state, segments: parts, at: capture, isStale: false, animated: true)
        let row = try XCTUnwrap(page.projected.first { $0.scheduledRow == 7 })
        let strip = try XCTUnwrap(row.strip)
        intervals.append(strip.movement)
        let progress = strip.progress(at: capture)
        let span = strip.interval.upperBound.timeIntervalSince(progress.start)
        if sample == 34.28 {
          XCTAssertGreaterThan(progress.start, capture)
          XCTAssertLessThan(progress.start, strip.movement.lowerBound.addingTimeInterval(-4))
        } else {
          XCTAssertLessThan(progress.start, capture)
          XCTAssertEqual(page.projected.last?.scheduledRow, 7)
        }
        XCTAssertEqual(row.end, origin.addingTimeInterval(44.10))
        for index in 0...strip.count {
          let filled = strip.boundary(index).timeIntervalSince(progress.start) / span * Double(progress.steps)
          XCTAssertEqual(filled, Double(progress.steps - strip.count + index) - 0.5, accuracy: 0.00002)
        }
        let strips = page.projected.compactMap(\.strip)
        let running = strips.filter { $0.progress(at: capture).start <= capture }
        XCTAssertLessThanOrEqual(running.count, 3)
        XCTAssertGreaterThan(strips.count, running.count)
        print("3136 \(columns) 列，丁行取景 \(capture.timeIntervalSince(origin))，已启动 \(running.count) 条，丁行进度 \(progress.steps) 步")
      }
      XCTAssertEqual(intervals[0].lowerBound.timeIntervalSince(intervals[1].lowerBound), 0, accuracy: 0.000001)
      XCTAssertEqual(intervals[0].upperBound.timeIntervalSince(intervals[1].upperBound), 0, accuracy: 0.000001)
    }
  }

  @MainActor
  func testRecordedIslandClocksWarmUpBeforeUse() throws {
    // 3120 双开主屏，按三列进度起点减去半步还原每份视图的锚点。取景日志没有票号。
    let position = 34.28
    let captures = [(820_459_073.602402, 820_459_072.7544354, 7),
                    (820_459_073.710965, 820_459_072.7544354, 7),
                    (820_459_075.084395, 820_459_073.0261538, 16)]
    for (time, from, index) in captures {
      let capture = Date(timeIntervalSinceReferenceDate: time)
      let anchor = Date(timeIntervalSinceReferenceDate: from - 0.065 - position)
      var state = try recordedState(at: position, fullTrack: true, origin: anchor, firstSampleAt: position)
      state.displayUntil = Date(timeIntervalSinceReferenceDate: 820_459_162)
      state.islandResumeFraction = 0
      for columns in 2...4 {
        let segments = state.renderSegments(at: capture, columns: columns, isStale: false)
        for animated in [true, false] {
          let layers = LukIslandPage.PlaybackLayers(state: state, segments: segments, at: capture,
            isStale: false, animated: animated)
          XCTAssertEqual(layers.capturedAt, capture)
          XCTAssertEqual(layers.resume != nil, animated)
          var strips = layers.projected.compactMap(\.strip)
          if let resume = layers.resume {
            if columns == 3 { XCTAssertEqual(resume.capturedFraction, Double(index) / 22) }
            XCTAssertEqual(layers.handoff, resume.bridge.end)
            strips.append(resume.bridge)
          }
          var gates = [Date]()
          func add(_ parts: ArraySlice<LukIslandPage.Segment>, first: Date?) {
            guard !parts.isEmpty else { return }
            if let first { gates.append(first) }
            gates += parts.dropLast().compactMap(\.start)
          }
          add(layers.positions[...], first: layers.handoff)
          add(layers.projected, first: layers.projectionStart)
          add(layers.fixed, first: layers.fixedStart)
          XCTAssertEqual(gates.max(), state.displayUntil)
          XCTAssertEqual(Set(gates).count, gates.count)
          XCTAssertEqual(gates.count + strips.count, layers.clockCount)
          XCTAssertLessThanOrEqual(layers.clockCount, 34)
          for date in gates {
            let terminal = date == state.displayUntil
            let gate = LukIslandBoundary(date: date, capturedAt: capture, terminal: terminal)
            let range = try XCTUnwrap(gate.interval)
            let anchor = terminal ? capture : max(capture, date.addingTimeInterval(-4))
            XCTAssertEqual(range.lowerBound, anchor.addingTimeInterval(-0.25))
            XCTAssertEqual(date.timeIntervalSince(range.lowerBound), range.upperBound.timeIntervalSince(date),
                           accuracy: 0.000001)
          }
          for strip in strips {
            let progress = strip.progress(at: capture)
            XCTAssertLessThan(progress.start, max(capture, strip.interval.lowerBound.addingTimeInterval(-4)))
            let span = strip.interval.upperBound.timeIntervalSince(progress.start)
            for step in 0...strip.count {
              let elapsed = strip.boundary(step).timeIntervalSince(progress.start)
              let filled = elapsed / span * Double(progress.steps)
              XCTAssertEqual(filled, Double(progress.steps - strip.count + step) - 0.5, accuracy: 0.00002)
            }
          }
          if columns == 3 {
            print("3120 取景 \(time)，原第 \(index) 步，衔接 \(animated)，边界 \(gates.count)，条带 \(strips.count)")
          }
        }
      }
    }

    // 两列只剩甲行第 23 步和尾字时，仍可衔接到第 24 步。
    let late = Date(timeIntervalSinceReferenceDate: 820_459_193.66528)
    let tail = Date(timeIntervalSinceReferenceDate: 820_459_193.9282504)
    var state = try recordedState(at: 30.5, fullTrack: true, origin: tail.addingTimeInterval(-33.92), firstSampleAt: 30.5)
    state.islandResumeFraction = 0.498961424332344
    state.displayUntil = Date(timeIntervalSinceReferenceDate: 820_459_280)
    let parts = state.renderSegments(at: late, columns: 2, isStale: false)
    let page = LukIslandPage.PlaybackLayers(state: state, segments: parts, at: late, isStale: false, animated: true)
    let resumed = try XCTUnwrap(page.resume)
    XCTAssertEqual(resumed.capturedFraction, 23.0 / 24)
    XCTAssertEqual(resumed.target, 1)
    XCTAssertEqual(resumed.bridge.count, 4)
    XCTAssertEqual(resumed.bridge.end.timeIntervalSince(tail), 0, accuracy: 0.000001)
    XCTAssertEqual(page.positions.count, 1)
    let rows = page.projected.count + page.fixed.count
    XCTAssertEqual(rows + page.projected.compactMap(\.strip).count + 2, page.clockCount)
    XCTAssertLessThanOrEqual(page.clockCount, 34)

    // 3120 单开续播的最远条带在 32 秒后。避免从取景起就绘制 238 步宽的进度。
    let captured = Date(timeIntervalSinceReferenceDate: 820_458_920.39986)
    let end = Date(timeIntervalSinceReferenceDate: 820_458_924.1341447 + 32)
    let far = LukLyricsActivity.ContentState.IslandStrip(count: 24, movement: end.addingTimeInterval(-3.64)...end)
    let timing = far.progress(at: captured)
    XCTAssertGreaterThan(timing.start, captured)
    XCTAssertLessThan(timing.start, far.movement.lowerBound.addingTimeInterval(-4))
    XCTAssertEqual(timing.steps, 52)

    let short = LukLyricsActivity.ContentState.IslandStrip(count: 24,
      movement: recordingDate...recordingDate.addingTimeInterval(0.01))
    let padded = short.progress(at: recordingDate.addingTimeInterval(-60))
    XCTAssertEqual(padded.steps, 256)
    XCTAssertEqual(short.interval.upperBound.timeIntervalSince(padded.start) / Double(padded.steps),
                   0.01 / 24, accuracy: 0.000001)
    XCTAssertNil(LukIslandBoundary(date: recordingDate, capturedAt: recordingDate).interval)
  }

  @MainActor
  func testRecordedSwitcherUsesAbsoluteStartDatesThroughDelayedCapture() throws {
    typealias Segment = LukIslandPage.Segment
    let origin = Date(timeIntervalSinceReferenceDate: 820_395_681.0951859)
    let start = Date(timeIntervalSinceReferenceDate: 820_395_711.732614)
    let late = start.addingTimeInterval(14.145833)
    let expiry = Date(timeIntervalSinceReferenceDate: 820_395_801)
    let position = start.timeIntervalSince(origin)
    var first = try recordedState(at: position, fullTrack: true, origin: origin, firstSampleAt: position)
    first.islandResumeFraction = 0.5047477744807122
    first.displayUntil = expiry
    let last = start.addingTimeInterval(13.491276)
    var latest = try recordedState(at: last.timeIntervalSince(origin), fullTrack: true,
                                   origin: origin, firstSampleAt: position)
    latest.displayUntil = expiry
    let rows = fullRecording
    for columns in 2...4 {
      // 按绘制顺序展开实际起点。首格立即可见，之后每行只有一次交接。
      func archive(_ state: LukLyricsActivity.ContentState, at date: Date, stale: Bool) -> [(Date, Segment)] {
        let parts = state.renderSegments(at: date, columns: columns, isStale: stale)
        let layers = LukIslandPage.PlaybackLayers(state: state, segments: parts, at: date, isStale: stale, animated: false)
        var ordered: [(Date, Segment)] = []
        func append(_ parts: ArraySlice<Segment>, start: Date?) {
          for part in parts.reversed() {
            let when = part.start == parts.last?.start ? start : part.start
            if let previous = ordered.last { XCTAssertEqual(previous.1.end, when) }
            else { XCTAssertNil(when) }
            ordered.append((when ?? date, part))
          }
        }
        append(layers.positions[...], start: layers.handoff)
        append(layers.projected, start: layers.projectionStart)
        append(layers.fixed, start: layers.fixedStart)
        XCTAssertTrue(layers.fixed.allSatisfy { $0.strip == nil })
        XCTAssertGreaterThan(layers.fixed.count, 10)
        XCTAssertLessThanOrEqual(layers.projected.count, 9)
        XCTAssertEqual(layers.projected.count, layers.stripCount)
        let clocks = ordered.count - 1 + layers.projected.compactMap(\.strip).count
        XCTAssertEqual(clocks, layers.clockCount)
        XCTAssertLessThanOrEqual(clocks, 34)
        XCTAssertEqual(ordered.last?.0, expiry)
        XCTAssertEqual(ordered.last?.1.text, "♫")
        print("3112 \(columns) 列，取景延迟 \(date.timeIntervalSince(start))，投影 \(layers.projected.count)，固定 \(layers.fixed.count)，时钟 \(clocks)")
        return ordered
      }
      let initial = archive(first, at: start, stale: false)
      let delayed = archive(first, at: late, stale: true)
      let fresh = archive(latest, at: late, stale: false)
      for build in [delayed, fresh] {
        XCTAssertEqual(build.first?.1.scheduledRow, 8)
        if columns == 3 {
          let current = try XCTUnwrap(build.first?.1)
          XCTAssertEqual(try recordedPosition(current, shownAt: late, now: late), 2.0 / 20)
        }
      }
      for row in 4...8 {
        let begin = max(start, origin.addingTimeInterval(rows[row].0))
        let change = origin.addingTimeInterval(rows[row + 1].0)
        XCTAssertEqual(initial.first { $0.1.scheduledRow == row }?.0, begin)
        XCTAssertEqual(initial.first { $0.1.scheduledRow == row + 1 }?.0, change)
        let distance = Double(rows[row].1.count - columns)
        var samples: [Double] = []
        for tick in 0..<Int(change.timeIntervalSince(begin) * 100) {
          let now = begin.addingTimeInterval(Double(tick) / 100 + 0.0004)
          let part = try XCTUnwrap(initial.last { $0.0 <= now }?.1)
          XCTAssertEqual(part.scheduledRow, row)
          let x = try recordedPosition(part, shownAt: start, now: now)
          if now >= late {
            for build in [delayed, fresh] {
              let current = try XCTUnwrap(build.last { $0.0 <= now }?.1)
              XCTAssertEqual(current.scheduledRow, row)
              XCTAssertEqual(try recordedPosition(current, shownAt: late, now: now), x)
            }
          }
          samples.append(x * distance)
        }
        XCTAssertEqual(samples.last, distance)
        XCTAssertTrue(zip(samples, samples.dropFirst()).allSatisfy { $1 >= $0 && $1 - $0 <= 1 })
        XCTAssertTrue(zip(samples, samples.dropFirst(50)).allSatisfy { $1 > $0 })
      }
    }
  }

  @MainActor
  func testRecordedLateIslandPositionsFollowTheOriginalClock() throws {
    // 3072 的 149、201～204。以实测的运动终点还原时间原点，提交和取景分别回放。
    let home = Date(timeIntervalSinceReferenceDate: 820_339_534.2402745)
    let switcher = Date(timeIntervalSinceReferenceDate: 820_339_764.353113)
    let cases = [
      (home, 820_339_568.720244, 820_339_570.072786, 5, 11),
      (switcher, 820_339_798.730120, 820_339_800.307549, 5, 12),
      (switcher, 820_339_801.691477, 820_339_803.788416, 6, 13),
      (switcher, 820_339_804.931751, 820_339_807.078731, 7, 12),
      (switcher, 820_339_808.483389, 820_339_811.247442, 8, 14),
    ]
    for (origin, submitted, rendered, row, index) in cases {
      let resume = origin == home ? 820_339_568.720244 : 820_339_798.730120
      let date = Date(timeIntervalSinceReferenceDate: rendered)
      var state = try recordedState(at: submitted - origin.timeIntervalSinceReferenceDate, fullTrack: true,
                                    origin: origin, firstSampleAt: resume - origin.timeIntervalSinceReferenceDate)
      state.displayUntil = Date(timeIntervalSinceReferenceDate: floor(resume) + 90)
      XCTAssertEqual(state.islandMotion?.fraction, 0.5)
      for columns in 2...4 {
        let parts = state.renderSegments(at: date, columns: columns, isStale: false)
        let layers = LukIslandPage.projectedSegments(parts[...])
        let current = try XCTUnwrap(layers.last)
        let strip = try XCTUnwrap(current.strip)
        XCTAssertEqual(current.scheduledRow, row)
        XCTAssertNil(current.slide)
        let positions = LukIslandPage.foregroundPositions(in: layers, at: date, handoff: nil)
        let first = try XCTUnwrap(positions.last)
        let tail = try XCTUnwrap(positions.first)
        XCTAssertEqual(tail.start, strip.end)
        XCTAssertEqual(tail.end, current.end)
        XCTAssertEqual(tail.fraction, 1)
        XCTAssertEqual(layers.dropLast().last?.start, tail.end)
        XCTAssertEqual(layers.first?.start, state.displayUntil)
        XCTAssertEqual(layers.first?.text, "♫")
        let page = LukIslandPage.PlaybackLayers(state: state, segments: parts, at: date, isStale: false, animated: true)
        XCTAssertEqual(page.projected.last?.strip?.interval, strip.interval)
        XCTAssertTrue(page.positions.isEmpty)
        XCTAssertLessThanOrEqual(page.clockCount, 34)
        if columns == 3 {
          XCTAssertEqual(strip.count, row == 5 ? 22 : 20)
          XCTAssertEqual(first.fraction, Double(index) / Double(strip.count))
          print("3072 取景 \(rendered)，行 \(row)，起步 \(index)/\(strip.count)，剩余 \(positions.count) 个字位，计时 \(page.clockCount)")
        }
        for (later, earlier) in zip(positions, positions.dropFirst()) { XCTAssertEqual(earlier.end, later.start) }
        let end = try XCTUnwrap(current.end)
        for tick in 0...Int(end.timeIntervalSince(date) * 1000) {
          let now = date.addingTimeInterval(Double(tick) / 1000)
          let visible = try XCTUnwrap(positions.last { ($0.end ?? .distantPast) > now })
          let expected = try recordedPosition(current, shownAt: date, now: now)
          XCTAssertEqual(visible.fraction, expected)
          XCTAssertEqual(visible.scheduledRow, row)
        }
      }
    }

    // 三列整曲乙行的 23 个位置共用原条带。启用平移可跳过前半句，截止截断则保留条带。
    let state = try recordedState(at: 34.2, fullTrack: true)
    let date = recordingDate.addingTimeInterval(34.2)
    let parts = state.renderSegments(at: date, columns: 3, isStale: false)
    var layers = LukIslandPage.projectedSegments(parts[...])
    let slide = try XCTUnwrap(layers.last?.slide)
    let page = LukIslandPage.PlaybackLayers(state: state, segments: parts, at: date, isStale: false, animated: false)
    XCTAssertTrue(page.positions.isEmpty)
    XCTAssertEqual(page.projected.last?.strip?.count, 22)
    XCTAssertNil(page.projectionStart)
    let afterSlide = LukIslandPage.foregroundPositions(in: layers, at: date, handoff: slide.end)
    XCTAssertEqual(afterSlide.last?.start, slide.end)
    XCTAssertEqual(afterSlide.last?.fraction, slide.to)
    layers[layers.count - 1].end = slide.end
    XCTAssertTrue(LukIslandPage.foregroundPositions(in: layers, at: date, handoff: slide.end).isEmpty)
  }

  @MainActor
  func testRecordedResumeBridgesTheFrozenPositionAndKeepsAbsoluteRows() throws {
    // 3104 的六次首票。由三列取景的起止日期减去半格，还原提交时的媒体位置。
    let cases: [(Double, Double, Double, Double, Int, Int)] = [
      (30.536334, 0.487091988, 1.101144, 120.2978507, 15, 17),
      (34.284208, 0.0, 1.255459, 124.1458387, 9, 15),
      (30.408034, 0.477893175, 1.157949, 120.3588396, 15, 18),
      (34.182228, 0.0, 1.393135, 124.0306747, 9, 16),
      (30.363844, 0.458011869, 1.465862, 120.2208086, 16, 18),
      (34.485443, 0.038461538, 1.491794, 123.7418171, 13, 17),
    ]
    for (position, frozen, delay, expiry, captured, shown) in cases {
      let submitted = recordingDate.addingTimeInterval(position)
      let built = submitted.addingTimeInterval(delay)
      let row = position < 34.1 ? 4 : 5
      let change = recordingDate.addingTimeInterval(fullRecording[row + 1].0)
      var next = try recordedState(at: position, fullTrack: true, firstSampleAt: position)
      next.displayUntil = recordingDate.addingTimeInterval(expiry)
      let paused = LukLyricsActivity.ContentState(title: next.title, artist: next.artist, line: next.line,
        detail: next.detail, playing: false, islandMotion: .init(fraction: frozen, duration: 0, lineIndex: row),
        displayUntil: submitted.addingTimeInterval(20))
      var updates = LukLyricsPublication()
      updates.restore(paused, staleDate: paused.displayUntil)
      XCTAssertEqual(updates.resumingIsland(next, reported: .retired, at: submitted, force: false), next)
      XCTAssertEqual(updates.resumingIsland(next, reported: paused, at: submitted, force: true), next)
      XCTAssertEqual(updates.resumingIsland(next, reported: paused, at: submitted.addingTimeInterval(21), force: false), next)
      var seek = next
      seek.islandMotion = .init(fraction: 1, duration: 0.8, startFraction: 0.75, lineIndex: row)
      XCTAssertEqual(updates.resumingIsland(seek, reported: paused, at: submitted, force: false), seek)
      let resumed = updates.resumingIsland(next, reported: paused, at: submitted, force: false)
      XCTAssertEqual(resumed.islandResumeFraction, frozen)
      let duplicate = try XCTUnwrap(updates.request(paused, staleDate: paused.displayUntil, reported: paused,
        reportedDate: paused.displayUntil, now: submitted, force: true))
      XCTAssertEqual(updates.resumingIsland(next, reported: paused, at: submitted, force: false), resumed)
      let decoded = try JSONDecoder().decode(LukLyricsActivity.ContentState.self, from: JSONEncoder().encode(resumed))
      XCTAssertEqual(resumed, decoded)
      let ticket = try XCTUnwrap(updates.request(resumed, staleDate: change, reported: paused,
        reportedDate: paused.displayUntil, now: submitted, preferIslandClock: true))
      XCTAssertEqual(updates.resumingIsland(next, reported: paused, at: built, force: false), resumed)
      updates.finish(ticket)
      updates.finish(duplicate)
      XCTAssertEqual(updates.resumingIsland(next, reported: resumed, at: built, force: false), resumed)
      var laterMotion = next
      laterMotion.islandMotion = .init(fraction: 1, duration: 1.43, startFraction: 0.5, lineIndex: row)
      XCTAssertEqual(updates.resumingIsland(laterMotion, reported: resumed, at: built, force: false), laterMotion)
      XCTAssertTrue(resumed.matchesIslandRow(laterMotion))
      for width in 2...4 {
        let parts = decoded.renderSegments(at: built, columns: width, isStale: false)
        let layers = LukIslandPage.projectedSegments(parts[...])
        let resume = try XCTUnwrap(LukIslandPage.Resume(state: decoded, layers: layers, at: built))
        let strip = try XCTUnwrap(layers.last?.strip)
        XCTAssertEqual(resume.fraction, frozen)
        XCTAssertEqual(resume.target, resume.positions.last?.fraction)
        XCTAssertEqual(resume.bridge.end, resume.positions.last?.start)
        XCTAssertEqual(resume.bridge.count, strip.count)
        XCTAssertEqual(try resumedPosition(resume, captured: built, at: built), frozen)
        XCTAssertEqual(try resumedPosition(resume, captured: built, at: resume.bridge.end), resume.target)
        let retaken = try XCTUnwrap(LukIslandPage.Resume(state: decoded, layers: layers, at: built.addingTimeInterval(0.25)))
        XCTAssertEqual(retaken.fraction, frozen)
        for part in retaken.positions {
          let original = try XCTUnwrap(resume.positions.first { $0.start == part.start })
          XCTAssertEqual(original.end, part.end)
          XCTAssertEqual(original.fraction, part.fraction)
        }
        XCTAssertEqual(try XCTUnwrap(resume.positions.first?.end).timeIntervalSince(change), 0, accuracy: 0.000001)
        XCTAssertNil(LukIslandPage.Resume(state: next, layers: layers, at: built))
        let page = LukIslandPage.PlaybackLayers(state: decoded, segments: parts, at: built, isStale: false, animated: true)
        XCTAssertLessThanOrEqual(page.clockCount, 34)
        XCTAssertEqual(page.projected.filter { $0.scheduledRow == row + 1 }.count, 1)
        let following = try XCTUnwrap(page.projected.first { $0.scheduledRow == row + 1 })
        XCTAssertEqual(following.start, resume.positions.first?.end)
        XCTAssertNotNil(following.strip)
        if width == 3 {
          let count = Double(strip.count)
          XCTAssertEqual(resume.capturedFraction, Double(captured) / count)
          let mounted = strip.boundary(shown).addingTimeInterval(0.01)
          XCTAssertGreaterThan(mounted, built)
          let distance = row == 4 ? 333.0 : 282.0
          var last = distance * frozen
          // 首份视图从取景时开始推进，迟到也沿用同一日期。核对至换句前的每帧和原模拟上屏点。
          for frame in 0..<Int(change.timeIntervalSince(built) * 60) {
            let now = built.addingTimeInterval(Double(frame) / 60)
            let x = distance * (try resumedPosition(resume, captured: built, at: now))
            XCTAssertGreaterThanOrEqual(x, last)
            XCTAssertLessThan(x - last, 28)
            last = x
          }
          XCTAssertEqual(last, distance)
          let late = try resumedPosition(resume, captured: built, at: mounted)
          XCTAssertGreaterThanOrEqual(late, frozen)
          XCTAssertLessThanOrEqual(late, Double(shown) / count)
          print("3104 送样 \(position)，取景 \(captured)，原上屏点 \(shown) 时为 \(late)，时钟 \(page.clockCount)")
        }
        let later = decoded.renderSegments(at: change.addingTimeInterval(0.001), columns: width, isStale: false)
        XCTAssertEqual(later.first?.scheduledRow, row + 1)
        XCTAssertNil(LukIslandPage.Resume(state: decoded, layers: LukIslandPage.projectedSegments(later[...]), at: change))
      }
    }

    // 同一份排程在甲尾、乙首各重取一次，乙行共用整条进度，不因取景时间变化而换时钟。
    var archive = try recordedState(at: 30.536334, fullTrack: true, firstSampleAt: 30.536334)
    archive.displayUntil = recordingDate.addingTimeInterval(120.2978507)
    for time in [34.0688397, 34.2018018] {
      let date = recordingDate.addingTimeInterval(time)
      let parts = archive.renderSegments(at: date, columns: 3, isStale: false)
      let page = LukIslandPage.PlaybackLayers(state: archive, segments: parts, at: date, isStale: false, animated: true)
      let second = try XCTUnwrap(page.projected.last)
      XCTAssertEqual(second.scheduledRow, 5)
      XCTAssertEqual(second.strip?.count, 22)
      XCTAssertEqual(second.start?.timeIntervalSince(recordingDate) ?? 0, 34.10, accuracy: 0.000001)
      XCTAssertEqual(second.end?.timeIntervalSince(recordingDate) ?? 0, 37.32, accuracy: 0.000001)
      XCTAssertLessThanOrEqual(page.clockCount, 34)
      print("3104 重取 \(time)，乙行单条带，时钟 \(page.clockCount)")
    }
  }

  @MainActor
  func testRecordedProjectionKeepsTheLastStepUntilTheNextRow() throws {
    let state = try recordedState(at: 34.2, fullTrack: true)
    let expiry = try XCTUnwrap(state.displayUntil)
    let change = recordingDate.addingTimeInterval(40.54)
    for time in [34.2, 37.6, 39.884311, 40.4] {
      let built = recordingDate.addingTimeInterval(time)
      for stale in [false, true] {
        let parts = state.renderSegments(at: built, columns: 3, isStale: stale)
        let layers = LukIslandPage.projectedSegments(parts[...])
        XCTAssertEqual(layers.first?.text, "♫")
        XCTAssertEqual(layers.first?.start, expiry)
        XCTAssertEqual(layers.last?.start, parts.first?.start)
        for (later, earlier) in zip(layers, layers.dropFirst()) { XCTAssertEqual(earlier.end, later.start) }
        let row = layers.filter { $0.scheduledRow == 6 }
        XCTAssertEqual(row.count, 1)
        let current = try XCTUnwrap(row.first)
        XCTAssertEqual(current.end, change)
        XCTAssertEqual(layers.last { ($0.end ?? .distantFuture) > change }?.text, recordedRows[3].1)
        if time >= 40.36 {
          XCTAssertNil(current.strip)
          XCTAssertEqual(current.fraction, 1)
          continue
        }
        let strip = try XCTUnwrap(current.strip)
        XCTAssertEqual(strip.count, 20)
        XCTAssertEqual(strip.rows, 11)
        XCTAssertEqual(strip.interval.lowerBound.timeIntervalSince(recordingDate), 37.5715, accuracy: 0.000001)
        XCTAssertEqual(strip.interval.upperBound.timeIntervalSince(recordingDate), 40.4315, accuracy: 0.000001)
        for (offset, index) in [(-0.08, 19), (-0.001, 19), (0.001, 20), (0.179, 20)] {
          let date = strip.end.addingTimeInterval(offset)
          XCTAssertEqual(try recordedPosition(current, shownAt: built, now: date), Double(index) / 20)
          XCTAssertEqual(layers.last { ($0.end ?? .distantFuture) > date }?.scheduledRow, 6)
        }
      }
    }
  }

  func testRecordedSlideTravelsContinuouslyUntilTheAbsoluteHandoff() throws {
    for pause in [0.0, 8.0] {
      let origin = recordingDate.addingTimeInterval(pause)
      let first = try recordedState(at: 34.2, pausedFor: pause, fullTrack: true)
      let second = try recordedState(at: 35.8, pausedFor: pause, fullTrack: true)
      for width in 2...4 {
        func current(_ state: LukLyricsActivity.ContentState, _ time: Double, stale: Bool = false)
          throws -> LukLyricsActivity.ContentState.DisplaySegment {
          try XCTUnwrap(state.renderSegments(at: origin.addingTimeInterval(time), columns: width, isStale: stale).first)
        }
        let opening = try current(first, 34.2)
        let early = try XCTUnwrap(opening.slide)
        XCTAssertEqual(early.from, 0)
        XCTAssertEqual(early.delay, 0.08, accuracy: 0.000001)
        let late = try XCTUnwrap(current(first, 34.9).slide)
        XCTAssertEqual(late.end, early.end)
        XCTAssertEqual(late.from, 0.62 / 2.86, accuracy: 0.000001)
        XCTAssertNil(try current(first, 36.2).slide)
        XCTAssertNil(try current(first, 34.9, stale: true).slide)
        var quiet = first
        quiet.liveSamples = false
        XCTAssertNil(try current(quiet, 34.9).slide)
        let closing = try current(second, 35.8)
        let last = try XCTUnwrap(closing.slide)
        XCTAssertEqual(last.end, closing.end)
        XCTAssertEqual(last.to, 1)
        XCTAssertEqual(last.end.timeIntervalSince(origin), 37.14, accuracy: 0.000001)
        XCTAssertEqual(try current(second, 37.2).fraction, 1)
        XCTAssertEqual(try current(second, 37.32).text, recordedRows[2].1)
        XCTAssertNil(try current(second, 37.32).slide)
        for slide in [early, late, last] {
          XCTAssertLessThanOrEqual(slide.delay + slide.duration, 2)
          let travel = 275 * (slide.to - slide.from)
          XCTAssertEqual(travel / slide.duration, 275 / 2.86, accuracy: 0.0001)
          XCTAssertLessThan(travel / (60 * slide.duration), 2)
        }
        // 停送后，交回的第一格恰为平移终点。三列有 11 格，半句不能直接退到第 5 格。
        let after = early.end.addingTimeInterval(0.001)
        XCTAssertEqual(try recordedPosition(opening, shownAt: origin, now: after), early.to, accuracy: 0.000001)
        let split = min(early.end.timeIntervalSince(origin), 35.8)
        let previous = early.from + (early.to - early.from) * (split - 34.28) / early.duration
        XCTAssertEqual(last.from - previous, (35.8 - split) / 2.86, accuracy: 0.000001)
      }
    }
  }

  // 组件取景和系统真正替换旧画面不是同一时刻。把同一句的新旧备用条带在同一墙钟下对齐。
  private func checkDelayedIslandDelivery() throws {
    for pause in [0.0, 8.0] {
      let origin = recordingDate.addingTimeInterval(pause)
      let initial = pause == 0 ? 30.0 : 34.0
      let first = try recordedState(at: initial, pausedFor: pause, fullTrack: true)
      let start = origin.addingTimeInterval(initial)
      for sample in [34.4, 37.6, 41.0, 44.6] {
        let built = origin.addingTimeInterval(sample)
        let live = try recordedState(at: sample, pausedFor: pause, fullTrack: true)
        for width in 2...4 {
          let old = first.renderSegments(at: start, columns: width, isStale: false)
          let scheduled = try XCTUnwrap(old.last { ($0.start ?? .distantPast) <= built })
          let interval = try XCTUnwrap(scheduled.strip?.interval)
          for stale in [false, true] {
            let next = (stale ? first : live).renderSegments(at: built, columns: width, isStale: stale)
            XCTAssertEqual(next.first?.start, scheduled.start)
            XCTAssertEqual(next.first?.strip?.interval, interval)
            for delay in [0.36, 0.70] {
              let shown = built.addingTimeInterval(delay)
              for frame in 0...120 {
                let now = shown.addingTimeInterval(Double(frame) / 60)
                let previous = try XCTUnwrap(old.last { ($0.start ?? .distantPast) <= now })
                let replacement = try XCTUnwrap(next.last { ($0.start ?? .distantPast) <= now })
                XCTAssertEqual(replacement.text, previous.text)
                let expected = try recordedPosition(previous, shownAt: start, now: now)
                let actual = try recordedPosition(replacement, shownAt: shown, now: now)
                if abs(actual - expected) > 0.000001 {
                  XCTFail("取景 \(sample)，暂停 \(pause)，\(width) 列，过期 \(stale)，延迟 \(delay)，第 \(frame) 帧 \(expected) → \(actual)")
                  break
                }
              }
            }
          }
        }
      }
    }
  }
#endif

  private func checkRecordedMotion(fullTrack: Bool) throws {
    let rows = fullTrack ? fullRecording : recordedRows + [(48, "验收")]
    for pause in [0.0, 8.0] {
      let origin = recordingDate.addingTimeInterval(pause)
      let initial = pause == 0 ? 30.0 : 34.0
      let first = try recordedState(at: initial, pausedFor: pause, fullTrack: fullTrack)
      let live = try (171...186).map { try recordedState(at: Double($0) / 5, pausedFor: pause, fullTrack: fullTrack) }
      // 每一份都可能是系统最后一次取景。覆盖它一直留在屏幕上的情况。
      func render(_ state: LukLyricsActivity.ContentState, at date: Date, stale: Bool = false)
        throws -> [LukLyricsActivity.ContentState.DisplaySegment] {
        let parts = state.renderSegments(at: date, columns: 3, isStale: stale)
        let end = try XCTUnwrap(state.displayUntil)
        let label = "\(state.title)，取景 \(date.timeIntervalSince(recordingDate)) 秒，暂停 \(pause) 秒，过期 \(stale)"
        let expected = rows.filter {
          let boundary = origin.addingTimeInterval($0.0)
          return date < boundary && boundary < end
        }
        let changes = parts.dropFirst().filter { $0.fraction == 0 && $0.start != end }
        XCTAssertEqual(changes.map(\.text), expected.map { $0.1 }, label)
        XCTAssertEqual(changes.compactMap(\.start), expected.map { origin.addingTimeInterval($0.0) }, label)
        for (before, after) in zip(parts, parts.dropFirst()) { XCTAssertEqual(before.end, after.start, label) }
        XCTAssertEqual(parts.last?.start, end, label)
        XCTAssertEqual(parts.last?.text, "♫", label)
#if LUK_G12_FIX
        let strips = parts.filter { $0.strip != nil }.count
        XCTAssertLessThanOrEqual(parts.count + 2 * strips, 50, label) // 另有歌名和截止占位。
#else
        XCTAssertLessThanOrEqual(parts.count, 50, label)
#endif
        return parts
      }
      for mode in ["首份", "连续", "迟到"] {
        let label = "\(first.title)，\(mode)，暂停 \(pause) 秒"
        var built = origin.addingTimeInterval(initial)
        var archive = try render(first, at: built)
        // 每 10 毫秒取一帧。乙行中途重取旧甲行，恢复送样后仍可能只显示最后一份视图。
        let lastRow = fullTrack ? 4 : 1
        for row in 1...lastRow {
          let (time, text) = recordedRows[row]
          let next = row < 4 ? recordedRows[row + 1] : (48.0, "第48秒滚动方向和持续时间检查")
          let count = Int(((next.0 - time) * 100).rounded())
          var positions = [Double]()
          for frame in 0...count {
            let date = origin.addingTimeInterval(frame == count ? next.0 : time + Double(frame) / 100)
            if row == 1, mode == "迟到", frame == 160 {
              built = date
              archive = try render(first, at: date, stale: true)
            } else if row == 1, frame % 20 == 10, mode == "连续" || (mode == "迟到" && frame >= 210) {
              built = date
              archive = try render(live[frame / 20], at: date)
            }
            let shown = try XCTUnwrap(archive.last { ($0.start ?? .distantPast) <= date && date < ($0.end ?? .distantFuture) })
            if frame == count {
              XCTAssertEqual(shown.text, next.1, label)
              break
            }
            guard shown.text == text else {
              XCTFail("\(label)，\(text) 第 \(frame) 帧显示 \(shown.text)")
              break
            }
            positions.append(try recordedPosition(shown, shownAt: built, now: date))
          }
          guard positions.count == count else { continue }
          let distance = Double(text.count - 3)
          let deltas = zip(positions, positions.dropFirst()).map { ($1 - $0) * distance }
          let windows = (18...(count - 68)).map { (positions[$0 + 50] - positions[$0]) * distance }
          let context = "\(label)，\(text)"
          XCTAssertEqual(positions.first, 0, context)
          XCTAssertEqual(positions[18], 0, accuracy: 0.000001, context)
          XCTAssertEqual(positions.last, 1, context)
          let maxStep = 1 + distance / Double(count - 36)
          if let index = deltas.firstIndex(where: { $0 < -0.000001 || $0 > maxStep }) {
            XCTFail("\(context)，第 \(index + 1) 帧位移 \(deltas[index]) 字")
          }
          if let index = windows.firstIndex(where: { $0 <= 0.5 / 9.5 }) {
            XCTFail("\(context)，第 \(index + 18) 帧起半秒只移动 \(windows[index]) 字")
          }
        }
      }
    }
  }

  func testLiveIslandKeepsTheLastIncludedRowCompleteAndResumesTheFullSchedule() throws {
    let text = "一二三四五六七八九十"
    let date = Date(timeIntervalSinceReferenceDate: 900_000_000)
    let rows = (0..<50).map { LukLyricsSchedule.Line(time: Double($0) * 8, text: text) }
    var plan = LukLyricsSchedule(anchorDate: date, anchorPosition: 7, speed: 1, offset: 0,
      duration: 400, initialLine: text, title: "测试", artist: "", lines: rows)
    plan.firstLineIndex = 0
    var first = LukLyricsActivity.ContentState(title: "测试", artist: "", line: text, detail: "", playing: true,
      islandMotion: .init(fraction: 1, duration: 1.91, startFraction: 0.75, lineIndex: 0),
      displayUntil: date.addingTimeInterval(80))
    first.islandInterval = 0...8
    first.lyricSchedule = try XCTUnwrap(plan.compressedData(for: first))
    for columns in [nil, 2, 3, 4] as [Int?] {
      first.liveSamples = nil
      let full = first.displaySegments(at: date, columns: columns)
      XCTAssertEqual(first.renderSegments(at: date, columns: columns, isStale: false).count, full.count)
      first.liveSamples = true
      let parts = first.renderSegments(at: date, columns: columns, isStale: false)
#if LUK_G12_FIX
      // 截止位于最后一行中途，之前每次同文重唱都应换行且上一行走完。
      for second in stride(from: 1, through: 73, by: 8) {
        let boundary = date.addingTimeInterval(Double(second))
        let next = try XCTUnwrap(parts.first { $0.start == boundary })
        XCTAssertEqual(next.text, text)
        XCTAssertEqual(next.fraction, 0)
        if columns != nil, second > 1 {
          XCTAssertEqual(parts.first { $0.end == boundary }?.fraction, 1)
        }
      }
#else
      XCTAssertLessThan(parts.count, full.count)
#endif
      XCTAssertEqual(parts.last?.start, first.displayUntil)
      XCTAssertTrue(parts.contains { $0.start == date.addingTimeInterval(1) && $0.text == text })
      if columns != nil {
#if !LUK_G12_FIX
        XCTAssertEqual(parts.dropLast().last?.fraction, 1)
#endif
        XCTAssertEqual(parts.first { $0.start == date.addingTimeInterval(1) }?.fraction, 0)
      }
      let stale = first.renderSegments(at: date, columns: columns, isStale: true)
#if LUK_G12_FIX
      XCTAssertTrue(stale.contains { $0.start == date.addingTimeInterval(73) && $0.text == text })
      first.liveSamples = false
      let quiet = first.renderSegments(at: date, columns: columns, isStale: false)
      XCTAssertEqual(quiet.map(\.start), parts.map(\.start))
#else
      XCTAssertEqual(stale.count, full.count)
      first.liveSamples = false
      XCTAssertEqual(first.renderSegments(at: date, columns: columns, isStale: false).count, full.count)
#endif
    }
  }

  func testIslandOpeningCoalescesWithMotionAndPauseKeepsTheSameReadingPosition() throws {
    let text = "一二三四五六七八九十"
    let rows: [[String: Any]] = [["time": 0.0, "text": text], ["time": 1.6, "text": text]]
    let date = Date(timeIntervalSinceReferenceDate: 900_000_000)
    var timeline = LukLyricsTimeline()
    func sample(_ time: Double, speed: Double = 1) throws -> LukLyricsActivity.IslandMotion {
      let now = 100 + time
      let packet: [String: Any] = ["key": "同曲", "revision": timeline.revision + 1, "speed": speed,
        "position": time, "duration": 9.6, "measuredLyrics": true, "lines": rows]
      XCTAssertTrue(timeline.update(packet, now: now))
      let row = timeline.activityDisplay(at: now)
      var state = LukLyricsActivity.ContentState(title: "", artist: "", line: text, detail: "", playing: speed > 0,
        islandMotion: timeline.islandMotion(for: row, at: now))
      if speed > 0 {
        let plan = try XCTUnwrap(timeline.activitySchedule(at: now, date: date.addingTimeInterval(time)))
        state.lyricSchedule = try XCTUnwrap(plan.compressedData(for: state))
      }
      state.attachIslandInterval(from: timeline)
      return try XCTUnwrap(state.islandMotion)
    }
    let opening = try sample(0.02)
    XCTAssertGreaterThan(opening.duration, 0)
    XCTAssertEqual(try sample(0.22), opening)
    _ = try sample(1.2)
    let frozen = try sample(1.2, speed: 0)
    XCTAssertEqual(frozen.duration, 0)
    XCTAssertEqual(frozen.fraction, 0.8125, accuracy: 0.000001)
    XCTAssertEqual(try sample(0.4, speed: 0).fraction, 0.1875, accuracy: 0.000001)
    _ = try sample(2.8, speed: 2)
    XCTAssertEqual(try sample(2.8, speed: 0).fraction, (1.2 - 0.36) / 7.28, accuracy: 0.000001)
  }

  func testIslandFallbackDoesNotOutrunSameTextOnResuming() throws {
    let date = Date(timeIntervalSinceReferenceDate: 900_000_000)
    let text = "一二三四五六七八九十"
    let rows = [0.0, 8.0].map { LukLyricsSchedule.Line(time: $0, text: text) }
    var plan = LukLyricsSchedule(anchorDate: date, anchorPosition: 3.4, speed: 1, offset: 0,
      duration: 16, initialLine: text, title: "", artist: "", lines: rows)
    plan.firstLineIndex = 0
    var state = LukLyricsActivity.ContentState(title: "", artist: "", line: text, detail: "", playing: true,
      islandMotion: .init(fraction: 0.6, duration: 1.678, startFraction: 0.4, lineIndex: 0))
    state.lyricSchedule = try XCTUnwrap(plan.compressedData(for: state))
    state.islandInterval = 0...8
    for columns in 2...4 {
      let parts = state.displaySegments(at: date, columns: columns)
      func visible(at position: Double) throws -> Double {
        let target = date.addingTimeInterval(position - 3.4)
        let shown = parts.first { ($0.start ?? .distantPast) <= target && target < ($0.end ?? .distantFuture) }
        return try XCTUnwrap(shown?.fraction)
      }
      XCTAssertLessThanOrEqual(try visible(at: 7.4), (7.4 - 0.18) / 7.64)
      XCTAssertEqual(try visible(at: 7.9), 1)
      XCTAssertEqual(try visible(at: 8.05), 0)
      XCTAssertLessThanOrEqual(try visible(at: 9.16), (1.16 - 0.18) / 7.64)
      XCTAssertLessThanOrEqual(try visible(at: 15.4), (7.4 - 0.18) / 7.64)
      XCTAssertEqual(try visible(at: 15.9), 1)
    }
  }

  func testLateIslandEntryStartsAtTheRowClockAndFinishesBeforeTheNextLine() throws {
    let date = Date(timeIntervalSinceReferenceDate: 900_000_000)
    let text = "一二三四五六七八九十"
    var timeline = LukLyricsTimeline()
    XCTAssertTrue(timeline.update(["key": "同曲", "revision": 1, "measuredLyrics": true, "speed": 1.0,
      "position": 3.4, "duration": 16.0, "lines": [["time": 0.0, "text": text], ["time": 8.0, "text": text]]],
      now: 100))
    let motion = try XCTUnwrap(timeline.islandMotion(for: timeline.activityDisplay(at: 100), at: 100))
    let plan = try XCTUnwrap(timeline.activitySchedule(at: 100, date: date))
    var state = LukLyricsActivity.ContentState(title: "", artist: "", line: text, detail: "",
      playing: true, islandMotion: motion)
    state.lyricSchedule = try XCTUnwrap(plan.compressedData(for: state))
    func entry(_ time: Double, stale: Bool = false) -> LukLyricsActivity.IslandMotion? {
      state.displaySegments(at: date.addingTimeInterval(time - 3.4), columns: 4, isStale: stale).first?.presentation
    }
    XCTAssertNil(entry(4))
    state.attachIslandInterval(from: timeline)
    let late = try XCTUnwrap(entry(4))
    XCTAssertEqual(try XCTUnwrap(late.startFraction), 0.5, accuracy: 0.000001)
    XCTAssertEqual(late.duration, 2, accuracy: 0.000001)
    XCTAssertEqual(late.fraction, 0.5 + 2 / 7.64, accuracy: 0.000001)
    let tail = try XCTUnwrap(entry(7))
    XCTAssertEqual(tail.fraction, 1)
    XCTAssertEqual(tail.duration, 0.82, accuracy: 0.000001)
    XCTAssertEqual(entry(7.9)?.duration, 0)
    XCTAssertNil(entry(4, stale: true))
    XCTAssertNil(entry(8.1))
    state.playing = false
    XCTAssertNil(entry(4))
    state.playing = true
    state.lyricSchedule = Data([0, 1, 2])
    XCTAssertNil(entry(4))
  }

  func testLateIslandEntryUsesWordTimeSpeedAndOffsetWithoutShorteningTheSchedule() throws {
    let date = Date(timeIntervalSinceReferenceDate: 900_000_000)
    let text = "一二三四五六七八九十"
    let words: [[String: Any]] = [["word": "一", "start": 1.0, "duration": 0.6],
                                  ["word": "十", "start": 7.0, "duration": 0.5]]
    let rows: [[String: Any]] = [["time": 0.0, "text": text, "words": words], ["time": 12.0, "text": "尾句"]]
    var timeline = LukLyricsTimeline()
    XCTAssertTrue(timeline.update(["key": "双速", "revision": 1, "speed": 2.0, "offset": 0.5,
      "position": 1.5, "duration": 16.0, "measuredLyrics": true, "lines": rows], now: 100))
    let motion = try XCTUnwrap(timeline.islandMotion(for: timeline.activityDisplay(at: 100), at: 100))
    let plan = try XCTUnwrap(timeline.activitySchedule(at: 100, date: date))
    var state = LukLyricsActivity.ContentState(title: "", artist: "", line: text, detail: "",
      playing: true, islandMotion: motion)
    let data = try XCTUnwrap(plan.compressedData(for: state))
    state.lyricSchedule = data
    state.attachIslandInterval(from: timeline)
    let decoded = try JSONDecoder().decode(LukLyricsActivity.ContentState.self, from: JSONEncoder().encode(state))
    XCTAssertEqual(decoded.islandInterval, 1.0...7.0)
    for width in 2...4 {
      let parts = decoded.displaySegments(at: date.addingTimeInterval(1), columns: width)
      let late = try XCTUnwrap(parts.first?.presentation)
      XCTAssertEqual(try XCTUnwrap(late.startFraction), 0.5, accuracy: 0.000001)
      XCTAssertEqual(late.fraction, 1)
      XCTAssertEqual(late.duration, 1.32, accuracy: 0.000001)
      let gap = decoded.displaySegments(at: date.addingTimeInterval(3), columns: width)
      XCTAssertEqual(gap.first?.presentation?.duration, 0)
      let stale = decoded.displaySegments(at: date.addingTimeInterval(3), columns: width, isStale: true)
      XCTAssertEqual(stale.first?.fraction, 1)
    }
    state.islandInterval = nil
    let remaining = 3700 - (try JSONEncoder().encode(state).count)
    state.detail = String(repeating: "x", count: remaining)
    XCTAssertTrue(LukLyricsSchedule.fits(data, in: state))
    state.attachIslandInterval(from: timeline)
    XCTAssertNil(state.islandInterval)
    state.attachIslandInterval(from: timeline, at: 100)
    XCTAssertNil(state.islandInterval)
    XCTAssertNil(state.liveSamples)
    XCTAssertEqual(state.lyricSchedule, data)
    XCTAssertTrue(LukLyricsSchedule.fits(data, in: state))
  }

#if LUK_G12_FIX
  // 只挂载一次。既检查同一行内的位移，也检查尾字之后的两次换句。
  @MainActor
  func testRecordedIslandAdvancesInOneMountedPage() async throws {
    let start = Date.now.addingTimeInterval(0.5)
    let text = recordedRows[1].1
    let plan = LukLyricsSchedule(anchorDate: start, anchorPosition: 34.1, speed: 1, offset: 0,
      duration: 48, initialLine: text, title: "验收", artist: "",
      lines: [.init(time: 34.10, text: text), .init(time: 37.32, text: "丙"), .init(time: 40.54, text: "丁丁")])
    var state = LukLyricsActivity.ContentState(title: "验收", artist: "", line: text, detail: "",
      playing: true, islandMotion: .init(fraction: 0.5, duration: 1.43, startFraction: 0, lineIndex: 1),
      displayUntil: start.addingTimeInterval(20))
    state.lyricSchedule = try XCTUnwrap(plan.compressedData(for: state))
    state.islandInterval = 34.10...37.32
    state.liveSamples = true
    try await checkMountedPage(LukIslandPage(state: state, sizeClass: .minimal), start: start, width: 36,
                               samples: [0.45, 1.55, 2.9, 3.9, 7.1]) { elapsed in
      elapsed < 3.22 ? 43...70 : (elapsed < 6.44 ? 12...21 : 29...40)
    }
  }

  // 让 218 秒原样本只挂载首份视图，跨过 2976 主屏长停所涉及的甲、乙、丙。
  @MainActor
  func testRecordedFullTrackMovesThroughRowsInOneMountedPage() async throws {
    let start = Date.now.addingTimeInterval(2)
    let state = try recordedState(at: 30, fullTrack: true, origin: start.addingTimeInterval(-30))
    let parts = state.renderSegments(at: start, columns: 4, isStale: false)
    let strips = parts.compactMap(\.strip)
    XCTAssertGreaterThanOrEqual(strips.count, 5)
    let layers = LukIslandPage.projectedSegments(parts[...])
    print("整曲首份 \(parts.count) 段，投影 \(layers.count) 层，选格进度 \(strips.count)")
    try await checkMountedPage(LukIslandPage(state: state, sizeClass: .compact), start: start, width: 46,
                               samples: [1.1, 1.55, 2, 2.45, 2.9, 3.35, 3.8, 4.25, 4.7, 5.15,
                                         5.6, 6.05, 6.5, 6.95, 7.4, 7.85, 8.3, 8.75, 9.2]) { _ in 45...90 }
  }

  // 3048 的六个长停都与播放前的静态位置相符。先把暂停画面真正画出来，
  // 再在原宿主内替换成整曲排程，逐次比较亮点，不能一直沿用暂停位置。
  @MainActor
  func testRecordedMinimalPageReplacesPausedPositionOnPlayback() async throws {
    let cases = [
      (30.8, 0.539, 4, 0.0), (34.82, 0.188, 5, 0.0),
      (34.4799695, 0.040209790209790826, 5, 1.352542),
      (34.377007, 0.03181818181818211, 5, 1.577429),
    ]
    for (position, fraction, row, delay) in cases {
      let start = Date.now.addingTimeInterval(delay == 0 ? 1 : 0)
      let state = try recordedState(at: position, fullTrack: true, origin: start.addingTimeInterval(-position - delay),
                                    firstSampleAt: delay == 0 ? nil : position)
      var paused = state
      paused.playing = false
      paused.lyricSchedule = nil
      paused.islandInterval = nil
      paused.liveSamples = nil
      paused.islandMotion = .init(fraction: fraction, duration: 0, startFraction: fraction, lineIndex: row)
      XCTAssertEqual(state.islandMotion?.lineIndex, row)
      let parts = state.renderSegments(at: start, columns: 3, isStale: false)
      XCTAssertGreaterThanOrEqual(parts.compactMap(\.strip).count, 5)
      if delay > 0 {
        XCTAssertEqual(parts.first?.scheduledRow, row)
        XCTAssertNil(parts.first?.slide)
      }
      try await checkMountedPage(LukIslandPage(state: state, sizeClass: .minimal), start: start, width: 36,
                                 paused: LukIslandPage(state: paused, sizeClass: .minimal),
                                 samples: delay == 0 ? [0.8, 1.5, 2.2, 3.6, 4.3, 5.2, 6.9, 8.2]
                                                     : [0.1, 0.65, 1.6, 2.4]) { _ in 32...70 }
    }
  }

  @MainActor
  func testRecordedPartialAndLateResumesReplaceThePausedPage() async throws {
    // 3112 双开主屏和切换器续播，分别从第 4、15 步开始取景。只挂载一次完整排程。
    for (position, lag, index) in [(34.2204908, 0.690425, 4), (34.3008759, 2.000901, 15)] {
      let start = Date.now
      let origin = start.addingTimeInterval(-position - lag)
      let submitted = origin.addingTimeInterval(position)
      var next = try recordedState(at: position, fullTrack: true, origin: origin, firstSampleAt: position)
      next.displayUntil = origin.addingTimeInterval(124.18)
      let paused = LukLyricsActivity.ContentState(title: next.title, artist: next.artist, line: next.line,
        detail: next.detail, playing: false, islandMotion: .init(fraction: 0, duration: 0, lineIndex: 5),
        displayUntil: start.addingTimeInterval(12))
      var renewed = paused
      renewed.displayUntil = start.addingTimeInterval(22)
      var updates = LukLyricsPublication()
      updates.restore(renewed, staleDate: renewed.displayUntil)
      let state = updates.resumingIsland(next, reported: paused, at: submitted, force: false)
      let segments = state.renderSegments(at: start, columns: 3, isStale: false)
      let layers = LukIslandPage.PlaybackLayers(state: state, segments: segments, at: start, isStale: false, animated: true)
      XCTAssertEqual(try XCTUnwrap(layers.resume).capturedFraction, Double(index) / 22)
      print("3112 续播延迟 \(lag) 秒，首位 \(index)/22，衔接 \(layers.resume?.duration ?? 0) 秒")
      try await checkMountedPage(LukIslandPage(state: state, sizeClass: .minimal), start: start, width: 36,
        paused: LukIslandPage(state: paused, sizeClass: .minimal),
        samples: [0.30, 0.95, 1.75, 2.50, 3.4, 4.4]) { _ in 32...70 }
    }
  }

  @MainActor
  func testRecordedLatePageShowsEachRowWithoutInsertionAnimation() async throws {
    // 3120 续播在乙行第 16 步停了 20 秒，单开时还曾从丙跳到戊。先用单独直绘的字形作对照。
    typealias Layout = LukIslandPage.PlaybackLayers
    let sample = try recordedState(at: 34.28, fullTrack: true, firstSampleAt: 34.28)
    let page = LukIslandPage(state: sample, sizeClass: .minimal)
    let position = 34.28 + (820_459_075.084395 - (820_459_073.0261538 - 0.065))
    func count(_ row: Int) -> Int { row == 5 ? 10 : 20 }
    func view(_ page: LukIslandPage, _ layers: Layout) -> some View {
      page.playbackLayers(layers, viewport: 32)
        .foregroundStyle(.white)
        .frame(width: 32, height: 13)
        .clipped().background(Color.black).ignoresSafeArea()
        .transaction { transaction in
          transaction.animation = nil
          transaction.disablesAnimations = true
        }
    }
    func reference(row: Int, step: Int) -> Layout {
      let fraction = Double(step) / Double(count(row))
      let part = LukIslandPage.Segment(text: fullRecording[row].1, start: recordingDate, end: nil, fraction: fraction)
      return Layout(state: sample, segments: [part], at: recordingDate, isStale: false, animated: false)
    }
    let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
    let window = UIWindow(windowScene: scene)
    defer { window.isHidden = true }
    let container = UIViewController()
    window.rootViewController = container
    window.isHidden = false
    let host = UIHostingController(rootView: view(page, reference(row: 5, step: 0)))
    host.safeAreaRegions = []
    let bounds = CGRect(x: 0, y: 0, width: 32, height: 13)
    container.addChild(host)
    host.view.frame = bounds.offsetBy(dx: 60, dy: 100)
    host.view.backgroundColor = .black
    container.view.addSubview(host.view)
    host.didMove(toParent: container)
    let format = UIGraphicsImageRendererFormat()
    format.scale = 3
    let renderer = UIGraphicsImageRenderer(bounds: bounds, format: format)
    let gray = try XCTUnwrap(CGContext(data: nil, width: 96, height: 39, bitsPerComponent: 8,
      bytesPerRow: 96, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue))
    let pixels = try XCTUnwrap(gray.data).assumingMemoryBound(to: UInt8.self)
    func capture(afterUpdates: Bool = true) throws -> Set<Int> {
      let image = renderer.image { _ in
        XCTAssertTrue(host.view.drawHierarchy(in: bounds, afterScreenUpdates: afterUpdates))
      }
      gray.draw(try XCTUnwrap(image.cgImage), in: CGRect(x: 0, y: 0, width: 96, height: 39))
      return Set((0..<(96 * 39)).filter { pixels[$0] > 127 })
    }
    var templates: [(row: Int, step: Int, ink: Set<Int>)] = []
    for row in 5...8 {
      for step in 0...count(row) {
        host.rootView = view(page, reference(row: row, step: step))
        host.view.layoutIfNeeded()
        let ink = try capture()
        XCTAssertGreaterThan(ink.count, 120)
        templates.append((row, step, ink))
      }
    }

    // 乙行只剩约 0.917 秒，首次抓图曾耗时 1.128 秒。先在同一页等待起步时取零位，
    // 给布局和首张截图各留出时间，第二张仍在原速衔接中取样。
    let built = Date.now.addingTimeInterval(3.6)
    let origin = built.addingTimeInterval(-position)
    var playing = try recordedState(at: 34.28, fullTrack: true, origin: origin, firstSampleAt: 34.28)
    playing.islandResumeFraction = 0
    let parts = playing.renderSegments(at: built, columns: 3, isStale: false)
    let layers = Layout(state: playing, segments: parts, at: built, isStale: false, animated: true)
    XCTAssertEqual(layers.resume?.capturedFraction, 16.0 / 22)
    XCTAssertEqual(layers.resume?.bridge.count, count(5))
    XCTAssertEqual(layers.positions.last?.fraction, 1)
    host.rootView = view(LukIslandPage(state: playing, sizeClass: .minimal), layers)
    host.view.layoutIfNeeded()
    // 只交付一次。先采完实速画面，再逐帧比对，避免比对耗时改变采样位置。
    var frames: [(row: Int, before: Double, after: Double, ink: Set<Int>)] = []
    let samples = [(5, -1.6), (5, 0.54), (6, 1.62), (6, 2.53), (6, 3.53),
                   (7, 4.88), (7, 5.96), (7, 7.02), (8, 8.52), (8, 9.63), (8, 10.78)]
    for (row, time) in samples {
      let wait = max(1.0 / 60, built.addingTimeInterval(time).timeIntervalSinceNow)
      try await Task.sleep(nanoseconds: UInt64(wait * 1_000_000_000))
      let before = Date.now.timeIntervalSince(built)
      // 模板每次都换视图，需要等布局完成。实速阶段只读已显示画面，避免同步
      // 重绘整份排程占用主线程近一秒，挤掉两次取样之间的正常刷新。
      let ink = try capture(afterUpdates: false)
      frames.append((row, before, Date.now.timeIntervalSince(built), ink))
    }
    for (index, frame) in frames.enumerated() {
      var best = (row: -1, step: -1, score: 0.0)
      // 投影和直绘的取整可差一个物理像素。所有行、所有字位使用同一份匹配范围。
      for offset in [-97, -96, -95, -1, 0, 1, 95, 96, 97] {
        let ink = Set(frame.ink.map { $0 + offset })
        for template in templates {
          let common = ink.intersection(template.ink).count
          let score = Double(2 * common) / Double(ink.count + template.ink.count)
          if score > best.score { best = (template.row, template.step, score) }
        }
      }
      let row = frame.row
      let start = row == 5 ? 0.23 : fullRecording[row].0 + 0.18 - position
      let span = fullRecording[row + 1].0 - 0.18 - position - start
      let steps = count(row)
      func expected(_ elapsed: Double) -> Int {
        min(steps, max(0, Int(floor((elapsed - start) / span * Double(steps)))))
      }
      let range = expected(frame.before - 0.22)...expected(frame.after + 0.08)
      let report = String(format: "3120 实速 %.3f～%.3f 秒，预期 %d 行 %@，实际 %d 行 %d 步，字形 %.3f",
        frame.before, frame.after, row, String(describing: range), best.row, best.step, best.score)
      print(report)
      XCTAssertGreaterThan(best.score, 0.60, report)
      XCTAssertEqual(best.row, row, report)
      XCTAssertTrue(range.contains(best.step), report)
      if index == 0 { XCTAssertEqual(best.step, 0, report) }
      if index == 1 { XCTAssertGreaterThan(best.step, 0, report) }
    }
  }

  @MainActor
  private func checkMountedPage(_ page: LukIslandPage, start: Date, width: Int, paused: LukIslandPage? = nil,
                                samples: [Double], expectedWidth: (Double) -> ClosedRange<Int>) async throws {
    let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
    let window = UIWindow(windowScene: scene)
    defer { window.isHidden = true }
    // 上边缘的独立标尺随宿主换页。只从标尺判断首个播放画面能否取样，不看歌词。
    func mounted(_ content: LukIslandPage) -> some View {
      content.foregroundStyle(.white).background(Color.black)
        .overlay(alignment: .top) {
          if paused != nil {
            Color.white.frame(width: 2, height: 3)
              .offset(x: content.state.playing ? 10 : -10)
              .animation(.linear(duration: 0.2), value: content.state.playing)
          }
        }
        .ignoresSafeArea()
    }
    let host = UIHostingController(rootView: mounted(paused ?? page))
    host.safeAreaRegions = []
    let container = UIViewController()
    window.rootViewController = container
    window.isHidden = false
    container.addChild(host)
    host.view.frame = CGRect(x: 60, y: 100, width: width, height: 36)
    host.view.backgroundColor = .black
    container.view.addSubview(host.view)
    host.didMove(toParent: container)
    host.view.layoutIfNeeded()
    let format = UIGraphicsImageRendererFormat()
    format.scale = 2
    let bounds = host.view.bounds
    let renderer = UIGraphicsImageRenderer(bounds: bounds, format: format)
    let stride = 2 * width
    var lastCapture = Date.distantPast
    func capture(afterUpdates: Bool) throws -> (ink: Set<Int>, marker: Int) {
      let image = renderer.image { _ in
        XCTAssertTrue(host.view.drawHierarchy(in: bounds, afterScreenUpdates: afterUpdates))
      }
      lastCapture = Date.now
      let gray = try XCTUnwrap(CGContext(data: nil, width: stride, height: 72, bitsPerComponent: 8,
        bytesPerRow: stride, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue))
      gray.draw(try XCTUnwrap(image.cgImage), in: CGRect(x: 0, y: 0, width: stride, height: 72))
      let data = try XCTUnwrap(gray.data).assumingMemoryBound(to: UInt8.self)
      // 上下各留 4 pt，保留中间完整的歌词视口，同时兼容位图纵轴翻转。
      let inset = paused == nil ? 0 : 8
      let ink = Set((stride * inset ..< stride * (72 - inset)).filter { data[$0] > 100 })
      let marker = (0..<stride).first { data[stride * 3 + $0] > 100 || data[stride * 68 + $0] > 100 }
      return (ink, marker ?? -1)
    }
    var previous = Set<Int>()
    if paused != nil {
      let baseline = try capture(afterUpdates: true)
      XCTAssertEqual(baseline.marker, stride / 2 - 22, accuracy: 2)
      previous = baseline.ink
      XCTAssertGreaterThan(previous.count, 80)
      withAnimation(.linear(duration: 1)) {
        host.rootView = mounted(page)
      }
      host.view.layoutIfNeeded()
      print(String(format: "暂停基准 %.3f 秒，宿主换页请求 %.3f 秒",
                   lastCapture.timeIntervalSince(start), Date.now.timeIntervalSince(start)))
    }
    let pausedInk = previous
    // layoutIfNeeded 返回时，SwiftUI 可能还未开始取景。只在首次换页检查标尺，
    // 保留绝对取样时刻和抓图间隔。标尺到位后即使歌词未动也必须按原阈值验收。
    let requested = Date.now
    var previousEnd = paused == nil ? Date.distantPast : requested
    for (index, elapsed) in samples.enumerated() {
      let due = max(start.addingTimeInterval(elapsed), previousEnd.addingTimeInterval(0.45))
      let wait = due.timeIntervalSinceNow
      if wait > 0 { try await Task.sleep(nanoseconds: UInt64(wait * 1_000_000_000)) }
      var began = Date.now
      var frame = try capture(afterUpdates: false)
      if paused != nil && index == 0 {
        let target = stride / 2 + 18
        while abs(frame.marker - target) > 2 && lastCapture.timeIntervalSince(requested) < 4 {
          print(String(format: "宿主标尺未到位 %.3f～%.3f 秒，横坐标 %d，目标 %d，亮点变化 %d",
                       began.timeIntervalSince(start), lastCapture.timeIntervalSince(start), frame.marker, target,
                       frame.ink.symmetricDifference(pausedInk).count))
          try await Task.sleep(nanoseconds: 100_000_000)
          began = Date.now
          frame = try capture(afterUpdates: false)
        }
        print("宿主首帧标尺 \(frame.marker)，目标 \(target)")
        XCTAssertEqual(frame.marker, target, accuracy: 2, "宿主未切到播放页")
      }
      let lit = frame.ink
      previousEnd = lastCapture
      let columns = lit.map { $0 % stride }
      let width = (columns.max() ?? 0) - (columns.min() ?? 0) + 1
      let expected = expectedWidth(elapsed)
      let delta = lit.symmetricDifference(previous).count
      print(String(format: "单次挂载 %.3f～%.3f 秒，宽度 %d px，亮点 %d，变化 %d",
                   began.timeIntervalSince(start), lastCapture.timeIntervalSince(start), width, lit.count, delta))
      XCTAssertTrue(expected.contains(width), "单次挂载 \(elapsed) 秒，亮字宽度 \(width) px")
      XCTAssertGreaterThan(delta, 35, "单次挂载 \(elapsed) 秒")
      if !pausedInk.isEmpty {
        let retained = lit.intersection(pausedInk).count
        print("续播保留暂停亮点 \(retained)/\(pausedInk.count)")
        XCTAssertLessThan(retained * 10, pausedInk.count * 9, "续播时暂停字形仍在")
      }
      previous = lit
    }
  }

  // 3056 双开续播第 1801～1802 帧保留了暂停字形的 874/876 个亮点。
  // 在白色播放页下方保留红色乙行。同一帧的红通道含两层，绿通道只含播放层，
  // 避免两份播放页分别取景时跨格。先用左侧单独的暂停页核实颜色与原始位置。
  @MainActor
  func testRecordedPlaybackCoversPausedGlyphsOnSlideAndLateDelivery() throws {
    let paused = LukLyricsActivity.ContentState(title: "LM628Pulse", artist: "", line: recordedRows[1].1,
      detail: recordedRows[2].1, playing: false,
      islandMotion: .init(fraction: 0.14860139860139757, duration: 0, lineIndex: 5))
    let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
    let window = UIWindow(windowScene: scene)
    defer { window.isHidden = true }
    let container = UIViewController()
    window.rootViewController = container
    window.isHidden = false
    let bounds = CGRect(x: 0, y: 0, width: 72, height: 36)
    let format = UIGraphicsImageRendererFormat()
    format.scale = 3
    let renderer = UIGraphicsImageRenderer(bounds: bounds, format: format)
    for position in [44.2, 47.07, 48.0] {
      let now = Date.now
      var state = try recordedState(at: 44.2, fullTrack: true, origin: now.addingTimeInterval(-position))
      let expired = position == 48
      if expired { state.displayUntil = now }
      let first = try XCTUnwrap(state.renderSegments(at: now, columns: 3, isStale: false).first)
      if expired {
        XCTAssertEqual(first.text, "♫")
        XCTAssertNil(first.strip)
      } else {
        XCTAssertEqual(first.scheduledRow, 8)
        XCTAssertNotNil(first.strip)
      }
      XCTAssertEqual(first.slide != nil, position == 44.2)
      let old = LukIslandPage(state: paused, sizeClass: .minimal)
        .foregroundStyle(Color(red: 1, green: 0, blue: 0))
      let views = HStack(spacing: 0) {
        old
        ZStack {
          old
          LukIslandPage(state: state, sizeClass: .minimal).foregroundStyle(.white)
        }
      }.background(Color.black).ignoresSafeArea()
      let host = UIHostingController(rootView: views)
      host.safeAreaRegions = []
      container.addChild(host)
      host.view.frame = bounds.offsetBy(dx: 60, dy: 100)
      container.view.addSubview(host.view)
      host.didMove(toParent: container)
      defer {
        host.willMove(toParent: nil)
        host.view.removeFromSuperview()
        host.removeFromParent()
      }
      host.view.layoutIfNeeded()
      let image = renderer.image { _ in
        XCTAssertTrue(host.view.drawHierarchy(in: bounds, afterScreenUpdates: true))
      }
      let bitmap = CGBitmapInfo.byteOrder32Big.rawValue | CGImageAlphaInfo.premultipliedLast.rawValue
      let rgba = try XCTUnwrap(CGContext(data: nil, width: 216, height: 108, bitsPerComponent: 8,
        bytesPerRow: 216 * 4, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: bitmap))
      rgba.draw(try XCTUnwrap(image.cgImage), in: CGRect(x: 0, y: 0, width: 216, height: 108))
      let pixels = try XCTUnwrap(rgba.data).assumingMemoryBound(to: UInt8.self)
      func ink(page: Int, channel: Int) -> Set<Int> {
        Set((0..<(108 * 108)).filter { index in
          let pixel = (index / 108) * 216 + page * 108 + index % 108
          return pixels[pixel * 4 + channel] > 124
        })
      }
      let previous = ink(page: 0, channel: 0)
      XCTAssertTrue(ink(page: 0, channel: 1).isEmpty)
      let expected = ink(page: 1, channel: 1)
      let actual = ink(page: 1, channel: 0)
      let oldOnly = previous.subtracting(expected)
      let added = expected.subtracting(previous).count
      let residual = actual.intersection(oldOnly).count
      let delta = actual.symmetricDifference(expected).count
      print("暂停交接 \(position) 秒，旧字独有 \(oldOnly.count)，新增 \(added)，旧字残留 \(residual)，与播放对照差 \(delta)")
      XCTAssertGreaterThan(oldOnly.count, 120)
      XCTAssertGreaterThan(added, expired ? 10 : 120)
      XCTAssertLessThan(residual, 10)
      XCTAssertLessThan(delta, 20)
    }
  }

  // 在同一宿主挂载旧条带，再交付当前段。在不足一秒内，静态条带最多经过四次换格。
  @MainActor
  func testRecordedSlideDrawsIntermediatePositionsOnUpdate() async throws {
    let text = recordedRows[1].1
    let start = Date.now.addingTimeInterval(0.6)
    var plan = LukLyricsSchedule(anchorDate: start, anchorPosition: 34.1, speed: 1, offset: 0,
      duration: 48, initialLine: text, title: "验收", artist: "",
      lines: [.init(time: 34.10, text: text), .init(time: 37.32, text: "丙")])
    plan.firstLineIndex = 1
    var state = LukLyricsActivity.ContentState(title: "验收", artist: "", line: text, detail: "丙",
      playing: true, islandMotion: .init(fraction: 0.5, duration: 1.43, startFraction: 0, lineIndex: 1),
      displayUntil: start.addingTimeInterval(20))
    state.lyricSchedule = try XCTUnwrap(plan.compressedData(for: state))
    state.islandInterval = 34.10...37.32
    state.liveSamples = false
    var updated = state
    updated.liveSamples = true
    try await checkIslandUpdate(from: state, to: updated, start: start, first: 0.36, interval: 0.075)
  }

  @MainActor
  func testRecordedNextRowDrawsIntermediatePositionsOnUpdate() async throws {
    let start = Date.now.addingTimeInterval(0.9)
    let origin = start.addingTimeInterval(0.1 - 41.0652005)
    var state = try recordedState(at: 37.3663865, fullTrack: true, origin: origin, firstSampleAt: 34.28)
    // 与全页回放相同的实际行和交接日期，只抓这一句以减少宿主截图延迟。
    state.displayUntil = origin.addingTimeInterval(44.10)
    let date = start.addingTimeInterval(0.1)
    let parts = state.renderSegments(at: date, columns: 3, isStale: false)
    let page = LukIslandPage.PlaybackLayers(state: state, segments: parts, at: date, isStale: false, animated: true)
    XCTAssertEqual(page.projected.last?.scheduledRow, 7)
    XCTAssertEqual(try XCTUnwrap(page.slide).to, 0.5)
    var initial = state
    initial.liveSamples = false
    try await checkIslandUpdate(from: initial, to: state, start: start, first: 0.23, interval: 0.07, sizeClass: .minimal)
  }

  @MainActor
  func testRecordedLateCaptureDrawsIntermediatePositionsOnUpdate() async throws {
    let start = Date.now.addingTimeInterval(0.9)
    let origin = start.addingTimeInterval(0.1 - 44.28 - 2.44948)
    var state = try recordedState(at: 37.6, fullTrack: true, origin: origin, firstSampleAt: 30.4)
    state.displayUntil = origin.addingTimeInterval(48)
    var initial = state
    initial.liveSamples = false
    try await checkIslandUpdate(from: initial, to: state, start: start, first: 0.21, interval: 0.066, sizeClass: .minimal)
  }

  @MainActor
  func testRecordedResumeMovesBetweenAbsolutePositionsOnUpdate() async throws {
    // 3104 切换器甲行，首次三列取景已晚 1.466 秒，旧半句完全过期。只靠选格每秒最多四步。
    typealias State = LukLyricsActivity.ContentState
    func pages(at date: Date) throws -> (paused: State, playing: State) {
      let submitted = date.addingTimeInterval(-1.465862)
      let origin = submitted.addingTimeInterval(-30.363844)
      var next = try recordedState(at: 30.363844, fullTrack: true, origin: origin, firstSampleAt: 30.363844)
      next.displayUntil = origin.addingTimeInterval(120.2208086)
      let paused = State(title: next.title, artist: next.artist, line: next.line, detail: next.detail,
        playing: false, islandMotion: .init(fraction: 0.458011869, duration: 0, lineIndex: 4),
        displayUntil: date.addingTimeInterval(20))
      var updates = LukLyricsPublication()
      updates.restore(paused, staleDate: paused.displayUntil)
      let resumed = updates.resumingIsland(next, reported: paused, at: submitted, force: false)
      XCTAssertNotNil(resumed.islandResumeFraction)
      return (paused, resumed)
    }

    // 整页抓图曾导致独立标尺也只能取到 3 次变化。实速测量只画本句，先逐个核对截止和位置。
    let start = Date.now.addingTimeInterval(0.8)
    let date = start.addingTimeInterval(0.1)
    let page = try pages(at: date)
    func motion(_ state: State) throws -> LukIslandPage.Resume {
      let parts = state.renderSegments(at: date, columns: 3, isStale: false)
      let layers = LukIslandPage.projectedSegments(parts[...])
      return try XCTUnwrap(LukIslandPage.Resume(state: state, layers: layers, at: date))
    }
    let full = try motion(page.playing)
    var current = page.playing
    current.displayUntil = try XCTUnwrap(full.positions.first?.end)
    let isolated = try motion(current)
    XCTAssertEqual(isolated.duration, full.duration)
    XCTAssertEqual(isolated.fraction, full.fraction)
    XCTAssertEqual(isolated.capturedFraction, 16.0 / 24)
    XCTAssertEqual(isolated.positions.count, 5)
    XCTAssertEqual(isolated.bridge.interval, full.bridge.interval)
    XCTAssertEqual(isolated.positions.map(\.fraction), full.positions.map(\.fraction))
    XCTAssertEqual(isolated.positions.map(\.end), full.positions.map(\.end))
    try await checkIslandUpdate(from: page.paused, to: current, start: start, first: 0.2, interval: 0.065, sizeClass: .minimal)

    // 同一时差再挂载完整 218 秒样本，检查实际暂停、甲尾、乙首以及后续字位。
    let mounted = Date.now
    let track = try pages(at: mounted)
    try await checkMountedPage(LukIslandPage(state: track.playing, sizeClass: .minimal), start: mounted, width: 36,
                               paused: LukIslandPage(state: track.paused, sizeClass: .minimal),
                               samples: [0.35, 1.3, 2.6, 3.4, 4.4, 5.8]) { _ in 32...70 }
  }

  @MainActor
  private func checkIslandUpdate(from initial: LukLyricsActivity.ContentState, to updated: LukLyricsActivity.ContentState,
                                 start: Date, first: Double, interval: Double, sizeClass: LukIslandPage.SizeClass = .compact) async throws {
    final class Source: ObservableObject {
      @Published var state: LukLyricsActivity.ContentState
      init(_ state: LukLyricsActivity.ContentState) { self.state = state }
    }
    struct Page: View {
      @ObservedObject var source: Source
      let sizeClass: LukIslandPage.SizeClass
      var body: some View {
        VStack(spacing: 0) {
          LukIslandPage(state: source.state, sizeClass: sizeClass)
          // 同一张图下方的独立位移用于核对宿主取帧，不能计入歌词像素。
          Color.white.frame(width: 2, height: 4)
            .offset(x: source.state.liveSamples == true ? 20 : -20)
            .animation(.linear(duration: 1.43), value: source.state.liveSamples)
        }
        .foregroundStyle(.white).background(Color.black).ignoresSafeArea()
      }
    }
    let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
    let window = UIWindow(windowScene: scene)
    defer { window.isHidden = true }
    let source = Source(initial)
    let host = UIHostingController(rootView: Page(source: source, sizeClass: sizeClass))
    host.safeAreaRegions = []
    let container = UIViewController()
    window.rootViewController = container
    window.isHidden = false
    container.addChild(host)
    host.view.frame = CGRect(x: 60, y: 100, width: 46, height: 40)
    host.view.backgroundColor = .black
    container.view.addSubview(host.view)
    host.didMove(toParent: container)
    host.view.layoutIfNeeded()
    func wait(_ time: Double) async throws {
      // 抓图超过 75 ms 时，连续补抓会让歌词和独立对照都停在上一帧。
      // 仍按原来的绝对时间取样，迟到也给主线程至少一个 60 Hz 刷新周期。
      let delay = max(1.0 / 60, start.addingTimeInterval(time).timeIntervalSinceNow)
      try await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
    }
    let bounds = host.view.bounds
    let format = UIGraphicsImageRendererFormat()
    format.scale = 2
    let renderer = UIGraphicsImageRenderer(bounds: bounds, format: format)
    if !initial.playing {
      _ = renderer.image { _ in
        XCTAssertTrue(host.view.drawHierarchy(in: bounds, afterScreenUpdates: true))
      }
    }
    try await wait(0.1)
    withAnimation(.linear(duration: 0.1)) { source.state = updated }
    // 先抓完原定的 13 帧，再做灰度转换和亮点集合运算，避免分析占用下一帧的时间。
    var frames: [(elapsed: TimeInterval, image: CGImage)] = []
    for tick in 0...12 {
      try await wait(first + Double(tick) * interval)
      let image = renderer.image { _ in
        XCTAssertTrue(host.view.drawHierarchy(in: bounds, afterScreenUpdates: false))
      }
      frames.append((Date.now.timeIntervalSince(start), try XCTUnwrap(image.cgImage)))
    }
    var previous = Set<Int>()
    var previousMarker: Int?
    var changes = 0
    var markerChanges = 0
    var captures = [String]()
    let gray = try XCTUnwrap(CGContext(data: nil, width: 92, height: 80, bitsPerComponent: 8,
      bytesPerRow: 92, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue))
    let data = try XCTUnwrap(gray.data).assumingMemoryBound(to: UInt8.self)
    for (tick, frame) in frames.enumerated() {
      gray.draw(frame.image, in: CGRect(x: 0, y: 0, width: 92, height: 80))
      // 两端各排除 4 pt，位于中央的 13 pt 歌词视口完整保留，不依赖位图的纵轴方向。
      let lit = Set((92 * 8 ..< 92 * 72).filter { data[$0] > 100 })
      let marker = (0..<92).first { data[92 * 4 + $0] > 100 || data[92 * 76 + $0] > 100 }
      XCTAssertGreaterThan(lit.count, 60)
      let delta = lit.symmetricDifference(previous).count
      captures.append(String(format: "%.3f/%d/%d/%d", frame.elapsed, lit.count, delta, marker ?? -1))
      if tick > 0, frame.elapsed - frames[0].elapsed < 1 {
        if delta > 35 { changes += 1 }
        if let marker, let previousMarker, marker > previousMarker { markerChanges += 1 }
      }
      previous = lit
      previousMarker = marker
    }
    let report = "同句 12 次相邻取样中，\(changes) 次字形位置变化，\(markerChanges) 次对照前移，秒/亮点/变化/对照横坐标 \(captures)"
    print(report)
    XCTAssertGreaterThanOrEqual(markerChanges, 8, report)
    XCTAssertGreaterThanOrEqual(changes, 8, report)
  }

  @MainActor
  func testRecordedRowEndsShowOnePositionAtPlaybackSpeed() async throws {
    // 3072 的丙、丁、戊行末出现过多个字位叠显。每步一列白条，换句后露出最左侧的对照条。
    let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
    let window = UIWindow(windowScene: scene)
    let container = UIViewController()
    window.rootViewController = container
    window.isHidden = false
    defer { window.isHidden = true }
    let bounds = CGRect(x: 0, y: 0, width: 32, height: 13)
    let format = UIGraphicsImageRendererFormat()
    format.scale = 1
    let renderer = UIGraphicsImageRenderer(bounds: bounds, format: format)
    let gray = try XCTUnwrap(CGContext(data: nil, width: 32, height: 13, bitsPerComponent: 8,
      bytesPerRow: 32, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue))
    let pixels = try XCTUnwrap(gray.data).assumingMemoryBound(to: UInt8.self)
    func marker(_ x: CGFloat) -> some View {
      Color.white.frame(width: 1, height: 9).offset(x: x).frame(width: 32, height: 13, alignment: .leading)
    }
    for (row, duration, first) in [(6, 2.86, 13), (7, 3.20, 12), (8, 3.54, 14)] {
      let start = Date.now.addingTimeInterval(0.7 - duration * Double(first) / 20)
      let end = start.addingTimeInterval(duration)
      let change = end.addingTimeInterval(0.18)
      let current = LukIslandPage.Segment(text: fullRecording[row].1, start: start.addingTimeInterval(-0.18),
        end: change, fraction: 0, strip: .init(count: 20, movement: start...end), scheduledRow: row)
      let date = start.addingTimeInterval(duration * Double(first) / 20 + 0.001)
      let positions = LukIslandPage.foregroundPositions(in: [current], at: date, handoff: nil)
      XCTAssertEqual(positions.count, 21 - first)
      let next = LukIslandPage.Segment(text: "对照", start: change, end: nil, fraction: 0, scheduledRow: row + 1)
      let view = LukIslandPositions(positions: [next] + positions, capturedAt: date) { part in
        marker(part.scheduledRow == row ? 27 - 20 * CGFloat(part.fraction ?? 0) : 2)
      }.background(Color.black).ignoresSafeArea()
      let host = UIHostingController(rootView: view)
      host.safeAreaRegions = []
      container.addChild(host)
      host.view.frame = bounds.offsetBy(dx: 60, dy: 100)
      container.view.addSubview(host.view)
      host.didMove(toParent: container)
      defer {
        host.willMove(toParent: nil)
        host.view.removeFromSuperview()
        host.removeFromParent()
      }
      host.view.layoutIfNeeded()
      var frames: [(elapsed: TimeInterval, image: CGImage)] = []
      repeat {
        let image = renderer.image { _ in
          XCTAssertTrue(host.view.drawHierarchy(in: bounds, afterScreenUpdates: frames.isEmpty))
        }
        frames.append((Date.now.timeIntervalSince(date), try XCTUnwrap(image.cgImage)))
        try await Task.sleep(nanoseconds: 40_000_000)
      } while Date.now < change.addingTimeInterval(0.35)
      var columns = [Int]()
      var changes = [String]()
      for (index, frame) in frames.enumerated() {
        gray.draw(frame.image, in: bounds)
        let lit = (0..<(32 * 13)).filter { pixels[$0] > 127 }
        let column = try XCTUnwrap(lit.first) % 32
        XCTAssertEqual(lit.map { $0 % 32 }, Array(repeating: column, count: 9), "第 \(row) 行第 \(index) 帧")
        if columns.last != column {
          columns.append(column)
          changes.append(String(format: "%.3f/%d", frame.elapsed, column))
        }
      }
      print("第 \(row) 行，实速 \(frames.count) 帧，秒/亮列 \(changes)")
      XCTAssertEqual(columns.first, 27 - first)
      XCTAssertEqual(columns.last, 2)
      XCTAssertEqual(columns.dropLast().last, 7)
      XCTAssertGreaterThanOrEqual(columns.count, 5)
      XCTAssertTrue(zip(columns, columns.dropFirst()).allSatisfy { $0 > $1 })
    }
  }

  @MainActor
  func testRecordedStripShowsOnlyTheSelectedPosition() throws {
    // 按系统控件真实布局取图。每格画不同的白条，同时检查漏绘和相邻格串入。
    let pitch = Int(LukIslandStrip<EmptyView>.pitch)
    let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
    let window = UIWindow(windowScene: scene)
    let container = UIViewController()
    window.rootViewController = container
    window.isHidden = false
    defer { window.isHidden = true }
    func scan<V: View>(_ content: V, width: Int, height: Int, wholeBar: Bool = false, scale: Int = 1) throws -> [Int] {
      let bounds = CGRect(x: 0, y: 0, width: width, height: height)
      let host = UIHostingController(rootView: content.background(Color.black).ignoresSafeArea())
      host.safeAreaRegions = []
      container.addChild(host)
      host.view.frame = bounds.offsetBy(dx: 60, dy: 100)
      container.view.addSubview(host.view)
      host.didMove(toParent: container)
      defer {
        host.willMove(toParent: nil)
        host.view.removeFromSuperview()
        host.removeFromParent()
      }
      host.view.backgroundColor = .black
      host.view.setNeedsLayout()
      host.view.layoutIfNeeded()
      let format = UIGraphicsImageRendererFormat()
      format.scale = CGFloat(scale)
      let image = UIGraphicsImageRenderer(bounds: bounds, format: format).image { _ in
        XCTAssertTrue(host.view.drawHierarchy(in: bounds, afterScreenUpdates: true))
      }
      let stride = width * scale
      let context = try XCTUnwrap(CGContext(data: nil, width: stride, height: height * scale, bitsPerComponent: 8,
        bytesPerRow: stride, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue))
      context.draw(try XCTUnwrap(image.cgImage), in: CGRect(x: 0, y: 0, width: stride, height: height * scale))
      let pixels = try XCTUnwrap(context.data).assumingMemoryBound(to: UInt8.self)
      if wholeBar { return (2 * scale * stride ..< 11 * scale * stride).map { Int(pixels[$0]) } }
      if height == 13 { return (0..<stride).map { Int(pixels[6 * scale * stride + $0]) } }
      return (0..<(stride * height * scale)).filter { pixels[$0] > 127 }
    }
    func clock(count: Int, position: Double) -> LukLyricsActivity.ContentState.IslandStrip {
      let start = Date.now.addingTimeInterval(-(position + 0.5) * 100)
      return .init(count: count, movement: start...start.addingTimeInterval(Double(count) * 100))
    }
    func bars(width: Int, count: Int, position: Double, marker: Int) -> LukIslandStrip<some View> {
      // 标记随整句从右向左移动，每格一像素。最窄视口的末步从视口外再带入一列。
      let strip = clock(count: count, position: position)
      return LukIslandStrip(strip: strip, viewport: CGFloat(width), distance: CGFloat(count)) {
        Color.white.frame(width: 1, height: 9)
          .offset(x: CGFloat(marker))
      }
    }
    func projected<V: View>(_ view: LukIslandStrip<V>) -> some View {
      LukIslandProjection(viewport: view.viewport, rows: view.strip.rows) { view }
    }
    // 3104 丁 19→20、戊 18→19 的三行交错集中在进度扫过格心时，逐行核对 27 个物理行。
    for (width, count, index) in [(32, 20, 19), (32, 20, 18), (32, 22, 9), (24, 24, 0), (42, 20, 15)] {
      for phase in [0.46, 0.48, 0.49, 0.5, 0.51, 0.52, 0.54] {
        let marker = width - 1
        let view = bars(width: width, count: count, position: Double(index) + phase, marker: marker)
        let pixels = try scan(projected(view), width: width, height: 13, wholeBar: true, scale: 3)
        let stride = width * 3
        var rows: [[Int]] = []
        for y in 0..<27 {
          let offset = y * stride
          rows.append((0..<stride).filter { pixels[offset + $0] > 127 })
        }
        let column = 3 * (marker - index)
        let old = Array(column..<(column + 3))
        let next = Array((column - 3)..<column)
        XCTAssertTrue(rows.allSatisfy { $0 == old } || rows.allSatisfy { $0 == next },
                      "\(width) pt，\(count) 格，\(index) + \(phase)，亮列 \(rows.prefix(4))，灰度 \(pixels[(column - 3)..<(column + 3)])")
      }
    }
    // 拉长系统时钟，稳定取到正中及其两侧。遮罩只能整幅保留或撤下，不能左右相接。
    for offset in [-100.0, -0.5, 0, 0.5, 100] {
      let date = Date.now.addingTimeInterval(offset)
      let view = Color.white.mask {
        LukIslandBoundary(date: date, capturedAt: date.addingTimeInterval(-499.75))
      }
      for width in [24, 32, 42, 143] {
        let pixels = try scan(view, width: width, height: 13, wholeBar: true, scale: 3)
        let dark = try XCTUnwrap(pixels.min())
        let bright = try XCTUnwrap(pixels.max())
        XCTAssertTrue(bright < 32 || dark > 223,
                      "\(width) pt，偏移 \(offset)，灰度 \(dark)～\(bright)")
        if abs(offset) == 100 { XCTAssertEqual(dark > 223, offset < 0) }
      }
    }
    // 两行在第一列完全相同，第二列的不同文字不能折回第一列。
    let page = LukIslandPage(state: .retired, sizeClass: .minimal)
    func fixedPixels(_ text: String) throws -> [Int] {
      let part = LukLyricsActivity.ContentState.DisplaySegment(text: text, start: nil, end: nil, fraction: 0)
      let view = page.projectedLayers([part], viewport: 32)
      return try scan(view, width: 32, height: 13, wholeBar: true)
    }
    let prefix = try fixedPixels("田田田田口口口口")
    XCTAssertTrue(prefix.contains { $0 > 127 })
    XCTAssertEqual(prefix, try fixedPixels("田田田田十十十十"))
    // 3064 丙尾两处字位曾在同一帧出现。拉长每步方便稳定取图，整页必须与只画当前
    // 字位一致。前一行已过期，后面的“方向和”尚未开始。
    typealias Segment = LukLyricsActivity.ContentState.DisplaySegment
    let playing = LukIslandPage(state: try recordedState(at: 34.2, fullTrack: true), sizeClass: .minimal)
    func ink(_ parts: ArraySlice<Segment>, firstStart: Date? = nil) throws -> Set<Int> {
      let view = playing.projectedLayers(LukIslandPage.projectedSegments(parts)[...], viewport: 32, firstStart: firstStart)
      let pixels = try scan(view, width: 32, height: 13, wholeBar: true, scale: 3)
      return Set(pixels.indices.filter { pixels[$0] > 127 })
    }
    // 3208 系统可直接采用最终布局，不执行入场动画。拉长每格，旧实现在交接前
    // 整层透明，露出下方终点。三种宽度都必须画出与原条带相同的中间字位。
    for width in [24, 32, 42] {
      let strip = clock(count: 20, position: 4)
      let date = Date.now
      var state = playing.state
      state.displayUntil = strip.end.addingTimeInterval(15)
      let movement = try XCTUnwrap(LukLyricsActivity.ContentState.IslandSlide(
        frozen: 0.2, target: 0.5, at: date, until: date.addingTimeInterval(1.4)))
      let row = Segment(text: recordedRows[2].1, start: strip.movement.lowerBound, end: strip.end,
                        fraction: 0, strip: strip, slide: movement, scheduledRow: 6)
      let layers = LukIslandPage.PlaybackLayers(state: state, segments: [row], at: date, isStale: false, animated: true)
      XCTAssertNotNil(layers.slide)
      let mounted = playing.playbackLayers(layers, viewport: CGFloat(width))
      let reference = playing.projectedLayers([row], viewport: CGFloat(width), capturedAt: date)
      let actual = try scan(mounted.foregroundStyle(.white), width: width, height: 13, wholeBar: true, scale: 3)
      let expected = try scan(reference, width: width, height: 13, wholeBar: true, scale: 3)
      let mismatch = zip(actual, expected).filter { ($0.0 > 127) != ($0.1 > 127) }.count
      XCTAssertGreaterThan(expected.filter { $0 > 127 }.count, 100)
      XCTAssertLessThan(mismatch, 20)
      print("3208 \(width) pt 直接挂载和绝对日期条带亮点差 \(mismatch)")
    }
    var previous = Set<Int>()
    for index in [0, 1, 19, 20] {
      let strip = clock(count: 20, position: Double(index))
      let start = strip.movement.lowerBound
      let change = strip.end.addingTimeInterval(100)
      let old = Segment(text: recordedRows[1].1, start: nil, end: start, fraction: 0, scheduledRow: 5)
      var current = Segment(text: recordedRows[2].1, start: start, end: strip.end, fraction: 0,
                            strip: strip, scheduledRow: 6)
      let tail = Segment(text: current.text, start: strip.end, end: change, fraction: 1, scheduledRow: 6)
      let future = Segment(text: "方向和", start: change, end: nil, fraction: 0, scheduledRow: 9)
      let actual = try ink([old, current, tail, future])
      // 3136 乙行交接遮罩若一直没打开，丙行也必须能按自己的日期接管。
      let delayed = try ink([old, current, tail, future], firstStart: Date.now.addingTimeInterval(100))
      current.end = nil
      let expected = try ink([current])
      XCTAssertLessThan(delayed.symmetricDifference(expected).count, 20)
      let delta = actual.symmetricDifference(expected).count
      print("三列丙行 \(index)/20，整页亮点 \(actual.count)，单层亮点 \(expected.count)，差异 \(delta)")
      XCTAssertGreaterThan(expected.count, 120)
      XCTAssertLessThan(delta, 20)
      XCTAssertGreaterThan(actual.subtracting(previous).count, 120)
      previous = actual
    }
    // 3112 的乙 11、丙 0、丙 15 和后段“时间”。在同一份视图中拉长每步，逐一与单层对照。
    for (elapsed, row, index) in [(-1_150.0, 5, 11), (50.0, 6, 0), (1_550.0, 6, 15), (2_150.0, 9, 0)] {
      let change = Date.now.addingTimeInterval(-elapsed)
      let b = change.addingTimeInterval(-2_300)
      let c = change.addingTimeInterval(2_100)
      let first = Segment(text: recordedRows[1].1, start: b, end: change, fraction: 0,
        strip: .init(count: 22, movement: b...change.addingTimeInterval(-100)), scheduledRow: 5)
      let second = Segment(text: recordedRows[2].1, start: change, end: c, fraction: 0,
        strip: .init(count: 20, movement: change...change.addingTimeInterval(2_000)), scheduledRow: 6)
      let future = Segment(text: "时间", start: c, end: nil, fraction: 0, scheduledRow: 9)
      let built = b.addingTimeInterval(1_070)
      let layers = LukIslandPage.PlaybackLayers(state: playing.state, segments: [first, second, future],
        at: built, isStale: false, animated: false)
      XCTAssertNil(layers.projectionStart)
      XCTAssertEqual(layers.projected.last?.end, change)
      XCTAssertEqual(layers.projected.first?.start, change)
      XCTAssertEqual(layers.fixedStart, c)
      let text = try XCTUnwrap([first, second, future].first { $0.scheduledRow == row }?.text)
      let reference = Segment(text: text, start: b, end: nil, fraction: Double(index) / (row == 5 ? 22 : 20))
      let single = LukIslandPage.PlaybackLayers(state: playing.state, segments: [reference],
        at: built, isStale: false, animated: false)
      func sample(_ layout: LukIslandPage.PlaybackLayers) throws -> [Int] {
        let line = playing.playbackLayers(layout, viewport: 32).foregroundStyle(.white)
        return try scan(line, width: 32, height: 13, wholeBar: true, scale: 3)
      }
      let actual = try sample(layers)
      let expected = try sample(single)
      let delta = zip(actual, expected).filter { ($0 > 127) != ($1 > 127) }.count
      let referenceInk = expected.filter { $0 > 127 }.count
      let actualInk = actual.filter { $0 > 127 }.count
      let width = ceil((text as NSString).size(withAttributes: [.font: UIFont.systemFont(ofSize: 9.5, weight: .medium)]).width)
      print("3112 换句对照 \(row) 行 \(index) 步，宽 \(width)，参考 \(referenceInk)，实绘 \(actualInk)，亮点差 \(delta)")
      XCTAssertGreaterThan(referenceInk, 120)
      XCTAssertLessThan(delta, referenceInk / 10)
      XCTAssertGreaterThanOrEqual(actual.reduce(0, +), expected.reduce(0, +) * 9 / 10)
    }
    // 保留三种视口的原始失败样本，另核对加密后超过 16 格的投影。
    let cases = [(24, 4), (32, 5), (42, 6), (24, 7), (32, 8), (42, 9), (32, 10),
                 (32, 11), (24, 12), (24, 13), (32, 14), (42, 15), (42, 16),
                 (32, 17), (42, 18), (24, 19), (42, 20), (42, 21), (32, 22), (32, 23), (24, 24)]
    for (width, count) in cases {
      for index in 0...count {
        let marker = max(width - 1, index)
        let view = bars(width: width, count: count, position: Double(index), marker: marker)
        let line = try scan(projected(view), width: width, height: 13)
        let columns = line.indices.filter { line[$0] > 127 }
        let expected = marker - index
        if columns != [expected] {
          let table = try scan(view, width: 2 * width, height: view.strip.rows * pitch)
          print("G12-pixels width=\(width) count=\(count) index=\(index) lit=\(table.prefix(36)) gray=\(line)")
        }
        XCTAssertEqual(columns, [expected], "\(width) pt，\(count) 格中的第 \(index) 格")
      }
    }
    // 进度边缘扫到字形时，中线仍可能完全正常。检查选中格的上下边缘及相邻格。
    for (width, count) in [(24, 4), (32, 8), (32, 10), (42, 16), (42, 18), (42, 20), (32, 22), (24, 24)] {
      for index in 0..<count {
        let marker = max(width - 1, index + 1)
        for phase in [0.36, 0.64] {
          let view = bars(width: width, count: count, position: Double(index) + phase, marker: marker)
          let pixels = try scan(projected(view), width: width, height: 13, wholeBar: true)
          let lit = pixels.indices.filter { pixels[$0] > 127 }.map { $0 % width }
          let selected = phase < 0.5 ? index : index + 1
          XCTAssertEqual(lit, Array(repeating: marker - selected, count: 9), "\(width) pt，\(count) 格，\(index) + \(phase)")
        }
      }
    }
    // 按乙行的实际字宽把标记放到视口外，检查两列交接与末格能否带回正确字位。
    let font = UIFont.systemFont(ofSize: 9.5, weight: .medium)
    let lineWidth = ceil((recordedRows[1].1 as NSString).size(withAttributes: [.font: font]).width)
    for (width, count) in [(24, 24), (32, 22), (42, 20)] {
      // 提前挂载、行首等候和行末停留时也只能选中一个端点。
      for position in [-2.0, -0.5, Double(count) + 1] {
        let selected = position < 0 ? 0 : count
        let marker = max(width - 1, selected)
        let view = bars(width: width, count: count, position: position, marker: marker)
        let line = try scan(projected(view), width: width, height: 13, wholeBar: true)
        let lit = line.indices.filter { line[$0] > 127 }.map { $0 % width }
        XCTAssertEqual(lit, Array(repeating: marker - selected, count: 9), "\(width) pt，端点 \(position)")
      }
      let distance = lineWidth - CGFloat(width)
      for index in [0, count / 2 - 1, count / 2, count - 1, count] {
        let strip = clock(count: count, position: Double(index))
        let advance = distance * CGFloat(index) / CGFloat(count)
        let view = LukIslandStrip(strip: strip, viewport: CGFloat(width), distance: distance) {
          Color.white.frame(width: 3, height: 9).padding(.leading, 5 + advance)
        }
        for direction in [LayoutDirection.leftToRight, .rightToLeft] {
          let line = try scan(projected(view).environment(\.layoutDirection, direction), width: width, height: 13)
          let columns = line.indices.filter { line[$0] > 127 }
          let center = direction == .leftToRight ? 6 : width - 7
          let context = "\(width) pt，\(count) 格中的第 \(index) 格，\(direction)，亮列 \(columns)"
          XCTAssertTrue((2...4).contains(columns.count), context)
          XCTAssertTrue(columns.allSatisfy { abs($0 - center) <= 2 }, context)
        }
      }
    }
  }
#endif

  @MainActor
  func testIslandEndpointsWithAndWithoutDesktopRenderingAcrossWidths() throws {
    let date = Date(timeIntervalSinceReferenceDate: 900_000_000)
    let texts = ["短句", "一二三四五六七八九十", "晴天 Music 12:30", "再唱一次这句歌词", "春e\u{301}天👨‍👩‍👧‍👦远方的家"]
    let sizes: [LukIslandPage.SizeClass] = [.limited, .minimal, .compact]
    for text in texts {
      let repeatLine = text == texts[3]
      let lines: [[String: Any]] = [["time": 0.0, "text": text],
                                   ["time": 8.0, "text": repeatLine ? text : "下一句"]]
      for size in sizes {
        var baseline: [Data] = []
        for desktop in [false, true] {
          var timeline = LukLyricsTimeline()
          let picture = desktop ? LukLyricsPicture() : nil
          var frames: [Data] = []
          var last: LukLyricsActivity.IslandMotion?
          for tick in 0...(repeatLine ? 40 : 39) {
            let position = Double(tick) / 5
            let now = 100 + position
            var packet: [String: Any] = ["key": "同曲", "revision": tick, "position": position,
              "measuredLyrics": true, "speed": 1.0, "duration": 16.0]
            if tick == 0 { packet["lines"] = lines }
            if desktop { packet["desktopPosition"] = position }
            XCTAssertTrue(timeline.update(packet, now: now))
            let row = timeline.activityDisplay(at: now)
            if tick % 10 != 0 && tick != 39 { continue }
            var state = LukLyricsActivity.ContentState(title: "", artist: "", line: row.line, detail: "", playing: true,
              islandMotion: timeline.islandMotion(for: row, at: now), displayUntil: date.addingTimeInterval(80))
            let plan = try XCTUnwrap(timeline.activitySchedule(at: now, date: date))
            state.lyricSchedule = try XCTUnwrap(plan.compressedData(for: state))
            state.attachIslandInterval(from: timeline, at: now)
            XCTAssertEqual(state.liveSamples, true)
            let parts = state.renderSegments(at: date, columns: size.scheduledColumns, isStale: false)
            let current = try XCTUnwrap(parts.first)
            XCTAssertEqual(current.text, text)
            // 固定取景时刻，按实际分段给出的屏幕位置绘图，避免渲染时间影响两次截图比较。
            let reading = try XCTUnwrap(current.presentation?.startFraction ?? current.fraction)
            let motion = LukLyricsActivity.IslandMotion(fraction: reading, duration: 0, lineIndex: state.islandMotion?.lineIndex)
            if motion == last { continue }
            if let picture {
              let visible = timeline.desktopDisplay(at: now)
              let cursor = timeline.islandCursor(for: visible, at: now)
              XCTAssertEqual(picture.desktopText(visible, cursor: cursor).string, text)
              let image = UIGraphicsImageRenderer(size: picture.desktopFrameSize).image { _ in
                picture.drawDesktopRow(visible, cursor: cursor, in: CGRect(origin: .zero, size: picture.desktopFrameSize))
              }
              XCTAssertNotNil(image.cgImage)
            }
            let frozen = LukLyricsActivity.ContentState(title: "", artist: "", line: row.line,
              detail: "", playing: false, islandMotion: motion)
            let page = LukIslandPage(state: frozen, sizeClass: size)
            let renderer = ImageRenderer(content: page.foregroundStyle(.white))
            renderer.scale = 3
            let pixels = try XCTUnwrap(renderer.uiImage?.pngData())
            if tick == 40 {
              XCTAssertEqual(motion.lineIndex, 1)
              XCTAssertEqual(pixels, frames.first, "同文重唱应回到首字")
            } else if let previous = last {
              XCTAssertGreaterThan(motion.fraction, previous.fraction)
              XCTAssertNotEqual(pixels, frames.last, text)
            }
            frames.append(pixels)
            last = motion
          }
          XCTAssertEqual(frames.count, text == texts[0] ? 1 : (repeatLine ? 6 : 5))
          if desktop { XCTAssertEqual(frames, baseline, text) } else { baseline = frames }
        }
      }
    }
  }

  func testIslandResumesAfterStaleWithoutReplayingThePreviousStep() throws {
    let anchor = Date(timeIntervalSinceReferenceDate: 900_000_000)
    let words = "一二三四五六七八九十"
    let lines = [["time": 0.0, "text": words], ["time": 8.0, "text": words]]
    var timeline = LukLyricsTimeline()
    func sample(_ position: Double, at uptime: Double, seek: Bool = false) throws -> LukLyricsActivity.IslandMotion {
      var packet: [String: Any] = ["key": "同曲", "measuredLyrics": true, "revision": timeline.revision + 1,
        "speed": 1.0, "position": position, "duration": 16.0, "discontinuity": seek]
      if timeline.revision < 0 { packet["lines"] = lines }
      XCTAssertTrue(timeline.update(packet, now: uptime))
      let row = timeline.activityDisplay(at: uptime)
      var state = LukLyricsActivity.ContentState(title: "", artist: "", line: words, detail: "", playing: true,
        islandMotion: timeline.islandMotion(for: row, at: uptime))
      let plan = try XCTUnwrap(timeline.activitySchedule(at: uptime, date: anchor.addingTimeInterval(uptime - 100)))
      state.lyricSchedule = try XCTUnwrap(plan.compressedData(for: state))
      state.attachIslandInterval(from: timeline)
      return try XCTUnwrap(state.islandMotion)
    }
    let live = try sample(3.4, at: 100)
    let schedule = try XCTUnwrap(timeline.activitySchedule(at: 100, date: anchor))
    var state = LukLyricsActivity.ContentState(title: "", artist: "", line: words, detail: "",
      playing: true, islandMotion: live, displayUntil: anchor.addingTimeInterval(80))
    state.lyricSchedule = try XCTUnwrap(schedule.compressedData(for: state))
    state.attachIslandInterval(from: timeline, at: 100.2)
    XCTAssertEqual(state.liveSamples, true)
    state.attachIslandInterval(from: timeline, at: 101)
    XCTAssertEqual(state.liveSamples, false)
    let resumed = try sample(5.8, at: 102.4)
    for width in 2...4 {
      let parts = state.displaySegments(at: anchor.addingTimeInterval(2.35), columns: width, isStale: true)
      let previous = try XCTUnwrap(parts.first?.fraction)
      XCTAssertGreaterThanOrEqual(previous, live.fraction)
      XCTAssertGreaterThanOrEqual(try XCTUnwrap(resumed.startFraction), previous)
      XCTAssertGreaterThanOrEqual(resumed.fraction, previous)
    }
    let tail = try sample(7.9, at: 104.5)
    XCTAssertEqual(tail.fraction, 1)
    XCTAssertEqual(tail.duration, 0)
    XCTAssertEqual(try sample(7.95, at: 104.55), tail)
    let next = try sample(8.3, at: 104.9)
    XCTAssertEqual(next.lineIndex, 1)
    XCTAssertEqual(next.startFraction, 0)
    let rewind = try sample(1.6, at: 105, seek: true)
    XCTAssertEqual(rewind.lineIndex, 0)
    XCTAssertLessThan(rewind.fraction, resumed.fraction)
  }

  func testIslandRestartsDuringInstrumentalGapAtTheLastWord() throws {
    var timeline = LukLyricsTimeline()
    let text = "一二三四五六七八九十"
    let cues: [[String: Any]] = [
      ["word": "一", "start": 1.0, "duration": 0.6],
      ["word": "十", "start": 6.0, "duration": 0.5],
    ]
    let lines: [[String: Any]] = [["time": 0.0, "text": text, "words": cues], ["time": 12.0, "text": "尾句"]]
    XCTAssertTrue(timeline.update(["key": "同曲", "measuredLyrics": true, "revision": 1, "speed": 1.0,
      "position": 7.9, "duration": 16.0, "lines": lines], now: 100))
    let row = timeline.activityDisplay(at: 100)
    var state = LukLyricsActivity.ContentState(title: "", artist: "", line: text, detail: "", playing: true,
      islandMotion: timeline.islandMotion(for: row, at: 100))
    let plan = try XCTUnwrap(timeline.activitySchedule(at: 100, date: .now))
    state.lyricSchedule = try XCTUnwrap(plan.compressedData(for: state))
    state.attachIslandInterval(from: timeline)
    let motion = try XCTUnwrap(state.islandMotion)
    XCTAssertEqual(motion.fraction, 1)
    XCTAssertEqual(motion.duration, 0)
    XCTAssertNil(timeline.islandFallbackDeadline(at: 100))
  }

  @MainActor
  func testLiveRenderingKeepsFullFutureLyricsWithoutANewStaleArchive() throws {
    let now = Date(timeIntervalSinceReferenceDate: 900_000_000)
    let rows = (0..<50).map { index in
      LukLyricsSchedule.Line(time: Double(index) * 8, text: "第\(index)行一二三四五六七八九十")
    }
    let schedule = LukLyricsSchedule(anchorDate: now, anchorPosition: 3.4, speed: 1, offset: 0,
      duration: 400, initialLine: rows[0].text, title: "测试", artist: "", lines: rows)
    let expiry = now.addingTimeInterval(80)
    var state = LukLyricsActivity.ContentState(title: "测试", artist: "", line: rows[0].text, detail: "",
      playing: true, islandMotion: .init(fraction: 0.6, duration: 1.678, startFraction: 0.4, lineIndex: 0),
      displayUntil: expiry)
    state.lyricSchedule = try XCTUnwrap(schedule.compressedData(for: state))
    for columns in [nil, 2, 3, 4] as [Int?] {
      state.islandInterval = nil
      let original = state.displaySegments(at: now, columns: columns)
      state.islandInterval = 0...8
      let live = state.displaySegments(at: now, columns: columns, isStale: false)
      if let columns {
        let size: LukIslandPage.SizeClass = columns == 2 ? .limited : (columns == 3 ? .minimal : .compact)
        let visible = state.renderSegments(at: now, columns: size.scheduledColumns, isStale: false)
        XCTAssertEqual(visible.first?.text, live.first?.text)
        XCTAssertEqual(visible.last?.start, expiry)
        XCTAssertEqual(visible.last { $0.text.hasPrefix("第") }?.end, original.last { $0.text.hasPrefix("第") }?.end)
        for (a, b) in zip(visible, visible.dropFirst()) {
          XCTAssertEqual(a.end, b.start)
          if a.text == b.text, let x = a.fraction, let y = b.fraction {
            XCTAssertLessThanOrEqual((y - x) * Double(a.text.count - columns), Double(columns) + 0.000001)
          }
        }
      }
      XCTAssertEqual(live.last { $0.text.hasPrefix("第") }?.end, original.last { $0.text.hasPrefix("第") }?.end)
      XCTAssertEqual(live.last { $0.text.hasPrefix("第") }?.text, original.last { $0.text.hasPrefix("第") }?.text)
      XCTAssertNil(live.first?.fraction)
      XCTAssertEqual(live.first?.text, rows[0].text)
      XCTAssertEqual(live.last?.start, expiry)
      XCTAssertEqual(live.last?.text, columns == nil ? "打开播放器" : "♫")
      let firstChange = now.addingTimeInterval(4.6)
      XCTAssertTrue(live.contains { $0.start == firstChange && $0.text == rows[1].text })
      for (before, after) in zip(live, live.dropFirst()) { XCTAssertEqual(before.end, after.start) }
      // 系统不一定会在过期时再次向组件取视图。只读第一次归档也必须能继续换句。
      for seconds in [2.1, 5.8, 11.0, 18.0, 26.0, 35.0] {
        let date = now.addingTimeInterval(seconds)
        let visible = live.filter { ($0.start ?? .distantPast) <= date && date < ($0.end ?? .distantFuture) }
        XCTAssertEqual(visible.map(\.text), [schedule.line(at: date)])
      }
      if columns != nil {
        XCTAssertEqual(live.last { $0.text == rows[0].text }?.fraction, 1)
        XCTAssertEqual(live.last { $0.text == rows[1].text }?.fraction, 1)
      }
    }
  }
#endif

  func testActivityFromPreviousProcessIsRetiredIncludingLegacyAttributes() throws {
    let previousSession = UUID()
    let legacy = Data("{\"session\":\"\(previousSession.uuidString)\"}".utf8)
    let attributes = try JSONDecoder().decode(LukLyricsActivity.self, from: legacy)
    XCTAssertTrue(LukSystemLyricsPlugin.shouldRetireActivity(session: attributes.session))
  }

  func testSameProcessActivitySurvivesRepeatedReadyAndBackgroundRestore() {
    let attributes = LukLyricsActivity(session: LukSystemLyricsPlugin.activitySession)
    for _ in 0..<4 {
      XCTAssertFalse(LukSystemLyricsPlugin.shouldRetireActivity(session: attributes.session))
    }
  }

  func testNewProcessRetiresPreviousSessionAndKeepsItsOwnActivity() {
    let previousProcess = LukSystemLyricsPlugin.activitySession
    let nextProcess = UUID()
    XCTAssertTrue(LukSystemLyricsPlugin.shouldRetireActivity(session: previousProcess, processSession: nextProcess))
    XCTAssertFalse(LukSystemLyricsPlugin.shouldRetireActivity(session: nextProcess, processSession: nextProcess))
  }

#if LUK_LYRICS_SCENE_DISCARD
  func testSceneDiscardRetiresLocalStaleActivityOnceWithEmptyEnumeration() {
    let process = UUID()
    var gate = LukLyricsSceneDiscard(processSession: process)
    let ids = gate.ids(local: ("local", process, .stale), listed: [], retiring: [])
    XCTAssertEqual(ids, ["local"])
    gate.activate("main", role: .windowApplication)
    gate.disconnect("main", role: .windowApplication, ids: ids)
    XCTAssertTrue(gate.take("other", role: .windowApplication, current: ids).isEmpty)
    XCTAssertEqual(gate.take("main", role: .windowApplication, current: ids), ids)
    XCTAssertTrue(gate.take("main", role: .windowApplication, current: ids).isEmpty)
  }

  func testSceneDiscardRequiresForegroundAndMatchingDisconnect() {
    var gate = LukLyricsSceneDiscard(processSession: UUID())
    gate.disconnect("main", role: .windowApplication, ids: ["a"])
    XCTAssertTrue(gate.take("main", role: .windowApplication, current: ["a"]).isEmpty)
    gate.activate("main", role: .windowApplication)
    gate.disconnect("other", role: .windowApplication, ids: ["a"])
    XCTAssertTrue(gate.take("main", role: .windowApplication, current: ["a"]).isEmpty)
  }

  func testSceneDiscardAfterReconnectOrReplacementKeepsCurrentActivity() {
    var gate = LukLyricsSceneDiscard(processSession: UUID())
    for next in [nil, "main", "replacement"] as [String?] {
      gate.activate("main", role: .windowApplication)
      gate.disconnect("main", role: .windowApplication, ids: ["a"])
      if let next { gate.activate(next, role: .windowApplication) }
      else { gate.willConnect(role: .windowApplication) }
      XCTAssertTrue(gate.take("main", role: .windowApplication, current: ["a"]).isEmpty)
    }
  }

  func testSceneDiscardReplayCannotRetireNewProcessActivity() {
    let process = UUID()
    var gate = LukLyricsSceneDiscard(processSession: process)
    gate.activate("new", role: .windowApplication)
    let ids = gate.ids(local: ("newSong", process, .active), listed: [("oldSong", UUID(), .stale)], retiring: [])
    XCTAssertEqual(ids, ["newSong"])
    XCTAssertTrue(gate.take("previous", role: .windowApplication, current: ids).isEmpty)
    gate.disconnect("new", role: .windowApplication, ids: ids)
    XCTAssertTrue(gate.take("previous", role: .windowApplication, current: ids).isEmpty)
    XCTAssertEqual(gate.take("new", role: .windowApplication, current: ids), ["newSong"])
  }

  func testSceneDiscardIgnoresPictureAndKeyboardEventsAtEveryStage() {
    var gate = LukLyricsSceneDiscard(processSession: UUID())
    for name in ["PGPictureInPictureSceneSessionRole", "Keyboard"] {
      let role = UISceneSession.Role(rawValue: name)
      gate.activate("main", role: role)
      gate.disconnect("main", role: .windowApplication, ids: ["a"])
      XCTAssertTrue(gate.take("main", role: .windowApplication, current: ["a"]).isEmpty)
      gate.activate("main", role: .windowApplication)
      gate.disconnect("main", role: role, ids: ["a"])
      XCTAssertTrue(gate.take("main", role: .windowApplication, current: ["a"]).isEmpty)
      gate.disconnect("main", role: .windowApplication, ids: ["a"])
      gate.willConnect(role: role)
      gate.activate("auxiliary", role: role)
      XCTAssertTrue(gate.take("main", role: role, current: ["a"]).isEmpty)
      XCTAssertEqual(gate.take("main", role: .windowApplication, current: ["a"]), ["a"])
    }
  }

  func testSceneDiscardFreezesFirstDisconnectEvenWhenEmpty() {
    var gate = LukLyricsSceneDiscard(processSession: UUID())
    for first in [[], ["old"]] as [Set<String>] {
      gate.activate("main", role: .windowApplication)
      gate.disconnect("main", role: .windowApplication, ids: first)
      gate.disconnect("main", role: .windowApplication, ids: ["new"])
      XCTAssertEqual(gate.take("main", role: .windowApplication, current: ["old", "new"]), first)
    }
  }

  func testSceneDiscardRechecksOwnershipAndKeepsNewHandle() {
    let process = UUID()
    var gate = LukLyricsSceneDiscard(processSession: process)
    gate.activate("main", role: .windowApplication)
    let bound = gate.ids(local: ("a", process, .active), listed: [
      ("a", process, .active), ("b", process, .stale), ("c", process, .active), ("d", process, .active),
    ], retiring: [])
    XCTAssertEqual(bound, ["a", "b", "c", "d"])
    gate.disconnect("main", role: .windowApplication, ids: bound)
    let current = gate.ids(local: ("new", process, .active), listed: [
      ("a", process, .stale), ("b", UUID(), .active), ("c", process, .ended), ("d", process, .dismissed),
    ], retiring: [])
    XCTAssertEqual(current, ["a", "new"])
    XCTAssertEqual(gate.take("main", role: .windowApplication, current: current), ["a"])
  }

  func testSceneDiscardUsesListedActivityWhenLocalHandleIsMissing() {
    let process = UUID()
    var gate = LukLyricsSceneDiscard(processSession: process)
    gate.activate("main", role: .windowApplication)
    let ids = gate.ids(local: nil, listed: [("a", process, .active), ("b", process, .stale)], retiring: ["b"])
    gate.disconnect("main", role: .windowApplication, ids: ids)
    XCTAssertEqual(gate.take("main", role: .windowApplication, current: ["a", "b"]), ["a"])
  }

  func testSceneDiscardRespectsTerminalLocalHandleDespiteLaggingEnumeration() {
    let process = UUID()
    let gate = LukLyricsSceneDiscard(processSession: process)
    let ids = gate.ids(local: ("a", process, .dismissed), listed: [("a", process, .active)], retiring: [])
    XCTAssertTrue(ids.isEmpty)
  }

  func testSceneDiscardDefersToStopOrTerminateAlreadyInFlight() {
    let process = UUID()
    var gate = LukLyricsSceneDiscard(processSession: process)
    gate.activate("main", role: .windowApplication)
    gate.disconnect("main", role: .windowApplication, ids: ["a"])
    let listed: [LukLyricsSceneDiscard.Item] = [("a", process, .active)]
    let current = gate.ids(local: nil, listed: listed, retiring: ["a"])
    XCTAssertTrue(gate.take("main", role: .windowApplication, current: current).isEmpty)
    XCTAssertTrue(gate.take("main", role: .windowApplication, current: ["a"]).isEmpty)
  }

  func testSceneDiscardClaimsEachIDOnceAcrossObserversAndLaterTermination() {
    let event = LukLyricsDiscardEvent(id: "main", role: .windowApplication)
    var retiring = Set<String>()
    for _ in 0..<2 {
      var gate = LukLyricsSceneDiscard(processSession: UUID())
      gate.activate("main", role: .windowApplication)
      gate.disconnect("main", role: .windowApplication, ids: ["a", "b"])
      for id in gate.take(event.id, role: event.role, current: ["a", "b"]) where event.claim(id) {
        XCTAssertTrue(retiring.insert(id).inserted)
      }
    }
    XCTAssertEqual(retiring, ["a", "b"])
    XCTAssertFalse(retiring.insert("a").inserted)
  }

#if LUK_G12_FIX
  func testSceneDisconnectCallbacksUseOneSnapshotAndRecheckOnlyTheSameWindow() throws {
    let process = UUID()
    var gate = LukLyricsSceneDiscard(processSession: process)
    var endings = LukLyricsEndings()
    XCTAssertFalse(endings.onlyLocal(nil))
    XCTAssertFalse(endings.onlyLocal("original"))
    endings.observe("original")
    endings.observe("original")
    XCTAssertTrue(endings.onlyLocal("original"))
    XCTAssertFalse(endings.onlyLocal("replacement"))
    XCTAssertFalse(endings.onlyLocal(nil))
    gate.activate("main", role: .windowApplication, observedOpen: true)
    let ids = gate.ids(local: ("original", process, .stale), listed: [], retiring: [])
    XCTAssertEqual(gate.disconnect("main", role: .windowApplication, ids: ids), .ready)
    let delegateCheck = try XCTUnwrap(gate.pendingCheck(for: "main"))
    XCTAssertNil(gate.closedScene(for: delegateCheck, hasOpenWindow: true, hasConnectedWindow: true))
    XCTAssertNil(gate.pendingCheck(for: "other"))
    // Flutter 代理之后才到的通知只能重查原活动。中途新增的句柄必须保留。
    endings.observe("replacement")
    XCTAssertFalse(endings.onlyLocal("replacement"))
    let notificationCheck = try XCTUnwrap(gate.pendingCheck(for: "main"))
    XCTAssertEqual(notificationCheck, delegateCheck)
    XCTAssertNil(gate.closedScene(for: notificationCheck, hasOpenWindow: true, hasConnectedWindow: false))
    let current = gate.ids(local: ("replacement", process, .active),
      listed: [("original", process, .stale)], retiring: [])
    XCTAssertEqual(gate.take("main", role: .windowApplication, current: current), ["original"])
    XCTAssertTrue(endings.claim("original"))
    XCTAssertTrue(endings.hasStarted("original"))
    XCTAssertFalse(endings.onlyLocal("replacement"))
    endings.finish("original", onDiscard: true)
    XCTAssertTrue(endings.onlyLocal("replacement"))
    XCTAssertTrue(endings.hasStarted("original"))
    XCTAssertNil(gate.pendingCheck(for: "main"))
    gate.activate("main", role: .windowApplication, observedOpen: true)
    gate.disconnect("main", role: .windowApplication, ids: ["replacement"])
    gate.willConnect(role: .windowApplication)
    XCTAssertNil(gate.pendingCheck(for: "main"))
    XCTAssertTrue(gate.take("main", role: .windowApplication, current: current).isEmpty)
    endings.ended("replacement")
    XCTAssertFalse(endings.onlyLocal("replacement"))
    endings.terminating = true
    XCTAssertFalse(endings.claim("original"), "正式丢弃先返回，终止枚举不可重复结束")
  }

  func testSceneTerminationConsumesUnresolvedDisconnectOnlyOnce() throws {
    // 3104 单开暂停还有一次 runLoop 检查，双开播放在入队之后就没再采到检查。
    for checks in [1, 2] {
      let process = UUID()
      var gate = LukLyricsSceneDiscard(processSession: process)
      gate.activate("main", role: .windowApplication, observedOpen: true)
      let ticket = try XCTUnwrap(gate.beginCleanup("main", local: ("local", process, .active), retiring: []))
      XCTAssertEqual(gate.disconnect("main", role: .windowApplication, ids: ["local"]), .ready)
      let check = try XCTUnwrap(gate.pendingCheck)
      var endings = LukLyricsEndings()
      for _ in 0..<checks {
        XCTAssertNil(gate.closedScene(for: check, hasOpenWindow: true, hasConnectedWindow: false))
        XCTAssertFalse(endings.terminating)
      }
      // 已调用 end 的活动、代理本地句柄、系统通知才枚举到的活动均只能各认领一次。
      XCTAssertTrue(endings.claim("inFlight"))
      endings.terminating = true
      gate.invalidate()
      var calls = [String]()
      for listed in [["local", "inFlight"], [], ["local", "late"], ["late"]] {
        for id in listed where endings.claim(id) {
          calls.append(id)
          endings.finish(id)
        }
      }
      XCTAssertEqual(calls, ["local", "late"])
      XCTAssertNil(gate.closedScene(for: check, hasOpenWindow: false, hasConnectedWindow: false))
      XCTAssertTrue(gate.take("main", role: .windowApplication, current: ["local"]).isEmpty)
      XCTAssertTrue(gate.finishCleanup(ticket))
    }
  }

  func testSceneCleanupKeepsArchivedActivityUntilConfirmedOrReconnected() throws {
    let process = UUID()
    let local: LukLyricsSceneDiscard.Item = ("local", process, .active)
    var gate = LukLyricsSceneDiscard(processSession: process)
    XCTAssertNil(gate.beginCleanup("main", local: local, retiring: []))
    gate.activate("main", role: .windowApplication, observedOpen: true)
    XCTAssertNil(gate.beginCleanup("other", local: local, retiring: []))
    XCTAssertNil(gate.beginCleanup("main", local: ("old", UUID(), .active), retiring: []))
    XCTAssertNil(gate.beginCleanup("main", local: ("ended", process, .ended), retiring: []))
    XCTAssertNil(gate.beginCleanup("main", local: local, retiring: ["local"]))
    let first = try XCTUnwrap(gate.beginCleanup("main", local: local, retiring: []))
    XCTAssertNil(gate.beginCleanup("main", local: local, retiring: []))
    XCTAssertNil(gate.pendingCheck, "普通后台不能发起结束检查")
    XCTAssertTrue(gate.finishCleanup(first))
    let second = try XCTUnwrap(gate.beginCleanup("main", local: local, retiring: []))
    XCTAssertFalse(gate.finishCleanup(first))
    XCTAssertEqual(gate.cleanup?.ticket, second)
    gate.disconnect("main", role: .windowApplication, ids: ["local"])
    let check = try XCTUnwrap(gate.pendingCheck)
    XCTAssertNil(gate.closedScene(for: check, hasOpenWindow: true, hasConnectedWindow: false))
    gate.willConnect(role: .windowApplication)
    XCTAssertTrue(gate.finishCleanup(second))
    XCTAssertNil(gate.closedScene(for: check, hasOpenWindow: false, hasConnectedWindow: false))
    gate.activate("main", role: .windowApplication, observedOpen: true)
    let last = try XCTUnwrap(gate.beginCleanup("main", local: ("local", process, .stale), retiring: []))
    gate.disconnect("main", role: .windowApplication, ids: ["local"])
    let current = try XCTUnwrap(gate.pendingCheck)
    XCTAssertNil(gate.closedScene(for: current, hasOpenWindow: true, hasConnectedWindow: false))
    let closed = try XCTUnwrap(gate.closedScene(for: current, hasOpenWindow: false, hasConnectedWindow: false))
    XCTAssertEqual(gate.take(closed, role: .windowApplication, current: ["local"]), ["local"])
    XCTAssertEqual(gate.cleanup?.activity, "local", "清理任务需覆盖句柄分离后的结束请求")
    XCTAssertTrue(gate.finishCleanup(last))
    XCTAssertFalse(gate.finishCleanup(last))
    XCTAssertNil(gate.cleanup)
  }

  func testSceneDiscardChecksImmediatelyButPreservesAnArchivedOrReconnectedWindow() throws {
    var gate = LukLyricsSceneDiscard(processSession: UUID())
    let ids: Set<String> = ["local"]
    XCTAssertEqual(gate.disconnect("main", role: .windowApplication, ids: ids), .unrelated)
    gate.activate("main", role: .windowApplication)
    XCTAssertEqual(gate.disconnect("main", role: .windowApplication, ids: ids), .unobserved)
    XCTAssertNil(gate.pendingCheck)
    gate.activate("main", role: .windowApplication, observedOpen: true)
    XCTAssertEqual(gate.disconnect("main", role: .windowApplication, ids: []), .noActivity)
    for archived in [true, false] {
      gate.activate("main", role: .windowApplication)
      gate.observeBackground("main", open: ["main"])
      gate.observeBackground("main", open: [])
      XCTAssertNil(gate.pendingCheck)
      XCTAssertEqual(gate.disconnect("main", role: .windowApplication, ids: ids), .ready)
      let check = try XCTUnwrap(gate.pendingCheck)
      let scene = gate.closedScene(for: check, hasOpenWindow: archived, hasConnectedWindow: false)
      if archived {
        XCTAssertNil(scene)
        gate.willConnect(role: .windowApplication)
      } else {
        XCTAssertEqual(try XCTUnwrap(scene), "main")
        XCTAssertEqual(gate.take("main", role: .windowApplication, current: ids), ids)
      }
      XCTAssertNil(gate.closedScene(for: check, hasOpenWindow: false, hasConnectedWindow: false))
      XCTAssertTrue(gate.take("main", role: .windowApplication, current: ids).isEmpty)
    }
  }

  func testSceneDiscardRecoversLateRegistrationWithoutInferringForegroundFromBackground() throws {
    let process = UUID()
    let local: LukLyricsSceneDiscard.Item = ("current", process, .active)
    for foreground in [[], ["other"], ["main", "other"], ["main"]] as [[String]] {
      var gate = LukLyricsSceneDiscard(processSession: process)
      gate.observeWindows(foreground: foreground, open: ["main"])
      gate.observeBackground("main", open: ["main"])
      let ids = gate.ids(local: local, listed: [("previous", UUID(), .stale)], retiring: [])
      XCTAssertNil(gate.pendingCheck)
      gate.disconnect("main", role: .windowApplication, ids: ids)
      if foreground == ["main"] {
        let check = try XCTUnwrap(gate.pendingCheck)
        XCTAssertNil(gate.closedScene(for: check, hasOpenWindow: true, hasConnectedWindow: false))
        XCTAssertNil(gate.closedScene(for: check, hasOpenWindow: false, hasConnectedWindow: true))
        let scene = try XCTUnwrap(gate.closedScene(for: check, hasOpenWindow: false, hasConnectedWindow: false))
        XCTAssertEqual(gate.take(scene, role: .windowApplication, current: ids), ["current"])
      } else {
        XCTAssertNil(gate.pendingCheck)
        XCTAssertTrue(gate.take("main", role: .windowApplication, current: ids).isEmpty)
      }
    }

    var gate = LukLyricsSceneDiscard(processSession: process)
    gate.observeWindows(foreground: ["main"], open: [])
    gate.observeBackground("main", open: ["main"])
    gate.disconnect("main", role: .windowApplication, ids: ["current"])
    XCTAssertNotNil(gate.pendingCheck)
    gate.willConnect(role: .windowApplication)
    XCTAssertNil(gate.pendingCheck)
  }

  func testSceneDiscardRechecksConnectedForegroundDuringFirstBackgroundSecond() throws {
    // 3184 单开播放，原进程多次前后台，最后一次退后台后约 15 ms 断开。
    // 同一活动的代理和系统通知相隔约 0.03 ms，未见 willTerminate 和正式丢弃。
    let process = UUID()
    let local: LukLyricsSceneDiscard.Item = ("local", process, .active)
    let ids: Set<String> = ["local"]
    var gate = LukLyricsSceneDiscard(processSession: process)
    for _ in 0..<3 {
      gate.activate("main", role: .windowApplication)
      gate.observeWindows(foreground: ["main"], open: [])
      gate.observeBackground("main", open: [])
      let ticket = try XCTUnwrap(gate.beginCleanup("main", local: local, retiring: []))
      XCTAssertNil(gate.pendingCheck, "普通后台不能触发复查")
      XCTAssertTrue(gate.finishCleanup(ticket))
    }
    gate.activate("main", role: .windowApplication)
    gate.observeBackground("main", open: [])
    let ticket = try XCTUnwrap(gate.beginCleanup("main", local: local, retiring: []))
    XCTAssertEqual(gate.disconnect("main", role: .windowApplication, ids: ids), .ready)
    let check = try XCTUnwrap(gate.pendingCheck(for: "main"))
    XCTAssertNil(gate.closedScene(for: check, hasOpenWindow: false, hasConnectedWindow: true))
    XCTAssertNil(gate.closedScene(for: check, hasOpenWindow: true, hasConnectedWindow: false))
    XCTAssertEqual(gate.pendingCheck(for: "main"), check)
    let closed = try XCTUnwrap(gate.closedScene(for: check, hasOpenWindow: false, hasConnectedWindow: false))
    XCTAssertEqual(gate.take(closed, role: .windowApplication, current: ["local", "new"]), ids)
    XCTAssertTrue(gate.take(closed, role: .windowApplication, current: ids).isEmpty)
    XCTAssertTrue(gate.finishCleanup(ticket))
  }

  func testSceneConnectedFallbackRequiresTheSameLiveCleanupAndSingleHandle() throws {
    let process = UUID()
    let local: LukLyricsSceneDiscard.Item = ("local", process, .active)
    for foreground in [[], ["main", "other"], ["other"]] as [[String]] {
      var gate = LukLyricsSceneDiscard(processSession: process)
      gate.activate("main", role: .windowApplication)
      gate.observeWindows(foreground: foreground, open: [])
      XCTAssertNil(gate.beginCleanup("main", local: local, retiring: []))
    }
    for ids in [[], ["new"], ["local", "new"], ["local"]] as [Set<String>] {
      var gate = LukLyricsSceneDiscard(processSession: process)
      gate.observeWindows(foreground: ["main"], open: [])
      let ticket = try XCTUnwrap(gate.beginCleanup("main", local: local, retiring: []))
      gate.disconnect("main", role: .windowApplication, ids: ids)
      if ids == ["local"] {
        let check = try XCTUnwrap(gate.pendingCheck)
        var reconnect = gate
        reconnect.willConnect(role: .windowApplication)
        XCTAssertNil(reconnect.closedScene(for: check, hasOpenWindow: false, hasConnectedWindow: false))
        XCTAssertTrue(reconnect.take("main", role: .windowApplication, current: ids).isEmpty)
      } else {
        XCTAssertNil(gate.pendingCheck)
      }
      XCTAssertTrue(gate.finishCleanup(ticket))
      XCTAssertNil(gate.pendingCheck)
      XCTAssertEqual(gate.take("main", role: .windowApplication, current: ids), ids)
    }
    var gate = LukLyricsSceneDiscard(processSession: process)
    gate.observeWindows(foreground: ["main"], open: [])
    let ticket = try XCTUnwrap(gate.beginCleanup("main", local: local, retiring: []))
    XCTAssertTrue(gate.finishCleanup(ticket))
    XCTAssertEqual(gate.disconnect("main", role: .windowApplication, ids: ["local"]), .unobserved)
  }

  func testSceneDiscardKeepsOpenEvidenceForOneConnectionOnly() throws {
    let process = UUID()
    var gate = LukLyricsSceneDiscard(processSession: process)
    let ids = gate.ids(local: ("local", process, .active), listed: [], retiring: [])
    // 同一主窗口先进入前台再激活，第二次取到的集合不能抹掉第一次的观察。
    gate.activate("main", role: .windowApplication, observedOpen: true)
    gate.activate("main", role: .windowApplication, observedOpen: false)
    gate.disconnect("main", role: .windowApplication, ids: ids)
    let first = try XCTUnwrap(gate.pendingCheck)
    XCTAssertNil(gate.closedScene(for: first, hasOpenWindow: true, hasConnectedWindow: false))
    gate.willConnect(role: .windowApplication)
    gate.activate("main", role: .windowApplication)
    gate.disconnect("main", role: .windowApplication, ids: ids)
    XCTAssertNil(gate.pendingCheck)
    XCTAssertNil(gate.closedScene(for: first, hasOpenWindow: false, hasConnectedWindow: false))
    gate.activate("main", role: .windowApplication, observedOpen: true)
    gate.activate("other", role: .windowApplication)
    gate.disconnect("other", role: .windowApplication, ids: ids)
    XCTAssertNil(gate.pendingCheck)
  }
#endif

  func testSceneDiscardClosedRecheckRequiresObservedSessionAndNoReplacement() throws {
    let process = UUID()
    var gate = LukLyricsSceneDiscard(processSession: process)
    gate.activate("main", role: .windowApplication)
    gate.disconnect("main", role: .windowApplication, ids: ["activity"])
    XCTAssertNil(gate.pendingCheck)
    XCTAssertEqual(gate.take("main", role: .windowApplication, current: ["activity"]), ["activity"])

    func disconnect() throws -> UUID {
      gate.activate("main", role: .windowApplication, observedOpen: true)
      XCTAssertNil(gate.pendingCheck)
      gate.disconnect("main", role: .windowApplication, ids: ["activity", "handStopped", "old"])
      return try XCTUnwrap(gate.pendingCheck)
    }
    let first = try disconnect()
    XCTAssertNil(gate.closedScene(for: first, hasOpenWindow: true, hasConnectedWindow: false))
    XCTAssertNil(gate.closedScene(for: first, hasOpenWindow: false, hasConnectedWindow: true))
    gate.willConnect(role: .windowApplication)
    XCTAssertNil(gate.pendingCheck)
    let second = try disconnect()
    gate.activate("replacement", role: .windowApplication, observedOpen: true)
    XCTAssertNil(gate.closedScene(for: second, hasOpenWindow: false, hasConnectedWindow: false))

    let check = try disconnect()
    XCTAssertNil(gate.closedScene(for: first, hasOpenWindow: false, hasConnectedWindow: false))
    gate.willConnect(role: .init(rawValue: "PGPictureInPictureSceneSessionRole"))
    let scene = try XCTUnwrap(gate.closedScene(for: check, hasOpenWindow: false, hasConnectedWindow: false))
    let current = gate.ids(local: ("new", process, .active),
      listed: [("activity", process, .stale), ("handStopped", process, .active), ("old", UUID(), .active)],
      retiring: ["handStopped"])
    XCTAssertEqual(gate.take(scene, role: .windowApplication, current: current), ["activity"])
    XCTAssertNil(gate.pendingCheck)
    XCTAssertTrue(gate.take(scene, role: .windowApplication, current: current).isEmpty)
  }

#if LUK_G12_FIX && compiler(>=6.2)
  @MainActor
  func testSceneDiscardStartsEndBeforeReturningWithAnUpdateQueued() async throws {
    guard #available(iOS 26.0, *) else { throw XCTSkip("系统不支持立即启动任务") }
    var events = [String]()
    let update = Task { @MainActor in events.append("update.return") }
    let end = LukSystemLyricsPlugin.submitRetirement(onDiscard: true) {
      events.append("end.call")
      await update.value
      events.append("end.return")
    }
    XCTAssertEqual(events, ["end.call"])
    await end.value
    XCTAssertEqual(events, ["end.call", "update.return", "end.return"])

    let ordinary = LukSystemLyricsPlugin.submitRetirement(onDiscard: false) { events.append("stop") }
    XCTAssertEqual(events.last, "end.return")
    await ordinary.value
    XCTAssertEqual(events.last, "stop")
  }
#endif

#endif
  func testLyricsExpireWithoutFurtherCallbacksAndRenewOnTheNextPublication() throws {
    let anchor = Date(timeIntervalSinceReferenceDate: 900_000_000)
    let plan = LukLyricsSchedule(anchorDate: anchor, anchorPosition: 0, speed: 1, offset: 0,
      duration: 150, initialLine: "首句", title: "旧歌", artist: "歌手", lines: [
        .init(time: 0, text: "首句"), .init(time: 70, text: "终章"), .init(time: 110, text: "后续句"),
      ])
    for scheduled in [true, false] {
      let expiry = LukLyricsPublication.displayDeadline(at: anchor, scheduled: scheduled)
      let renewal = scheduled ? 15.0 : 10.0
      XCTAssertEqual(expiry.timeIntervalSince(anchor), scheduled ? 90 : 30)
      let before = anchor.addingTimeInterval(renewal - 0.01)
      XCTAssertEqual(LukLyricsPublication.displayDeadline(at: before, scheduled: scheduled), expiry)
      let renewed = LukLyricsPublication.displayDeadline(at: anchor.addingTimeInterval(renewal), scheduled: scheduled)
      XCTAssertEqual(renewed, expiry.addingTimeInterval(renewal))
      var state = LukLyricsActivity.ContentState(title: "旧歌", artist: "歌手", line: "首句", detail: "",
        playing: scheduled, displayUntil: expiry)
      if scheduled { state.lyricSchedule = try XCTUnwrap(plan.compressedData(for: state)) }
#if LUK_G10_FIX && LUK_G12_FIX
      var updates = LukLyricsPublication()
      updates.restore(state, staleDate: expiry)
      func deadline(_ date: Date, keep: Bool = true) -> Date {
        updates.nextDisplayDeadline(at: date, scheduled: scheduled, playing: scheduled, keepLyricsOnLock: keep)
      }
      XCTAssertEqual(deadline(before), expiry)
      XCTAssertEqual(deadline(anchor.addingTimeInterval(renewal)), renewed)
      XCTAssertEqual(deadline(expiry), expiry.addingTimeInterval(expiry.timeIntervalSince(anchor)))
      XCTAssertEqual(deadline(anchor.addingTimeInterval(-2)), expiry.addingTimeInterval(-2))
      let late = anchor.addingTimeInterval(renewal + 3.75)
      XCTAssertEqual(deadline(late), renewed.addingTimeInterval(3))
      XCTAssertEqual(deadline(late, keep: false), renewed)
      let changed = updates.nextDisplayDeadline(at: anchor.addingTimeInterval(2), scheduled: scheduled,
                                                 playing: !scheduled, keepLyricsOnLock: true)
      XCTAssertEqual(changed, expiry.addingTimeInterval(2))
#endif
      let data = try JSONEncoder().encode(state)
      let archived = try JSONDecoder().decode(LukLyricsActivity.ContentState.self, from: data)
      for columns in [nil, 2, 3, 4] as [Int?] {
        let fallback = columns == nil ? "打开播放器" : "♫"
        let parts = archived.displaySegments(at: anchor, columns: columns, isStale: true)
        XCTAssertEqual(parts.first?.text, "首句")
        XCTAssertEqual(parts.dropLast().last?.text, scheduled ? "终章" : "首句")
        XCTAssertEqual(parts.dropLast().last?.end, expiry)
        XCTAssertEqual(parts.last?.start, expiry)
        XCTAssertEqual(parts.last?.text, fallback)
        XCTAssertNil(parts.last?.end)
        XCTAssertEqual(archived.displaySegments(at: expiry, columns: columns).map(\.text), [fallback])
        XCTAssertEqual(archived.displaySegments(at: expiry.addingTimeInterval(200), columns: columns,
          isStale: true).map(\.text), [fallback])
        state.displayUntil = renewed
        XCTAssertEqual(state.displaySegments(at: expiry, columns: columns).first?.text, scheduled ? "终章" : "首句")
      }
    }
  }

  func testRetiredActivityContainsNoSongOrScheduledLyrics() {
    let final = LukLyricsActivity.ContentState.retired
    XCTAssertTrue(final.title.isEmpty && final.artist.isEmpty && final.line.isEmpty && final.detail.isEmpty)
    XCTAssertFalse(final.playing)
    XCTAssertNil(final.lyricSchedule)
    XCTAssertEqual(final.displaySegments(at: .now).first?.text, "打开播放器")
    XCTAssertEqual(final.displaySegments(at: .now, columns: 2).first?.text, "♫")
  }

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
    XCTAssertNil(content.lyricSchedule)
    XCTAssertNil(content.displayUntil)
    XCTAssertEqual(content.displaySegments(at: .distantFuture).first?.text, "当前句")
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

  func testVisibleLyricsHandoffIsBoundedAndIgnoresLateExpirations() throws {
    var handoff = LukLyricsHandoff()
    XCTAssertGreaterThan(LukLyricsHandoff.duration, 15)
    XCTAssertLessThanOrEqual(LukLyricsHandoff.duration, 25)
    let island = try XCTUnwrap(handoff.begin(.island))
    XCTAssertNil(handoff.begin(.island))
    XCTAssertNil(handoff.begin(.lockScreen))
    XCTAssertTrue(handoff.finish(expired: island))
    XCTAssertNil(handoff.begin(.lockScreen))
    XCTAssertFalse(handoff.finish())
    let wake = try XCTUnwrap(handoff.begin(.lockScreen))
    XCTAssertFalse(handoff.finish(expired: island))
    XCTAssertTrue(handoff.finish())
    XCTAssertFalse(handoff.finish(expired: wake))
    XCTAssertNotNil(handoff.begin(.lockScreen))
    XCTAssertTrue(handoff.finish())
    // 暂停时下拉，用户在通知中心点播放，恢复出样时只申请一次。
    let resumed = try XCTUnwrap(handoff.begin(.lockScreen))
    XCTAssertTrue(handoff.finish(expired: resumed))
    XCTAssertNil(handoff.begin(.lockScreen))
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

  @MainActor
  func testIslandMovesTheSameLineAndDoesNotMoveShortText() throws {
    func render(_ text: String, fraction: Double) throws -> Data {
      let state = LukLyricsActivity.ContentState(title: "", artist: "", line: text, detail: "", playing: true,
        islandMotion: .init(fraction: fraction, duration: 1))
      let view = LukIslandPage(state: state, sizeClass: .minimal)
      let renderer = ImageRenderer(content: view.foregroundStyle(.white))
      renderer.scale = 3
      let image = try XCTUnwrap(renderer.uiImage)
      return try XCTUnwrap(image.pngData())
    }
    let long = "最后一片 繁花遮住 泪滑落的脸"
    let middle = try render(long, fraction: 0.5)
    XCTAssertNotEqual(try render(long, fraction: 0), middle)
    XCTAssertNotEqual(try render(long, fraction: 1), middle)
    XCTAssertEqual(try render("前奏", fraction: 0), try render("前奏", fraction: 1))
  }

  func testIslandMotionUsesMeasuredLineAndStopsAtPauseOrSeek() throws {
    var timeline = LukLyricsTimeline()
    let words = "忘不掉的依赖无处不在"
    var packet: [String: Any] = ["key": "同曲", "speed": 1.0, "measuredLyrics": true, "lines": [
      ["time": 2.0, "text": words], ["time": 8.0, "text": "第二句"]]]
    func motion(_ position: Double, speed: Double = 1) throws -> LukLyricsActivity.IslandMotion {
      packet["revision"] = timeline.revision + 1
      packet["position"] = position
      packet["speed"] = speed
      XCTAssertTrue(timeline.update(packet, now: 100))
      let row = timeline.activityDisplay(at: 140)
      XCTAssertEqual(row.line, words)
      return try XCTUnwrap(timeline.islandMotion(for: row, at: 140))
    }
    XCTAssertEqual(try motion(2).fraction, 0)
    let start = try motion(2.35)
    XCTAssertEqual(try motion(2.67), start)
    XCTAssertEqual(try motion(3.2), start)
    XCTAssertGreaterThan(start.duration, 1.4)
    XCTAssertGreaterThan(start.duration, 0)
    XCTAssertLessThanOrEqual(start.duration, 2)
    XCTAssertGreaterThan(try motion(4.1).fraction, start.fraction)
    XCTAssertEqual(try motion(7.97).fraction, 1)
    let paused = try motion(5, speed: 0)
    XCTAssertEqual(paused.duration, 0)
    XCTAssertEqual(paused.fraction, 0.5, accuracy: 0.01)
    XCTAssertLessThan(try motion(2.5, speed: 0).fraction, paused.fraction)
    let intro = LukLyricsDisplay(line: "前奏", detail: "", highlightedLength: nil)
    XCTAssertNil(timeline.islandMotion(for: intro, at: 140))
  }

  func testIslandEntrySurvivesMergedFirstFrameAndRepeatedLines() throws {
    var timeline = LukLyricsTimeline()
    var packet: [String: Any] = ["key": "同曲", "measuredLyrics": true, "lines": [
      ["time": 0.0, "text": "让时空倒流"], ["time": 1.6, "text": "让时空倒流"],
      ["time": 2.4, "text": "倒流"], ["time": 3.0, "text": "倒流"]]]
    func motion(_ position: Double, speed: Double = 1) throws -> LukLyricsActivity.IslandMotion {
      packet["revision"] = timeline.revision + 1
      packet["position"] = position
      packet["speed"] = speed
      XCTAssertTrue(timeline.update(packet, now: 100))
      let row = timeline.activityDisplay(at: 140)
      return try XCTUnwrap(timeline.islandMotion(for: row, at: 140))
    }
    let entry = try motion(0.2)
    XCTAssertEqual(entry.lineIndex, 0)
    XCTAssertEqual(entry.startFraction, 0)
    XCTAssertGreaterThan(entry.fraction, 0)
    XCTAssertLessThan(entry.fraction, 1)
    XCTAssertLessThanOrEqual(entry.duration, 0.8)
    let tail = try motion(1.1)
    XCTAssertEqual(tail.startFraction, entry.fraction)
    XCTAssertEqual(tail.fraction, 1)
    let paused = try motion(1.2, speed: 0)
    XCTAssertEqual(paused.fraction, 0.75, accuracy: 0.001)
    XCTAssertEqual(paused.duration, 0)
    XCTAssertNil(paused.startFraction)
    let repeated = try motion(1.8)
    XCTAssertEqual(repeated.lineIndex, 1)
    XCTAssertEqual(repeated.startFraction, 0)
    XCTAssertLessThan(repeated.fraction, 1)
    let short = try motion(2.4)
    XCTAssertEqual(short.duration, 0)
    XCTAssertEqual(short.lineIndex, 2)
    XCTAssertEqual(try motion(3).lineIndex, 3)
  }

  @MainActor
  func testHiddenDesktopHasNoBottomTargetDuringForegroundTransition() {
    let safe = CGRect(x: 0, y: 59, width: 390, height: 751)
    let size = LukLyricsPicture.desktopSize
    let hidden = LukLyricsPicture.desktopCanvasFrame(in: safe, size: size, bottomAligned: false)
    let visible = LukLyricsPicture.desktopCanvasFrame(in: safe, size: size, bottomAligned: true)
    XCTAssertEqual(hidden.minY, safe.minY + 8)
    XCTAssertEqual(hidden.size, visible.size)
    XCTAssertEqual(visible.maxY, safe.maxY - 8, accuracy: 0.001)
    XCTAssertTrue(safe.contains(hidden))
    XCTAssertTrue(safe.contains(visible))
    XCTAssertTrue(LukLyricsPicture.shouldReturnOnForeground(hidden: true, state: .background))
    XCTAssertTrue(LukLyricsPicture.shouldReturnOnForeground(hidden: true, state: .foregroundInactive))
    XCTAssertFalse(LukLyricsPicture.shouldReturnOnForeground(hidden: false, state: .foregroundInactive))
    XCTAssertTrue(LukLyricsPicture.shouldReturnOnForeground(hidden: false, state: .foregroundActive))
  }

  @MainActor
  func testHiddenDesktopKeepsItsVideoLayerBelowThePlayer() {
    let window = UIView(frame: CGRect(x: 0, y: 0, width: 390, height: 844))
    let player = UIView(frame: window.bounds)
    window.addSubview(player)
    let canvas = UIView(frame: CGRect(x: 12, y: 750, width: 366, height: 42))
    for hidden in [true, false, true] {
      canvas.isHidden = true
      LukLyricsPicture.placeDesktopCanvas(canvas, in: window, behindPlayer: hidden)
      XCTAssertTrue(window.subviews.last === (hidden ? player : canvas))
      XCTAssertTrue(canvas.superview === window)
      XCTAssertFalse(canvas.isHidden)
      XCTAssertEqual(canvas.alpha, 1)
      XCTAssertEqual(canvas.bounds.height, 42)
      XCTAssertEqual(window.subviews.count, 2)
    }
  }

  @MainActor
  func testDesktopReturnPreservesSessionExceptForExplicitClose() {
    typealias Picture = LukLyricsPicture
    for state in [UIScene.ActivationState.foregroundInactive, .foregroundActive, .background] {
      XCTAssertEqual(Picture.shouldRestoreInline(hidden: true, state: state,
        restoring: false, closeRequested: false), state != .background)
      XCTAssertTrue(Picture.shouldRestoreInline(hidden: true, state: state,
        restoring: true, closeRequested: false))
      XCTAssertFalse(Picture.shouldRestoreInline(hidden: true, state: state,
        restoring: true, closeRequested: true))
      XCTAssertFalse(Picture.shouldRestoreInline(hidden: false, state: state,
        restoring: false, closeRequested: false))
    }
  }

  @MainActor
  func testHiddenDesktopForegroundReturnSkipsPictureInPictureRestoreAnimation() {
    typealias Picture = LukLyricsPicture
    XCTAssertFalse(Picture.shouldRestorePictureInPictureUserInterface(hidden: true,
      state: .foregroundActive, restoring: true, closeRequested: false))
    XCTAssertFalse(Picture.shouldRestorePictureInPictureUserInterface(hidden: true,
      state: .foregroundInactive, restoring: false, closeRequested: false))
    XCTAssertFalse(Picture.shouldRestorePictureInPictureUserInterface(hidden: true,
      state: .background, restoring: true, closeRequested: false))
    XCTAssertTrue(Picture.shouldRestorePictureInPictureUserInterface(hidden: true,
      state: .background, restoring: false, closeRequested: false))
    XCTAssertTrue(Picture.shouldRestorePictureInPictureUserInterface(hidden: false,
      state: .foregroundActive, restoring: true, closeRequested: false))
    XCTAssertTrue(Picture.shouldRestorePictureInPictureUserInterface(hidden: true,
      state: .foregroundActive, restoring: true, closeRequested: true))
  }

  @MainActor
  func testDesktopCloseHandlesMissingCallbackAndRestoration() {
    typealias Picture = LukLyricsPicture
    XCTAssertEqual(Picture.closeAction(restore: true, active: true, retried: false), .retry)
    XCTAssertEqual(Picture.closeAction(restore: true, active: true, retried: true), .release)
    XCTAssertEqual(Picture.closeAction(restore: true, active: false, retried: true), .resumeInline)
    XCTAssertEqual(Picture.closeAction(restore: false, active: false, retried: false), .release)
    XCTAssertEqual(Picture.closeAction(restore: false, active: true, retried: true), .release)
  }

  func testIslandMotionAcceptsPreviousActivityPayload() throws {
    let old = Data(#"{"fraction":0.5,"duration":1.25}"#.utf8)
    let motion = try JSONDecoder().decode(LukLyricsActivity.IslandMotion.self, from: old)
    XCTAssertEqual(motion, .init(fraction: 0.5, duration: 1.25))
    XCTAssertNil(motion.startFraction)
    XCTAssertNil(motion.lineIndex)
  }

  func testCurrentLyricsReplacePendingMotionOnRefreshOrLineChange() throws {
    let old = LukLyricsActivity.ContentState(title: "歌", artist: "", line: "开头版权信息", detail: "", playing: true,
      islandMotion: .init(fraction: 0.4, duration: 1))
    var updates = LukLyricsPublication()
    let time = Date(timeIntervalSince1970: 100)
    let pending = try XCTUnwrap(updates.request(old, staleDate: nil, reported: old, reportedDate: nil, now: time))
    var next = old
    next.line = "最后一片 繁花遮住 泪滑落的脸"
    let current = try XCTUnwrap(updates.request(next, staleDate: nil, reported: old, reportedDate: nil, now: time))
    let resumed = try XCTUnwrap(updates.request(next, staleDate: nil, reported: old, reportedDate: nil,
                                                now: time.addingTimeInterval(0.5), force: true))
    updates.finish(current)
    updates.finish(pending)
    XCTAssertNil(updates.committed)
    updates.finish(resumed)
    XCTAssertEqual(updates.committed, next)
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

  func testPullDownDoesNotHoldNewMotionForFiveSeconds() throws {
    var updates = LukLyricsPublication()
    let time = Date(timeIntervalSince1970: 100)
    let first = LukLyricsActivity.ContentState(title: "同曲", artist: "", line: "等一首歌的时间", detail: "", playing: true,
      islandMotion: .init(fraction: 0, duration: 0, lineIndex: 3))
    let old = try XCTUnwrap(updates.request(first, staleDate: nil, reported: first, reportedDate: nil, now: time, force: true))
    var next = first
    next.islandMotion = .init(fraction: 0.5, duration: 0.75, startFraction: 0.25, lineIndex: 3)
    XCTAssertNil(updates.request(next, staleDate: nil, reported: first, reportedDate: nil, now: time.addingTimeInterval(0.5)))
    XCTAssertNil(updates.request(first, staleDate: nil, reported: first, reportedDate: nil, now: time.addingTimeInterval(1)))
    let ticket = try XCTUnwrap(updates.request(next, staleDate: nil, reported: first, reportedDate: nil,
                                             now: time.addingTimeInterval(1)))
    updates.finish(ticket)
    updates.finish(old)
    XCTAssertEqual(updates.committed, next)
  }

  func testRepeatedShortLyricsCanReplaceAnUnfinishedUpdate() throws {
    var updates = LukLyricsPublication()
    let time = Date(timeIntervalSince1970: 100)
    let first = LukLyricsActivity.ContentState(title: "同曲", artist: "", line: "回去", detail: "", playing: true,
      islandMotion: .init(fraction: 0, duration: 0, lineIndex: 3))
    let old = try XCTUnwrap(updates.request(first, staleDate: nil, reported: first, reportedDate: nil, now: time))
    var current = first
    current.islandMotion?.lineIndex = 4
    let next = try XCTUnwrap(updates.request(current, staleDate: nil, reported: first, reportedDate: nil,
                                             now: time.addingTimeInterval(0.6)))
    updates.finish(old)
    XCTAssertNil(updates.committed)
    updates.finish(next)
    XCTAssertEqual(updates.committed, current)
    updates.finish(old)
    XCTAssertEqual(updates.committed, current)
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

  @MainActor
  func testDesktopLyricsCustomStyleClampsSizeAndRendersBackground() throws {
    let picture = LukLyricsPicture()
    XCTAssertEqual(picture.desktopFrameSize, LukLyricsPicture.desktopSize)

    picture.setDesktopStyle([
      "backgroundColor": NSNumber(value: UInt32(0xff291c24)),
      "scale": NSNumber(value: 0.8),
    ])
    XCTAssertEqual(picture.desktopFrameSize, CGSize(width: 1080, height: 76))

    let timed = LukLyricsDisplay(line: "已唱未唱", detail: "", highlightedLength: 2)
    let colored = picture.desktopText(timed, cursor: 0)
    let current = try XCTUnwrap(colored.attribute(.foregroundColor, at: 0, effectiveRange: nil) as? UIColor)
    let remaining = try XCTUnwrap(colored.attribute(.foregroundColor, at: 2, effectiveRange: nil) as? UIColor)
    let darkBackground = UIColor(red: CGFloat(41) / 255, green: CGFloat(28) / 255,
      blue: CGFloat(36) / 255, alpha: 1)
    XCTAssertGreaterThan(Self.desktopContrast(current, against: darkBackground), 4.5)
    XCTAssertGreaterThan(Self.desktopContrast(remaining, against: darkBackground), 4.5)

    let darkImage = UIGraphicsImageRenderer(size: picture.desktopFrameSize).image { _ in
      picture.drawDesktopRow(timed, cursor: 0, in: CGRect(origin: .zero, size: picture.desktopFrameSize))
    }
    let darkPixel = try Self.desktopPixel(darkImage, x: 0, y: 0)
    XCTAssertEqual(darkPixel.0, 41)
    XCTAssertEqual(darkPixel.1, 28)
    XCTAssertEqual(darkPixel.2, 36)
    XCTAssertEqual(darkPixel.3, 255)

    picture.setDesktopStyle([
      "backgroundColor": NSNumber(value: UInt32(0xffffffff)),
      "scale": NSNumber(value: 1.3),
    ])
    XCTAssertEqual(picture.desktopFrameSize, CGSize(width: 1080, height: 124))

    let bright = picture.desktopText(timed, cursor: 0)
    let brightCurrent = try XCTUnwrap(bright.attribute(.foregroundColor, at: 0, effectiveRange: nil) as? UIColor)
    let brightRemaining = try XCTUnwrap(bright.attribute(.foregroundColor, at: 2, effectiveRange: nil) as? UIColor)
    XCTAssertTrue(Self.desktopColor(brightCurrent, isNear: .black))
    XCTAssertGreaterThan(Self.desktopLuminance(brightRemaining), Self.desktopLuminance(brightCurrent))
    XCTAssertGreaterThan(Self.desktopContrast(brightRemaining, against: .white), 4.5)

    let brightImage = UIGraphicsImageRenderer(size: picture.desktopFrameSize).image { _ in
      picture.drawDesktopRow(timed, cursor: 0, in: CGRect(origin: .zero, size: picture.desktopFrameSize))
    }
    let brightPixel = try Self.desktopPixel(brightImage, x: 0, y: 0)
    XCTAssertEqual(brightPixel.0, 255)
    XCTAssertEqual(brightPixel.1, 255)
    XCTAssertEqual(brightPixel.2, 255)
    XCTAssertEqual(brightPixel.3, 255)

    // 六种预设色和深浅字色切换两侧的自定义背景。
    let presets: [UInt32] = [0x291c24, 0x000000, 0x285895, 0x7050ab, 0xad4375, 0x186a59]
    for rgb in presets + [0x707070, 0x747474, 0x757575, 0x767676, 0x808080, 0x909090] {
      picture.setDesktopStyle(["backgroundColor": NSNumber(value: 0xff000000 | rgb)])
      let text = picture.desktopText(timed, cursor: 0)
      let sung = try XCTUnwrap(text.attribute(.foregroundColor, at: 0, effectiveRange: nil) as? UIColor)
      let pending = try XCTUnwrap(text.attribute(.foregroundColor, at: 2, effectiveRange: nil) as? UIColor)
      let background = UIColor(red: CGFloat(rgb >> 16) / 255, green: CGFloat((rgb >> 8) & 255) / 255,
        blue: CGFloat(rgb & 255) / 255, alpha: 1)
      XCTAssertGreaterThan(Self.desktopContrast(sung, against: background), 4.5, String(rgb, radix: 16))
      XCTAssertGreaterThan(Self.desktopContrast(pending, against: background), 4.5, String(rgb, radix: 16))
      let tolerance: CGFloat = presets.contains(rgb) ? 0.6 : 0.1
      XCTAssertFalse(Self.desktopColor(sung, isNear: pending, tolerance: tolerance), String(rgb, radix: 16))
    }
  }

  @MainActor
  func testDesktopLyricsUntimedTextUsesOneColorAndKeepsGraphemes() throws {
    let picture = LukLyricsPicture()
    picture.setDesktopStyle(["backgroundColor": NSNumber(value: UInt32(0xff000000)), "scale": 1.0])
    let family = "👩‍👩‍👧‍👦"
    let row = LukLyricsDisplay(line: "未定时\(family)歌词", detail: "", highlightedLength: nil)
    let text = picture.desktopText(row, cursor: 0)
    XCTAssertEqual(text.string, row.line)
    XCTAssertEqual(text.length, row.line.utf16.count)
    let first = try XCTUnwrap(text.attribute(.foregroundColor, at: 0, effectiveRange: nil) as? UIColor)
    let last = try XCTUnwrap(text.attribute(.foregroundColor, at: text.length - 1, effectiveRange: nil) as? UIColor)
    XCTAssertTrue(Self.desktopColor(first, isNear: last))

    let image = UIGraphicsImageRenderer(size: picture.desktopFrameSize).image { _ in
      picture.drawDesktopRow(row, cursor: 0, in: CGRect(origin: .zero, size: picture.desktopFrameSize))
    }
    let renderedImage = try XCTUnwrap(image.cgImage)
    let width = renderedImage.width
    let height = renderedImage.height
    XCTAssertGreaterThan(width, height * 8)
  }

  private static func desktopColor(_ color: UIColor, isNear other: UIColor, tolerance: CGFloat = 0.02) -> Bool {
    var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
    var rr: CGFloat = 0, gg: CGFloat = 0, bb: CGFloat = 0, aa: CGFloat = 0
    guard color.getRed(&r, green: &g, blue: &b, alpha: &a),
          other.getRed(&rr, green: &gg, blue: &bb, alpha: &aa) else { return false }
    return abs(r - rr) <= tolerance && abs(g - gg) <= tolerance && abs(b - bb) <= tolerance
      && abs(a - aa) <= tolerance
  }

  private static func desktopLuminance(_ color: UIColor) -> CGFloat {
    var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
    guard color.getRed(&r, green: &g, blue: &b, alpha: &a) else { return 0 }
    return 0.2126 * r + 0.7152 * g + 0.0722 * b
  }

  private static func desktopContrast(_ foreground: UIColor, against background: UIColor) -> CGFloat {
    func luminance(_ color: UIColor) -> CGFloat {
      var red: CGFloat = 0, green: CGFloat = 0, blue: CGFloat = 0, alpha: CGFloat = 0
      guard color.getRed(&red, green: &green, blue: &blue, alpha: &alpha) else { return 0 }
      func linear(_ value: CGFloat) -> CGFloat {
        value <= 0.04045 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4)
      }
      return 0.2126 * linear(red) + 0.7152 * linear(green) + 0.0722 * linear(blue)
    }
    let first = luminance(foreground), second = luminance(background)
    return (max(first, second) + 0.05) / (min(first, second) + 0.05)
  }

  private static func desktopPixel(_ image: UIImage, x: Int, y: Int) throws -> (UInt8, UInt8, UInt8, UInt8) {
    let source = try XCTUnwrap(image.cgImage)
    let width = source.width, height = source.height
    let context = try XCTUnwrap(CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
      bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
    context.draw(source, in: CGRect(x: 0, y: 0, width: width, height: height))
    let bytes = try XCTUnwrap(context.data).assumingMemoryBound(to: UInt8.self)
    let offset = (y * width + x) * 4
    return (bytes[offset], bytes[offset + 1], bytes[offset + 2], bytes[offset + 3])
  }

  func testDesktopRendersCurrentWordOnSameBoundedClockAsPlayer() throws {
    var timeline = LukLyricsTimeline()
    let rows: [[String: Any]] = [
      ["time": 2.0, "text": "甲乙丙丁", "estimated": true, "words": [
        ["word": "甲乙丙丁", "start": 2.0, "duration": 2.0],
      ]],
      ["time": 14.0, "text": "甲乙丙丁", "words": [["word": "甲乙丙丁", "start": 14.0, "duration": 2.0]]],
      ["time": 16.0, "text": "尾句"],
    ]
    var packet: [String: Any] = ["key": "同曲", "duration": 21.0, "offset": 0.25, "position": 2.15,
      "speed": 1.0, "desktopRenderMode": "estimated", "measuredLyrics": true, "lines": rows]
    func sample() {
      packet["revision"] = timeline.revision + 1
      XCTAssertTrue(timeline.update(packet, now: 10))
    }
    func progress(_ elapsed: Double) throws -> Double {
      let row = timeline.activityDisplay(at: 10 + elapsed)
      return try XCTUnwrap(timeline.desktopProgress(for: row, at: 10 + elapsed))
    }
    sample()
    XCTAssertEqual(try progress(0), 0.8, accuracy: 0.0001)
    XCTAssertEqual(try progress(0.2), 1.2, accuracy: 0.0001)
    XCTAssertEqual(try progress(1), 1.3, accuracy: 0.0001)
    let motion = try XCTUnwrap(timeline.islandMotion(for: timeline.activityDisplay(at: 10), at: 10))
    XCTAssertLessThan(motion.fraction, 0.25, "估算字时只服务于横条，保持原岛上滚动区间")
    packet.removeValue(forKey: "lines")
    packet.removeValue(forKey: "desktopRenderMode")
    packet["desktopPosition"] = 2.33
    sample()
    XCTAssertEqual(try progress(0), 1.16, accuracy: 0.0001)
    XCTAssertEqual(try progress(0.2), 1.3, accuracy: 0.0001)
    packet["desktopPosition"] = 2.4
    packet["speed"] = 0.0
    sample()
    XCTAssertEqual(try progress(1), 1.3, accuracy: 0.0001)
    packet.removeValue(forKey: "desktopPosition")
    packet["speed"] = 1.0
    packet["position"] = 13.70
    sample()
    XCTAssertEqual(try progress(0.2), 4, "同文重唱须等实测换句")
    packet["position"] = 13.75
    packet["speed"] = 2.0
    sample()
    XCTAssertEqual(try progress(0.2), 0.8, accuracy: 0.0001)
    packet["speed"] = 0.0
    packet["position"] = 2.0
    sample()
    XCTAssertEqual(try progress(1), 0.5)
    packet["desktopRenderMode"] = "line"
    packet["lines"] = rows
    packet["position"] = 14.0
    sample()
    XCTAssertNil(timeline.desktopDisplay(at: 10).highlightedLength)
    XCTAssertNotNil(timeline.activityDisplay(at: 10).highlightedLength)
    XCTAssertNil(timeline.desktopProgress(for: timeline.activityDisplay(at: 10), at: 10))
    packet["desktopRenderMode"] = "timed"
    packet["position"] = 17.0
    sample()
    XCTAssertNil(timeline.desktopProgress(for: timeline.activityDisplay(at: 10), at: 10))
  }

  func testDesktopSweepUsesMeasuredWordsPausesGapsAndWholeCharacters() throws {
    var timeline = LukLyricsTimeline()
    let family = "👩‍👩‍👧‍👦"
    let lines: [[String: Any]] = [
      ["time": 2.0, "text": "听\(family)  好", "words": [
        ["word": "听\(family)", "start": 2.25, "duration": 1.0],
        ["word": "好", "start": 4.0, "duration": 0.5],
      ]],
      ["time": 6.0, "text": "普通歌词"], ["time": 10.0, "text": "最后"],
    ]
    func progress(_ position: Double, speed: Double = 1) throws -> Double {
      XCTAssertTrue(timeline.update(["key": "同曲", "position": position, "duration": 12.0,
        "revision": timeline.revision + 1, "speed": speed, "measuredLyrics": true, "lines": lines], now: 10))
      return try XCTUnwrap(timeline.desktopProgress(for: timeline.activityDisplay(at: 100), at: 100))
    }
    XCTAssertEqual(try progress(2), 0)
    XCTAssertEqual(try progress(2.5), 0.5)
    XCTAssertEqual(try progress(3.0), 1.5)
    XCTAssertEqual(try progress(3.75), 2)
    XCTAssertEqual(try progress(4.25), 3.5)
    XCTAssertEqual(try progress(4.75), 4)
    XCTAssertEqual(try progress(8, speed: 0), 2)
    XCTAssertEqual(try progress(6.5, speed: 0), 0.5)
    XCTAssertEqual(try progress(11), 1)
    XCTAssertTrue(timeline.update(["key": "纯文本", "position": 3.0, "duration": 150.0,
      "revision": timeline.revision + 1, "lines": [["time": 0.0, "text": "无时间戳"]]], now: 10))
    XCTAssertNil(timeline.desktopProgress(for: timeline.activityDisplay(at: 10), at: 10))
  }

  @MainActor
  func testDesktopSweepRendersPartialGlyphAndScrollsPastTheFirstWindow() throws {
    let picture = LukLyricsPicture()
    let rect = CGRect(origin: .zero, size: picture.desktopFrameSize)
    let renderer = UIGraphicsImageRenderer(size: rect.size)
    func image(_ progress: Double) throws -> Data {
      let result = renderer.image { _ in
        picture.drawDesktopSweep("春天" + String(repeating: "一", count: 23) + "结尾", progress: progress, in: rect)
      }
      return try XCTUnwrap(result.pngData())
    }
    XCTAssertNotEqual(try image(0), try image(0.5))
    XCTAssertNotEqual(try image(0.5), try image(1))
    XCTAssertNotEqual(try image(15), try image(27))
  }

  func testScheduledLyricsFollowSongTimeAndFreezeWhenPaused() throws {
    let anchor = Date(timeIntervalSince1970: 1_000)
    let schedule = LukLyricsSchedule(anchorDate: anchor, anchorPosition: 2, speed: 1,
      offset: 0, duration: 20, initialLine: "前奏", title: "歌名", artist: "歌手", lines: [
        .init(time: 2, text: "ABCDEFGHIJ"), .init(time: 8, text: "下一句"),
      ])

    XCTAssertEqual(schedule.line(at: anchor), "ABCDEFGHIJ")
    XCTAssertEqual(schedule.line(at: anchor.addingTimeInterval(6)), "下一句")
    XCTAssertEqual(try XCTUnwrap(schedule.nextUpdate(after: anchor, columns: nil)),
                   anchor.addingTimeInterval(6))
    XCTAssertEqual(schedule.islandWindow(at: anchor, columns: 3), "ABC")
    XCTAssertEqual(schedule.islandWindow(at: anchor.addingTimeInterval(1), columns: 3), "BCD")
    let firstScroll = try XCTUnwrap(schedule.nextUpdate(after: anchor, columns: 3))
    XCTAssertEqual(firstScroll.timeIntervalSince(anchor), 6.0 / 8.0, accuracy: 0.000001)
    let beforeFirstScroll = Self.previousRepresentableDate(before: firstScroll)
    let afterFirstScroll = Self.nextRepresentableDate(after: firstScroll)
    XCTAssertEqual(schedule.islandWindow(at: beforeFirstScroll, columns: 3), "ABC")
    XCTAssertEqual(schedule.islandWindow(at: firstScroll, columns: 3), "BCD")
    XCTAssertEqual(schedule.islandWindow(at: afterFirstScroll, columns: 3), "BCD")
    XCTAssertEqual(schedule.nextUpdate(after: beforeFirstScroll, columns: 3), firstScroll)
    XCTAssertEqual(schedule.previousUpdate(before: firstScroll, columns: 3), beforeFirstScroll)
    XCTAssertNil(schedule.previousUpdate(before: beforeFirstScroll, columns: 3))
    let secondScroll = try XCTUnwrap(schedule.nextUpdate(after: firstScroll, columns: 3))
    XCTAssertGreaterThan(secondScroll, firstScroll)
    XCTAssertEqual(secondScroll.timeIntervalSince(anchor), 12.0 / 8.0, accuracy: 0.000001)

    let paused = LukLyricsSchedule(anchorDate: schedule.anchorDate, anchorPosition: schedule.anchorPosition,
      speed: 0, offset: schedule.offset, duration: schedule.duration, initialLine: schedule.initialLine,
      title: schedule.title, artist: schedule.artist, lines: schedule.lines,
      truncatedAt: schedule.truncatedAt)
    XCTAssertEqual(paused.line(at: anchor.addingTimeInterval(60)), "ABCDEFGHIJ")
    XCTAssertNil(paused.nextUpdate(after: anchor, columns: nil))
    XCTAssertNil(paused.previousUpdate(before: anchor.addingTimeInterval(60), columns: 3))
  }

  func testScheduledLyricsUseDateBoundariesWithSpeedOffsetAndDuration() throws {
    let anchor = Date(timeIntervalSince1970: 1_800_000_000)
    let schedule = LukLyricsSchedule(anchorDate: anchor, anchorPosition: 2, speed: 2,
      offset: 0.5, duration: 12, initialLine: "前奏", title: "歌名", artist: "歌手", lines: [
        .init(time: 2, text: "ABCDEFGHIJ"), .init(time: 12, text: "下一句"),
      ])

    let firstScroll = try XCTUnwrap(schedule.nextUpdate(after: anchor, columns: 3))
    XCTAssertEqual(schedule.islandWindow(at: Self.previousRepresentableDate(before: firstScroll),
      columns: 3), "ABC")
    XCTAssertEqual(schedule.islandWindow(at: firstScroll, columns: 3), "BCD")
    XCTAssertEqual(schedule.line(at: Self.previousRepresentableDate(before: firstScroll)), "ABCDEFGHIJ")

    let secondLine = try XCTUnwrap(schedule.nextUpdate(after: anchor, columns: nil))
    XCTAssertEqual(secondLine.timeIntervalSince(anchor), 4.75, accuracy: 0.000001)
    XCTAssertEqual(schedule.line(at: Self.previousRepresentableDate(before: secondLine)), "ABCDEFGHIJ")
    XCTAssertEqual(schedule.line(at: secondLine), "下一句")
    XCTAssertEqual(schedule.line(at: Self.nextRepresentableDate(after: secondLine)), "下一句")
    XCTAssertEqual(schedule.nextUpdate(after: Self.previousRepresentableDate(before: secondLine), columns: nil), secondLine)
    XCTAssertEqual(schedule.previousUpdate(before: secondLine, columns: nil),
      Self.previousRepresentableDate(before: secondLine))

    let finalLine = LukLyricsSchedule(anchorDate: anchor, anchorPosition: 2, speed: 1,
      offset: 0, duration: 5, initialLine: "前奏", title: "歌名", artist: "歌手", lines: [
        .init(time: 2, text: "ABCDEFGHIJ"),
      ])
    let durationBoundary = anchor.addingTimeInterval(3)
    let lastWindow = anchor.addingTimeInterval(3 * 7.0 / 8.0)
    XCTAssertEqual(finalLine.nextUpdate(after: anchor.addingTimeInterval(2.5), columns: 3), lastWindow)
    XCTAssertEqual(finalLine.islandWindow(at: lastWindow, columns: 3), "HIJ")
    XCTAssertEqual(finalLine.islandWindow(at: durationBoundary, columns: 3), "HIJ")
    XCTAssertNil(finalLine.nextUpdate(after: durationBoundary, columns: 3))
    XCTAssertEqual(finalLine.previousUpdate(before: durationBoundary, columns: 3),
      Self.previousRepresentableDate(before: lastWindow))
  }

  func testScheduledIslandShowsLastCharacterBeforeNextLineOrTruncation() {
    let anchor = Date(timeIntervalSince1970: 1_800_000_000)
    let first = LukLyricsSchedule.Line(time: 0, text: "一二三四五")
    for truncated in [false, true] {
      let schedule = LukLyricsSchedule(anchorDate: anchor, anchorPosition: 0, speed: 1,
        offset: 0, duration: 60, initialLine: "前奏", title: "歌名", artist: "",
        lines: truncated ? [first] : [first, .init(time: 4, text: "下一句")],
        truncatedAt: truncated ? 4 : nil)
      XCTAssertEqual(schedule.islandWindow(at: anchor, columns: 4), "一二三四")
      XCTAssertEqual(schedule.nextUpdate(after: anchor, columns: 4), anchor.addingTimeInterval(2))
      XCTAssertEqual(schedule.islandWindow(at: anchor.addingTimeInterval(3.99), columns: 4), "二三四五")
      XCTAssertEqual(schedule.line(at: anchor.addingTimeInterval(4)), truncated ? "歌名" : "下一句")
    }
  }

  func testScheduledLyricsTruncationUsesTheSameDateBoundary() throws {
    let anchor = Date(timeIntervalSince1970: 1_800_000_000)
    let truncation = LukLyricsSchedule(anchorDate: anchor, anchorPosition: 2, speed: 1,
      offset: 0, duration: 20, initialLine: "前奏", title: "歌名", artist: "歌手", lines: [
        .init(time: 2, text: "当前句"),
      ], truncatedAt: 8)
    let boundary = anchor.addingTimeInterval(6)

    XCTAssertEqual(truncation.line(at: Self.previousRepresentableDate(before: boundary)), "当前句")
    XCTAssertEqual(truncation.line(at: boundary), "歌名 · 歌手")
    XCTAssertEqual(truncation.islandWindow(at: Self.previousRepresentableDate(before: boundary), columns: 3), "当前句")
    XCTAssertEqual(truncation.islandWindow(at: boundary, columns: 3), "歌名 ")
    XCTAssertEqual(truncation.nextUpdate(after: Self.previousRepresentableDate(before: boundary), columns: nil), boundary)
    XCTAssertEqual(truncation.previousUpdate(before: boundary, columns: nil),
      Self.previousRepresentableDate(before: boundary))
    XCTAssertNil(truncation.nextUpdate(after: boundary, columns: nil))

    let alreadyTruncated = LukLyricsSchedule(anchorDate: anchor, anchorPosition: 10, speed: 2,
      offset: 0, duration: 20, initialLine: "前奏", title: "歌名", artist: "歌手", lines: [
        .init(time: 2, text: "旧歌词"),
      ], truncatedAt: 5)
    let beforeAnchor = anchor.addingTimeInterval(-100)
    XCTAssertEqual(alreadyTruncated.line(at: anchor), "歌名 · 歌手")
    XCTAssertEqual(alreadyTruncated.line(at: beforeAnchor), "歌名 · 歌手")
    XCTAssertEqual(alreadyTruncated.islandWindow(at: beforeAnchor, columns: 3), "歌名 ")
    XCTAssertNil(alreadyTruncated.previousUpdate(before: anchor, columns: nil))
    XCTAssertNil(alreadyTruncated.nextUpdate(after: beforeAnchor, columns: nil))
  }

  private static func previousRepresentableDate(before date: Date) -> Date {
    Date(timeIntervalSinceReferenceDate: date.timeIntervalSinceReferenceDate.nextDown)
  }

  private static func nextRepresentableDate(after date: Date) -> Date {
    Date(timeIntervalSinceReferenceDate: date.timeIntervalSinceReferenceDate.nextUp)
  }

  func testMeasuredTimelineBuildsScheduleFromCurrentLyricAndOffset() throws {
    var timeline = LukLyricsTimeline()
    XCTAssertTrue(timeline.update(["revision": 1, "key": "同曲", "position": 8.25,
      "duration": 30.0, "offset": -0.25, "speed": 1.0, "measuredLyrics": true,
      "lines": [["time": 2.0, "text": "首句"], ["time": 8.0, "text": "当前句"],
                ["time": 12.0, "text": "下一句"]]], now: 100))

    let date = Date(timeIntervalSince1970: 2_000)
    let schedule = try XCTUnwrap(timeline.activitySchedule(at: 100, date: date))
    XCTAssertEqual(schedule.anchorPosition, 8.25)
    XCTAssertEqual(schedule.anchorDate, date)
    XCTAssertEqual(schedule.lines.map(\.text), ["当前句", "下一句"])
    XCTAssertEqual(schedule.line(at: date), "当前句")

    var packet: [String: Any] = ["revision": 2, "key": "同曲", "position": 8.25,
      "duration": 30.0, "offset": -0.25, "speed": 0.0, "measuredLyrics": true]
    XCTAssertTrue(timeline.update(packet, now: 101))
    let paused = try XCTUnwrap(timeline.activitySchedule(at: 101, date: date.addingTimeInterval(1)))
    XCTAssertEqual(paused.speed, 0)
    XCTAssertEqual(paused.line(at: date.addingTimeInterval(61)), "当前句")

    packet["revision"] = 3
    packet["position"] = 3.0
    packet["speed"] = 2.0
    XCTAssertTrue(timeline.update(packet, now: 102))
    let sought = try XCTUnwrap(timeline.activitySchedule(at: 102, date: date.addingTimeInterval(2)))
    XCTAssertEqual(sought.anchorPosition, 3)
    XCTAssertEqual(sought.lines.map(\.text), ["首句", "当前句", "下一句"])
    XCTAssertEqual(sought.line(at: date.addingTimeInterval(2)), "首句")
  }

  func testCompressedActivityScheduleFitsEncodedStateLimitAndDecodes() throws {
    let anchor = Date(timeIntervalSince1970: 1_000)
    let alphabet = Array("山河远阔风月同天听见熟悉的歌声abcdefgijklmnopqrstuvwxyz0123456789")
    let lines = (0..<500).map { index in
      var seed = UInt32(index + 1)
      let text = String((0..<100).map { _ in
        seed = seed &* 1_664_525 &+ 1_013_904_223
        return alphabet[Int(seed % UInt32(alphabet.count))]
      })
      return LukLyricsSchedule.Line(time: Double(index * 2), text: "第\(index)行 \(text)")
    }
    let schedule = LukLyricsSchedule(anchorDate: anchor, anchorPosition: 0, speed: 1,
      offset: 0, duration: 1_000, initialLine: "前奏", title: "歌名", artist: "歌手", lines: lines)
    let state = LukLyricsActivity.ContentState(title: "歌名", artist: "歌手", line: "第一句",
      detail: "下一句", playing: true, displayUntil: LukLyricsPublication.displayDeadline(at: anchor, scheduled: true))
    let data = try XCTUnwrap(schedule.compressedData(for: state))
    var scheduledState = state
    scheduledState.lyricSchedule = data
    XCTAssertLessThanOrEqual(try JSONEncoder().encode(scheduledState).count, 3_700)
    let decoded = try XCTUnwrap(LukLyricsSchedule.decode(data))
    XCTAssertEqual(decoded.line(at: anchor), lines[0].text)
    XCTAssertNotNil(decoded.truncatedAt)
    var larger = state
    larger.detail = String(repeating: "漢", count: 120)
    larger.title = larger.detail
    larger.artist = larger.detail
    XCTAssertFalse(LukLyricsSchedule.fits(data, in: larger))
    let smaller = try XCTUnwrap(schedule.compressedData(for: larger))
    XCTAssertTrue(LukLyricsSchedule.fits(smaller, in: larger))
  }

  func testActivityCacheRefreshesTruncatedLyricsAndRealignsToSamples() throws {
    let anchor = Date(timeIntervalSince1970: 1_800_000_000)
    let rows = (0..<500).map { ["time": Double($0 * 2), "text": "第\($0)句歌词"] as [String: Any] }
    var packet: [String: Any] = ["key": "同曲", "duration": 1000.0, "speed": 1.0,
      "offset": 0.0, "measuredLyrics": true, "lines": rows]
    var timeline = LukLyricsTimeline()
    var cache = LukActivityScheduleCache()
    func sample(_ position: Double) throws -> LukLyricsSchedule {
      packet["revision"] = timeline.revision + 1
      packet["position"] = position
      XCTAssertTrue(timeline.update(packet, now: position))
      packet.removeValue(forKey: "lines")
      var content = LukLyricsActivity.ContentState(title: "", artist: "",
        line: timeline.activityDisplay(at: position).line, detail: "", playing: timeline.speed > 0)
      cache.attach(to: &content, timeline: timeline, uptime: position, date: anchor.addingTimeInterval(position))
      return try XCTUnwrap(LukLyricsSchedule.decode(content.lyricSchedule))
    }
    let first = try sample(0)
    XCTAssertEqual(try sample(0.2).anchorDate, anchor)
    let limit = try XCTUnwrap(first.truncatedAt)
    let refreshed = try sample(limit - 1)
    XCTAssertGreaterThan(refreshed.truncatedAt ?? 1000, limit)
    XCTAssertEqual(refreshed.line(at: anchor.addingTimeInterval(limit)), "第\(Int(limit / 2))句歌词")
    packet["offset"] = 2.0
    XCTAssertEqual(try sample(limit).offset, 2)
    packet["speed"] = 0.0
    let frozen = try sample(2)
    XCTAssertEqual(frozen.line(at: anchor.addingTimeInterval(20)), "第2句歌词")
    packet["speed"] = 1.0
    XCTAssertEqual(try sample(2).line(at: anchor.addingTimeInterval(20)), "第11句歌词")
  }

  func testIslandFallsBackAfterLostMotionEvenDuringFinalLine() throws {
    var timeline = LukLyricsTimeline()
    var packet: [String: Any] = ["key": "同曲", "revision": 1, "position": 0.0, "speed": 1.0,
      "duration": 12.0, "measuredLyrics": true, "lines": [["time": 0.0, "text": "最后一句也要继续滚动"]]]
    XCTAssertTrue(timeline.update(packet, now: 100))
    let entry = try XCTUnwrap(timeline.islandFallbackDeadline(at: 100))
    XCTAssertLessThan(entry, 101)
    packet["revision"] = 2
    packet["position"] = 0.4
    XCTAssertTrue(timeline.update(packet, now: 100.4))
    let first = try XCTUnwrap(timeline.islandFallbackDeadline(at: 100.4))
    XCTAssertGreaterThan(first, 101.5)
    XCTAssertLessThan(first, 102.5)
    XCTAssertEqual(timeline.islandFallbackDeadline(at: 108), first)
    packet["revision"] = 3
    packet["position"] = 0.9
    XCTAssertTrue(timeline.update(packet, now: 100.9))
    XCTAssertEqual(try XCTUnwrap(timeline.islandFallbackDeadline(at: 101)), first, accuracy: 0.0001)
    packet["revision"] = 4
    packet["speed"] = 0.0
    XCTAssertTrue(timeline.update(packet, now: 101))
    XCTAssertNil(timeline.islandFallbackDeadline(at: 101))
  }

  func testScheduledLyricsContinueAcrossLockScreenWithoutNewSamples() throws {
    let date = Date(timeIntervalSince1970: 1_800_000_000)
    var timeline = LukLyricsTimeline()
    let lines = [55, 61, 68, 72].map { ["time": Double($0), "text": "第\($0)秒"] as [String: Any] }
    XCTAssertTrue(timeline.update(["key": "同曲", "revision": 1, "position": 21.0, "speed": 1.0,
      "duration": 100.0, "measuredLyrics": true, "lines": lines], now: 0))
    let schedule = try XCTUnwrap(timeline.activitySchedule(at: 0, date: date))
    XCTAssertEqual(schedule.line(at: date), "前奏")
    for second in [55, 61, 68, 72] {
      let time = date.addingTimeInterval(Double(second - 21))
      XCTAssertEqual(schedule.line(at: time), "第\(second)秒")
      XCTAssertEqual(schedule.islandWindow(at: time, columns: 4), "第\(second)秒")
    }
    XCTAssertEqual(timeline.activityDisplay(at: 72).line, "前奏")
  }

  func testLiveIslandDoesNotCutOffMotionOrRewindWhenStale() throws {
    let date = Date(timeIntervalSince1970: 1_800_000_000)
    let text = "一二三四五六七八九十"
    var timeline = LukLyricsTimeline()
    XCTAssertTrue(timeline.update(["key": "同曲", "revision": 1, "speed": 1.0, "position": 5.6,
      "title": "歌名", "duration": 20.0, "measuredLyrics": true, "lines": [
        ["time": 0.0, "text": "开头"], ["time": 4.0, "text": text], ["time": 8.0, "text": text],
        ["time": 12.0, "text": "下一句"]]], now: 10))
    let row = timeline.activityDisplay(at: 10)
    let motion = try XCTUnwrap(timeline.islandMotion(for: row, at: 10))
    let plan = try XCTUnwrap(timeline.activitySchedule(at: 10, date: date))
    var state = LukLyricsActivity.ContentState(title: "歌名", artist: "", line: row.line, detail: row.detail,
      playing: true, islandMotion: motion)
    state.lyricSchedule = try XCTUnwrap(plan.compressedData(for: state))
    let repeated = date.addingTimeInterval(2.4)
    for width in 2...4 {
      let parts = state.displaySegments(at: date, columns: width)
      let first = try XCTUnwrap(parts.first)
      XCTAssertNil(first.fraction)
      XCTAssertGreaterThanOrEqual(try XCTUnwrap(first.end).timeIntervalSince(date), motion.duration)
      XCTAssertEqual(first.end, repeated)
      XCTAssertEqual(parts[1].fraction, 0)
      let stale = state.displaySegments(at: date.addingTimeInterval(1.55), columns: width, isStale: true)
      XCTAssertGreaterThanOrEqual(try XCTUnwrap(stale.first?.fraction), motion.fraction)
      XCTAssertEqual(state.displaySegments(at: repeated, columns: width).first?.fraction, 0)
      XCTAssertEqual(state.displaySegments(at: repeated, columns: width, isStale: true).first?.fraction, 0)
      XCTAssertEqual(parts.last { $0.text == text }?.fraction, 1)
    }
    state.islandMotion = .init(fraction: 0, duration: 0, lineIndex: 1)
    let entry = state.displaySegments(at: date, columns: 2)
    XCTAssertEqual(entry.last { ($0.start ?? date) < repeated }?.fraction, 1)
  }

  func testIslandSeekNearSegmentEndDoesNotRestartTheWholeAnimation() throws {
    var timeline = LukLyricsTimeline()
    let lines = [["time": 0.0, "text": "一二三四五六七八九十"], ["time": 4.0, "text": "下一句"]]
    var packet: [String: Any] = ["key": "同曲", "revision": 1, "speed": 1.0, "position": 2.45,
      "duration": 8.0, "measuredLyrics": true, "lines": lines, "discontinuity": true]
    XCTAssertTrue(timeline.update(packet, now: 50))
    let row = timeline.activityDisplay(at: 50)
    let first = try XCTUnwrap(timeline.islandMotion(for: row, at: 50))
    let deadline = try XCTUnwrap(timeline.islandFallbackDeadline(at: 50))
    XCTAssertLessThanOrEqual(first.duration, deadline - 50)
    XCTAssertGreaterThan(try XCTUnwrap(first.startFraction), 0.6)
    packet["discontinuity"] = false
    packet["revision"] = 2
    packet["position"] = 2.55
    XCTAssertTrue(timeline.update(packet, now: 50.1))
    XCTAssertEqual(timeline.islandMotion(for: row, at: 50.1), first)
  }

  func testScheduledSongEndRetiresOnlyThePlayingLyric() throws {
    let anchor = Date(timeIntervalSince1970: 1_800_000_000)
    let plan = LukLyricsSchedule(anchorDate: anchor, anchorPosition: 15, speed: 2, offset: -0.5,
      duration: 20, initialLine: "最后一句", title: "歌名", artist: "", lines: [.init(time: 14, text: "最后一句")])
    var state = LukLyricsActivity.ContentState(title: "歌名", artist: "", line: "最后一句", detail: "", playing: true)
    state.lyricSchedule = try XCTUnwrap(plan.compressedData(for: state))
    let end = anchor.addingTimeInterval(2.5)
    for columns in [nil, 2, 3, 4] as [Int?] {
      let rows = state.displaySegments(at: anchor, columns: columns)
      XCTAssertEqual(rows.last { $0.text == "最后一句" }?.end, end)
      XCTAssertEqual(rows.last?.start, end)
      XCTAssertEqual(rows.last?.text, "歌名")
      XCTAssertEqual(state.displaySegments(at: end, columns: columns).map(\.text), ["歌名"])
    }
    state.playing = false
    XCTAssertEqual(state.displaySegments(at: end).map(\.text), ["最后一句"])
  }

  func testActivityDisplaysMultipleTimedLinesFromOneArchivedState() throws {
    let anchor = Date(timeIntervalSince1970: 1_800_000_000)
    let lyrics = (1...8).map { "第\($0)句长行滚动验收" }
    let starts = [28, 32, 39, 43, 46, 51, 57, 60]
    let rows = zip(starts, lyrics).map { LukLyricsSchedule.Line(time: Double($0.0), text: $0.1) }
    let plan = LukLyricsSchedule(anchorDate: anchor, anchorPosition: 29, speed: 1, offset: 0,
      duration: 66, initialLine: lyrics[0], title: "梦底", artist: "", lines: rows)
    var content = LukLyricsActivity.ContentState(title: "梦底", artist: "", line: lyrics[0],
      detail: "", playing: true, islandMotion: .init(fraction: 0.5, duration: 1.5))
    content.lyricSchedule = try XCTUnwrap(plan.compressedData(for: content))
    let data = try JSONEncoder().encode(content)
    let state = try JSONDecoder().decode(LukLyricsActivity.ContentState.self, from: data)
    for columns in [nil, 2, 3, 4] as [Int?] {
      let segments = state.displaySegments(at: anchor, columns: columns)
      XCTAssertNil(segments.first?.start)
      XCTAssertNil(segments.last?.end)
      for (before, after) in zip(segments, segments.dropFirst()) {
        XCTAssertEqual(before.end, after.start)
      }
      for i in 0...360 {
        let date = anchor.addingTimeInterval(Double(i) / 10)
        let visible = segments.filter { ($0.start ?? .distantPast) <= date && date < ($0.end ?? .distantFuture) }
        XCTAssertEqual(visible.map(\.text), [plan.line(at: date)])
      }
      if columns != nil {
        XCTAssertNil(segments.first?.fraction)
        XCTAssertEqual(segments.last { $0.text == lyrics.last }?.fraction, 1)
        XCTAssertTrue(segments.contains { $0.text == lyrics[1] && $0.fraction == 0.5 })
      }
    }
    content.playing = false
    XCTAssertEqual(content.displaySegments(at: anchor.addingTimeInterval(35)).map(\.text), [lyrics[0]])
    content.playing = true
    content.lyricSchedule = Data([0, 1, 2])
    XCTAssertEqual(content.displaySegments(at: anchor, columns: 3).map(\.text), [lyrics[0]])
  }

  func testScheduledIslandCoversEveryCharacterInNarrowAndCompactViews() throws {
    let anchor = Date(timeIntervalSince1970: 1_800_000_000)
    let texts = ["一二三四五六七八九十", "风吹过山川和海洋我们再相见"]
    let plan = LukLyricsSchedule(anchorDate: anchor, anchorPosition: 0, speed: 1, offset: 0,
      duration: 18, initialLine: "前奏", title: "歌名", artist: "", lines: [
        .init(time: 2, text: texts[0]), .init(time: 10, text: texts[1]),
      ])
    var state = LukLyricsActivity.ContentState(title: "歌名", artist: "", line: "前奏", detail: "", playing: true)
    state.lyricSchedule = try XCTUnwrap(plan.compressedData(for: state))
    for columns in [2, 3, 4] {
      let segments = state.displaySegments(at: anchor, columns: columns)
      for text in texts {
        let positions = segments.filter { $0.text == text }.compactMap(\.fraction)
        XCTAssertEqual(positions.first, 0)
        XCTAssertEqual(positions.last, 1)
        XCTAssertGreaterThanOrEqual(positions.count, 7, "八秒长句应有连续的中间位置")
        for (previous, next) in zip(positions, positions.dropFirst()) {
          XCTAssertGreaterThan(next, previous)
          XCTAssertLessThanOrEqual((next - previous) * Double(text.count - columns), Double(columns) + 1e-6,
                                   "\(columns) 字窗口跳过了部分歌词：\(text)")
        }
      }
    }
  }

  func testActivityDisplayUsesSampleTimeRateAndTruncation() throws {
    let anchor = Date(timeIntervalSince1970: 1_800_000_000)
    let plan = LukLyricsSchedule(anchorDate: anchor, anchorPosition: 2.5, speed: 2, offset: -0.5,
      duration: 40, initialLine: "前奏", title: "歌名", artist: "歌手", lines: [
        .init(time: 4, text: "旧句"), .init(time: 4, text: "同刻最后一句"),
        .init(time: 8, text: "下一句\n第二行"), .init(time: 12, text: "  "),
      ], truncatedAt: 16)
    var content = LukLyricsActivity.ContentState(title: "歌名", artist: "歌手", line: "前奏", detail: "", playing: true)
    content.lyricSchedule = try XCTUnwrap(plan.compressedData(for: content))
    let rows = content.displaySegments(at: anchor)
    XCTAssertEqual(rows.map(\.text), ["前奏", "同刻最后一句", "下一句 第二行", "歌名", "歌名 · 歌手"])
    XCTAssertEqual(rows.compactMap(\.start).map { $0.timeIntervalSince(anchor) }, [1, 3, 5, 7])
    let late = content.displaySegments(at: anchor.addingTimeInterval(3), columns: 2)
    XCTAssertEqual(late.first?.text, "下一句 第二行")
    XCTAssertEqual(late.last?.text, "歌名 · 歌手")
    XCTAssertEqual(content.displaySegments(at: anchor.addingTimeInterval(7)).map(\.text), ["歌名 · 歌手"])
  }

  func testTimedActivityRebuildsAtCurrentLineWhenWindowRunsOut() throws {
    let anchor = Date(timeIntervalSince1970: 1_800_000_000)
    let rows = (0..<100).map { LukLyricsSchedule.Line(time: Double($0 * 3), text: "第\($0)句测试歌词") }
    let plan = LukLyricsSchedule(anchorDate: anchor, anchorPosition: 0, speed: 1, offset: 0,
      duration: 300, initialLine: rows[0].text, title: "歌名", artist: "", lines: rows)
    var state = LukLyricsActivity.ContentState(title: "歌名", artist: "", line: rows[0].text, detail: "", playing: true)
    state.lyricSchedule = try XCTUnwrap(plan.compressedData(for: state))
    for columns in [nil, 3] as [Int?] {
      let pages = state.displaySegments(at: anchor, columns: columns)
      XCTAssertLessThanOrEqual(pages.count, 49)
      XCTAssertEqual(pages.last?.text, "歌名")
      let boundary = try XCTUnwrap(pages.last?.start)
      XCTAssertGreaterThan(boundary.timeIntervalSince(anchor), 30)
      let renewed = state.displaySegments(at: boundary, columns: columns)
      XCTAssertEqual(renewed.first?.text, plan.line(at: boundary))
    }
  }
}
