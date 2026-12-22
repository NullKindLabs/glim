import Carbon
import CoreGraphics
import Foundation
import IOKit.hidsystem

// Pure offline integration checks for SmartTargetResolver, SmartQueue,
// SmartKeyDecoder, SmartKeyRouter, SmartKeyCatalog, SmartBinding,
// SmartAccessibilityWatchPolicy, and SmartKeyStatusPresentation.
//
// Deliberately avoids launching the app, DDC/hardware access, Accessibility
// prompts, CGEventTap creation, live key capture, and UserDefaults mutations.

private var checksRun = 0
private var checksFailed = 0
private var activeTestName = ""

private func recordFailure(_ message: String, file: StaticString = #filePath, line: UInt = #line) {
    checksFailed += 1
    let fileName = (String(describing: file) as NSString).lastPathComponent
    fputs("FAIL [\(activeTestName)] \(fileName):\(line): \(message)\n", stderr)
}

private func expect(_ condition: @autoclosure () -> Bool, _ message: @autoclosure () -> String = "Assertion failed", file: StaticString = #filePath, line: UInt = #line) {
    checksRun += 1
    if !condition() {
        recordFailure(message(), file: file, line: line)
    }
}

private func expectEqual<T: Equatable>(_ actual: T, _ expected: T, _ message: @autoclosure () -> String = "", file: StaticString = #filePath, line: UInt = #line) {
    checksRun += 1
    if actual != expected {
        let extra = message()
        let prefix = extra.isEmpty ? "" : "\(extra): "
        recordFailure("\(prefix)expected \(expected), got \(actual)", file: file, line: line)
    }
}

private func expectNil<T>(_ value: T?, _ message: @autoclosure () -> String = "Expected nil", file: StaticString = #filePath, line: UInt = #line) {
    checksRun += 1
    if let value {
        recordFailure("\(message()): got \(value)", file: file, line: line)
    }
}

private func expectNotNil<T>(_ value: T?, _ message: @autoclosure () -> String = "Expected non-nil", file: StaticString = #filePath, line: UInt = #line) {
    checksRun += 1
    if value == nil {
        recordFailure(message(), file: file, line: line)
    }
}

private func run(_ name: String, _ body: () -> Void) {
    activeTestName = name
    let failuresBefore = checksFailed
    body()
    let status = checksFailed == failuresBefore ? "PASS" : "FAIL"
    print("\(status): \(name)")
}

private func mediaData1(keyType: Int32, keyState: Int, isRepeat: Bool = false) -> Int {
    let typeBits = (UInt64(UInt32(bitPattern: keyType)) & 0xFFFF) << 16
    let stateBits = (UInt64(keyState) & 0xFF) << 8
    let repeatBit: UInt64 = isRepeat ? 0x01 : 0x00
    return Int(bitPattern: UInt(typeBits | stateBits | repeatBit))
}

private func testSmartTargetResolverBasics() {
    expectEqual(SmartTargetResolver.clampedPercent(-10), 0)
    expectEqual(SmartTargetResolver.clampedPercent(0), 0)
    expectEqual(SmartTargetResolver.clampedPercent(57), 57)
    expectEqual(SmartTargetResolver.clampedPercent(145), 100)

    expectEqual(SmartTargetResolver.steppedPercent(from: 95, delta: 10), 100)
    expectEqual(SmartTargetResolver.steppedPercent(from: 5, delta: -10), 0)
    expectEqual(SmartTargetResolver.steppedPercent(from: 40, delta: -5), 35)
    expectEqual(SmartTargetResolver.steppedPercent(from: 40, delta: 5), 45)

    expectEqual(SmartTargetResolver.normalizedStep(0), 1)
    expectEqual(SmartTargetResolver.normalizedStep(-5), 1)
    expectEqual(SmartTargetResolver.normalizedStep(5), 5)
    expectEqual(SmartTargetResolver.normalizedStep(200), 100)
}

private func testSmartTargetResolverBuiltinPassthrough() {
    let builtin = SmartScreenSnapshot(
        id: "builtin-1",
        name: "Built-in Retina Display",
        frame: CGRect(x: 0, y: 0, width: 1512, height: 982),
        isBuiltin: true,
        vendor: 0x0610,
        displayID: 1
    )
    let external = SmartScreenSnapshot(
        id: "ext-1",
        name: "Studio Monitor",
        frame: CGRect(x: 1512, y: 0, width: 2560, height: 1440),
        isBuiltin: false,
        vendor: 0x10AC,
        displayID: 2
    )
    let namelessExternal = SmartScreenSnapshot(
        id: "",
        name: "Unidentified",
        frame: CGRect(x: 4072, y: 0, width: 1920, height: 1080),
        isBuiltin: false,
        vendor: 0x10AC,
        displayID: 3
    )
    let screens = [builtin, external, namelessExternal]

    // Cursor over built-in display passes through even when an external display is selected.
    expectNil(SmartTargetResolver.target(
        for: .brightnessUp,
        cursorPoint: CGPoint(x: 500, y: 500),
        cursorEnabled: true,
        selectedID: external.id,
        screens: screens
    ))

    // Cursor over external display targets it.
    expectEqual(SmartTargetResolver.target(
        for: .brightnessDown,
        cursorPoint: CGPoint(x: 2000, y: 700),
        cursorEnabled: true,
        selectedID: builtin.id,
        screens: screens
    ), external)

    // Cursor outside all screens returns nil when following cursor.
    expectNil(SmartTargetResolver.target(
        for: .volumeUp,
        cursorPoint: CGPoint(x: 9000, y: 9000),
        cursorEnabled: true,
        selectedID: external.id,
        screens: screens
    ))

    // Cursor over external display with empty ID returns nil.
    expectNil(SmartTargetResolver.target(
        for: .brightnessUp,
        cursorPoint: CGPoint(x: 4500, y: 500),
        cursorEnabled: true,
        selectedID: external.id,
        screens: screens
    ))

    // Explicit selection of built-in display passes through.
    expectNil(SmartTargetResolver.target(
        for: .brightnessUp,
        cursorPoint: CGPoint(x: 2000, y: 700),
        cursorEnabled: false,
        selectedID: builtin.id,
        screens: screens
    ))

    // Empty selectedID with cursor follow disabled returns nil.
    expectNil(SmartTargetResolver.target(
        for: .brightnessUp,
        cursorPoint: CGPoint(x: 2000, y: 700),
        cursorEnabled: false,
        selectedID: "",
        screens: screens
    ))

    // Explicit selection of external display ignores cursor on built-in display.
    expectEqual(SmartTargetResolver.target(
        for: .fineUp,
        cursorPoint: CGPoint(x: 200, y: 200),
        cursorEnabled: false,
        selectedID: external.id,
        screens: screens
    ), external)
}

private func testSmartTargetResolverNegativeCoordinates() {
    let primary = SmartScreenSnapshot(
        id: "builtin-1",
        name: "Built-in",
        frame: CGRect(x: 0, y: 0, width: 1512, height: 982),
        isBuiltin: true
    )
    let leftExt = SmartScreenSnapshot(
        id: "ext-left",
        name: "Left Display",
        frame: CGRect(x: -1920, y: -200, width: 1920, height: 1080),
        isBuiltin: false
    )
    let lowerBuiltin = SmartScreenSnapshot(
        id: "builtin-neg",
        name: "Lower Built-in",
        frame: CGRect(x: 0, y: -900, width: 1440, height: 900),
        isBuiltin: true
    )
    let screens = [primary, leftExt, lowerBuiltin]

    expectEqual(SmartTargetResolver.screenUnderCursor(point: CGPoint(x: -960, y: -50), screens: screens), leftExt)
    expectEqual(SmartTargetResolver.screenUnderCursor(point: CGPoint(x: -1920, y: -200), screens: screens), leftExt)
    // CGRect.contains treats maxX/maxY edges as exclusive.
    expectNil(SmartTargetResolver.screenUnderCursor(point: CGPoint(x: -1, y: 880), screens: screens))
    expectEqual(SmartTargetResolver.screenUnderCursor(point: CGPoint(x: -1, y: 879), screens: screens), leftExt)

    expectEqual(SmartTargetResolver.target(
        for: .brightnessUp,
        cursorPoint: CGPoint(x: -100, y: -150),
        cursorEnabled: true,
        selectedID: "",
        screens: screens
    ), leftExt)

    // Built-in display placed at negative coordinates still passes through.
    expectNil(SmartTargetResolver.target(
        for: .brightnessDown,
        cursorPoint: CGPoint(x: 200, y: -500),
        cursorEnabled: true,
        selectedID: leftExt.id,
        screens: screens
    ))
}

