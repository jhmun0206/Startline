//
//  AddSheetView.swift
//  Startline
//
//  추가 시트. 「일정 추가」와 「할 일 추가」를 한 시트에서 오간다.
//
//  일정을 만든 직후 그 일정에 딸린 할 일로 바로 이어질 수 있어야
//  "미팅을 잡으면서 준비할 일도 같이 만든다"는 흐름이 성립한다.
//

import SwiftUI

struct AddSheetView: View {

    enum Tab: Hashable {
        case event
        case task
    }

    let manager: CalendarManager
    let defaultDate: Date
    /// 드래그로 고른 기간의 마지막 날.
    var defaultEndDate: Date?
    var initialTab: Tab = .event

    @Environment(DraftEventPreview.self) private var draft

    /// 처음 탭은 **만들어질 때** 정한다. 뜬 뒤에 바꾸면 한 박자 늦어 일정 탭이 먼저 보인다.
    @State private var tab: Tab

    init(manager: CalendarManager, defaultDate: Date, defaultEndDate: Date? = nil, initialTab: Tab = .event) {
        self.manager = manager
        self.defaultDate = defaultDate
        self.defaultEndDate = defaultEndDate
        self.initialTab = initialTab
        _tab = State(initialValue: initialTab)
    }

    var body: some View {
        VStack(spacing: 0) {
            Picker("", selection: $tab) {
                Text("일정 추가").tag(Tab.event)
                Text("할 일 추가").tag(Tab.task)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .padding(.horizontal, 20)
            .padding(.top, 16)

            Divider().padding(.top, 12)

            switch tab {
            case .event:
                // 준비 할 일은 이 폼 안에서 여러 개를 한 번에 적는다.
                EventEditorView(
                    manager: manager,
                    event: nil,
                    defaultDate: defaultDate,
                    defaultEndDate: defaultEndDate
                )
            case .task:
                TaskEditorView(
                    task: nil,
                    defaultDueDate: defaultDate,
                    manager: manager
                )
                // 할 일 탭에서는 일정 임시 막대를 거둔다.
                .onAppear { draft.clear() }
            }
        }
        .frame(width: SheetMetrics.width)
    }
}
