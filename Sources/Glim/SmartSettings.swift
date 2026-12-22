import AppKit
import ApplicationServices
import Carbon
import ServiceManagement
import SwiftUI

// MARK: - Shortcut Model

struct SmartBinding: Codable, Equatable, Hashable, Sendable {
    var keyCode: UInt16
    var modifiers: UInt32

    static let allowedModifiers: UInt32 = UInt32(controlKey | optionKey | shiftKey | cmdKey)
    static let commandModifiers: UInt32 = UInt32(controlKey | optionKey | cmdKey)

    init(keyCode: UInt16, modifiers: UInt32 = 0) {
        self.keyCode = keyCode
        self.modifiers = modifiers & Self.allowedModifiers
    }

    var normalized: SmartBinding {
        SmartBinding(keyCode: keyCode, modifiers: modifiers & Self.allowedModifiers)
    }

    var hasControl: Bool { (modifiers & UInt32(controlKey)) != 0 }
    var hasOption: Bool { (modifiers & UInt32(optionKey)) != 0 }
    var hasShift: Bool { (modifiers & UInt32(shiftKey)) != 0 }
    var hasCommand: Bool { (modifiers & UInt32(cmdKey)) != 0 }

    func toggling(_ flag: Int) -> SmartBinding {
        let mask = UInt32(flag) & Self.allowedModifiers
        return SmartBinding(keyCode: keyCode, modifiers: modifiers ^ mask)
    }

    var displayString: String {
        var out = ""
        if hasControl { out += "⌃" }
        if hasOption { out += "⌥" }
        if hasShift { out += "⇧" }
        if hasCommand { out += "⌘" }
        out += SmartKeyCatalog.keyLabel(for: keyCode)
        return out
    }

    var spokenString: String {
        var parts: [String] = []
        if hasControl { parts.append("Control") }
        if hasOption { parts.append("Option") }
        if hasShift { parts.append("Shift") }
        if hasCommand { parts.append("Command") }
        parts.append(SmartKeyCatalog.keySpokenLabel(for: keyCode))
        return parts.joined(separator: " ")
    }
}

// MARK: - Key & Action Catalog

enum SmartKeyCatalog {
    struct KeyOption: Identifiable, Hashable {
        let keyCode: UInt16
        let label: String
        let spoken: String
        let category: String
        let isPrintable: Bool
        let requiresModifier: Bool

        var id: UInt16 { keyCode }

        init(
            _ keyCode: Int,
            _ label: String,
            spoken: String? = nil,
            category: String,
            printable: Bool,
            requiresModifier: Bool? = nil
        ) {
            self.keyCode = UInt16(keyCode)
            self.label = label
            self.spoken = spoken ?? label
            self.category = category
            self.isPrintable = printable
            self.requiresModifier = requiresModifier ?? printable
        }
    }

    struct ActionSpec: Identifiable, Hashable {
        let key: String
        let title: String
        let subtitle: String
        let symbol: String
        let group: String
        let favouriteSlot: Int?

        var id: String { key }
    }

    static let groupOrder = ["Brightness", "Audio", "Dashboard", "Favourites (positional)"]

    static let keys: [KeyOption] = {
        var list: [KeyOption] = [
            // Function keys (allowed unmodified)
            KeyOption(kVK_F1, "F1", category: "Function", printable: false),
            KeyOption(kVK_F2, "F2", category: "Function", printable: false),
            KeyOption(kVK_F3, "F3", category: "Function", printable: false),
            KeyOption(kVK_F4, "F4", category: "Function", printable: false),
            KeyOption(kVK_F5, "F5", category: "Function", printable: false),
            KeyOption(kVK_F6, "F6", category: "Function", printable: false),
            KeyOption(kVK_F7, "F7", category: "Function", printable: false),
            KeyOption(kVK_F8, "F8", category: "Function", printable: false),
            KeyOption(kVK_F9, "F9", category: "Function", printable: false),
            KeyOption(kVK_F10, "F10", category: "Function", printable: false),
            KeyOption(kVK_F11, "F11", category: "Function", printable: false),
            KeyOption(kVK_F12, "F12", category: "Function", printable: false),
            KeyOption(kVK_F13, "F13", category: "Function", printable: false),
            KeyOption(kVK_F14, "F14", category: "Function", printable: false),
            KeyOption(kVK_F15, "F15", category: "Function", printable: false),
            KeyOption(kVK_F16, "F16", category: "Function", printable: false),
            KeyOption(kVK_F17, "F17", category: "Function", printable: false),
            KeyOption(kVK_F18, "F18", category: "Function", printable: false),
            KeyOption(kVK_F19, "F19", category: "Function", printable: false),
            KeyOption(kVK_F20, "F20", category: "Function", printable: false),

            // Special / navigation
            KeyOption(kVK_Space, "Space", category: "Special", printable: true),
            KeyOption(kVK_LeftArrow, "←", spoken: "Left Arrow", category: "Navigation", printable: false, requiresModifier: true),
            KeyOption(kVK_RightArrow, "→", spoken: "Right Arrow", category: "Navigation", printable: false, requiresModifier: true),
            KeyOption(kVK_UpArrow, "↑", spoken: "Up Arrow", category: "Navigation", printable: false, requiresModifier: true),
            KeyOption(kVK_DownArrow, "↓", spoken: "Down Arrow", category: "Navigation", printable: false, requiresModifier: true),
            KeyOption(kVK_Home, "Home", category: "Navigation", printable: false, requiresModifier: true),
            KeyOption(kVK_End, "End", category: "Navigation", printable: false, requiresModifier: true),
            KeyOption(kVK_PageUp, "Page Up", category: "Navigation", printable: false, requiresModifier: true),
            KeyOption(kVK_PageDown, "Page Down", category: "Navigation", printable: false, requiresModifier: true),

            // Digits
            KeyOption(kVK_ANSI_1, "1", category: "Numbers", printable: true),
            KeyOption(kVK_ANSI_2, "2", category: "Numbers", printable: true),
            KeyOption(kVK_ANSI_3, "3", category: "Numbers", printable: true),
            KeyOption(kVK_ANSI_4, "4", category: "Numbers", printable: true),
            KeyOption(kVK_ANSI_5, "5", category: "Numbers", printable: true),
            KeyOption(kVK_ANSI_6, "6", category: "Numbers", printable: true),
            KeyOption(kVK_ANSI_7, "7", category: "Numbers", printable: true),
            KeyOption(kVK_ANSI_8, "8", category: "Numbers", printable: true),
            KeyOption(kVK_ANSI_9, "9", category: "Numbers", printable: true),
            KeyOption(kVK_ANSI_0, "0", category: "Numbers", printable: true),

            // Letters
            KeyOption(kVK_ANSI_A, "A", category: "Letters", printable: true),
            KeyOption(kVK_ANSI_B, "B", category: "Letters", printable: true),
            KeyOption(kVK_ANSI_C, "C", category: "Letters", printable: true),
            KeyOption(kVK_ANSI_D, "D", category: "Letters", printable: true),
            KeyOption(kVK_ANSI_E, "E", category: "Letters", printable: true),
            KeyOption(kVK_ANSI_F, "F", category: "Letters", printable: true),
            KeyOption(kVK_ANSI_G, "G", category: "Letters", printable: true),
            KeyOption(kVK_ANSI_H, "H", category: "Letters", printable: true),
            KeyOption(kVK_ANSI_I, "I", category: "Letters", printable: true),
            KeyOption(kVK_ANSI_J, "J", category: "Letters", printable: true),
            KeyOption(kVK_ANSI_K, "K", category: "Letters", printable: true),
            KeyOption(kVK_ANSI_L, "L", category: "Letters", printable: true),
            KeyOption(kVK_ANSI_M, "M", category: "Letters", printable: true),
            KeyOption(kVK_ANSI_N, "N", category: "Letters", printable: true),
            KeyOption(kVK_ANSI_O, "O", category: "Letters", printable: true),
            KeyOption(kVK_ANSI_P, "P", category: "Letters", printable: true),
            KeyOption(kVK_ANSI_Q, "Q", category: "Letters", printable: true),
            KeyOption(kVK_ANSI_R, "R", category: "Letters", printable: true),
            KeyOption(kVK_ANSI_S, "S", category: "Letters", printable: true),
            KeyOption(kVK_ANSI_T, "T", category: "Letters", printable: true),
            KeyOption(kVK_ANSI_U, "U", category: "Letters", printable: true),
            KeyOption(kVK_ANSI_V, "V", category: "Letters", printable: true),
            KeyOption(kVK_ANSI_W, "W", category: "Letters", printable: true),
            KeyOption(kVK_ANSI_X, "X", category: "Letters", printable: true),
            KeyOption(kVK_ANSI_Y, "Y", category: "Letters", printable: true),
            KeyOption(kVK_ANSI_Z, "Z", category: "Letters", printable: true),

            // Symbols
            KeyOption(kVK_ANSI_Minus, "-", spoken: "Minus", category: "Symbols", printable: true),
            KeyOption(kVK_ANSI_Equal, "=", spoken: "Equals", category: "Symbols", printable: true),
            KeyOption(kVK_ANSI_LeftBracket, "[", spoken: "Left Bracket", category: "Symbols", printable: true),
            KeyOption(kVK_ANSI_RightBracket, "]", spoken: "Right Bracket", category: "Symbols", printable: true),
            KeyOption(kVK_ANSI_Backslash, "\\", spoken: "Backslash", category: "Symbols", printable: true),
            KeyOption(kVK_ANSI_Semicolon, ";", spoken: "Semicolon", category: "Symbols", printable: true),
            KeyOption(kVK_ANSI_Quote, "'", spoken: "Quote", category: "Symbols", printable: true),
            KeyOption(kVK_ANSI_Grave, "`", spoken: "Grave", category: "Symbols", printable: true),
            KeyOption(kVK_ANSI_Comma, ",", spoken: "Comma", category: "Symbols", printable: true),
            KeyOption(kVK_ANSI_Period, ".", spoken: "Period", category: "Symbols", printable: true),
            KeyOption(kVK_ANSI_Slash, "/", spoken: "Slash", category: "Symbols", printable: true)
        ]
        return list
    }()

