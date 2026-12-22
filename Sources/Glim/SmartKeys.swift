import Cocoa
import Carbon
import ApplicationServices
import IOKit.hidsystem

extension Notification.Name {
    static let glimSmartSettingsChanged = Notification.Name("GlimSmartSettingsChanged")
    static let glimSmartKeyRefreshRequested = Notification.Name("GlimSmartKeyRefreshRequested")
    static let glimSmartKeyStatusChanged = Notification.Name("GlimSmartKeyStatusChanged")
}

enum SmartKeyStatus {
    static let defaultsKey = "smartKeyStatus"
    static let statusUserInfoKey = "status"
    static let trustedUserInfoKey = "trusted"
    static let off = "Off"
    static let accessibilityRequired = "Accessibility permission required"
    static let pausedSleep = "Paused (sleep)"
    static let pausedBySystem = "Paused (disabled by system)"
    static let tapUnavailable = "Event tap unavailable"
    static let active = "Active"
}

enum SmartKeyStatusPresentation {
    enum Tone: Equatable {
        case ready
        case warning
        case error
        case neutral
    }

    static func isReady(isTrusted: Bool, listenerStatus: String) -> Bool {
        isTrusted && listenerStatus == SmartKeyStatus.active
    }

    static func tone(isTrusted: Bool, listenerStatus: String) -> Tone {
        if !isTrusted { return .warning }
        switch listenerStatus {
        case SmartKeyStatus.active:
            return .ready
        case SmartKeyStatus.tapUnavailable:
            return .error
        case SmartKeyStatus.pausedSleep, SmartKeyStatus.pausedBySystem, SmartKeyStatus.accessibilityRequired:
            return .warning
        default:
            return .neutral
        }
    }

    static func footerSummary(
        isTrusted: Bool,
        listenerStatus: String,
        shortcutErrorCount: Int = 0,
        lastSavedNote: String = ""
    ) -> (message: String, tone: Tone) {
        if shortcutErrorCount > 0 {
            let suffix = shortcutErrorCount == 1 ? "" : "s"
            return ("\(shortcutErrorCount) shortcut conflict\(suffix) prevented", .warning)
        }
        if !lastSavedNote.isEmpty {
            return (lastSavedNote, tone(isTrusted: isTrusted, listenerStatus: listenerStatus))
        }
        if !isTrusted {
            return ("Accessibility permission optional for global smart keys", .warning)
        }
        switch listenerStatus {
        case SmartKeyStatus.active:
            return ("Smart key listener active", .ready)
        case SmartKeyStatus.off:
            return ("Smart keys turned off", .neutral)
        case SmartKeyStatus.pausedSleep:
            return ("Smart key listener paused (sleep)", .warning)
        case SmartKeyStatus.pausedBySystem:
            return ("Smart key listener paused by system", .warning)
        case SmartKeyStatus.tapUnavailable:
            return ("Smart key listener unavailable", .error)
        case SmartKeyStatus.accessibilityRequired:
            return ("Accessibility permission required", .warning)
        default:
            return ("Smart key listener status unknown", .neutral)
        }
    }

    static func permissionDetail(isTrusted: Bool, listenerStatus: String) -> String {
        guard isTrusted else {
            return "Needed only for intercepting smart F-keys globally. Glim never prompts on launch."
        }
        switch listenerStatus {
        case SmartKeyStatus.active:
            return "Smart brightness and volume keys are listening for external displays."
        case SmartKeyStatus.off:
            return "Permission granted. Turn on smart brightness or volume keys below to listen."
        case SmartKeyStatus.tapUnavailable:
            return "Permission granted, but macOS could not start the event tap. Try Refresh or relaunch."
        case SmartKeyStatus.pausedBySystem:
            return "Permission granted, but macOS paused the event tap. Click Refresh to re-enable."
        case SmartKeyStatus.pausedSleep:
            return "Permission granted. Listener is paused while the Mac sleeps."
        case SmartKeyStatus.accessibilityRequired:
            return "Permission is being rechecked. Click Refresh if smart keys do not respond."
        default:
            return "Permission granted. Checking smart key listener status…"
        }
    }
}

enum SmartVolumeSupport {
    enum ControlState: Equatable {
        case available
        case unconfirmedBinary
        case advertisedNoReply
        case unsupported
    }

    enum DisplayState: Equatable {
        case notScanned
        case supported
        case partial
        case unsupported
    }

    struct DisplayInput {
        let id: String
        let name: String
        let cache: DisplayCache
        let mappings: [Int: Mapping]
    }

