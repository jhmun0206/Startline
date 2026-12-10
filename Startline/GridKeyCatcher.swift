import AppKit
import SwiftUI

/// 달력이 받는 키를 **창 단위**로 잡는다.
///
/// SwiftUI 의 `.focusable()` + `.onKeyPress` 는 macOS 에서 클릭만으로는 초점이 오지 않아
/// (시스템 설정의 "키보드 탐색"이 켜져 있을 때만 온다) 키가 전혀 먹지 않았다.
/// 그래서 초점에 기대지 않고, 이 뷰가 놓인 창으로 들어오는 키를 직접 본다.
///
/// 가로채지 않는 경우:
/// - 글자를 입력하는 중 (필드 편집기가 first responder)
/// - 시트·확인창이 떠 있음
/// - ⌘·⌥·⌃ 와 함께 누름 (메뉴 단축키의 몫)
struct GridKeyCatcher: NSViewRepresentable {
    enum Key { case delete, open, escape, left, right, up, down }

    /// 처리했으면 true. false 면 키를 그대로 흘려보낸다.
    let handler: (Key) -> Bool

    func makeNSView(context: Context) -> CatcherView {
        let view = CatcherView()
        view.handler = handler
        return view
    }

    func updateNSView(_ view: CatcherView, context: Context) {
        // 화면이 다시 그려질 때마다 최신 클로저로 바꾼다. 옛 일정 목록을 붙잡지 않게.
        view.handler = handler
    }

    final class CatcherView: NSView {
        var handler: ((Key) -> Bool)?
        private var monitor: Any?

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            removeMonitor()
            guard window != nil else { return }
            monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
                guard let self, self.shouldHandle(event), let key = Self.key(for: event),
                      self.handler?(key) == true
                else { return event }
                return nil
            }
        }

        deinit { removeMonitor() }

        private func removeMonitor() {
            if let monitor { NSEvent.removeMonitor(monitor) }
            monitor = nil
        }

        private func shouldHandle(_ event: NSEvent) -> Bool {
            guard let window, event.window === window, window.attachedSheet == nil else { return false }
            if window.firstResponder is NSText { return false }
            let blocked: NSEvent.ModifierFlags = [.command, .option, .control]
            return event.modifierFlags.intersection(blocked).isEmpty
        }

        private static func key(for event: NSEvent) -> Key? {
            switch event.keyCode {
            case 51, 117: return .delete      // ⌫, ⌦
            case 36, 76: return .open         // Return, 숫자패드 Enter
            case 53: return .escape
            case 123: return .left
            case 124: return .right
            case 125: return .down
            case 126: return .up
            default: return nil
            }
        }
    }
}