    private static let keysByCode: [UInt16: KeyOption] = Dictionary(
        uniqueKeysWithValues: keys.map { ($0.keyCode, $0) }
    )

    static let slotKeyCodes: [UInt16] = [
        UInt16(kVK_ANSI_1), UInt16(kVK_ANSI_2), UInt16(kVK_ANSI_3),
        UInt16(kVK_ANSI_4), UInt16(kVK_ANSI_5), UInt16(kVK_ANSI_6),
        UInt16(kVK_ANSI_7), UInt16(kVK_ANSI_8), UInt16(kVK_ANSI_9)
    ]

    static let actions: [ActionSpec] = {
        var list: [ActionSpec] = [
            ActionSpec(
                key: "brightnessDown",
                title: "Brightness Down",
                subtitle: "Decrease active external display brightness",
                symbol: "sun.min",
                group: "Brightness",
                favouriteSlot: nil
            ),
            ActionSpec(
                key: "brightnessUp",
                title: "Brightness Up",
                subtitle: "Increase active external display brightness",
                symbol: "sun.max.fill",
                group: "Brightness",
                favouriteSlot: nil
            ),
            ActionSpec(
                key: "fineDown",
                title: "Fine Brightness Down",
                subtitle: "Decrease using the fine step increment",
                symbol: "sun.min.fill",
                group: "Brightness",
                favouriteSlot: nil
            ),
            ActionSpec(
                key: "fineUp",
                title: "Fine Brightness Up",
                subtitle: "Increase using the fine step increment",
                symbol: "sun.max",
                group: "Brightness",
                favouriteSlot: nil
            ),
            ActionSpec(
                key: "linkedDown",
                title: "Linked Displays Down",
                subtitle: "Decrease brightness on all linked external displays",
                symbol: "link",
                group: "Brightness",
                favouriteSlot: nil
            ),
            ActionSpec(
                key: "linkedUp",
                title: "Linked Displays Up",
                subtitle: "Increase brightness on all linked external displays",
                symbol: "link.badge.plus",
                group: "Brightness",
                favouriteSlot: nil
            ),
            ActionSpec(
                key: "mute",
                title: "Mute Toggle",
                subtitle: "Toggle audio mute on external display",
                symbol: "speaker.slash.fill",
                group: "Audio",
                favouriteSlot: nil
            ),
            ActionSpec(
                key: "volumeDown",
                title: "Volume Down",
                subtitle: "Decrease volume on external display",
                symbol: "speaker.wave.1.fill",
                group: "Audio",
                favouriteSlot: nil
            ),
            ActionSpec(
                key: "volumeUp",
                title: "Volume Up",
                subtitle: "Increase volume on external display",
                symbol: "speaker.wave.3.fill",
                group: "Audio",
                favouriteSlot: nil
            ),
            ActionSpec(
                key: "dashboard",
                title: "Show Dashboard",
                subtitle: "Toggle the Glim window from anywhere",
                symbol: "macwindow",
                group: "Dashboard",
                favouriteSlot: nil
            )
        ]
        for slot in 1...9 {
            list.append(ActionSpec(
                key: SmartSettings.favouriteKey(slot),
                title: "Favourite Slot \(slot)",
                subtitle: "Applies whichever mode is currently in slot \(slot)",
                symbol: "bookmark.fill",
                group: "Favourites (positional)",
                favouriteSlot: slot
            ))
        }
        return list
    }()

    static let actionsByKey: [String: ActionSpec] = Dictionary(
        uniqueKeysWithValues: actions.map { ($0.key, $0) }
    )

    static let defaultBindings: [String: SmartBinding] = {
        let ctrlOpt = UInt32(controlKey | optionKey)
        var map: [String: SmartBinding] = [
            "brightnessDown": SmartBinding(keyCode: UInt16(kVK_F1), modifiers: 0),
            "brightnessUp": SmartBinding(keyCode: UInt16(kVK_F2), modifiers: 0),
            "fineDown": SmartBinding(keyCode: UInt16(kVK_F1), modifiers: UInt32(shiftKey)),
            "fineUp": SmartBinding(keyCode: UInt16(kVK_F2), modifiers: UInt32(shiftKey)),
            "linkedDown": SmartBinding(keyCode: UInt16(kVK_F1), modifiers: UInt32(optionKey)),
            "linkedUp": SmartBinding(keyCode: UInt16(kVK_F2), modifiers: UInt32(optionKey)),
            "mute": SmartBinding(keyCode: UInt16(kVK_F10), modifiers: 0),
            "volumeDown": SmartBinding(keyCode: UInt16(kVK_F11), modifiers: 0),
            "volumeUp": SmartBinding(keyCode: UInt16(kVK_F12), modifiers: 0),
            "dashboard": SmartBinding(keyCode: UInt16(kVK_Space), modifiers: ctrlOpt)
        ]
        for slot in 1...9 {
            map[SmartSettings.favouriteKey(slot)] = SmartBinding(
                keyCode: slotKeyCodes[slot - 1],
                modifiers: ctrlOpt
            )
        }
        return map
    }()

    static func keyOption(for keyCode: UInt16) -> KeyOption? {
        keysByCode[keyCode]
    }

    static func keyLabel(for keyCode: UInt16) -> String {
        keysByCode[keyCode]?.label ?? "Key \(keyCode)"
    }

    static func keySpokenLabel(for keyCode: UInt16) -> String {
        keysByCode[keyCode]?.spoken ?? "Key \(keyCode)"
    }

    static func actionTitle(for key: String) -> String {
        actionsByKey[key]?.title ?? key
    }

    static func isPrintableOrRestrictedWithoutModifier(_ binding: SmartBinding) -> Bool {
        guard (binding.modifiers & SmartBinding.commandModifiers) == 0 else { return false }
        if let option = keysByCode[binding.keyCode] {
            return option.requiresModifier
        }
        return true
    }

    static func validate(
        _ raw: SmartBinding,
        for actionKey: String,
        in current: [String: SmartBinding]
    ) -> String? {
        let candidate = raw.normalized
        guard actionsByKey[actionKey] != nil else {
            return "Unknown shortcut action."
        }
        if isPrintableOrRestrictedWithoutModifier(candidate) {
            let label = keyLabel(for: candidate.keyCode)
            if keysByCode[candidate.keyCode]?.isPrintable == true {
                return "\(label) needs ⌃, ⌥, or ⌘ so typing isn’t intercepted."
            }
            return "\(label) needs ⌃, ⌥, or ⌘ so navigation isn’t intercepted."
        }
        if let conflict = current.first(where: { $0.key != actionKey && $0.value.normalized == candidate }) {
            return "\(candidate.displayString) is already assigned to \(actionTitle(for: conflict.key))."
        }
        return nil
    }
}