private func testSmartTargetResolverLinkedAndDisconnect() {
    let builtin = SmartScreenSnapshot(
        id: "builtin-1",
        name: "Built-in",
        frame: CGRect(x: 0, y: 0, width: 1512, height: 982),
        isBuiltin: true
    )
    let extA = SmartScreenSnapshot(
        id: "ext-a",
        name: "Monitor A",
        frame: CGRect(x: 1512, y: 0, width: 2560, height: 1440),
        isBuiltin: false
    )
    let extB = SmartScreenSnapshot(
        id: "ext-b",
        name: "Monitor B",
        frame: CGRect(x: -2560, y: 0, width: 2560, height: 1440),
        isBuiltin: false
    )
    let extC = SmartScreenSnapshot(
        id: "ext-c",
        name: "Monitor C",
        frame: CGRect(x: 4072, y: 0, width: 1920, height: 1080),
        isBuiltin: false
    )
    let allScreens = [builtin, extA, extB, extC]

    // Linked actions must never resolve to a single target via target(for:...).
    expectNil(SmartTargetResolver.target(
        for: .linkedDown,
        cursorPoint: CGPoint(x: 2000, y: 500),
        cursorEnabled: true,
        selectedID: extA.id,
        screens: allScreens
    ))
    expectNil(SmartTargetResolver.target(
        for: .linkedUp,
        cursorPoint: CGPoint(x: 2000, y: 500),
        cursorEnabled: false,
        selectedID: extA.id,
        screens: allScreens
    ))

    // Empty linked set yields empty targets.
    expectEqual(SmartTargetResolver.linkedTargets(linkedIDs: [], screens: allScreens), [])

    // Built-in IDs and disconnected IDs are excluded while connected externals stay in screen order.
    let linkedIDs: Set<String> = ["builtin-1", "ext-a", "ext-c", "ext-disconnected"]
    expectEqual(SmartTargetResolver.linkedTargets(linkedIDs: linkedIDs, screens: allScreens), [extA, extC])

    // Simulate disconnecting ext-c.
    let afterDisconnect = [builtin, extA, extB]
    expectEqual(SmartTargetResolver.linkedTargets(linkedIDs: linkedIDs, screens: afterDisconnect), [extA])

    // Simulate disconnecting all linked external displays.
    expectEqual(SmartTargetResolver.linkedTargets(linkedIDs: linkedIDs, screens: [builtin, extB]), [])
}

private func testSmartTargetResolverContinuousAndMute() {
    var cache = DisplayCache()
    cache.readings[0x10] = Reading(value: 50, max: 100)
    cache.readings[0x62] = Reading(value: 0, max: 0)   // Invalid zero max
    cache.readings[0x12] = Reading(value: 120, max: 100) // Out of range
    cache.readings[0x13] = Reading(value: -1, max: 100)  // Negative value
    cache.readings[0x14] = Reading(value: 5, max: 11)    // Discrete code

    expectEqual(SmartTargetResolver.continuousReading(code: 0x10, cache: cache), Reading(value: 50, max: 100))
    expectNil(SmartTargetResolver.continuousReading(code: 0x62, cache: cache))
    expectNil(SmartTargetResolver.continuousReading(code: 0x12, cache: cache))
    expectNil(SmartTargetResolver.continuousReading(code: 0x13, cache: cache))
    expectNil(SmartTargetResolver.continuousReading(code: 0x14, cache: cache))
    expectNil(SmartTargetResolver.continuousReading(code: 0x8D, cache: cache))
    expectNil(SmartTargetResolver.continuousReading(code: 0x16, cache: cache))

    // Missing mute reading.
    expectNil(SmartTargetResolver.muteCapability(cache: cache, mapping: nil))

    // Standard MCCS mute (1 = muted, 2 = unmuted).
    var mccsCache = DisplayCache()
    mccsCache.capabilities[0x8D] = [1, 2]
    mccsCache.readings[0x8D] = Reading(value: 2, max: 2)
    mccsCache.muteEncoding = .mccs
    let mccsCap = SmartTargetResolver.muteCapability(cache: mccsCache, mapping: nil)
    expectNotNil(mccsCap)
    expectEqual(mccsCap?.encoding, .mccs)
    expectEqual(mccsCap?.mutedValue, 1)
    expectEqual(SmartTargetResolver.nextMuteValue(current: 1, encoding: .mccs), 2)
    expectEqual(SmartTargetResolver.nextMuteValue(current: 2, encoding: .mccs), 1)
    expectNil(SmartTargetResolver.nextMuteValue(current: 0, encoding: .mccs))
    expectNil(SmartTargetResolver.nextMuteValue(current: 3, encoding: .mccs))
    expectEqual(SmartTargetResolver.isMuted(value: 1, encoding: .mccs), true)
    expectEqual(SmartTargetResolver.isMuted(value: 2, encoding: .mccs), false)
    expectNil(SmartTargetResolver.isMuted(value: 0, encoding: .mccs))

    // MCCS with invalid current reading (0) fails capability check.
    var badMccsCache = DisplayCache()
    badMccsCache.readings[0x8D] = Reading(value: 0, max: 2)
    badMccsCache.muteEncoding = .mccs
    expectNil(SmartTargetResolver.muteCapability(cache: badMccsCache, mapping: nil))

    // Binary mute with confirmed mutedValue = 0.
    var binZeroCache = DisplayCache()
    binZeroCache.capabilities[0x8D] = [0, 1]
    binZeroCache.readings[0x8D] = Reading(value: 1, max: 1)
    binZeroCache.muteEncoding = .binary(mutedValue: 0)
    let binZeroCap = SmartTargetResolver.muteCapability(cache: binZeroCache, mapping: nil)
    expectNotNil(binZeroCap)
    expectEqual(binZeroCap?.encoding, .binary(mutedValue: 0))
    expectEqual(binZeroCap?.mutedValue, 0)
    expectEqual(SmartTargetResolver.nextMuteValue(current: 0, encoding: .binary(mutedValue: 0)), 1)
    expectEqual(SmartTargetResolver.nextMuteValue(current: 1, encoding: .binary(mutedValue: 0)), 0)
    expectNil(SmartTargetResolver.nextMuteValue(current: 2, encoding: .binary(mutedValue: 0)))
    expectEqual(SmartTargetResolver.isMuted(value: 0, encoding: .binary(mutedValue: 0)), true)
    expectEqual(SmartTargetResolver.isMuted(value: 1, encoding: .binary(mutedValue: 0)), false)
    expectNil(SmartTargetResolver.isMuted(value: 2, encoding: .binary(mutedValue: 0)))

    // Binary mute with confirmed mutedValue = 1.
    var binOneCache = DisplayCache()
    binOneCache.readings[0x8D] = Reading(value: 0, max: 1)
    binOneCache.muteEncoding = .binary(mutedValue: 1)
    let binOneCap = SmartTargetResolver.muteCapability(cache: binOneCache, mapping: nil)
    expectNotNil(binOneCap)
    expectEqual(binOneCap?.mutedValue, 1)
    expectEqual(SmartTargetResolver.isMuted(value: 1, encoding: .binary(mutedValue: 1)), true)
    expectEqual(SmartTargetResolver.isMuted(value: 0, encoding: .binary(mutedValue: 1)), false)

    // Unconfirmed binary mute (mutedValue == nil) must be refused.
    var unconfirmedBinCache = DisplayCache()
    unconfirmedBinCache.capabilities[0x8D] = [0, 1]
    unconfirmedBinCache.readings[0x8D] = Reading(value: 0, max: 1)
    expectNil(SmartTargetResolver.muteCapability(cache: unconfirmedBinCache, mapping: nil))
    expectNil(SmartTargetResolver.nextMuteValue(current: 0, encoding: .binary(mutedValue: nil)))
    expectNil(SmartTargetResolver.isMuted(value: 0, encoding: .binary(mutedValue: nil)))

    // Out-of-range mutedValue (e.g., 2) must be refused.
    expectNil(SmartTargetResolver.nextMuteValue(current: 0, encoding: .binary(mutedValue: 2)))
    expectNil(SmartTargetResolver.isMuted(value: 0, encoding: .binary(mutedValue: 2)))
}

