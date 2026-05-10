import Foundation
import ApplicationServices
import AppKit

/// Lightweight value type identifying a running app. Used in place of
/// `NSRunningApplication` on the AXBridge protocol surface so it can be
/// mocked in unit tests — `NSRunningApplication` is not constructible
/// for arbitrary bundle IDs.
struct RunningAppInfo: Equatable {
    let pid: pid_t
    let bundleId: String
}

/// Opaque handle returned by `installFocusedWindowObserver` /
/// `installTitleChangedObserver`. Pass back to `removeObserver` for cleanup.
///
/// Init is `internal` (not `fileprivate`) so tests can vend sentinel handles
/// without standing up real AX observers. The fields are optional for the
/// same reason — a test handle has no AX state to clean up.
final class AXObserverHandle {
    let observer: AXObserver?
    let element: AXUIElement?
    let notification: String
    let contextPtr: UnsafeMutableRawPointer?

    init(
        observer: AXObserver? = nil,
        element: AXUIElement? = nil,
        notification: String = "",
        contextPtr: UnsafeMutableRawPointer? = nil
    ) {
        self.observer = observer
        self.element = element
        self.notification = notification
        self.contextPtr = contextPtr
    }
}

protocol AXBridge: AnyObject {
    func isProcessTrusted() -> Bool
    func requestTrust(prompt: Bool) -> Bool

    func frontmostApp() -> RunningAppInfo?
    func focusedWindowTitle(forPid pid: pid_t) -> String?

    func installFocusedWindowObserver(pid: pid_t, callback: @escaping (pid_t) -> Void) -> AXObserverHandle?
    func installTitleChangedObserver(pid: pid_t, callback: @escaping (pid_t) -> Void) -> AXObserverHandle?
    func removeObserver(_ handle: AXObserverHandle)
}

// MARK: - Concrete impl

private final class AXObserverContext {
    let pid: pid_t
    let callback: (pid_t) -> Void
    init(pid: pid_t, callback: @escaping (pid_t) -> Void) {
        self.pid = pid
        self.callback = callback
    }
}

private func axObserverCallback(
    _ observer: AXObserver,
    _ element: AXUIElement,
    _ notification: CFString,
    _ refcon: UnsafeMutableRawPointer?
) {
    guard let refcon = refcon else { return }
    let context = Unmanaged<AXObserverContext>.fromOpaque(refcon).takeUnretainedValue()
    context.callback(context.pid)
}

final class AXBridgeImpl: AXBridge {

    func isProcessTrusted() -> Bool {
        AXIsProcessTrusted()
    }

    func requestTrust(prompt: Bool) -> Bool {
        let key = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
        let options = [key: prompt] as CFDictionary
        return AXIsProcessTrustedWithOptions(options)
    }

    func frontmostApp() -> RunningAppInfo? {
        guard let app = NSWorkspace.shared.frontmostApplication,
              let bundleId = app.bundleIdentifier else { return nil }
        return RunningAppInfo(pid: app.processIdentifier, bundleId: bundleId)
    }

    func focusedWindowTitle(forPid pid: pid_t) -> String? {
        let appElement = AXUIElementCreateApplication(pid)

        var focusedWindow: CFTypeRef?
        let windowResult = AXUIElementCopyAttributeValue(
            appElement,
            kAXFocusedWindowAttribute as CFString,
            &focusedWindow
        )
        guard windowResult == .success, let focusedWindow = focusedWindow else { return nil }
        // Force-cast is safe: kAXFocusedWindowAttribute returns AXUIElement.
        let windowElement = focusedWindow as! AXUIElement

        var title: CFTypeRef?
        let titleResult = AXUIElementCopyAttributeValue(
            windowElement,
            kAXTitleAttribute as CFString,
            &title
        )
        guard titleResult == .success else { return nil }
        return title as? String
    }

    func installFocusedWindowObserver(
        pid: pid_t,
        callback: @escaping (pid_t) -> Void
    ) -> AXObserverHandle? {
        install(pid: pid, notification: kAXFocusedWindowChangedNotification, callback: callback)
    }

    func installTitleChangedObserver(
        pid: pid_t,
        callback: @escaping (pid_t) -> Void
    ) -> AXObserverHandle? {
        install(pid: pid, notification: kAXTitleChangedNotification, callback: callback)
    }

    func removeObserver(_ handle: AXObserverHandle) {
        guard let observer = handle.observer, let element = handle.element else { return }
        let runLoopSource = AXObserverGetRunLoopSource(observer)
        CFRunLoopRemoveSource(CFRunLoopGetMain(), runLoopSource, .defaultMode)
        AXObserverRemoveNotification(
            observer,
            element,
            handle.notification as CFString
        )
        if let ptr = handle.contextPtr {
            Unmanaged<AXObserverContext>.fromOpaque(ptr).release()
        }
    }

    // MARK: -

    private func install(
        pid: pid_t,
        notification: String,
        callback: @escaping (pid_t) -> Void
    ) -> AXObserverHandle? {
        let context = AXObserverContext(pid: pid, callback: callback)
        let contextPtr = Unmanaged.passRetained(context).toOpaque()

        var observerOpt: AXObserver?
        let createResult = AXObserverCreate(pid, axObserverCallback, &observerOpt)
        guard createResult == .success, let observer = observerOpt else {
            Unmanaged<AXObserverContext>.fromOpaque(contextPtr).release()
            return nil
        }

        let element = AXUIElementCreateApplication(pid)
        let addResult = AXObserverAddNotification(
            observer,
            element,
            notification as CFString,
            contextPtr
        )
        guard addResult == .success else {
            Unmanaged<AXObserverContext>.fromOpaque(contextPtr).release()
            return nil
        }

        CFRunLoopAddSource(
            CFRunLoopGetMain(),
            AXObserverGetRunLoopSource(observer),
            .defaultMode
        )

        return AXObserverHandle(
            observer: observer,
            element: element,
            notification: notification,
            contextPtr: contextPtr
        )
    }
}