    struct DisplayDiagnostic: Equatable, Identifiable {
        let id: String
        let name: String
        let isSelected: Bool
        let state: DisplayState
        let volumeState: ControlState
        let muteState: ControlState
        let badge: String
        let summary: String
        let tone: SmartKeyStatusPresentation.Tone
    }

    struct Summary: Equatable {
        let headline: String
        let tone: SmartKeyStatusPresentation.Tone
        let displays: [DisplayDiagnostic]
        let needsScanAction: Bool
    }

    static func hasScan(cache: DisplayCache) -> Bool {
        cache.lastScan != nil || !cache.readings.isEmpty || !cache.capabilities.isEmpty
    }

    static func volumeState(cache: DisplayCache) -> ControlState {
        if SmartTargetResolver.continuousReading(code: 0x62, cache: cache) != nil {
            return .available
        }
        if cache.readings[0x62] == nil && (cache.silent.contains(0x62) || cache.capabilities[0x62] != nil) {
            return .advertisedNoReply
        }
        return .unsupported
    }

    static func muteState(cache: DisplayCache, mapping: Mapping?) -> ControlState {
        if SmartTargetResolver.muteCapability(cache: cache, mapping: mapping) != nil {
            return .available
        }
        if let reading = cache.readings[0x8D] {
            let encoding = cache.muteEncoding ?? Hardware.muteEncoding(
                for: reading,
                advertised: cache.capabilities[0x8D],
                stored: nil
            )
            if case .binary(mutedValue: nil) = encoding, (0...1).contains(reading.value) {
                return .unconfirmedBinary
            }
            return .unsupported
        }
        if cache.silent.contains(0x8D) || cache.capabilities[0x8D] != nil {
            return .advertisedNoReply
        }
        return .unsupported
    }

    static func diagnose(_ input: DisplayInput, isSelected: Bool) -> DisplayDiagnostic {
        guard hasScan(cache: input.cache) else {
            return DisplayDiagnostic(
                id: input.id,
                name: input.name,
                isSelected: isSelected,
                state: .notScanned,
                volumeState: .unsupported,
                muteState: .unsupported,
                badge: "Not scanned",
                summary: "Run Scan to check DDC/CI volume (0x62) and mute (0x8D). Keys pass through until scanned.",
                tone: .warning
            )
        }

        let volume = volumeState(cache: input.cache)
        let mute = muteState(cache: input.cache, mapping: input.mappings[0x8D])

        if volume == .available && mute == .available {
            return DisplayDiagnostic(
                id: input.id,
                name: input.name,
                isSelected: isSelected,
                state: .supported,
                volumeState: volume,
                muteState: mute,
                badge: "Ready",
                summary: "Volume (0x62) and mute (0x8D) available.",
                tone: .ready
            )
        }

        if volume == .available {
            let detail: String
            switch mute {
            case .unconfirmedBinary:
                detail = "Volume (0x62) ready · Mute (0x8D) uses 0/1; confirm in Hardware settings or it passes through."
            case .advertisedNoReply:
                detail = "Volume (0x62) ready · Mute (0x8D) advertised with no reply; mute passes through."
            case .unsupported, .available:
                detail = "Volume (0x62) ready · No mute (0x8D); mute passes through."
            }
            return DisplayDiagnostic(
                id: input.id,
                name: input.name,
                isSelected: isSelected,
                state: .partial,
                volumeState: volume,
                muteState: mute,
                badge: "Volume only",
                summary: detail,
                tone: .warning
            )
        }

        if mute == .available {
            let detail: String
            switch volume {
            case .advertisedNoReply:
                detail = "Mute (0x8D) ready · Volume (0x62) advertised with no reply; volume passes through."
            case .unsupported, .unconfirmedBinary, .available:
                detail = "Mute (0x8D) ready · No volume (0x62); volume passes through."
            }
            return DisplayDiagnostic(
                id: input.id,
                name: input.name,
                isSelected: isSelected,
                state: .partial,
                volumeState: volume,
                muteState: mute,
                badge: "Mute only",
                summary: detail,
                tone: .warning
            )
        }

        let detail: String
        switch (volume, mute) {
        case (.advertisedNoReply, .unconfirmedBinary):
            detail = "Volume (0x62) had no reply · Mute (0x8D) uses 0/1; confirm in Hardware settings. Keys pass through."
        case (_, .unconfirmedBinary):
            detail = "No volume (0x62) · Mute (0x8D) uses 0/1; confirm in Hardware settings. Keys pass through."
        case (.advertisedNoReply, .advertisedNoReply):
            detail = "Volume (0x62) and mute (0x8D) advertised with no reply; keys pass through to macOS."
        case (.advertisedNoReply, _):
            detail = "Volume (0x62) had no reply and no mute (0x8D); keys pass through to macOS."
        case (_, .advertisedNoReply):
            detail = "No volume (0x62) and mute (0x8D) had no reply; keys pass through to macOS."
        default:
            detail = "No DDC/CI volume (0x62) or mute (0x8D) reported (some monitors are line-out only). Keys pass through to macOS."
        }
        let needsAttention = volume == .advertisedNoReply
            || mute == .advertisedNoReply
            || mute == .unconfirmedBinary
        return DisplayDiagnostic(
            id: input.id,
            name: input.name,
            isSelected: isSelected,
            state: .unsupported,
            volumeState: volume,
            muteState: mute,
            badge: "Pass-through",
            summary: detail,
            tone: needsAttention ? .warning : .neutral
        )
    }