private func testSmartQueueCoalescingAndHolds() {
    var queue = SmartQueue()
    let brightA = SmartCommandKey(displayID: "ext-a", control: .brightnessDDC)
    let volA = SmartCommandKey(displayID: "ext-a", control: .volumeDDC)
    let brightB = SmartCommandKey(displayID: "ext-b", control: .brightnessDDC)
    let appleA = SmartCommandKey(displayID: "ext-a", control: .appleBrightness)
    let muteA = SmartCommandKey(displayID: "ext-a", control: .muteDDC)

    expect(queue.isEmpty)

    // Zero delta on empty queue is a no-op.
    queue.enqueueRelative(brightA, delta: 0, generation: 1, expectedStoreGeneration: 10)
    expect(queue.isEmpty)

    // Rapid holds coalesce relative deltas.
    queue.enqueueRelative(brightA, delta: 5, generation: 1, expectedStoreGeneration: 10, isLinked: false, isFine: true)
    queue.enqueueRelative(brightA, delta: 5, generation: 1, expectedStoreGeneration: 10, isLinked: true, isFine: true)
    queue.enqueueRelative(brightA, delta: 5, generation: 1, expectedStoreGeneration: 10, isLinked: false, isFine: false)
    expectEqual(queue.pendingCount, 1)
    expectEqual(queue.pendingValue(for: brightA), .relative(delta: 15))
    expectEqual(queue.pending[brightA]?.isLinked, true, "isLinked should OR across coalesced commands")
    expectEqual(queue.pending[brightA]?.isFine, false, "isFine should AND across coalesced commands")

    // Opposing delta cancels out and drops the entry.
    queue.enqueueRelative(brightA, delta: -15, generation: 1, expectedStoreGeneration: 10)
    expectEqual(queue.pendingCount, 0)
    expectNil(queue.pendingValue(for: brightA))
    expect(queue.isEmpty)

    // Rapid absolute writes coalesce to the latest value without duplicating order.
    queue.enqueueAbsolute(volA, value: 20, generation: 1, expectedStoreGeneration: 10)
    queue.enqueueAbsolute(brightA, value: 40, generation: 1, expectedStoreGeneration: 10)
    queue.enqueueAbsolute(volA, value: 55, generation: 1, expectedStoreGeneration: 10)
    expectEqual(queue.pendingCount, 2)
    expectEqual(queue.pendingValue(for: volA), .absolute(55))
    expectEqual(queue.pendingValue(for: brightA), .absolute(40))

    // Relative delta applied onto pending absolute clamps to bounds.
    queue.enqueueRelative(volA, delta: 80, bounds: 0...100, generation: 1, expectedStoreGeneration: 10)
    expectEqual(queue.pendingValue(for: volA), .absolute(100))
    queue.enqueueRelative(volA, delta: -150, bounds: 0...100, generation: 1, expectedStoreGeneration: 10)
    expectEqual(queue.pendingValue(for: volA), .absolute(0))

    // First-enqueued key stays first in order even after coalesced update.
    let first = queue.dequeueNext { $0.control.isDDC }
    expectEqual(first?.key, volA)
    expectEqual(first?.value, .absolute(0))
    expectEqual(queue.inFlightCount, 1)
    expect(queue.hasInFlight { $0.control.isDDC })
    expect(!queue.hasInFlight { $0.control == .appleBrightness })

    // Cannot dequeue the same key while in-flight, even after new rapid hold arrives.
    queue.enqueueRelative(volA, delta: 5, generation: 1, expectedStoreGeneration: 10)
    queue.enqueueRelative(volA, delta: 5, generation: 1, expectedStoreGeneration: 10)
    expectEqual(queue.pendingValue(for: volA), .relative(delta: 10))
    expectNil(queue.dequeueNext { $0 == volA })

    // Finish with stale sequence does not release in-flight slot.
    if let first {
        queue.finish(volA, sequence: first.sequence + 999)
        expectEqual(queue.inFlightCount, 1)
        queue.finish(volA, sequence: first.sequence)
        expectEqual(queue.inFlightCount, 0)
    }

    // Apple queue predicate stays isolated from DDC commands.
    queue.enqueueAbsolute(appleA, value: 60, generation: 1, expectedStoreGeneration: nil)
    let nextApple = queue.dequeueNext { $0.control == .appleBrightness }
    expectEqual(nextApple?.key, appleA)
    expectEqual(nextApple?.value, .absolute(60))

    // Mute toggle coalescing: 2x cancels, 3x leaves one pending; relative does not corrupt muteToggle.
    queue.enqueueMuteToggle(muteA, generation: 1, expectedStoreGeneration: 10)
    expectEqual(queue.pendingValue(for: muteA), .muteToggle)
    queue.enqueueRelative(muteA, delta: 5, generation: 1, expectedStoreGeneration: 10)
    expectEqual(queue.pendingValue(for: muteA), .muteToggle)
    queue.enqueueMuteToggle(muteA, generation: 1, expectedStoreGeneration: 10)
    expectNil(queue.pendingValue(for: muteA))
    queue.enqueueMuteToggle(muteA, generation: 1, expectedStoreGeneration: 10)
    expectEqual(queue.pendingValue(for: muteA), .muteToggle)

    // Invalidate one display without dropping another display's work.
    queue.enqueueAbsolute(brightB, value: 75, generation: 1, expectedStoreGeneration: nil)
    queue.invalidate(displayID: "ext-a")
    expectNil(queue.pendingValue(for: brightA))
    expectNil(queue.pendingValue(for: volA))
    expectNil(queue.pendingValue(for: muteA))
    expect(!queue.hasInFlight { $0.displayID == "ext-a" })
    expectEqual(queue.pendingValue(for: brightB), .absolute(75))

    queue.invalidateAll()
    expect(queue.isEmpty)
}

