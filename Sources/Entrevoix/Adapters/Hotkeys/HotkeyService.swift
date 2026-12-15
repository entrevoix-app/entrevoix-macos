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
    case dictation

    static let defaultsKey = "singleKeyDictationTrigger"
    static let dictationKeyCode: UInt16 = 176

    var id: Self { self }

    static var current: Self {
        UserDefaults.standard.string(forKey: defaultsKey).flatMap(Self.init(rawValue:)) ?? .off
    }

    var modifierFlag: NSEvent.ModifierFlags? {
        switch self {
        case .control: .control
        case .option: .option
        case .command: .command
        case .globe: .function
        case .off, .dictation: nil
        }
    }

    /// Left and right variants both count.
    var keyCodes: Set<UInt16> {
        switch self {
        case .control: [UInt16(kVK_Control), UInt16(kVK_RightControl)]
        case .option: [UInt16(kVK_Option), UInt16(kVK_RightOption)]
        case .command: [UInt16(kVK_Command), UInt16(kVK_RightCommand)]
        case .globe: [UInt16(kVK_Function)]
        case .dictation: [Self.dictationKeyCode]
        case .off: []
        }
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

    static let holdDelay: TimeInterval = 0.3
    static let trackedFlags: NSEvent.ModifierFlags = [.control, .option, .command, .shift, .function]

    private var armedToken: Int?
    private var lastToken = 0
    private(set) var isDown = false

    mutating func modifiersChanged(to flags: NSEvent.ModifierFlags, trigger: NSEvent.ModifierFlags) -> Change {
        guard !trigger.isEmpty else { return .none }
        let held = flags.intersection(Self.trackedFlags)
        if held == trigger {
            guard armedToken == nil, !isDown else { return .none }
            lastToken += 1
            armedToken = lastToken
            return .arm(token: lastToken)
        }
        armedToken = nil
        guard isDown, !held.contains(trigger) else { return .none }
        isDown = false
        return .release
    }

    /// Any other key or click cancels a pending press. It also releases a press
    /// whose modifier-up event was lost (secure input, screen lock).
    mutating func otherInput(flags: NSEvent.ModifierFlags, trigger: NSEvent.ModifierFlags) -> Bool {
        armedToken = nil
        guard isDown, !flags.contains(trigger) else { return false }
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
    private var singleKeyIsDown = false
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
        if singleKeyIsDown || singleModifierPressState.isDown {
            handleDictationKeyUp(.singleKey)
        }
        singleKeyIsDown = false
        singleModifierPressState = SingleModifierPressState()
        singleKeyMonitors.forEach(NSEvent.removeMonitor)
        singleKeyMonitors = []
        singleKeyTrigger = trigger
        guard trigger != .off else { return }

        let mask: NSEvent.EventTypeMask = [
            .flagsChanged, .keyDown, .keyUp, .leftMouseDown, .rightMouseDown, .otherMouseDown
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
        if trigger == .dictation {
            handleDictationKeyEvent(event)
        } else if let flag = trigger.modifierFlag {
            handleSingleModifierEvent(event, trigger: trigger, flag: flag)
        }
    }

    // shortcut: keyCode 176 is the Dictation (🎤) key as reported by community tools,
    // not verified on every keyboard; the system dictation still opens unless its
    // shortcut is turned off. Upgrade to an active CGEventTap if it must be swallowed.
    private func handleDictationKeyEvent(_ event: NSEvent) {
        guard SingleKeyTrigger.dictation.keyCodes.contains(event.keyCode) else { return }
        switch event.type {
        case .keyDown where !singleKeyIsDown:
            singleKeyIsDown = true
            handleDictationKeyDown(.singleKey)
        case .keyUp where singleKeyIsDown:
            singleKeyIsDown = false
            handleDictationKeyUp(.singleKey)
        default:
            break
        }
    }

    private func handleSingleModifierEvent(_ event: NSEvent, trigger: SingleKeyTrigger, flag: NSEvent.ModifierFlags) {
        guard event.type == .flagsChanged,
              trigger.keyCodes.contains(event.keyCode) || singleModifierPressState.isDown else {
            if singleModifierPressState.otherInput(flags: event.modifierFlags, trigger: flag) {
                handleDictationKeyUp(.singleKey)
            }
            return
        }
        switch singleModifierPressState.modifiersChanged(to: event.modifierFlags, trigger: flag) {
        case .arm(let token):
            DispatchQueue.main.asyncAfter(deadline: .now() + SingleModifierPressState.holdDelay) { [weak self] in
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
