// SPDX-License-Identifier: BSD-2-Clause-Patent
import AppKit
import ApplicationServices
import CoreGraphics
import Foundation

enum WindowAvoidanceTool {
    static let id = "适配窗口"
    static let symbol = "rectangle.tophalf.inset.filled"
}

enum WindowAvoidanceMode: String, Codable, CaseIterable {
    case off = "关闭"
    case portrait = "仅竖屏"
    case always = "横竖屏"

    func allowsAutomatic(isPortrait: Bool) -> Bool {
        switch self {
        case .off: return false
        case .portrait: return isPortrait
        case .always: return true
        }
    }
}

struct WindowAvoidanceEnvironment: Equatable, Sendable {
    /// Display full bounds in CG top-left coordinates.
    let screenBounds: CGRect
    /// Display visible bounds (excluding menu bar and Dock) in CG top-left coordinates.
    let visibleBounds: CGRect
    /// Keyboard panel frame in CG top-left coordinates.
    let panelFrame: CGRect
    /// Optional drag grip frame in CG top-left coordinates.
    let gripFrame: CGRect?

    var isPortrait: Bool { screenBounds.height > screenBounds.width }

    /// The top Y edge (in CG top-left coordinates) occupied by the keyboard and any grip directly above it.
    var obstacleTopY: CGFloat {
        if let grip = gripFrame, grip.maxY <= panelFrame.minY + 4 {
            let fullGripTop = min(panelFrame.minY, grip.minY)
            // In tight landscape layouts, trim the 10pt transparent padding above the centered drag pill
            // so apps get extra vertical room while keeping the pill fully visible and grabbable.
            let tightSpace = (fullGripTop - visibleBounds.minY) < 360
            if !isPortrait && tightSpace {
                return min(panelFrame.minY, fullGripTop + 10)
            }
            return fullGripTop
        }
        return panelFrame.minY
    }

    var availableHeightAboveKeyboard: CGFloat {
        obstacleTopY - visibleBounds.minY
    }
}

enum WindowAvoidanceLayout {
    static let minimumUsableHeight: CGFloat = 180
    static let minimumManualHeight: CGFloat = 120
    static let positionTolerance: CGFloat = 16

    /// Converts an AppKit bottom-left screen rect into CoreGraphics top-left screen coordinates.
    static func cgRect(fromAppKit rect: CGRect, primaryScreenMaxY: CGFloat) -> CGRect {
        CGRect(x: rect.minX, y: primaryScreenMaxY - rect.maxY, width: rect.width, height: rect.height)
    }

    /// Returns true if `window` primarily resides on the same display as `env`.
    static func isWindowOnSameScreen(_ window: CGRect, env: WindowAvoidanceEnvironment) -> Bool {
        let inter = window.intersection(env.screenBounds)
        guard !inter.isNull, window.width > 0, window.height > 0 else { return false }
        let areaRatio = (inter.width * inter.height) / (window.width * window.height)
        return areaRatio >= 0.45 || env.screenBounds.contains(CGPoint(x: window.midX, y: window.midY))
    }

    /// Computes the target CG frame to fit `window` above the keyboard.
    /// - Parameter manual: When true (toolbar button click), always snaps the window cleanly to fill
    ///   the full upper area above the keyboard in both portrait and landscape. When false (automatic
    ///   avoidance), only adjusts windows that actually overlap a lower-half keyboard, preserving
    ///   horizontal bounds.
    static func fittedFrame(for window: CGRect, in env: WindowAvoidanceEnvironment, manual: Bool) -> CGRect? {
        guard isWindowOnSameScreen(window, env: env) else { return nil }
        let availHeight = env.availableHeightAboveKeyboard
        let minHeight = manual ? minimumManualHeight : minimumUsableHeight
        guard availHeight >= minHeight else { return nil }
        let topY = env.visibleBounds.minY
        let bottomY = env.obstacleTopY

        if manual {
            return CGRect(x: env.visibleBounds.minX.rounded(), y: topY.rounded(),
                          width: env.visibleBounds.width.rounded(), height: availHeight.rounded())
        }

        // Automatic mode: only avoid keyboards anchored in the lower half of the display.
        guard env.panelFrame.midY >= env.visibleBounds.midY else { return nil }
        let overlapsHorizontally = window.maxX > env.panelFrame.minX + 4 && window.minX < env.panelFrame.maxX - 4
        let overlapsVertically = window.maxY > bottomY + 2
        guard overlapsHorizontally && overlapsVertically else { return nil }

        let targetY: CGFloat
        let targetHeight: CGFloat
        if window.height <= availHeight {
            targetHeight = window.height
            targetY = max(topY, bottomY - targetHeight)
        } else {
            targetY = topY
            targetHeight = availHeight
        }
        return CGRect(x: window.minX.rounded(), y: targetY.rounded(),
                      width: window.width.rounded(), height: targetHeight.rounded())
    }