    static func evaluate(
        displays: [DisplayInput],
        selectedID: String,
        cursorEnabled: Bool
    ) -> Summary {
        let diagnostics = displays.map { diagnose($0, isSelected: $0.id == selectedID && !selectedID.isEmpty) }
        guard !diagnostics.isEmpty else {
            return Summary(
                headline: "No external displays connected. Volume keys pass through to macOS.",
                tone: .neutral,
                displays: [],
                needsScanAction: false
            )
        }

        let selected = diagnostics.first { $0.isSelected }
        let hasReadyOther = diagnostics.contains { !$0.isSelected && ($0.state == .supported || $0.state == .partial) }
        let hasAnySupported = diagnostics.contains { $0.state == .supported || $0.state == .partial }
        let hasUnscanned = diagnostics.contains { $0.state == .notScanned }
        let allSupported = diagnostics.allSatisfy { $0.state == .supported }
        let anyWarning = diagnostics.contains { $0.tone == .warning }

        let selectedNeedsScan: Bool = {
            guard let selected else { return false }
            return selected.state == .notScanned
                || selected.state == .unsupported
                || selected.volumeState == .advertisedNoReply
                || selected.muteState == .advertisedNoReply
        }()

        if cursorEnabled {
            if allSupported {
                return Summary(
                    headline: "All connected external displays support DDC/CI volume and mute.",
                    tone: .ready,
                    displays: diagnostics,
                    needsScanAction: false
                )
            }
            if hasAnySupported {
                let targetNote: String
                if let selected, selected.state == .unsupported {
                    targetNote = " \(selected.name) currently passes volume keys through to macOS."
                } else if let selected, selected.state == .notScanned {
                    targetNote = " \(selected.name) has not been scanned yet and passes keys through until scanned."
                } else if let selected, selected.state == .partial {
                    targetNote = " \(selected.name) has partial DDC/CI audio support."
                } else {
                    targetNote = " Unsupported displays pass keys through to macOS."
                }
                return Summary(
                    headline: "Following pointer:\(targetNote) Move the pointer to a ready display to adjust monitor audio.",
                    tone: .warning,
                    displays: diagnostics,
                    needsScanAction: selectedNeedsScan
                )
            }
            if hasUnscanned {
                return Summary(
                    headline: "Run Scan to check DDC/CI volume (0x62) and mute (0x8D) on connected displays.",
                    tone: .warning,
                    displays: diagnostics,
                    needsScanAction: selectedNeedsScan
                )
            }
            return Summary(
                headline: "No connected external display exposes DDC/CI volume or mute; keys pass through to macOS.",
                tone: anyWarning ? .warning : .neutral,
                displays: diagnostics,
                needsScanAction: selectedNeedsScan
            )
        }

        guard let selected else {
            return Summary(
                headline: "Select an external display to route smart volume keys, or keys pass through to macOS.",
                tone: .warning,
                displays: diagnostics,
                needsScanAction: false
            )
        }

        switch selected.state {
        case .supported:
            return Summary(
                headline: "Selected display \(selected.name) is ready for smart volume and mute keys.",
                tone: .ready,
                displays: diagnostics,
                needsScanAction: false
            )
        case .partial:
            return Summary(
                headline: "Selected display \(selected.name) has partial DDC/CI audio support.",
                tone: .warning,
                displays: diagnostics,
                needsScanAction: selectedNeedsScan
            )
        case .notScanned:
            return Summary(
                headline: "Selected display \(selected.name) has not been scanned yet. Scan to check 0x62/0x8D.",
                tone: .warning,
                displays: diagnostics,
                needsScanAction: true
            )
        case .unsupported:
            let suffix = hasReadyOther
                ? " Select a ready display or enable Follow cursor display."
                : " Keys pass through to macOS."
            return Summary(
                headline: "Selected display \(selected.name) has no DDC/CI volume or mute." + suffix,
                tone: (hasReadyOther || selected.tone == .warning) ? .warning : .neutral,
                displays: diagnostics,
                needsScanAction: selectedNeedsScan
            )
        }
    }
}

