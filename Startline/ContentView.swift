//
//  ContentView.swift
//  Startline
//
//  Created by 문정환 on 9/5/26.
//

import AppKit
import SwiftData
import SwiftUI
import UserNotifications

struct ContentView: View {
    @Environment(\.modelContext) private var modelContext

    @Query private var allTasks: [ManagedTask]

    @State private var manager = CalendarManager()
    @State private var saver = PersistenceReporter()
    /// 아직 저장되지 않은 일정을 그리드에 미리 보여준다.
    @State private var draft = DraftEventPreview()
    /// 그리드와 우측 패널이 함께 보는 선택 상태.
    @State private var selection = GridSelection()
    /// 알림 액션 처리기와 같은 인스턴스를 쓴다.
    private var scheduler: NotificationScheduler { AppDelegate.scheduler }
    /// 그리드에서 클릭한 일정. 우측 패널이 편집 시트를 연다.
    @State private var eventToOpen: DayEvent?
    /// 그리드에서 더블클릭한 날짜. 우측 패널이 추가 시트를 연다.
    @State private var addOnDate: Date?
    /// 그리드에서 드래그로 고른 기간.
    @State private var addRange: ClosedRange<Date>?
    /// 그리드에서 클릭한 할 일.
    @State private var taskToOpen: ManagedTask?
    /// 그리드에서 Delete 를 누른 일정·할 일. 우측 패널이 확인창을 띄운다.
    @State private var eventToDelete: DayEvent?
    @State private var taskToDelete: ManagedTask?
    /// 메뉴 「새 할 일」. 우측 패널이 추가 시트를 할 일 탭으로 연다.
    @State private var addTaskOnDate: Date?

    var body: some View {
        Group {
            switch manager.accessState {
            case .notDetermined:
                AccessRequestView(manager: manager)
            case .denied:
                AccessDeniedView()
            case .authorized:
                // 명세서 4.2 — 좌: 월간 그리드 / 우: 선택 날짜 상세
                HSplitView {
                    MonthGridView(
                        manager: manager,
                        onOpenEvent: { eventToOpen = $0 },
                        onAddOnDate: { addOnDate = $0 },
                        onAddRange: { addRange = $0...$1 },
                        onOpenTask: { taskToOpen = $0.task },
                        onDeleteEvent: { eventToDelete = $0 },
                        onDeleteTask: { taskToDelete = $0.task },
                        scheduler: scheduler
                    )
                    .frame(minWidth: 640, idealWidth: 1000)

                    DayDetailView(
                        manager: manager,
                        eventToOpen: $eventToOpen,
                        addOnDate: $addOnDate,
                        addRange: $addRange,
                        taskToOpen: $taskToOpen,
                        addTaskOnDate: $addTaskOnDate,
                        eventToDelete: $eventToDelete,
                        taskToDelete: $taskToDelete
                    )
                        .frame(minWidth: 300, idealWidth: 360, maxWidth: 520)
                }
            }
        }
        .frame(minWidth: 1040, idealWidth: 1400, minHeight: 700, idealHeight: 940)
        .focusedSceneValue(\.startlineActions, menuActions)
        .environment(saver)
        .environment(draft)
        .environment(selection)
        // 명세서 9.2 롤링 스케줄러 — 아래 시점마다 전체를 다시 계산해 예약한다.
        .task { await rescheduleNotifications() }
        .onChange(of: saver.revision) { _, _ in
            Task { await rescheduleNotifications() }
        }
        .onChange(of: manager.storeChangeToken) { _, _ in
            Task { await rescheduleNotifications() }
        }
        // 앱이 닫히거나 뒤로 물러날 때 미저장 변경을 마저 쓴다.
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.willTerminateNotification)) { _ in
            saver.commit(modelContext)
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.willResignActiveNotification)) { _ in
            saver.commit(modelContext)
        }
        .alert("저장 문제", isPresented: saveErrorBinding) {
            Button("확인") { saver.clearError() }
        } message: {
            Text(saver.lastErrorMessage ?? "")
        }
    }

    /// 메뉴와 단축키가 부르는 동작. 캘린더 권한이 없으면 `nil` 이라 메뉴가 꺼진다.
    private var menuActions: StartlineActions? {
        guard manager.accessState == .authorized else { return nil }
        return StartlineActions(
            newEvent: { addOnDate = manager.selectedDate },
            newTask: { addTaskOnDate = manager.selectedDate },
            goToToday: { manager.goToToday() },
            previousMonth: { manager.goToPreviousMonth() },
            nextMonth: { manager.goToNextMonth() }
        )
    }

    /// 할 일 전체를 부모 일정까지 반영해 계산한 뒤 알림을 다시 깐다.
    private func rescheduleNotifications() async {
        // 알림 권한을 종 아이콘 팝오버 안에서만 물으면, 그걸 열지 않은 사용자는 알림이 하나도
        // 울리지 않는다. 미완료 할 일이 처음 생긴 시점에 한 번 묻는다. 시스템은 한 번만 묻고,
        // 거절하면 `.denied` 가 되어 다시 여기로 오지 않는다(헤더 아이콘이 `bell.slash` 로 바뀐다).
        await scheduler.refreshAuthorization()
        if scheduler.authorization == .notDetermined, allTasks.contains(where: { !$0.isCompleted }) {
            _ = await scheduler.requestAuthorization()
        }
        let resolver = TaskResolver(manager: manager, now: Date())
        await scheduler.reschedule(for: resolver.resolve(allTasks))
    }

    private var saveErrorBinding: Binding<Bool> {
        Binding(
            get: { saver.lastErrorMessage != nil },
            set: { if !$0 { saver.clearError() } }
        )
    }
}

// MARK: - 권한 미결정

/// 시스템 권한 팝업 이전에 이유를 먼저 설명하는 사전 안내 화면. (명세서 3.1)
private struct AccessRequestView: View {
    let manager: CalendarManager

    var body: some View {
        VStack(spacing: 16) {
            Image(systemName: "calendar.badge.clock")
                .font(.system(size: 44))
                .foregroundStyle(.tint)

            Text("캘린더 접근이 필요합니다")
                .font(.title2.weight(.semibold))

            Text("캘린더의 일정을 읽고, 이 앱에서 만들거나 고친 일정을 캘린더에 저장해요.\n일정 내용을 밖으로 보내지 않아요.")
                .font(.callout)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)

            Button("캘린더 접근 요청") {
                Task { await manager.requestAccess() }
            }
            .keyboardShortcut(.defaultAction)

            if let errorMessage = manager.errorMessage {
                Text(errorMessage)
                    .font(.caption)
                    .foregroundStyle(.red)
            }
        }
        .padding(40)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

// MARK: - 권한 거부

private struct AccessDeniedView: View {
    @Environment(\.openURL) private var openURL

    private let settingsURL = URL(
        string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Calendars"
    )

    var body: some View {
        VStack(spacing: 16) {
            Image(systemName: "lock.slash")
                .font(.system(size: 44))
                .foregroundStyle(.secondary)

            Text("캘린더 접근이 거부되어 있습니다")
                .font(.title2.weight(.semibold))

            Text("시스템 설정 → 개인정보 보호 및 보안 → 캘린더에서\nStartline을 허용한 뒤 앱을 다시 실행해 주세요.")
                .font(.callout)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)

            if let settingsURL {
                Button("시스템 설정 열기") { openURL(settingsURL) }
            }
        }
        .padding(40)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

#Preview {
    ContentView()
        .modelContainer(for: ManagedTask.self, inMemory: true)
        .environment(PersistenceReporter())
        .environment(DraftEventPreview())
        .environment(GridSelection())
}