    /// Detects whether an untracked window is already neatly docked between the menu bar and keyboard
    /// in portrait mode (e.g., manually arranged before the keyboard hid for the first time).
    static func isPreDockedAboveKeyboard(_ window: CGRect, in env: WindowAvoidanceEnvironment) -> Bool {
        guard env.isPortrait, isWindowOnSameScreen(window, env: env) else { return false }
        let nearTop = abs(window.minY - env.visibleBounds.minY) <= 18
        let nearKeyboardTop = abs(window.maxY - env.obstacleTopY) <= 24
        let wideEnough = window.width >= env.visibleBounds.width - 48
        let notAlreadyFull = window.height < env.visibleBounds.height - 60
        return nearTop && nearKeyboardTop && wideEnough && notAlreadyFull
    }

    static func framesApproximatelyEqual(_ a: CGRect, _ b: CGRect, tolerance: CGFloat = positionTolerance) -> Bool {
        abs(a.minX - b.minX) <= tolerance &&
        abs(a.minY - b.minY) <= tolerance &&
        abs(a.width - b.width) <= tolerance &&
        abs(a.height - b.height) <= tolerance
    }

    /// Computes the frame to restore when the keyboard hides or the user toggles the fit button off.
    /// Returns nil if the user manually moved or resized the window vertically away from `record.appliedFrame`.
    static func restoredFrame(for record: WindowAvoidanceRecord, currentFrame: CGRect,
                              visibleBounds: CGRect, isPortrait: Bool,
                              expandOnHide: Bool, forceOriginalOnly: Bool = false) -> CGRect? {
        let verticalUnchanged =
            abs(currentFrame.minY - record.appliedFrame.minY) <= positionTolerance &&
            abs(currentFrame.height - record.appliedFrame.height) <= positionTolerance
        guard verticalUnchanged else { return nil }

        let horizontalUnchanged =
            abs(currentFrame.minX - record.appliedFrame.minX) <= positionTolerance &&
            abs(currentFrame.width - record.appliedFrame.width) <= positionTolerance

        let shouldExpand: Bool
        if forceOriginalOnly || !expandOnHide {
            shouldExpand = false
        } else {
            let originalWasFullish = record.originalFrame.height >= record.visibleBoundsAtFit.height - 48
            shouldExpand = record.fittedManually || (isPortrait && (record.wasPreDocked || originalWasFullish))
        }

        if shouldExpand {
            if horizontalUnchanged && (record.fittedManually || record.wasPreDocked || record.originalFrame.width >= visibleBounds.width - 48) {
                return CGRect(x: visibleBounds.minX.rounded(), y: visibleBounds.minY.rounded(),
                              width: visibleBounds.width.rounded(), height: visibleBounds.height.rounded())
            }
            return CGRect(x: currentFrame.minX.rounded(), y: visibleBounds.minY.rounded(),
                          width: currentFrame.width.rounded(), height: visibleBounds.height.rounded())
        }

        let targetX = horizontalUnchanged ? record.originalFrame.minX : currentFrame.minX
        let targetW = horizontalUnchanged ? record.originalFrame.width : currentFrame.width
        let clampedW = min(targetW, visibleBounds.width)
        let clampedH = min(record.originalFrame.height, visibleBounds.height)
        let clampedX = max(visibleBounds.minX, min(targetX, visibleBounds.maxX - clampedW))
        let clampedY = max(visibleBounds.minY, min(record.originalFrame.minY, visibleBounds.maxY - clampedH))
        return CGRect(x: clampedX.rounded(), y: clampedY.rounded(),
                      width: clampedW.rounded(), height: clampedH.rounded())
    }
}