struct SmartAccessibilityWatchPolicy: Equatable {
    static let defaultPollInterval: TimeInterval = 1.0
    static let defaultPostGrantDuration: TimeInterval = 60.0

    let pollInterval: TimeInterval
    let postGrantDuration: TimeInterval
    private(set) var settingsVisible = false
    private(set) var lastKnownTrusted: Bool?
    private(set) var postGrantDeadline: Date?

    init(
        pollInterval: TimeInterval = Self.defaultPollInterval,
        postGrantDuration: TimeInterval = Self.defaultPostGrantDuration
    ) {
        self.pollInterval = max(0.25, pollInterval)
        self.postGrantDuration = max(0, postGrantDuration)
    }

    var shouldRunTimer: Bool {
        settingsVisible || postGrantDeadline != nil
    }

    var isWaitingAfterPrompt: Bool {
        postGrantDeadline != nil
    }

    mutating func setSettingsVisible(_ visible: Bool, now: Date) -> Bool {
        settingsVisible = visible
        if !visible, let deadline = postGrantDeadline, now >= deadline {
            postGrantDeadline = nil
        }
        return shouldRunTimer
    }

    /// Call after an explicit Grant Access prompt call returns asynchronously.
    /// Returns true if trust changed (or became true from unknown) and refresh should run now.
    mutating func recordPromptResult(trusted: Bool, now: Date) -> Bool {
        let changed = (lastKnownTrusted != trusted) && (trusted || lastKnownTrusted != nil)
        lastKnownTrusted = trusted
        if trusted {
            postGrantDeadline = nil
        } else {
            postGrantDeadline = now.addingTimeInterval(postGrantDuration)
        }
        return changed
    }

    struct CheckOutcome: Equatable {
        let trustChanged: Bool
        let keepTimerRunning: Bool
    }

    /// Evaluates a non-prompting trust check at `now`.
    /// Never requests a tap refresh when trust is unchanged.
    mutating func evaluateCheck(trusted: Bool, now: Date) -> CheckOutcome {
        let previous = lastKnownTrusted
        let changed = previous != nil && previous != trusted
        lastKnownTrusted = trusted

        if trusted {
            postGrantDeadline = nil
        } else if let deadline = postGrantDeadline, now >= deadline {
            postGrantDeadline = nil
        }

        return CheckOutcome(trustChanged: changed, keepTimerRunning: shouldRunTimer)
    }

    mutating func syncObservedTrust(_ trusted: Bool) {
        lastKnownTrusted = trusted
        if trusted {
            postGrantDeadline = nil
        }
    }

    mutating func stop() {
        settingsVisible = false
        postGrantDeadline = nil
    }
}

enum SmartKeyAction {
    static let brightnessDown = "brightnessDown"
    static let brightnessUp = "brightnessUp"
    static let fineDown = "fineDown"
    static let fineUp = "fineUp"
    static let linkedDown = "linkedDown"
    static let linkedUp = "linkedUp"
    static let mute = "mute"
    static let volumeDown = "volumeDown"
    static let volumeUp = "volumeUp"
    static let dashboard = "dashboard"

    static func favourite(_ slot: Int) -> String { "favourite\(slot)" }

    static let brightnessActions: [String] = [
        brightnessDown, brightnessUp, fineDown, fineUp, linkedDown, linkedUp
    ]
    static let volumeActions: [String] = [
        mute, volumeDown, volumeUp
    ]
    static let tapActions: [String] = brightnessActions + volumeActions
    static let favouriteActions: [String] = (1...9).map { favourite($0) }
}

struct SmartKeyChord: Hashable {
    let keyCode: UInt16
    let modifiers: UInt32
}

enum SmartKeySource: Hashable {
    case media(Int32)
    case key(UInt16)
}

enum SmartKeyPhase: Equatable {
    case down(isRepeat: Bool)
    case up
}

struct DecodedSmartKeyEvent: Equatable {
    let source: SmartKeySource
    let keyCode: UInt16
    let modifiers: UInt32
    let phase: SmartKeyPhase
}

