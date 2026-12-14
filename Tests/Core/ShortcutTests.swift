import AppKit
import Carbon.HIToolbox
import SwiftUI
import XCTest

@MainActor
final class ShortcutTests: XCTestCase {
    private let blank: NSEvent.ModifierFlags = [.option, .command]
    private let selection: NSEvent.ModifierFlags = [.control, .option, .command]

    private func gesture(_ flags: [NSEvent.ModifierFlags], interruptedAfter: Int? = nil) -> [KeyStroke] {
        var tracker = ModifierGesture()
        return flags.enumerated().compactMap { index, value in
            if interruptedAfter == index { tracker.cancel() }
            return tracker.change(to: value)
        }
    }

    func testModifierShortcutsFireOnceOnReleaseInAnyOrder() async {
        XCTAssertEqual(gesture([.option, blank, .command]), [])
        XCTAssertEqual(gesture([.command, blank, .option, []]), [ShortcutID.global(.blank).standard.first])
        XCTAssertEqual(gesture([.option, blank, selection, blank, .option, []]),
                       [ShortcutID.global(.contextual).standard.first])
        XCTAssertEqual(gesture([.control, [.control, .command], selection, blank, .command, [], []]),
                       [KeyStroke(nil, selection)])
        XCTAssertEqual(gesture([.command, blank, .option, [], .option, blank, .command, []]),
                       [KeyStroke(nil, blank), KeyStroke(nil, blank)])
    }

    func testTypingClickingOrChangingCourseCancelsModifierOnlyCapture() async {
        let chord: [NSEvent.ModifierFlags] = [.option, blank, .command, []]
        for position in 1...3 { XCTAssertTrue(gesture(chord, interruptedAfter: position).isEmpty) }
        XCTAssertTrue(gesture([.option, []]).isEmpty)
        XCTAssertEqual(gesture(chord, interruptedAfter: 0), [KeyStroke(nil, blank)])
        XCTAssertTrue(gesture([.option, blank, .command, blank, .command, []]).isEmpty)
        XCTAssertTrue(gesture([.option, blank.union(.function), .option, []]).isEmpty)
        var gesture = ModifierGesture()
        XCTAssertNil(gesture.change(to: blank))
        gesture.cancel()
        XCTAssertNil(gesture.change(to: []))
        XCTAssertNil(gesture.change(to: blank))
        XCTAssertEqual(gesture.change(to: []), KeyStroke(nil, blank))
    }

    func testEveryActionIsEditableAndDefaultsHaveNoConflicts() async {
        let map = ShortcutMap()
        let all = ShortcutID.all
        XCTAssertEqual(Set(all.map(\.id)).count, all.count)
        XCTAssertTrue(Set(DesktopAction.allCases.map(ShortcutID.task)).isSubset(of: Set(all)))
        XCTAssertTrue(Set(CaptureCommand.allCases.map(ShortcutID.global)).isSubset(of: Set(all)))
        for id in all {
            XCTAssertNil(map.problem(id.standard, for: id), id.name)
            XCTAssertNil(map.problem(.off, for: id), id.name)
        }
        XCTAssertEqual(map[.global(.blank)].label, "⌥⌘")
        XCTAssertEqual(map[.global(.contextual)].label, "⌃⌥⌘")
        XCTAssertEqual(map[.global(.contextual)].searchTerms.trimmed, "control option command")
    }

    func testFinishingRecordingCannotOpenABlankCaptureOnRelease() async {
        var gesture = ModifierGesture()
        gesture.ignoreRemainder(of: KeyStroke(kVK_ANSI_Y, selection))
        XCTAssertNil(gesture.change(to: blank))
        XCTAssertNil(gesture.change(to: .command))
        XCTAssertNil(gesture.change(to: []))
        XCTAssertNil(gesture.change(to: .option))
        XCTAssertNil(gesture.change(to: blank))
        XCTAssertEqual(gesture.change(to: []), KeyStroke(nil, blank))
    }

    func testConflictsHonorContextsAndProtectTyping() async {
        var map = ShortcutMap()
        XCTAssertEqual(map.conflict(.init(nil, blank), for: .global(.contextual)), .global(.blank))
        XCTAssertEqual(map.conflict(.init(kVK_ANSI_K, .command), for: .global(.recent)), .commands)
        XCTAssertEqual(map.conflict(.init(kVK_ANSI_K, .command), for: .closePalette), .commands)
        XCTAssertNil(map.problem(.init(kVK_Return, .command), for: .saveEditor))
        XCTAssertNotNil(map.problem(.init(kVK_ANSI_A), for: .global(.blank)))
        XCTAssertNotNil(map.problem(.init(nil, .option), for: .global(.blank)))
        XCTAssertNotNil(map.problem(.init(kVK_ANSI_Q, .command), for: .commands))
        XCTAssertNotNil(map.problem(.init(kVK_ANSI_Y), for: .saveCapture))
        XCTAssertNotNil(map.problem(.init(kVK_ANSI_Y, .shift), for: .choose))
        XCTAssertNil(map.problem(.init(kVK_ANSI_Y), for: .task(.pin)))
        map[.commands] = .off
        XCTAssertNil(map.problem(.init(kVK_ANSI_K, .command), for: .global(.blank)))
        XCTAssertTrue(map.matches(KeyStroke(kVK_ANSI_K, .command), scope: .workspace).isEmpty)
    }