struct WindowAvoidanceRecord: Equatable, Sendable {
    let originalFrame: CGRect
    var appliedFrame: CGRect
    let visibleBoundsAtFit: CGRect
    var fittedManually: Bool
    var wasPreDocked: Bool
}

/// Pure, deterministic tracker for windows currently adjusted above the keyboard.
struct WindowAvoidanceState<Key: Hashable> {
    private(set) var records: [Key: WindowAvoidanceRecord] = [:]

    var isEmpty: Bool { records.isEmpty }

    func isTracked(_ key: Key) -> Bool {
        records[key] != nil
    }

    /// Computes a fit action for `key` given its current frame. Never overwrites `originalFrame`
    /// if the window is already tracked (e.g., when keyboard resizes or switches layout).
    func planFit(for key: Key, currentFrame: CGRect, in env: WindowAvoidanceEnvironment,
                 manual: Bool) -> CGRect? {
        let baseFrame = records[key]?.originalFrame ?? currentFrame
        guard let target = WindowAvoidanceLayout.fittedFrame(for: baseFrame, in: env, manual: manual) else {
            return nil
        }
        // In manual mode, if the window is already at the target frame (e.g., pre-docked),
        // we still return `target` so the caller can register it or toggle it cleanly.
        if !manual && WindowAvoidanceLayout.framesApproximatelyEqual(currentFrame, target, tolerance: 2) {
            return nil
        }
        return target
    }

    mutating func recordFit(for key: Key, originalFrame: CGRect, appliedFrame: CGRect,
                            in env: WindowAvoidanceEnvironment, manual: Bool, wasPreDocked: Bool) {
        if var existing = records[key] {
            existing.appliedFrame = appliedFrame
            existing.fittedManually = existing.fittedManually || manual
            records[key] = existing
        } else {
            records[key] = WindowAvoidanceRecord(
                originalFrame: originalFrame,
                appliedFrame: appliedFrame,
                visibleBoundsAtFit: env.visibleBounds,
                fittedManually: manual,
                wasPreDocked: wasPreDocked
            )
        }
    }

    mutating func remove(_ key: Key) -> WindowAvoidanceRecord? {
        records.removeValue(forKey: key)
    }

    mutating func removeAll() -> [(Key, WindowAvoidanceRecord)] {
        let items = Array(records)
        records.removeAll()
        return items
    }
}

enum WindowFitFeedback: Equatable, Sendable {
    case fitted
    case fittedMinHeight
    case restored
    case expanded
    case needsAccessibility
    case unavailable
    case noSpace

    var message: String {
        switch self {
        case .fitted: return "窗口已适配到键盘上方"
        case .fittedMinHeight: return "已适配（受应用最小高度限制）"
        case .restored: return "窗口已恢复"
        case .expanded: return "窗口已充满屏幕"
        case .needsAccessibility: return "请先开启辅助功能"
        case .unavailable: return "当前窗口不支持调整"
        case .noSpace: return "键盘上方空间不足"
        }
    }
}

private struct AXWindowKey: Hashable {
    let pid: pid_t
    let element: AXUIElement
}

/// Manages non-blocking Accessibility window adjustments on a serial background queue.
@MainActor
final class WindowAvoidanceController {
    private static let excludedBundleIDs: Set<String> = [
        "org.elden.EldenKeyboard",
        "com.apple.dock",
        "com.apple.Spotlight",
        "com.apple.campo",
        "com.apple.notificationcenterui",
        "com.apple.controlcenter",
        "com.apple.WindowManager",
        "com.apple.loginwindow",
        "com.apple.ScreenSaver.Engine",
    ]

    private let queue = DispatchQueue(label: "org.elden.EldenKeyboard.windowAvoidance", qos: .userInitiated)
    private var state = WindowAvoidanceState<AXWindowKey>()
    private var lastExternalApp: NSRunningApplication?
    private var lastEnvironment: WindowAvoidanceEnvironment?
    private var epoch: UInt64 = 0