private func testSmartKeyDecoder() {
    // Modifier mapping ignores non-Carbon flags (caps lock, numpad, secondary Fn).
    let flags: CGEventFlags = [.maskCommand, .maskShift, .maskAlphaShift, .maskNumericPad, .maskSecondaryFn]
    expectEqual(SmartKeyDecoder.carbonModifiers(from: flags), UInt32(cmdKey | shiftKey))
    expectEqual(SmartKeyDecoder.carbonModifiers(from: [.maskControl, .maskAlternate]), UInt32(controlKey | optionKey))
    expectEqual(SmartKeyDecoder.carbonModifiers(from: []), 0)

    // Media key virtual key code mapping.
    expectEqual(SmartKeyDecoder.virtualKeyCode(forMediaKey: Int32(NX_KEYTYPE_BRIGHTNESS_DOWN)), UInt16(kVK_F1))
    expectEqual(SmartKeyDecoder.virtualKeyCode(forMediaKey: Int32(NX_KEYTYPE_BRIGHTNESS_UP)), UInt16(kVK_F2))
    expectEqual(SmartKeyDecoder.virtualKeyCode(forMediaKey: Int32(NX_KEYTYPE_MUTE)), UInt16(kVK_F10))
    expectEqual(SmartKeyDecoder.virtualKeyCode(forMediaKey: Int32(NX_KEYTYPE_SOUND_DOWN)), UInt16(kVK_F11))
    expectEqual(SmartKeyDecoder.virtualKeyCode(forMediaKey: Int32(NX_KEYTYPE_SOUND_UP)), UInt16(kVK_F12))
    expectNil(SmartKeyDecoder.virtualKeyCode(forMediaKey: Int32(NX_KEYTYPE_PLAY)))

    // System-defined media key down, repeat, and up.
    let decodedDown = SmartKeyDecoder.decodeSystemDefined(
        subtype: SmartKeyDecoder.auxControlButtonsSubtype,
        data1: mediaData1(keyType: Int32(NX_KEYTYPE_BRIGHTNESS_UP), keyState: SmartKeyDecoder.nxKeyDown, isRepeat: false),
        flags: [.maskShift]
    )
    expectEqual(decodedDown, DecodedSmartKeyEvent(
        source: .media(Int32(NX_KEYTYPE_BRIGHTNESS_UP)),
        keyCode: UInt16(kVK_F2),
        modifiers: UInt32(shiftKey),
        phase: .down(isRepeat: false)
    ))

    let decodedRepeat = SmartKeyDecoder.decodeSystemDefined(
        subtype: SmartKeyDecoder.auxControlButtonsSubtype,
        data1: mediaData1(keyType: Int32(NX_KEYTYPE_SOUND_DOWN), keyState: SmartKeyDecoder.nxKeyDown, isRepeat: true),
        flags: []
    )
    expectEqual(decodedRepeat, DecodedSmartKeyEvent(
        source: .media(Int32(NX_KEYTYPE_SOUND_DOWN)),
        keyCode: UInt16(kVK_F11),
        modifiers: 0,
        phase: .down(isRepeat: true)
    ))

    let decodedUp = SmartKeyDecoder.decodeSystemDefined(
        subtype: SmartKeyDecoder.auxControlButtonsSubtype,
        data1: mediaData1(keyType: Int32(NX_KEYTYPE_MUTE), keyState: SmartKeyDecoder.nxKeyUp),
        flags: [.maskAlternate]
    )
    expectEqual(decodedUp, DecodedSmartKeyEvent(
        source: .media(Int32(NX_KEYTYPE_MUTE)),
        keyCode: UInt16(kVK_F10),
        modifiers: UInt32(optionKey),
        phase: .up
    ))

    // Wrong subtype, unmapped media key, and unknown key state return nil.
    expectNil(SmartKeyDecoder.decodeSystemDefined(
        subtype: SmartKeyDecoder.auxControlButtonsSubtype + 1,
        data1: mediaData1(keyType: Int32(NX_KEYTYPE_BRIGHTNESS_UP), keyState: SmartKeyDecoder.nxKeyDown),
        flags: []
    ))
    expectNil(SmartKeyDecoder.decodeSystemDefined(
        subtype: SmartKeyDecoder.auxControlButtonsSubtype,
        data1: mediaData1(keyType: Int32(NX_KEYTYPE_PLAY), keyState: SmartKeyDecoder.nxKeyDown),
        flags: []
    ))
    expectNil(SmartKeyDecoder.decodeSystemDefined(
        subtype: SmartKeyDecoder.auxControlButtonsSubtype,
        data1: mediaData1(keyType: Int32(NX_KEYTYPE_BRIGHTNESS_DOWN), keyState: 0x05),
        flags: []
    ))

    // Regular key events and bounds validation.
    expectEqual(
        SmartKeyDecoder.decodeKeyEvent(isDown: true, isRepeat: false, rawKeyCode: Int64(kVK_F1), flags: [.maskAlternate]),
        DecodedSmartKeyEvent(source: .key(UInt16(kVK_F1)), keyCode: UInt16(kVK_F1), modifiers: UInt32(optionKey), phase: .down(isRepeat: false))
    )
    expectEqual(
        SmartKeyDecoder.decodeKeyEvent(isDown: true, isRepeat: true, rawKeyCode: Int64(kVK_F1), flags: [.maskShift]),
        DecodedSmartKeyEvent(source: .key(UInt16(kVK_F1)), keyCode: UInt16(kVK_F1), modifiers: UInt32(shiftKey), phase: .down(isRepeat: true))
    )
    expectEqual(
        SmartKeyDecoder.decodeKeyEvent(isDown: false, isRepeat: false, rawKeyCode: Int64(kVK_F1), flags: []),
        DecodedSmartKeyEvent(source: .key(UInt16(kVK_F1)), keyCode: UInt16(kVK_F1), modifiers: 0, phase: .up)
    )
    expectNil(SmartKeyDecoder.decodeKeyEvent(isDown: true, isRepeat: false, rawKeyCode: -1, flags: []))
    expectNil(SmartKeyDecoder.decodeKeyEvent(isDown: true, isRepeat: false, rawKeyCode: Int64(UInt16.max) + 1, flags: []))
}

