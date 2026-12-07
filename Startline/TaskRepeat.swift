//
//  TaskRepeat.swift
//  Startline
//
//  반복되는 할 일. (2026-12-04 — DESIGN_direction 결정 2 개정)
//
//  **행 하나가 회차 하나다.** 회차를 끝내면 그 행은 지금까지처럼 완료로 남고, 다음 마감을 가진
//  새 행이 같은 저장 안에서 하나 생긴다. 한 행의 마감을 앞으로 미는 방식은 쓰지 않는다 —
//  완료 기록이 사라지고, 오래된 알림의 「완료」가 다음 회차를 끝내 버린다.
//

import Foundation
import SwiftData

extension ManagedTask {

    /// 이 할 일의 반복. 일정에 딸린 할 일과 모르는 저장값은 「안 함」이다.
    var repeatChoice: EventRepeat {
        guard !isAttached, let repeatRule else { return .none }
        return EventRepeat(rawValue: repeatRule) ?? .none
    }

    /// 반복을 정한다. 「안 함」은 `nil` 로 저장한다.
    func setRepeat(_ choice: EventRepeat) {
        repeatRule = choice == .none ? nil : choice.rawValue
    }
}

enum TaskRepeat {

    /// 다음 회차의 마감 — **지금보다 뒤인 첫 회차.**
    ///
    /// 밀린 회차를 하나씩 되살리지 않는다. 사흘 밀린 매일 할 일을 끝내면 다음 회차 하나만 생긴다.
    /// 마감 전에 미리 끝냈으면 그 마감 바로 다음 회차다.
    static func nextDue(after due: Date, rule: EventRepeat, now: Date, calendar: Calendar) -> Date? {
        guard rule != .none else { return nil }
        var candidate = due
        // 매일 반복을 십 년 넘게 묵혀도 닿는 횟수. 끝없이 돌지 않게 하는 상한이다.
        for _ in 0..<5000 {
            guard let next = rule.nextOccurrence(after: candidate, calendar: calendar) else { return nil }
            if next > now { return next }
            candidate = next
        }
        return nil
    }

    /// 할 일을 끝낸다. **완료 처리는 전부 이 함수를 거친다** (패널·그리드·알림 버튼).
    ///
    /// 반복하지 않는 할 일은 `markDone` 만 부른 것과 같다.
    /// 반복하는 할 일은 다음 회차 행을 만들어 넣는다. **저장은 부르는 쪽이 한 번에 한다** —
    /// 완료 표시와 새 행이 같은 저장에 실려야 한쪽만 남는 일이 없다.
    ///
    /// - Returns: 새로 만든 다음 회차. 만들지 않았으면 `nil`.
    @discardableResult
    static func complete(
        _ task: ManagedTask,
        in context: ModelContext,
        at date: Date = Date(),
        calendar: Calendar = .current
    ) -> ManagedTask? {
        let wasCompleted = task.isCompleted
        task.markDone(at: date)

        // 이미 끝낸 회차를 다시 끝내도 다음 회차는 하나다. 알림 배너는 다시 예약한 뒤에도 남아 있어
        // 같은 「완료」가 두 번 들어올 수 있다.
        guard !wasCompleted, task.spawnedNextID == nil,
              let due = task.dueAt,
              let next = nextDue(after: due, rule: task.repeatChoice, now: date, calendar: calendar)
        else { return nil }

        let spawned = ManagedTask(
            title: task.title,
            dueAt: next,
            estimatedDuration: task.estimatedDuration,
            leadTime: task.leadTime
        )
        spawned.repeatRule = task.repeatRule
        context.insert(spawned)
        task.spawnedNextID = spawned.id
        return spawned
    }

    /// 완료를 되돌린다. 저장은 부르는 쪽이 한다.
    ///
    /// 끝낼 때 만든 다음 회차가 **손대지 않은 그대로면 함께 거둔다** — 잘못 누른 완료를 되돌리면
    /// 누르기 전과 같아야 한다. 다음 회차를 이미 고쳤거나 끝냈으면 지우지 않는다. 사용자가 한 일이다.
    /// 그때는 반복이 두 줄로 갈라지지 않도록 되돌린 이 행을 한 번짜리로 둔다.
    static func reopen(_ task: ManagedTask, in context: ModelContext) {
        task.markNotStarted()

        guard let nextID = task.spawnedNextID else { return }
        task.spawnedNextID = nil

        let descriptor = FetchDescriptor<ManagedTask>(predicate: #Predicate { $0.id == nextID })
        // 다음 회차를 사용자가 이미 지웠으면 이 행이 그 반복의 유일한 줄이다. 규칙을 그대로 둔다.
        guard let spawned = try? context.fetch(descriptor).first else { return }

        if isUntouched(spawned, spawnedFrom: task) {
            context.delete(spawned)
        } else {
            task.repeatRule = nil
        }
    }

    /// 이 회차를 끝낼 때 만들어 둔 다음 회차 — **아직 끝내지 않은 것만.** 없으면 `nil`.
    ///
    /// 끝낸 회차를 지울 때 「다음 회차도 함께 지울지」 묻는 데 쓴다.
    static func pendingNext(of task: ManagedTask, in context: ModelContext) -> ManagedTask? {
        guard let nextID = task.spawnedNextID else { return nil }
        let descriptor = FetchDescriptor<ManagedTask>(predicate: #Predicate { $0.id == nextID })
        guard let next = try? context.fetch(descriptor).first, !next.isCompleted else { return nil }
        return next
    }

    /// 할 일을 지운다. `includingNext` 면 아직 끝내지 않은 다음 회차도 함께 지워 반복을 멈춘다.
    /// 저장은 부르는 쪽이 한다. 이미 끝낸 회차들은 지우지 않는다 — 기록이다.
    static func delete(_ task: ManagedTask, includingNext: Bool, in context: ModelContext) {
        if includingNext, let next = pendingNext(of: task, in: context) {
            context.delete(next)
        }
        context.delete(task)
    }

    /// 만들어진 뒤 사용자가 건드리지 않은 다음 회차인지.
    static func isUntouched(_ spawned: ManagedTask, spawnedFrom task: ManagedTask) -> Bool {
        !spawned.isCompleted
            && spawned.spawnedNextID == nil
            && spawned.parentEventID == nil
            && spawned.snoozedUntil == nil
            && spawned.title == task.title
            && spawned.repeatRule == task.repeatRule
            && spawned.leadTimeKind == task.leadTimeKind
            && spawned.leadTimeValue == task.leadTimeValue
    }
}