    var onActiveWindowFittedChanged: ((Bool) -> Void)?

    func noteActiveApplication(_ app: NSRunningApplication?) {
        guard let app, isEligibleApp(app) else { return }
        lastExternalApp = app
        publishFittedState()
    }

    func makeEnvironment(panel: NSWindow, grip: NSWindow?) -> WindowAvoidanceEnvironment? {
        guard let screen = panel.screen ?? NSScreen.main ?? NSScreen.screens.first else { return nil }
        let primaryMaxY = NSScreen.screens.first?.frame.maxY ?? screen.frame.maxY
        let screenCG = WindowAvoidanceLayout.cgRect(fromAppKit: screen.frame, primaryScreenMaxY: primaryMaxY)
        let visibleCG = WindowAvoidanceLayout.cgRect(fromAppKit: screen.visibleFrame, primaryScreenMaxY: primaryMaxY)
        let panelCG = WindowAvoidanceLayout.cgRect(fromAppKit: panel.frame, primaryScreenMaxY: primaryMaxY)
        let gripCG: CGRect?
        if let grip, grip.isVisible {
            gripCG = WindowAvoidanceLayout.cgRect(fromAppKit: grip.frame, primaryScreenMaxY: primaryMaxY)
        } else {
            let computed = KeyboardGeometry.gripFrame(for: panel.frame, in: screen.visibleFrame)
            gripCG = WindowAvoidanceLayout.cgRect(fromAppKit: computed, primaryScreenMaxY: primaryMaxY)
        }
        return WindowAvoidanceEnvironment(screenBounds: screenCG, visibleBounds: visibleCG,
                                          panelFrame: panelCG, gripFrame: gripCG)
    }

    private func isEligibleApp(_ app: NSRunningApplication) -> Bool {
        guard app.processIdentifier != getpid(), !app.isTerminated else { return false }
        if let id = app.bundleIdentifier, Self.excludedBundleIDs.contains(id) { return false }
        return true
    }

    private func targetApplication() -> NSRunningApplication? {
        if let front = NSWorkspace.shared.frontmostApplication, isEligibleApp(front) {
            lastExternalApp = front
            return front
        }
        if let last = lastExternalApp, isEligibleApp(last) {
            return last
        }
        return nil
    }

    private func publishFittedState() {
        let activePid = targetApplication()?.processIdentifier
        let fitted = activePid.map { pid in state.records.keys.contains { $0.pid == pid } } ?? false
        onActiveWindowFittedChanged?(fitted)
    }

