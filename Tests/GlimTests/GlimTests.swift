#if STANDALONE
import Foundation
class XCTestCase {}
func XCTAssertTrue(_ result: Bool) { precondition(result) }
func XCTAssertFalse(_ result: Bool) { precondition(!result) }
func XCTAssertNil<T>(_ value: T?) { precondition(value == nil) }
func XCTAssertNotNil<T>(_ value: T?) { precondition(value != nil) }
func XCTAssertEqual<T: Equatable>(_ a: T, _ b: T) { precondition(a == b) }
func XCTAssertThrowsError<T>(_ expression: @autoclosure () throws -> T) {
    do {
        _ = try expression()
        preconditionFailure("Expected error to be thrown")
    } catch {}
}
@main struct Runner {
    static func main() throws {
        let suite = GlimTests()
        suite.testLegacyMigration()
        try suite.testProfilesRoundTrip()
        suite.testFavouriteRecovery()
        try suite.testProfileSlotsOrderMigrationMoveDeleteAndNames()
        suite.testSnapshotFilteringAndEligibility()
        suite.testSnapshotRecallPresetFirstAndBeyondChatLimit()
        try suite.testLearning()
        try suite.testPreferenceModelRejectsMalformedShape()
        try suite.testPreferenceModelClampsBounds()
        try suite.testPreferenceModelEvictsOldestSamples()
        try suite.testPreferenceModelIgnoresInvalidHours()
        suite.testRange()
        suite.testTargetAndReadback()
        suite.testFailureDoesNotWrite()
        suite.testWrongReadback()
        suite.testCapabilities()
        suite.testControlPolicy()
        suite.testMuteEncodingAndInfoAndWriteOnlyGuard()
        try suite.testVendorMapExportImportAndVerify()
        suite.testBatchApplyDriftPartialAndUndo()
        suite.testBatchPresetRefreshAndUndo()
        suite.testReadOnlyDiscovery()
        suite.testPictureControls()
        suite.testRetryReadsOnly()
        try suite.testPartialScanCache()
        suite.testCacheWriteVerification()
        suite.testSliderCoalescing()
        suite.testAdjustmentGuards()
        try suite.testDashboardLayout()
        suite.testCLICommandParsingAndSelection()
        try suite.testAdvisorParseValidResponses()
        try suite.testReplyEnvelopeSplitterBoundariesAndValidation()
        suite.testStreamingParsers()
        suite.testAdvisorRejectsMalformedAndCommandPayloads()
        suite.testControlSafetyTiersAndVolumeCap()
        try suite.testAdvisorValidatesProposalGuardrails()
        try suite.testAdvisorExplicitRequestDetectionAndAutoMode()
        suite.testAdvisorUnsupportedFeature()
        suite.testAdvisorLocalCapabilityReply()
        suite.testAdvisorLocalSnapshotRequests()
        try suite.testAdvisorContextBoundsAndSecrets()
        suite.testAdvisorStaleGuards()
        suite.testAdvisorCLIBinaryDiscovery()
        suite.testSearchAliasesAndAntiConflation()
        suite.testMenuGuideGroupsStatusesAndMappings()
        print("45 tests passed")
    }
}
#else
import XCTest
@testable import Glim
#endif

