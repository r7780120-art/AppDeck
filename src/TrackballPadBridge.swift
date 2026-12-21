import AppKit
import Foundation

// MARK: - TrackballPad 手势桥接
//
// TrackballPad 把轨迹球手势通过分布式通知 "com.trackballpad.gesture" 广播出来
// （按键 N = N 根手指）。这里接收后转交给 AppDeck 原有的手势处理：
//   · 三指轻点（按键 3 短按）        → 与真实触控板三指轻点相同：固定 / 取消固定光标下的应用或文件夹
//   · 双指 / 三指左右滑（按键 2 / 3）→ 与触控板左右滑动相同：切换分类标签
// 原有的 MultitouchSupport 真实触控板逻辑完全保留，不受影响。

extension ThreeFingerTapManager {
    static let trackballPadNotification = Notification.Name("com.trackballpad.gesture")

    private static var trackballPadObserver: NSObjectProtocol?
    private static var lastTrackballTapTime: TimeInterval = 0

    /// 在 App 启动时调用一次；重复调用无副作用。
    func startTrackballPadBridge() {
        guard Self.trackballPadObserver == nil else { return }
        Self.trackballPadObserver = DistributedNotificationCenter.default().addObserver(
            forName: Self.trackballPadNotification,
            object: nil,
            queue: .main
        ) { note in
            ThreeFingerTapManager.shared.handleTrackballPadGesture(note.userInfo ?? [:])
        }
    }

    private static func string(_ info: [AnyHashable: Any], _ key: String) -> String? {
        if let s = info[key] as? String { return s }
        if let n = info[key] as? NSNumber { return n.stringValue }
        return nil
    }

    private func handleTrackballPadGesture(_ info: [AnyHashable: Any]) {
        let fingers = Int(Self.string(info, "fingers") ?? "") ?? 0
        let kind = Self.string(info, "kind") ?? ""

        switch kind {
        case "tap" where fingers == 3:
            // 与真实三指轻点一致的去抖（0.20 秒）
            let now = CFAbsoluteTimeGetCurrent()
            guard now - Self.lastTrackballTapTime > 0.20 else { return }
            Self.lastTrackballTapTime = now
            Self.performThreeFingerTap()

        case "swipeLeft", "swipeRight":
            // 双指左右滑是触控板上切换标签的原生方式；三指左右滑也一并接受
            guard fingers == 2 || fingers == 3 else { return }
            guard NSApp.isActive, let window = NSApp.keyWindow ?? NSApp.mainWindow, window.isVisible else { return }
            // 与 AppDelegate 中 .swipe 事件一致：向左滑 → 下一个标签（delta 1）
            let delta = (kind == "swipeLeft") ? 1 : -1
            NotificationCenter.default.post(name: .appDeckSwipeTab, object: nil, userInfo: ["delta": delta])

        default:
            break
        }
    }

    /// 供桥接调用：走与真实触控板三指轻点完全相同的派发路径。
    static func performThreeFingerTap() {
        dispatchThreeFingerTapToActiveWindow()
    }
}