private func testSmartKeyRouter() {
    let defaults = SmartKeyCatalog.defaultBindings
    var router = SmartKeyRouter()

    // Both groups disabled: no active bindings, all events pass through.
    router.configure(brightnessEnabled: false, volumeEnabled: false, bindings: defaults)
    expect(!router.hasActiveBindings)
    var calls: [String] = []
    let f1Down = DecodedSmartKeyEvent(source: .key(UInt16(kVK_F1)), keyCode: UInt16(kVK_F1), modifiers: 0, phase: .down(isRepeat: false))
    expectEqual(router.route(f1Down) { calls.append($0); return true }, .passThrough)
    expectEqual(calls, [])

    // Brightness enabled, volume disabled.
    router.configure(brightnessEnabled: true, volumeEnabled: false, bindings: defaults)
    expect(router.hasActiveBindings)

    // Modifiers distinguish brightnessDown, fineDown, linkedDown; unbound modifier passes through.
    let f1Shift = DecodedSmartKeyEvent(source: .key(UInt16(kVK_F1)), keyCode: UInt16(kVK_F1), modifiers: UInt32(shiftKey), phase: .down(isRepeat: false))
    let f1Opt = DecodedSmartKeyEvent(source: .key(UInt16(kVK_F1)), keyCode: UInt16(kVK_F1), modifiers: UInt32(optionKey), phase: .down(isRepeat: false))
    let f1Cmd = DecodedSmartKeyEvent(source: .key(UInt16(kVK_F1)), keyCode: UInt16(kVK_F1), modifiers: UInt32(cmdKey), phase: .down(isRepeat: false))
    let f1Up = DecodedSmartKeyEvent(source: .key(UInt16(kVK_F1)), keyCode: UInt16(kVK_F1), modifiers: 0, phase: .up)

    expectEqual(router.route(f1Shift) { calls.append($0); return true }, .suppress)
    expectEqual(calls, [SmartKeyAction.fineDown])
    expectEqual(router.route(f1Up) { calls.append($0); return true }, .suppress)
    // After key-up, an extra unmatched key-up passes through.
    expectEqual(router.route(f1Up) { calls.append($0); return true }, .passThrough)

    calls.removeAll()
    expectEqual(router.route(f1Opt) { calls.append($0); return true }, .suppress)
    expectEqual(calls, [SmartKeyAction.linkedDown])
    expectEqual(router.route(f1Up) { calls.append($0); return true }, .suppress)

    calls.removeAll()
    expectEqual(router.route(f1Cmd) { calls.append($0); return true }, .passThrough)
    expectEqual(calls, [])

    // Volume disabled passes through F10/F11/F12.
    let f11Down = DecodedSmartKeyEvent(source: .key(UInt16(kVK_F11)), keyCode: UInt16(kVK_F11), modifiers: 0, phase: .down(isRepeat: false))
    expectEqual(router.route(f11Down) { calls.append($0); return true }, .passThrough)
    expectEqual(calls, [])

    // Handler returning false (e.g., built-in display passthrough) passes down, repeat, and up.
    let mediaDown = DecodedSmartKeyEvent(source: .media(Int32(NX_KEYTYPE_BRIGHTNESS_DOWN)), keyCode: UInt16(kVK_F1), modifiers: 0, phase: .down(isRepeat: false))
    let mediaRepeat = DecodedSmartKeyEvent(source: .media(Int32(NX_KEYTYPE_BRIGHTNESS_DOWN)), keyCode: UInt16(kVK_F1), modifiers: 0, phase: .down(isRepeat: true))
    let mediaUp = DecodedSmartKeyEvent(source: .media(Int32(NX_KEYTYPE_BRIGHTNESS_DOWN)), keyCode: UInt16(kVK_F1), modifiers: 0, phase: .up)

    calls.removeAll()
    expectEqual(router.route(mediaDown) { calls.append($0); return false }, .passThrough)
    expectEqual(calls, [SmartKeyAction.brightnessDown])
    expectEqual(router.route(mediaRepeat) { calls.append($0); return true }, .passThrough)
    expectEqual(router.route(mediaUp) { calls.append($0); return true }, .passThrough)
    expectEqual(calls, [SmartKeyAction.brightnessDown])

    // Repeat while consumed re-fires action; returning false on repeat transitions to swallowOnly.
    calls.removeAll()
    expectEqual(router.route(mediaDown) { calls.append($0); return true }, .suppress)
    expectEqual(router.route(mediaRepeat) { calls.append($0); return true }, .suppress)
    expectEqual(router.route(mediaRepeat) { calls.append($0); return false }, .suppress)
    expectEqual(router.consumedKeys[mediaDown.source], .swallowOnly)
    // Subsequent repeat stays suppressed without invoking handler.
    expectEqual(router.route(mediaRepeat) { calls.append($0); return true }, .suppress)
    expectEqual(calls, [SmartKeyAction.brightnessDown, SmartKeyAction.brightnessDown, SmartKeyAction.brightnessDown])
    // Matching key-up is suppressed and clears state.
    expectEqual(router.route(mediaUp) { calls.append($0); return true }, .suppress)
    expectNil(router.consumedKeys[mediaDown.source])

    // Separate sources (.media vs .key) track independently.
    expectEqual(router.route(mediaDown) { _ in true }, .suppress)
    expectEqual(router.route(f1Up) { _ in true }, .passThrough)
    expectNotNil(router.consumedKeys[mediaDown.source])
    expectEqual(router.route(mediaUp) { _ in true }, .suppress)

    // Mute repeat must suppress without re-toggling.
    router.configure(brightnessEnabled: true, volumeEnabled: true, bindings: defaults)
    let muteDown = DecodedSmartKeyEvent(source: .media(Int32(NX_KEYTYPE_MUTE)), keyCode: UInt16(kVK_F10), modifiers: 0, phase: .down(isRepeat: false))
    let muteRepeat = DecodedSmartKeyEvent(source: .media(Int32(NX_KEYTYPE_MUTE)), keyCode: UInt16(kVK_F10), modifiers: 0, phase: .down(isRepeat: true))
    let muteUp = DecodedSmartKeyEvent(source: .media(Int32(NX_KEYTYPE_MUTE)), keyCode: UInt16(kVK_F10), modifiers: 0, phase: .up)

    calls.removeAll()
    expectEqual(router.route(muteDown) { calls.append($0); return true }, .suppress)
    expectEqual(router.route(muteRepeat) { calls.append($0); return true }, .suppress)
    expectEqual(router.route(muteRepeat) { calls.append($0); return true }, .suppress)
    expectEqual(calls, [SmartKeyAction.mute])
    expectEqual(router.route(muteUp) { calls.append($0); return true }, .suppress)
    expectEqual(calls, [SmartKeyAction.mute])

    // Disabling a group while a key is held switches consumed state to swallowOnly.
    calls.removeAll()
    expectEqual(router.route(mediaDown) { calls.append($0); return true }, .suppress)
    router.configure(brightnessEnabled: false, volumeEnabled: true, bindings: defaults)
    expectEqual(router.consumedKeys[mediaDown.source], .swallowOnly)
    expectEqual(router.route(mediaRepeat) { calls.append($0); return true }, .suppress)
    expectEqual(calls, [SmartKeyAction.brightnessDown])
    expectEqual(router.route(mediaUp) { calls.append($0); return true }, .suppress)
    expectNil(router.consumedKeys[mediaDown.source])

    // clearConsumedKeys releases held tracking.
    router.configure(brightnessEnabled: true, volumeEnabled: true, bindings: defaults)
    expectEqual(router.route(mediaDown) { _ in true }, .suppress)
    router.clearConsumedKeys()
    expectEqual(router.route(mediaUp) { _ in true }, .passThrough)

    // Brightness wins deterministically if custom bindings collide across enabled groups.
    var colliding = defaults
    colliding[SmartKeyAction.volumeUp] = defaults[SmartKeyAction.brightnessUp]
    router.configure(brightnessEnabled: true, volumeEnabled: true, bindings: colliding)
    let f2Down = DecodedSmartKeyEvent(source: .key(UInt16(kVK_F2)), keyCode: UInt16(kVK_F2), modifiers: 0, phase: .down(isRepeat: false))
    calls.removeAll()
    expectEqual(router.route(f2Down) { calls.append($0); return true }, .suppress)
    expectEqual(calls, [SmartKeyAction.brightnessUp])
}