    /// Manual toolbar button action: fits the frontmost app's first standard window above the keyboard,
    /// or toggles it back to its restored/expanded frame if already fitted above the keyboard.
    func toggleFitFrontmostWindow(panel: NSWindow, grip: NSWindow?, expandOnHide: Bool,
                                  completion: @escaping @MainActor (WindowFitFeedback) -> Void) {
        guard AXIsProcessTrusted() else {
            completion(.needsAccessibility)
            return
        }
        guard let env = makeEnvironment(panel: panel, grip: grip) else {
            completion(.unavailable)
            return
        }
        guard env.availableHeightAboveKeyboard >= WindowAvoidanceLayout.minimumManualHeight else {
            completion(.noSpace)
            return
        }
        guard let app = targetApplication() else {
            completion(.unavailable)
            return
        }
        lastEnvironment = env
        let pid = app.processIdentifier
        let ticket = epoch
        let snapshotRecords = state.records

        queue.async { [weak self] in
            guard let (window, currentFrame) = Self.resolveFrontmostWindow(pid: pid) else {
                Task { @MainActor in completion(.unavailable) }
                return
            }
            let key = AXWindowKey(pid: pid, element: window)

            // Only toggle back when the window is already tracked AND sitting at its fitted frame
            // (not stuck unchanged at originalFrame unless it was pre-docked above the keyboard).
            if let existing = snapshotRecords[key],
               WindowAvoidanceLayout.framesApproximatelyEqual(currentFrame, existing.appliedFrame),
               (existing.wasPreDocked || !WindowAvoidanceLayout.framesApproximatelyEqual(existing.appliedFrame, existing.originalFrame, tolerance: 4))
            {
                if let restore = WindowAvoidanceLayout.restoredFrame(
                    for: existing, currentFrame: currentFrame,
                    visibleBounds: env.visibleBounds, isPortrait: env.isPortrait,
                    expandOnHide: expandOnHide
                ) {
                    _ = Self.applyFrame(restore, to: window, pid: pid, bounds: env.screenBounds)
                    let expanded = expandOnHide &&
                        abs(restore.height - env.visibleBounds.height) <= 4 &&
                        abs(restore.width - env.visibleBounds.width) <= 4
                    Task { @MainActor [weak self] in
                        guard let self, self.epoch == ticket else { return }
                        _ = self.state.remove(key)
                        self.publishFittedState()
                        completion(expanded ? .expanded : .restored)
                    }
                    return
                }
            }

            let baseFrame = snapshotRecords[key]?.originalFrame ?? currentFrame
            let preDocked = snapshotRecords[key]?.wasPreDocked ??
                WindowAvoidanceLayout.isPreDockedAboveKeyboard(currentFrame, in: env)
            guard let target = WindowAvoidanceLayout.fittedFrame(for: baseFrame, in: env, manual: true) else {
                Task { @MainActor in completion(.noSpace) }
                return
            }
            guard let applied = Self.applyFrame(target, to: window, pid: pid, bounds: env.screenBounds) else {
                Task { @MainActor in completion(.unavailable) }
                return
            }
            let moved = !WindowAvoidanceLayout.framesApproximatelyEqual(applied, currentFrame, tolerance: 2)
            let alignedTopAndWidth =
                abs(applied.minY - target.minY) <= WindowAvoidanceLayout.positionTolerance &&
                abs(applied.width - target.width) <= 32
            let hitMinHeight = applied.height > target.height + 12

            // Reject a complete no-op when the window didn't move at all and isn't aligned to the target.
            if !moved && !alignedTopAndWidth {
                Task { @MainActor in completion(.unavailable) }
                return
            }
            let feedback: WindowFitFeedback = hitMinHeight ? .fittedMinHeight : .fitted
            Task { @MainActor [weak self] in
                guard let self, self.epoch == ticket else { return }
                self.state.recordFit(for: key, originalFrame: baseFrame, appliedFrame: applied,
                                     in: env, manual: true, wasPreDocked: preDocked)
                self.publishFittedState()
                completion(feedback)
            }
        }
    }

    /// Automatically fits the frontmost window when the keyboard appears or the active app changes.
    func applyAutomaticIfNeeded(panel: NSWindow, grip: NSWindow?, mode: WindowAvoidanceMode) {
        guard AXIsProcessTrusted() else { return }
        guard let env = makeEnvironment(panel: panel, grip: grip) else { return }
        lastEnvironment = env
        guard mode.allowsAutomatic(isPortrait: env.isPortrait) else { return }
        guard let app = targetApplication() else { return }
        let pid = app.processIdentifier
        let ticket = epoch
        let snapshotRecords = state.records

        queue.async { [weak self] in
            guard let (window, currentFrame) = Self.resolveFrontmostWindow(pid: pid) else { return }
            let key = AXWindowKey(pid: pid, element: window)

            if snapshotRecords[key] == nil,
               WindowAvoidanceLayout.isPreDockedAboveKeyboard(currentFrame, in: env) {
                // Window is already neatly docked between menu bar and keyboard in portrait;
                // track it so hiding the keyboard expands it smoothly to fill the screen.
                Task { @MainActor [weak self] in
                    guard let self, self.epoch == ticket else { return }
                    self.state.recordFit(for: key, originalFrame: currentFrame, appliedFrame: currentFrame,
                                         in: env, manual: false, wasPreDocked: true)
                    self.publishFittedState()
                }
                return
            }

            let baseFrame = snapshotRecords[key]?.originalFrame ?? currentFrame
            guard let target = WindowAvoidanceLayout.fittedFrame(for: baseFrame, in: env, manual: false) else {
                return
            }
            guard !WindowAvoidanceLayout.framesApproximatelyEqual(currentFrame, target, tolerance: 2) else {
                return
            }
            guard let applied = Self.applyFrame(target, to: window, pid: pid, bounds: env.screenBounds) else {
                return
            }
            guard !WindowAvoidanceLayout.framesApproximatelyEqual(applied, currentFrame, tolerance: 2)
                || WindowAvoidanceLayout.framesApproximatelyEqual(applied, target) else { return }
            Task { @MainActor [weak self] in
                guard let self, self.epoch == ticket else { return }
                self.state.recordFit(for: key, originalFrame: baseFrame, appliedFrame: applied,
                                     in: env, manual: false, wasPreDocked: false)
                self.publishFittedState()
            }
        }
    }

