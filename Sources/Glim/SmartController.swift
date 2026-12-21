import AppKit
import Darwin

enum SmartAction: String, CaseIterable {
    case brightnessDown
    case brightnessUp
    case fineDown
    case fineUp
    case linkedDown
    case linkedUp
    case mute
    case volumeDown
    case volumeUp

    var isBrightness: Bool {
        switch self {
        case .brightnessDown, .brightnessUp, .fineDown, .fineUp, .linkedDown, .linkedUp:
            return true
        case .mute, .volumeDown, .volumeUp:
            return false
        }
    }

    var isVolume: Bool {
        !isBrightness
    }

    var isLinked: Bool {
        self == .linkedDown || self == .linkedUp
    }

    var isFine: Bool {
        self == .fineDown || self == .fineUp
    }

    var direction: Int {
        switch self {
        case .brightnessDown, .fineDown, .linkedDown, .volumeDown:
            return -1
        case .brightnessUp, .fineUp, .linkedUp, .volumeUp:
            return 1
        case .mute:
            return 0
        }
    }
}

struct SmartScreenSnapshot: Equatable {
    let id: String
    let name: String
    let frame: CGRect
    let isBuiltin: Bool
    let vendor: UInt32
    let displayID: CGDirectDisplayID

    init(
        id: String,
        name: String,
        frame: CGRect,
        isBuiltin: Bool,
        vendor: UInt32 = 0,
        displayID: CGDirectDisplayID = 0
    ) {
        self.id = id
        self.name = name
        self.frame = frame
        self.isBuiltin = isBuiltin
        self.vendor = vendor
        self.displayID = displayID
    }
}

enum SmartTargetResolver {
    static func clampedPercent(_ value: Int) -> Int {
        min(100, max(0, value))
    }

    static func steppedPercent(from current: Int, delta: Int) -> Int {
        clampedPercent(current + delta)
    }

    static func normalizedStep(_ step: Int) -> Int {
        min(100, max(1, step))
    }

    static func screenUnderCursor(
        point: CGPoint,
        screens: [SmartScreenSnapshot]
    ) -> SmartScreenSnapshot? {
        screens.first { $0.frame.contains(point) }
    }

    static func target(
        for action: SmartAction,
        cursorPoint: CGPoint,
        cursorEnabled: Bool,
        selectedID: String,
        screens: [SmartScreenSnapshot]
    ) -> SmartScreenSnapshot? {
        guard !action.isLinked else { return nil }
        if cursorEnabled {
            guard let underCursor = screenUnderCursor(point: cursorPoint, screens: screens),
                  !underCursor.isBuiltin,
                  !underCursor.id.isEmpty else {
                return nil
            }
            return underCursor
        }
        guard !selectedID.isEmpty,
              let selected = screens.first(where: { $0.id == selectedID && !$0.isBuiltin }) else {
            return nil
        }
        return selected
    }

    static func linkedTargets(
        linkedIDs: Set<String>,
        screens: [SmartScreenSnapshot]
    ) -> [SmartScreenSnapshot] {
        guard !linkedIDs.isEmpty else { return [] }
        return screens.filter { !$0.isBuiltin && linkedIDs.contains($0.id) }
    }

    static func continuousReading(code: Int, cache: DisplayCache) -> Reading? {
        guard Hardware.continuous.contains(code),
              let reading = cache.readings[code],
              reading.max > 0,
              reading.value >= 0,
              reading.value <= reading.max else {
            return nil
        }
        return reading
    }

    static func muteCapability(
        cache: DisplayCache,
        mapping: Mapping?
    ) -> (reading: Reading, encoding: MuteEncoding, mutedValue: Int)? {
        guard let reading = cache.readings[0x8D] else { return nil }
        let encoding = cache.muteEncoding ?? Hardware.muteEncoding(
            for: reading,
            advertised: cache.capabilities[0x8D],
            stored: nil
        )
        switch encoding {
        case .mccs:
            guard [1, 2].contains(reading.value),
                  Hardware.allows(0x8D, reading, reading.value == 1 ? 2 : 1, cache.capabilities[0x8D], mapping, muteEncoding: encoding) else {
                return nil
            }
            return (reading, encoding, 1)
        case .binary(let mutedValue):
            guard let mutedValue,
                  (0...1).contains(mutedValue),
                  (0...1).contains(reading.value) else {
                return nil
            }
            let toggled = reading.value == mutedValue ? (1 - mutedValue) : mutedValue
            guard Hardware.allows(0x8D, reading, toggled, cache.capabilities[0x8D], mapping, muteEncoding: encoding) else {
                return nil
            }
            return (reading, encoding, mutedValue)
        }
    }

    static func nextMuteValue(current: Int, encoding: MuteEncoding) -> Int? {
        switch encoding {
        case .mccs:
            guard [1, 2].contains(current) else { return nil }
            return current == 1 ? 2 : 1
        case .binary(let mutedValue):
            guard let mutedValue, (0...1).contains(mutedValue), (0...1).contains(current) else {
                return nil
            }
            return current == mutedValue ? (1 - mutedValue) : mutedValue
        }
    }

    static func isMuted(value: Int, encoding: MuteEncoding) -> Bool? {
        switch encoding {
        case .mccs:
            guard [1, 2].contains(value) else { return nil }
            return value == 1
        case .binary(let mutedValue):
            guard let mutedValue, (0...1).contains(mutedValue), (0...1).contains(value) else {
                return nil
            }
            return value == mutedValue
        }
    }
}

enum SmartControl: Hashable {
    case brightnessDDC
    case volumeDDC
    case muteDDC
    case appleBrightness
    case softwareBrightness

    var ddcCode: Int? {
        switch self {
        case .brightnessDDC: return 0x10
        case .volumeDDC: return 0x62
        case .muteDDC: return 0x8D
        case .appleBrightness, .softwareBrightness: return nil
        }
    }

    var isDDC: Bool { ddcCode != nil }
    var isBrightness: Bool {
        switch self {
        case .brightnessDDC, .appleBrightness, .softwareBrightness: return true
        case .volumeDDC, .muteDDC: return false
        }
    }
}