private func testSmartKeyCatalogDefaultsAndConflicts() {
    let actions = SmartKeyCatalog.actions
    let defaults = SmartKeyCatalog.defaultBindings

    // 10 core actions + 9 positional favourite slots.
    expectEqual(actions.count, 19)
    expectEqual(defaults.count, 19)

    // Every action has a default and every group is listed in groupOrder.
    let knownGroups = Set(SmartKeyCatalog.groupOrder)
    for spec in actions {
        expectNotNil(defaults[spec.key], "Missing default for \(spec.key)")
        expect(knownGroups.contains(spec.group), "Unknown group \(spec.group) for \(spec.key)")
    }

    // All defaults are distinct and pass validate() with zero errors.
    var seen = Set<SmartBinding>()
    for spec in actions {
        guard let binding = defaults[spec.key] else { continue }
        expect(!seen.contains(binding.normalized), "Duplicate default binding \(binding.displayString)")
        seen.insert(binding.normalized)
        expectNil(SmartKeyCatalog.validate(binding, for: spec.key, in: defaults), "Default \(spec.key) failed validation")
    }

    // Verify expected default chords.
    let ctrlOpt = UInt32(controlKey | optionKey)
    expectEqual(defaults[SmartKeyAction.brightnessDown], SmartBinding(keyCode: UInt16(kVK_F1), modifiers: 0))
    expectEqual(defaults[SmartKeyAction.brightnessUp], SmartBinding(keyCode: UInt16(kVK_F2), modifiers: 0))
    expectEqual(defaults[SmartKeyAction.fineDown], SmartBinding(keyCode: UInt16(kVK_F1), modifiers: UInt32(shiftKey)))
    expectEqual(defaults[SmartKeyAction.fineUp], SmartBinding(keyCode: UInt16(kVK_F2), modifiers: UInt32(shiftKey)))
    expectEqual(defaults[SmartKeyAction.linkedDown], SmartBinding(keyCode: UInt16(kVK_F1), modifiers: UInt32(optionKey)))
    expectEqual(defaults[SmartKeyAction.linkedUp], SmartBinding(keyCode: UInt16(kVK_F2), modifiers: UInt32(optionKey)))
    expectEqual(defaults[SmartKeyAction.mute], SmartBinding(keyCode: UInt16(kVK_F10), modifiers: 0))
    expectEqual(defaults[SmartKeyAction.volumeDown], SmartBinding(keyCode: UInt16(kVK_F11), modifiers: 0))
    expectEqual(defaults[SmartKeyAction.volumeUp], SmartBinding(keyCode: UInt16(kVK_F12), modifiers: 0))
    expectEqual(defaults[SmartKeyAction.dashboard], SmartBinding(keyCode: UInt16(kVK_Space), modifiers: ctrlOpt))
    for slot in 1...9 {
        expectEqual(
            defaults[SmartKeyAction.favourite(slot)],
            SmartBinding(keyCode: SmartKeyCatalog.slotKeyCodes[slot - 1], modifiers: ctrlOpt)
        )
    }

    // SmartBinding normalization, toggling, and labels.
    let dirty = SmartBinding(keyCode: UInt16(kVK_ANSI_B), modifiers: UInt32(controlKey | cmdKey) | 0xFF00_0000)
    expectEqual(dirty.normalized.modifiers, UInt32(controlKey | cmdKey))
    expectEqual(dirty.displayString, "⌃⌘B")
    expectEqual(dirty.spokenString, "Control Command B")
    expectEqual(dirty.toggling(cmdKey).displayString, "⌃B")
    expectEqual(dirty.toggling(optionKey).displayString, "⌃⌥⌘B")

    // Unmodified modifier restrictions.
    expect(!SmartKeyCatalog.isPrintableOrRestrictedWithoutModifier(SmartBinding(keyCode: UInt16(kVK_F1), modifiers: 0)))
    expect(!SmartKeyCatalog.isPrintableOrRestrictedWithoutModifier(SmartBinding(keyCode: UInt16(kVK_F20), modifiers: 0)))
    expect(SmartKeyCatalog.isPrintableOrRestrictedWithoutModifier(SmartBinding(keyCode: UInt16(kVK_ANSI_A), modifiers: 0)))
    expect(SmartKeyCatalog.isPrintableOrRestrictedWithoutModifier(SmartBinding(keyCode: UInt16(kVK_ANSI_A), modifiers: UInt32(shiftKey))))
    expect(!SmartKeyCatalog.isPrintableOrRestrictedWithoutModifier(SmartBinding(keyCode: UInt16(kVK_ANSI_A), modifiers: UInt32(controlKey))))
    expect(SmartKeyCatalog.isPrintableOrRestrictedWithoutModifier(SmartBinding(keyCode: UInt16(kVK_Space), modifiers: 0)))
    expect(SmartKeyCatalog.isPrintableOrRestrictedWithoutModifier(SmartBinding(keyCode: UInt16(kVK_LeftArrow), modifiers: 0)))
    expect(SmartKeyCatalog.isPrintableOrRestrictedWithoutModifier(SmartBinding(keyCode: 999, modifiers: 0)))

    // Validation errors.
    expectNotNil(SmartKeyCatalog.validate(SmartBinding(keyCode: UInt16(kVK_F5), modifiers: 0), for: "nonexistentAction", in: defaults))
    let printableErr = SmartKeyCatalog.validate(SmartBinding(keyCode: UInt16(kVK_ANSI_A), modifiers: 0), for: SmartKeyAction.brightnessUp, in: defaults)
    expect(printableErr?.contains("typing") == true, "Expected typing interception error, got \(String(describing: printableErr))")

    let navErr = SmartKeyCatalog.validate(SmartBinding(keyCode: UInt16(kVK_UpArrow), modifiers: UInt32(shiftKey)), for: SmartKeyAction.brightnessUp, in: defaults)
    expect(navErr?.contains("navigation") == true, "Expected navigation interception error, got \(String(describing: navErr))")

    // Duplicate chord conflict names both chord and conflicting action title.
    let conflictErr = SmartKeyCatalog.validate(
        SmartBinding(keyCode: UInt16(kVK_F1), modifiers: 0),
        for: SmartKeyAction.brightnessUp,
        in: defaults
    )
    expect(conflictErr?.contains("F1") == true && conflictErr?.contains("Brightness Down") == true,
           "Expected conflict naming F1 and Brightness Down, got \(String(describing: conflictErr))")

    // Dirty extra modifier bits still detect conflicts after normalization.
    let dirtyConflict = SmartBinding(keyCode: UInt16(kVK_Space), modifiers: ctrlOpt | 0x00FF_0000)
    expectNotNil(SmartKeyCatalog.validate(dirtyConflict, for: SmartKeyAction.brightnessUp, in: defaults))

    // Valid custom shortcut passes.
    expectNil(SmartKeyCatalog.validate(SmartBinding(keyCode: UInt16(kVK_ANSI_B), modifiers: UInt32(controlKey | optionKey)), for: SmartKeyAction.brightnessUp, in: defaults))
}

private func testSmartAccessibilityWatchPolicy() {
    let t0 = Date(timeIntervalSince1970: 1_000)
    var policy = SmartAccessibilityWatchPolicy(pollInterval: 1.0, postGrantDuration: 60.0)

    // No continual tracking outside settings by default.
    expect(!policy.shouldRunTimer)
    expect(!policy.isWaitingAfterPrompt)
    expectNil(policy.lastKnownTrusted)

    // Opening settings starts non-prompting timer.
    expect(policy.setSettingsVisible(true, now: t0))
    expect(policy.shouldRunTimer)

    // Initial observation syncs trust without treating unchanged ticks as changes.
    policy.syncObservedTrust(false)
    expectEqual(policy.evaluateCheck(trusted: false, now: t0.addingTimeInterval(1)),
                .init(trustChanged: false, keepTimerRunning: true))

    // Grant while settings visible (even when app is inactive) triggers refresh and keeps watching settings.
    expectEqual(policy.evaluateCheck(trusted: true, now: t0.addingTimeInterval(2)),
                .init(trustChanged: true, keepTimerRunning: true))
    expectEqual(policy.evaluateCheck(trusted: true, now: t0.addingTimeInterval(3)),
                .init(trustChanged: false, keepTimerRunning: true))

    // Revocation while settings visible triggers refresh so tap is torn down.
    expectEqual(policy.evaluateCheck(trusted: false, now: t0.addingTimeInterval(4)),
                .init(trustChanged: true, keepTimerRunning: true))

    // Closing settings with no active post-grant watch stops timer immediately.
    expect(!policy.setSettingsVisible(false, now: t0.addingTimeInterval(5)))
    expect(!policy.shouldRunTimer)

    // Explicit Grant Access returning false (async prompt) starts bounded watch even if settings closed.
    expect(!policy.recordPromptResult(trusted: false, now: t0.addingTimeInterval(10)))
    expect(policy.shouldRunTimer)
    expect(policy.isWaitingAfterPrompt)
    expectEqual(policy.postGrantDeadline, t0.addingTimeInterval(70))

    // Unchanged check before deadline keeps bounded watch alive without refreshing.
    expectEqual(policy.evaluateCheck(trusted: false, now: t0.addingTimeInterval(30)),
                .init(trustChanged: false, keepTimerRunning: true))
    expect(policy.isWaitingAfterPrompt)

    // Granting inside the bounded window triggers refresh AND stops timer since settings is closed.
    expectEqual(policy.evaluateCheck(trusted: true, now: t0.addingTimeInterval(35)),
                .init(trustChanged: true, keepTimerRunning: false))
    expect(!policy.isWaitingAfterPrompt)
    expect(!policy.shouldRunTimer)

    // Bounded window expires cleanly when user does not grant access.
    var expiring = SmartAccessibilityWatchPolicy(pollInterval: 1.0, postGrantDuration: 60.0)
    expiring.syncObservedTrust(false)
    expect(!expiring.recordPromptResult(trusted: false, now: t0))
    expect(expiring.setSettingsVisible(false, now: t0.addingTimeInterval(1)))
    expectEqual(expiring.evaluateCheck(trusted: false, now: t0.addingTimeInterval(59)),
                .init(trustChanged: false, keepTimerRunning: true))
    expectEqual(expiring.evaluateCheck(trusted: false, now: t0.addingTimeInterval(60)),
                .init(trustChanged: false, keepTimerRunning: false))
    expect(!expiring.isWaitingAfterPrompt)
    expect(!expiring.shouldRunTimer)

    // If settings remains visible past bounded deadline, waiting clears while settings watch stays on.
    var stayOpen = SmartAccessibilityWatchPolicy(pollInterval: 1.0, postGrantDuration: 60.0)
    stayOpen.syncObservedTrust(false)
    expect(stayOpen.setSettingsVisible(true, now: t0))
    expect(!stayOpen.recordPromptResult(trusted: false, now: t0))
    expectEqual(stayOpen.evaluateCheck(trusted: false, now: t0.addingTimeInterval(61)),
                .init(trustChanged: false, keepTimerRunning: true))
    expect(!stayOpen.isWaitingAfterPrompt)
    expect(!stayOpen.setSettingsVisible(false, now: t0.addingTimeInterval(62)))

    // Synchronous grant from prompt returns changed=true and does not start post-grant timer.
    var instant = SmartAccessibilityWatchPolicy(pollInterval: 1.0, postGrantDuration: 60.0)
    instant.syncObservedTrust(false)
    expect(instant.recordPromptResult(trusted: true, now: t0))
    expect(!instant.shouldRunTimer)
    expect(!instant.isWaitingAfterPrompt)
    // Prompt returning false on an unknown state should not trigger spurious refresh.
    var unknown = SmartAccessibilityWatchPolicy(pollInterval: 1.0, postGrantDuration: 60.0)
    expect(!unknown.recordPromptResult(trusted: false, now: t0))
    expect(unknown.shouldRunTimer)
    // Prompt returning true on an unknown state should trigger refresh.
    var unknownGrant = SmartAccessibilityWatchPolicy(pollInterval: 1.0, postGrantDuration: 60.0)
    expect(unknownGrant.recordPromptResult(trusted: true, now: t0))
    expect(!unknownGrant.shouldRunTimer)
}