    func testCaptureTitleReturnNeverCommitsMultilineNotesOrDates() async {
        var map = ShortcutMap()
        let enter = KeyStroke(kVK_Return)
        XCTAssertEqual(map.matches(enter, scope: .captureTitle), [.saveFromTitle])
        XCTAssertEqual(map.matches(enter, scope: .capture), [])
        XCTAssertEqual(map.matches(enter, scope: .schedule), [.setDate])
        XCTAssertEqual(map.matches(KeyStroke(kVK_Escape), scope: .schedule), [.cancelDate])
        XCTAssertEqual(map.matches(KeyStroke(kVK_Return, .option), scope: .captureTitle), [.saveCapture])
        XCTAssertEqual(map.conflict(KeyCombo(enter), for: .saveCapture), .saveFromTitle)
        map[.saveFromTitle] = .off
        XCTAssertTrue(map.matches(enter, scope: .captureTitle).isEmpty)
        XCTAssertNil(map.problem(KeyCombo(enter), for: .saveCapture))
    }

    func testRecordingMoveAndTwoKeySequences() async {
        var map = ShortcutMap()
        let g = KeyStroke(kVK_ANSI_G)
        let custom = KeyCombo(g, then: KeyStroke(kVK_ANSI_H))
        XCTAssertNotNil(map.problem(KeyCombo(g), for: .commands))
        XCTAssertNil(map.problem(custom, for: .go(.done)))
        map[.go(.done)] = custom
        XCTAssertTrue(map.continuations(g).contains(.go(.done)))
        XCTAssertEqual(map.matches(KeyStroke(kVK_ANSI_H), scope: .workspace, after: g), [.go(.done)])
        XCTAssertEqual(map.conflict(custom, for: .task(.pin)), .go(.done))
        XCTAssertNotNil(map.problem(custom, for: .saveEditor))
        map[.task(.pin)] = KeyCombo(kVK_ANSI_J, [.command, .shift])
        XCTAssertTrue(map.matches(KeyStroke(kVK_ANSI_P), scope: .workspace).isEmpty)
        XCTAssertEqual(map.matches(KeyStroke(kVK_ANSI_J, [.command, .shift]), scope: .workspace), [.task(.pin)])
        map[.task(.pin)] = ShortcutID.task(.pin).standard
        XCTAssertNil(map.overrides[ShortcutID.task(.pin).id])
    }

    func testBindingsPersistAndReplaceLegacyPresetsEvenAfterReset() async throws {
        let domain = "DoItDone.ShortcutTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: domain))
        defer { defaults.removePersistentDomain(forName: domain) }
        defaults.set("⌘L", forKey: "hotkey-1")
        defaults.set("Off", forKey: "hotkey-2")
        var map = GlobalShortcuts.load(defaults)
        XCTAssertEqual(map[.global(.contextual)], KeyCombo(kVK_ANSI_L, .command))
        XCTAssertEqual(map[.global(.blank)], .off)
        map[.commands] = KeyCombo(kVK_ANSI_J, [.command, .shift])
        map[.saveCapture] = KeyCombo(nil, [.control, .shift])
        try defaults.set(JSONEncoder().encode(map.overrides), forKey: GlobalShortcuts.storageKey)
        XCTAssertEqual(GlobalShortcuts.load(defaults).overrides, map.overrides)
        try defaults.set(JSONEncoder().encode(ShortcutMap().overrides), forKey: GlobalShortcuts.storageKey)
        let fresh = GlobalShortcuts.load(defaults)
        XCTAssertEqual(fresh[.global(.contextual)], .init(nil, selection))
        XCTAssertEqual(fresh[.global(.blank)], .init(nil, blank))
    }

    func testPrimaryButtonAndBadgeStayLegibleWhenDisabledOrPressed() async {
        for scheme in [ColorScheme.light, .dark] {
            for enabled in [true, false] {
                for pressed in [true, false] {
                    let colors = AppTheme.ActionColors(scheme: scheme, enabled: enabled, pressed: pressed)
                    checkContrast(ink: colors.ink, fill: colors.fill, scheme: scheme, label: "Button")
                    checkContrast(ink: colors.ink, fill: colors.fill, scheme: scheme,
                                  overlay: enabled ? 0.12 : 0.05, label: "Keycap")
                }
            }
        }
    }

    func testTaskCardTitleAndDetailsHaveSufficientContrastInBothAppearances() async {
        for scheme in [ColorScheme.light, .dark] {
            for color in ReminderColor.allCases where color != .none {
                for ink in [color.foreground, color.metadataForeground] {
                    checkContrast(ink: ink, fill: color.background, scheme: scheme, label: color.rawValue)
                }
            }
        }
    }

    private func checkContrast(ink: Color, fill: Color, scheme: ColorScheme, overlay: Double = 0, label: String,
                               file: StaticString = #filePath, line: UInt = #line) {
        var environment = EnvironmentValues()
        environment.colorScheme = scheme
        let background = fill.resolve(in: environment)
        let text = ink.resolve(in: environment)
        func luminance(_ alpha: Double) -> Double {
            func linear(_ channel: KeyPath<Color.Resolved, Float>) -> Double {
                let value = Double(text[keyPath: channel]) * alpha + Double(background[keyPath: channel]) * (1 - alpha)
                return value <= 0.04045 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4)
            }
            return 0.2126 * linear(\.red) + 0.7152 * linear(\.green) + 0.0722 * linear(\.blue)
        }
        let back = luminance(overlay)
        let front = luminance(Double(text.opacity))
        let ratio = (max(front, back) + 0.05) / (min(front, back) + 0.05)
        XCTAssertGreaterThanOrEqual(ratio, 4.5, "\(label) in \(scheme)", file: file, line: line)
    }
}
