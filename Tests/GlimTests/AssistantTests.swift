#if !STANDALONE
import XCTest
@testable import Glim
#endif

extension GlimTests {
    func testAdvisorParseValidResponses() throws {
        let general = try Advisor.parseResponse(#"{"reply":"DDC/CI lets macOS adjust monitor settings over the display cable.","proposal":null}"#)
        XCTAssertEqual(general.reply, "DDC/CI lets macOS adjust monitor settings over the display cable.")
        XCTAssertNil(general.proposal)

        let omitted = try Advisor.parseResponse(#"{"reply":"Try User picture mode if brightness is locked."}"#)
        XCTAssertEqual(omitted.reply, "Try User picture mode if brightness is locked.")
        XCTAssertNil(omitted.proposal)

        let change = try Advisor.parseResponse(#"{"reply":"Lowering brightness to 40%.","proposal":{"code":16,"value":40}}"#)
        XCTAssertEqual(change.reply, "Lowering brightness to 40%.")
        XCTAssertEqual(change.proposal, RawProposal(code: 16, value: 40))

        let fenced = """
        ```json
        {"reply":"Setting contrast to 55%.","proposal":{"code":18,"value":55}}
        ```
        """
        let fromFence = try Advisor.parseResponse(fenced)
        XCTAssertEqual(fromFence.proposal, RawProposal(code: 18, value: 55))

        let emptyReplyWithProposal = try Advisor.parseResponse(#"{"reply":"   ","proposal":{"code":16,"value":25}}"#)
        XCTAssertFalse(emptyReplyWithProposal.reply.isEmpty)
        XCTAssertEqual(emptyReplyWithProposal.proposal, RawProposal(code: 16, value: 25))

        let plain = try Advisor.parseResponse("Your monitor may ignore DDC commands while HDR is enabled.")
        XCTAssertEqual(plain.reply, "Your monitor may ignore DDC commands while HDR is enabled.")
        XCTAssertNil(plain.proposal)

        // New text-first envelope format with multiple actions.
        let envelope = """
        Setting up for comfortable night reading.
        @@GLIM_ACTIONS@@
        {"label":"Night reading","actions":[{"code":16,"value":30},{"code":18,"value":45}]}
        """
        let parsed = try Advisor.parseResponse(envelope)
        XCTAssertEqual(parsed.reply, "Setting up for comfortable night reading.")
        XCTAssertEqual(parsed.label, "Night reading")
        XCTAssertEqual(parsed.actions, [RawProposal(code: 16, value: 30), RawProposal(code: 18, value: 45)])
        XCTAssertNil(parsed.actionError)

        // Legacy sentinel still parses cleanly.
        let legacyEnvelope = """
        Setting brightness down.
        @@LUMA_ACTIONS@@
        {"label":"Dim","actions":[{"code":16,"value":25}]}
        """
        let legacyParsed = try Advisor.parseResponse(legacyEnvelope)
        XCTAssertEqual(legacyParsed.reply, "Setting brightness down.")
        XCTAssertEqual(legacyParsed.label, "Dim")
        XCTAssertEqual(legacyParsed.actions, [RawProposal(code: 16, value: 25)])
        XCTAssertNil(legacyParsed.actionError)
    }

    func testReplyEnvelopeSplitterBoundariesAndValidation() throws {
        let sentinel = ReplyEnvelopeSplitter.sentinel

        // Split across every possible single-index boundary for both new and legacy sentinels.
        for candidateSentinel in ReplyEnvelopeSplitter.sentinels {
            let candidateFull = "Hello world!\n\(candidateSentinel)\n{\"label\":\"Night\",\"actions\":[{\"code\":16,\"value\":30}]}"
            for split in 0...candidateFull.count {
                let idx = candidateFull.index(candidateFull.startIndex, offsetBy: split)
                let part1 = String(candidateFull[..<idx])
                let part2 = String(candidateFull[idx...])
                var splitter = ReplyEnvelopeSplitter()
                var emitted = splitter.feed(part1)
                XCTAssertFalse(emitted.contains("@@GLIM"))
                XCTAssertFalse(emitted.contains("@@LUMA"))
                emitted.append(splitter.feed(part2))
                XCTAssertFalse(emitted.contains("@@GLIM"))
                XCTAssertFalse(emitted.contains("@@LUMA"))
                let end = splitter.finishFlushing()
                emitted.append(end.flushedSuffix)
                XCTAssertEqual(emitted, "Hello world!\n")
                XCTAssertFalse(end.duplicateSentinel)
                XCTAssertNotNil(end.actionJSON)
                let block = try Advisor.parseActionBlock(end.actionJSON!)
                XCTAssertEqual(block.label, "Night")
                XCTAssertEqual(block.actions, [RawProposal(code: 16, value: 30)])
            }
        }

        // Character-by-character streaming never flashes partial sentinel (new or legacy).
        for candidateSentinel in ReplyEnvelopeSplitter.sentinels {
            let candidateFull = "Hello world!\n\(candidateSentinel)\n{\"label\":\"Night\",\"actions\":[{\"code\":16,\"value\":30}]}"
            var charSplitter = ReplyEnvelopeSplitter()
            var charEmitted = ""
            for ch in candidateFull {
                let chunk = charSplitter.feed(String(ch))
                XCTAssertFalse(chunk.contains("@"))
                charEmitted.append(chunk)
            }
            charEmitted.append(charSplitter.finishFlushing().flushedSuffix)
            XCTAssertEqual(charEmitted, "Hello world!\n")
        }

        // No sentinel flushes trailing '@' characters properly.
        var noSentinel = ReplyEnvelopeSplitter()
        var text = noSentinel.feed("Contact user@@GL")
        text.append(noSentinel.finishFlushing().flushedSuffix)
        XCTAssertEqual(text, "Contact user@@GL")

        var noLegacySentinel = ReplyEnvelopeSplitter()
        var legacyText = noLegacySentinel.feed("Contact user@@LU")
        legacyText.append(noLegacySentinel.finishFlushing().flushedSuffix)
        XCTAssertEqual(legacyText, "Contact user@@LU")

        // Duplicate sentinel rejected (even across chunk boundaries, including mixed new + legacy).
        var dupSplitter = ReplyEnvelopeSplitter()
        _ = dupSplitter.feed("Hi\n@@GLIM_ACT")
        _ = dupSplitter.feed("IONS@@\n{\"actions\":[{\"code\":16,\"value\":20}]}\n@@LUMA_")
        _ = dupSplitter.feed("ACTIONS@@\n{}")
        let dupEnd = dupSplitter.finishFlushing()
        XCTAssertTrue(dupEnd.duplicateSentinel)
        let dupParsed = try Advisor.parseResponse("Hi\n\(sentinel)\n{}\n\(sentinel)\n{}")
        XCTAssertTrue(dupParsed.actions.isEmpty)
        XCTAssertNotNil(dupParsed.actionError)

        // Action block strict validation rejects extra keys, >40 char label, 0 or >4 actions, floats/strings/dups.
        let badActionBlocks = [
            #"{"label":"Night","actions":[{"code":16,"value":30}],"extra":1}"#,
            #"{"label":"\#(String(repeating: "a", count: 41))","actions":[{"code":16,"value":30}]}"#,
            #"{"actions":[]}"#,
            #"{"actions":[{"code":16,"value":1},{"code":18,"value":2},{"code":19,"value":3},{"code":22,"value":4},{"code":24,"value":5}]}"#,
            #"{"actions":[{"code":16,"value":30,"extra":true}]}"#,
            #"{"actions":[{"code":"16","value":30}]}"#,
            #"{"actions":[{"code":16,"value":30.5}]}"#,
            #"{"actions":[{"code":16,"value":true}]}"#,
            #"{"actions":[{"code":16,"value":30},{"code":16,"value":40}]}"#,
            #"{"label":123,"actions":[{"code":16,"value":30}]}"#
        ]
        for json in badActionBlocks {
            XCTAssertThrowsError(try Advisor.parseActionBlock(json))
        }
    }

    func testStreamingParsers() {
        // SSEParser: split chunks, empty delta, comments, [DONE].
        var sse = SSEParser()
        XCTAssertEqual(sse.feed(": keep-alive\n\ndata: {\"choices\":[{\"delta\":{}}]}\n"), [])
        let part1 = sse.feed("data: {\"choices\":[{\"delta\":{\"con")
        XCTAssertEqual(part1, [])
        let part2 = sse.feed("tent\":\"Hello \"}}]}\r\ndata: {\"choices\":[{\"delta\":{\"content\":\"world\"}}]}\n\ndata: [DONE]\n")
        XCTAssertEqual(part2, [.delta("Hello "), .delta("world"), .done])
        XCTAssertEqual(sse.finish(), [])

        // ClaudeStreamParser: partial deltas ignore unrelated events and don't duplicate assistant/result.
        var claude = ClaudeStreamParser()
        let claudeStream = [
            #"{"type":"system","subtype":"init"}"#,
            #"{"type":"stream_event","event":{"type":"content_block_start","index":0}}"#,
            #"{"type":"stream_event","event":{"type":"content_block_delta","delta":{"type":"thinking_delta","thinking":"hmm"}}}"#,
            #"{"type":"stream_event","event":{"type":"content_block_delta","delta":{"type":"text_delta","text":"Hi "}}}"#,
            #"{"type":"stream_event","event":{"type":"content_block_delta","delta":{"type":"text_delta","text":"there"}}}"#,
            #"{"type":"assistant","message":{"content":[{"type":"text","text":"Hi there"}]}}"#,
            #"{"type":"result","result":"Hi there"}"#
        ].joined(separator: "\n") + "\n"
        let claudeMid = claudeStream.index(claudeStream.startIndex, offsetBy: claudeStream.count / 2)
        var claudeOut = claude.feed(String(claudeStream[..<claudeMid]))
        claudeOut.append(contentsOf: claude.feed(String(claudeStream[claudeMid...])))
        claudeOut.append(contentsOf: claude.finish())
        XCTAssertEqual(claudeOut.joined(), "Hi there")
        XCTAssertFalse(claude.sawError)

        // ClaudeStreamParser fallback when only assistant/result arrives (no partial deltas).
        var claudeResultOnly = ClaudeStreamParser()
        let resOut = claudeResultOnly.feed(#"{"type":"result","result":"Fallback reply"}"# + "\n")
        XCTAssertEqual(resOut, ["Fallback reply"])

        // AgyStreamParser: incremental deltas, ignore unrelated, no duplication on final result.
        var agy = AgyStreamParser()
        let agyLines = [
            #"{"type":"init","model":"test"}"#,
            #"{"type":"thinking","text":"reasoning"}"#,
            #"{"type":"text_delta","text":"Bright"}"#,
            #"{"type":"chunk","delta":{"text":"ness set."}}"#,
            #"{"type":"result","result":"Brightness set."}"#
        ].joined(separator: "\n") + "\n"
        XCTAssertEqual(agy.feed(agyLines).joined(), "Brightness set.")

        // AgyStreamParser plain-text fallback.
        var agyPlain = AgyStreamParser()
        var plainOut = agyPlain.feed("Plain line 1\nPlain line 2")
        plainOut.append(contentsOf: agyPlain.finish())
        XCTAssertEqual(plainOut.joined(), "Plain line 1\nPlain line 2")
    }

    func testAdvisorRejectsMalformedAndCommandPayloads() {
        let badPayloads = [
            "",
            "   \n\t ",
            "[]",
            #"[{"code":16,"value":40}]"#,
            #"{"reply":"ok","proposal":[{"code":16,"value":40}]}"#,
            #"{"reply":"ok","command":"rm -rf /","proposal":null}"#,
            #"{"shell":"echo hi"}"#,
            #"{"proposals":[{"code":16,"value":40}]}"#,
            #"{"reply":"ok","proposal":{"code":16,"value":40,"command":"set"}}"#,
            #"{"reply":"ok","proposal":{"code":"16","value":40}}"#,
            #"{"reply":"ok","proposal":{"code":16,"value":"40"}}"#,
            #"{"reply":"ok","proposal":{"code":16,"value":40.5}}"#,
            #"{"reply":"ok","proposal":{"code":16,"value":40.0}}"#,
            #"{"reply":"ok","proposal":{"code":true,"value":40}}"#,
            #"{"reply":"ok","proposal":{"code":16,"value":true}}"#,
            #"{"reply":"ok","proposal":{"code":16}}"#,
            #"{"code":16,"value":40}"#,
            #"{"reply":123,"proposal":null}"#,
            #"{"reply":"   ","proposal":null}"#,
            #"{"reply":"broken"#,
            #"Here is JSON: {"command":"ls","proposal":{"code":16,"value":40}}"#,
            "```\nnot json\n```"
        ]
        for payload in badPayloads {
            XCTAssertThrowsError(try Advisor.parseResponse(payload))
        }
    }

    func testControlSafetyTiersAndVolumeCap() {
        let r50 = Reading("50 100")!
        let rPreset = Reading("5 11")!
        let rMuteStd = Reading("2 2")!
        let rMuteBin = Reading("0 1")!
        let verifiedVendor = Mapping(name: "Vendor Mode", values: [0, 1], verified: true)
        let unverifiedVendor = Mapping(name: "Imported Mode", values: [0, 1], verified: false)

        // .auto codes
        for code in [0x10, 0x12, 0x13, 0x6B, 0x16, 0x18, 0x1A, 0x87, 0x8A, 0x90] {
            XCTAssertEqual(ControlSafety.safety(code: code, value: 40, current: r50, advertised: nil, mapping: nil), .auto)
        }
        // Volume +20 cap
        XCTAssertEqual(ControlSafety.safety(code: 0x62, value: 70, current: r50, advertised: nil, mapping: nil), .auto)
        XCTAssertEqual(ControlSafety.safety(code: 0x62, value: 71, current: r50, advertised: nil, mapping: nil), .confirm)
        XCTAssertEqual(ControlSafety.safety(code: 0x62, value: 10, current: r50, advertised: nil, mapping: nil), .auto)

        // 0x14 Colour preset: only advertised values
        XCTAssertEqual(ControlSafety.safety(code: 0x14, value: 5, current: rPreset, advertised: [1, 5, 11], mapping: nil), .auto)
        XCTAssertEqual(ControlSafety.safety(code: 0x14, value: 8, current: rPreset, advertised: [1, 5, 11], mapping: nil), .never)
        XCTAssertEqual(ControlSafety.safety(code: 0x14, value: 5, current: rPreset, advertised: nil, mapping: nil), .never)

        // 0x8D Mute (standard and binary)
        XCTAssertEqual(ControlSafety.safety(code: 0x8D, value: 1, current: rMuteStd, advertised: [1, 2], mapping: nil, muteEncoding: .mccs), .auto)
        XCTAssertEqual(ControlSafety.safety(code: 0x8D, value: 1, current: rMuteBin, advertised: nil, mapping: nil, muteEncoding: .binary(mutedValue: nil)), .auto)
        XCTAssertEqual(ControlSafety.safety(code: 0x8D, value: 2, current: rMuteBin, advertised: nil, mapping: nil, muteEncoding: .binary(mutedValue: nil)), .never)

        // .confirm codes
        for code in [0x0C, 0x20, 0x30, 0x0E, 0x3E] {
            XCTAssertEqual(ControlSafety.safety(code: code, value: 10, current: r50, advertised: nil, mapping: nil), .confirm)
        }
        XCTAssertEqual(ControlSafety.safety(code: 0xDC, value: 2, current: Reading("1 5")!, advertised: [1, 2], mapping: nil), .confirm)
        XCTAssertEqual(ControlSafety.safety(code: 0xE9, value: 1, current: Reading("0 1")!, advertised: nil, mapping: verifiedVendor), .confirm)

        // .never codes
        for code in [0x60, 0xD6, 0xCC, 0xCA, 0x01, 0x04, 0x05, 0x06, 0x08, 0x0A] {
            XCTAssertEqual(ControlSafety.safety(code: code, value: 1, current: Reading("1 4")!, advertised: [1, 2], mapping: nil), .never)
        }
        XCTAssertEqual(ControlSafety.safety(code: 0xE9, value: 1, current: Reading("0 1")!, advertised: nil, mapping: unverifiedVendor), .never)
        XCTAssertEqual(ControlSafety.safety(code: 0xE9, value: 1, current: Reading("0 1")!, advertised: nil, mapping: nil), .never)
    }

    func testAdvisorValidatesProposalGuardrails() throws {
        let readings: [Int: Reading] = [
            0x10: Reading("50 100")!,
            0x12: Reading("60 80")!,
            0x0C: Reading("35 63")!,
            0x60: Reading("17 3")!,
            0xD6: Reading("1 4")!,
            0xE1: Reading("1 2")!,
            0x87: Reading("120 100")!
        ]

        // Valid continuous control.
        let valid = try Advisor.resolveResponse(
            #"{"reply":"Setting brightness to 45%.","proposal":{"code":16,"value":45}}"#,
            userMessage: "Set brightness to 45",
            hasRecentProposal: false,
            displayID: "display-1",
            provider: "Antigravity",
            readings: readings
        )
        XCTAssertEqual(valid.proposal?.code, 0x10)
        XCTAssertEqual(valid.proposal?.value, 45)
        XCTAssertEqual(valid.proposal?.baselineValue, 50)
        XCTAssertEqual(valid.proposal?.baselineMax, 100)
        XCTAssertEqual(valid.proposal?.safety, .auto)
        XCTAssertNil(valid.notice)

        // Colour temperature (0x0C) is now confirm-only (NOT auto).
        let temp = try Advisor.resolveResponse(
            #"{"reply":"Adjusting colour temp.","proposal":{"code":12,"value":40}}"#,
            userMessage: "Set colour temp to 40",
            hasRecentProposal: false,
            displayID: "display-1",
            provider: "Antigravity",
            readings: readings
        )
        XCTAssertEqual(temp.proposal?.code, 0x0C)
        XCTAssertEqual(temp.proposal?.safety, .confirm)
        XCTAssertFalse(Advisor.shouldAutoApply(mode: .auto, userMessage: "Set colour temp to 40", hasRecentProposal: false, batch: temp.batch!))

        // Missing display rejected.
        let noDisplay = try Advisor.resolveResponse(
            #"{"reply":"Try 45%.","proposal":{"code":16,"value":45}}"#,
            userMessage: "Set brightness to 45",
            hasRecentProposal: false,
            displayID: "",
            provider: "Antigravity",
            readings: readings
        )
        XCTAssertNil(noDisplay.proposal)
        XCTAssertTrue(noDisplay.notice?.contains("no external display") == true)

        // Out of range rejected (contrast max is 80).
        let overMax = try Advisor.resolveResponse(
            #"{"reply":"Setting contrast to 90.","proposal":{"code":18,"value":90}}"#,
            userMessage: "Set contrast to 90",
            hasRecentProposal: false,
            displayID: "display-1",
            provider: "Antigravity",
            readings: readings
        )
        XCTAssertNil(overMax.proposal)
        XCTAssertTrue(overMax.notice?.contains("0–80") == true)

        // Negative value rejected.
        let negative = try Advisor.resolveResponse(
            #"{"reply":"Setting brightness.","proposal":{"code":16,"value":-5}}"#,
            userMessage: "Set brightness to -5",
            hasRecentProposal: false,
            displayID: "display-1",
            provider: "Antigravity",
            readings: readings
        )
        XCTAssertNil(negative.proposal)
        XCTAssertNotNil(negative.notice)

        // Blocked controls: discrete never (0x60, 0xD6), unverified vendor (0xE1), corrupt (0x87), missing (0x62).
        for code in [0x60, 0xD6, 0xE1, 0x87, 0x62] {
            let res = try Advisor.resolveResponse(
                #"{"reply":"Proposing change.","proposal":{"code":\#(code),"value":1}}"#,
                userMessage: "Set control to 1",
                hasRecentProposal: false,
                displayID: "display-1",
                provider: "Antigravity",
                readings: readings
            )
            XCTAssertNil(res.proposal)
            XCTAssertNotNil(res.notice)
        }
    }

    func testAdvisorExplicitRequestDetectionAndAutoMode() throws {
        // Explicit change requests & scene commands.
        XCTAssertTrue(Advisor.isExplicitChangeRequest("Set brightness to 45"))
        XCTAssertTrue(Advisor.isExplicitChangeRequest("Please lower contrast to 50%"))
        XCTAssertTrue(Advisor.isExplicitChangeRequest("Can you dim the screen to 30?"))
        XCTAssertTrue(Advisor.isExplicitChangeRequest("Could you turn down volume to 20?"))
        XCTAssertTrue(Advisor.isExplicitChangeRequest("Would you mind dimming brightness to 25?"))
        XCTAssertTrue(Advisor.isExplicitChangeRequest("Brightness 45"))
        XCTAssertTrue(Advisor.isExplicitChangeRequest("volume = 15"))
        XCTAssertTrue(Advisor.isExplicitChangeRequest("Make it brighter"))
        XCTAssertTrue(Advisor.isExplicitChangeRequest("night reading mode"))
        XCTAssertTrue(Advisor.isExplicitChangeRequest("set up for reading"))
        XCTAssertTrue(Advisor.isExplicitChangeRequest("actually 35", hasRecentProposal: true))
        XCTAssertTrue(Advisor.isExplicitChangeRequest("a bit lower", hasRecentProposal: true))
        XCTAssertTrue(Advisor.isExplicitChangeRequest("how about 40%", hasRecentProposal: true))

        // Informational / advice questions must not auto-apply.
        XCTAssertFalse(Advisor.isExplicitChangeRequest("What can you do?"))
        XCTAssertFalse(Advisor.isExplicitChangeRequest("What is my brightness?"))
        XCTAssertFalse(Advisor.isExplicitChangeRequest("Why is brightness locked?"))
        XCTAssertFalse(Advisor.isExplicitChangeRequest("How do I set brightness to 50?"))
        XCTAssertFalse(Advisor.isExplicitChangeRequest("Should I lower brightness at night?"))
        XCTAssertFalse(Advisor.isExplicitChangeRequest("Suggest a comfortable setup for night reading"))
        XCTAssertFalse(Advisor.isExplicitChangeRequest("Recommend brightness for coding"))
        XCTAssertFalse(Advisor.isExplicitChangeRequest("Can you explain contrast?"))
        XCTAssertFalse(Advisor.isExplicitChangeRequest("Would lowering brightness save power?"))
        XCTAssertFalse(Advisor.isExplicitChangeRequest("Could brightness be locked by HDR?"))
        XCTAssertFalse(Advisor.isExplicitChangeRequest("Explain brightness vs contrast"))
        XCTAssertFalse(Advisor.isExplicitChangeRequest("actually 35", hasRecentProposal: false))

        let ignored = try Advisor.resolveResponse(
            #"{"reply":"Lower brightness is easier on your eyes at night.","proposal":{"code":16,"value":30}}"#,
            userMessage: "Should I lower brightness at night?",
            hasRecentProposal: false,
            displayID: "display-1",
            provider: "OpenAI",
            readings: [0x10: Reading("70 100")!]
        )
        XCTAssertEqual(ignored.reply, "Lower brightness is easier on your eyes at night.")
        XCTAssertNil(ignored.proposal)
        XCTAssertTrue(ignored.notice?.contains("explicitly requested") == true)

        // Suggest prompt returns pending batch but NEVER auto-applies even in Auto mode.
        let suggestion = try Advisor.resolveResponse(
            "Here is a cozy setup.\n\(ReplyEnvelopeSplitter.sentinel)\n{\"label\":\"Night reading\",\"actions\":[{\"code\":16,\"value\":30},{\"code\":18,\"value\":45}]}",
            userMessage: "Suggest a comfortable setup for night reading",
            hasRecentProposal: false,
            displayID: "display-1",
            provider: "OpenAI",
            readings: [0x10: Reading("70 100")!, 0x12: Reading("60 100")!]
        )
        XCTAssertNotNil(suggestion.batch)
        XCTAssertFalse(Advisor.shouldAutoApply(mode: .auto, userMessage: "Suggest a comfortable setup for night reading", hasRecentProposal: false, batch: suggestion.batch!))

        // Imperative scene command in Auto mode auto-applies when all actions are .auto.
        let autoBatch = try Advisor.resolveResponse(
            "Applying night reading.\n\(ReplyEnvelopeSplitter.sentinel)\n{\"label\":\"Night reading\",\"actions\":[{\"code\":16,\"value\":30},{\"code\":18,\"value\":45}]}",
            userMessage: "night reading mode",
            hasRecentProposal: false,
            displayID: "display-1",
            provider: "OpenAI",
            readings: [0x10: Reading("70 100")!, 0x12: Reading("60 100")!]
        )
        XCTAssertTrue(Advisor.shouldAutoApply(mode: .auto, userMessage: "night reading mode", hasRecentProposal: false, batch: autoBatch.batch!))
        XCTAssertFalse(Advisor.shouldAutoApply(mode: .manual, userMessage: "night reading mode", hasRecentProposal: false, batch: autoBatch.batch!))

        // Volume jump > 20 downgrades batch to confirm-only even in Auto mode.
        let loudBatch = try Advisor.resolveResponse(
            "Turning volume up.\n\(ReplyEnvelopeSplitter.sentinel)\n{\"actions\":[{\"code\":98,\"value\":75}]}",
            userMessage: "set volume to 75",
            hasRecentProposal: false,
            displayID: "display-1",
            provider: "OpenAI",
            readings: [0x62: Reading("30 100")!]
        )
        XCTAssertEqual(loudBatch.batch?.actions.first?.safety, .confirm)
        XCTAssertFalse(Advisor.shouldAutoApply(mode: .auto, userMessage: "set volume to 75", hasRecentProposal: false, batch: loudBatch.batch!))
    }

    func testAdvisorUnsupportedFeature() {
        let baseReadings: [Int: Reading] = [0x10: Reading("50 100")!, 0x12: Reading("60 100")!]
        XCTAssertNotNil(Advisor.unsupportedFeature(in: "Turn on HDR", readings: baseReadings, mappings: [:]))
        XCTAssertNotNil(Advisor.unsupportedFeature(in: "Enable ECO mode", readings: baseReadings, mappings: [:]))
        XCTAssertNotNil(Advisor.unsupportedFeature(in: "Switch to RTS mode", readings: baseReadings, mappings: [:]))
        XCTAssertNotNil(Advisor.unsupportedFeature(in: "Set local dimming high", readings: baseReadings, mappings: [:]))
        XCTAssertNotNil(Advisor.unsupportedFeature(in: "Turn up overdrive", readings: baseReadings, mappings: [:]))
        XCTAssertNotNil(Advisor.unsupportedFeature(in: "Enable low blue light", readings: baseReadings, mappings: [:]))
        XCTAssertNotNil(Advisor.unsupportedFeature(in: "Lower backlight to 30", readings: baseReadings, mappings: [:]))

        // Present standard backlight (0x13) or verified vendor mapping clears the block.
        var withBacklight = baseReadings
        withBacklight[0x13] = Reading("40 100")!
        XCTAssertNil(Advisor.unsupportedFeature(in: "Lower backlight to 30", readings: withBacklight, mappings: [:]))
        XCTAssertNil(Advisor.unsupportedFeature(in: "Turn on HDR", readings: baseReadings, mappings: [0xE5: Mapping(name: "HDR mode", values: [0, 1], verified: true)]))
        // Unverified vendor mapping still reports unsupported.
        XCTAssertNotNil(Advisor.unsupportedFeature(in: "Turn on HDR", readings: baseReadings, mappings: [0xE5: Mapping(name: "HDR mode", values: [0, 1], verified: false)]))
        // Definitional questions pass through to AI.
        XCTAssertNil(Advisor.unsupportedFeature(in: "What is HDR?", readings: baseReadings, mappings: [:]))
    }

    func testAdvisorLocalCapabilityReply() {
        XCTAssertTrue(Advisor.isLocalCapabilityQuestion("What can you do?"))
        XCTAssertTrue(Advisor.isLocalCapabilityQuestion("  what can you do  "))
        XCTAssertTrue(Advisor.isLocalCapabilityQuestion("What can Glim do?"))
        XCTAssertTrue(Advisor.isLocalCapabilityQuestion("What can Luma do?"))
        XCTAssertFalse(Advisor.isLocalCapabilityQuestion("Set brightness to 40"))

        let noDisplay = Advisor.capabilityReply(
            displayName: "",
            displayID: "",
            readings: [:],
            mappings: [:],
            missed: []
        )
        XCTAssertTrue(noDisplay.contains("No external display"))

        let unscanned = Advisor.capabilityReply(
            displayName: "Studio Display",
            displayID: "disp-1",
            readings: [:],
            mappings: [:],
            missed: []
        )
        XCTAssertTrue(unscanned.contains("Studio Display"))
        XCTAssertTrue(unscanned.contains("No scan is cached"))

        let scanned = Advisor.capabilityReply(
            displayName: "Dell U2723QE",
            displayID: "disp-2",
            readings: [
                0x10: Reading("50 100")!,
                0x12: Reading("70 100")!,
                0x0C: Reading("35 63")!,
                0x60: Reading("17 3")!,
                0xE1: Reading("1 2")!
            ],
            mappings: [0xE1: Mapping(name: "Vendor Mode", values: [1, 2], verified: true)],
            missed: [0x12]
        )
        XCTAssertTrue(scanned.contains("Dell U2723QE"))
        XCTAssertTrue(scanned.contains("Brightness (0x10): 50%"))
        XCTAssertTrue(scanned.contains("Contrast (0x12): 70%"))
        XCTAssertTrue(scanned.contains("cached"))
        XCTAssertTrue(scanned.contains("Colour temperature (0x0C)"))
        XCTAssertTrue(scanned.contains("Vendor Mode (0xE1)"))
        XCTAssertTrue(scanned.contains("blocked"))

        // Local display count and list questions.
        let displayQuestions = [
            "how many displays I have connected ?",
            "How many monitors are connected?",
            "Which displays are connected?",
            "What external monitors do I have connected?",
            "Which display is selected?",
            "List connected displays",
            "connected monitors",
            "monitor count",
            "How many screens are plugged in?",
            "Can you tell me how many displays are connected?"
        ]
        for question in displayQuestions {
            XCTAssertTrue(Advisor.isLocalDisplayQuestion(question))
        }
        let nonDisplayQuestions = [
            "What can you do?",
            "Set brightness to 40",
            "Why isn't my monitor connected?",
            "Which display should I buy?",
            "How many displays does this Mac support?",
            "How many displays are connected and why is one dim?"
        ]
        for question in nonDisplayQuestions {
            XCTAssertFalse(Advisor.isLocalDisplayQuestion(question))
        }

        let noActive = Advisor.connectedDisplaysReply(screens: [], selectedID: "", builtInCount: 0)
        XCTAssertTrue(noActive.contains("0 built-in, 0 external"))

        let builtInOnly = Advisor.connectedDisplaysReply(screens: [], selectedID: "", builtInCount: 1)
        XCTAssertTrue(builtInOnly.contains("1 active display connected (1 built-in, 0 external)"))
        XCTAssertTrue(builtInOnly.contains("External: none connected"))

        let oneExternal = Advisor.connectedDisplaysReply(
            screens: [Monitor(id: "ext-11111111", name: "Dell U2723QE")],
            selectedID: "ext-11111111",
            builtInCount: 1
        )
        XCTAssertTrue(oneExternal.contains("2 active displays connected (1 built-in, 1 external)"))
        XCTAssertTrue(oneExternal.contains("Built-in: 1 active"))
        XCTAssertTrue(oneExternal.contains("External: Dell U2723QE · selected"))

        let duplicateExternals = Advisor.connectedDisplaysReply(
            screens: [
                Monitor(id: "ext-1111aaaa", name: "LG UltraFine"),
                Monitor(id: "ext-2222bbbb", name: "LG UltraFine")
            ],
            selectedID: "ext-2222bbbb",
            builtInCount: 0
        )
        XCTAssertTrue(duplicateExternals.contains("2 active displays connected (0 built-in, 2 external)"))
        XCTAssertTrue(duplicateExternals.contains("Built-in: none active"))
        XCTAssertTrue(duplicateExternals.contains("External: LG UltraFine (ext-1111)"))
        XCTAssertTrue(duplicateExternals.contains("External: LG UltraFine (ext-2222) · selected"))

        let unselectedExternal = Advisor.connectedDisplaysReply(
            screens: [Monitor(id: "ext-3333cccc", name: "Studio Display")],
            selectedID: "",
            builtInCount: 1
        )
        XCTAssertTrue(unselectedExternal.contains("External: Studio Display"))
        XCTAssertFalse(unselectedExternal.contains("· selected"))
        XCTAssertTrue(unselectedExternal.contains("No external display is selected"))
    }

    func testAdvisorLocalSnapshotRequests() {
        let positives = [
            "can I create a custom setting for me ? can you save this current setting as fav",
            "can you save this current setting as fav",
            "Save current settings as favourite",
            "save this as a favorite",
            "save my current monitor settings as a preset",
            "save as fav",
            "create a custom favourite",
            "create a custom setting for me",
            "take a snapshot of my current settings",
            "save a snapshot",
            "add current settings to my favourites",
            "snapshot my current monitor settings",
            "hey glim save my current settings as a favourite",
            "luma save my current settings as a favourite",
            "ok save my current settings as a favourite",
            "hey glim please save as fav",
            "please can you save a snapshot"
        ]
        for prompt in positives {
            XCTAssertTrue(Advisor.isLocalSnapshotRequest(prompt))
        }

        let negatives = [
            "What is a favourite?",
            "How do I save a favourite?",
            "Should I save this as a preset?",
            "What can you do?",
            "How many displays are connected?",
            "Set brightness to 45",
            "Set brightness to 30 and save it as fav",
            "Save a scan snapshot",
            "Save vendor map",
            "Save my OpenAI key",
            "Delete my favourite",
            "Remove favourite",
            "Rename favourite",
            "Reorder favourites",
            "Create a custom resolution",
            "Create a custom preset for coding",
            "Is HDR my fav?",
            "List my favourites",
            "Apply Night preset"
        ]
        for prompt in negatives {
            XCTAssertFalse(Advisor.isLocalSnapshotRequest(prompt))
        }

        let opened = Advisor.snapshotReply(issue: nil, count: 6, displayName: "Dell U2723QE")
        XCTAssertTrue(opened.contains("Save favourite sheet"))
        XCTAssertTrue(opened.contains("6 confirmed safe hardware settings"))
        XCTAssertTrue(opened.contains("Dell U2723QE"))

        let blocked = Advisor.snapshotReply(issue: "Turn off Software dimming to save a hardware snapshot.", count: 0, displayName: "Dell U2723QE")
        XCTAssertTrue(blocked.contains("Turn off Software dimming"))
        XCTAssertTrue(blocked.contains("No changes were made"))
    }

    func testAdvisorContextBoundsAndSecrets() throws {
        let fakeOpenAIKey = "sk-proj-1234567890abcdefghijklmnopqrstuvwxyz"
        let fakeBearer = "Bearer eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.payload.sig"
        XCTAssertTrue(Advisor.containsSecret(fakeOpenAIKey))
        XCTAssertTrue(Advisor.containsSecret(fakeBearer))
        XCTAssertTrue(Advisor.containsSecret("-----BEGIN RSA PRIVATE KEY-----\nabc"))
        XCTAssertFalse(Advisor.containsSecret("Set brightness to 45% on my desk monitor"))

        let redacted = Advisor.redactSecrets("Key is \(fakeOpenAIKey) ok")
        XCTAssertFalse(redacted.contains(fakeOpenAIKey))
        XCTAssertTrue(redacted.contains("[redacted]"))

        let responseWithEchoedSecret = try Advisor.parseResponse(
            #"{"reply":"Never share \#(fakeOpenAIKey) in chat.","proposal":null}"#
        )
        XCTAssertFalse(responseWithEchoedSecret.reply.contains(fakeOpenAIKey))
        XCTAssertTrue(responseWithEchoedSecret.reply.contains("[redacted]"))

        // Context keeps only the most recent bounded messages and stays under maxChars.
        let history = (1...12).map { i in
            ChatMessage(
                role: i % 2 == 1 ? .user : .assistant,
                text: "Message \(i) " + String(repeating: "x", count: 120),
                batch: i == 10 ? ChatActionBatch(
                    label: "Brightness",
                    actions: [ChatAction(
                        code: 0x10,
                        value: 40,
                        baseline: Reading("50 100")!,
                        displayID: "d1",
                        provider: "Antigravity"
                    )],
                    displayID: "d1",
                    provider: "Antigravity",
                    state: .applied([0x10: Reading("40 100")!])
                ) : nil
            )
        }
        let bounded = Advisor.buildContext(from: history, maxMessages: 6, maxChars: 500)
        XCTAssertTrue(bounded.count <= 500)
        XCTAssertFalse(bounded.contains("Message 1 "))
        XCTAssertTrue(bounded.contains("Message 12 "))
        XCTAssertTrue(bounded.contains("0x10 = 40, applied"))

        let localReply = Advisor.capabilityReply(
            displayName: "Dell U2723QE",
            displayID: "d1",
            readings: [0x10: Reading("50 100")!],
            mappings: [:],
            missed: []
        )
        let localDisplayPrompt = "how many displays I have connected ?"
        let localDisplayReply = Advisor.connectedDisplaysReply(
            screens: [
                Monitor(id: "d1", name: "Dell U2723QE"),
                Monitor(id: "d2", name: "LG UltraFine")
            ],
            selectedID: "d1",
            builtInCount: 1
        )
        let localHistory = [
            history[9],
            ChatMessage(role: .user, text: Advisor.whatCanYouDoPrompt),
            ChatMessage(role: .assistant, text: localReply, isLocal: true),
            ChatMessage(role: .user, text: localDisplayPrompt),
            ChatMessage(role: .assistant, text: localDisplayReply, isLocal: true),
            history[10]
        ]
        let filteredContext = Advisor.buildContext(from: localHistory)
        XCTAssertTrue(filteredContext.contains("Message 10 "))
        XCTAssertTrue(filteredContext.contains("Message 11 "))
        XCTAssertFalse(filteredContext.contains(Advisor.whatCanYouDoPrompt))
        XCTAssertFalse(filteredContext.contains(localDisplayPrompt))
        XCTAssertFalse(filteredContext.contains("Dell U2723QE"))
        XCTAssertFalse(filteredContext.contains("LG UltraFine"))
        XCTAssertFalse(filteredContext.contains("active displays connected"))

        let prompt = Advisor.buildPrompt(
            message: "Try 35",
            history: localHistory,
            displayName: "Dell U2723QE",
            descriptors: SliderDescriptor.available(
                readings: [0x10: Reading("50 100")!, 0x0C: Reading("35 63")!],
                mappings: [:]
            ),
            hasScan: true,
            unavailable: ["HDR", "Backlight"]
        )
        XCTAssertTrue(prompt.contains("Brightness (0x10)"))
        XCTAssertTrue(prompt.contains("Colour temperature (0x0C): current 35, range 0-63, confirm"))
        XCTAssertTrue(prompt.contains("Unavailable on this display"))
        XCTAssertTrue(prompt.contains("HDR"))
        XCTAssertTrue(prompt.contains("Active display: Selected display"))
        XCTAssertFalse(prompt.contains("Dell U2723QE"))
        XCTAssertFalse(prompt.contains("LG UltraFine"))
        XCTAssertTrue(prompt.contains("User message: Try 35"))
        XCTAssertTrue(prompt.contains(ReplyEnvelopeSplitter.sentinel))

        let noDisplayPrompt = Advisor.buildPrompt(
            message: "Hello",
            history: [],
            displayName: "",
            descriptors: [],
            hasScan: false
        )
        XCTAssertTrue(noDisplayPrompt.contains("Active display: None selected"))

        // Every prompt carries the monitor-only rule, ahead of untrusted history and the user message.
        for text in [prompt, noDisplayPrompt] {
            let rule = text.range(of: Advisor.scopeRule)
            let user = text.range(of: "User message:")
            XCTAssertTrue(rule != nil && user != nil && rule!.upperBound <= user!.lowerBound)
        }
        XCTAssertFalse(prompt.contains("Omit the delimiter completely for general questions"))
    }

    func testAdvisorStaleGuards() {
        let readings = [0x10: Reading("50 100")!]
        var batch = ChatActionBatch(
            label: "Brightness",
            actions: [ChatAction(
                code: 0x10,
                value: 40,
                baseline: Reading("50 100")!,
                displayID: "disp-a",
                provider: "Antigravity"
            )],
            displayID: "disp-a",
            provider: "Antigravity"
        )
        XCTAssertTrue(Advisor.canApply(
            batch,
            currentDisplayID: "disp-a",
            currentProvider: "Antigravity",
            readings: readings,
            occupied: false,
            chatBusy: false
        ))
        XCTAssertNil(Advisor.stalenessReason(
            batch,
            currentDisplayID: "disp-a",
            currentProvider: "Antigravity",
            readings: readings
        ))

        XCTAssertFalse(Advisor.canApply(batch, currentDisplayID: "disp-a", currentProvider: "Antigravity", readings: readings, occupied: true, chatBusy: false))
        XCTAssertFalse(Advisor.canApply(batch, currentDisplayID: "disp-a", currentProvider: "Antigravity", readings: readings, occupied: false, chatBusy: true))
        XCTAssertNotNil(Advisor.stalenessReason(batch, currentDisplayID: "disp-b", currentProvider: "Antigravity", readings: readings))
        XCTAssertNotNil(Advisor.stalenessReason(batch, currentDisplayID: "disp-a", currentProvider: "OpenAI", readings: readings))
        XCTAssertNotNil(Advisor.stalenessReason(batch, currentDisplayID: "disp-a", currentProvider: "Antigravity", readings: [0x10: Reading("50 200")!]))
        XCTAssertNotNil(Advisor.stalenessReason(batch, currentDisplayID: "disp-a", currentProvider: "Antigravity", readings: [:]))

        batch.state = .applied([0x10: Reading("40 100")!])
        XCTAssertFalse(Advisor.canApply(batch, currentDisplayID: "disp-a", currentProvider: "Antigravity", readings: readings, occupied: false, chatBusy: false))
    }

    func testAdvisorCLIBinaryDiscovery() {
        let missing = Advisor.cliBinaryPath(for: "Antigravity", directories: ["/nonexistent/glim-test-bin"])
        XCTAssertNil(missing)
        XCTAssertNil(Advisor.cliBinaryPath(for: "OpenAI", directories: ["/usr/bin", "/bin"]))
    }
}