// MARK: - Persisted Settings Contract

@MainActor final class SmartSettings: ObservableObject {
    static let shared = SmartSettings()
    static let changedNotification = Notification.Name("GlimSmartSettingsChanged")
    static let statusDefaultsKey = "smartKeyStatus"
    static let validHUDPositions = ["top", "center", "bottom"]

    private enum Keys {
        static let brightnessEnabled = "smartBrightnessEnabled"
        static let volumeEnabled = "smartVolumeEnabled"
        static let cursorEnabled = "smartCursorEnabled"
        static let linkedIDs = "smartLinkedIDs"
        static let step = "smartStep"
        static let fineStep = "smartFineStep"
        static let hudEnabled = "smartHUDEnabled"
        static let hudDuration = "smartHUDDuration"
        static let hudPosition = "smartHUDPosition"
        static let hudScale = "smartHUDScale"
        static let bindings = "smartBindings"
    }

    private let defaults: UserDefaults
    private var suppressPersistence = false

    @Published var brightnessEnabled: Bool = true {
        didSet { persistIfReady() }
    }
    @Published var volumeEnabled: Bool = false {
        didSet { persistIfReady() }
    }
    @Published var cursorEnabled: Bool = true {
        didSet { persistIfReady() }
    }
    @Published var linkedIDs: Set<String> = [] {
        didSet { persistIfReady() }
    }
    @Published var step: Int = 5 {
        didSet {
            let clamped = min(25, max(1, step))
            if clamped != step {
                step = clamped
                return
            }
            persistIfReady()
        }
    }
    @Published var fineStep: Int = 1 {
        didSet {
            let clamped = min(10, max(1, fineStep))
            if clamped != fineStep {
                fineStep = clamped
                return
            }
            persistIfReady()
        }
    }
    @Published var hudEnabled: Bool = true {
        didSet { persistIfReady() }
    }
    @Published var hudDuration: Double = 1.5 {
        didSet {
            let clamped = ((min(4.0, max(0.5, hudDuration))) * 10).rounded() / 10
            if abs(clamped - hudDuration) > 0.0001 {
                hudDuration = clamped
                return
            }
            persistIfReady()
        }
    }
    @Published var hudPosition: String = "bottom" {
        didSet {
            let normalized = Self.validHUDPositions.contains(hudPosition) ? hudPosition : "bottom"
            if normalized != hudPosition {
                hudPosition = normalized
                return
            }
            persistIfReady()
        }
    }
    @Published var hudScale: Double = 1.0 {
        didSet {
            let clamped = ((min(1.5, max(0.75, hudScale))) * 20).rounded() / 20
            if abs(clamped - hudScale) > 0.0001 {
                hudScale = clamped
                return
            }
            persistIfReady()
        }
    }
    @Published var bindings: [String: SmartBinding] = SmartKeyCatalog.defaultBindings {
        didSet { persistIfReady() }
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        suppressPersistence = true
        defer { suppressPersistence = false }

        if defaults.object(forKey: Keys.brightnessEnabled) != nil {
            brightnessEnabled = defaults.bool(forKey: Keys.brightnessEnabled)
        }
        if defaults.object(forKey: Keys.volumeEnabled) != nil {
            volumeEnabled = defaults.bool(forKey: Keys.volumeEnabled)
        }
        if defaults.object(forKey: Keys.cursorEnabled) != nil {
            cursorEnabled = defaults.bool(forKey: Keys.cursorEnabled)
        }
        if let savedLinked = defaults.stringArray(forKey: Keys.linkedIDs) {
            linkedIDs = Set(savedLinked.filter { !$0.isEmpty })
        }
        if defaults.object(forKey: Keys.step) != nil {
            step = min(25, max(1, defaults.integer(forKey: Keys.step)))
        }
        if defaults.object(forKey: Keys.fineStep) != nil {
            fineStep = min(10, max(1, defaults.integer(forKey: Keys.fineStep)))
        }
        if defaults.object(forKey: Keys.hudEnabled) != nil {
            hudEnabled = defaults.bool(forKey: Keys.hudEnabled)
        }
        if defaults.object(forKey: Keys.hudDuration) != nil {
            let raw = defaults.double(forKey: Keys.hudDuration)
            hudDuration = raw.isFinite ? ((min(4.0, max(0.5, raw))) * 10).rounded() / 10 : 1.5
        }
        if let savedPos = defaults.string(forKey: Keys.hudPosition),
           Self.validHUDPositions.contains(savedPos) {
            hudPosition = savedPos
        }
        if defaults.object(forKey: Keys.hudScale) != nil {
            let raw = defaults.double(forKey: Keys.hudScale)
            hudScale = raw.isFinite ? ((min(1.5, max(0.75, raw))) * 20).rounded() / 20 : 1.0
        }
        if let data = defaults.data(forKey: Keys.bindings),
           let decoded = try? JSONDecoder().decode([String: SmartBinding].self, from: data) {
            bindings = Self.sanitizedBindings(decoded)
        } else {
            bindings = SmartKeyCatalog.defaultBindings
        }
    }

    nonisolated static func favouriteKey(_ slot: Int) -> String {
        "favourite\(min(9, max(1, slot)))"
    }

    private static func sanitizedBindings(_ saved: [String: SmartBinding]) -> [String: SmartBinding] {
        var result = SmartKeyCatalog.defaultBindings
        var claimed = [String: SmartBinding]()

        for spec in SmartKeyCatalog.actions {
            guard let raw = saved[spec.key] else { continue }
            let candidate = raw.normalized
            guard !SmartKeyCatalog.isPrintableOrRestrictedWithoutModifier(candidate),
                  !claimed.values.contains(candidate) else {
                continue
            }
            claimed[spec.key] = candidate
        }

        // Apply valid custom overrides first, then re-fill any slots that collide with retained defaults.
        for (key, value) in claimed {
            result[key] = value
        }
        var used = Set<SmartBinding>()
        for spec in SmartKeyCatalog.actions {
            if let assigned = claimed[spec.key] {
                used.insert(assigned)
            }
        }
        for spec in SmartKeyCatalog.actions where claimed[spec.key] == nil {
            let fallback = SmartKeyCatalog.defaultBindings[spec.key]!
            if !used.contains(fallback) {
                result[spec.key] = fallback
                used.insert(fallback)
            }
        }
        return result
    }

    private func persistIfReady() {
        guard !suppressPersistence else { return }
        defaults.set(brightnessEnabled, forKey: Keys.brightnessEnabled)
        defaults.set(volumeEnabled, forKey: Keys.volumeEnabled)
        defaults.set(cursorEnabled, forKey: Keys.cursorEnabled)
        defaults.set(Array(linkedIDs).sorted(), forKey: Keys.linkedIDs)
        defaults.set(step, forKey: Keys.step)
        defaults.set(fineStep, forKey: Keys.fineStep)
        defaults.set(hudEnabled, forKey: Keys.hudEnabled)
        defaults.set(hudDuration, forKey: Keys.hudDuration)
        defaults.set(hudPosition, forKey: Keys.hudPosition)
        defaults.set(hudScale, forKey: Keys.hudScale)
        if let encoded = try? JSONEncoder().encode(bindings) {
            defaults.set(encoded, forKey: Keys.bindings)
        }
        NotificationCenter.default.post(name: Self.changedNotification, object: self)
    }

    var smartKeyStatus: String {
        defaults.string(forKey: Self.statusDefaultsKey) ?? ""
    }

    func binding(for actionKey: String) -> SmartBinding {
        bindings[actionKey] ?? SmartKeyCatalog.defaultBindings[actionKey] ?? SmartBinding(keyCode: UInt16(kVK_F1), modifiers: 0)
    }

    func displayString(for actionKey: String) -> String {
        binding(for: actionKey).displayString
    }

    func spokenString(for actionKey: String) -> String {
        binding(for: actionKey).spokenString
    }

    func isDefaultBinding(for actionKey: String) -> Bool {
        guard let fallback = SmartKeyCatalog.defaultBindings[actionKey] else { return true }
        return binding(for: actionKey).normalized == fallback.normalized
    }

