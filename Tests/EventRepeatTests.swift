//
//  EventRepeatTests.swift
//  Startline — 일정 반복 입력 회귀 테스트 (BL-069)
//
//  미리보기 「다음 일정: …」 이 **사용자가 고른 날이 아닌 날**을 약속하면 안 된다.
//  특히 매월 31일: 30일까지인 달로 당겨 보여주지 않고, 31일이 있는 다음 달을 보여준다.
//

import EventKit
import Foundation

func testEventRepeat() {
    report.begin("일정 반복 (BL-069)")

    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "Asia/Seoul")!

    func day(_ y: Int, _ m: Int, _ d: Int, _ h: Int = 10) -> Date {
        calendar.date(from: DateComponents(year: y, month: m, day: d, hour: h))!
    }

    report.equal("칩 순서", EventRepeat.allCases.map(\.label), ["안 함", "매일", "매주", "매월"])

    report.check("안 함 — 규칙 없음", EventRepeat.none.recurrenceRule == nil)
    report.equal("매일 — 규칙", EventRepeat.daily.recurrenceRule?.frequency, .daily)
    report.equal("매주 — 규칙", EventRepeat.weekly.recurrenceRule?.frequency, .weekly)
    report.equal("매월 — 규칙", EventRepeat.monthly.recurrenceRule?.frequency, .monthly)
    for choice in [EventRepeat.daily, .weekly, .monthly] {
        report.equal("\(choice.label) — 간격 1", choice.recurrenceRule?.interval, 1)
        report.check("\(choice.label) — 끝나는 날 없음", choice.recurrenceRule?.recurrenceEnd == nil)
    }

    let start = day(2026, 12, 2)
    report.check("안 함 — 다음 없음", EventRepeat.none.nextOccurrence(after: start, calendar: calendar) == nil)
    report.check("안 함 — 미리보기 없음", EventRepeat.none.preview(start: start, calendar: calendar) == nil)
    report.equal("매일 — 다음 날 같은 시각", EventRepeat.daily.nextOccurrence(after: start, calendar: calendar), day(2026, 12, 3))
    report.equal("매주 — 7일 뒤", EventRepeat.weekly.nextOccurrence(after: start, calendar: calendar), day(2026, 12, 9))
    report.equal("매월 — 다음 달 같은 날", EventRepeat.monthly.nextOccurrence(after: start, calendar: calendar), day(2027, 1, 2))

    // 31일: 2월(28일)을 건너뛰고 3월 31일.
    report.equal("매월 1/31 → 3/31", EventRepeat.monthly.nextOccurrence(after: day(2027, 1, 31), calendar: calendar), day(2027, 3, 31))
    // 30일: 2월만 건너뛴다.
    report.equal("매월 1/30 → 3/30", EventRepeat.monthly.nextOccurrence(after: day(2027, 1, 30), calendar: calendar), day(2027, 3, 30))
    // 31일에서 30일까지인 달 앞: 4월을 건너뛰고 5월 31일.
    report.equal("매월 3/31 → 5/31", EventRepeat.monthly.nextOccurrence(after: day(2027, 3, 31), calendar: calendar), day(2027, 5, 31))
    // 해를 넘긴다.
    report.equal("매월 12/15 → 1/15", EventRepeat.monthly.nextOccurrence(after: day(2026, 12, 15), calendar: calendar), day(2027, 1, 15))
    // 월말이 아닌 날은 당기지 않는다.
    report.equal("매월 1/28 → 2/28", EventRepeat.monthly.nextOccurrence(after: day(2027, 1, 28), calendar: calendar), day(2027, 2, 28))

    report.check("미리보기 문구", EventRepeat.weekly.preview(start: start, calendar: calendar)?.hasPrefix("다음 일정: 12월 9일") == true)
}