struct SmartCommandKey: Hashable {
    let displayID: String
    let control: SmartControl
}

enum SmartCommandValue: Equatable {
    case absolute(Int)
    case relative(delta: Int)
    case muteToggle
}

struct SmartQueuedCommand: Equatable {
    let key: SmartCommandKey
    var value: SmartCommandValue
    let generation: Int
    let expectedStoreGeneration: Int?
    let expectedMax: Int
    let isLinked: Bool
    let isFine: Bool
    let sequence: Int
}

struct SmartQueue {
    private(set) var pending: [SmartCommandKey: SmartQueuedCommand] = [:]
    private(set) var inFlight: [SmartCommandKey: SmartQueuedCommand] = [:]
    private var order: [SmartCommandKey] = []
    private var nextSequence = 1

    var isEmpty: Bool { pending.isEmpty && inFlight.isEmpty }
    var pendingCount: Int { pending.count }
    var inFlightCount: Int { inFlight.count }

    mutating func enqueueAbsolute(
        _ key: SmartCommandKey,
        value: Int,
        generation: Int,
        expectedStoreGeneration: Int?,
        expectedMax: Int = 100,
        isLinked: Bool = false,
        isFine: Bool = false
    ) {
        let sequence = nextSequence
        nextSequence += 1
        let command = SmartQueuedCommand(
            key: key,
            value: .absolute(value),
            generation: generation,
            expectedStoreGeneration: expectedStoreGeneration,
            expectedMax: expectedMax,
            isLinked: isLinked,
            isFine: isFine,
            sequence: sequence
        )
        if pending[key] == nil {
            order.append(key)
        }
        pending[key] = command
    }

    mutating func enqueueRelative(
        _ key: SmartCommandKey,
        delta: Int,
        bounds: ClosedRange<Int> = 0...100,
        generation: Int,
        expectedStoreGeneration: Int?,
        expectedMax: Int = 100,
        isLinked: Bool = false,
        isFine: Bool = false
    ) {
        if let existing = pending[key] {
            let merged: SmartCommandValue
            switch existing.value {
            case .relative(let currentDelta):
                let sum = currentDelta + delta
                if sum == 0 {
                    pending.removeValue(forKey: key)
                    order.removeAll { $0 == key }
                    return
                }
                merged = .relative(delta: sum)
            case .absolute(let currentValue):
                let next = min(bounds.upperBound, max(bounds.lowerBound, currentValue + delta))
                merged = .absolute(next)
            case .muteToggle:
                return
            }
            let sequence = nextSequence
            nextSequence += 1
            pending[key] = SmartQueuedCommand(
                key: key,
                value: merged,
                generation: generation,
                expectedStoreGeneration: expectedStoreGeneration,
                expectedMax: expectedMax,
                isLinked: isLinked || existing.isLinked,
                isFine: isFine && existing.isFine,
                sequence: sequence
            )
            return
        }
        guard delta != 0 else { return }
        let sequence = nextSequence
        nextSequence += 1
        pending[key] = SmartQueuedCommand(
            key: key,
            value: .relative(delta: delta),
            generation: generation,
            expectedStoreGeneration: expectedStoreGeneration,
            expectedMax: expectedMax,
            isLinked: isLinked,
            isFine: isFine,
            sequence: sequence
        )
        order.append(key)
    }

    mutating func enqueueMuteToggle(
        _ key: SmartCommandKey,
        generation: Int,
        expectedStoreGeneration: Int?
    ) {
        if let existing = pending[key] {
            switch existing.value {
            case .muteToggle:
                pending.removeValue(forKey: key)
                order.removeAll { $0 == key }
                return
            case .absolute, .relative:
                break
            }
        }
        let sequence = nextSequence
        nextSequence += 1
        if pending[key] == nil {
            order.append(key)
        }
        pending[key] = SmartQueuedCommand(
            key: key,
            value: .muteToggle,
            generation: generation,
            expectedStoreGeneration: expectedStoreGeneration,
            expectedMax: 1,
            isLinked: false,
            isFine: false,
            sequence: sequence
        )
    }

    mutating func dequeueNext(where predicate: (SmartCommandKey) -> Bool) -> SmartQueuedCommand? {
        for (index, key) in order.enumerated() {
            guard inFlight[key] == nil,
                  predicate(key),
                  let command = pending[key] else {
                continue
            }
            order.remove(at: index)
            pending.removeValue(forKey: key)
            inFlight[key] = command
            return command
        }
        return nil
    }

    mutating func finish(_ key: SmartCommandKey, sequence: Int) {
        if inFlight[key]?.sequence == sequence {
            inFlight.removeValue(forKey: key)
        }
    }

    mutating func invalidate(displayID: String) {
        order.removeAll { $0.displayID == displayID }
        pending = pending.filter { $0.key.displayID != displayID }
        inFlight = inFlight.filter { $0.key.displayID != displayID }
    }

    mutating func invalidateAll() {
        order.removeAll()
        pending.removeAll()
        inFlight.removeAll()
    }

    func pendingValue(for key: SmartCommandKey) -> SmartCommandValue? {
        pending[key]?.value
    }

    func hasInFlight(matching predicate: (SmartCommandKey) -> Bool) -> Bool {
        inFlight.keys.contains(where: predicate)
    }
}

/// Optional dynamically loaded Apple DisplayServices brightness bridge.
/// Only used for Apple-vendor external displays when both symbols resolve and report support.
final class AppleDisplayServices: @unchecked Sendable {
    static let appleVendorID: UInt32 = 0x0610
    static let shared = AppleDisplayServices()

    private typealias GetBrightnessFn = @convention(c) (CGDirectDisplayID, UnsafeMutablePointer<Float>) -> Int32
    private typealias SetBrightnessFn = @convention(c) (CGDirectDisplayID, Float) -> Int32
    private typealias CanChangeBrightnessFn = @convention(c) (CGDirectDisplayID) -> Bool