    @discardableResult
    func setBinding(_ candidate: SmartBinding, for actionKey: String) -> String? {
        let normalized = candidate.normalized
        if let error = SmartKeyCatalog.validate(normalized, for: actionKey, in: bindings) {
            return error
        }
        bindings[actionKey] = normalized
        return nil
    }

    @discardableResult
    func resetBinding(for actionKey: String) -> String? {
        guard let fallback = SmartKeyCatalog.defaultBindings[actionKey] else { return nil }
        if let error = SmartKeyCatalog.validate(fallback, for: actionKey, in: bindings) {
            return error
        }
        bindings[actionKey] = fallback
        return nil
    }

    func resetAllBindings() {
        bindings = SmartKeyCatalog.defaultBindings
    }

    func setLinked(_ monitorID: String, enabled: Bool) {
        guard !monitorID.isEmpty else { return }
        if enabled {
            linkedIDs.insert(monitorID)
        } else {
            linkedIDs.remove(monitorID)
        }
    }

    func clearOfflineLinks(connectedIDs: Set<String>) {
        linkedIDs = linkedIDs.intersection(connectedIDs)
    }
}

// MARK: - Accessibility Status Monitor

@MainActor final class SmartAccessibilityMonitor: ObservableObject {
    static let shared = SmartAccessibilityMonitor()

    @Published private(set) var isTrusted: Bool
    @Published private(set) var listenerStatus: String = ""
    @Published private(set) var waitingForPromptApproval = false

    private var policy = SmartAccessibilityWatchPolicy()
    private var timer: Timer?
    private var statusObserver: NSObjectProtocol?

    init() {
        let trusted = AXIsProcessTrusted()
        isTrusted = trusted
        policy.syncObservedTrust(trusted)
        statusObserver = NotificationCenter.default.addObserver(
            forName: .glimSmartKeyStatusChanged,
            object: nil,
            queue: .main
        ) { [weak self] note in
            let status = note.userInfo?[SmartKeyStatus.statusUserInfoKey] as? String
            let noteTrusted = note.userInfo?[SmartKeyStatus.trustedUserInfoKey] as? Bool
            MainActor.assumeIsolated {
                self?.handleStatusNotification(status: status, trusted: noteTrusted)
            }
        }
    }

    func setSettingsVisible(_ visible: Bool) {
        let shouldRun = policy.setSettingsVisible(visible, now: Date())
        waitingForPromptApproval = policy.isWaitingAfterPrompt
        if shouldRun {
            ensureTimerRunning()
        } else {
            stopTimer()
        }
        if visible {
            refreshNow()
        }
    }

    func refreshNow() {
        let trusted = AXIsProcessTrusted()
        isTrusted = trusted
        policy.syncObservedTrust(trusted)
        waitingForPromptApproval = policy.isWaitingAfterPrompt
        if !policy.shouldRunTimer {
            stopTimer()
        }
        NotificationCenter.default.post(name: .glimSmartKeyRefreshRequested, object: self)
    }

    func syncObservedTrust() {
        let trusted = AXIsProcessTrusted()
        isTrusted = trusted
        policy.syncObservedTrust(trusted)
        waitingForPromptApproval = policy.isWaitingAfterPrompt
        if !policy.shouldRunTimer {
            stopTimer()
        }
    }

    func requestPrompt() {
        let key = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
        let trusted = AXIsProcessTrustedWithOptions([key: true] as CFDictionary)
        isTrusted = trusted
        let changed = policy.recordPromptResult(trusted: trusted, now: Date())
        waitingForPromptApproval = policy.isWaitingAfterPrompt
        if policy.shouldRunTimer {
            ensureTimerRunning()
        } else {
            stopTimer()
        }
        if changed {
            NotificationCenter.default.post(name: .glimSmartKeyRefreshRequested, object: self)
        }
    }

    func stop() {
        policy.stop()
        waitingForPromptApproval = false
        stopTimer()
    }

    private func handleStatusNotification(status: String?, trusted: Bool?) {
        if let status {
            listenerStatus = status
        }
        if let trusted {
            isTrusted = trusted
            policy.syncObservedTrust(trusted)
            waitingForPromptApproval = policy.isWaitingAfterPrompt
            if !policy.shouldRunTimer {
                stopTimer()
            }
        }
    }

    private func ensureTimerRunning() {
        guard timer == nil else { return }
        let created = Timer(timeInterval: policy.pollInterval, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.pollTick() }
        }
        created.tolerance = min(0.2, policy.pollInterval * 0.2)
        RunLoop.main.add(created, forMode: .common)
        timer = created
    }

    private func stopTimer() {
        timer?.invalidate()
        timer = nil
    }

    private func pollTick() {
        let trusted = AXIsProcessTrusted()
        let outcome = policy.evaluateCheck(trusted: trusted, now: Date())
        if isTrusted != trusted {
            isTrusted = trusted
        }
        waitingForPromptApproval = policy.isWaitingAfterPrompt
        if outcome.trustChanged {
            NotificationCenter.default.post(name: .glimSmartKeyRefreshRequested, object: self)
        }
        if !outcome.keepTimerRunning {
            stopTimer()
        }
    }
}

// MARK: - Settings View

struct SmartSettingsView: View {
    @ObservedObject var store: Store
    @ObservedObject private var smart = SmartSettings.shared
    @ObservedObject private var accessibility = SmartAccessibilityMonitor.shared
    var maxWidth: CGFloat = 720
    var maxHeight: CGFloat = 680
    let onClose: () -> Void

    @State private var loginStatus: SMAppService.Status = SMAppService.mainApp.status
    @State private var loginError: String?
    @State private var shortcutErrors: [String: String] = [:]
    @State private var confirmResetAll = false
    @State private var lastSavedNote = ""

    private var offlineLinkedIDs: [String] {
        let connected = Set(store.screens.map(\.id))
        return smart.linkedIDs.subtracting(connected).sorted()
    }

    private var hasCustomBindings: Bool {
        SmartKeyCatalog.actions.contains { !smart.isDefaultBinding(for: $0.key) }
    }

    private var hasDuplicateScreenNames: Bool {
        Set(store.screens.map(\.name)).count < store.screens.count
    }

    private var sheetWidth: CGFloat {
        min(max(520, maxWidth - 28), 740)
    }

    private var sheetHeight: CGFloat {
        min(max(380, maxHeight - 28), 720)
    }

