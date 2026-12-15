import AppKit
import Carbon.HIToolbox
import XCTest
@testable import Entrevoix

final class HotkeyServiceTests: XCTestCase {
    func testEscapeRegistrationStaysDisabledWhenIdleBeforeInstallation() {
        var registration = EscapeHotkeyRegistrationState()

        XCTAssertFalse(registration.isEnabled)
        XCTAssertNil(registration.setCallbackAvailable(false))
        XCTAssertEqual(registration.install(), false)
        XCTAssertFalse(registration.isEnabled)
    }

    func testEscapeRegistrationEnablesAnActiveCallbackAfterInstallation() {
        var registration = EscapeHotkeyRegistrationState()

        XCTAssertNil(registration.setCallbackAvailable(true))
        XCTAssertEqual(registration.install(), true)
        XCTAssertTrue(registration.isEnabled)
    }

    func testEscapeRegistrationEnablesForAnActiveCallback() {
        var registration = EscapeHotkeyRegistrationState()

        _ = registration.install()

        XCTAssertEqual(registration.setCallbackAvailable(true), true)
        XCTAssertTrue(registration.isEnabled)
    }

    func testEscapeRegistrationIgnoresRepeatedCallbackAvailability() {
        var registration = EscapeHotkeyRegistrationState()

        _ = registration.install()
        XCTAssertEqual(registration.setCallbackAvailable(true), true)

        XCTAssertNil(registration.setCallbackAvailable(true))
        XCTAssertTrue(registration.isEnabled)
    }

    func testEscapeRegistrationDisablesWhenReturningToIdle() {
        var registration = EscapeHotkeyRegistrationState()

        _ = registration.install()
        _ = registration.setCallbackAvailable(true)

        XCTAssertEqual(registration.setCallbackAvailable(false), false)
        XCTAssertFalse(registration.isEnabled)
    }

    func testPrimaryAndSecondaryShortcutsEachEmitAnIndependentPressCycle() {
        var state = DictationShortcutPressState()

        XCTAssertTrue(state.handleKeyDown(for: .primary))
        XCTAssertTrue(state.handleKeyUp(for: .primary))
        XCTAssertTrue(state.handleKeyDown(for: .secondary))
        XCTAssertTrue(state.handleKeyUp(for: .secondary))
    }

    func testRepeatedPressesAndOverlappingShortcutsEmitOnlyFirstDownAndLastUp() {
        var state = DictationShortcutPressState()

        XCTAssertTrue(state.handleKeyDown(for: .primary))
        XCTAssertFalse(state.handleKeyDown(for: .primary))
        XCTAssertFalse(state.handleKeyDown(for: .secondary))
        XCTAssertFalse(state.handleKeyUp(for: .primary))
        XCTAssertTrue(state.handleKeyUp(for: .secondary))
        XCTAssertFalse(state.handleKeyUp(for: .secondary))
    }

    func testMatchingPrimaryAndSecondaryShortcutEventsProduceOnePressCycle() {
        var state = DictationShortcutPressState()

        XCTAssertTrue(state.handleKeyDown(for: .primary))
        XCTAssertFalse(state.handleKeyDown(for: .secondary))
        XCTAssertFalse(state.handleKeyUp(for: .primary))
        XCTAssertTrue(state.handleKeyUp(for: .secondary))
    }

    func testLoneModifierHeldPastDelayPressesAndReleases() {
        var state = SingleModifierPressState()

        XCTAssertEqual(state.modifiersChanged(triggerDown: true, othersDown: false), .arm(token: 1))
        XCTAssertTrue(state.holdElapsed(token: 1))
        XCTAssertEqual(state.modifiersChanged(triggerDown: true, othersDown: true), .none)
        XCTAssertEqual(state.modifiersChanged(triggerDown: false, othersDown: false), .release)
        XCTAssertFalse(state.isDown)
    }

    func testModifierUsedInAChordNeverPresses() {
        var state = SingleModifierPressState()

        XCTAssertEqual(state.modifiersChanged(triggerDown: true, othersDown: false), .arm(token: 1))
        XCTAssertFalse(state.otherInput(triggerDown: true))
        XCTAssertFalse(state.holdElapsed(token: 1))
        XCTAssertEqual(state.modifiersChanged(triggerDown: false, othersDown: false), .none)
    }

    func testAddingAnotherModifierOrReleasingEarlyCancelsTheArmedPress() {
        var state = SingleModifierPressState()

        XCTAssertEqual(state.modifiersChanged(triggerDown: true, othersDown: false), .arm(token: 1))
        XCTAssertEqual(state.modifiersChanged(triggerDown: true, othersDown: true), .none)
        XCTAssertFalse(state.holdElapsed(token: 1))

        XCTAssertEqual(state.modifiersChanged(triggerDown: false, othersDown: false), .none)
        XCTAssertEqual(state.modifiersChanged(triggerDown: true, othersDown: false), .arm(token: 2))
        XCTAssertEqual(state.modifiersChanged(triggerDown: false, othersDown: false), .none)
        XCTAssertFalse(state.holdElapsed(token: 2))
    }

