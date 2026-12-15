import AppKit
import Carbon.HIToolbox
import KeyboardShortcuts

@preconcurrency import EntrevoixCore

@MainActor
extension KeyboardShortcuts.Name {
    static let dictation = Self("dictation")
    static let dictationSecondary = Self("dictationSecondary")
    static let cancel = Self("cancel", default: .init(.escape))
}

enum DictationShortcutSource: Hashable {
    case primary
    case secondary
    case singleKey
}

/// A lone key that triggers dictation alongside the recorded shortcuts.
enum SingleKeyTrigger: String, CaseIterable, Identifiable {
    case off
    case control
    case option
    case command
    case globe

    static let defaultsKey = "singleKeyDictationTrigger"
    static let holdDelayKey = "singleKeyHoldDelay"
    static let holdDelayRange: ClosedRange<TimeInterval> = 0.1...0.5
    static let defaultHoldDelay: TimeInterval = 0.3
    static let trackedFlags: NSEvent.ModifierFlags = [.control, .option, .command, .shift, .function]

    var id: Self { self }

    static var current: Self {
        UserDefaults.standard.string(forKey: defaultsKey).flatMap(Self.init(rawValue:)) ?? .off
    }

    static var holdDelay: TimeInterval {
        let stored = UserDefaults.standard.object(forKey: holdDelayKey) as? TimeInterval ?? defaultHoldDelay
        return min(max(stored, holdDelayRange.lowerBound), holdDelayRange.upperBound)
    }

    var modifierFlag: NSEvent.ModifierFlags? {
        switch self {
        case .control: .control
        case .option: .option
        case .command: .command
        case .globe: .function
        case .off: nil
        }
    }

    var hasSides: Bool { self == .control || self == .option || self == .command }

    func keyCodes(side: SingleKeySide) -> Set<UInt16> {
        let left: Int, right: Int
        switch self {
        case .control: (left, right) = (kVK_Control, kVK_RightControl)
        case .option: (left, right) = (kVK_Option, kVK_RightOption)
        case .command: (left, right) = (kVK_Command, kVK_RightCommand)
        case .globe: (left, right) = (kVK_Function, kVK_Function)
        case .off: return []
        }
        switch hasSides ? side : .either {
        case .either: return [UInt16(left), UInt16(right)]
        case .left: return [UInt16(left)]
        case .right: return [UInt16(right)]
        }
    }

    /// Device-dependent bits of NSEvent.ModifierFlags (NX_DEVICEL*/R*KEYMASK in IOLLEvent.h).
    private var deviceMasks: (left: UInt, right: UInt)? {
        switch self {
        case .control: (0x0001, 0x2000)
        case .option: (0x0020, 0x0040)
        case .command: (0x0008, 0x0010)
        case .globe, .off: nil
        }
    }

    /// Whether the chosen key is held, and whether anything else is held with it.
    /// With a side chosen, the opposite key counts as another modifier.
    func keyState(flags: NSEvent.ModifierFlags, side: SingleKeySide) -> (triggerDown: Bool, othersDown: Bool) {
        guard let flag = modifierFlag else { return (false, false) }
        let held = flags.intersection(Self.trackedFlags)
        let othersDown = !held.subtracting(flag).isEmpty
        guard side != .either, let masks = deviceMasks else { return (held.contains(flag), othersDown) }
        let (own, opposite) = side == .left ? (masks.left, masks.right) : (masks.right, masks.left)
        return (flags.rawValue & own != 0, othersDown || flags.rawValue & opposite != 0)
    }
}

enum SingleKeySide: String, CaseIterable, Identifiable {
    case either
    case left
    case right

    static let defaultsKey = "singleKeySide"

    var id: Self { self }

    static var current: Self {
        UserDefaults.standard.string(forKey: defaultsKey).flatMap(Self.init(rawValue:)) ?? .either
    }
}

/// Turns a lone modifier into a press only when it is held alone for a moment,
/// so Cmd+C, Option+E or Ctrl+click never start a dictation.
struct SingleModifierPressState {
    enum Change: Equatable {
        case none
        case arm(token: Int)
        case release
    }

    private var armedToken: Int?
    private var lastToken = 0
    private(set) var isDown = false

    mutating func modifiersChanged(triggerDown: Bool, othersDown: Bool) -> Change {
        if triggerDown, !othersDown {
            guard armedToken == nil, !isDown else { return .none }
            lastToken += 1
            armedToken = lastToken
            return .arm(token: lastToken)
        }
        armedToken = nil
        guard isDown, !triggerDown else { return .none }
        isDown = false
        return .release
    }

    /// Any other key or click cancels a pending press. It also releases a press
    /// whose modifier-up event was lost (secure input, screen lock).
    mutating func otherInput(triggerDown: Bool) -> Bool {
        armedToken = nil
        guard isDown, !triggerDown else { return false }
        isDown = false
        return true
    }

    mutating func holdElapsed(token: Int) -> Bool {
        guard armedToken == token else { return false }
        armedToken = nil
        isDown = true
        return true
    }
}

struct DictationShortcutPressState {
    private var pressedSources = Set<DictationShortcutSource>()

    mutating func handleKeyDown(for source: DictationShortcutSource) -> Bool {
        guard pressedSources.insert(source).inserted else { return false }
        return pressedSources.count == 1
    }

    mutating func handleKeyUp(for source: DictationShortcutSource) -> Bool {
        guard pressedSources.remove(source) != nil else { return false }
        return pressedSources.isEmpty
    }
}

struct EscapeHotkeyRegistrationState {
    private(set) var callbackIsAvailable = false
    private(set) var isInstalled = false
    private(set) var isEnabled = false