    /// Re-adjusts currently tracked windows (and optionally fits frontmost window if auto mode is enabled)
    /// when the keyboard moves, resizes, or switches layout while visible.
    func keyboardFrameDidChange(panel: NSWindow, grip: NSWindow?, mode: WindowAvoidanceMode) {
        guard panel.isVisible, AXIsProcessTrusted() else { return }
        guard let env = makeEnvironment(panel: panel, grip: grip) else { return }
        lastEnvironment = env
        let ticket = epoch
        let tracked = Array(state.records)

        if !tracked.isEmpty {
            queue.async { [weak self] in
                var updates: [(AXWindowKey, CGRect)] = []
                for (key, record) in tracked {
                    guard let current = Self.readFrame(of: key.element) else { continue }
                    guard WindowAvoidanceLayout.framesApproximatelyEqual(current, record.appliedFrame) else { continue }
                    guard let target = WindowAvoidanceLayout.fittedFrame(
                        for: record.originalFrame, in: env, manual: record.fittedManually
                    ) else { continue }
                    if !WindowAvoidanceLayout.framesApproximatelyEqual(current, target, tolerance: 2) {
                        if let applied = Self.applyFrame(target, to: key.element, pid: key.pid, bounds: env.screenBounds) {
                            updates.append((key, applied))
                        }
                    }
                }
                guard !updates.isEmpty else { return }
                Task { @MainActor [weak self] in
                    guard let self, self.epoch == ticket else { return }
                    for (key, applied) in updates {
                        if let existing = self.state.records[key] {
                            self.state.recordFit(for: key, originalFrame: existing.originalFrame,
                                                 appliedFrame: applied, in: env,
                                                 manual: existing.fittedManually,
                                                 wasPreDocked: existing.wasPreDocked)
                        }
                    }
                }
            }
        }

        if mode.allowsAutomatic(isPortrait: env.isPortrait) {
            applyAutomaticIfNeeded(panel: panel, grip: grip, mode: mode)
        }
    }

    /// Restores or expands all adjusted windows when the keyboard is hidden.
    func keyboardDidHide(panel: NSWindow, mode: WindowAvoidanceMode, expandOnHide: Bool) {
        guard AXIsProcessTrusted() else {
            _ = state.removeAll()
            publishFittedState()
            return
        }
        let env = makeEnvironment(panel: panel, grip: nil) ?? lastEnvironment
        let tracked = state.removeAll()
        publishFittedState()
        epoch &+= 1

        let fallbackApp = tracked.isEmpty && mode.allowsAutomatic(isPortrait: env?.isPortrait ?? false) && expandOnHide
            ? targetApplication() : nil
        guard !tracked.isEmpty || fallbackApp != nil, let env else { return }

        queue.async {
            for (key, record) in tracked {
                guard Self.isWindowAdjustable(key.element),
                      let current = Self.readFrame(of: key.element) else { continue }
                if let restore = WindowAvoidanceLayout.restoredFrame(
                    for: record, currentFrame: current,
                    visibleBounds: env.visibleBounds, isPortrait: env.isPortrait,
                    expandOnHide: expandOnHide
                ) {
                    _ = Self.applyFrame(restore, to: key.element, pid: key.pid, bounds: env.screenBounds)
                }
            }
            // If no tracked record existed yet, still expand a pre-docked portrait window smoothly on hide.
            if let app = fallbackApp, env.isPortrait, expandOnHide,
               let (window, current) = Self.resolveFrontmostWindow(pid: app.processIdentifier),
               WindowAvoidanceLayout.isPreDockedAboveKeyboard(current, in: env) {
                _ = Self.applyFrame(env.visibleBounds, to: window, pid: app.processIdentifier, bounds: env.screenBounds)
            }
        }
    }