enum SmartKeyDecision: Equatable {
    case passThrough
    case suppress
}

enum SmartKeyDecoder {
    static let systemDefinedEventType: UInt32 = UInt32(NX_SYSDEFINED)
    static let auxControlButtonsSubtype: Int16 = Int16(NX_SUBTYPE_AUX_CONTROL_BUTTONS)
    static let nxKeyDown: Int = Int(NX_KEYDOWN)
    static let nxKeyUp: Int = Int(NX_KEYUP)

    static let relevantCarbonModifiers: UInt32 =
        UInt32(cmdKey | optionKey | controlKey | shiftKey)

    static func carbonModifiers(from flags: CGEventFlags) -> UInt32 {
        var result: UInt32 = 0
        if flags.contains(.maskCommand) { result |= UInt32(cmdKey) }
        if flags.contains(.maskAlternate) { result |= UInt32(optionKey) }
        if flags.contains(.maskControl) { result |= UInt32(controlKey) }
        if flags.contains(.maskShift) { result |= UInt32(shiftKey) }
        return result
    }

    static func virtualKeyCode(forMediaKey nxKeyType: Int32) -> UInt16? {
        switch nxKeyType {
        case Int32(NX_KEYTYPE_BRIGHTNESS_DOWN): return UInt16(kVK_F1)
        case Int32(NX_KEYTYPE_BRIGHTNESS_UP):   return UInt16(kVK_F2)
        case Int32(NX_KEYTYPE_MUTE):            return UInt16(kVK_F10)
        case Int32(NX_KEYTYPE_SOUND_DOWN):      return UInt16(kVK_F11)
        case Int32(NX_KEYTYPE_SOUND_UP):        return UInt16(kVK_F12)
        default:                                return nil
        }
    }

    static func decodeSystemDefined(subtype: Int16, data1: Int, flags: CGEventFlags) -> DecodedSmartKeyEvent? {
        guard subtype == auxControlButtonsSubtype else { return nil }
        let raw = UInt64(bitPattern: Int64(data1))
        let nxKeyType = Int32((raw & 0xFFFF0000) >> 16)
        let keyFlags = Int(raw & 0x0000FFFF)
        let keyState = (keyFlags & 0xFF00) >> 8
        let isRepeat = (keyFlags & 0x01) != 0

        guard let virtualKey = virtualKeyCode(forMediaKey: nxKeyType) else { return nil }
        let phase: SmartKeyPhase
        switch keyState {
        case nxKeyDown: phase = .down(isRepeat: isRepeat)
        case nxKeyUp:   phase = .up
        default:        return nil
        }

        return DecodedSmartKeyEvent(
            source: .media(nxKeyType),
            keyCode: virtualKey,
            modifiers: carbonModifiers(from: flags),
            phase: phase
        )
    }

    static func decodeKeyEvent(isDown: Bool, isRepeat: Bool, rawKeyCode: Int64, flags: CGEventFlags) -> DecodedSmartKeyEvent? {
        guard rawKeyCode >= 0, rawKeyCode <= Int64(UInt16.max) else { return nil }
        let keyCode = UInt16(rawKeyCode)
        return DecodedSmartKeyEvent(
            source: .key(keyCode),
            keyCode: keyCode,
            modifiers: carbonModifiers(from: flags),
            phase: isDown ? .down(isRepeat: isRepeat) : .up
        )
    }

    static func decode(type: CGEventType, event: CGEvent) -> DecodedSmartKeyEvent? {
        switch type {
        case .keyDown:
            return decodeKeyEvent(
                isDown: true,
                isRepeat: event.getIntegerValueField(.keyboardEventAutorepeat) != 0,
                rawKeyCode: event.getIntegerValueField(.keyboardEventKeycode),
                flags: event.flags
            )
        case .keyUp:
            return decodeKeyEvent(
                isDown: false,
                isRepeat: false,
                rawKeyCode: event.getIntegerValueField(.keyboardEventKeycode),
                flags: event.flags
            )
        default:
            guard type.rawValue == systemDefinedEventType else { return nil }
            let flags = event.flags
            return autoreleasepool {
                guard let nsEvent = NSEvent(cgEvent: event),
                      nsEvent.type == .systemDefined else { return nil }
                return decodeSystemDefined(
                    subtype: nsEvent.subtype.rawValue,
                    data1: nsEvent.data1,
                    flags: flags
                )
            }
        }
    }
}