    private let handle: UnsafeMutableRawPointer?
    private let getBrightnessFn: GetBrightnessFn?
    private let setBrightnessFn: SetBrightnessFn?
    private let canChangeBrightnessFn: CanChangeBrightnessFn?

    var isAvailable: Bool {
        getBrightnessFn != nil && setBrightnessFn != nil
    }

    private init() {
        let path = "/System/Library/PrivateFrameworks/DisplayServices.framework/DisplayServices"
        guard let handle = dlopen(path, RTLD_LAZY | RTLD_LOCAL) else {
            self.handle = nil
            self.getBrightnessFn = nil
            self.setBrightnessFn = nil
            self.canChangeBrightnessFn = nil
            return
        }
        self.handle = handle
        if let getSym = dlsym(handle, "DisplayServicesGetBrightness") {
            self.getBrightnessFn = unsafeBitCast(getSym, to: GetBrightnessFn.self)
        } else {
            self.getBrightnessFn = nil
        }
        if let setSym = dlsym(handle, "DisplayServicesSetBrightness") {
            self.setBrightnessFn = unsafeBitCast(setSym, to: SetBrightnessFn.self)
        } else {
            self.setBrightnessFn = nil
        }
        if let canSym = dlsym(handle, "DisplayServicesCanChangeBrightness") {
            self.canChangeBrightnessFn = unsafeBitCast(canSym, to: CanChangeBrightnessFn.self)
        } else {
            self.canChangeBrightnessFn = nil
        }
    }

    func supportsExternal(displayID: CGDirectDisplayID, vendor: UInt32, isBuiltin: Bool) -> Bool {
        guard isAvailable,
              !isBuiltin,
              displayID != 0,
              vendor == Self.appleVendorID else {
            return false
        }
        if let canChangeBrightnessFn, !canChangeBrightnessFn(displayID) {
            return false
        }
        return true
    }

    func getBrightnessPercent(displayID: CGDirectDisplayID, vendor: UInt32, isBuiltin: Bool) -> Int? {
        guard supportsExternal(displayID: displayID, vendor: vendor, isBuiltin: isBuiltin),
              let getBrightnessFn else {
            return nil
        }
        var raw: Float = 0
        guard getBrightnessFn(displayID, &raw) == 0, raw.isFinite else {
            return nil
        }
        return SmartTargetResolver.clampedPercent(Int((max(0, min(1, raw)) * 100).rounded()))
    }

    func setBrightnessPercent(displayID: CGDirectDisplayID, vendor: UInt32, isBuiltin: Bool, percent: Int) -> Int? {
        guard supportsExternal(displayID: displayID, vendor: vendor, isBuiltin: isBuiltin),
              let setBrightnessFn,
              let getBrightnessFn else {
            return nil
        }
        let target = Float(SmartTargetResolver.clampedPercent(percent)) / 100.0
        guard setBrightnessFn(displayID, target) == 0 else {
            return nil
        }
        var readback: Float = 0
        guard getBrightnessFn(displayID, &readback) == 0, readback.isFinite else {
            return nil
        }
        return SmartTargetResolver.clampedPercent(Int((max(0, min(1, readback)) * 100).rounded()))
    }
}

private struct SmartDisplayState {
    var cache: DisplayCache
    var mappings: [Int: Mapping]
    var appleBrightnessPercent: Int?
}

private struct SmartDDCOutcome: Sendable {
    let reading: Reading?
    let targetRaw: Int?
    let confirmed: Bool
    let effectiveMuteEncoding: MuteEncoding?
}

private struct SmartAppleOutcome: Sendable {
    let readbackPercent: Int?
    let targetPercent: Int?
    let confirmed: Bool
}

private final class WakeObserverBag {
    private var tokens: [NSObjectProtocol] = []

    func add(_ token: NSObjectProtocol) {
        tokens.append(token)
    }

    func removeAll() {
        let center = NSWorkspace.shared.notificationCenter
        for token in tokens {
            center.removeObserver(token)
        }
        tokens.removeAll()
    }

    deinit {
        removeAll()
    }
}

@MainActor final class SmartController {
    private unowned let store: Store
    private let appleQueue = DispatchQueue(label: "local.glim.smart.apple")
    private let apple = AppleDisplayServices.shared

    private var generation = 0
    private var stopped = false
    private var screenSnapshots: [SmartScreenSnapshot] = []
    private var displayStates: [String: SmartDisplayState] = [:]
    private var queue = SmartQueue()
    private var optimisticPercent: [SmartCommandKey: Int] = [:]
    private var optimisticMute: [String: Int] = [:]
    private let wakeObservers = WakeObserverBag()

    init(store: Store) {
        self.store = store
        installStoreHooks()
        installWakeObservers()
        refresh()
    }

    private func installStoreHooks() {
        store.onFeedback = { [weak self] displayID, title, symbol, value, detail, isError in
            self?.showStoreFeedback(
                displayID: displayID,
                title: title,
                symbol: symbol,
                value: value,
                detail: detail,
                isError: isError
            )
        }
        store.onIdle = { [weak self] in
            self?.drainAll()
        }
        store.onCacheChanged = { [weak self] displayID in
            self?.syncDisplayCache(displayID)
        }
    }