    func testOtherInputReleasesAPressWhoseModifierUpWasLost() {
        var state = SingleModifierPressState()

        XCTAssertEqual(state.modifiersChanged(triggerDown: true, othersDown: false), .arm(token: 1))
        XCTAssertTrue(state.holdElapsed(token: 1))
        XCTAssertFalse(state.otherInput(triggerDown: true))
        XCTAssertTrue(state.isDown)
        XCTAssertTrue(state.otherInput(triggerDown: false))
        XCTAssertFalse(state.isDown)
        XCTAssertEqual(state.modifiersChanged(triggerDown: true, othersDown: false), .arm(token: 2))
    }

    func testModifierPressedWhileAnotherIsHeldDoesNotArm() {
        var state = SingleModifierPressState()

        XCTAssertEqual(state.modifiersChanged(triggerDown: true, othersDown: true), .none)
        XCTAssertEqual(SingleKeyTrigger.globe.keyState(flags: [.shift, .function], side: .either).othersDown, true)
    }

    func testKeyStateTellsLeftAndRightApart() {
        let leftCommand = NSEvent.ModifierFlags(rawValue: NSEvent.ModifierFlags.command.rawValue | 0x0008)
        let rightCommand = NSEvent.ModifierFlags(rawValue: NSEvent.ModifierFlags.command.rawValue | 0x0010)
        let bothCommands = NSEvent.ModifierFlags(rawValue: leftCommand.rawValue | rightCommand.rawValue)

        XCTAssertTrue(SingleKeyTrigger.command.keyState(flags: leftCommand, side: .either) == (true, false))
        XCTAssertTrue(SingleKeyTrigger.command.keyState(flags: rightCommand, side: .either) == (true, false))
        XCTAssertTrue(SingleKeyTrigger.command.keyState(flags: leftCommand, side: .left) == (true, false))
        XCTAssertTrue(SingleKeyTrigger.command.keyState(flags: rightCommand, side: .left) == (false, true))
        XCTAssertTrue(SingleKeyTrigger.command.keyState(flags: bothCommands, side: .right) == (true, true))
        XCTAssertTrue(SingleKeyTrigger.command.keyState(flags: [], side: .right) == (false, false))
        XCTAssertEqual(SingleKeyTrigger.option.keyCodes(side: .right), [UInt16(kVK_RightOption)])
        XCTAssertEqual(SingleKeyTrigger.globe.keyCodes(side: .left), [UInt16(kVK_Function)])
    }

    func testHoldDelayDefaultsAndStaysInRange() {
        let defaults = UserDefaults.standard
        let previous = defaults.object(forKey: SingleKeyTrigger.holdDelayKey)
        defer { defaults.set(previous, forKey: SingleKeyTrigger.holdDelayKey) }

        defaults.removeObject(forKey: SingleKeyTrigger.holdDelayKey)
        XCTAssertEqual(SingleKeyTrigger.holdDelay, 0.3)
        defaults.set(0.15, forKey: SingleKeyTrigger.holdDelayKey)
        XCTAssertEqual(SingleKeyTrigger.holdDelay, 0.15)
        defaults.set(5.0, forKey: SingleKeyTrigger.holdDelayKey)
        XCTAssertEqual(SingleKeyTrigger.holdDelay, 0.5)
    }

    func testSingleKeyTriggerReadsStoredChoice() {
        let defaults = UserDefaults.standard
        let previous = defaults.object(forKey: SingleKeyTrigger.defaultsKey)
        defer { defaults.set(previous, forKey: SingleKeyTrigger.defaultsKey) }

        defaults.removeObject(forKey: SingleKeyTrigger.defaultsKey)
        XCTAssertEqual(SingleKeyTrigger.current, .off)
        defaults.set("globe", forKey: SingleKeyTrigger.defaultsKey)
        XCTAssertEqual(SingleKeyTrigger.current, .globe)
        XCTAssertEqual(SingleKeyTrigger.globe.modifierFlag, .function)
        XCTAssertNil(SingleKeyTrigger.off.modifierFlag)
        defaults.set("dictation", forKey: SingleKeyTrigger.defaultsKey)
        XCTAssertEqual(SingleKeyTrigger.current, .off)
        XCTAssertEqual(SingleKeyTrigger.command.keyCodes(side: .either).count, 2)
    }
}