enum SmartKeyFormatter {
    private static let keyNames: [UInt16: String] = [
        UInt16(kVK_Space): "Space",
        UInt16(kVK_Return): "Return",
        UInt16(kVK_Tab): "Tab",
        UInt16(kVK_Escape): "Esc",
        UInt16(kVK_Delete): "Delete",
        UInt16(kVK_ForwardDelete): "FwdDelete",
        UInt16(kVK_LeftArrow): "←",
        UInt16(kVK_RightArrow): "→",
        UInt16(kVK_UpArrow): "↑",
        UInt16(kVK_DownArrow): "↓",
        UInt16(kVK_ANSI_0): "0", UInt16(kVK_ANSI_1): "1", UInt16(kVK_ANSI_2): "2",
        UInt16(kVK_ANSI_3): "3", UInt16(kVK_ANSI_4): "4", UInt16(kVK_ANSI_5): "5",
        UInt16(kVK_ANSI_6): "6", UInt16(kVK_ANSI_7): "7", UInt16(kVK_ANSI_8): "8",
        UInt16(kVK_ANSI_9): "9",
        UInt16(kVK_ANSI_A): "A", UInt16(kVK_ANSI_B): "B", UInt16(kVK_ANSI_C): "C",
        UInt16(kVK_ANSI_D): "D", UInt16(kVK_ANSI_E): "E", UInt16(kVK_ANSI_F): "F",
        UInt16(kVK_ANSI_G): "G", UInt16(kVK_ANSI_H): "H", UInt16(kVK_ANSI_I): "I",
        UInt16(kVK_ANSI_J): "J", UInt16(kVK_ANSI_K): "K", UInt16(kVK_ANSI_L): "L",
        UInt16(kVK_ANSI_M): "M", UInt16(kVK_ANSI_N): "N", UInt16(kVK_ANSI_O): "O",
        UInt16(kVK_ANSI_P): "P", UInt16(kVK_ANSI_Q): "Q", UInt16(kVK_ANSI_R): "R",
        UInt16(kVK_ANSI_S): "S", UInt16(kVK_ANSI_T): "T", UInt16(kVK_ANSI_U): "U",
        UInt16(kVK_ANSI_V): "V", UInt16(kVK_ANSI_W): "W", UInt16(kVK_ANSI_X): "X",
        UInt16(kVK_ANSI_Y): "Y", UInt16(kVK_ANSI_Z): "Z",
        UInt16(kVK_ANSI_Minus): "-", UInt16(kVK_ANSI_Equal): "=",
        UInt16(kVK_F1): "F1", UInt16(kVK_F2): "F2", UInt16(kVK_F3): "F3",
        UInt16(kVK_F4): "F4", UInt16(kVK_F5): "F5", UInt16(kVK_F6): "F6",
        UInt16(kVK_F7): "F7", UInt16(kVK_F8): "F8", UInt16(kVK_F9): "F9",
        UInt16(kVK_F10): "F10", UInt16(kVK_F11): "F11", UInt16(kVK_F12): "F12",
        UInt16(kVK_F13): "F13", UInt16(kVK_F14): "F14", UInt16(kVK_F15): "F15",
        UInt16(kVK_F16): "F16", UInt16(kVK_F17): "F17", UInt16(kVK_F18): "F18",
        UInt16(kVK_F19): "F19", UInt16(kVK_F20): "F20"
    ]

    static func label(for chord: SmartKeyChord) -> String {
        var prefix = ""
        if chord.modifiers & UInt32(controlKey) != 0 { prefix += "⌃" }
        if chord.modifiers & UInt32(optionKey) != 0 { prefix += "⌥" }
        if chord.modifiers & UInt32(shiftKey) != 0 { prefix += "⇧" }
        if chord.modifiers & UInt32(cmdKey) != 0 { prefix += "⌘" }
        return prefix + (keyNames[chord.keyCode] ?? "Key\(chord.keyCode)")
    }
}

struct SmartKeyRouter {
    enum ConsumedState: Equatable {
        case action(String)
        case swallowOnly
    }

    private(set) var bindingsByChord: [SmartKeyChord: String] = [:]
    private(set) var consumedKeys: [SmartKeySource: ConsumedState] = [:]

    var hasActiveBindings: Bool { !bindingsByChord.isEmpty }

