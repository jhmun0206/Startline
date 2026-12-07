//
//  TaskRepeatTests.swift
//  Startline — 반복되는 할 일 회귀 테스트
//
//  지켜야 하는 것:
//  - 반복하지 않는 할 일은 예전과 똑같이 끝난다. 새 행이 생기지 않는다.
//  - 회차를 끝내면 그 행은 완료로 남고 다음 회차 행이 **정확히 하나** 생긴다.
//  - 같은 회차를 두 번 끝내도(오래된 알림 배너) 다음 회차는 하나다.
//  - 끝냈다가 바로 되돌리면 끝내기 전과 같다.
//  - 일정에 딸린 할 일에는 반복이 없다.
//

import Foundation
import SwiftData

private func memoryContext() -> ModelContext {
    let schema = Schema([ManagedTask.self])
    let configuration = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)
    return ModelContext(try! ModelContainer(for: schema, configurations: [configuration]))
}

private func allTasks(_ context: ModelContext) -> [ManagedTask] {
    (try? context.fetch(FetchDescriptor<ManagedTask>())) ?? []
}

func testTaskRepeat() {
    report.begin("반복되는 할 일")

    // ── 다음 마감 계산
    let due = date(2026, 12, 4, 21, 0)
    report.check("안 함 — 다음 없음", TaskRepeat.nextDue(after: due, rule: .none, now: due, calendar: cal) == nil)
    report.equal("매일 — 제때 끝내면 다음 날", TaskRepeat.nextDue(after: due, rule: .daily, now: date(2026, 12, 4, 20, 0), calendar: cal), date(2026, 12, 5, 21, 0))
    report.equal("매일 — 마감 뒤 같은 날 끝내도 다음 날", TaskRepeat.nextDue(after: due, rule: .daily, now: date(2026, 12, 4, 23, 0), calendar: cal), date(2026, 12, 5, 21, 0))
    report.equal("매일 — 사흘 밀려도 다음 회차 하나", TaskRepeat.nextDue(after: due, rule: .daily, now: date(2026, 12, 7, 22, 0), calendar: cal), date(2026, 12, 8, 21, 0))
    report.equal("매주 — 미리 끝내면 그 다음 주", TaskRepeat.nextDue(after: due, rule: .weekly, now: date(2026, 12, 1, 9, 0), calendar: cal), date(2026, 12, 11, 21, 0))
    report.equal("매주 — 3주 밀림", TaskRepeat.nextDue(after: due, rule: .weekly, now: date(2026, 12, 26, 9, 0), calendar: cal), date(2027, 1, 1, 21, 0))
    report.equal("매월 31일 — 2월을 건너뜀", TaskRepeat.nextDue(after: date(2027, 1, 31, 9, 0), rule: .monthly, now: date(2027, 1, 31, 10, 0), calendar: cal), date(2027, 3, 31, 9, 0))

    // ── 반복하지 않는 할 일: 예전과 같다
    do {
        let context = memoryContext()
        let task = ManagedTask(title: "한 번", dueAt: due, leadTime: .fixedHours(3))
        context.insert(task)
        let spawned = TaskRepeat.complete(task, in: context, at: date(2026, 12, 4, 20, 0), calendar: cal)
        report.check("반복 없음 — 새 행을 만들지 않음", spawned == nil)
        report.equal("반복 없음 — 행 수 그대로", allTasks(context).count, 1)
        report.check("반복 없음 — 완료됨", task.isCompleted)
        report.equal("반복 없음 — 완료 시각", task.completedAt, date(2026, 12, 4, 20, 0))
        report.check("반복 없음 — 연결 칸 비어 있음", task.spawnedNextID == nil && task.repeatRule == nil)
        TaskRepeat.reopen(task, in: context)
        report.check("반복 없음 — 되돌리면 미완료", !task.isCompleted && task.completedAt == nil)
        report.equal("반복 없음 — 되돌려도 행 수 그대로", allTasks(context).count, 1)
    }

    // ── 회차를 끝내면 다음 회차가 하나 생긴다
    do {
        let context = memoryContext()
        let task = ManagedTask(title: "분리수거", dueAt: due, leadTime: .fixedHours(3))
        task.setRepeat(.weekly)
        context.insert(task)
        let now = date(2026, 12, 4, 20, 30)
        let spawned = TaskRepeat.complete(task, in: context, at: now, calendar: cal)

        report.check("끝낸 회차는 완료로 남음", task.isCompleted && task.completedAt == now)
        report.equal("끝낸 회차의 마감은 그대로", task.dueAt, due)
        report.equal("행이 하나 늘어남", allTasks(context).count, 2)
        report.check("다음 회차가 만들어짐", spawned != nil)
        report.equal("다음 회차 — 마감 한 주 뒤", spawned?.dueAt, date(2026, 12, 11, 21, 0))
        report.equal("다음 회차 — 제목", spawned?.title, "분리수거")
        report.equal("다음 회차 — 알림 그대로", spawned?.leadTime, .fixedHours(3))
        report.equal("다음 회차 — 반복 이어짐", spawned?.repeatChoice, .weekly)
        report.check("다음 회차 — 미완료", spawned?.isCompleted == false)
        report.check("다음 회차 — 다른 id", spawned?.id != task.id)
        report.equal("끝낸 회차가 다음 회차를 가리킴", task.spawnedNextID, spawned?.id)

        // 같은 회차를 한 번 더 끝낸다 (오래된 알림 배너)
        let again = TaskRepeat.complete(task, in: context, at: date(2026, 12, 4, 20, 40), calendar: cal)
        report.check("두 번 끝내도 다음 회차를 또 만들지 않음", again == nil)
        report.equal("두 번 끝내도 행은 둘", allTasks(context).count, 2)

        // 알림 버튼 경로도 같다
        let outcome = NotificationCompletion.complete(identifier: "startline|\(task.id.uuidString)|start", in: context, at: date(2026, 12, 4, 20, 50))
        report.equal("알림 「완료」를 다시 눌러도 결과는 완료", outcome, .completed(title: "분리수거"))
        report.equal("알림 「완료」를 다시 눌러도 행은 둘", allTasks(context).count, 2)

        // 바로 되돌린다
        TaskRepeat.reopen(task, in: context)
        report.check("되돌리면 미완료", !task.isCompleted && task.completedAt == nil)
        report.equal("되돌리면 손대지 않은 다음 회차가 사라짐", allTasks(context).count, 1)
        report.check("되돌리면 연결 칸이 비워짐", task.spawnedNextID == nil)
        report.equal("되돌려도 반복은 그대로", task.repeatChoice, .weekly)
        report.equal("되돌려도 마감은 그대로", task.dueAt, due)
        report.equal("되돌려도 알림은 그대로", task.leadTime, .fixedHours(3))

        // 다시 끝내면 다시 하나
        TaskRepeat.complete(task, in: context, at: now, calendar: cal)
        report.equal("다시 끝내면 다시 둘", allTasks(context).count, 2)
    }

    // ── 다음 회차를 이미 손댔으면 되돌릴 때 지우지 않는다
    do {
        let context = memoryContext()
        let task = ManagedTask(title: "약 먹기", dueAt: due, leadTime: .fixedMinutes(30))
        task.setRepeat(.daily)
        context.insert(task)
        let spawned = TaskRepeat.complete(task, in: context, at: date(2026, 12, 4, 20, 0), calendar: cal)
        spawned?.title = "약 먹기 (저녁)"
        TaskRepeat.reopen(task, in: context)
        report.equal("고친 다음 회차는 남음", allTasks(context).count, 2)
        report.equal("되돌린 행은 한 번짜리가 됨 — 반복이 두 줄로 갈라지지 않음", task.repeatChoice, EventRepeat.none)
        report.equal("고친 다음 회차는 반복을 이어감", spawned?.repeatChoice, .daily)
    }
    do {
        let context = memoryContext()
        let task = ManagedTask(title: "약 먹기", dueAt: due, leadTime: .fixedMinutes(30))
        task.setRepeat(.daily)
        context.insert(task)
        let spawned = TaskRepeat.complete(task, in: context, at: date(2026, 12, 4, 20, 0), calendar: cal)!
        TaskRepeat.complete(spawned, in: context, at: date(2026, 12, 5, 20, 0), calendar: cal)
        report.equal("다음 회차도 끝내면 셋", allTasks(context).count, 3)
        TaskRepeat.reopen(task, in: context)
        report.equal("끝낸 다음 회차는 남음", allTasks(context).count, 3)
        report.check("끝낸 다음 회차는 여전히 완료", spawned.isCompleted)
    }
    // 다음 회차를 사용자가 지운 뒤 되돌린다
    do {
        let context = memoryContext()
        let task = ManagedTask(title: "청소", dueAt: due, leadTime: .none)
        task.setRepeat(.weekly)
        context.insert(task)
        let spawned = TaskRepeat.complete(task, in: context, at: date(2026, 12, 4, 20, 0), calendar: cal)!
        context.delete(spawned)
        try? context.save()
        TaskRepeat.reopen(task, in: context)
        report.equal("지워진 다음 회차 — 행은 하나", allTasks(context).count, 1)
        report.equal("지워진 다음 회차 — 되돌린 행이 반복을 이어감", task.repeatChoice, .weekly)
    }

    // ── 지우기: 다음 회차를 함께 지울지
    do {
        let context = memoryContext()
        let task = ManagedTask(title: "분리수거", dueAt: due, leadTime: .none)
        task.setRepeat(.weekly)
        context.insert(task)
        report.check("끝내기 전 — 남은 다음 회차 없음", TaskRepeat.pendingNext(of: task, in: context) == nil)
        let spawned = TaskRepeat.complete(task, in: context, at: date(2026, 12, 4, 20, 0), calendar: cal)!
        report.equal("끝낸 뒤 — 남은 다음 회차를 찾음", TaskRepeat.pendingNext(of: task, in: context)?.id, spawned.id)

        TaskRepeat.delete(task, includingNext: false, in: context)
        try? context.save()
        report.equal("이 할 일만 지우기 — 다음 회차는 남음", allTasks(context).map(\.id), [spawned.id])
        report.equal("이 할 일만 지우기 — 반복은 이어짐", spawned.repeatChoice, .weekly)
    }
    do {
        let context = memoryContext()
        let other = ManagedTask(title: "다른 할 일", dueAt: due, leadTime: .none)
        let task = ManagedTask(title: "분리수거", dueAt: due, leadTime: .none)
        task.setRepeat(.weekly)
        context.insert(other)
        context.insert(task)
        TaskRepeat.complete(task, in: context, at: date(2026, 12, 4, 20, 0), calendar: cal)
        TaskRepeat.delete(task, includingNext: true, in: context)
        try? context.save()
        report.equal("함께 지우기 — 그 반복의 두 행만 사라짐", allTasks(context).map(\.title), ["다른 할 일"])
    }
    do {
        // 다음 회차까지 끝낸 뒤 첫 회차를 「함께 지우기」 — 끝낸 회차는 기록이라 지우지 않는다
        let context = memoryContext()
        let task = ManagedTask(title: "약 먹기", dueAt: due, leadTime: .none)
        task.setRepeat(.daily)
        context.insert(task)
        let second = TaskRepeat.complete(task, in: context, at: date(2026, 12, 4, 20, 0), calendar: cal)!
        TaskRepeat.complete(second, in: context, at: date(2026, 12, 5, 20, 0), calendar: cal)
        report.check("다음 회차가 끝났으면 남은 다음 회차 없음", TaskRepeat.pendingNext(of: task, in: context) == nil)
        TaskRepeat.delete(task, includingNext: true, in: context)
        try? context.save()
        report.equal("끝낸 다음 회차와 그 뒤 회차는 남음", allTasks(context).count, 2)
    }
    do {
        // 반복하지 않는 할 일은 예전과 같다
        let context = memoryContext()
        let task = ManagedTask(title: "한 번", dueAt: due, leadTime: .none)
        context.insert(task)
        report.check("반복 없음 — 남은 다음 회차 없음", TaskRepeat.pendingNext(of: task, in: context) == nil)
        TaskRepeat.delete(task, includingNext: true, in: context)
        try? context.save()
        report.equal("반복 없음 — 그 행만 지워짐", allTasks(context).count, 0)
    }

    // ── 일정에 딸린 할 일에는 반복이 없다
    do {
        let context = memoryContext()
        let attached = ManagedTask(
            title: "발표 자료", parentEventID: "EVT-1", parentOccurrenceDate: due,
            offsetFromParent: 0, lastKnownDueAt: due, leadTime: .fixed(days: 1)
        )
        attached.repeatRule = "weekly"   // 있어서는 안 되는 값이 들어 있어도
        context.insert(attached)
        report.equal("딸린 할 일 — 반복으로 읽지 않음", attached.repeatChoice, EventRepeat.none)
        let spawned = TaskRepeat.complete(attached, in: context, at: date(2026, 12, 4, 20, 0), calendar: cal)
        report.check("딸린 할 일 — 다음 회차를 만들지 않음", spawned == nil)
        report.equal("딸린 할 일 — 행 수 그대로", allTasks(context).count, 1)
        report.equal("딸린 할 일 — 연결 그대로", attached.parentEventID, "EVT-1")
    }

    // ── 모르는 저장값
    do {
        let context = memoryContext()
        let task = ManagedTask(title: "모르는 규칙", dueAt: due, leadTime: .none)
        task.repeatRule = "yearly"
        context.insert(task)
        report.equal("모르는 규칙 — 반복 안 함으로 읽음", task.repeatChoice, EventRepeat.none)
        TaskRepeat.complete(task, in: context, at: date(2026, 12, 4, 20, 0), calendar: cal)
        report.equal("모르는 규칙 — 새 행을 만들지 않음", allTasks(context).count, 1)
        report.equal("모르는 규칙 — 저장값을 지우지 않음", task.repeatRule, "yearly")
    }

    // ── 마감이 없는 반복 할 일
    do {
        let context = memoryContext()
        let task = ManagedTask(title: "마감 없음", dueAt: nil, leadTime: .none)
        task.setRepeat(.daily)
        context.insert(task)
        TaskRepeat.complete(task, in: context, at: date(2026, 12, 4, 20, 0), calendar: cal)
        report.equal("마감 없음 — 새 행을 만들지 않음", allTasks(context).count, 1)
        report.check("마감 없음 — 완료는 됨", task.isCompleted)
    }
}