    /// Clears stale frames when display geometry/orientation changes (e.g., Portrait <-> Landscape rotation).
    func screenParametersDidChange(panel: NSWindow, grip: NSWindow?, mode: WindowAvoidanceMode) {
        guard let env = makeEnvironment(panel: panel, grip: grip) else { return }
        if let prev = lastEnvironment, prev.screenBounds.size != env.screenBounds.size {
            epoch &+= 1
            _ = state.removeAll()
            publishFittedState()
        }
        lastEnvironment = env
        if panel.isVisible {
            applyAutomaticIfNeeded(panel: panel, grip: grip, mode: mode)
        }
    }

    /// Synchronous best-effort restore when EldenKeyboard is terminating.
    func restoreAllSynchronously(expandOnHide: Bool) {
        let tracked = state.removeAll()
        publishFittedState()
        guard !tracked.isEmpty, AXIsProcessTrusted(), let env = lastEnvironment else { return }
        for (key, record) in tracked {
            AXUIElementSetMessagingTimeout(key.element, 0.08)
            guard Self.isWindowAdjustable(key.element),
                  let current = Self.readFrame(of: key.element) else { continue }
            if let restore = WindowAvoidanceLayout.restoredFrame(
                for: record, currentFrame: current,
                visibleBounds: env.visibleBounds, isPortrait: env.isPortrait,
                expandOnHide: expandOnHide
            ) {
                _ = Self.applyFrame(restore, to: key.element, pid: key.pid, bounds: env.screenBounds)
            }
        }
    }

    // MARK: - Accessibility Helpers (nonisolated, run on serial background queue)