    mutating func configure(
        brightnessEnabled: Bool,
        volumeEnabled: Bool,
        bindings: [String: SmartBinding]
    ) {
        var table: [SmartKeyChord: String] = [:]
        if brightnessEnabled {
            for action in SmartKeyAction.brightnessActions {
                guard let binding = bindings[action] else { continue }
                let chord = SmartKeyChord(
                    keyCode: binding.keyCode,
                    modifiers: binding.modifiers & SmartKeyDecoder.relevantCarbonModifiers
                )
                if table[chord] == nil { table[chord] = action }
            }
        }
        if volumeEnabled {
            for action in SmartKeyAction.volumeActions {
                guard let binding = bindings[action] else { continue }
                let chord = SmartKeyChord(
                    keyCode: binding.keyCode,
                    modifiers: binding.modifiers & SmartKeyDecoder.relevantCarbonModifiers
                )
                if table[chord] == nil { table[chord] = action }
            }
        }
        bindingsByChord = table

        let enabledActions = Set(table.values)
        for (source, state) in consumedKeys {
            if case .action(let action) = state, !enabledActions.contains(action) {
                consumedKeys[source] = .swallowOnly
            }
        }
    }

    mutating func clearConsumedKeys() {
        consumedKeys.removeAll()
    }

    mutating func route(_ event: DecodedSmartKeyEvent, handle: (String) -> Bool) -> SmartKeyDecision {
        switch event.phase {
        case .up:
            if consumedKeys.removeValue(forKey: event.source) != nil {
                return .suppress
            }
            return .passThrough

        case .down(let isRepeat):
            if isRepeat {
                guard let state = consumedKeys[event.source] else {
                    return .passThrough
                }
                switch state {
                case .swallowOnly:
                    return .suppress
                case .action(let activeAction):
                    if activeAction == SmartKeyAction.mute {
                        return .suppress
                    }
                    if !handle(activeAction) {
                        consumedKeys[event.source] = .swallowOnly
                    }
                    return .suppress
                }
            }

            let chord = SmartKeyChord(keyCode: event.keyCode, modifiers: event.modifiers)
            guard let action = bindingsByChord[chord] else {
                consumedKeys.removeValue(forKey: event.source)
                return .passThrough
            }
            if handle(action) {
                consumedKeys[event.source] = .action(action)
                return .suppress
            }
            consumedKeys.removeValue(forKey: event.source)
            return .passThrough
        }
    }
}

#if !SMARTKEYS_QA
@MainActor final class SmartKeyTap {
    private let controller: SmartController
    private var router = SmartKeyRouter()
    private var eventTap: CFMachPort?
    private var runLoopSource: CFRunLoopSource?
    private var isSleeping = false
    private var isStopped = false
    private var lastReportedStatus: String?
    private var forceNextPublish = false

    init(controller: SmartController) {
        self.controller = controller
    }

    func refresh(forcePublishStatus: Bool = false) {
        guard !isStopped else { return }
        if forcePublishStatus { forceNextPublish = true }
        defer { forceNextPublish = false }

        let settings = SmartSettings.shared
        router.configure(
            brightnessEnabled: settings.brightnessEnabled,
            volumeEnabled: settings.volumeEnabled,
            bindings: settings.bindings
        )

        let trusted = AXIsProcessTrusted()
        let anyEnabled = settings.brightnessEnabled || settings.volumeEnabled
        guard anyEnabled else {
            destroyTap(clearConsumed: true)
            reportStatus(SmartKeyStatus.off, trusted: trusted)
            return
        }

        if isSleeping {
            destroyTap(clearConsumed: true)
            reportStatus(SmartKeyStatus.pausedSleep, trusted: trusted)
            return
        }

        guard trusted else {
            destroyTap(clearConsumed: true)
            reportStatus(SmartKeyStatus.accessibilityRequired, trusted: false)
            return
        }

        guard router.hasActiveBindings else {
            destroyTap(clearConsumed: true)
            reportStatus(SmartKeyStatus.off, trusted: true)
            return
        }

        if let port = eventTap {
            if CGEvent.tapIsEnabled(tap: port) {
                reportStatus(SmartKeyStatus.active, trusted: true)
                return
            }
            CGEvent.tapEnable(tap: port, enable: true)
            if CGEvent.tapIsEnabled(tap: port) {
                reportStatus(SmartKeyStatus.active, trusted: true)
                return
            }
            destroyTap(clearConsumed: true)
        }

        createAndStartTap()
    }

    func setSleeping(_ sleeping: Bool) {
        guard !isStopped else { return }
        isSleeping = sleeping
        if sleeping {
            destroyTap(clearConsumed: true)
            let settings = SmartSettings.shared
            if settings.brightnessEnabled || settings.volumeEnabled {
                reportStatus(SmartKeyStatus.pausedSleep, trusted: AXIsProcessTrusted())
            }
        } else {
            refresh(forcePublishStatus: true)
        }
    }