    var body: some View {
        let compact = sheetWidth < 610

        VStack(spacing: 0) {
            header
            Divider().background(GlimTheme.divider)
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    permissionsSection(compact: compact || sheetWidth < 680)
                    smartBehaviorSection(compact: compact)
                    linkedDisplaysSection
                    hudSection(compact: compact)
                    shortcutsSection(compact: compact)
                    howItWorksSection
                }
                .padding(compact ? 16 : 22)
            }
            Divider().background(GlimTheme.divider)
            footer
        }
        .frame(width: sheetWidth, height: sheetHeight)
        .background(GlimTheme.obsidian)
        .preferredColorScheme(.dark)
        .onAppear {
            lastSavedNote = ""
            loginStatus = SMAppService.mainApp.status
            accessibility.setSettingsVisible(true)
        }
        .onDisappear {
            accessibility.setSettingsVisible(false)
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            loginStatus = SMAppService.mainApp.status
        }
        .onReceive(NotificationCenter.default.publisher(for: SmartSettings.changedNotification)) { _ in
            lastSavedNote = "Saved"
        }
        .onChange(of: accessibility.listenerStatus) { _, _ in
            lastSavedNote = ""
        }
        .onExitCommand(perform: onClose)
        .alert("Reset all shortcuts to defaults?", isPresented: $confirmResetAll) {
            Button("Reset all", role: .destructive) {
                smart.resetAllBindings()
                shortcutErrors.removeAll()
                lastSavedNote = "Shortcuts reset"
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This restores F1/F2, Shift/Option F1/F2, F10–F12, \(SmartKeyCatalog.defaultBindings["dashboard"]?.displayString ?? "⌃⌥Space"), and positional favourite slots 1–9.")
        }
    }

    // MARK: - Header & Footer

    private var header: some View {
        HStack(spacing: 12) {
            GlimBrandMarkBadge(size: 36, markSize: 22)

            VStack(alignment: .leading, spacing: 2) {
                Text("Keyboard & Display")
                    .font(.system(size: 17, weight: .bold))
                    .foregroundStyle(GlimTheme.ink)
                Text("Shortcuts, smart keys, linked displays, HUD, and startup")
                    .font(.caption)
                    .foregroundStyle(GlimTheme.muted)
                    .lineLimit(1)
            }

            Spacer(minLength: 8)

            ShortcutBadge(label: "⌘,")
                .accessibilityHidden(true)

            Button("Done", action: onClose)
                .buttonStyle(GlimButtonStyle(.primary))
                .keyboardShortcut(.cancelAction)
        }
        .padding(.horizontal, 20)
        .frame(height: 64)
        .background(GlimTheme.chrome)
    }

    private var footer: some View {
        let summary = SmartKeyStatusPresentation.footerSummary(
            isTrusted: accessibility.isTrusted,
            listenerStatus: accessibility.listenerStatus,
            shortcutErrorCount: shortcutErrors.count,
            lastSavedNote: lastSavedNote
        )
        let color = color(for: summary.tone)
        return HStack(spacing: 8) {
            Image(systemName: symbol(for: summary.tone))
                .font(.system(size: 12))
                .foregroundStyle(color)
            Text(summary.message)
                .font(.callout)
                .foregroundStyle(GlimTheme.muted)
                .lineLimit(1)
            Spacer(minLength: 8)
            Text("Changes apply immediately")
                .font(.caption)
                .foregroundStyle(GlimTheme.muted.opacity(0.8))
        }
        .padding(.horizontal, 20)
        .frame(height: 40)
        .background(GlimTheme.chrome)
    }

    private func color(for tone: SmartKeyStatusPresentation.Tone) -> Color {
        switch tone {
        case .ready: return mint
        case .warning: return gold
        case .error: return coral
        case .neutral: return sky
        }
    }

    private func symbol(for tone: SmartKeyStatusPresentation.Tone) -> String {
        switch tone {
        case .ready: return "checkmark.shield.fill"
        case .warning: return "shield.lefthalf.filled"
        case .error: return "exclamationmark.shield.fill"
        case .neutral: return "shield"
        }
    }

    // MARK: - Section 1: Permissions & Login

    private func permissionsSection(compact: Bool) -> some View {
        let isTrusted = accessibility.isTrusted
        let listenerStatus = accessibility.listenerStatus
        let tone = SmartKeyStatusPresentation.tone(isTrusted: isTrusted, listenerStatus: listenerStatus)
        let accent = color(for: tone)
        let stackActions = compact && !isTrusted

        return settingsCard(
            title: "Permissions & Startup",
            symbol: "lock.shield",
            accent: accent
        ) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .top, spacing: 12) {
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 8) {
                            Text("Accessibility")
                                .font(.system(size: 13.5, weight: .semibold))
                                .foregroundStyle(GlimTheme.ink)
                            statusPill(
                                title: isTrusted ? "Granted" : "Not granted",
                                color: isTrusted ? mint : gold
                            )
                        }
                        Text(SmartKeyStatusPresentation.permissionDetail(isTrusted: isTrusted, listenerStatus: listenerStatus))
                            .font(.caption)
                            .foregroundStyle(GlimTheme.muted)
                            .fixedSize(horizontal: false, vertical: true)

                        if !listenerStatus.isEmpty {
                            HStack(spacing: 6) {
                                Image(systemName: "waveform")
                                    .font(.system(size: 10.5))
                                    .foregroundStyle(accent)
                                Text("Key listener: \(listenerStatus)")
                                    .font(.caption)
                                    .foregroundStyle(GlimTheme.ink.opacity(0.88))
                                    .lineLimit(2)
                            }
                            .padding(.top, 1)
                        }

                        if !isTrusted && accessibility.waitingForPromptApproval {
                            HStack(spacing: 6) {
                                ProgressView()
                                    .controlSize(.mini)
                                Text("Waiting for Accessibility approval…")
                                    .font(.caption)
                                    .foregroundStyle(gold)
                            }
                            .padding(.top, 1)
                        }
                    }

                    if !stackActions {
                        Spacer(minLength: 8)
                        accessibilityActions
                    }
                }

                if stackActions {
                    accessibilityActions
                }

                if !isTrusted {
                    accessibilityUpdateHelp
                }

                Divider().background(GlimTheme.divider)

                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 12) {
                        VStack(alignment: .leading, spacing: 2) {
                            HStack(spacing: 8) {
                                Text("Launch at login")
                                    .font(.system(size: 13.5, weight: .semibold))
                                    .foregroundStyle(GlimTheme.ink)
                                if loginStatus == .requiresApproval {
                                    statusPill(title: "Approval needed", color: gold)
                                } else if loginStatus == .notFound {
                                    statusPill(title: "App bundle required", color: GlimTheme.muted)
                                }
                            }
                            Text("Start Glim automatically when you sign in to macOS.")
                                .font(.caption)
                                .foregroundStyle(GlimTheme.muted)
                        }

                        Spacer(minLength: 8)

                        Toggle("Launch at login", isOn: Binding(
                            get: { loginStatus == .enabled },
                            set: { setLaunchAtLogin($0) }
                        ))
                        .toggleStyle(.switch)
                        .labelsHidden()
                        .controlSize(.small)
                        .accessibilityLabel("Launch at login")
                    }

                    if loginStatus == .requiresApproval {
                        HStack(spacing: 8) {
                            Text("Allow Glim in System Settings → General → Login Items.")
                                .font(.caption)
                                .foregroundStyle(gold)
                            Spacer(minLength: 4)
                            Button("Open Login Items") {
                                SMAppService.openSystemSettingsLoginItems()
                            }
                            .buttonStyle(GlimButtonStyle(.secondary))
                            .controlSize(.small)
                        }
                    }

                    if let loginError {
                        Text(loginError)
                            .font(.caption)
                            .foregroundStyle(coral)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
        }
    }

    private var accessibilityUpdateHelp: some View {
        let bundleURL = Bundle.main.bundleURL
        return HStack(alignment: .center, spacing: 10) {
            Image(systemName: "arrow.triangle.2.circlepath")
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundStyle(sky)
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 2) {
                Text("Switch on after an update? Remove the old Glim entry (−) in Accessibility, then re-add the current app (+).")
                    .font(.caption)
                    .foregroundStyle(GlimTheme.muted)
                    .fixedSize(horizontal: false, vertical: true)
                Text(bundleURL.path)
                    .font(.caption2.monospaced())
                    .foregroundStyle(GlimTheme.ink.opacity(0.75))
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .help(bundleURL.path)
            }

            Spacer(minLength: 4)

            Button("Reveal Glim") {
                revealGlimApp()
            }
            .buttonStyle(GlimButtonStyle(.secondary))
            .controlSize(.small)
            .fixedSize()
            .help("Reveal the running Glim app in Finder (\(bundleURL.path))")
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(Color.white.opacity(0.035), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(GlimTheme.stroke, lineWidth: 1))
    }

    private var accessibilityActions: some View {
        HStack(spacing: 8) {
            Button {
                refreshSystemStatus()
            } label: {
                Image(systemName: "arrow.clockwise")
                    .font(.system(size: 12, weight: .semibold))
            }
            .buttonStyle(GlimIconButtonStyle(size: 30))
            .help("Refresh Accessibility and listener status")
            .accessibilityLabel("Refresh permission status")

            if !accessibility.isTrusted {
                Button("Open Settings") {
                    openAccessibilitySettings()
                }
                .buttonStyle(GlimButtonStyle(.secondary))
                .controlSize(.small)

                Button("Grant Access…") {
                    requestAccessibilityPrompt()
                }
                .buttonStyle(GlimButtonStyle(.primary))
                .controlSize(.small)
                .help("Explicitly asks macOS to grant Accessibility access")
            }
        }
        .fixedSize(horizontal: true, vertical: false)
    }

    // MARK: - Section 2: Smart Keys & Increments

    private func smartBehaviorSection(compact: Bool) -> some View {
        settingsCard(
            title: "Smart Keys & Increments",
            symbol: "slider.horizontal.3",
            accent: sky
        ) {
            VStack(alignment: .leading, spacing: 12) {
                settingToggleRow(
                    title: "Smart brightness keys",
                    subtitle: "Route brightness shortcuts to your active external display (DDC/CI or software dimming).",
                    symbol: "sun.max.fill",
                    accent: gold,
                    isOn: $smart.brightnessEnabled
                )

                Divider().background(GlimTheme.divider)

                settingToggleRow(
                    title: "Smart volume keys",
                    subtitle: "Route mute and volume shortcuts to external displays that support DDC/CI audio.",
                    symbol: "speaker.wave.2.fill",
                    accent: mint,
                    isOn: $smart.volumeEnabled
                )

                if smart.volumeEnabled {
                    volumeDiagnosticsPanel
                }

                Divider().background(GlimTheme.divider)

                settingToggleRow(
                    title: "Follow cursor display",
                    subtitle: "Target whichever external display currently contains the pointer.",
                    symbol: "cursorarrow.click.2",
                    accent: sky,
                    isOn: $smart.cursorEnabled
                )

                Divider().background(GlimTheme.divider)

                let layout = compact
                    ? AnyLayout(VStackLayout(alignment: .leading, spacing: 12))
                    : AnyLayout(HStackLayout(spacing: 14))

                layout {
                    incrementTile(
                        title: "Standard step",
                        value: smart.step,
                        range: 1...25,
                        binding: $smart.step,
                        accent: gold
                    )
                    incrementTile(
                        title: "Fine step",
                        value: smart.fineStep,
                        range: 1...10,
                        binding: $smart.fineStep,
                        accent: sky
                    )
                }

                if smart.fineStep > smart.step {
                    HStack(spacing: 6) {
                        Image(systemName: "info.circle")
                            .font(.caption)
                            .foregroundStyle(gold)
                        Text("Fine step (\(smart.fineStep)%) is larger than standard step (\(smart.step)%).")
                            .font(.caption)
                            .foregroundStyle(gold)
                    }
                }
            }
        }
    }

    private var volumeDiagnosticsSummary: SmartVolumeSupport.Summary {
        let inputs = store.screens.map { monitor in
            SmartVolumeSupport.DisplayInput(
                id: monitor.id,
                name: monitor.name,
                cache: store.cachedDisplayCache(for: monitor.id),
                mappings: store.cachedMappings(for: monitor.id)
            )
        }
        return SmartVolumeSupport.evaluate(
            displays: inputs,
            selectedID: store.id,
            cursorEnabled: smart.cursorEnabled
        )
    }

    private var volumeDiagnosticsPanel: some View {
        let summary = volumeDiagnosticsSummary
        let headlineColor = color(for: summary.tone)
        let selected = summary.displays.first { $0.isSelected }
        let canScanSelected = summary.needsScanAction && !store.id.isEmpty
        let scanLabel = store.busy
            ? "Scanning…"
            : (selected?.state == .notScanned ? "Scan" : "Re-scan")

        return VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top, spacing: 8) {
                Image(systemName: volumeIcon(for: summary.tone))
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(headlineColor)
                    .padding(.top, 1)
                    .accessibilityHidden(true)

                Text(summary.headline)
                    .font(.caption)
                    .foregroundStyle(GlimTheme.ink.opacity(0.9))
                    .fixedSize(horizontal: false, vertical: true)

                Spacer(minLength: 6)

                if canScanSelected {
                    Button(scanLabel) {
                        store.scan()
                    }
                    .buttonStyle(GlimButtonStyle(.secondary))
                    .controlSize(.small)
                    .fixedSize()
                    .disabled(store.occupied)
                    .help("Scan \(selected?.name ?? "active display") for DDC/CI controls including 0x62 and 0x8D")
                    .accessibilityLabel("Scan \(selected?.name ?? "active display") for volume and mute support")
                }
            }

            if !summary.displays.isEmpty {
                VStack(spacing: 0) {
                    ForEach(Array(summary.displays.enumerated()), id: \.element.id) { index, display in
                        let rowColor = color(for: display.tone)
                        HStack(alignment: .top, spacing: 8) {
                            Image(systemName: "display")
                                .font(.system(size: 11, weight: .medium))
                                .foregroundStyle(rowColor)
                                .padding(.top, 2)
                                .frame(width: 16)
                                .accessibilityHidden(true)

                            VStack(alignment: .leading, spacing: 2) {
                                HStack(spacing: 6) {
                                    Text(display.name)
                                        .font(.system(size: 12, weight: .medium))
                                        .foregroundStyle(GlimTheme.ink)
                                        .lineLimit(1)
                                    if display.isSelected {
                                        statusPill(title: "Active", color: mint)
                                    }
                                    if hasDuplicateScreenNames {
                                        Text("ID \(display.id.prefix(8))")
                                            .font(.caption2.monospaced())
                                            .foregroundStyle(GlimTheme.muted)
                                    }
                                }
                                Text(display.summary)
                                    .font(.caption2)
                                    .foregroundStyle(GlimTheme.muted)
                                    .fixedSize(horizontal: false, vertical: true)
                            }

                            Spacer(minLength: 6)

                            statusPill(title: display.badge, color: rowColor)
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 6)

                        if index < summary.displays.count - 1 {
                            Divider().background(GlimTheme.divider).padding(.leading, 32)
                        }
                    }
                }
                .background(Color.white.opacity(0.025), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous).strokeBorder(GlimTheme.divider, lineWidth: 1))
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(Color.white.opacity(0.035), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(GlimTheme.stroke, lineWidth: 1))
    }

    private func volumeIcon(for tone: SmartKeyStatusPresentation.Tone) -> String {
        switch tone {
        case .ready: return "checkmark.circle.fill"
        case .warning: return "exclamationmark.triangle.fill"
        case .error: return "xmark.circle.fill"
        case .neutral: return "info.circle.fill"
        }
    }

    private func incrementTile(
        title: String,
        value: Int,
        range: ClosedRange<Int>,
        binding: Binding<Int>,
        accent: Color
    ) -> some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(GlimTheme.ink)
                Text("\(value)% per press")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(accent)
            }
            Spacer(minLength: 8)
            Stepper(title, value: binding, in: range)
                .labelsHidden()
                .controlSize(.small)
                .accessibilityLabel(title)
                .accessibilityValue("\(value) percent")
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.white.opacity(0.04), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(GlimTheme.stroke, lineWidth: 1))
    }

    // MARK: - Section 3: Linked Displays

    private var linkedDisplaysSection: some View {
        settingsCard(
            title: "Linked Displays",
            symbol: "link",
            accent: mint
        ) {
            VStack(alignment: .leading, spacing: 10) {
                Text("Use \(smart.displayString(for: "linkedDown")) / \(smart.displayString(for: "linkedUp")) to adjust all checked external displays together.")
                    .font(.caption)
                    .foregroundStyle(GlimTheme.muted)
                    .fixedSize(horizontal: false, vertical: true)

                if store.screens.isEmpty {
                    HStack(spacing: 8) {
                        Image(systemName: "display.trianglebadge.exclamationmark")
                            .foregroundStyle(GlimTheme.muted)
                        Text("No external displays connected right now.")
                            .font(.callout)
                            .foregroundStyle(GlimTheme.muted)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(11)
                    .background(Color.white.opacity(0.035), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(GlimTheme.stroke, lineWidth: 1))
                } else {
                    VStack(spacing: 0) {
                        ForEach(Array(store.screens.enumerated()), id: \.element.id) { index, monitor in
                            let isActive = monitor.id == store.id
                            let isLinked = smart.linkedIDs.contains(monitor.id)
                            HStack(spacing: 10) {
                                Image(systemName: "display")
                                    .font(.system(size: 13, weight: .medium))
                                    .foregroundStyle(isLinked ? mint : GlimTheme.muted)
                                    .frame(width: 20)
                                    .accessibilityHidden(true)

                                VStack(alignment: .leading, spacing: 1.5) {
                                    HStack(spacing: 6) {
                                        Text(monitor.name)
                                            .font(.system(size: 13, weight: .medium))
                                            .foregroundStyle(GlimTheme.ink)
                                            .lineLimit(1)
                                        if isActive {
                                            statusPill(title: "Active", color: mint)
                                        }
                                    }
                                    Text(hasDuplicateScreenNames ? "ID \(monitor.id.prefix(12))" : "External display")
                                        .font(.caption2.monospaced())
                                        .foregroundStyle(GlimTheme.muted)
                                }

                                Spacer(minLength: 8)

                                Toggle("Link \(monitor.name)", isOn: Binding(
                                    get: { smart.linkedIDs.contains(monitor.id) },
                                    set: { smart.setLinked(monitor.id, enabled: $0) }
                                ))
                                .toggleStyle(.switch)
                                .labelsHidden()
                                .controlSize(.small)
                                .accessibilityLabel("Link \(monitor.name)")
                            }
                            .padding(.horizontal, 12)
                            .padding(.vertical, 9)

                            if index < store.screens.count - 1 {
                                Divider().background(GlimTheme.divider).padding(.leading, 42)
                            }
                        }
                    }
                    .background(Color.white.opacity(0.035), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(GlimTheme.stroke, lineWidth: 1))
                }

                if !offlineLinkedIDs.isEmpty {
                    HStack(spacing: 8) {
                        Image(systemName: "moon.zzz")
                            .font(.caption)
                            .foregroundStyle(GlimTheme.muted)
                        Text("\(offlineLinkedIDs.count) disconnected linked display\(offlineLinkedIDs.count == 1 ? "" : "s") saved.")
                            .font(.caption)
                            .foregroundStyle(GlimTheme.muted)
                        Spacer(minLength: 8)
                        Button("Clear offline") {
                            smart.clearOfflineLinks(connectedIDs: Set(store.screens.map(\.id)))
                        }
                        .buttonStyle(GlimButtonStyle(.secondary))
                        .controlSize(.small)
                    }
                }
            }
        }
    }

    // MARK: - Section 4: HUD Controls

    private func hudSection(compact: Bool) -> some View {
        settingsCard(
            title: "On-Screen HUD",
            symbol: "rectangle.on.rectangle.angled",
            accent: gold
        ) {
            VStack(alignment: .leading, spacing: 12) {
                settingToggleRow(
                    title: "Show HUD overlay",
                    subtitle: "Display a compact level indicator when adjusting brightness or volume with smart keys.",
                    symbol: "gauge.with.dots.needle.33percent",
                    accent: gold,
                    isOn: $smart.hudEnabled
                )

                Group {
                    Divider().background(GlimTheme.divider)

                    VStack(alignment: .leading, spacing: 6) {
                        Text("Position")
                            .font(.system(size: 12.5, weight: .medium))
                            .foregroundStyle(GlimTheme.ink)
                        Picker("HUD position", selection: $smart.hudPosition) {
                            Text("Top").tag("top")
                            Text("Center").tag("center")
                            Text("Bottom").tag("bottom")
                        }
                        .pickerStyle(.segmented)
                        .labelsHidden()
                        .accessibilityLabel("HUD position")
                    }

                    let layout = compact
                        ? AnyLayout(VStackLayout(alignment: .leading, spacing: 12))
                        : AnyLayout(HStackLayout(spacing: 14))

                    layout {
                        sliderTile(
                            title: "Duration",
                            valueText: String(format: "%.1fs", smart.hudDuration),
                            value: $smart.hudDuration,
                            range: 0.5...4.0,
                            step: 0.1,
                            tint: gold
                        )
                        sliderTile(
                            title: "Scale",
                            valueText: "\(Int((smart.hudScale * 100).rounded()))%",
                            value: $smart.hudScale,
                            range: 0.75...1.5,
                            step: 0.05,
                            tint: sky
                        )
                    }

                    // Inline visual preview
                    HStack {
                        Spacer()
                        HStack(spacing: 8) {
                            Image(systemName: "sun.max.fill")
                                .font(.system(size: 12 * smart.hudScale, weight: .semibold))
                                .foregroundStyle(coral)
                            Capsule()
                                .fill(Color.white.opacity(0.16))
                                .frame(width: 68 * smart.hudScale, height: 5 * smart.hudScale)
                                .overlay(alignment: .leading) {
                                    Capsule()
                                        .fill(LinearGradient(colors: [GlimTheme.glint, coral], startPoint: .leading, endPoint: .trailing))
                                        .frame(width: 46 * smart.hudScale, height: 5 * smart.hudScale)
                                }
                            Text("68%")
                                .font(.system(size: 11 * smart.hudScale, weight: .semibold).monospacedDigit())
                                .foregroundStyle(GlimTheme.ink)
                        }
                        .padding(.horizontal, 12 * smart.hudScale)
                        .padding(.vertical, 7 * smart.hudScale)
                        .background(GlimTheme.obsidian.opacity(0.82), in: Capsule(style: .continuous))
                        .overlay(Capsule(style: .continuous).strokeBorder(coral.opacity(0.28), lineWidth: 1))
                        .accessibilityLabel("HUD preview at \(Int((smart.hudScale * 100).rounded())) percent scale, \(smart.hudPosition) position")
                        Spacer()
                    }
                    .padding(.top, 2)
                }
                .opacity(smart.hudEnabled ? 1 : 0.42)
                .disabled(!smart.hudEnabled)
            }
        }
    }

    private func sliderTile(
        title: String,
        valueText: String,
        value: Binding<Double>,
        range: ClosedRange<Double>,
        step: Double,
        tint: Color
    ) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(title)
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(GlimTheme.ink)
                Spacer()
                Text(valueText)
                    .font(.system(size: 12, weight: .semibold).monospacedDigit())
                    .foregroundStyle(tint)
            }
            Slider(value: value, in: range, step: step)
                .tint(tint)
                .accessibilityLabel(title)
                .accessibilityValue(valueText)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.white.opacity(0.04), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(GlimTheme.stroke, lineWidth: 1))
    }

    // MARK: - Section 5: Shortcuts

    private func shortcutsSection(compact: Bool) -> some View {
        settingsCard(
            title: "Keyboard Shortcuts",
            symbol: "command",
            accent: coral,
            trailing: {
                Button("Reset all") {
                    confirmResetAll = true
                }
                .buttonStyle(GlimButtonStyle(.secondary))
                .controlSize(.small)
                .disabled(!hasCustomBindings && shortcutErrors.isEmpty)
            }
        ) {
            VStack(alignment: .leading, spacing: 14) {
                Text("Combine modifiers and keys freely. Duplicates and unmodified printable keys are blocked automatically. Favourite shortcuts follow slot position when reordered.")
                    .font(.caption)
                    .foregroundStyle(GlimTheme.muted)
                    .fixedSize(horizontal: false, vertical: true)

                ForEach(SmartKeyCatalog.groupOrder, id: \.self) { group in
                    let specs = SmartKeyCatalog.actions.filter { $0.group == group }
                    VStack(alignment: .leading, spacing: 6) {
                        Text(group.uppercased())
                            .font(.system(size: 10, weight: .semibold))
                            .tracking(0.9)
                            .foregroundStyle(GlimTheme.muted)
                            .padding(.horizontal, 4)

                        VStack(spacing: 0) {
                            ForEach(Array(specs.enumerated()), id: \.element.id) { index, spec in
                                shortcutRow(spec, compact: compact)
                                if index < specs.count - 1 {
                                    Divider().background(GlimTheme.divider).padding(.leading, 12)
                                }
                            }
                        }
                        .background(Color.white.opacity(0.032), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(GlimTheme.stroke, lineWidth: 1))
                    }
                }
            }
        }
    }

    private func shortcutRow(_ spec: SmartKeyCatalog.ActionSpec, compact: Bool) -> some View {
        let current = smart.binding(for: spec.key)
        let isDefault = smart.isDefaultBinding(for: spec.key)
        let error = shortcutErrors[spec.key]
        let assignedProfileName: String? = spec.favouriteSlot.flatMap { slot in
            let idx = slot - 1
            return store.profiles.indices.contains(idx) ? store.profiles[idx].name : nil
        }

        let controls = HStack(spacing: 6) {
            modifierPill("⌃", flag: controlKey, spoken: "Control", binding: current, actionKey: spec.key)
            modifierPill("⌥", flag: optionKey, spoken: "Option", binding: current, actionKey: spec.key)
            modifierPill("⇧", flag: shiftKey, spoken: "Shift", binding: current, actionKey: spec.key)
            modifierPill("⌘", flag: cmdKey, spoken: "Command", binding: current, actionKey: spec.key)

            GlimOptionMenu(
                title: SmartKeyCatalog.keyLabel(for: current.keyCode),
                options: SmartKeyCatalog.keys.map { option in
                    GlimMenuOption(
                        id: option.keyCode,
                        title: option.label,
                        subtitle: option.category
                    )
                },
                selected: current.keyCode,
                heading: "\(spec.title) key",
                accessibilityLabel: "Key for \(spec.title)",
                accessibilityHint: "Choose trigger key",
                popoverMinWidth: 196,
                select: { newKeyCode in
                    let candidate = SmartBinding(keyCode: newKeyCode, modifiers: current.modifiers)
                    applyShortcut(candidate, for: spec.key)
                }
            )
            .frame(minWidth: 74)

            Button {
                if let err = smart.resetBinding(for: spec.key) {
                    shortcutErrors[spec.key] = err
                } else {
                    shortcutErrors.removeValue(forKey: spec.key)
                }
            } label: {
                Image(systemName: "arrow.counterclockwise")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(isDefault ? GlimTheme.muted.opacity(0.28) : GlimTheme.muted)
                    .frame(width: 24, height: 24)
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .disabled(isDefault && error == nil)
            .help("Reset \(spec.title) to default")
            .accessibilityLabel("Reset \(spec.title) to default")
        }

        return VStack(alignment: .leading, spacing: 6) {
            if compact {
                HStack(spacing: 8) {
                    Image(systemName: spec.symbol)
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(accentForGroup(spec.group))
                        .frame(width: 18)
                        .accessibilityHidden(true)

                    VStack(alignment: .leading, spacing: 1) {
                        HStack(spacing: 6) {
                            Text(spec.title)
                                .font(.system(size: 12.5, weight: .medium))
                                .foregroundStyle(GlimTheme.ink)
                                .lineLimit(1)
                            if let assignedProfileName {
                                Text("· \(assignedProfileName)")
                                    .font(.caption)
                                    .foregroundStyle(GlimTheme.muted)
                                    .lineLimit(1)
                            }
                        }
                    }

                    Spacer(minLength: 4)
                    ShortcutBadge(label: current.displayString)
                }
                controls
            } else {
                HStack(spacing: 10) {
                    Image(systemName: spec.symbol)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(accentForGroup(spec.group))
                        .frame(width: 18)
                        .accessibilityHidden(true)

                    VStack(alignment: .leading, spacing: 1.5) {
                        HStack(spacing: 6) {
                            Text(spec.title)
                                .font(.system(size: 12.5, weight: .medium))
                                .foregroundStyle(GlimTheme.ink)
                                .lineLimit(1)
                            if let assignedProfileName {
                                Text("· \(assignedProfileName)")
                                    .font(.caption)
                                    .foregroundStyle(GlimTheme.muted)
                                    .lineLimit(1)
                            }
                        }
                        Text(current.displayString)
                            .font(.system(size: 10.5, weight: .semibold).monospacedDigit())
                            .foregroundStyle(GlimTheme.muted)
                    }

                    Spacer(minLength: 8)
                    controls
                }
            }

            if let error {
                HStack(spacing: 6) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.system(size: 10.5))
                        .foregroundStyle(coral)
                    Text(error)
                        .font(.caption)
                        .foregroundStyle(coral)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.leading, compact ? 0 : 28)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
    }

    private func modifierPill(
        _ glyph: String,
        flag: Int,
        spoken: String,
        binding: SmartBinding,
        actionKey: String
    ) -> some View {
        let active = (binding.modifiers & UInt32(flag)) != 0
        return Button {
            applyShortcut(binding.toggling(flag), for: actionKey)
        } label: {
            Text(glyph)
                .font(.system(size: 12, weight: active ? .bold : .medium))
                .foregroundStyle(active ? .white : GlimTheme.muted)
                .frame(width: 26, height: 28)
                .background(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(active ? coral.opacity(0.28) : Color.white.opacity(0.05))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .strokeBorder(active ? coral.opacity(0.65) : GlimTheme.stroke, lineWidth: 1)
                )
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(spoken) modifier for \(SmartKeyCatalog.actionTitle(for: actionKey))")
        .accessibilityValue(active ? "On" : "Off")
        .accessibilityAddTraits(active ? [.isButton, .isSelected] : .isButton)
    }

    // MARK: - Section 6: How Glim Works

    private var howItWorksSection: some View {
        settingsCard(
            title: "How Glim Works",
            symbol: "info.circle",
            accent: sky
        ) {
            VStack(alignment: .leading, spacing: 10) {
                infoRow(
                    symbol: "viewfinder",
                    accent: coral,
                    title: "Manual scans",
                    detail: "Glim does not poll your monitor in the background. Press Scan after connecting a display or changing settings with its physical buttons."
                )
                Divider().background(GlimTheme.divider)
                infoRow(
                    symbol: "laptopcomputer",
                    accent: mint,
                    title: "Built-in display passthrough",
                    detail: "Keys targeting your Mac’s built-in display pass straight through to macOS natively. Smart keys only adjust external displays controlled by Glim."
                )
                Divider().background(GlimTheme.divider)
                infoRow(
                    symbol: "sun.min.fill",
                    accent: gold,
                    title: "Software dimming via dashboard",
                    detail: "If a display lacks DDC/CI brightness support—or you want dimmer output than hardware allows—toggle Software dimming on the main dashboard."
                )
            }
        }
    }

    private func infoRow(symbol: String, accent: Color, title: String, detail: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: symbol)
                .font(.system(size: 12.5, weight: .semibold))
                .foregroundStyle(accent)
                .frame(width: 20, height: 20)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(GlimTheme.ink)
                Text(detail)
                    .font(.caption)
                    .foregroundStyle(GlimTheme.muted)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    // MARK: - Shared Card Builders

    private func settingsCard<Content: View, Trailing: View>(
        title: String,
        symbol: String,
        accent: Color,
        @ViewBuilder trailing: () -> Trailing = { EmptyView() },
        @ViewBuilder content: () -> Content
    ) -> some View {
        let shape = RoundedRectangle(cornerRadius: 12, style: .continuous)
        return VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 9) {
                ZStack {
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(accent.opacity(0.15))
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .strokeBorder(accent.opacity(0.28), lineWidth: 1)
                    Image(systemName: symbol)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(accent)
                }
                .frame(width: 24, height: 24)
                .accessibilityHidden(true)

                Text(title)
                    .font(.system(size: 14.5, weight: .semibold))
                    .foregroundStyle(GlimTheme.ink)

                Spacer(minLength: 8)
                trailing()
            }
            content()
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(GlimTheme.surface, in: shape)
        .overlay(shape.strokeBorder(GlimTheme.stroke, lineWidth: 1))
    }

    private func settingToggleRow(
        title: String,
        subtitle: String,
        symbol: String,
        accent: Color,
        isOn: Binding<Bool>
    ) -> some View {
        HStack(spacing: 12) {
            Image(systemName: symbol)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(accent)
                .frame(width: 20)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(GlimTheme.ink)
                Text(subtitle)
                    .font(.caption)
                    .foregroundStyle(GlimTheme.muted)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 8)
            Toggle(title, isOn: isOn)
                .toggleStyle(.switch)
                .labelsHidden()
                .controlSize(.small)
                .accessibilityLabel(title)
        }
    }

    private func statusPill(title: String, color: Color) -> some View {
        Text(title)
            .font(.system(size: 10.5, weight: .semibold))
            .foregroundStyle(color)
            .padding(.horizontal, 7)
            .padding(.vertical, 2)
            .background(color.opacity(0.14), in: Capsule(style: .continuous))
            .overlay(Capsule(style: .continuous).strokeBorder(color.opacity(0.30), lineWidth: 1))
            .fixedSize()
    }

    private func accentForGroup(_ group: String) -> Color {
        switch group {
        case "Brightness": return gold
        case "Audio": return mint
        case "Dashboard": return coral
        default: return sky
        }
    }

    // MARK: - Actions

    private func applyShortcut(_ candidate: SmartBinding, for actionKey: String) {
        if let err = smart.setBinding(candidate, for: actionKey) {
            shortcutErrors[actionKey] = err
        } else {
            shortcutErrors.removeValue(forKey: actionKey)
        }
    }

    private func refreshSystemStatus() {
        lastSavedNote = ""
        accessibility.refreshNow()
        loginStatus = SMAppService.mainApp.status
    }

    private func requestAccessibilityPrompt() {
        lastSavedNote = ""
        accessibility.requestPrompt()
    }

    private func revealGlimApp() {
        NSWorkspace.shared.activateFileViewerSelecting([Bundle.main.bundleURL])
    }

    private func openAccessibilitySettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }

    private func setLaunchAtLogin(_ enabled: Bool) {
        loginError = nil
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
            loginStatus = SMAppService.mainApp.status
        } catch {
            loginStatus = SMAppService.mainApp.status
            loginError = "Could not update login item: \(error.localizedDescription)"
        }
    }
}