    nonisolated private static func resolveFrontmostWindow(pid: pid_t) -> (AXUIElement, CGRect)? {
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.15)
        var candidates: [AXUIElement] = []
        for attr in [kAXFocusedWindowAttribute, kAXMainWindowAttribute] {
            var ref: CFTypeRef?
            if AXUIElementCopyAttributeValue(app, attr as CFString, &ref) == .success,
               let value = ref, CFGetTypeID(value) == AXUIElementGetTypeID() {
                let win = value as! AXUIElement
                if !candidates.contains(win) { candidates.append(win) }
            }
        }
        if candidates.isEmpty {
            var windowsRef: CFTypeRef?
            if AXUIElementCopyAttributeValue(app, kAXWindowsAttribute as CFString, &windowsRef) == .success,
               let list = windowsRef as? [AXUIElement] {
                candidates.append(contentsOf: list.prefix(4))
            }
        }
        for win in candidates {
            AXUIElementSetMessagingTimeout(win, 0.15)
            guard isWindowAdjustable(win), let frame = readFrame(of: win) else { continue }
            return (win, frame)
        }
        return nil
    }

    nonisolated private static func isWindowAdjustable(_ win: AXUIElement) -> Bool {
        var roleRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(win, kAXRoleAttribute as CFString, &roleRef) == .success,
              (roleRef as? String) == "AXWindow" else { return false }

        var subroleRef: CFTypeRef?
        if AXUIElementCopyAttributeValue(win, kAXSubroleAttribute as CFString, &subroleRef) == .success,
           let subrole = subroleRef as? String {
            let blocked: Set<String> = [
                "AXDialog", "AXSystemDialog", "AXSheet", "AXFloatingWindow",
                "AXPopover", "AXDrawer", "AXUnknown",
            ]
            if blocked.contains(subrole) { return false }
        }

        var minRef: CFTypeRef?
        if AXUIElementCopyAttributeValue(win, kAXMinimizedAttribute as CFString, &minRef) == .success,
           (minRef as? Bool) == true { return false }

        var fsRef: CFTypeRef?
        if AXUIElementCopyAttributeValue(win, "AXFullScreen" as CFString, &fsRef) == .success,
           (fsRef as? Bool) == true { return false }

        var posSettable = DarwinBoolean(false)
        var sizeSettable = DarwinBoolean(false)
        guard AXUIElementIsAttributeSettable(win, kAXPositionAttribute as CFString, &posSettable) == .success,
              AXUIElementIsAttributeSettable(win, kAXSizeAttribute as CFString, &sizeSettable) == .success,
              posSettable.boolValue, sizeSettable.boolValue else { return false }
        return true
    }

    nonisolated private static func readFrame(of win: AXUIElement) -> CGRect? {
        win.elementFrame()
    }

    nonisolated private static func setPosition(_ origin: CGPoint, on win: AXUIElement) -> Bool {
        var pt = origin
        guard let value = AXValueCreate(.cgPoint, &pt) else { return false }
        return AXUIElementSetAttributeValue(win, kAXPositionAttribute as CFString, value) == .success
    }

    nonisolated private static func setSize(_ size: CGSize, on win: AXUIElement) -> Bool {
        var sz = size
        guard let value = AXValueCreate(.cgSize, &sz) else { return false }
        return AXUIElementSetAttributeValue(win, kAXSizeAttribute as CFString, value) == .success
    }

    /// Temporarily disables AXEnhancedUserInterface on Chromium/Electron apps around AX frame
    /// mutations (prevents AppKit/Chromium animated resize throttling that drops rapid AXSize writes),
    /// skips redundant moves, and verifies both origin and size convergence with one short retry.
    nonisolated private static func applyFrame(_ target: CGRect, to win: AXUIElement,
                                               pid: pid_t, bounds: CGRect) -> CGRect? {
        guard let before = readFrame(of: win) else { return nil }
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.12)
        let enhancedKey = "AXEnhancedUserInterface" as CFString
        var enhancedRef: CFTypeRef?
        let hadEnhanced = AXUIElementCopyAttributeValue(app, enhancedKey, &enhancedRef) == .success
            && (enhancedRef as? Bool) == true
        if hadEnhanced {
            _ = AXUIElementSetAttributeValue(app, enhancedKey, kCFBooleanFalse)
        }
        defer {
            if hadEnhanced {
                _ = AXUIElementSetAttributeValue(app, enhancedKey, kCFBooleanTrue)
            }
        }

        let originDiffers = abs(before.minX - target.minX) > 2 || abs(before.minY - target.minY) > 2
        let sizeDiffers = abs(before.width - target.width) > 2 || abs(before.height - target.height) > 2
        guard originDiffers || sizeDiffers else { return before }

        // Only shrink before moving when the new origin + current size would overflow screen bounds.
        if originDiffers {
            let wouldOverflowX = target.minX + before.width > bounds.maxX + 2
            let wouldOverflowY = target.minY + before.height > bounds.maxY + 2
            if (wouldOverflowX && target.width < before.width - 1)
                || (wouldOverflowY && target.height < before.height - 1)
            {
                let safeSize = CGSize(width: min(before.width, target.width),
                                      height: min(before.height, target.height))
                _ = setSize(safeSize, on: win)
            }
            _ = setPosition(target.origin, on: win)
        }
        if sizeDiffers {
            _ = setSize(target.size, on: win)
        }

        guard var after = readFrame(of: win) else { return nil }
        let converged =
            abs(after.minX - target.minX) <= 4 &&
            abs(after.minY - target.minY) <= 4 &&
            abs(after.width - target.width) <= 4 &&
            abs(after.height - target.height) <= 4
        if !converged {
            // Give Electron/Chromium one frame to settle, then issue one clean corrective pass.
            Thread.sleep(forTimeInterval: 0.025)
            if abs(after.minX - target.minX) > 4 || abs(after.minY - target.minY) > 4 {
                _ = setPosition(target.origin, on: win)
            }
            if abs(after.width - target.width) > 4 || abs(after.height - target.height) > 4 {
                _ = setSize(target.size, on: win)
            }
            if let settled = readFrame(of: win) {
                after = settled
            }
        }
        return after
    }
}