    func stop(updateStatus: Bool = false) {
        isStopped = true
        destroyTap(clearConsumed: true)
        if updateStatus {
            reportStatus(SmartKeyStatus.off, trusted: AXIsProcessTrusted())
        }
    }

    private func createAndStartTap() {
        let mask: CGEventMask =
            (CGEventMask(1) << CGEventType.keyDown.rawValue) |
            (CGEventMask(1) << CGEventType.keyUp.rawValue) |
            (CGEventMask(1) << UInt64(SmartKeyDecoder.systemDefinedEventType))

        let selfPtr = Unmanaged.passUnretained(self).toOpaque()
        guard let port = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: mask,
            callback: { proxy, type, event, userInfo in
                guard let userInfo else { return Unmanaged.passUnretained(event) }
                return MainActor.assumeIsolated {
                    Unmanaged<SmartKeyTap>.fromOpaque(userInfo)
                        .takeUnretainedValue()
                        .handleCallback(proxy: proxy, type: type, event: event)
                }
            },
            userInfo: selfPtr
        ) else {
            reportStatus(SmartKeyStatus.tapUnavailable, trusted: AXIsProcessTrusted())
            return
        }

        guard let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, port, 0) else {
            CFMachPortInvalidate(port)
            reportStatus(SmartKeyStatus.tapUnavailable, trusted: AXIsProcessTrusted())
            return
        }

        eventTap = port
        runLoopSource = source
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: port, enable: true)

        if CGEvent.tapIsEnabled(tap: port) {
            reportStatus(SmartKeyStatus.active, trusted: true)
        } else {
            destroyTap(clearConsumed: true)
            reportStatus(SmartKeyStatus.tapUnavailable, trusted: AXIsProcessTrusted())
        }
    }

    private func destroyTap(clearConsumed: Bool) {
        if let port = eventTap {
            CGEvent.tapEnable(tap: port, enable: false)
        }
        if let source = runLoopSource {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes)
            CFRunLoopSourceInvalidate(source)
        }
        if let port = eventTap {
            CFMachPortInvalidate(port)
        }
        runLoopSource = nil
        eventTap = nil
        if clearConsumed {
            router.clearConsumedKeys()
        }
    }

    private func handleCallback(proxy: CGEventTapProxy, type: CGEventType, event: CGEvent) -> Unmanaged<CGEvent>? {
        guard !isStopped, !isSleeping else {
            return Unmanaged.passUnretained(event)
        }

        if type == .tapDisabledByTimeout {
            router.clearConsumedKeys()
            guard AXIsProcessTrusted() else {
                destroyTap(clearConsumed: true)
                reportStatus(SmartKeyStatus.accessibilityRequired, trusted: false)
                return Unmanaged.passUnretained(event)
            }
            if let port = eventTap {
                CGEvent.tapEnable(tap: port, enable: true)
                reportStatus(CGEvent.tapIsEnabled(tap: port) ? SmartKeyStatus.active : SmartKeyStatus.tapUnavailable, trusted: true)
            }
            return Unmanaged.passUnretained(event)
        }

        if type == .tapDisabledByUserInput {
            router.clearConsumedKeys()
            guard AXIsProcessTrusted() else {
                destroyTap(clearConsumed: true)
                reportStatus(SmartKeyStatus.accessibilityRequired, trusted: false)
                return Unmanaged.passUnretained(event)
            }
            reportStatus(SmartKeyStatus.pausedBySystem, trusted: true)
            return Unmanaged.passUnretained(event)
        }

        guard let decoded = SmartKeyDecoder.decode(type: type, event: event) else {
            return Unmanaged.passUnretained(event)
        }

        switch router.route(decoded, handle: { [controller] action in controller.handle(action) }) {
        case .suppress:
            return nil
        case .passThrough:
            return Unmanaged.passUnretained(event)
        }
    }

    private func reportStatus(_ status: String, trusted: Bool) {
        let statusChanged = lastReportedStatus != status
        if statusChanged {
            lastReportedStatus = status
            UserDefaults.standard.set(status, forKey: SmartKeyStatus.defaultsKey)
        }
        if statusChanged || forceNextPublish {
            NotificationCenter.default.post(
                name: .glimSmartKeyStatusChanged,
                object: nil,
                userInfo: [
                    SmartKeyStatus.statusUserInfoKey: status,
                    SmartKeyStatus.trustedUserInfoKey: trusted
                ]
            )
        }
    }
}
#endif