private func testSmartKeyStatusPresentation() {
    // Only trusted + Active counts as ready.
    expect(SmartKeyStatusPresentation.isReady(isTrusted: true, listenerStatus: SmartKeyStatus.active))
    expect(!SmartKeyStatusPresentation.isReady(isTrusted: false, listenerStatus: SmartKeyStatus.active))
    expect(!SmartKeyStatusPresentation.isReady(isTrusted: true, listenerStatus: SmartKeyStatus.off))
    expect(!SmartKeyStatusPresentation.isReady(isTrusted: true, listenerStatus: SmartKeyStatus.tapUnavailable))
    expect(!SmartKeyStatusPresentation.isReady(isTrusted: true, listenerStatus: SmartKeyStatus.pausedBySystem))
    expect(!SmartKeyStatusPresentation.isReady(isTrusted: true, listenerStatus: SmartKeyStatus.pausedSleep))
    expect(!SmartKeyStatusPresentation.isReady(isTrusted: true, listenerStatus: SmartKeyStatus.accessibilityRequired))
    expect(!SmartKeyStatusPresentation.isReady(isTrusted: true, listenerStatus: ""))

    // Footer never claims ready/active when tap is off, unavailable, paused, or unknown.
    let activeFooter = SmartKeyStatusPresentation.footerSummary(isTrusted: true, listenerStatus: SmartKeyStatus.active)
    expectEqual(activeFooter.tone, .ready)
    expectEqual(activeFooter.message, "Smart key listener active")

    let offFooter = SmartKeyStatusPresentation.footerSummary(isTrusted: true, listenerStatus: SmartKeyStatus.off)
    expectEqual(offFooter.tone, .neutral)
    expectEqual(offFooter.message, "Smart keys turned off")

    let unavailableFooter = SmartKeyStatusPresentation.footerSummary(isTrusted: true, listenerStatus: SmartKeyStatus.tapUnavailable)
    expectEqual(unavailableFooter.tone, .error)
    expectEqual(unavailableFooter.message, "Smart key listener unavailable")

    let pausedFooter = SmartKeyStatusPresentation.footerSummary(isTrusted: true, listenerStatus: SmartKeyStatus.pausedBySystem)
    expectEqual(pausedFooter.tone, .warning)
    expectEqual(pausedFooter.message, "Smart key listener paused by system")

    let sleepFooter = SmartKeyStatusPresentation.footerSummary(isTrusted: true, listenerStatus: SmartKeyStatus.pausedSleep)
    expectEqual(sleepFooter.tone, .warning)
    expectEqual(sleepFooter.message, "Smart key listener paused (sleep)")

    let unknownFooter = SmartKeyStatusPresentation.footerSummary(isTrusted: true, listenerStatus: "")
    expectEqual(unknownFooter.tone, .neutral)
    expectEqual(unknownFooter.message, "Smart key listener status unknown")

    // Untrusted overrides even a stale "Active" string.
    let untrustedFooter = SmartKeyStatusPresentation.footerSummary(isTrusted: false, listenerStatus: SmartKeyStatus.active)
    expectEqual(untrustedFooter.tone, .warning)
    expectEqual(untrustedFooter.message, "Accessibility permission optional for global smart keys")

    // Shortcut errors take priority over status.
    let errorFooter = SmartKeyStatusPresentation.footerSummary(isTrusted: true, listenerStatus: SmartKeyStatus.active, shortcutErrorCount: 2)
    expectEqual(errorFooter.tone, .warning)
    expectEqual(errorFooter.message, "2 shortcut conflicts prevented")
    let singleErrorFooter = SmartKeyStatusPresentation.footerSummary(isTrusted: true, listenerStatus: SmartKeyStatus.active, shortcutErrorCount: 1)
    expectEqual(singleErrorFooter.message, "1 shortcut conflict prevented")

    // Permission detail stays honest for non-active states.
    expect(SmartKeyStatusPresentation.permissionDetail(isTrusted: true, listenerStatus: SmartKeyStatus.off).contains("Turn on"))
    expect(SmartKeyStatusPresentation.permissionDetail(isTrusted: true, listenerStatus: SmartKeyStatus.tapUnavailable).contains("could not start"))
    expect(SmartKeyStatusPresentation.permissionDetail(isTrusted: true, listenerStatus: SmartKeyStatus.pausedBySystem).contains("paused"))
    expect(SmartKeyStatusPresentation.permissionDetail(isTrusted: false, listenerStatus: SmartKeyStatus.active).contains("never prompts on launch"))

    // Saved note keeps the real listener tone rather than masking errors as ready.
    let savedError = SmartKeyStatusPresentation.footerSummary(
        isTrusted: true,
        listenerStatus: SmartKeyStatus.tapUnavailable,
        lastSavedNote: "Saved"
    )
    expectEqual(savedError.message, "Saved")
    expectEqual(savedError.tone, .error)
}

