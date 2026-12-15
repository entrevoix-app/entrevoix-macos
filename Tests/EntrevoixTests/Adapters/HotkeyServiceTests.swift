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

        XCTAssertEqual(state.modifiersChanged(to: .control, trigger: .control), .arm(token: 1))
        XCTAssertTrue(state.holdElapsed(token: 1))
        XCTAssertEqual(state.modifiersChanged(to: [.control, .shift], trigger: .control), .none)
        XCTAssertEqual(state.modifiersChanged(to: [], trigger: .control), .release)
        XCTAssertFalse(state.isDown)
    }

    func testModifierUsedInAChordNeverPresses() {
        var state = SingleModifierPressState()

        XCTAssertEqual(state.modifiersChanged(to: .command, trigger: .command), .arm(token: 1))
        XCTAssertFalse(state.otherInput(flags: .command, trigger: .command))
        XCTAssertFalse(state.holdElapsed(token: 1))
        XCTAssertEqual(state.modifiersChanged(to: [], trigger: .command), .none)
    }

    func testAddingAnotherModifierOrReleasingEarlyCancelsTheArmedPress() {
        var state = SingleModifierPressState()

        XCTAssertEqual(state.modifiersChanged(to: .option, trigger: .option), .arm(token: 1))
        XCTAssertEqual(state.modifiersChanged(to: [.option, .shift], trigger: .option), .none)
        XCTAssertFalse(state.holdElapsed(token: 1))

        XCTAssertEqual(state.modifiersChanged(to: [], trigger: .option), .none)
        XCTAssertEqual(state.modifiersChanged(to: .option, trigger: .option), .arm(token: 2))
        XCTAssertEqual(state.modifiersChanged(to: [], trigger: .option), .none)
        XCTAssertFalse(state.holdElapsed(token: 2))
    }

    func testOtherInputReleasesAPressWhoseModifierUpWasLost() {
        var state = SingleModifierPressState()

        XCTAssertEqual(state.modifiersChanged(to: .control, trigger: .control), .arm(token: 1))
        XCTAssertTrue(state.holdElapsed(token: 1))
        XCTAssertFalse(state.otherInput(flags: .control, trigger: .control))
        XCTAssertTrue(state.isDown)
        XCTAssertTrue(state.otherInput(flags: [], trigger: .control))
        XCTAssertFalse(state.isDown)
        XCTAssertEqual(state.modifiersChanged(to: .control, trigger: .control), .arm(token: 2))
    }

    func testModifierPressedWhileAnotherIsHeldDoesNotArm() {
        var state = SingleModifierPressState()

        XCTAssertEqual(state.modifiersChanged(to: [.shift, .function], trigger: .function), .none)
        XCTAssertEqual(state.modifiersChanged(to: [], trigger: []), .none)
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
        XCTAssertEqual(SingleKeyTrigger.command.keyCodes.count, 2)
    }
}