    private func installWakeObservers() {
        let center = NSWorkspace.shared.notificationCenter
        wakeObservers.add(center.addObserver(
            forName: NSWorkspace.didWakeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in self?.refresh() }
        })
        wakeObservers.add(center.addObserver(
            forName: NSWorkspace.screensDidWakeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in self?.refresh() }
        })
    }

    func stop() {
        guard !stopped else { return }
        stopped = true
        generation += 1
        queue.invalidateAll()
        optimisticPercent.removeAll()
        optimisticMute.removeAll()
        screenSnapshots.removeAll()
        displayStates.removeAll()
        wakeObservers.removeAll()
        store.onFeedback = nil
        store.onIdle = nil
        store.onCacheChanged = nil
        SmartHUD.shared.dismissAll()
    }

    func refresh() {
        guard !stopped else { return }
        let previousExternalIDs = Set(screenSnapshots.filter { !$0.isBuiltin }.map(\.id))
        generation += 1
        queue.invalidateAll()
        optimisticPercent.removeAll()
        optimisticMute.removeAll()

        let currentSnapshots = Self.captureScreenSnapshots()
        let nextExternalIDs = Set(currentSnapshots.filter { !$0.isBuiltin }.map(\.id))
        let disconnected = previousExternalIDs.subtracting(nextExternalIDs)
        if !disconnected.isEmpty {
            SmartHUD.shared.dismissAll()
        }

        screenSnapshots = currentSnapshots
        var updatedStates: [String: SmartDisplayState] = [:]
        for snapshot in currentSnapshots where !snapshot.isBuiltin {
            let cache = store.cachedDisplayCache(for: snapshot.id)
            let mappings = store.cachedMappings(for: snapshot.id)
            let applePercent = apple.getBrightnessPercent(
                displayID: snapshot.displayID,
                vendor: snapshot.vendor,
                isBuiltin: snapshot.isBuiltin
            )
            updatedStates[snapshot.id] = SmartDisplayState(
                cache: cache,
                mappings: mappings,
                appleBrightnessPercent: applePercent
            )
        }
        displayStates = updatedStates
    }

    func handle(_ action: String) -> Bool {
        guard !stopped, let smartAction = SmartAction(rawValue: action) else {
            return false
        }
        let settings = SmartSettings.shared
        if smartAction.isBrightness && !settings.brightnessEnabled { return false }
        if smartAction.isVolume && !settings.volumeEnabled { return false }

        if smartAction.isLinked {
            let targets = SmartTargetResolver.linkedTargets(
                linkedIDs: settings.linkedIDs,
                screens: screenSnapshots
            )
            guard !targets.isEmpty else { return false }
            let step = SmartTargetResolver.normalizedStep(settings.step)
            let delta = smartAction.direction * step
            var handledAny = false
            for target in targets {
                if handleBrightness(on: target, delta: delta, isLinked: true, isFine: false) {
                    handledAny = true
                }
            }
            return handledAny
        }

        let cursorPoint = NSEvent.mouseLocation
        guard let target = SmartTargetResolver.target(
            for: smartAction,
            cursorPoint: cursorPoint,
            cursorEnabled: settings.cursorEnabled,
            selectedID: store.id,
            screens: screenSnapshots
        ) else {
            return false
        }

        switch smartAction {
        case .brightnessDown, .brightnessUp:
            let step = SmartTargetResolver.normalizedStep(settings.step)
            return handleBrightness(
                on: target,
                delta: smartAction.direction * step,
                isLinked: false,
                isFine: false
            )
        case .fineDown, .fineUp:
            let fineStep = SmartTargetResolver.normalizedStep(settings.fineStep)
            return handleBrightness(
                on: target,
                delta: smartAction.direction * fineStep,
                isLinked: false,
                isFine: true
            )
        case .volumeDown, .volumeUp:
            let step = SmartTargetResolver.normalizedStep(settings.step)
            return handleVolume(on: target, delta: smartAction.direction * step)
        case .mute:
            return handleMute(on: target)
        case .linkedDown, .linkedUp:
            return false
        }
    }

    // MARK: - Action Handlers (Lightweight, synchronous on @MainActor)

    private func handleBrightness(
        on target: SmartScreenSnapshot,
        delta: Int,
        isLinked: Bool,
        isFine: Bool
    ) -> Bool {
        guard let control = brightnessControl(for: target) else { return false }
        let detailLabel = isLinked ? "Linked" : (isFine ? "Fine brightness" : "Brightness")

        switch control {
        case .softwareBrightness:
            let current = store.brightness ?? 100
            let next = SmartTargetResolver.steppedPercent(from: current, delta: delta)
            guard let screen = liveScreen(for: target.id) else { return false }
            let ok = store.applySoftwareDimming(next, on: target.id)
            if ok {
                showHUD(
                    screen: screen,
                    title: target.name,
                    symbol: next == 0 ? "sun.min" : "sun.min.fill",
                    value: next,
                    detail: isLinked ? "Linked · Software dimming" : "Software dimming",
                    onChange: makeBrightnessSlider(displayID: target.id)
                )
            } else {
                showHUD(
                    screen: screen,
                    title: target.name,
                    symbol: "exclamationmark.triangle.fill",
                    value: nil,
                    detail: "Dimmer unavailable",
                    onChange: nil
                )
            }
            return true

        case .appleBrightness:
            guard let state = displayStates[target.id],
                  let cachedPercent = state.appleBrightnessPercent,
                  let screen = liveScreen(for: target.id) else {
                return false
            }
            let key = SmartCommandKey(displayID: target.id, control: .appleBrightness)
            let base = optimisticPercent[key] ?? cachedPercent
            let next = SmartTargetResolver.steppedPercent(from: base, delta: delta)
            optimisticPercent[key] = next
            queue.enqueueAbsolute(
                key,
                value: next,
                generation: generation,
                expectedStoreGeneration: nil,
                expectedMax: 100,
                isLinked: isLinked,
                isFine: isFine
            )
            showHUD(
                screen: screen,
                title: target.name,
                symbol: Self.brightnessSymbol(next),
                value: next,
                detail: detailLabel,
                onChange: makeBrightnessSlider(displayID: target.id)
            )
            drainApple()
            return true

        case .brightnessDDC:
            guard let state = displayStates[target.id],
                  let reading = SmartTargetResolver.continuousReading(code: 0x10, cache: state.cache),
                  let level = Level(reading.value, reading.max),
                  let screen = liveScreen(for: target.id) else {
                return false
            }
            let key = SmartCommandKey(displayID: target.id, control: .brightnessDDC)
            let waitingOnStore = store.occupied && target.id == store.id
            let base = optimisticPercent[key] ?? level.percent
            let next = SmartTargetResolver.steppedPercent(from: base, delta: delta)
            optimisticPercent[key] = next
            let expectedStoreGen = target.id == store.id ? store.hardwareRevision : nil
            queue.enqueueRelative(
                key,
                delta: delta,
                bounds: 0...100,
                generation: generation,
                expectedStoreGeneration: expectedStoreGen,
                expectedMax: reading.max,
                isLinked: isLinked,
                isFine: isFine
            )
            let shownValue: Int
            if queue.pendingValue(for: key) == nil && queue.inFlight[key] == nil {
                optimisticPercent.removeValue(forKey: key)
                shownValue = level.percent
            } else {
                shownValue = next
            }
            showHUD(
                screen: screen,
                title: target.name,
                symbol: Self.brightnessSymbol(shownValue),
                value: shownValue,
                detail: waitingOnStore ? "Queued · \(detailLabel)" : detailLabel,
                onChange: makeBrightnessSlider(displayID: target.id)
            )
            drainDDC()
            return true

        case .volumeDDC, .muteDDC:
            return false
        }
    }

    private func handleVolume(on target: SmartScreenSnapshot, delta: Int) -> Bool {
        guard let state = displayStates[target.id],
              let reading = SmartTargetResolver.continuousReading(code: 0x62, cache: state.cache),
              let level = Level(reading.value, reading.max),
              let screen = liveScreen(for: target.id) else {
            return false
        }
        let key = SmartCommandKey(displayID: target.id, control: .volumeDDC)
        let waitingOnStore = store.occupied && target.id == store.id
        let base = optimisticPercent[key] ?? level.percent
        let next = SmartTargetResolver.steppedPercent(from: base, delta: delta)
        optimisticPercent[key] = next
        let expectedStoreGen = target.id == store.id ? store.hardwareRevision : nil
        queue.enqueueRelative(
            key,
            delta: delta,
            bounds: 0...100,
            generation: generation,
            expectedStoreGeneration: expectedStoreGen,
            expectedMax: reading.max
        )
        let shownValue: Int
        if queue.pendingValue(for: key) == nil && queue.inFlight[key] == nil {
            optimisticPercent.removeValue(forKey: key)
            shownValue = level.percent
        } else {
            shownValue = next
        }
        showHUD(
            screen: screen,
            title: target.name,
            symbol: Self.volumeSymbol(shownValue),
            value: shownValue,
            detail: waitingOnStore ? "Queued · Volume" : "Volume",
            onChange: makeVolumeSlider(displayID: target.id)
        )
        drainDDC()
        return true
    }

    private func handleMute(on target: SmartScreenSnapshot) -> Bool {
        guard let state = displayStates[target.id],
              let mute = SmartTargetResolver.muteCapability(
                  cache: state.cache,
                  mapping: state.mappings[0x8D]
              ),
              let screen = liveScreen(for: target.id) else {
            return false
        }
        let key = SmartCommandKey(displayID: target.id, control: .muteDDC)
        let waitingOnStore = store.occupied && target.id == store.id
        let expectedStoreGen = target.id == store.id ? store.hardwareRevision : nil
        let baseValue = optimisticMute[target.id] ?? mute.reading.value
        guard let nextValue = SmartTargetResolver.nextMuteValue(current: baseValue, encoding: mute.encoding),
              SmartTargetResolver.isMuted(value: nextValue, encoding: mute.encoding) != nil else {
            return false
        }
        optimisticMute[target.id] = nextValue
        queue.enqueueMuteToggle(
            key,
            generation: generation,
            expectedStoreGeneration: expectedStoreGen
        )
        let shownValue: Int
        if queue.pendingValue(for: key) == nil && queue.inFlight[key] == nil {
            optimisticMute.removeValue(forKey: target.id)
            shownValue = mute.reading.value
        } else {
            shownValue = nextValue
        }
        guard let willBeMuted = SmartTargetResolver.isMuted(value: shownValue, encoding: mute.encoding) else {
            return false
        }
        showHUD(
            screen: screen,
            title: target.name,
            symbol: willBeMuted ? "speaker.slash.fill" : "speaker.wave.2.fill",
            value: nil,
            detail: waitingOnStore ? "Queued · Mute" : (willBeMuted ? "Muted" : "Unmuted"),
            onChange: nil
        )
        drainDDC()
        return true
    }

    private func handleSliderChange(displayID: String, control: SmartControl, percent: Int) {
        guard !stopped,
              let snapshot = screenSnapshots.first(where: { $0.id == displayID && !$0.isBuiltin }),
              let screen = liveScreen(for: displayID) else {
            return
        }
        let clamped = SmartTargetResolver.clampedPercent(percent)
        if control.isBrightness {
            guard let resolved = brightnessControl(for: snapshot) else { return }
            switch resolved {
            case .softwareBrightness:
                let ok = store.applySoftwareDimming(clamped, on: displayID)
                showHUD(
                    screen: screen,
                    title: snapshot.name,
                    symbol: ok ? (clamped == 0 ? "sun.min" : "sun.min.fill") : "exclamationmark.triangle.fill",
                    value: ok ? clamped : nil,
                    detail: ok ? "Software dimming" : "Dimmer unavailable",
                    onChange: ok ? makeBrightnessSlider(displayID: displayID) : nil
                )
            case .appleBrightness:
                let key = SmartCommandKey(displayID: displayID, control: .appleBrightness)
                optimisticPercent[key] = clamped
                queue.enqueueAbsolute(
                    key,
                    value: clamped,
                    generation: generation,
                    expectedStoreGeneration: nil,
                    expectedMax: 100
                )
                showHUD(
                    screen: screen,
                    title: snapshot.name,
                    symbol: Self.brightnessSymbol(clamped),
                    value: clamped,
                    detail: "Brightness",
                    onChange: makeBrightnessSlider(displayID: displayID)
                )
                drainApple()
            case .brightnessDDC:
                guard let state = displayStates[displayID],
                      let reading = SmartTargetResolver.continuousReading(code: 0x10, cache: state.cache) else {
                    return
                }
                let key = SmartCommandKey(displayID: displayID, control: .brightnessDDC)
                optimisticPercent[key] = clamped
                queue.enqueueAbsolute(
                    key,
                    value: clamped,
                    generation: generation,
                    expectedStoreGeneration: displayID == store.id ? store.hardwareRevision : nil,
                    expectedMax: reading.max
                )
                showHUD(
                    screen: screen,
                    title: snapshot.name,
                    symbol: Self.brightnessSymbol(clamped),
                    value: clamped,
                    detail: (store.occupied && displayID == store.id) ? "Queued · Brightness" : "Brightness",
                    onChange: makeBrightnessSlider(displayID: displayID)
                )
                drainDDC()
            case .volumeDDC, .muteDDC:
                break
            }
        } else if control == .volumeDDC {
            guard let state = displayStates[displayID],
                  let reading = SmartTargetResolver.continuousReading(code: 0x62, cache: state.cache) else {
                return
            }
            let key = SmartCommandKey(displayID: displayID, control: .volumeDDC)
            optimisticPercent[key] = clamped
            queue.enqueueAbsolute(
                key,
                value: clamped,
                generation: generation,
                expectedStoreGeneration: displayID == store.id ? store.hardwareRevision : nil,
                expectedMax: reading.max
            )
            showHUD(
                screen: screen,
                title: snapshot.name,
                symbol: Self.volumeSymbol(clamped),
                value: clamped,
                detail: (store.occupied && displayID == store.id) ? "Queued · Volume" : "Volume",
                onChange: makeVolumeSlider(displayID: displayID)
            )
            drainDDC()
        }
    }

    // MARK: - Serial Queues & Hardware I/O

    private func drainAll() {
        drainApple()
        drainDDC()
    }

    private func drainApple() {
        guard !stopped, !queue.hasInFlight(matching: { $0.control == .appleBrightness }) else {
            return
        }
        guard let command = queue.dequeueNext(where: { $0.control == .appleBrightness }),
              let snapshot = screenSnapshots.first(where: { $0.id == command.key.displayID && !$0.isBuiltin }) else {
            return
        }
        let token = command.generation
        let displayID = snapshot.id
        let numericID = snapshot.displayID
        let vendor = snapshot.vendor
        let isBuiltin = snapshot.isBuiltin
        let value = command.value
        let appleService = self.apple

        appleQueue.async { [weak self] in
            let outcome: SmartAppleOutcome
            switch value {
            case .absolute(let percent):
                let readback = appleService.setBrightnessPercent(
                    displayID: numericID,
                    vendor: vendor,
                    isBuiltin: isBuiltin,
                    percent: percent
                )
                outcome = SmartAppleOutcome(
                    readbackPercent: readback,
                    targetPercent: percent,
                    confirmed: readback != nil
                )
            case .relative(let delta):
                guard let current = appleService.getBrightnessPercent(
                    displayID: numericID,
                    vendor: vendor,
                    isBuiltin: isBuiltin
                ) else {
                    outcome = SmartAppleOutcome(readbackPercent: nil, targetPercent: nil, confirmed: false)
                    break
                }
                let target = SmartTargetResolver.steppedPercent(from: current, delta: delta)
                let readback = appleService.setBrightnessPercent(
                    displayID: numericID,
                    vendor: vendor,
                    isBuiltin: isBuiltin,
                    percent: target
                )
                outcome = SmartAppleOutcome(
                    readbackPercent: readback,
                    targetPercent: target,
                    confirmed: readback != nil
                )
            case .muteToggle:
                outcome = SmartAppleOutcome(readbackPercent: nil, targetPercent: nil, confirmed: false)
            }

            Task { @MainActor [weak self] in
                guard let self, !self.stopped, self.generation == token else { return }
                self.queue.finish(command.key, sequence: command.sequence)
                let hasNewer = self.queue.pendingValue(for: command.key) != nil

                if let readback = outcome.readbackPercent {
                    self.displayStates[displayID]?.appleBrightnessPercent = readback
                }
                if !hasNewer {
                    self.optimisticPercent.removeValue(forKey: command.key)
                }

                if !hasNewer,
                   let live = self.liveScreen(for: displayID),
                   let snap = self.screenSnapshots.first(where: { $0.id == displayID }) {
                    if outcome.confirmed, let confirmedValue = outcome.readbackPercent {
                        self.showHUD(
                            screen: live,
                            title: snap.name,
                            symbol: Self.brightnessSymbol(confirmedValue),
                            value: confirmedValue,
                            detail: command.isLinked ? "Linked" : (command.isFine ? "Fine brightness" : "Brightness"),
                            onChange: self.makeBrightnessSlider(displayID: displayID)
                        )
                    } else {
                        self.showHUD(
                            screen: live,
                            title: snap.name,
                            symbol: "exclamationmark.triangle.fill",
                            value: outcome.readbackPercent ?? self.displayStates[displayID]?.appleBrightnessPercent,
                            detail: "Brightness unconfirmed",
                            onChange: self.makeBrightnessSlider(displayID: displayID)
                        )
                    }
                }
                self.drainApple()
            }
        }
    }

    private func drainDDC() {
        guard !stopped, !queue.hasInFlight(matching: { $0.control.isDDC }) else {
            return
        }
        let storeID = store.id
        let storeOccupied = store.occupied
        guard let command = queue.dequeueNext(where: { key in
            guard key.control.isDDC else { return false }
            if key.displayID == storeID && storeOccupied { return false }
            return true
        }) else {
            return
        }
        guard let snapshot = screenSnapshots.first(where: { $0.id == command.key.displayID && !$0.isBuiltin }),
              let state = displayStates[command.key.displayID],
              let code = command.key.control.ddcCode else {
            queue.finish(command.key, sequence: command.sequence)
            drainDDC()
            return
        }

        let token = command.generation
        let displayID = snapshot.id
        let expectedStoreGen = displayID == store.id ? store.hardwareRevision : command.expectedStoreGeneration
        let commandValue = command.value
        let advertised = state.cache.capabilities[code]
        let mapping = state.mappings[code]
        let storedMuteEncoding = state.cache.muteEncoding
        let isMute = command.key.control == .muteDDC

        store.runSerialDDC { [weak self] in
            let outcome: SmartDDCOutcome
            if isMute {
                outcome = Self.executeDDCMute(
                    displayID: displayID,
                    commandValue: commandValue,
                    advertised: advertised,
                    mapping: mapping,
                    storedEncoding: storedMuteEncoding
                )
            } else {
                outcome = Self.executeDDCContinuous(
                    displayID: displayID,
                    code: code,
                    commandValue: commandValue
                )
            }

            Task { @MainActor [weak self] in
                guard let self, !self.stopped, self.generation == token else { return }
                self.queue.finish(command.key, sequence: command.sequence)
                guard self.screenSnapshots.contains(where: { $0.id == displayID && !$0.isBuiltin }) else {
                    self.drainDDC()
                    return
                }

                let hasNewer = self.queue.pendingValue(for: command.key) != nil
                self.store.recordExternalReading(
                    displayID: displayID,
                    code: code,
                    reading: outcome.reading,
                    expectedGeneration: expectedStoreGen
                )
                self.syncDisplayCache(displayID)

                if isMute {
                    if !hasNewer {
                        self.optimisticMute.removeValue(forKey: displayID)
                    }
                    if !hasNewer,
                       let live = self.liveScreen(for: displayID) {
                        if outcome.confirmed,
                           let readback = outcome.reading,
                           let encoding = outcome.effectiveMuteEncoding ?? storedMuteEncoding,
                           let isMuted = SmartTargetResolver.isMuted(value: readback.value, encoding: encoding) {
                            self.showHUD(
                                screen: live,
                                title: snapshot.name,
                                symbol: isMuted ? "speaker.slash.fill" : "speaker.wave.2.fill",
                                value: nil,
                                detail: isMuted ? "Muted" : "Unmuted",
                                onChange: nil
                            )
                        } else {
                            self.showHUD(
                                screen: live,
                                title: snapshot.name,
                                symbol: "exclamationmark.triangle.fill",
                                value: nil,
                                detail: "Mute unconfirmed",
                                onChange: nil
                            )
                        }
                    }
                } else {
                    if !hasNewer {
                        self.optimisticPercent.removeValue(forKey: command.key)
                    }
                    if !hasNewer,
                       let live = self.liveScreen(for: displayID) {
                        let confirmedPercent = outcome.reading.flatMap { Level($0.value, $0.max)?.percent }
                        let isBrightness = code == 0x10
                        let slider = isBrightness
                            ? self.makeBrightnessSlider(displayID: displayID)
                            : self.makeVolumeSlider(displayID: displayID)
                        let label = isBrightness
                            ? (command.isLinked ? "Linked" : (command.isFine ? "Fine brightness" : "Brightness"))
                            : "Volume"
                        if outcome.confirmed, let pct = confirmedPercent {
                            self.showHUD(
                                screen: live,
                                title: snapshot.name,
                                symbol: isBrightness ? Self.brightnessSymbol(pct) : Self.volumeSymbol(pct),
                                value: pct,
                                detail: label,
                                onChange: slider
                            )
                        } else {
                            let errorDetail = isBrightness ? "Brightness unconfirmed" : "Volume unconfirmed"
                            self.showHUD(
                                screen: live,
                                title: snapshot.name,
                                symbol: "exclamationmark.triangle.fill",
                                value: confirmedPercent,
                                detail: errorDetail,
                                onChange: slider
                            )
                        }
                    }
                }
                self.drainDDC()
            }
        }
    }

    private nonisolated static func executeDDCContinuous(
        displayID: String,
        code: Int,
        commandValue: SmartCommandValue
    ) -> SmartDDCOutcome {
        let ddc = DDC()
        guard let current = ddc.pair(displayID, code),
              current.max > 0,
              current.value >= 0,
              current.value <= current.max,
              let level = Level(current.value, current.max) else {
            return SmartDDCOutcome(reading: nil, targetRaw: nil, confirmed: false, effectiveMuteEncoding: nil)
        }
        let targetRaw: Int
        switch commandValue {
        case .absolute(let percent):
            targetRaw = level.target(SmartTargetResolver.clampedPercent(percent))
        case .relative(let delta):
            targetRaw = level.target(SmartTargetResolver.steppedPercent(from: level.percent, delta: delta))
        case .muteToggle:
            return SmartDDCOutcome(reading: current, targetRaw: nil, confirmed: false, effectiveMuteEncoding: nil)
        }
        guard Hardware.continuous.contains(code),
              Hardware.allows(code, current, targetRaw, nil, nil) else {
            return SmartDDCOutcome(reading: current, targetRaw: targetRaw, confirmed: false, effectiveMuteEncoding: nil)
        }
        if current.value == targetRaw {
            return SmartDDCOutcome(reading: current, targetRaw: targetRaw, confirmed: true, effectiveMuteEncoding: nil)
        }
        guard ddc.run(["display", displayID, "set", Hardware.hex(code), String(targetRaw)]) != nil else {
            return SmartDDCOutcome(reading: current, targetRaw: targetRaw, confirmed: false, effectiveMuteEncoding: nil)
        }
        Thread.sleep(forTimeInterval: 0.09)
        let readback = ddc.pair(displayID, code)
        return SmartDDCOutcome(
            reading: readback,
            targetRaw: targetRaw,
            confirmed: readback?.value == targetRaw,
            effectiveMuteEncoding: nil
        )
    }

    private nonisolated static func executeDDCMute(
        displayID: String,
        commandValue: SmartCommandValue,
        advertised: [Int]?,
        mapping: Mapping?,
        storedEncoding: MuteEncoding?
    ) -> SmartDDCOutcome {
        let ddc = DDC()
        guard let current = ddc.pair(displayID, 0x8D) else {
            return SmartDDCOutcome(reading: nil, targetRaw: nil, confirmed: false, effectiveMuteEncoding: storedEncoding)
        }
        let encoding = storedEncoding ?? Hardware.muteEncoding(
            for: current,
            advertised: advertised,
            stored: nil
        )
        let targetRaw: Int
        switch commandValue {
        case .absolute(let raw):
            targetRaw = raw
        case .muteToggle:
            guard let toggled = SmartTargetResolver.nextMuteValue(current: current.value, encoding: encoding) else {
                return SmartDDCOutcome(reading: current, targetRaw: nil, confirmed: false, effectiveMuteEncoding: encoding)
            }
            targetRaw = toggled
        case .relative:
            return SmartDDCOutcome(reading: current, targetRaw: nil, confirmed: false, effectiveMuteEncoding: encoding)
        }
        guard Hardware.allows(0x8D, current, targetRaw, advertised, mapping, muteEncoding: encoding) else {
            return SmartDDCOutcome(reading: current, targetRaw: targetRaw, confirmed: false, effectiveMuteEncoding: encoding)
        }
        if current.value == targetRaw {
            return SmartDDCOutcome(reading: current, targetRaw: targetRaw, confirmed: true, effectiveMuteEncoding: encoding)
        }
        guard ddc.run(["display", displayID, "set", Hardware.hex(0x8D), String(targetRaw)]) != nil else {
            return SmartDDCOutcome(reading: current, targetRaw: targetRaw, confirmed: false, effectiveMuteEncoding: encoding)
        }
        Thread.sleep(forTimeInterval: 0.12)
        let readback = ddc.pair(displayID, 0x8D)
        return SmartDDCOutcome(
            reading: readback,
            targetRaw: targetRaw,
            confirmed: readback?.value == targetRaw,
            effectiveMuteEncoding: encoding
        )
    }

    // MARK: - Helpers

    private func syncDisplayCache(_ displayID: String) {
        guard !stopped, !displayID.isEmpty, displayStates[displayID] != nil else { return }
        displayStates[displayID]?.cache = store.cachedDisplayCache(for: displayID)
        displayStates[displayID]?.mappings = store.cachedMappings(for: displayID)
    }

    private func brightnessControl(for target: SmartScreenSnapshot) -> SmartControl? {
        if store.isSoftwareDimming(displayID: target.id) {
            return .softwareBrightness
        }
        if target.vendor == AppleDisplayServices.appleVendorID {
            if displayStates[target.id]?.appleBrightnessPercent != nil {
                return .appleBrightness
            }
            // Native passthrough for unsupported Apple external displays.
            return nil
        }
        guard let cache = displayStates[target.id]?.cache,
              SmartTargetResolver.continuousReading(code: 0x10, cache: cache) != nil else {
            return nil
        }
        return .brightnessDDC
    }

    private func makeBrightnessSlider(displayID: String) -> ((Int) -> Void)? {
        guard let snapshot = screenSnapshots.first(where: { $0.id == displayID && !$0.isBuiltin }),
              brightnessControl(for: snapshot) != nil else {
            return nil
        }
        return { [weak self] percent in
            Task { @MainActor in
                self?.handleSliderChange(displayID: displayID, control: .brightnessDDC, percent: percent)
            }
        }
    }

    private func makeVolumeSlider(displayID: String) -> ((Int) -> Void)? {
        guard let state = displayStates[displayID],
              SmartTargetResolver.continuousReading(code: 0x62, cache: state.cache) != nil else {
            return nil
        }
        return { [weak self] percent in
            Task { @MainActor in
                self?.handleSliderChange(displayID: displayID, control: .volumeDDC, percent: percent)
            }
        }
    }

    private func showStoreFeedback(
        displayID: String,
        title: String,
        symbol: String,
        value: Int?,
        detail: String?,
        isError: Bool
    ) {
        guard !stopped, let screen = liveScreen(for: displayID) else { return }
        let onChange: ((Int) -> Void)? = (!isError && value != nil)
            ? makeBrightnessSlider(displayID: displayID)
            : nil
        showHUD(
            screen: screen,
            title: title,
            symbol: symbol,
            value: value,
            detail: detail,
            onChange: onChange
        )
    }

    private func showHUD(
        screen: NSScreen,
        title: String,
        symbol: String,
        value: Int?,
        detail: String?,
        onChange: ((Int) -> Void)?
    ) {
        SmartHUD.shared.show(
            screen: screen,
            title: title,
            symbol: symbol,
            value: value,
            detail: detail,
            onChange: onChange
        )
    }

    private func liveScreen(for displayID: String) -> NSScreen? {
        guard !displayID.isEmpty else { return nil }
        return NSScreen.screens.first { Monitor.externalID($0) == displayID }
    }

    private static func captureScreenSnapshots() -> [SmartScreenSnapshot] {
        NSScreen.screens.compactMap { screen in
            guard let displayID = screen.deviceDescription[.init("NSScreenNumber")] as? UInt32 else {
                return nil
            }
            let isBuiltin = CGDisplayIsBuiltin(displayID) != 0
            let vendor = CGDisplayVendorNumber(displayID)
            let id: String
            if !isBuiltin, let uuid = CGDisplayCreateUUIDFromDisplayID(displayID)?.takeRetainedValue() {
                id = CFUUIDCreateString(nil, uuid) as String
            } else if isBuiltin {
                id = "builtin-\(displayID)"
            } else {
                return nil
            }
            return SmartScreenSnapshot(
                id: id,
                name: screen.localizedName,
                frame: screen.frame,
                isBuiltin: isBuiltin,
                vendor: vendor,
                displayID: displayID
            )
        }
    }

    private static func brightnessSymbol(_ percent: Int) -> String {
        if percent <= 0 { return "sun.min" }
        if percent < 50 { return "sun.min.fill" }
        return "sun.max.fill"
    }

    private static func volumeSymbol(_ percent: Int) -> String {
        if percent <= 0 { return "speaker.slash.fill" }
        if percent < 34 { return "speaker.wave.1.fill" }
        if percent < 67 { return "speaker.wave.2.fill" }
        return "speaker.wave.3.fill"
    }
}