// MARK: - 반복 할 일 완료 직후 kill -9

let repeatTitle = "반복 완료 검증용 할 일"

func repeatSeed(store: String, marker: String) throws {
    let context = ModelContext(try openContainer(at: store))
    let task = ManagedTask(title: repeatTitle, dueAt: date(2026, 12, 4, 21, 0), leadTime: .fixedHours(3))
    task.setRepeat(.weekly)
    context.insert(task)
    try context.save()
    FileManager.default.createFile(atPath: marker, contents: Data("seeded".utf8))
    while true { Thread.sleep(forTimeInterval: 0.5) }
}

/// 알림 「완료」와 같은 함수로 끝낸다. 완료 표시와 다음 회차가 **한 번의 저장**에 실려야 한다.
func repeatAct(store: String, marker: String) throws {
    let context = ModelContext(try openContainer(at: store))
    guard let task = try context.fetch(FetchDescriptor<ManagedTask>()).first(where: { $0.title == repeatTitle }) else {
        print("  ✗ 심어 둔 반복 할 일을 찾지 못함"); exit(1)
    }
    let outcome = NotificationCompletion.complete(
        identifier: "startline|\(task.id.uuidString)|start", in: context, at: date(2026, 12, 4, 20, 0)
    )
    guard outcome == .completed(title: repeatTitle) else {
        print("  ✗ 완료 처리 결과: \(outcome)"); exit(1)
    }
    FileManager.default.createFile(atPath: marker, contents: Data("completed".utf8))
    while true { Thread.sleep(forTimeInterval: 0.5) }
}

func repeatVerify(store: String) throws {
    report.begin("반복 할 일 완료 직후 kill -9")
    let context = ModelContext(try openContainer(at: store))
    let rows = try context.fetch(FetchDescriptor<ManagedTask>()).filter { $0.title == repeatTitle }
    report.equal("재실행 — 행이 둘 (끝낸 회차 + 다음 회차)", rows.count, 2)
    let done = rows.first { $0.isCompleted }
    let next = rows.first { !$0.isCompleted }
    report.check("재실행 — 끝낸 회차가 완료로 남음", done != nil)
    report.check("재실행 — 다음 회차가 미완료로 남음", next != nil)
    report.equal("재실행 — 다음 회차 마감", next?.dueAt, date(2026, 12, 11, 21, 0))
    report.equal("재실행 — 다음 회차가 반복을 이어감", next?.repeatRule, "weekly")
    report.equal("재실행 — 끝낸 회차가 다음 회차를 가리킴", done?.spawnedNextID, next?.id)
}