    mutating func setCallbackAvailable(_ isAvailable: Bool) -> Bool? {
        guard callbackIsAvailable != isAvailable else { return nil }
        callbackIsAvailable = isAvailable
        guard isInstalled else { return nil }
        isEnabled = isAvailable
        return isAvailable
    }

    mutating func install() -> Bool? {
        guard !isInstalled else { return nil }
        isInstalled = true
        isEnabled = callbackIsAvailable
        return isEnabled
    }
}

@MainActor
final class HotkeyService: HotkeyHandling {
    var onKeyDown: (() -> Void)?
    var onKeyUp: (() -> Void)?
    var onEscape: (() -> Void)? {
        didSet {
            updateEscapeRegistration(
                escapeRegistration.setCallbackAvailable(onEscape != nil)
            )
        }
    }
    private var escapeRegistration = EscapeHotkeyRegistrationState()
    private var dictationShortcutPressState = DictationShortcutPressState()
    private var singleModifierPressState = SingleModifierPressState()
    private var singleKeyTrigger = SingleKeyTrigger.off
    private var singleKeyMonitors: [Any] = []

    init() {
        // RegisterEventHotKey can fail silently when called while SwiftUI is still
        // constructing the application, before the Carbon event dispatcher exists.
        // Defer installation until the main run loop has started.
        Task { @MainActor [weak self] in
            await Task.yield()
            self?.install()
        }
    }

    private func install() {
        guard !escapeRegistration.isInstalled else { return }

        // KeyboardShortcuts invokes these handlers synchronously from Carbon's
        // main event dispatcher. Keep them synchronous: scheduling a main-actor
        // Task here can crash while Swift checks the current executor.
        KeyboardShortcuts.onKeyDown(for: .dictation) { [weak self] in
            self?.handleDictationKeyDown(.primary)
        }

        KeyboardShortcuts.onKeyUp(for: .dictation) { [weak self] in
            self?.handleDictationKeyUp(.primary)
        }

        KeyboardShortcuts.onKeyDown(for: .dictationSecondary) { [weak self] in
            self?.handleDictationKeyDown(.secondary)
        }

        KeyboardShortcuts.onKeyUp(for: .dictationSecondary) { [weak self] in
            self?.handleDictationKeyUp(.secondary)
        }
        KeyboardShortcuts.onKeyDown(for: .cancel) { [weak self] in
            self?.onEscape?()
        }
        updateEscapeRegistration(escapeRegistration.install())
        NotificationCenter.default.addObserver(
            forName: UserDefaults.didChangeNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.applySingleKeyTrigger() }
        }
        applySingleKeyTrigger()
    }

    /// Monitors exist only while a single key is chosen, so no keystroke is observed otherwise.
    private func applySingleKeyTrigger() {
        let trigger = SingleKeyTrigger.current
        guard trigger != singleKeyTrigger else { return }
        if singleModifierPressState.isDown {
            handleDictationKeyUp(.singleKey)
        }
        singleModifierPressState = SingleModifierPressState()
        singleKeyMonitors.forEach(NSEvent.removeMonitor)
        singleKeyMonitors = []
        singleKeyTrigger = trigger
        guard trigger != .off else { return }

        let mask: NSEvent.EventTypeMask = [
            .flagsChanged, .keyDown, .leftMouseDown, .rightMouseDown, .otherMouseDown
        ]
        // Global monitors see other apps' events (Accessibility required);
        // the local one covers Entrevoix's own windows. Both run on main.
        let global = NSEvent.addGlobalMonitorForEvents(matching: mask) { [weak self] event in
            MainActor.assumeIsolated { self?.handleSingleKeyEvent(event) }
        }
        let local = NSEvent.addLocalMonitorForEvents(matching: mask) { [weak self] event in
            MainActor.assumeIsolated { self?.handleSingleKeyEvent(event) }
            return event
        }
        singleKeyMonitors = [global, local].compactMap { $0 }
    }

    private func handleSingleKeyEvent(_ event: NSEvent) {
        let trigger = singleKeyTrigger
        guard trigger != .off else { return }
        let side = SingleKeySide.current
        let state = trigger.keyState(flags: event.modifierFlags, side: side)
        guard event.type == .flagsChanged,
              trigger.keyCodes(side: side).contains(event.keyCode) || singleModifierPressState.isDown else {
            if singleModifierPressState.otherInput(triggerDown: state.triggerDown) {
                handleDictationKeyUp(.singleKey)
            }
            return
        }
        switch singleModifierPressState.modifiersChanged(triggerDown: state.triggerDown, othersDown: state.othersDown) {
        case .arm(let token):
            DispatchQueue.main.asyncAfter(deadline: .now() + SingleKeyTrigger.holdDelay) { [weak self] in
                MainActor.assumeIsolated {
                    guard let self, self.singleModifierPressState.holdElapsed(token: token) else { return }
                    self.handleDictationKeyDown(.singleKey)
                }
            }
        case .release:
            handleDictationKeyUp(.singleKey)
        case .none:
            break
        }
    }

    private func updateEscapeRegistration(_ isEnabled: Bool?) {
        guard let isEnabled else { return }
        if isEnabled {
            KeyboardShortcuts.enable(.cancel)
        } else {
            KeyboardShortcuts.disable(.cancel)
        }
    }

    private func handleDictationKeyDown(_ source: DictationShortcutSource) {
        guard dictationShortcutPressState.handleKeyDown(for: source) else { return }
        onKeyDown?()
    }

    private func handleDictationKeyUp(_ source: DictationShortcutSource) {
        guard dictationShortcutPressState.handleKeyUp(for: source) else { return }
        onKeyUp?()
    }
}