private func testSmartVolumeSupportDiagnosticsAndPassthrough() {
    // No external displays connected.
    let empty = SmartVolumeSupport.evaluate(displays: [], selectedID: "", cursorEnabled: true)
    expectEqual(empty.tone, .neutral)
    expectEqual(empty.displays, [])
    expect(!empty.needsScanAction)
    expect(empty.headline.contains("pass through"))

    // Unscanned display requests scan and stays pass-through.
    let unscannedInput = SmartVolumeSupport.DisplayInput(
        id: "ext-unscanned",
        name: "New Monitor",
        cache: DisplayCache(),
        mappings: [:]
    )
    let unscanned = SmartVolumeSupport.evaluate(displays: [unscannedInput], selectedID: "ext-unscanned", cursorEnabled: false)
    expectEqual(unscanned.tone, .warning)
    expect(unscanned.needsScanAction)
    expectEqual(unscanned.displays.first?.state, .notScanned)
    expectEqual(unscanned.displays.first?.badge, "Not scanned")

    // Selected display has brightness only (no 0x62/0x8D readings or caps); other display has both.
    var brightnessOnlyCache = DisplayCache()
    brightnessOnlyCache.lastScan = Date(timeIntervalSince1970: 1_000)
    brightnessOnlyCache.capabilities = [0x10: []]
    brightnessOnlyCache.readings = [0x10: Reading(value: 60, max: 100)]

    // Confirm unsupported monitor passes all F10/F11/F12 checks through.
    expectNil(SmartTargetResolver.continuousReading(code: 0x62, cache: brightnessOnlyCache))
    expectNil(SmartTargetResolver.muteCapability(cache: brightnessOnlyCache, mapping: nil))

    var fullAudioCache = DisplayCache()
    fullAudioCache.lastScan = Date(timeIntervalSince1970: 1_000)
    fullAudioCache.capabilities = [0x10: [], 0x62: [], 0x8D: [1, 2]]
    fullAudioCache.readings = [
        0x10: Reading(value: 50, max: 100),
        0x62: Reading(value: 40, max: 100),
        0x8D: Reading(value: 2, max: 2)
    ]
    fullAudioCache.muteEncoding = .mccs

    let dellInput = SmartVolumeSupport.DisplayInput(
        id: "dell-u2717d",
        name: "Dell U2717D",
        cache: brightnessOnlyCache,
        mappings: [:]
    )
    let audioInput = SmartVolumeSupport.DisplayInput(
        id: "audio-display",
        name: "External Audio",
        cache: fullAudioCache,
        mappings: [:]
    )

    let selectedUnsupported = SmartVolumeSupport.evaluate(
        displays: [dellInput, audioInput],
        selectedID: "dell-u2717d",
        cursorEnabled: false
    )
    expectEqual(selectedUnsupported.tone, .warning)
    expect(selectedUnsupported.needsScanAction)
    expect(selectedUnsupported.headline.contains("Dell U2717D"))
    expect(selectedUnsupported.headline.contains("Follow cursor display"))
    expectEqual(selectedUnsupported.displays[0].state, .unsupported)
    expectEqual(selectedUnsupported.displays[0].badge, "Pass-through")
    expectEqual(selectedUnsupported.displays[0].tone, .neutral)
    expect(selectedUnsupported.displays[0].summary.contains("line-out"))
    expectEqual(selectedUnsupported.displays[1].state, .supported)
    expectEqual(selectedUnsupported.displays[1].badge, "Ready")
    expectEqual(selectedUnsupported.displays[1].tone, .ready)

    let cursorMixed = SmartVolumeSupport.evaluate(
        displays: [dellInput, audioInput],
        selectedID: "dell-u2717d",
        cursorEnabled: true
    )
    expectEqual(cursorMixed.tone, .warning)
    expect(cursorMixed.needsScanAction)
    expect(cursorMixed.headline.contains("Dell U2717D"))
    expect(cursorMixed.headline.contains("Move the pointer"))

    // Sole unsupported display stays calm neutral (expected native passthrough).
    let soleUnsupported = SmartVolumeSupport.evaluate(
        displays: [dellInput],
        selectedID: "dell-u2717d",
        cursorEnabled: false
    )
    expectEqual(soleUnsupported.tone, .neutral)
    expect(soleUnsupported.headline.contains("pass through"))
    expect(soleUnsupported.needsScanAction)

    // Volume only and mute only report partial states.
    var volOnlyCache = DisplayCache()
    volOnlyCache.lastScan = Date(timeIntervalSince1970: 1_000)
    volOnlyCache.readings = [0x62: Reading(value: 30, max: 100)]
    let volOnly = SmartVolumeSupport.diagnose(
        .init(id: "v", name: "VolOnly", cache: volOnlyCache, mappings: [:]),
        isSelected: true
    )
    expectEqual(volOnly.state, .partial)
    expectEqual(volOnly.badge, "Volume only")
    expectEqual(volOnly.volumeState, .available)
    expectEqual(volOnly.muteState, .unsupported)

    var muteOnlyCache = DisplayCache()
    muteOnlyCache.lastScan = Date(timeIntervalSince1970: 1_000)
    muteOnlyCache.readings = [0x8D: Reading(value: 2, max: 2)]
    muteOnlyCache.muteEncoding = .mccs
    let muteOnly = SmartVolumeSupport.diagnose(
        .init(id: "m", name: "MuteOnly", cache: muteOnlyCache, mappings: [:]),
        isSelected: true
    )
    expectEqual(muteOnly.state, .partial)
    expectEqual(muteOnly.badge, "Mute only")
    expectEqual(muteOnly.volumeState, .unsupported)
    expectEqual(muteOnly.muteState, .available)

    // Unconfirmed binary 0/1 mute surfaces actionable confirmation hint; confirmed becomes Ready.
    var unconfirmedMuteCache = DisplayCache()
    unconfirmedMuteCache.lastScan = Date(timeIntervalSince1970: 1_000)
    unconfirmedMuteCache.capabilities = [0x8D: [0, 1]]
    unconfirmedMuteCache.readings = [
        0x62: Reading(value: 50, max: 100),
        0x8D: Reading(value: 0, max: 1)
    ]
    let unconfirmedDiag = SmartVolumeSupport.diagnose(
        .init(id: "b", name: "Binary", cache: unconfirmedMuteCache, mappings: [:]),
        isSelected: true
    )
    expectEqual(unconfirmedDiag.state, .partial)
    expectEqual(unconfirmedDiag.muteState, .unconfirmedBinary)
    expect(unconfirmedDiag.summary.contains("Hardware settings"))

    unconfirmedMuteCache.muteEncoding = .binary(mutedValue: 0)
    let confirmedDiag = SmartVolumeSupport.diagnose(
        .init(id: "b", name: "Binary", cache: unconfirmedMuteCache, mappings: [:]),
        isSelected: true
    )
    expectEqual(confirmedDiag.state, .supported)
    expectEqual(confirmedDiag.muteState, .available)

    // Advertised with no reply is distinguished from plain unsupported.
    var silentCache = DisplayCache()
    silentCache.lastScan = Date(timeIntervalSince1970: 1_000)
    silentCache.capabilities = [0x62: [], 0x8D: [1, 2]]
    silentCache.silent = [0x62, 0x8D]
    let silentDiag = SmartVolumeSupport.diagnose(
        .init(id: "s", name: "Silent", cache: silentCache, mappings: [:]),
        isSelected: true
    )
    expectEqual(silentDiag.state, .unsupported)
    expectEqual(silentDiag.volumeState, .advertisedNoReply)
    expectEqual(silentDiag.muteState, .advertisedNoReply)
    expectEqual(silentDiag.tone, .warning)
    expect(silentDiag.summary.contains("no reply"))

    // Invalid continuous reading (max == 0) does not misreport as no reply.
    var invalidVolCache = DisplayCache()
    invalidVolCache.lastScan = Date(timeIntervalSince1970: 1_000)
    invalidVolCache.capabilities = [0x62: []]
    invalidVolCache.readings = [0x62: Reading(value: 0, max: 0)]
    expectEqual(SmartVolumeSupport.volumeState(cache: invalidVolCache), .unsupported)

    // All connected displays ready under cursor mode.
    let allReady = SmartVolumeSupport.evaluate(
        displays: [audioInput],
        selectedID: "audio-display",
        cursorEnabled: true
    )
    expectEqual(allReady.tone, .ready)
    expect(!allReady.needsScanAction)
}

@main
struct SmartControlsTests {
    static func main() {
        run("SmartTargetResolver basics", testSmartTargetResolverBasics)
        run("SmartTargetResolver built-in passthrough", testSmartTargetResolverBuiltinPassthrough)
        run("SmartTargetResolver negative coordinates", testSmartTargetResolverNegativeCoordinates)
        run("SmartTargetResolver linked and disconnect", testSmartTargetResolverLinkedAndDisconnect)
        run("SmartTargetResolver continuous and mute", testSmartTargetResolverContinuousAndMute)
        run("SmartQueue coalescing and rapid holds", testSmartQueueCoalescingAndHolds)
        run("SmartKeyDecoder decoding and modifiers", testSmartKeyDecoder)
        run("SmartKeyRouter modifiers, up, repeat, disabled", testSmartKeyRouter)
        run("SmartKeyCatalog defaults and conflicts", testSmartKeyCatalogDefaultsAndConflicts)
        run("SmartAccessibilityWatchPolicy transitions and bounds", testSmartAccessibilityWatchPolicy)
        run("SmartKeyStatusPresentation ready gating", testSmartKeyStatusPresentation)
        run("SmartVolumeSupport diagnostics and passthrough", testSmartVolumeSupportDiagnosticsAndPassthrough)

        if checksFailed > 0 {
            fputs("FAILED: \(checksFailed) failure(s) across \(checksRun) checks\n", stderr)
            exit(1)
        }
        print("OK: \(checksRun) checks passed across 12 suites")
    }
}