final class GlimTests: XCTestCase {
    func testLegacyMigration() {
        var source: [String: Any] = [
            "advisor": "OpenAI",
            "display": "ext-123",
            "NSWindow Frame LumaDashboard": "10 20 800 600 0 0 1440 900",
            "smartStep": 7,
            "profilesext-123": Data([1, 2, 3])
        ]
        var destination: [String: Any] = [
            "smartStep": 10 // existing Glim value must win
        ]

        let copied = LegacyMigration.migrate(from: source, into: &destination)
        XCTAssertEqual(copied, 4)
        XCTAssertEqual(destination["advisor"] as? String, "OpenAI")
        XCTAssertEqual(destination["display"] as? String, "ext-123")
        XCTAssertEqual(destination["smartStep"] as? Int, 10)
        XCTAssertEqual(destination["profilesext-123"] as? Data, Data([1, 2, 3]))
        XCTAssertEqual(destination[LegacyMigration.newWindowFrameKey] as? String, "10 20 800 600 0 0 1440 900")
        XCTAssertNil(destination[LegacyMigration.legacyWindowFrameKey])
        XCTAssertEqual(destination[LegacyMigration.migratedFlagKey] as? Bool, true)

        // Idempotent: second run copies nothing even if source gains new keys.
        source["newLegacyKey"] = "should-not-copy"
        let copiedAgain = LegacyMigration.migrate(from: source, into: &destination)
        XCTAssertEqual(copiedAgain, 0)
        XCTAssertNil(destination["newLegacyKey"])

        // Existing new window-frame key is not overwritten.
        var existingFrameDest: [String: Any] = [
            LegacyMigration.newWindowFrameKey: "0 0 1000 700 0 0 1440 900"
        ]
        _ = LegacyMigration.migrate(from: source, into: &existingFrameDest)
        XCTAssertEqual(existingFrameDest[LegacyMigration.newWindowFrameKey] as? String, "0 0 1000 700 0 0 1440 900")

        // UserDefaults suite test (isolated, never touches standard or real domains).
        let suiteName = "local.glim.test.migration.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }
        defaults.set("keep-me", forKey: "display")
        let suiteCopied = LegacyMigration.migrate(from: source, into: defaults)
        XCTAssertEqual(suiteCopied, 5)
        XCTAssertEqual(defaults.string(forKey: "display"), "keep-me")
        XCTAssertEqual(defaults.string(forKey: "advisor"), "OpenAI")
        XCTAssertEqual(defaults.string(forKey: LegacyMigration.newWindowFrameKey), "10 20 800 600 0 0 1440 900")
        XCTAssertNil(defaults.object(forKey: LegacyMigration.legacyWindowFrameKey))
        XCTAssertTrue(defaults.bool(forKey: LegacyMigration.migratedFlagKey))
        XCTAssertEqual(LegacyMigration.migrate(from: ["extra": 1], into: defaults), 0)
        XCTAssertNil(defaults.object(forKey: "extra"))
    }
    func testDashboardLayout() throws {
        var layout = DashboardLayout()
        XCTAssertEqual(layout.visible(in: []), [])
        XCTAssertEqual(layout.visible(in: [16, 18, 22]), [16, 18])
        layout.pin(22, enabled: true)
        layout.pin(22, enabled: true)
        layout.pin(18, enabled: false)
        layout.markSeen([16, 18, 22])
        XCTAssertEqual(layout.newControls(in: [16, 18, 22, 98]), [98])
        let saved = try JSONDecoder().decode(DashboardLayout.self, from: JSONEncoder().encode(layout))
        XCTAssertEqual(saved.visible(in: [16, 18]), [16])
        XCTAssertEqual(saved.visible(in: [16, 18, 22, 98]), [16, 98, 22])
        XCTAssertEqual(saved.newControls(in: [16, 18, 22, 98]), [98])
        layout.pin(18, enabled: true)
        XCTAssertEqual(layout.visible(in: [16, 18, 22]), [16, 18, 22])

        // Legacy layout JSON without `seen` decodes cleanly.
        let legacy = try JSONDecoder().decode(DashboardLayout.self, from: Data(#"{"added":[22],"hidden":[18]}"#.utf8))
        XCTAssertEqual(legacy.seen, [])
        XCTAssertEqual(legacy.newControls(in: [16, 18, 22]), [])
    }

    func testMuteEncodingAndInfoAndWriteOnlyGuard() {
        // Non-standard 0/1 mute becomes adjustable with choices [0, 1].
        let binRead = Reading("0 1")!
        XCTAssertEqual(Hardware.muteEncoding(for: binRead, advertised: nil), .binary(mutedValue: nil))
        XCTAssertEqual(Hardware.choices(0x8D, binRead, nil, nil), [0, 1])
        XCTAssertTrue(Hardware.allows(0x8D, binRead, 1, nil, nil))
        XCTAssertEqual(Hardware.label(0x8D, 0, muteEncoding: .binary(mutedValue: 0)), "Muted")
        XCTAssertEqual(Hardware.label(0x8D, 1, muteEncoding: .binary(mutedValue: 0)), "Unmuted")
        XCTAssertTrue(Hardware.label(0x8D, 1, muteEncoding: .binary(mutedValue: nil)).contains("non-standard"))

        // Advertised 0/1 caps.
        XCTAssertEqual(Hardware.muteEncoding(for: Reading("1 2")!, advertised: [0, 1]), .binary(mutedValue: nil))

        // Standard MCCS 1/2 mute unchanged.
        let stdRead = Reading("1 2")!
        XCTAssertEqual(Hardware.muteEncoding(for: stdRead, advertised: [1, 2]), .mccs)
        XCTAssertEqual(Hardware.choices(0x8D, stdRead, [1, 2], nil), [1, 2])
        XCTAssertEqual(Hardware.muteEncoding(for: stdRead, advertised: nil), .mccs)
        XCTAssertEqual(Hardware.label(0x8D, 1, muteEncoding: .mccs), "Mute")
        XCTAssertEqual(Hardware.label(0x8D, 2, muteEncoding: .mccs), "Unmute")

        // Info decoders.
        XCTAssertEqual(Hardware.infoValue(0xB6, 3), "LCD (active matrix)")
        XCTAssertEqual(Hardware.infoValue(0xC8, 9), "Realtek")
        XCTAssertEqual(Hardware.infoValue(0xDF, 0x0202), "2.2")

        // Scan reads advertised info codes, populates silent set, and NEVER queries writeOnly codes.
        var queried: [String] = []
        let d = DDC { args in
            if args[2] == "get" { return "vcp(01 04 05 06 08 0A B6 C8 10 FD FF)" }
            queried.append(args[3])
            if args[3] == "0xB6" { return "3 9" }
            if args[3] == "0xC8" { return "9 255" }
            if args[3] == "0x10" { return "50 100" }
            return nil
        }
        let (caps, readings) = d.scan("mock", extra: [])
        for wo in Hardware.writeOnly {
            XCTAssertFalse(queried.contains(Hardware.hex(wo)))
            XCTAssertNil(d.pair("mock", wo))
        }
        XCTAssertEqual(readings[0xB6]?.value, 3)
        XCTAssertEqual(readings[0xC8]?.value, 9)
        var cache = DisplayCache()
        cache.merge(caps, readings)
        XCTAssertTrue(cache.silent.contains(0xFD))
        XCTAssertTrue(cache.silent.contains(0xFF))
        XCTAssertFalse(cache.silent.contains(0x04))
    }

    func testVendorMapExportImportAndVerify() throws {
        // Legacy mapping JSON without labels/verified/risk decodes with verified = true.
        let legacyMap = try JSONDecoder().decode(Mapping.self, from: Data(#"{"name":"Legacy","values":[0,1]}"#.utf8))
        XCTAssertTrue(legacyMap.verified)
        XCTAssertNil(legacyMap.labels)

        let monitor = Monitor(id: "SECRET-UUID-1234", name: "Dell U2723QE", vendor: 0x10AC, model: 0x41B9)
        var cache = DisplayCache()
        cache.merge([0x10: [], 0xE9: [0, 1]], [0x10: Reading("50 100")!, 0xC8: Reading("9 255")!, 0xDF: Reading("514 65535")!])
        let mappings: [Int: Mapping] = [
            0xE9: Mapping(name: "Eco Mode", values: [0, 1], labels: [0: "Off", 1: "On"], verified: true, risk: "safe", notes: "Tested")
        ]
        let exported = VendorMap.build(monitor: monitor, cache: cache, mappings: mappings)
        let data = try exported.encodePretty()
        let jsonStr = String(decoding: data, as: UTF8.self)
        XCTAssertFalse(jsonStr.contains("SECRET-UUID-1234"))
        XCTAssertEqual(exported.format, "glim.vendor-map/1")
        XCTAssertEqual(exported.monitor.controller, "Realtek")
        XCTAssertEqual(exported.monitor.mccs, "2.2")

        // Round-trip strict decode always imports with verified = false.
        let decoded = try VendorMap.decodeStrict(data)
        XCTAssertEqual(decoded, exported)
        XCTAssertTrue(decoded.modelMatches(monitor))
        XCTAssertFalse(decoded.modelMatches(Monitor(id: "other", name: "Other", vendor: 0x1E6D, model: 0x9999)))
        let imported = decoded.toUnverifiedMappings()
        XCTAssertEqual(imported[0xE9]?.verified, false)
        XCTAssertEqual(imported[0xE9]?.labels?[1], "On")

        // Read-only verify check confirms without writing.
        var wrote = false
        let ddc = DDC { args in
            if args.contains("set") { wrote = true }
            return "1 1"
        }
        let verifyOk = ddc.verifyVendorMapping(display: "d1", code: 0xE9, mapping: imported[0xE9]!)
        XCTAssertTrue(verifyOk.verified)
        XCTAssertFalse(wrote)

        // Legacy luma.vendor-map/1 imports cleanly and still starts unverified.
        let legacyJSON = jsonStr.replacingOccurrences(of: "glim.vendor-map", with: "luma.vendor-map")
        XCTAssertTrue(legacyJSON != jsonStr)
        let decodedLegacy = try VendorMap.decodeStrict(Data(legacyJSON.utf8))
        XCTAssertEqual(decodedLegacy.format, "luma.vendor-map/1")
        XCTAssertEqual(decodedLegacy.controls, exported.controls)
        XCTAssertEqual(decodedLegacy.toUnverifiedMappings()[0xE9]?.verified, false)

        // Reject invalid imports: bad format, bad code, >32 controls, extra keys.
        let badFormat = jsonStr.replacingOccurrences(of: "glim.vendor-map", with: "other.vendor-map")
        XCTAssertTrue(badFormat != jsonStr)
        XCTAssertThrowsError(try VendorMap.decodeStrict(Data(badFormat.utf8)))
        let badCode = jsonStr.replacingOccurrences(of: "\"0xE9\"", with: "\"0x10\"")
        XCTAssertThrowsError(try VendorMap.decodeStrict(Data(badCode.utf8)))
        let extraKey = jsonStr.replacingOccurrences(of: "\"format\"", with: "\"serial\":\"ABC\",\"format\"")
        XCTAssertThrowsError(try VendorMap.decodeStrict(Data(extraKey.utf8)))
        let tooMany = (0..<33).map { i in
            VendorMap.ControlEntry(code: Hardware.hex(0xE0 + (i % 32)), name: "C\(i)", values: [.init(raw: 0, label: "Off")], verified: false, risk: "safe", notes: nil)
        }
        let overLimit = VendorMap(format: VendorMap.formatIdentifier, monitor: exported.monitor, controls: tooMany)
        XCTAssertThrowsError(try VendorMap.decodeStrict(try overLimit.encodePretty()))
    }

    func testBatchApplyDriftPartialAndUndo() {
        var regs: [Int: Reading] = [
            0x10: Reading("50 100")!,
            0x12: Reading("70 100")!,
            0x62: Reading("30 100")!
        ]
        var writes: [(String, String)] = []
        let ddc = DDC { args in
            let code = Hardware.parseCode(args[3])!
            if args[2] == "set" {
                writes.append((args[3], args[4]))
                regs[code] = Reading(value: Int(args[4])!, max: regs[code]!.max)
                return ""
            }
            return regs[code].map { "\($0.value) \($0.max)" }
        }

        // Simulate drift on 0x12 before batch starts (baseline says 60, monitor has 70).
        let actions = [
            BatchActionRequest(code: 0x10, value: 30, baseline: Reading("50 100")!),
            BatchActionRequest(code: 0x12, value: 40, baseline: Reading("60 100")!),
            BatchActionRequest(code: 0x62, value: 20, baseline: Reading("30 100")!)
        ]
        let result = ddc.applyBatch(display: "d1", actions: actions, caps: [:], mappings: [:], muteEncoding: nil, settleDelay: 0)
        XCTAssertEqual(result.results[0].outcome, .applied(Reading("30 100")!))
        XCTAssertEqual(result.results[1].outcome, .drifted(Reading("70 100")!))
        XCTAssertEqual(result.results[2].outcome, .applied(Reading("20 100")!))
        XCTAssertEqual(writes.count, 2)

        // User modifies Brightness (0x10) afterwards; Undo must skip 0x10 and restore only 0x62.
        regs[0x10] = Reading("88 100")!
        let undo = ddc.undoBatch(
            display: "d1",
            baselines: result.snapshotBaselines,
            expected: result.appliedReadings,
            caps: [:],
            mappings: [:],
            muteEncoding: nil,
            settleDelay: 0
        )
        XCTAssertEqual(undo.restored[0x62], Reading("30 100")!)
        XCTAssertNotNil(undo.skipped[0x10])
        XCTAssertEqual(regs[0x10]?.value, 88)
        XCTAssertEqual(regs[0x62]?.value, 30)
    }

    func testBatchPresetRefreshAndUndo() {
        var regs: [Int: Reading] = [
            0x14: Reading("1 11")!,
            0x10: Reading("65 100")!,
            0x12: Reading("75 100")!
        ]
        let ddc = DDC { args in
            let code = Hardware.parseCode(args[3])!
            if args[2] == "set" {
                let v = Int(args[4])!
                regs[code] = Reading(value: v, max: regs[code]!.max)
                // Changing preset 0x14 alters brightness & contrast on monitor firmware.
                if code == 0x14 {
                    regs[0x10] = Reading(value: v == 5 ? 40 : 65, max: 100)
                    regs[0x12] = Reading(value: v == 5 ? 55 : 75, max: 100)
                }
                return ""
            }
            return regs[code].map { "\($0.value) \($0.max)" }
        }
        let result = ddc.applyBatch(
            display: "d1",
            actions: [BatchActionRequest(code: 0x14, value: 5, baseline: Reading("1 11")!)],
            caps: [0x14: [1, 5, 11]],
            mappings: [:],
            muteEncoding: nil,
            settleDelay: 0
        )
        XCTAssertEqual(result.refreshedPictureReadings[0x10], Reading("40 100")!)
        XCTAssertEqual(result.refreshedPictureReadings[0x12], Reading("55 100")!)
        XCTAssertEqual(result.snapshotBaselines[0x10], Reading("65 100")!)

        let undo = ddc.undoBatch(
            display: "d1",
            baselines: result.snapshotBaselines,
            expected: result.appliedReadings,
            caps: [0x14: [1, 5, 11]],
            mappings: [:],
            muteEncoding: nil,
            settleDelay: 0
        )
        XCTAssertEqual(undo.restored[0x14], Reading("1 11")!)
        XCTAssertEqual(undo.restored[0x10], Reading("65 100")!)
        XCTAssertEqual(undo.restored[0x12], Reading("75 100")!)
    }

    func testCLICommandParsingAndSelection() {
        let scan = try? CLICommand.parse(["Glim", "--scan", "--json", "--display", "Dell"])?.get()
        XCTAssertEqual(scan, CLICommand(action: .scan, displayQuery: "Dell", json: true))

        let get = try? CLICommand.parse(["Glim", "--get", "0x10"])?.get()
        XCTAssertEqual(get, CLICommand(action: .get(code: 0x10), displayQuery: nil, json: false))

        let set = try? CLICommand.parse(["Glim", "--set", "0x10=45", "--display", "u27"])?.get()
        XCTAssertEqual(set, CLICommand(action: .set(code: 0x10, value: 45), displayQuery: "u27", json: false))

        let preset = try? CLICommand.parse(["Glim", "--preset", "Night"])?.get()
        XCTAssertEqual(preset, CLICommand(action: .preset(name: "Night"), displayQuery: nil, json: false))

        XCTAssertNil(CLICommand.parse(["Glim", "--hardware"]))
        if case .failure = CLICommand.parse(["Glim", "--set", "bad"])! {
            // expected
        } else {
            preconditionFailure("Expected parse failure")
        }

        let displays = [
            Monitor(id: "AAAA-1111", name: "Dell U2723QE"),
            Monitor(id: "BBBB-2222", name: "LG UltraFine")
        ]
        XCTAssertEqual(CLICommand.selectDisplay(from: displays, query: "bbbb")?.name, "LG UltraFine")
        XCTAssertEqual(CLICommand.selectDisplay(from: displays, query: "dell")?.id, "AAAA-1111")
    }

    func testSliderCoalescing() {
        var q = SliderQueue()
        q.request(16, 20)
        q.request(18, 60)
        for n in 21...80 { q.request(16, n) }
        q.finish(16, 20)
        XCTAssertEqual(q.next?.0, 18)
        XCTAssertEqual(q.targets.count, 2)
        q.finish(18, 60)
        XCTAssertEqual(q.next?.1, 80)
        q.finish(16, 80)
        XCTAssertFalse(q.active)
    }

    func testAdjustmentGuards() {
        var writes = 0
        let ddc = DDC { args in
            if args.contains("set") { writes += 1; return nil }
            return "50 100"
        }
        XCTAssertNil(ddc.adjust("test", code: 0x60, target: 17, expectedMax: 100))
        XCTAssertNil(ddc.adjust("test", code: 16, target: 101, expectedMax: 100))
        XCTAssertNil(ddc.adjust("test", code: 16, target: 30, expectedMax: 255))
        XCTAssertEqual(ddc.adjust("test", code: 16, target: 50, expectedMax: 100)?.value, 50)
        XCTAssertEqual(writes, 0)
        XCTAssertNil(ddc.adjust("test", code: 16, target: 80, expectedMax: 100))
        XCTAssertEqual(writes, 1)
    }

    func testPartialScanCache() throws {
        var cache = DisplayCache()
        let controls = Dictionary(uniqueKeysWithValues: (1...25).map { ($0, Reading("45 100")!) })
        cache.merge([0x60: [17, 18]], controls)
        var partial = controls.filter { $0.key <= 19 }
        partial[16] = Reading("30 100")
        cache.merge([:], partial)
        let restored = try JSONDecoder().decode(DisplayCache.self, from: JSONEncoder().encode(cache))
        XCTAssertEqual(restored.readings.count, 25)
        XCTAssertEqual(restored.readings[16]?.value, 30)
        XCTAssertEqual(restored.missed, Set(20...25))
        XCTAssertEqual(restored.capabilities[96], [17, 18])
        XCTAssertTrue(restored.reusedCapabilities)
        cache.merge([:], [:])
        XCTAssertEqual(cache.readings, restored.readings)
        XCTAssertEqual(cache.missed.count, 25)
        cache.merge([16: []], controls)
        XCTAssertTrue(cache.missed.isEmpty)
        XCTAssertFalse(cache.reusedCapabilities)

        // Legacy cache JSON without silent/muteEncoding decodes cleanly.
        let legacyCache = try JSONDecoder().decode(DisplayCache.self, from: Data(#"{"reusedCapabilities":false}"#.utf8))
        XCTAssertEqual(legacyCache.silent, [])
        XCTAssertNil(legacyCache.muteEncoding)
    }

    func testCacheWriteVerification() {
        var cache = DisplayCache()
        cache.merge([:], [16: Reading("45 100")!, 18: Reading("70 100")!])
        cache.verify(16, nil)
        XCTAssertEqual(cache.readings[16]?.value, 45)
        XCTAssertTrue(cache.missed.contains(16))
        cache.verify(16, Reading("50 100"))
        XCTAssertEqual(cache.readings[16]?.value, 50)
        XCTAssertEqual(cache.readings[18]?.value, 70)
        XCTAssertTrue(cache.missed.isEmpty)
    }

    func testRetryReadsOnly() {
        var calls = 0
        let args = ["display", "test", "pair", "0x10"]
        let result = DDC.retryRead(args) { a in
            calls += 1
            return a == args ? "DDC communication failure: no valid reply" : "23 100"
        }
        XCTAssertEqual(result, "23 100")
        XCTAssertEqual(calls, 2)
        _ = DDC.retryRead(args) { _ in calls += 1; return "Unsupported VCP code" }
        XCTAssertEqual(calls, 3)
        _ = DDC.retryRead(["display", "test", "set", "0x10", "23"]) { _ in calls += 1; return nil }
        XCTAssertEqual(calls, 4)
    }

    func testPictureControls() {
        XCTAssertEqual(Hardware.displayValue(0x0C, 35, step: 100), "6500 K")
        XCTAssertEqual(Hardware.displayValue(0x0C, 35, step: nil), "35")
        XCTAssertEqual(Hardware.displayValue(0x10, 35, step: 100), "35")
        let reading = Reading("35 63")!
        XCTAssertTrue(Hardware.allows(0x0C, reading, 45, nil, nil))
        XCTAssertFalse(Hardware.allows(0x0C, reading, 64, nil, nil))
        XCTAssertFalse(Hardware.allows(0x0B, reading, 1, nil, nil))
        XCTAssertNil(Hardware.pictureHint([:]))
        XCTAssertTrue(Hardware.pictureHint([16: reading])!.contains("No separate"))
        XCTAssertFalse(Hardware.pictureHint([16: reading, 19: reading])!.contains("No separate"))
    }

    func testProfilesRoundTrip() throws {
        let p = Profile.defaults
        XCTAssertEqual(p.map(\.id), [1, 2, 3, 4])
        XCTAssertTrue(p.allSatisfy { $0.contrast == nil && $0.actions == nil })
        XCTAssertEqual(try JSONDecoder().decode([Profile].self, from: JSONEncoder().encode(p)), p)

        // Legacy profile JSON without `actions` decodes cleanly.
        let legacy = try JSONDecoder().decode(Profile.self, from: Data(#"{"id":1,"name":"Work","brightness":70}"#.utf8))
        XCTAssertNil(legacy.actions)

        // Multi-control profile round-trips cleanly.
        let multi = Profile(id: 1, name: "Night", brightness: 25, contrast: 45, actions: [0x14: 5, 0x87: 30])
        XCTAssertEqual(try JSONDecoder().decode(Profile.self, from: JSONEncoder().encode(multi)), multi)
    }

    func testFavouriteRecovery() {
        let custom = Profile(id: 2, name: "Desk", brightness: 55, contrast: 60)
        let invalid = [
            Profile(id: 0, name: "Unknown", brightness: 30),
            Profile(id: 1, name: " ", brightness: 30),
            Profile(id: 3, name: "Night", brightness: 110),
            Profile(id: 4, name: "Film", brightness: 50, contrast: -1)
        ]
        var expected = Profile.defaults
        expected[1] = custom
        XCTAssertEqual(Profile.restored(invalid + [custom]), expected)
        XCTAssertEqual(Profile.restored([custom, custom]), Profile.defaults)
    }

    func testProfileSlotsOrderMigrationMoveDeleteAndNames() throws {
        // Legacy defaults are non-custom; custom IDs are 5...9.
        XCTAssertTrue(Profile.defaults.allSatisfy { !$0.isCustom })
        XCTAssertEqual(Profile.nextID(in: Profile.defaults), 5)

        let p5 = Profile(id: 5, name: "Desk", brightness: 50, contrast: 60, actions: [0x10: 50, 0x12: 60])
        let p6 = Profile(id: 6, name: "Warm", brightness: 35, actions: [0x10: 35, 0x14: 4])
        let p7 = Profile(id: 7, name: "Movie", brightness: 70)
        let p8 = Profile(id: 8, name: "Late", brightness: 15)
        let p9 = Profile(id: 9, name: "Bright", brightness: 95)

        // Preserves saved reorder and custom slots on restore and round-trip.
        let reordered = [Profile.defaults[2], p5, Profile.defaults[0], p6, Profile.defaults[1], Profile.defaults[3]]
        let encoded = try JSONEncoder().encode(reordered)
        let decoded = try JSONDecoder().decode([Profile].self, from: encoded)
        XCTAssertEqual(Profile.restored(decoded), reordered)

        // Keeps stable IDs after deletion and allocates lowest free ID in 5...9.
        let afterDelete = Profile.removing(Profile.defaults + [p5, p6, p7], id: 5)!
        XCTAssertEqual(afterDelete.map(\.id), [1, 2, 3, 4, 6, 7])
        XCTAssertEqual(Profile.restored(afterDelete).map(\.id), [1, 2, 3, 4, 6, 7])
        XCTAssertEqual(Profile.nextID(in: afterDelete), 5)
        // Legacy IDs 1...4 and missing IDs cannot be removed.
        for legacy in 1...4 { XCTAssertNil(Profile.removing(Profile.defaults + [p5], id: legacy)) }
        XCTAssertNil(Profile.removing(Profile.defaults, id: 9))

        // Full 9 slots refuse nextID; restored caps invalid/out-of-range/duplicate IDs.
        let full = Profile.defaults + [p5, p6, p7, p8, p9]
        XCTAssertNil(Profile.nextID(in: full))
        let p10 = Profile(id: 10, name: "TooMany", brightness: 50)
        let badCustom = Profile(id: 5, name: "Bad", brightness: 150)
        XCTAssertEqual(Profile.restored(Profile.defaults + [p10, p6, p6, badCustom]), Profile.defaults)

        // Move to target index (backward, forward, adjacent, no-ops).
        let base = [Profile.defaults[0], Profile.defaults[1], Profile.defaults[2], Profile.defaults[3]]
        XCTAssertEqual(Profile.moving(base, fromID: 4, toID: 1).map(\.id), [4, 1, 2, 3])
        XCTAssertEqual(Profile.moving(base, fromID: 1, toID: 4).map(\.id), [2, 3, 4, 1])
        XCTAssertEqual(Profile.moving(base, fromID: 2, toID: 3).map(\.id), [1, 3, 2, 4])
        XCTAssertEqual(Profile.moving(base, fromID: 2, toID: 2).map(\.id), [1, 2, 3, 4])
        XCTAssertEqual(Profile.moving(base, fromID: 99, toID: 1).map(\.id), [1, 2, 3, 4])

        // Reordered list with a missing legacy default keeps valid order and appends missing default.
        let missingLegacy = [Profile.defaults[2], p5, Profile.defaults[0], Profile.defaults[3]]
        XCTAssertEqual(Profile.restored(missingLegacy).map(\.id), [3, 5, 1, 4, 2])

        // Duplicate name protection and normalization.
        XCTAssertEqual(try Profile.validateName("  Desk   Setup  ", in: Profile.defaults).get(), "Desk Setup")
        XCTAssertEqual(Profile.validateName("   ", in: Profile.defaults), .failure(.empty))
        XCTAssertEqual(Profile.validateName(String(repeating: "a", count: 41), in: Profile.defaults), .failure(.tooLong(40)))
        XCTAssertEqual(Profile.validateName("night", in: Profile.defaults), .failure(.duplicate("night")))
        XCTAssertEqual(Profile.validateName("Focus", in: Profile.defaults, excludingID: 1), .success("Focus"))
    }

    func testSnapshotFilteringAndEligibility() {
        let readings: [Int: Reading] = [
            0x10: Reading(value: 85, max: 200),  // safe continuous, non-100 max
            0x12: Reading(value: 120, max: 200), // safe continuous, non-100 max
            0x13: Reading(value: 40, max: 100),  // safe backlight
            0x14: Reading(value: 5, max: 11),    // advertised colour preset -> include
            0xDC: Reading(value: 2, max: 5),     // advertised display mode -> include
            0x0C: Reading(value: 35, max: 63),   // safe colour temp -> include
            0x16: Reading(value: 50, max: 100),  // safe RGB gain -> include
            0x18: Reading(value: 48, max: 100),  // missed below -> exclude
            0x1A: Reading(value: 120, max: 100), // invalid value > max -> exclude
            0x87: Reading(value: 0, max: 0),     // invalid max == 0 -> exclude
            0x62: Reading(value: 25, max: 100),  // safe volume -> include
            0x8D: Reading(value: 2, max: 2),     // standard MCCS mute -> include
            0x60: Reading(value: 17, max: 18),   // input -> exclude
            0xD6: Reading(value: 1, max: 4),     // power -> exclude
            0xCC: Reading(value: 2, max: 13),    // language -> exclude
            0xCA: Reading(value: 1, max: 2),     // OSD -> exclude
            0x20: Reading(value: 50, max: 100),  // geometry -> exclude
            0x30: Reading(value: 50, max: 100),  // geometry -> exclude
            0x0E: Reading(value: 50, max: 100),  // geometry -> exclude
            0x3E: Reading(value: 50, max: 100),  // geometry -> exclude
            0x86: Reading(value: 1, max: 4),     // aspect -> exclude
            0x04: Reading(value: 1, max: 1),     // reset -> exclude
            0xE1: Reading(value: 1, max: 2),     // verified vendor -> STILL exclude
            0xB6: Reading(value: 3, max: 9),     // info -> exclude
            0x6C: Reading(value: 50, max: 100)   // non-safety control -> exclude
        ]
        let caps: [Int: [Int]] = [
            0x14: [1, 5, 11],
            0xDC: [1, 2],
            0x8D: [1, 2]
        ]
        let mappings: [Int: Mapping] = [
            0xE1: Mapping(name: "Vendor Mode", values: [0, 1], verified: true)
        ]
        let values = Profile.snapshotValues(
            readings: readings,
            missed: [0x18],
            caps: caps,
            mappings: mappings,
            muteEncoding: .mccs
        )
        XCTAssertEqual(values, [
            0x10: 85, 0x12: 120, 0x13: 40, 0x14: 5, 0xDC: 2, 0x0C: 35, 0x16: 50, 0x62: 25, 0x8D: 2
        ])

        // Unadvertised 0x14 / 0xDC and unconfirmed binary mute (0/1) are excluded.
        let unverified = Profile.snapshotValues(
            readings: [0x10: Reading("40 100")!, 0x14: Reading("5 11")!, 0xDC: Reading("2 5")!, 0x8D: Reading("0 1")!],
            missed: [],
            caps: [0x14: [1, 2]],
            mappings: [:],
            muteEncoding: .binary(mutedValue: nil)
        )
        XCTAssertEqual(unverified, [0x10: 40])

        // Confirmed binary mute IS included.
        let confirmedMute = Profile.snapshotValues(
            readings: [0x10: Reading("40 100")!, 0x8D: Reading("0 1")!],
            missed: [],
            caps: [:],
            mappings: [:],
            muteEncoding: .binary(mutedValue: 0)
        )
        XCTAssertEqual(confirmedMute, [0x10: 40, 0x8D: 0])

        // Snapshot stores raw values in actions and rounded percentages in brightness/contrast.
        let snap = Profile.makeSnapshot(id: 5, name: "Studio", values: values, readings: readings)!
        XCTAssertEqual(snap.id, 5)
        XCTAssertEqual(snap.brightness, 43)
        XCTAssertEqual(snap.contrast, 60)
        XCTAssertEqual(snap.actions?[0x10], 85)
        XCTAssertEqual(snap.actions?[0x12], 120)
        XCTAssertEqual(snap.actions?.count, 9)

        // Eligibility checks.
        XCTAssertNil(Profile.snapshotIssue(displayID: "d1", software: false, occupied: false, hasScan: true, values: values, profileCount: 4))
        XCTAssertNotNil(Profile.snapshotIssue(displayID: "", software: false, occupied: false, hasScan: true, values: values, profileCount: 4))
        XCTAssertTrue(Profile.snapshotIssue(displayID: "d1", software: true, occupied: false, hasScan: true, values: values, profileCount: 4)!.contains("Software dimming"))
        XCTAssertNotNil(Profile.snapshotIssue(displayID: "d1", software: false, occupied: true, hasScan: true, values: values, profileCount: 4))
        XCTAssertNotNil(Profile.snapshotIssue(displayID: "d1", software: false, occupied: false, hasScan: false, values: values, profileCount: 4))
        XCTAssertNotNil(Profile.snapshotIssue(displayID: "d1", software: false, occupied: false, hasScan: true, values: [:], profileCount: 4))
        XCTAssertNotNil(Profile.snapshotIssue(displayID: "d1", software: false, occupied: false, hasScan: true, values: [0x12: 50], profileCount: 4))
        XCTAssertNotNil(Profile.snapshotIssue(displayID: "d1", software: false, occupied: false, hasScan: true, values: values, profileCount: 9))
    }

    func testSnapshotRecallPresetFirstAndBeyondChatLimit() {
        var regs: [Int: Reading] = [
            0xDC: Reading("1 5")!,
            0x14: Reading("1 11")!,
            0x10: Reading("65 100")!,
            0x12: Reading("75 100")!,
            0x0C: Reading("30 63")!,
            0x16: Reading("50 100")!,
            0x18: Reading("50 100")!,
            0x1A: Reading("50 100")!,
            0x87: Reading("40 100")!
        ]
        var writeOrder: [Int] = []
        let lockedSharpness = true
        let ddc = DDC { args in
            let code = Hardware.parseCode(args[3])!
            if args[2] == "set" {
                let v = Int(args[4])!
                writeOrder.append(code)
                if code == 0x87 && lockedSharpness { return "" } // firmware ignores write
                regs[code] = Reading(value: v, max: regs[code]!.max)
                if code == 0xDC {
                    regs[0x14] = Reading("2 11")!
                    regs[0x10] = Reading("90 100")!
                    regs[0x12] = Reading("85 100")!
                } else if code == 0x14 {
                    regs[0x10] = Reading("50 100")!
                    regs[0x12] = Reading("50 100")!
                    regs[0x16] = Reading("60 100")!
                }
                return ""
            }
            return regs[code].map { "\($0.value) \($0.max)" }
        }
        // Intentionally shuffled request order with 9 actions (> Advisor.maxBatchActions of 4).
        let requests = [
            BatchActionRequest(code: 0x87, value: 55, baseline: Reading("40 100")!),
            BatchActionRequest(code: 0x1A, value: 45, baseline: Reading("50 100")!),
            BatchActionRequest(code: 0x18, value: 48, baseline: Reading("50 100")!),
            BatchActionRequest(code: 0x16, value: 52, baseline: Reading("50 100")!),
            BatchActionRequest(code: 0x0C, value: 35, baseline: Reading("30 63")!),
            BatchActionRequest(code: 0x12, value: 60, baseline: Reading("75 100")!),
            BatchActionRequest(code: 0x10, value: 30, baseline: Reading("65 100")!),
            BatchActionRequest(code: 0x14, value: 5, baseline: Reading("1 11")!),
            BatchActionRequest(code: 0xDC, value: 2, baseline: Reading("1 5")!)
        ]
        XCTAssertEqual(Profile.orderedRecallRequests(requests).prefix(2).map(\.code), [0xDC, 0x14])
        let result = ddc.applyBatch(
            display: "d1",
            actions: requests,
            caps: [0xDC: [1, 2], 0x14: [1, 2, 5, 11]],
            mappings: [:],
            muteEncoding: nil,
            settleDelay: 0,
            ignoreBaselineDrift: true
        )
        // Preset 0xDC and colour preset 0x14 must run before dependent settings.
        XCTAssertEqual(Array(writeOrder.prefix(2)), [0xDC, 0x14])
        XCTAssertEqual(result.results.count, 9)
        let applied = result.results.filter { if case .applied = $0.outcome { return true }; return false }
        XCTAssertEqual(applied.count, 8)
        let sharpnessResult = result.results.first { $0.code == 0x87 }
        if case .unconfirmed = sharpnessResult?.outcome {} else {
            preconditionFailure("Expected unconfirmed outcome for locked sharpness")
        }
        XCTAssertEqual(regs[0xDC]?.value, 2)
        XCTAssertEqual(regs[0x14]?.value, 5)
        XCTAssertEqual(regs[0x10]?.value, 30)
        XCTAssertEqual(regs[0x12]?.value, 60)
        XCTAssertEqual(regs[0x16]?.value, 52)
    }

    func testLearning() throws {
        var model = PreferenceModel()
        for n in [10, 20] { model.record(brightness: n, hour: 8) }
        XCTAssertNil(model.suggestion(hour: 9))
        model.record(brightness: 30, hour: 11)
        let copy = try JSONDecoder().decode(PreferenceModel.self, from: JSONEncoder().encode(model))
        XCTAssertEqual(copy.suggestion(hour: 8), 23)
        XCTAssertNil(copy.suggestion(hour: 12))
        XCTAssertNil(copy.suggestion(hour: -1))
    }

    private func encodedSamples(_ model: PreferenceModel) throws -> [[Int]] {
        struct Payload: Decodable { let samples: [[Int]] }
        return try JSONDecoder().decode(Payload.self, from: JSONEncoder().encode(model)).samples
    }

    func testPreferenceModelRejectsMalformedShape() throws {
        let payloads = [
            "{}",
            #"{"samples":[]}"#,
            #"{"samples":[[],[],[],[],[]]}"#,
            #"{"samples":[[],[],[],[],[],[],[]]}"#,
            #"{"samples":"invalid"}"#,
            #"{"samples":[[1,"x"],[],[],[],[],[]]}"#,
            #"{"samples":null}"#
        ]
        for json in payloads {
            XCTAssertThrowsError(try JSONDecoder().decode(PreferenceModel.self, from: Data(json.utf8)))
        }
    }

    func testPreferenceModelClampsBounds() throws {
        let json = #"{"samples":[[-50,40,150],[0,100,101],[],[],[],[-10,200,50]]}"#
        let decoded = try JSONDecoder().decode(PreferenceModel.self, from: Data(json.utf8))
        XCTAssertEqual(try encodedSamples(decoded), [[0, 40, 100], [0, 100, 100], [], [], [], [0, 100, 50]])
        XCTAssertEqual(decoded.suggestion(hour: 0), 63)
        XCTAssertEqual(decoded.suggestion(hour: 4), 83)
        XCTAssertEqual(decoded.suggestion(hour: 20), 58)

        var recorded = PreferenceModel()
        recorded.record(brightness: -25, hour: 0)
        recorded.record(brightness: 100, hour: 0)
        recorded.record(brightness: 175, hour: 0)
        XCTAssertEqual(try encodedSamples(recorded)[0], [0, 100, 100])
        XCTAssertEqual(recorded.suggestion(hour: 0), 83)
    }

    func testPreferenceModelEvictsOldestSamples() throws {
        let raw = (1...15).map { $0 * 10 }
        let json = #"{"samples":[\#(raw),[],[],[],[],[]]}"#
        let decoded = try JSONDecoder().decode(PreferenceModel.self, from: Data(json.utf8))
        let expected = [40, 50, 60, 70, 80, 90, 100, 100, 100, 100, 100, 100]
        XCTAssertEqual(try encodedSamples(decoded)[0], expected)
        XCTAssertEqual(decoded.suggestion(hour: 0), 92)

        var recorded = PreferenceModel()
        for value in 1...15 { recorded.record(brightness: value * 5, hour: 23) }
        XCTAssertEqual(try encodedSamples(recorded)[5], (4...15).map { $0 * 5 })
    }

    func testPreferenceModelIgnoresInvalidHours() throws {
        var model = PreferenceModel()
        for hour in [-10, -1, 24, 25, 100] {
            model.record(brightness: 70, hour: hour)
            XCTAssertNil(model.suggestion(hour: hour))
        }
        XCTAssertEqual(try encodedSamples(model), [[Int]](repeating: [], count: 6))
        for hour in 0..<24 {
            XCTAssertNil(model.suggestion(hour: hour))
        }
        for value in [30, 50, 70] {
            model.record(brightness: value, hour: 0)
            model.record(brightness: value, hour: 23)
        }
        XCTAssertEqual(model.suggestion(hour: 0), 56)
        XCTAssertEqual(model.suggestion(hour: 23), 56)
        XCTAssertNil(model.suggestion(hour: -1))
        XCTAssertNil(model.suggestion(hour: 24))
    }

    func testControlPolicy() {
        XCTAssertNil(Reading("1 2 3"))
        XCTAssertNil(Reading("-1 100"))
        let level = Reading("40 80")!
        XCTAssertFalse(Hardware.allows(0x10, level, 81, nil, nil))
        XCTAssertTrue(Hardware.allows(0x10, level, 80, nil, nil))
        XCTAssertFalse(Hardware.allows(0x04, level, 1, [1], nil))
        XCTAssertFalse(Hardware.allows(0xD6, level, 5, [5], nil))
        XCTAssertFalse(Hardware.allows(0x60, level, 17, [15], nil))
        XCTAssertTrue(Hardware.allows(0x60, Reading("17 3")!, 15, [15, 17], nil))
        let map = Mapping(name: "Example", values: [0, 1])
        XCTAssertFalse(Hardware.allows(0xE1, level, 2, nil, map))
        XCTAssertTrue(Hardware.allows(0xE1, level, 1, nil, map))
        XCTAssertFalse(Hardware.allows(0xE1, level, 1, [1], nil))
    }

    func testReadOnlyDiscovery() {
        let d = DDC { args in
            XCTAssertEqual(Array(args.prefix(2)), ["display", "example"])
            if args[2] == "get" { return "vcp(60(11 12) FD)" }
            XCTAssertEqual(args[2], "pair")
            return ["0xFD", "0x62", "0xEA"].contains(args[3]) ? "20 100" : nil
        }
        let (caps, values) = d.scan("example", extra: [0xEA])
        XCTAssertEqual(caps[0x60], [17, 18])
        XCTAssertEqual(values.keys.sorted(), [0x62, 0xEA, 0xFD])
    }

    func testRange() {
        XCTAssertNil(Level(0, 0))
        XCTAssertNil(Level(101, 100))
        XCTAssertEqual(Level(50, 200)?.percent, 25)
        XCTAssertEqual(Level(50, 200)?.target(120), 200)
        XCTAssertEqual(Level(50, 200)?.target(-3), 0)
    }

    func testTargetAndReadback() {
        var data = "50"
        let ddc = DDC { args in
            XCTAssertEqual(Array(args.prefix(2)), ["display", "selected"])
            XCTAssertEqual(args[3], "luminance")
            if args[2] == "max" { return "200" }
            if args[2] == "set" { data = args[4] }
            return data
        }
        XCTAssertTrue(ddc.apply("selected", brightness: 45, contrast: nil))
        XCTAssertEqual(data, "90")
    }

    func testFailureDoesNotWrite() {
        let ddc = DDC { args in
            XCTAssertFalse(args.contains("set"))
            return nil
        }
        XCTAssertFalse(ddc.apply("id", brightness: 40, contrast: nil))
    }

    func testWrongReadback() {
        let ddc = DDC { _ in "100" }
        XCTAssertFalse(ddc.apply("id", brightness: nil, contrast: 50))
    }

    func testSearchAliasesAndAntiConflation() {
        // Core OSD aliases map to real Glim controls.
        XCTAssertTrue(Hardware.matchesControl(code: 0x60, title: Hardware.names[0x60]!, query: "Signal source"))
        XCTAssertTrue(Hardware.matchesControl(code: 0x60, title: Hardware.names[0x60]!, query: "HDMI"))
        XCTAssertTrue(Hardware.matchesControl(code: 0x14, title: Hardware.names[0x14]!, query: "Color Temp/User"))
        XCTAssertTrue(Hardware.matchesControl(code: 0x0C, title: Hardware.names[0x0C]!, query: "Color Temp/User"))
        XCTAssertFalse(Hardware.matchesControl(code: 0x16, title: Hardware.names[0x16]!, query: "Color Temp/User"))
        XCTAssertTrue(Hardware.matchesControl(code: 0x16, title: Hardware.names[0x16]!, query: "RGB gain"))
        XCTAssertTrue(Hardware.matchesControl(code: 0x18, title: Hardware.names[0x18]!, query: "RGB gain"))
        XCTAssertTrue(Hardware.matchesControl(code: 0x1A, title: Hardware.names[0x1A]!, query: "RGB gain"))
        XCTAssertFalse(Hardware.matchesControl(code: 0x10, title: Hardware.names[0x10]!, query: "RGB gain"))
        XCTAssertTrue(Hardware.matchesControl(code: 0x20, title: Hardware.names[0x20]!, query: "H.Position"))
        XCTAssertTrue(Hardware.matchesControl(code: 0x30, title: Hardware.names[0x30]!, query: "V.Position"))
        XCTAssertTrue(Hardware.matchesControl(code: 0xCC, title: Hardware.names[0xCC]!, query: "Language"))
        XCTAssertTrue(Hardware.matchesControl(code: 0x60, title: Hardware.names[0x60]!, query: "0x60"))
        XCTAssertTrue(Hardware.matchesControl(code: 0x10, title: Hardware.names[0x10]!, query: "   "))

        // Anti-conflation: OSD position must not match image position, Auto Powerdown must not match Power.
        XCTAssertFalse(Hardware.matchesControl(code: 0x20, title: Hardware.names[0x20]!, query: "OSD H.Pos."))
        XCTAssertFalse(Hardware.matchesControl(code: 0x30, title: Hardware.names[0x30]!, query: "OSD V.Pos."))
        XCTAssertFalse(Hardware.matchesControl(code: 0x20, title: Hardware.names[0x20]!, query: "OSD position"))
        XCTAssertFalse(Hardware.matchesControl(code: 0x30, title: Hardware.names[0x30]!, query: "OSD position"))
        XCTAssertFalse(Hardware.matchesControl(code: 0xD6, title: Hardware.names[0xD6]!, query: "Auto Powerdown"))
        XCTAssertTrue(Hardware.matchesControl(code: 0xD6, title: Hardware.names[0xD6]!, query: "Power"))

        // Matched alias helper surfaces hint only when title/hex did not match directly.
        XCTAssertNil(Hardware.matchedAlias(code: 0x60, title: "Input source", query: "Input"))
        XCTAssertNil(Hardware.matchedAlias(code: 0x60, title: "Input source", query: "0x60"))
        XCTAssertEqual(Hardware.matchedAlias(code: 0x60, title: "Input source", query: "Signal source"), "Signal source")
        let tempHint = Hardware.matchedAlias(code: 0x14, title: "Colour preset", query: "Color Temp/User")
        XCTAssertNotNil(tempHint)
        XCTAssertTrue(tempHint!.contains("Color Temp"))
        XCTAssertTrue(tempHint!.contains("User"))

        // No hardcoded brand names in guide entries.
        let forbiddenBrands = [
            "dell", "benq", "asus", "lg", "samsung", "philips", "acer", "viewsonic",
            "comfortview", "elmb", "dyac", "trace free", "smartresponse", "freesync", "g-sync"
        ]
        for entry in MenuGuide.entries {
            let haystack = ([entry.label, entry.note] + entry.aliases + entry.vendorKeywords).joined(separator: " ").lowercased()
            for brand in forbiddenBrands {
                XCTAssertFalse(haystack.contains(brand))
            }
        }
    }

    func testMenuGuideGroupsStatusesAndMappings() {
        // Exact photographed groups and labels.
        XCTAssertEqual(MenuGuide.groupOrder, ["Misc", "Reset", "OSD", "Color Temp", "Image", "Picture"])
        let expected: [String: [String]] = [
            "Misc": ["Signal source", "Mute", "Volume", "MPRT"],
            "Reset": ["Image Auto Adjust", "Color Auto Adjust", "Reset", "Auto Powerdown", "Timecount", "OD / Overdrive"],
            "OSD": ["Language", "OSD H.Pos.", "OSD V.Pos.", "OSD timer", "Transparency"],
            "Color Temp": ["User", "Red", "Green", "Blue", "HDR"],
            "Image": ["H.Position", "V.Position", "Clock", "Phase", "Aspect", "Adaptive Sync"],
            "Picture": ["Brightness", "Contrast", "Backlight", "Low Blue Ray", "ECO / RTS", "DCR"]
        ]
        for (group, labels) in expected {
            let actual = MenuGuide.entries.filter { $0.group == group }.map(\.label)
            XCTAssertEqual(actual, labels)
        }

        // Check required clarifying notes.
        let entryById = Dictionary(uniqueKeysWithValues: MenuGuide.entries.map { ($0.id, $0) })
        XCTAssertTrue(entryById["image.clock"]!.note.contains("HDMI"))
        XCTAssertTrue(entryById["image.phase"]!.note.contains("HDMI"))
        XCTAssertTrue(entryById["image.h-position"]!.note.contains("OSD H.Pos."))
        XCTAssertTrue(entryById["image.v-position"]!.note.contains("OSD V.Pos."))
        XCTAssertTrue(entryById["osd.h-pos"]!.note.contains("0x20"))
        XCTAssertTrue(entryById["osd.v-pos"]!.note.contains("0x30"))
        XCTAssertTrue(entryById["reset.auto-powerdown"]!.note.contains("Power (0xD6)"))

        // Before scan: protected entries stay protected; others report notScanned.
        let preScan = MenuGuide.resolve(
            readings: [:], available: [], missed: [], silent: [], caps: [:], mappings: [:], hasScan: false
        ).flatMap(\.entries)
        XCTAssertEqual(preScan.first { $0.id == "misc.signal-source" }?.status, .notScanned)
        XCTAssertEqual(preScan.first { $0.id == "reset.reset" }?.status, .protected(advertisedCodes: []))

        // Scanned display state with available, missed, read-only, silent, protected, verified & unverified mappings.
        let readings: [Int: Reading] = [
            0x60: Reading("17 18")!,
            0x10: Reading("50 100")!,
            0xCC: Reading("2 13")!,
            0xE5: Reading("1 1")!,
            0xE6: Reading("0 1")!,
            0xE7: Reading("1 3")!
        ]
        let available: Set<Int> = [0x60, 0x10, 0xE5, 0xE6, 0xE7]
        let missed: Set<Int> = [0x10]
        let silent: Set<Int> = [0x86]
        let caps: [Int: [Int]] = [0x04: [], 0x08: [], 0x60: [17, 18], 0x86: [], 0xE5: [0, 1]]
        let mappings: [Int: Mapping] = [
            0xE5: Mapping(name: "HDR Mode", values: [0, 1], verified: true),
            0xE6: Mapping(name: "MPRT", values: [0, 1], verified: false),
            0xE7: Mapping(name: "Color Mode", values: [1, 2, 3], verified: true)
        ]

        let resolved = MenuGuide.resolve(
            readings: readings, available: available, missed: missed, silent: silent, caps: caps, mappings: mappings, hasScan: true
        ).flatMap(\.entries)
        let byId = Dictionary(uniqueKeysWithValues: resolved.map { ($0.id, $0) })

        XCTAssertEqual(byId["misc.signal-source"]?.status, .available(verifiedVendor: false))
        XCTAssertEqual(byId["misc.signal-source"]?.glimLabel, "Input source")
        XCTAssertEqual(byId["misc.signal-source"]?.location, "Display")

        XCTAssertEqual(byId["picture.brightness"]?.status, .cached(isAvailable: true, verifiedVendor: false))
        XCTAssertEqual(byId["osd.language"]?.status, .readOnly(verifiedVendor: false))
        XCTAssertEqual(byId["image.aspect"]?.status, .advertisedNoReply(codes: [0x86], verifiedVendor: false))
        XCTAssertTrue(byId["image.aspect"]!.status.offersDiscover)

        XCTAssertEqual(byId["reset.reset"]?.status, .protected(advertisedCodes: [0x04, 0x08]))
        XCTAssertFalse(byId["reset.reset"]!.status.offersDiscover)
        XCTAssertEqual(byId["reset.image-auto-adjust"]?.status, .protected(advertisedCodes: []))
        XCTAssertFalse(byId["reset.image-auto-adjust"]!.status.offersDiscover)
        XCTAssertEqual(byId["reset.color-auto-adjust"]?.status, .protected(advertisedCodes: []))
        XCTAssertFalse(byId["reset.color-auto-adjust"]!.status.offersDiscover)

        // Verified vendor mapping reflected as available without Discover prompt.
        XCTAssertEqual(byId["color-temp.hdr"]?.status, .available(verifiedVendor: true))
        XCTAssertEqual(byId["color-temp.hdr"]?.glimLabel, "HDR Mode")
        XCTAssertEqual(byId["color-temp.hdr"]?.matchedCodes, [0xE5])
        XCTAssertFalse(byId["color-temp.hdr"]!.status.offersDiscover)

        // Unverified vendor mapping stays unverified and keeps Discover prompt.
        XCTAssertEqual(byId["misc.mprt"]?.status, .mappedNoReading(verified: false, code: 0xE6, label: "MPRT"))
        XCTAssertTrue(byId["misc.mprt"]!.status.offersDiscover)

        // "Color Mode" must NOT false-match "OD / Overdrive".
        XCTAssertEqual(byId["reset.od-overdrive"]?.status, .unavailable(suggestDiscover: true))
        XCTAssertTrue(byId["reset.od-overdrive"]!.status.offersDiscover)

        // Absent HDR/MPRT search finds guide entries directly.
        let absentHDR = MenuGuide.resolve(
            readings: [0x10: Reading("50 100")!], available: [0x10], missed: [], silent: [], caps: [:], mappings: [:], hasScan: true, query: "HDR"
        ).flatMap(\.entries)
        XCTAssertEqual(absentHDR.map(\.id), ["color-temp.hdr"])
        XCTAssertEqual(absentHDR.first?.status, .unavailable(suggestDiscover: true))

        let absentMPRT = MenuGuide.resolve(
            readings: [0x10: Reading("50 100")!], available: [0x10], missed: [], silent: [], caps: [:], mappings: [:], hasScan: true, query: "MPRT"
        ).flatMap(\.entries)
        XCTAssertEqual(absentMPRT.map(\.id), ["misc.mprt"])
        XCTAssertEqual(absentMPRT.first?.status, .unavailable(suggestDiscover: true))

        // Search separates Image H.Position from OSD H.Pos.
        let imagePos = MenuGuide.resolve(
            readings: [:], available: [], missed: [], silent: [], caps: [:], mappings: [:], hasScan: true, query: "H.Position"
        ).flatMap(\.entries)
        XCTAssertEqual(imagePos.map(\.id), ["image.h-position"])

        let osdPos = MenuGuide.resolve(
            readings: [:], available: [], missed: [], silent: [], caps: [:], mappings: [:], hasScan: true, query: "OSD H.Pos."
        ).flatMap(\.entries)
        XCTAssertEqual(osdPos.map(\.id), ["osd.h-pos"])
    }
}
