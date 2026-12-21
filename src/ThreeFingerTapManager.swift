import AppKit
import Foundation

final class ThreeFingerTapManager {
    static let shared = ThreeFingerTapManager()

    private struct MTPoint {
        var x: Float
        var y: Float
    }

    private struct MTVector {
        var position: MTPoint
        var velocity: MTPoint
    }

    private struct MTTouch {
        var frame: Int32
        var timestamp: Double
        var pathIndex: Int32
        var state: UInt32
        var fingerID: Int32
        var handID: Int32
        var normalizedVector: MTVector
        var zTotal: Float
        var field9: Int32
        var angle: Float
        var majorAxis: Float
        var minorAxis: Float
        var absoluteVector: MTVector
        var field14: Int32
        var field15: Int32
        var zDensity: Float
    }

    private struct TapSession {
        var startTime: Double
        var maxFingers: Int
        var initialPositions: [Int32: MTPoint]
        var cancelled: Bool
    }

    private typealias MTContactCallback = @convention(c) (
        UnsafeMutableRawPointer?,
        UnsafeMutableRawPointer?,
        Int32,
        Double,
        Int32
    ) -> Int32

    private typealias MTDeviceCreateListFn = @convention(c) () -> Unmanaged<CFArray>?
    private typealias MTRegisterCallbackFn = @convention(c) (UnsafeMutableRawPointer, MTContactCallback) -> Void
    private typealias MTDeviceStartFn = @convention(c) (UnsafeMutableRawPointer, Int32) -> Void
    private typealias MTDeviceStopFn = @convention(c) (UnsafeMutableRawPointer) -> Void

    private var frameworkHandle: UnsafeMutableRawPointer?
    private var mtCreateList: MTDeviceCreateListFn?
    private var mtRegisterCallback: MTRegisterCallbackFn?
    private var mtStart: MTDeviceStartFn?
    private var mtStop: MTDeviceStopFn?

    private var activeDevices: [UnsafeMutableRawPointer] = []
    private var sessions: [UInt: TapSession] = [:]
    private let lock = NSLock()
    private var isRunning = false
    private var lastTriggerTime: TimeInterval = 0

    private init() {
        loadFramework()
    }

    private func loadFramework() {
        let path = "/System/Library/PrivateFrameworks/MultitouchSupport.framework/MultitouchSupport"
        guard let handle = dlopen(path, RTLD_LAZY) else { return }
        frameworkHandle = handle

        if let sym = dlsym(handle, "MTDeviceCreateList") {
            mtCreateList = unsafeBitCast(sym, to: MTDeviceCreateListFn.self)
        }
        if let sym = dlsym(handle, "MTRegisterContactFrameCallback") {
            mtRegisterCallback = unsafeBitCast(sym, to: MTRegisterCallbackFn.self)
        }
        if let sym = dlsym(handle, "MTDeviceStart") {
            mtStart = unsafeBitCast(sym, to: MTDeviceStartFn.self)
        }
        if let sym = dlsym(handle, "MTDeviceStop") {
            mtStop = unsafeBitCast(sym, to: MTDeviceStopFn.self)
        }
    }

    func start() {
        lock.lock()
        defer { lock.unlock() }
        guard !isRunning,
              let mtCreateList,
              let mtRegisterCallback,
              let mtStart,
              let list = mtCreateList()?.takeRetainedValue() else {
            return
        }

        isRunning = true
        sessions.removeAll()
        activeDevices.removeAll()

        let count = CFArrayGetCount(list)
        for i in 0..<count {
            guard let rawPtr = CFArrayGetValueAtIndex(list, i) else { continue }
            let dev = UnsafeMutableRawPointer(mutating: rawPtr)
            mtRegisterCallback(dev, Self.contactCallback)
            mtStart(dev, 0)
            activeDevices.append(dev)
        }
    }

    func stop() {
        lock.lock()
        let devices = activeDevices
        activeDevices.removeAll()
        sessions.removeAll()
        isRunning = false
        lock.unlock()

        guard let mtStop else { return }
        for dev in devices {
            mtStop(dev)
        }
    }

    private static let contactCallback: MTContactCallback = { device, touchesPtr, numTouches, timestamp, _ in
        ThreeFingerTapManager.shared.handleFrame(
            device: device,
            touchesPtr: touchesPtr,
            numTouches: Int(numTouches),
            timestamp: timestamp
        )
        return 0
    }

    private func handleFrame(
        device: UnsafeMutableRawPointer?,
        touchesPtr: UnsafeMutableRawPointer?,
        numTouches: Int,
        timestamp: Double
    ) {
        guard let device, numTouches >= 0, numTouches <= 12 else { return }

        var activeTouches: [MTTouch] = []
        if numTouches > 0, let touchesPtr {
            let buffer = touchesPtr.bindMemory(to: MTTouch.self, capacity: numTouches)
            for i in 0..<numTouches {
                let t = buffer[i]
                // state 3 = touch down, state 4 = touching
                if t.state == 3 || t.state == 4 {
                    activeTouches.append(t)
                }
            }
        }

        let devKey = UInt(bitPattern: device)
        var shouldTrigger = false

        lock.lock()
        guard isRunning else {
            lock.unlock()
            return
        }

        let activeCount = activeTouches.count
        if activeCount > 0 {
            if var session = sessions[devKey] {
                if activeCount > session.maxFingers {
                    session.maxFingers = activeCount
                }
                if session.maxFingers > 3 || (timestamp - session.startTime) > 0.35 {
                    session.cancelled = true
                }
                if !session.cancelled {
                    for t in activeTouches {
                        if let startPos = session.initialPositions[t.pathIndex] {
                            let dx = t.normalizedVector.position.x - startPos.x
                            let dy = t.normalizedVector.position.y - startPos.y
                            if (dx * dx + dy * dy) > (0.06 * 0.06) {
                                session.cancelled = true
                                break
                            }
                        } else {
                            session.initialPositions[t.pathIndex] = t.normalizedVector.position
                        }
                    }
                }
                sessions[devKey] = session
            } else {
                var positions: [Int32: MTPoint] = [:]
                for t in activeTouches {
                    positions[t.pathIndex] = t.normalizedVector.position
                }
                sessions[devKey] = TapSession(
                    startTime: timestamp,
                    maxFingers: activeCount,
                    initialPositions: positions,
                    cancelled: activeCount > 3
                )
            }
        } else if let session = sessions.removeValue(forKey: devKey) {
            if !session.cancelled && session.maxFingers == 3 && (timestamp - session.startTime) <= 0.35 {
                let now = CFAbsoluteTimeGetCurrent()
                if now - lastTriggerTime > 0.20 {
                    lastTriggerTime = now
                    shouldTrigger = true
                }
            }
        }
        lock.unlock()

        if shouldTrigger {
            DispatchQueue.main.async {
                Self.dispatchThreeFingerTapToActiveWindow()
            }
        }
    }

    static func dispatchThreeFingerTapToActiveWindow() {
        guard NSApp.isActive,
              let window = NSApp.keyWindow ?? NSApp.mainWindow,
              window.isVisible,
              let contentView = window.contentView else {
            return
        }

        let screenPoint = NSEvent.mouseLocation
        let windowPoint = window.convertPoint(fromScreen: screenPoint)
        guard contentView.bounds.contains(contentView.convert(windowPoint, from: nil)) else {
            return
        }

        MiddleClickNSView.isThreeFingerTapHitTest = true
        let hit = contentView.hitTest(windowPoint) as? MiddleClickNSView
        MiddleClickNSView.isThreeFingerTapHitTest = false

        hit?.action()
    }
}
