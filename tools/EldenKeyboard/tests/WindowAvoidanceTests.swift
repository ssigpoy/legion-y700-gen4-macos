// SPDX-License-Identifier: BSD-2-Clause-Patent
import CoreGraphics
import Foundation

extension TypingTests {
    static func checkWindowAvoidance() {
        // Real Legion Y700 Gen 4 portrait geometry: 762x1217, top menu bar 30pt, bottom Dock 59pt.
        let primaryMaxY: CGFloat = 1217
        let screenAppKit = CGRect(x: 0, y: 0, width: 762, height: 1217)
        let visibleAppKit = CGRect(x: 0, y: 59, width: 762, height: 1128)
        let panelAppKit = CGRect(x: 8, y: 67, width: 746, height: 376)
        let gripAppKit = KeyboardGeometry.gripFrame(for: panelAppKit, in: visibleAppKit)

        let screenCG = WindowAvoidanceLayout.cgRect(fromAppKit: screenAppKit, primaryScreenMaxY: primaryMaxY)
        let visibleCG = WindowAvoidanceLayout.cgRect(fromAppKit: visibleAppKit, primaryScreenMaxY: primaryMaxY)
        let panelCG = WindowAvoidanceLayout.cgRect(fromAppKit: panelAppKit, primaryScreenMaxY: primaryMaxY)
        let gripCG = WindowAvoidanceLayout.cgRect(fromAppKit: gripAppKit, primaryScreenMaxY: primaryMaxY)

        precondition(screenCG == CGRect(x: 0, y: 0, width: 762, height: 1217))
        precondition(visibleCG == CGRect(x: 0, y: 30, width: 762, height: 1128))
        precondition(panelCG == CGRect(x: 8, y: 774, width: 746, height: 376))
        precondition(gripCG == CGRect(x: 329, y: 744, width: 104, height: 30))

        let portraitEnv = WindowAvoidanceEnvironment(
            screenBounds: screenCG, visibleBounds: visibleCG, panelFrame: panelCG, gripFrame: gripCG
        )
        precondition(portraitEnv.isPortrait)
        precondition(portraitEnv.obstacleTopY == 744)
        precondition(portraitEnv.availableHeightAboveKeyboard == 714)

        // 1. Mode orientation gating.
        precondition(!WindowAvoidanceMode.off.allowsAutomatic(isPortrait: true))
        precondition(!WindowAvoidanceMode.off.allowsAutomatic(isPortrait: false))
        precondition(WindowAvoidanceMode.portrait.allowsAutomatic(isPortrait: true))
        precondition(!WindowAvoidanceMode.portrait.allowsAutomatic(isPortrait: false))
        precondition(WindowAvoidanceMode.always.allowsAutomatic(isPortrait: true))
        precondition(WindowAvoidanceMode.always.allowsAutomatic(isPortrait: false))

        // 2. Auto fit: full-height portrait window shrinks cleanly to Y=30..744 (height 714).
        let fullWin = CGRect(x: 0, y: 30, width: 762, height: 1128)
        let autoFitted = WindowAvoidanceLayout.fittedFrame(for: fullWin, in: portraitEnv, manual: false)
        precondition(autoFitted == CGRect(x: 0, y: 30, width: 762, height: 714))

        // 3. Auto fit: smaller window overlapping keyboard shifts upward without shrinking.
        let smallWin = CGRect(x: 80, y: 450, width: 520, height: 480)
        let shifted = WindowAvoidanceLayout.fittedFrame(for: smallWin, in: portraitEnv, manual: false)
        precondition(shifted == CGRect(x: 80, y: 264, width: 520, height: 480))

        // 4. Auto fit: window already completely above keyboard is untouched.
        let topWin = CGRect(x: 40, y: 40, width: 600, height: 500)
        precondition(WindowAvoidanceLayout.fittedFrame(for: topWin, in: portraitEnv, manual: false) == nil)

        // 5. Auto fit: keyboard dragged into upper half of screen does not push windows.
        let upperPanel = CGRect(x: 8, y: 120, width: 746, height: 376)
        let upperEnv = WindowAvoidanceEnvironment(
            screenBounds: screenCG, visibleBounds: visibleCG, panelFrame: upperPanel, gripFrame: nil
        )
        precondition(WindowAvoidanceLayout.fittedFrame(for: fullWin, in: upperEnv, manual: false) == nil)

        // 6. Manual button click: snaps any portrait window (even floating small window) to full width above keyboard.
        let manualSnap = WindowAvoidanceLayout.fittedFrame(for: topWin, in: portraitEnv, manual: true)
        precondition(manualSnap == CGRect(x: 0, y: 30, width: 762, height: 714))

        // 7. Pre-docked window detection (matches user's manually positioned Antigravity window).
        let preDocked = CGRect(x: 8, y: 30, width: 749, height: 714)
        precondition(WindowAvoidanceLayout.isPreDockedAboveKeyboard(preDocked, in: portraitEnv))
        precondition(!WindowAvoidanceLayout.isPreDockedAboveKeyboard(fullWin, in: portraitEnv))
        precondition(!WindowAvoidanceLayout.isPreDockedAboveKeyboard(topWin, in: portraitEnv))

        // 8. State machine: keyboard resize while visible preserves originalFrame and updates appliedFrame.
        var state = WindowAvoidanceState<Int>()
        let firstTarget = state.planFit(for: 1, currentFrame: fullWin, in: portraitEnv, manual: false)!
        state.recordFit(for: 1, originalFrame: fullWin, appliedFrame: firstTarget,
                        in: portraitEnv, manual: false, wasPreDocked: false)
        precondition(state.records[1]?.originalFrame == fullWin)

        // Keyboard grows taller by 40pt (obstacleTopY moves from 744 -> 704).
        let tallerPanel = CGRect(x: 8, y: 734, width: 746, height: 416)
        let tallerGrip = CGRect(x: 329, y: 704, width: 104, height: 30)
        let tallerEnv = WindowAvoidanceEnvironment(
            screenBounds: screenCG, visibleBounds: visibleCG, panelFrame: tallerPanel, gripFrame: tallerGrip
        )
        let refitted = state.planFit(for: 1, currentFrame: firstTarget, in: tallerEnv, manual: false)!
        precondition(refitted == CGRect(x: 0, y: 30, width: 762, height: 674))
        state.recordFit(for: 1, originalFrame: fullWin, appliedFrame: refitted,
                        in: tallerEnv, manual: false, wasPreDocked: false)
        // Original frame MUST remain untouched (fullWin), NOT overwritten with firstTarget!
        precondition(state.records[1]?.originalFrame == fullWin)
        precondition(state.records[1]?.appliedFrame == refitted)

        // 9. Restore on keyboard hide: full-height window expands cleanly back to full visibleBounds.
        let rec1 = state.records[1]!
        let restoredFull = WindowAvoidanceLayout.restoredFrame(
            for: rec1, currentFrame: refitted, visibleBounds: visibleCG,
            isPortrait: true, expandOnHide: true
        )
        precondition(restoredFull == visibleCG)

        // 10. Restore preserves user's manual horizontal resize while still restoring vertical height.
        let userNarrowed = CGRect(x: 0, y: 30, width: 420, height: 674)
        let restoredHorizontal = WindowAvoidanceLayout.restoredFrame(
            for: rec1, currentFrame: userNarrowed, visibleBounds: visibleCG,
            isPortrait: true, expandOnHide: true
        )
        precondition(restoredHorizontal == CGRect(x: 0, y: 30, width: 420, height: 1128))

        // 11. If user manually dragged/resized the window vertically while typing, do not fight them on hide.
        let userMovedVertically = CGRect(x: 0, y: 120, width: 762, height: 400)
        precondition(WindowAvoidanceLayout.restoredFrame(
            for: rec1, currentFrame: userMovedVertically, visibleBounds: visibleCG,
            isPortrait: true, expandOnHide: true
        ) == nil)

        // 12. Small window shifted automatically restores to its exact original small size (not forced full-screen).
        var smallState = WindowAvoidanceState<Int>()
        smallState.recordFit(for: 2, originalFrame: smallWin, appliedFrame: shifted!,
                             in: portraitEnv, manual: false, wasPreDocked: false)
        let restoredSmall = WindowAvoidanceLayout.restoredFrame(
            for: smallState.records[2]!, currentFrame: shifted!, visibleBounds: visibleCG,
            isPortrait: true, expandOnHide: true
        )
        precondition(restoredSmall == smallWin)

        // 13. Manual button fit on a small window in portrait: expands to full screen when expandOnHide is true,
        //     or restores exact original size when expandOnHide is false.
        var manualState = WindowAvoidanceState<Int>()
        manualState.recordFit(for: 3, originalFrame: topWin, appliedFrame: manualSnap!,
                              in: portraitEnv, manual: true, wasPreDocked: false)
        let expandedOnHide = WindowAvoidanceLayout.restoredFrame(
            for: manualState.records[3]!, currentFrame: manualSnap!, visibleBounds: visibleCG,
            isPortrait: true, expandOnHide: true
        )
        precondition(expandedOnHide == visibleCG)
        let exactRestore = WindowAvoidanceLayout.restoredFrame(
            for: manualState.records[3]!, currentFrame: manualSnap!, visibleBounds: visibleCG,
            isPortrait: true, expandOnHide: false
        )
        precondition(exactRestore == topWin)

        // 14. Landscape manual fit fills the entire upper half width and trims tight grip padding (+10pt).
        let landScreen = CGRect(x: 0, y: 0, width: 1217, height: 762)
        let landVisible = CGRect(x: 0, y: 30, width: 1217, height: 673)
        let landPanel = CGRect(x: 148, y: 345, width: 920, height: 350)
        let landGrip = CGRect(x: 556, y: 315, width: 104, height: 30)
        let landEnv = WindowAvoidanceEnvironment(
            screenBounds: landScreen, visibleBounds: landVisible, panelFrame: landPanel, gripFrame: landGrip
        )
        precondition(!landEnv.isPortrait)
        // Tight landscape space (315 - 30 = 285 < 360) trims 10pt transparent padding above the grip pill.
        precondition(landEnv.obstacleTopY == 325)
        let rotatedPortraitWin = CGRect(x: 0, y: 30, width: 762, height: 673)
        let landManual = WindowAvoidanceLayout.fittedFrame(for: rotatedPortraitWin, in: landEnv, manual: true)
        precondition(landManual == CGRect(x: 0, y: 30, width: 1217, height: 295))

        // 14b. Landscape manual fit expands to full landscape visibleBounds when hiding keyboard with expandOnHide.
        var landState = WindowAvoidanceState<Int>()
        landState.recordFit(for: 4, originalFrame: rotatedPortraitWin, appliedFrame: landManual!,
                            in: landEnv, manual: true, wasPreDocked: false)
        let landExpanded = WindowAvoidanceLayout.restoredFrame(
            for: landState.records[4]!, currentFrame: landManual!, visibleBounds: landVisible,
            isPortrait: false, expandOnHide: true
        )
        precondition(landExpanded == landVisible)
        let landExactRestore = WindowAvoidanceLayout.restoredFrame(
            for: landState.records[4]!, currentFrame: landManual!, visibleBounds: landVisible,
            isPortrait: false, expandOnHide: false
        )
        precondition(landExactRestore == rotatedPortraitWin)

        // 14c. Tight landscape manual fit still works down to minimumManualHeight (120pt).
        let tallLandPanel = CGRect(x: 148, y: 185, width: 920, height: 510)
        let tallLandEnv = WindowAvoidanceEnvironment(
            screenBounds: landScreen, visibleBounds: landVisible, panelFrame: tallLandPanel, gripFrame: nil
        )
        precondition(WindowAvoidanceLayout.fittedFrame(for: rotatedPortraitWin, in: tallLandEnv, manual: true)
                     == CGRect(x: 0, y: 30, width: 1217, height: 155))
        // Automatic mode still respects stricter minimumUsableHeight (180pt).
        precondition(WindowAvoidanceLayout.fittedFrame(for: rotatedPortraitWin, in: tallLandEnv, manual: false) == nil)

        // 15. Secondary display window is ignored when keyboard is on primary display.
        let otherDisplayWin = CGRect(x: 1000, y: 40, width: 700, height: 900)
        precondition(WindowAvoidanceLayout.fittedFrame(for: otherDisplayWin, in: portraitEnv, manual: true) == nil)

        // 16. System Chinese IME preference toggle preserves default behavior and enables .system when opted in.
        precondition(TypingMode.resolve(id: "com.apple.inputmethod.SCIM.ITABC", language: "zh-Hans", preferSystemChinese: false) == .pinyin)
        precondition(TypingMode.resolve(id: "com.apple.inputmethod.SCIM.ITABC", language: "zh-Hans", preferSystemChinese: true) == .system)
        precondition(TypingMode.resolve(id: "com.apple.keylayout.ABC", language: "en", preferSystemChinese: true) == .english)

        // 17. Phone/tablet 26-key touch layout geometry (with iPhone chin bar) and independent touch sizing.
        let touchCompact = PanelSizePreset.compact.size(for: CGSize(width: 762, height: 1125), nine: false, touch: true, numberRow: false)
        precondition(touchCompact == CGSize(width: 416, height: 286))
        let touchCompactLand = PanelSizePreset.compact.size(for: CGSize(width: 1217, height: 670), nine: false, touch: true, numberRow: false)
        precondition(touchCompactLand.width == 416 && touchCompactLand.height <= 286)
        let phoneRows = TouchKeyboardLayout.rowFrames(in: CGRect(x: 0, y: 0, width: 416, height: 242), hasNumberRow: false)
        precondition(phoneRows.map(\.count) == [10, 9, 9, 6, 4] && phoneRows[0][0].width == 37)
        precondition(abs(phoneRows[2][0].width - phoneRows[2][8].width) <= 1)
        // Compact phone Row 4: spacebar is spacious (>= 165pt) and left buttons (123 + 符号) stay tight (< 100pt).
        let compactLeftOfSpace = phoneRows[3][2].minX - phoneRows[3][0].minX
        precondition(compactLeftOfSpace < 100 && phoneRows[3][2].width >= 165)
        // Chin bar sits cleanly below Row 4, flush with outer edges, non-overlapping.
        precondition(phoneRows[4][0].minY > phoneRows[3][0].maxY)
        precondition(phoneRows[4][0].minX == phoneRows[0][0].minX && phoneRows[4][3].maxX == phoneRows[0][9].maxX)
        precondition(phoneRows[4][1].maxX < phoneRows[4][2].minX)

        let touchPortrait = PanelSizePreset.standard.size(for: CGSize(width: 762, height: 1125), nine: false, touch: true, numberRow: false)
        precondition(touchPortrait == CGSize(width: 746, height: 314))
        let touchPortraitNum = PanelSizePreset.standard.size(for: CGSize(width: 762, height: 1125), nine: false, touch: true, numberRow: true)
        precondition(touchPortraitNum == CGSize(width: 746, height: 354))
        let touchLand = PanelSizePreset.standard.size(for: CGSize(width: 1217, height: 670), nine: false, touch: true, numberRow: false)
        precondition(touchLand.width == 860 && touchLand.height <= 296)

        // Independent Touch sizing bucket does not overwrite Full or NineKey saved sizes.
        let touchSuite = "EldenKeyboard.touch.tests." + UUID().uuidString
        let touchDefaults = UserDefaults(suiteName: touchSuite)!
        defer { touchDefaults.removePersistentDomain(forName: touchSuite) }
        var fullBucket = PanelSizing(bucket: .full, defaults: touchDefaults)
        fullBucket.custom = CGSize(width: 746, height: 377)
        fullBucket.usingCustom = true
        fullBucket.save(bucket: .full, defaults: touchDefaults)
        let freshTouch = PanelSizing(bucket: .touch, defaults: touchDefaults)
        precondition(freshTouch.custom == nil && !freshTouch.usingCustom && freshTouch.preset == .standard)

        // Equal letter widths across Q-P (10), A-L (9 with 0.5u stagger), and Z-M (7) + symmetric Shift/BS.
        let touchCanvas = CGRect(x: 0, y: 0, width: 746, height: 270)
        let touchRows = TouchKeyboardLayout.rowFrames(in: touchCanvas, hasNumberRow: false)
        precondition(touchRows.count == 5)
        precondition(touchRows.map(\.count) == [10, 9, 9, 6, 4])
        let wQ = touchRows[0][0].width
        precondition(touchRows[0].allSatisfy { $0.width == wQ })
        precondition(touchRows[1].allSatisfy { $0.width == wQ })
        precondition(touchRows[2][1...7].allSatisfy { $0.width == wQ })
        // Row 2 (A..L) centered with ~0.5 key-pitch inset relative to Q..P.
        let leftInset = touchRows[1][0].minX - touchRows[0][0].minX
        let rightInset = touchRows[0][9].maxX - touchRows[1][8].maxX
        precondition(abs(leftInset - rightInset) <= 1 && leftInset >= wQ * 0.45 && leftInset <= wQ * 0.65)
        // Shift and Backspace are symmetric and flush with Q..P outer edges.
        let shiftRect = touchRows[2][0]
        let bsRect = touchRows[2][8]
        precondition(abs(shiftRect.width - bsRect.width) <= 1)
        precondition(shiftRect.minX == touchRows[0][0].minX && bsRect.maxX == touchRows[0][9].maxX)
        // Bottom typing row [123, 符号, space, comma, dot, return] aligns flush with Q..P outer edges.
        precondition(touchRows[3][0].minX == touchRows[0][0].minX && touchRows[3][5].maxX == touchRows[0][9].maxX)
        // With optional number row: 6 rows (num + 4 typing + chin), number row sleeker than letter rows.
        let touchRows6 = TouchKeyboardLayout.rowFrames(in: CGRect(x: 0, y: 0, width: 746, height: 310), hasNumberRow: true)
        precondition(touchRows6.count == 6 && touchRows6[0].count == 10 && touchRows6[0][0].height < touchRows6[1][0].height)

        // 17b. Vertical left-sidebar SymbolPanelLayout (32-symbol grid & 12-chip email/URL grid) on phone & tablet.
        for sz in [CGSize(width: 416, height: 242), CGSize(width: 746, height: 270)] {
            let bounds = CGRect(origin: .zero, size: sz)
            let symGrid = SymbolPanelLayout(in: bounds, tabCount: 6, itemCount: 32, columns: 8)
            precondition(symGrid.tabRects.count == 6 && symGrid.itemRects.count == 32 && symGrid.bottomRects.count == 5)
            // Left rail tabs are vertically stacked without overlap, to the left of all grid items.
            for i in 1..<symGrid.tabRects.count {
                precondition(symGrid.tabRects[i].minY > symGrid.tabRects[i - 1].maxY)
                precondition(symGrid.tabRects[i].minX == symGrid.tabRects[0].minX)
            }
            precondition(symGrid.itemRects.allSatisfy { $0.minX > symGrid.tabRects[0].maxX && bounds.contains($0) })
            precondition(symGrid.bottomRects.allSatisfy { $0.minY > symGrid.tabRects.last!.maxY && bounds.contains($0) })

            let emailGrid = SymbolPanelLayout(in: bounds, tabCount: 6, itemCount: 12, columns: 3)
            precondition(emailGrid.itemRects.count == 12 && emailGrid.itemRects.allSatisfy { $0.width >= 100 })
        }

        // 18. Customizable top-bar quick-switch layouts, access badge toggle, and full keyboard style.
        var customPrefs = Preferences()
        precondition(!customPrefs.showsAccessBadge)
        precondition(customPrefs.effectiveFullStyle == .centered)
        // Default (nil pinnedLayouts) preserves legacy [full, nine] behavior.
        precondition(customPrefs.toolbarLayouts(compact: false) == [.full, .nine])
        // Pin all 3 layouts [full, touch, nine] in top bar.
        customPrefs.setPinnedLayout(.touch, shown: true)
        precondition(customPrefs.toolbarLayouts(compact: false) == [.full, .touch, .nine])
        // Compact narrow panel shows current + next layout cleanly without overflowing.
        customPrefs.board = .touch
        precondition(customPrefs.toolbarLayouts(compact: true) == [.touch, .nine])
        // Unpin nine-key: only [full, touch] remain.
        customPrefs.setPinnedLayout(.nine, shown: false)
        precondition(customPrefs.toolbarLayouts(compact: false) == [.full, .touch])
        // Unpin all layouts: switcher hides completely.
        customPrefs.setPinnedLayout(.full, shown: false)
        customPrefs.setPinnedLayout(.touch, shown: false)
        precondition(customPrefs.toolbarLayouts(compact: false).isEmpty)
        customPrefs.effectiveFullStyle = .standard
        customPrefs.showsAccessBadge = true
        let encodedCustom = try! JSONEncoder().encode(customPrefs)
        let decodedCustom = try! JSONDecoder().decode(Preferences.self, from: encodedCustom)
        precondition(decodedCustom.effectiveFullStyle == .standard && decodedCustom.showsAccessBadge)
        precondition(decodedCustom.pinnedLayouts == [])

        print("PASS window avoidance, system Chinese toggle, customizable toolbar, and phone-proportioned touch layout")
    }
}
