import Foundation
import CoreFoundation
import CryptoKit

struct Reading: Equatable, Codable {
    let value: Int
    let max: Int
    init?(_ response: String?) {
        guard let parts = response?.split(separator: " "), parts.count == 2,
              let v = UInt16(parts[0]), let m = UInt16(parts[1]) else { return nil }
        value = Int(v)
        max = Int(m)
    }
    init(value: Int, max: Int) {
        self.value = value
        self.max = max
    }
}

enum MuteEncoding: Codable, Equatable {
    case mccs
    case binary(mutedValue: Int?)

    var isBinary: Bool {
        if case .binary = self { return true }
        return false
    }
}

struct Mapping: Codable, Equatable {
    let name: String
    let values: [Int]
    var labels: [Int: String]?
    var verified: Bool
    var risk: String?
    var notes: String?

    init(
        name: String,
        values: [Int],
        labels: [Int: String]? = nil,
        verified: Bool = true,
        risk: String? = nil,
        notes: String? = nil
    ) {
        self.name = name
        self.values = values
        self.labels = labels
        self.verified = verified
        self.risk = risk
        self.notes = notes
    }

    private enum CodingKeys: String, CodingKey {
        case name, values, labels, verified, risk, notes
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        name = try container.decode(String.self, forKey: .name)
        values = try container.decode([Int].self, forKey: .values)
        labels = try container.decodeIfPresent([Int: String].self, forKey: .labels)
        verified = try container.decodeIfPresent(Bool.self, forKey: .verified) ?? true
        risk = try container.decodeIfPresent(String.self, forKey: .risk)
        notes = try container.decodeIfPresent(String.self, forKey: .notes)
    }
}

enum ControlSafety: Equatable {
    case auto
    case confirm
    case never

    static let autoCodes: Set<Int> = [
        0x10, 0x12, 0x13, 0x6B, 0x16, 0x18, 0x1A, 0x87, 0x8A, 0x90, 0x62, 0x14, 0x8D
    ]
    static let confirmCodes: Set<Int> = [
        0x0C, 0xDC, 0x20, 0x30, 0x0E, 0x3E
    ]
    static let neverCodes: Set<Int> = [
        0x60, 0xD6, 0xCC, 0xCA, 0x01, 0x04, 0x05, 0x06, 0x08, 0x0A
    ]
    static let maxAutoVolumeJump = 20

    static func safety(
        code: Int,
        value: Int,
        current: Reading?,
        advertised: [Int]?,
        mapping: Mapping?,
        muteEncoding: MuteEncoding? = nil
    ) -> ControlSafety {
        if neverCodes.contains(code) || Hardware.writeOnly.contains(code) {
            return .never
        }
        if (0xE0...0xFF).contains(code) {
            guard let mapping, mapping.verified else { return .never }
            return .confirm
        }
        if code == 0x14 {
            guard let advertised, advertised.contains(value) else { return .never }
            return .auto
        }
        if code == 0x8D {
            guard let current else { return .never }
            let options = Hardware.choices(code, current, advertised, mapping, muteEncoding: muteEncoding)
            return options.contains(value) ? .auto : .never
        }
        if code == 0xDC {
            guard let advertised, advertised.contains(value) else { return .never }
            return .confirm
        }
        if code == 0x62 {
            if let current, value - current.value > maxAutoVolumeJump {
                return .confirm
            }
            return .auto
        }
        if autoCodes.contains(code) {
            return .auto
        }
        if confirmCodes.contains(code) {
            return .confirm
        }
        return .never
    }

    static func tier(
        for code: Int,
        mapping: Mapping? = nil
    ) -> ControlSafety {
        if neverCodes.contains(code) || Hardware.writeOnly.contains(code) {
            return .never
        }
        if (0xE0...0xFF).contains(code) {
            return mapping?.verified == true ? .confirm : .never
        }
        if autoCodes.contains(code) { return .auto }
        if confirmCodes.contains(code) { return .confirm }
        return .never
    }
}

enum Hardware {
    static let names = [
        0x0B:"Temperature step", 0x0C:"Colour temperature",
        0x02:"New control value", 0x52:"Active control",
        0x6D:"Red backlight", 0x6F:"Green backlight", 0x71:"Blue backlight",
        0x8F:"Treble", 0x91:"Bass", 0x93:"Balance",
        0x10:"Brightness", 0x12:"Contrast", 0x13:"Backlight", 0x6B:"White backlight",
        0x14:"Colour preset", 0x16:"Red gain", 0x18:"Green gain", 0x1A:"Blue gain",
        0x60:"Input source", 0x62:"Volume", 0x8D:"Mute", 0x87:"Sharpness",
        0x86:"Aspect ratio", 0x8A:"Saturation", 0x90:"Hue", 0xDC:"Display mode",
        0xCC:"Menu language", 0xD6:"Power", 0xCA:"On-screen menu",
        0x20:"Horizontal position", 0x30:"Vertical position", 0x0E:"Clock", 0x3E:"Phase",
        0x6C:"Red black level",0x6E:"Green black level",0x70:"Blue black level",
        0xAC:"Horizontal frequency",0xAE:"Vertical frequency",
        0xB2:"Sub-pixel layout", 0xB6:"Display technology",
        0xC6:"Application enable key", 0xC8:"Controller type", 0xC9:"Firmware level",
        0xDF:"MCCS version"
    ]
    static let writeOnlyNames = [
        0x01:"Degauss",
        0x04:"Restore factory defaults",
        0x05:"Restore brightness & contrast",
        0x06:"Restore geometry",
        0x08:"Restore colour defaults",
        0x0A:"Restore factory TV defaults"
    ]
    static let continuous: Set<Int> = [0x0C,0x6D,0x6F,0x71,0x8F,0x91,0x93,0x10,0x12,0x13,0x6B,0x16,0x18,0x1A,0x62,0x87,0x8A,0x90,0x20,0x30,0x0E,0x3E,0x6C,0x6E,0x70]
    static let discrete: Set<Int> = [0x14,0x60,0x86,0xDC,0xCC,0x8D,0xD6]
    static let advertisedOnlyInfo: Set<Int> = [0x02, 0x52, 0xB2, 0xB6, 0xC6, 0xC8, 0xC9]
    static let info: Set<Int> = [0x02, 0x52, 0xB2, 0xB6, 0xC6, 0xC8, 0xC9, 0xAC, 0xAE, 0xDF]
    static let writeOnly: Set<Int> = [0x01, 0x04, 0x05, 0x06, 0x08, 0x0A]
    static let picturePresetAffectedCodes = [0x10, 0x12, 0x0C, 0x16, 0x18, 0x1A]
    static let controlGroups = ["Picture", "Colour", "Audio", "Display", "System"]

    static func presetFirstOrder(_ a: Int, _ b: Int) -> Bool {
        func priority(_ code: Int) -> Int {
            switch code {
            case 0xDC: return 0
            case 0x14: return 1
            default: return 2
            }
        }
        let pa = priority(a), pb = priority(b)
        return pa == pb ? a < b : pa < pb
    }

    static let searchAliases: [Int: [String]] = [
        // Picture
        0x10: ["Luminance", "Picture Brightness"],
        0x12: ["Picture Contrast"],
        0x13: ["Backlight Level", "Luminance Backlight"],
        0x6B: ["Backlight", "White Level", "Backlight White"],
        0x87: ["Image Sharpness"],
        0xDC: ["Picture Mode", "Scene Mode", "Preset Mode", "Application Mode"],
        // Colour
        0x14: ["Color preset", "Color Temp", "Color Temp.", "Color Temperature", "Colour Temperature", "User", "User 1"],
        0x0C: ["Color Temp", "Color Temp.", "Color Temperature", "Kelvin", "User"],
        0x0B: ["Color Temp step", "Colour temperature step", "Kelvin step"],
        0x16: ["Red", "RGB Gain", "R Gain", "Color Temp Red", "Colour Temp Red"],
        0x18: ["Green", "RGB Gain", "G Gain", "Color Temp Green", "Colour Temp Green"],
        0x1A: ["Blue", "RGB Gain", "B Gain", "Color Temp Blue", "Colour Temp Blue"],
        0x6C: ["Red Offset", "Black Level Red"],
        0x6E: ["Green Offset", "Black Level Green"],
        0x70: ["Blue Offset", "Black Level Blue"],
        0x8A: ["Color Saturation", "Colour Saturation"],
        0x90: ["Tint"],
        // Audio
        0x62: ["Audio Volume", "Speaker Volume", "Sound"],
        0x8D: ["Audio Mute", "Sound Off", "Silence"],
        // Display (image geometry only — never include OSD here)
        0x60: ["Signal source", "Signal", "Input", "Source", "HDMI", "DisplayPort", "DP", "VGA", "DVI"],
        0x20: ["H.Position", "H Position", "H.Pos", "H Pos", "Image H.Position", "Image Horizontal Position"],
        0x30: ["V.Position", "V Position", "V.Pos", "V Pos", "Image V.Position", "Image Vertical Position"],
        0x0E: ["Image Clock", "Pixel Clock", "H.Clock"],
        0x3E: ["Image Phase", "Clock Phase", "Fine Tune"],
        0x86: ["Aspect", "Image Aspect", "Scaling", "Image Ratio"],
        // System (Power never includes Auto Powerdown)
        0xCC: ["Language", "OSD Language", "OSD"],
        0xCA: ["OSD", "OSD Menu", "On Screen Display"],
        0xD6: ["Power Mode", "Standby", "Display Power"]
    ]

    static func aliases(for code: Int) -> [String] {
        searchAliases[code] ?? []
    }

    static func normalizeSearch(_ text: String) -> String {
        let lowered = text.lowercased()
        var result = ""
        var lastWasSpace = true
        for scalar in lowered.unicodeScalars {
            if CharacterSet.alphanumerics.contains(scalar) {
                result.append(Character(scalar))
                lastWasSpace = false
            } else if !lastWasSpace {
                result.append(" ")
                lastWasSpace = true
            }
        }
        if result.last == " " { result.removeLast() }
        return result
    }

    static func searchMatches(query: String, fields: [String]) -> Bool {
        let normalizedQuery = normalizeSearch(query)
        guard !normalizedQuery.isEmpty else { return true }
        let normalizedFields = fields.map(normalizeSearch).filter { !$0.isEmpty }
        if normalizedFields.contains(where: { $0.contains(normalizedQuery) }) {
            return true
        }
        let tokens = normalizedQuery.split(separator: " ").map(String.init)
        guard !tokens.isEmpty else { return false }
        let combinedTokens = normalizedFields.flatMap { $0.split(separator: " ").map(String.init) }
        return tokens.allSatisfy { token in
            combinedTokens.contains { $0.hasPrefix(token) }
        }
    }

    static func matchesControl(code: Int, title: String, query: String) -> Bool {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return true }
        let fields = [title, hex(code)] + aliases(for: code)
        return searchMatches(query: trimmed, fields: fields)
    }

    static func matchedAlias(code: Int, title: String, query: String) -> String? {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        if searchMatches(query: trimmed, fields: [title, hex(code)]) { return nil }
        let list = aliases(for: code)
        if let exact = list.first(where: { searchMatches(query: trimmed, fields: [$0]) }) {
            return exact
        }
        var remaining = Set(normalizeSearch(trimmed).split(separator: " ").map(String.init))
        var picked: [String] = []
        var used = Set<String>()
        while !remaining.isEmpty && picked.count < 3 {
            var bestAlias: String?
            var bestCovered: Set<String> = []
            for alias in list {
                let norm = normalizeSearch(alias)
                guard !used.contains(norm) else { continue }
                let aliasTokens = norm.split(separator: " ").map(String.init)
                let covered = remaining.filter { token in aliasTokens.contains { $0.hasPrefix(token) } }
                if covered.count > bestCovered.count {
                    bestCovered = covered
                    bestAlias = alias
                }
            }
            guard let bestAlias, !bestCovered.isEmpty else { break }
            picked.append(bestAlias)
            used.insert(normalizeSearch(bestAlias))
            remaining.subtract(bestCovered)
        }
        return picked.isEmpty ? list.first : picked.joined(separator: " · ")
    }

    static func group(for code: Int, available: Bool = true) -> String {
        guard available else { return "Read only" }
        switch code {
        case 0x10,0x12,0x13,0x6B,0x87,0xDC: return "Picture"
        case 0x0C,0x14,0x16,0x18,0x1A,0x6C...0x71,0x8A,0x90: return "Colour"
        case 0x62,0x8D,0x8F,0x91,0x93: return "Audio"
        case 0x0E,0x20,0x30,0x3E,0x60,0x86: return "Display"
        default: return "System"
        }
    }

    static func displayValue(_ code: Int, _ value: Int, step: Int?) -> String {
        if code == 0x0C, let step, step > 0 {
            let kelvin = 3000 + step * value
            if (3000...20000).contains(kelvin) { return "\(kelvin) K" }
        }
        return String(value)
    }

    static func infoValue(_ code: Int, _ value: Int) -> String? {
        switch code {
        case 0xB6:
            let panels = [
                1: "CRT (shadow mask)", 2: "CRT (aperture grille)", 3: "LCD (active matrix)",
                4: "LCoS", 5: "Plasma", 6: "OLED", 7: "Electroluminescent", 8: "MEM", 9: "FED"
            ]
            return panels[value]
        case 0xC8:
            let controllers = [
                1: "Conexant", 2: "Genesis", 3: "Macronix", 4: "MRT", 5: "Mstar",
                6: "Myson", 7: "Philips", 8: "Pixelworks", 9: "Realtek", 10: "Sage",
                11: "Silicon Image", 12: "SmartASIC", 13: "STMicroelectronics", 14: "Topro",
                15: "Trumpion", 16: "Welltrend", 17: "Samsung", 18: "Novatek", 19: "STK",
                20: "Silicon Optics", 21: "Texas Instruments", 22: "Analogix",
                23: "Quantum Data", 24: "NXP", 25: "Chrontel", 26: "Parade",
                27: "THine", 28: "Trident", 29: "Micros", 0xFF: "Unknown / vendor"
            ]
            return controllers[value] ?? "ID \(hex(value))"
        case 0xB2:
            let layouts = [
                0: "Undefined", 1: "RGB vertical", 2: "RGB horizontal",
                3: "BGR vertical", 4: "BGR horizontal", 5: "Quad (RG/BG)",
                6: "Quad (RG/GB)", 7: "Delta (triad)", 8: "Mosaic"
            ]
            return layouts[value]
        case 0xDF:
            guard value > 0 else { return nil }
            let major = (value >> 8) & 0xFF
            let minor = value & 0xFF
            return "\(major).\(minor)"
        case 0xC9:
            return String(format: "0x%04X", value)
        case 0xAC:
            guard value > 0 else { return nil }
            return String(format: "%.1f kHz", Double(value) / 1000.0)
        case 0xAE:
            guard value > 0 else { return nil }
            return String(format: "%.1f Hz", Double(value) / 100.0)
        default:
            return nil
        }
    }

    static func pictureHint(_ readings: [Int:Reading]) -> String? {
        guard readings[0x10] != nil || readings[0x12] != nil else { return nil }
        let hint = "If brightness is locked, try User or Standard picture mode, then check HDR."
        return readings[0x13] == nil && readings[0x6B] == nil
            ? hint + " No separate backlight reading." : hint
    }

    static func hex(_ n: Int) -> String { String(format:"0x%02X", n) }

    static func parseCode(_ raw: String) -> Int? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let value: Int?
        if trimmed.lowercased().hasPrefix("0x") {
            value = Int(trimmed.dropFirst(2), radix: 16)
        } else if trimmed.allSatisfy({ $0.isNumber }) {
            value = Int(trimmed, radix: 10)
        } else {
            value = Int(trimmed, radix: 16)
        }
        guard let value, (0...255).contains(value) else { return nil }
        return value
    }

    static func muteEncoding(
        for reading: Reading,
        advertised: [Int]?,
        stored: MuteEncoding? = nil
    ) -> MuteEncoding {
        if let adv = advertised, !adv.isEmpty {
            if adv.contains(0) && adv.contains(1) && !adv.contains(2) {
                if case .binary = stored { return stored! }
                return .binary(mutedValue: nil)
            }
            if adv.contains(1) && adv.contains(2) {
                return .mccs
            }
            if adv.contains(0) && !adv.contains(2) {
                if case .binary = stored { return stored! }
                return .binary(mutedValue: nil)
            }
        }
        if case .binary = stored { return stored! }
        if reading.max == 1 || reading.value == 0 || (reading.max == 0 && (0...1).contains(reading.value)) {
            return .binary(mutedValue: nil)
        }
        return .mccs
    }

    static func label(
        _ code: Int,
        _ v: Int,
        muteEncoding: MuteEncoding? = nil,
        mapping: Mapping? = nil
    ) -> String {
        if (0xE0...0xFF).contains(code), let custom = mapping?.labels?[v], !custom.isEmpty {
            return custom
        }
        if code == 0x8D, case .binary(let mutedValue) = muteEncoding {
            if let mutedValue {
                return v == mutedValue ? "Muted" : "Unmuted"
            }
            return "\(v) (non-standard)"
        }
        let labels = [
            0x60:[1:"VGA 1",2:"VGA 2",3:"DVI 1",4:"DVI 2",15:"DisplayPort 1",16:"DisplayPort 2",17:"HDMI 1",18:"HDMI 2"],
            0x14:[1:"sRGB",2:"Native",4:"5000 K",5:"6500 K",6:"7500 K",8:"9300 K",11:"User 1"],
            0xD6:[1:"On",2:"Standby",3:"Suspend",4:"Off"],
            0x8D:[1:"Mute",2:"Unmute"],
            0xCC:[1:"Chinese (traditional)",2:"English",3:"French",4:"German",6:"Italian",10:"Spanish",13:"Chinese (simplified)"]
        ]
        return labels[code]?[v] ?? hex(v)
    }

    static func choices(
        _ code: Int,
        _ r: Reading,
        _ advertised: [Int]?,
        _ mapping: Mapping?,
        muteEncoding: MuteEncoding? = nil
    ) -> [Int] {
        if (0xE0...0xFF).contains(code) { return mapping?.values.filter { (0...65535).contains($0) } ?? [] }
        guard discrete.contains(code) else { return [] }
        if code == 0xD6 { return (advertised ?? []).filter { (1...4).contains($0) } }
        if code == 0x8D {
            let encoding = muteEncoding ?? Self.muteEncoding(for: r, advertised: advertised, stored: nil)
            if case .binary = encoding {
                return (0...1).contains(r.value) ? [0, 1] : []
            }
            return [1, 2].contains(r.value) ? [1, 2] : []
        }
        return advertised ?? []
    }

    static func allows(
        _ code: Int,
        _ r: Reading,
        _ v: Int,
        _ advertised: [Int]?,
        _ mapping: Mapping?,
        muteEncoding: MuteEncoding? = nil
    ) -> Bool {
        if writeOnly.contains(code) { return false }
        if continuous.contains(code) { return r.max > 0 && r.value <= r.max && (0...r.max).contains(v) }
        return choices(code, r, advertised, mapping, muteEncoding: muteEncoding).contains(v)
    }

    static func strictInt(_ raw: Any?) -> Int? {
        guard let number = raw as? NSNumber else { return nil }
        if CFGetTypeID(number) == CFBooleanGetTypeID() { return nil }
        if CFNumberIsFloatType(number) { return nil }
        var out: Int64 = 0
        guard CFNumberGetValue(number, .sInt64Type, &out),
              let exact = Int(exactly: out) else { return nil }
        return exact
    }

    static func strictBool(_ raw: Any?) -> Bool? {
        guard let number = raw as? NSNumber,
              CFGetTypeID(number) == CFBooleanGetTypeID() else { return nil }
        return number.boolValue
    }
}

struct BatchActionRequest: Equatable {
    let code: Int
    let value: Int
    let baseline: Reading
}

struct BatchActionResult: Equatable {
    enum Outcome: Equatable {
        case applied(Reading)
        case drifted(Reading)
        case unconfirmed(Reading?)
        case failed(String)
    }
    let code: Int
    let target: Int
    let baseline: Reading
    let outcome: Outcome
}

struct BatchApplyResult: Equatable {
    let results: [BatchActionResult]
    let refreshedPictureReadings: [Int: Reading]
    let appliedReadings: [Int: Reading]
    let snapshotBaselines: [Int: Reading]
}

struct BatchUndoResult: Equatable {
    let restored: [Int: Reading]
    let skipped: [Int: String]
    let failed: [Int: String]
}

extension DDC {
    func pair(_ id: String, _ code: Int) -> Reading? {
        guard !Hardware.writeOnly.contains(code) else { return nil }
        return Reading(run(["display",id,"pair",Hardware.hex(code)]))
    }

    func scan(_ id: String, extra: Set<Int>) -> ([Int:[Int]], [Int:Reading]) {
        let caps = Capabilities.parse(run(["display",id,"get","caps"]) ?? "")
        var readings = [Int:Reading]()
        let baseCodes = Set(Hardware.names.keys).subtracting(Hardware.advertisedOnlyInfo)
        let advertisedInfo = Set(caps.keys).intersection(Hardware.info)
        let codes = baseCodes
            .union(advertisedInfo)
            .union(caps.keys.filter { $0 >= 0xE0 })
            .union(extra.filter { (0xE0...0xFF).contains($0) })
            .subtracting(Hardware.writeOnly)
        for code in codes.sorted() { readings[code] = pair(id,code) }
        return (caps, readings)
    }

    func verifyVendorMapping(display: String, code: Int, mapping: Mapping) -> (verified: Bool, reading: Reading?) {
        guard (0xE0...0xFF).contains(code), !Hardware.writeOnly.contains(code) else {
            return (false, nil)
        }
        guard let current = pair(display, code) else {
            return (false, nil)
        }
        return (mapping.values.contains(current.value), current)
    }

    func applyBatch(
        display: String,
        actions: [BatchActionRequest],
        caps: [Int: [Int]],
        mappings: [Int: Mapping],
        muteEncoding: MuteEncoding?,
        settleDelay: TimeInterval = 0.10,
        ignoreBaselineDrift: Bool = false,
        onProgress: ((Int) -> Void)? = nil
    ) -> BatchApplyResult {
        var results: [BatchActionResult] = []
        var appliedReadings: [Int: Reading] = [:]
        var snapshotBaselines: [Int: Reading] = [:]
        var presetChanged = false
        let orderedActions = ignoreBaselineDrift
            ? actions.sorted { Hardware.presetFirstOrder($0.code, $1.code) }
            : actions

        for (index, action) in orderedActions.enumerated() {
            defer { onProgress?(index + 1) }

            let safety = ControlSafety.safety(
                code: action.code,
                value: action.value,
                current: action.baseline,
                advertised: caps[action.code],
                mapping: mappings[action.code],
                muteEncoding: muteEncoding
            )
            guard safety != .never else {
                results.append(BatchActionResult(
                    code: action.code, target: action.value, baseline: action.baseline,
                    outcome: .failed("Blocked by safety rules")
                ))
                continue
            }

            guard let fresh = pair(display, action.code) else {
                results.append(BatchActionResult(
                    code: action.code, target: action.value, baseline: action.baseline,
                    outcome: .failed("Read failed")
                ))
                continue
            }

            if !ignoreBaselineDrift {
                guard fresh.value == action.baseline.value && fresh.max == action.baseline.max else {
                    results.append(BatchActionResult(
                        code: action.code, target: action.value, baseline: action.baseline,
                        outcome: .drifted(fresh)
                    ))
                    continue
                }
            } else {
                let freshSafety = ControlSafety.safety(
                    code: action.code,
                    value: action.value,
                    current: fresh,
                    advertised: caps[action.code],
                    mapping: mappings[action.code],
                    muteEncoding: muteEncoding
                )
                guard freshSafety != .never else {
                    results.append(BatchActionResult(
                        code: action.code, target: action.value, baseline: action.baseline,
                        outcome: .failed("Blocked by safety rules")
                    ))
                    continue
                }
            }

            guard Hardware.allows(
                action.code, fresh, action.value,
                caps[action.code], mappings[action.code],
                muteEncoding: muteEncoding
            ) else {
                results.append(BatchActionResult(
                    code: action.code, target: action.value, baseline: action.baseline,
                    outcome: .failed("Value out of range")
                ))
                continue
            }

            snapshotBaselines[action.code] = fresh

            if fresh.value == action.value {
                appliedReadings[action.code] = fresh
                results.append(BatchActionResult(
                    code: action.code, target: action.value, baseline: fresh,
                    outcome: .applied(fresh)
                ))
                continue
            }

            if action.code == 0x14 || action.code == 0xDC {
                let affected = action.code == 0xDC
                    ? ([0x14] + Hardware.picturePresetAffectedCodes)
                    : Hardware.picturePresetAffectedCodes
                for pic in affected where snapshotBaselines[pic] == nil {
                    if let r = pair(display, pic) {
                        snapshotBaselines[pic] = r
                    }
                }
            }

            guard run(["display", display, "set", Hardware.hex(action.code), String(action.value)]) != nil else {
                results.append(BatchActionResult(
                    code: action.code, target: action.value, baseline: fresh,
                    outcome: .failed("Write failed")
                ))
                continue
            }

            if settleDelay > 0 { Thread.sleep(forTimeInterval: settleDelay) }
            let readback = pair(display, action.code)
            if action.code == 0x14 || action.code == 0xDC { presetChanged = true }
            if let readback, readback.value == action.value {
                appliedReadings[action.code] = readback
                results.append(BatchActionResult(
                    code: action.code, target: action.value, baseline: fresh,
                    outcome: .applied(readback)
                ))
            } else {
                if let readback {
                    appliedReadings[action.code] = readback
                }
                results.append(BatchActionResult(
                    code: action.code, target: action.value, baseline: fresh,
                    outcome: .unconfirmed(readback)
                ))
            }
        }

        var refreshedPictureReadings: [Int: Reading] = [:]
        if presetChanged {
            for pic in Hardware.picturePresetAffectedCodes {
                if let r = pair(display, pic) {
                    refreshedPictureReadings[pic] = r
                    if snapshotBaselines[pic] != nil && appliedReadings[pic] == nil {
                        appliedReadings[pic] = r
                    }
                }
            }
        }

        return BatchApplyResult(
            results: results,
            refreshedPictureReadings: refreshedPictureReadings,
            appliedReadings: appliedReadings,
            snapshotBaselines: snapshotBaselines
        )
    }

    func undoBatch(
        display: String,
        baselines: [Int: Reading],
        expected: [Int: Reading],
        caps: [Int: [Int]],
        mappings: [Int: Mapping],
        muteEncoding: MuteEncoding?,
        settleDelay: TimeInterval = 0.10
    ) -> BatchUndoResult {
        // Snapshot current readings before restoring 0x14 so side-effect changes aren't mistaken for user edits.
        var initialReadings: [Int: Reading] = [:]
        var failed: [Int: String] = [:]
        var skipped: [Int: String] = [:]
        var restored: [Int: Reading] = [:]

        for code in baselines.keys.sorted() {
            let name = mappings[code]?.name ?? Hardware.names[code] ?? Hardware.hex(code)
            guard let current = pair(display, code) else {
                failed[code] = "\(name) could not be read"
                continue
            }
            initialReadings[code] = current
        }

        // Restore colour preset (0x14) first if it was changed so picture codes settle cleanly.
        let ordered = baselines.keys.sorted { a, b in
            if a == 0x14 { return true }
            if b == 0x14 { return false }
            return a < b
        }

        for code in ordered {
            guard let target = baselines[code], let initial = initialReadings[code] else { continue }
            let name = mappings[code]?.name ?? Hardware.names[code] ?? Hardware.hex(code)
            if let exp = expected[code], (initial.value != exp.value || initial.max != exp.max) {
                if initial.value == target.value {
                    restored[code] = initial
                } else {
                    skipped[code] = "\(name) changed since — left as is"
                }
                continue
            }
            let current = (code == 0x14 || baselines[0x14] == nil) ? initial : (pair(display, code) ?? initial)
            if current.value == target.value {
                restored[code] = current
                continue
            }
            guard Hardware.allows(
                code, current, target.value,
                caps[code], mappings[code],
                muteEncoding: muteEncoding
            ) else {
                skipped[code] = "\(name) baseline is no longer allowed — left as is"
                continue
            }
            guard run(["display", display, "set", Hardware.hex(code), String(target.value)]) != nil else {
                failed[code] = "\(name) restore failed"
                continue
            }
            if settleDelay > 0 { Thread.sleep(forTimeInterval: settleDelay) }
            if let readback = pair(display, code), readback.value == target.value {
                restored[code] = readback
            } else {
                failed[code] = "\(name) restore unconfirmed"
            }
        }

        return BatchUndoResult(restored: restored, skipped: skipped, failed: failed)
    }
}

/// Shareable vendor control map schema (`glim.vendor-map/1`; also imports legacy `luma.vendor-map/1`). No serial numbers or UUIDs.
struct VendorMap: Codable, Equatable {
    static let formatIdentifier = "glim.vendor-map/1"
    static let legacyFormatIdentifier = "luma.vendor-map/1"
    static let supportedFormatIdentifiers: Set<String> = [formatIdentifier, legacyFormatIdentifier]
    static let maxControls = 32

    struct MonitorInfo: Codable, Equatable {
        let edidVendor: UInt32
        let edidProduct: UInt32
        let modelName: String
        let controller: String?
        let mccs: String?
        let capsHash: String
    }

    struct ValueEntry: Codable, Equatable {
        let raw: Int
        let label: String
    }

    struct ControlEntry: Codable, Equatable {
        let code: String
        let name: String
        let values: [ValueEntry]
        let verified: Bool
        let risk: String
        let notes: String?
    }

    enum ValidationError: String, LocalizedError {
        case invalidJSON = "The file is not valid JSON."
        case invalidFormat = "Unsupported vendor map format (expected glim.vendor-map/1 or luma.vendor-map/1)."
        case extraKeys = "The file contains unexpected keys and was rejected."
        case invalidMonitor = "Monitor metadata is invalid or missing."
        case tooManyControls = "Vendor map exceeds the 32-control limit."
        case invalidControl = "One or more control entries are invalid."
        case invalidCode = "Control codes must be in the vendor range 0xE0–0xFF."
        case invalidValue = "Control values must be unique integers in 0–65535."
        case invalidRisk = "Control risk must be \"safe\" or \"disruptive\"."

        var errorDescription: String? { rawValue }
    }

    let format: String
    let monitor: MonitorInfo
    let controls: [ControlEntry]

    static func capsHash(for caps: [Int: [Int]]) -> String {
        let canonical = caps.keys.sorted().map { code in
            let vals = (caps[code] ?? []).sorted().map { Hardware.hex($0) }.joined(separator: ",")
            return "\(Hardware.hex(code)):[\(vals)]"
        }.joined(separator: ";")
        let digest = SHA256.hash(data: Data(canonical.utf8))
        return digest.map { String(format: "%02x", $0) }.joined()
    }

    static func build(
        monitor: Monitor,
        cache: DisplayCache,
        mappings: [Int: Mapping]
    ) -> VendorMap {
        let controller = cache.readings[0xC8].flatMap { Hardware.infoValue(0xC8, $0.value) }
        let mccs = cache.readings[0xDF].flatMap { Hardware.infoValue(0xDF, $0.value) }
        let entries: [ControlEntry] = mappings.keys.sorted()
            .filter { (0xE0...0xFF).contains($0) }
            .prefix(maxControls)
            .compactMap { code in
                guard let mapping = mappings[code] else { return nil }
                let vals = mapping.values.filter { (0...65535).contains($0) }.sorted().map { v in
                    ValueEntry(raw: v, label: mapping.labels?[v] ?? "Value \(v)")
                }
                guard !vals.isEmpty else { return nil }
                let risk = mapping.risk == "disruptive" ? "disruptive" : "safe"
                return ControlEntry(
                    code: Hardware.hex(code),
                    name: mapping.name,
                    values: vals,
                    verified: mapping.verified,
                    risk: risk,
                    notes: mapping.notes
                )
            }
        return VendorMap(
            format: formatIdentifier,
            monitor: MonitorInfo(
                edidVendor: monitor.vendor,
                edidProduct: monitor.model,
                modelName: monitor.name,
                controller: controller,
                mccs: mccs,
                capsHash: capsHash(for: cache.capabilities)
            ),
            controls: entries
        )
    }

    func encodePretty() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try encoder.encode(self)
    }

    static func decodeStrict(_ data: Data) throws -> VendorMap {
        guard let root = try? JSONSerialization.jsonObject(with: data, options: []),
              let dict = root as? [String: Any] else {
            throw ValidationError.invalidJSON
        }
        let outerAllowed: Set<String> = ["format", "monitor", "controls"]
        guard Set(dict.keys).isSubset(of: outerAllowed),
              dict.count == outerAllowed.count else {
            throw ValidationError.extraKeys
        }
        guard let format = dict["format"] as? String,
              supportedFormatIdentifiers.contains(format) else {
            throw ValidationError.invalidFormat
        }
        guard let mDict = dict["monitor"] as? [String: Any] else {
            throw ValidationError.invalidMonitor
        }
        let monitorAllowed: Set<String> = ["edidVendor", "edidProduct", "modelName", "controller", "mccs", "capsHash"]
        guard Set(mDict.keys).isSubset(of: monitorAllowed) else {
            throw ValidationError.extraKeys
        }
        guard let vendorInt = Hardware.strictInt(mDict["edidVendor"]), vendorInt >= 0,
              let vendor = UInt32(exactly: vendorInt),
              let productInt = Hardware.strictInt(mDict["edidProduct"]), productInt >= 0,
              let product = UInt32(exactly: productInt),
              let modelName = mDict["modelName"] as? String,
              let capsHash = mDict["capsHash"] as? String else {
            throw ValidationError.invalidMonitor
        }
        var controller: String?
        if let raw = mDict["controller"], !(raw is NSNull) {
            guard let s = raw as? String else { throw ValidationError.invalidMonitor }
            controller = s
        }
        var mccs: String?
        if let raw = mDict["mccs"], !(raw is NSNull) {
            guard let s = raw as? String else { throw ValidationError.invalidMonitor }
            mccs = s
        }

        guard let rawControls = dict["controls"] as? [[String: Any]] else {
            throw ValidationError.invalidControl
        }
        guard rawControls.count <= maxControls else {
            throw ValidationError.tooManyControls
        }

        let controlAllowed: Set<String> = ["code", "name", "values", "verified", "risk", "notes"]
        let valueAllowed: Set<String> = ["raw", "label"]
        var parsedControls: [ControlEntry] = []
        var seenCodes = Set<Int>()

        for cDict in rawControls {
            guard Set(cDict.keys).isSubset(of: controlAllowed) else {
                throw ValidationError.extraKeys
            }
            guard let codeStr = cDict["code"] as? String,
                  let code = parseVendorCodeStrict(codeStr),
                  seenCodes.insert(code).inserted else {
                throw ValidationError.invalidCode
            }
            guard let name = cDict["name"] as? String,
                  !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                throw ValidationError.invalidControl
            }
            guard let verified = Hardware.strictBool(cDict["verified"]) else {
                throw ValidationError.invalidControl
            }
            guard let risk = cDict["risk"] as? String, risk == "safe" || risk == "disruptive" else {
                throw ValidationError.invalidRisk
            }
            var notes: String?
            if let raw = cDict["notes"], !(raw is NSNull) {
                guard let s = raw as? String else { throw ValidationError.invalidControl }
                notes = s
            }
            guard let rawValues = cDict["values"] as? [[String: Any]], !rawValues.isEmpty else {
                throw ValidationError.invalidValue
            }
            var parsedValues: [ValueEntry] = []
            var seenValues = Set<Int>()
            for vDict in rawValues {
                guard Set(vDict.keys) == valueAllowed else {
                    throw ValidationError.extraKeys
                }
                guard let raw = Hardware.strictInt(vDict["raw"]),
                      (0...65535).contains(raw),
                      seenValues.insert(raw).inserted,
                      let label = vDict["label"] as? String else {
                    throw ValidationError.invalidValue
                }
                parsedValues.append(ValueEntry(raw: raw, label: label))
            }
            parsedControls.append(ControlEntry(
                code: Hardware.hex(code),
                name: name.trimmingCharacters(in: .whitespacesAndNewlines),
                values: parsedValues,
                verified: verified,
                risk: risk,
                notes: notes
            ))
        }

        return VendorMap(
            format: format,
            monitor: MonitorInfo(
                edidVendor: vendor,
                edidProduct: product,
                modelName: modelName,
                controller: controller,
                mccs: mccs,
                capsHash: capsHash
            ),
            controls: parsedControls
        )
    }

    private static func parseVendorCodeStrict(_ str: String) -> Int? {
        guard str.count == 4, str.lowercased().hasPrefix("0x"),
              let code = Int(str.dropFirst(2), radix: 16),
              (0xE0...0xFF).contains(code) else {
            return nil
        }
        return code
    }

    func modelMatches(_ current: Monitor) -> Bool {
        if monitor.edidVendor != 0 && current.vendor != 0 {
            return monitor.edidVendor == current.vendor && monitor.edidProduct == current.model
        }
        return monitor.modelName.caseInsensitiveCompare(current.name) == .orderedSame
    }

    /// Imported mappings ALWAYS start unverified until confirmed on the connected monitor.
    func toUnverifiedMappings() -> [Int: Mapping] {
        var result: [Int: Mapping] = [:]
        for entry in controls {
            guard let code = Self.parseVendorCodeStrict(entry.code) else { continue }
            var labels: [Int: String] = [:]
            for v in entry.values { labels[v.raw] = v.label }
            result[code] = Mapping(
                name: entry.name,
                values: entry.values.map(\.raw).sorted(),
                labels: labels,
                verified: false,
                risk: entry.risk,
                notes: entry.notes
            )
        }
        return result
    }
}

/// A scan is a partial observation. Missing replies must never erase prior values.
struct DisplayCache: Codable {
    var capabilities = [Int:[Int]]()
    var readings = [Int:Reading]()
    var missed = Set<Int>()
    var silent = Set<Int>()
    var muteEncoding: MuteEncoding?
    var lastScan: Date?
    var reusedCapabilities = false

    init() {}

    private enum CodingKeys: String, CodingKey {
        case capabilities, readings, missed, silent, muteEncoding, lastScan, reusedCapabilities
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        capabilities = try container.decodeIfPresent([Int: [Int]].self, forKey: .capabilities) ?? [:]
        readings = try container.decodeIfPresent([Int: Reading].self, forKey: .readings) ?? [:]
        missed = try container.decodeIfPresent(Set<Int>.self, forKey: .missed) ?? []
        silent = try container.decodeIfPresent(Set<Int>.self, forKey: .silent) ?? []
        muteEncoding = try container.decodeIfPresent(MuteEncoding.self, forKey: .muteEncoding)
        lastScan = try container.decodeIfPresent(Date.self, forKey: .lastScan)
        reusedCapabilities = try container.decodeIfPresent(Bool.self, forKey: .reusedCapabilities) ?? false
    }

    mutating func merge(_ caps: [Int:[Int]], _ values: [Int:Reading]) {
        lastScan = Date()
        reusedCapabilities = caps.isEmpty && !capabilities.isEmpty
        if !caps.isEmpty { capabilities = caps }
        missed = Set(readings.keys).subtracting(values.keys)
        readings.merge(values) { _, new in new }
        silent = Set(capabilities.keys).subtracting(readings.keys).subtracting(Hardware.writeOnly)
        if let muteReading = readings[0x8D] {
            muteEncoding = Hardware.muteEncoding(
                for: muteReading,
                advertised: capabilities[0x8D],
                stored: muteEncoding
            )
        }
    }

    mutating func verify(_ code: Int, _ value: Reading?) {
        if let value {
            readings[code] = value
            missed.remove(code)
            silent.remove(code)
            if code == 0x8D {
                muteEncoding = Hardware.muteEncoding(
                    for: value,
                    advertised: capabilities[0x8D],
                    stored: muteEncoding
                )
            }
        } else if readings[code] != nil {
            missed.insert(code)
        }
    }

    var summary: String {
        guard let lastScan else { return "Press Scan to load this display’s controls." }
        let source = reusedCapabilities ? "advertised (cached)" : "advertised"
        let silentPart = silent.isEmpty ? "" : " · \(silent.count) silent"
        return "\(readings.count) known · \(missed.count) unconfirmed\(silentPart) · \(capabilities.count) \(source) · " +
            lastScan.formatted(date:.abbreviated,time:.shortened)
    }
}

/// Keep only the latest requested position for each slider while the bus is busy.
struct SliderQueue {
    private(set) var targets = [Int:Int]()
    private var order = [Int]()
    var active: Bool { !targets.isEmpty }

    mutating func request(_ code: Int, _ target: Int) {
        if targets[code] == nil { order.append(code) }
        targets[code] = target
    }

    var next: (Int,Int)? {
        guard let code = order.first, let value = targets[code] else { return nil }
        return (code,value)
    }

    mutating func finish(_ code: Int, _ sent: Int) {
        order.removeAll { $0 == code }
        if targets[code] == sent { targets.removeValue(forKey:code) }
        else if targets[code] != nil { order.append(code) }
    }
}

extension DDC {
    func adjust(_ display: String, code: Int, target: Int, expectedMax: Int) -> Reading? {
        guard let current = pair(display,code), current.max == expectedMax,
              Hardware.continuous.contains(code),
              Hardware.allows(code,current,target,nil,nil) else { return nil }
        if current.value == target { return current }
        guard run(["display",display,"set",Hardware.hex(code),String(target)]) != nil else { return nil }
        Thread.sleep(forTimeInterval:0.09)
        return pair(display,code)
    }
}

struct DashboardLayout: Codable {
    static let defaults = [0x10,0x12,0x62,0x87,0x0C,0x14,0x13,0x6B]
    private var added = [Int]()
    private var hidden = Set<Int>()
    private(set) var seen = Set<Int>()

    init() {}

    private enum CodingKeys: String, CodingKey {
        case added, hidden, seen
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        added = try container.decodeIfPresent([Int].self, forKey: .added) ?? []
        hidden = try container.decodeIfPresent(Set<Int>.self, forKey: .hidden) ?? []
        seen = try container.decodeIfPresent(Set<Int>.self, forKey: .seen) ?? []
    }

    func visible(in available: Set<Int>) -> [Int] {
        (Self.defaults + added).filter { available.contains($0) && !hidden.contains($0) }
    }
    mutating func pin(_ code: Int, enabled: Bool) {
        if enabled {
            hidden.remove(code)
            if !Self.defaults.contains(code) && !added.contains(code) { added.append(code) }
        } else {
            hidden.insert(code)
            added.removeAll { $0 == code }
        }
    }
    mutating func markSeen(_ codes: Set<Int>) {
        seen.formUnion(codes)
    }
    func newControls(in available: Set<Int>) -> Set<Int> {
        guard !seen.isEmpty else { return [] }
        return available.subtracting(seen)
    }
}

struct CLICommand: Equatable {
    enum Action: Equatable {
        case scan
        case get(code: Int)
        case set(code: Int, value: Int)
        case preset(name: String)
    }

    let action: Action
    let displayQuery: String?
    let json: Bool

    static func isHeadless(_ arguments: [String]) -> Bool {
        arguments.contains("--scan") ||
            arguments.contains("--get") ||
            arguments.contains("--set") ||
            arguments.contains("--preset")
    }

    static func parse(_ arguments: [String]) -> Result<CLICommand, CLIError>? {
        guard isHeadless(arguments) else { return nil }
        var displayQuery: String?
        var json = false
        var action: Action?
        var i = 1
        while i < arguments.count {
            let arg = arguments[i]
            switch arg {
            case "--json":
                json = true
            case "--display":
                guard i + 1 < arguments.count else { return .failure(.message("Missing value for --display")) }
                i += 1
                displayQuery = arguments[i]
            case "--scan":
                guard action == nil else { return .failure(.message("Specify only one of --scan, --get, --set, or --preset")) }
                action = .scan
            case "--get":
                guard action == nil else { return .failure(.message("Specify only one of --scan, --get, --set, or --preset")) }
                guard i + 1 < arguments.count, let code = Hardware.parseCode(arguments[i + 1]) else {
                    return .failure(.message("Invalid or missing code for --get"))
                }
                i += 1
                action = .get(code: code)
            case "--set":
                guard action == nil else { return .failure(.message("Specify only one of --scan, --get, --set, or --preset")) }
                guard i + 1 < arguments.count else { return .failure(.message("Missing <code>=<value> for --set")) }
                i += 1
                let parts = arguments[i].split(separator: "=", maxSplits: 1)
                guard parts.count == 2,
                      let code = Hardware.parseCode(String(parts[0])),
                      let value = Int(parts[1].trimmingCharacters(in: .whitespaces)),
                      (0...65535).contains(value) else {
                    return .failure(.message("Expected --set <code>=<value> (e.g. --set 0x10=50)"))
                }
                action = .set(code: code, value: value)
            case "--preset":
                guard action == nil else { return .failure(.message("Specify only one of --scan, --get, --set, or --preset")) }
                guard i + 1 < arguments.count, !arguments[i + 1].trimmingCharacters(in: .whitespaces).isEmpty else {
                    return .failure(.message("Missing preset name for --preset"))
                }
                i += 1
                action = .preset(name: arguments[i])
            default:
                break
            }
            i += 1
        }
        guard let action else { return .failure(.message("No CLI action specified")) }
        return .success(CLICommand(action: action, displayQuery: displayQuery, json: json))
    }

    static func selectDisplay(from displays: [Monitor], query: String?) -> Monitor? {
        guard let query = query?.trimmingCharacters(in: .whitespacesAndNewlines), !query.isEmpty else {
            return displays.first
        }
        let lower = query.lowercased()
        return displays.first { $0.id.lowercased() == lower }
            ?? displays.first { $0.id.lowercased().hasPrefix(lower) }
            ?? displays.first { $0.name.lowercased() == lower }
            ?? displays.first { $0.name.lowercased().contains(lower) }
    }
}

struct CLIError: Error, Equatable {
    let message: String
    static func message(_ text: String) -> CLIError { CLIError(message: text) }
}

enum MenuGuideStatus: Equatable {
    case available(verifiedVendor: Bool)
    case cached(isAvailable: Bool, verifiedVendor: Bool)
    case readOnly(verifiedVendor: Bool)
    case advertisedNoReply(codes: [Int], verifiedVendor: Bool)
    case protected(advertisedCodes: [Int])
    case mappedNoReading(verified: Bool, code: Int, label: String)
    case unavailable(suggestDiscover: Bool)
    case notScanned

    var badge: String {
        switch self {
        case .available(let verifiedVendor):
            return verifiedVendor ? "Mapped · Available" : "Available"
        case .cached(let isAvailable, let verifiedVendor):
            if verifiedVendor { return isAvailable ? "Mapped · Cached" : "Cached · Read only" }
            return isAvailable ? "Cached" : "Cached · Read only"
        case .readOnly(let verifiedVendor):
            return verifiedVendor ? "Mapped · Read only" : "Read only"
        case .advertisedNoReply(_, let verifiedVendor):
            return verifiedVendor ? "Mapped · No reply" : "Advertised · no reply"
        case .protected:
            return "Protected · not offered"
        case .mappedNoReading(let verified, _, _):
            return verified ? "Mapped · no reading" : "Unverified mapping"
        case .unavailable:
            return "No mapping"
        case .notScanned:
            return "Not scanned"
        }
    }

    var offersDiscover: Bool {
        switch self {
        case .unavailable(let suggestDiscover):
            return suggestDiscover
        case .advertisedNoReply(_, let verifiedVendor):
            return !verifiedVendor
        case .mappedNoReading(let verified, _, _):
            return !verified
        case .available, .cached, .readOnly, .protected, .notScanned:
            return false
        }
    }
}

struct MenuGuideEntry: Identifiable, Equatable {
    let id: String
    let group: String
    let label: String
    let codes: [Int]
    let vendorKeywords: [String]
    let aliases: [String]
    let note: String
    let isProtected: Bool
    let suggestDiscover: Bool
}

struct MenuGuideResolvedEntry: Identifiable, Equatable {
    let entry: MenuGuideEntry
    let status: MenuGuideStatus
    let glimLabel: String?
    let location: String?
    let matchedCodes: [Int]

    var id: String { entry.id }
}

struct MenuGuideResolvedGroup: Identifiable, Equatable {
    let name: String
    let entries: [MenuGuideResolvedEntry]

    var id: String { name }
}

enum MenuGuide {
    static let groupOrder = ["Misc", "Reset", "OSD", "Color Temp", "Image", "Picture"]

    static let entries: [MenuGuideEntry] = [
        // Misc
        MenuGuideEntry(
            id: "misc.signal-source",
            group: "Misc",
            label: "Signal source",
            codes: [0x60],
            vendorKeywords: [],
            aliases: ["Signal source", "Input source", "Input", "Source", "HDMI", "DisplayPort", "DP", "VGA", "DVI"],
            note: "Use the monitor buttons to return if switching disconnects this Mac.",
            isProtected: false,
            suggestDiscover: false
        ),
        MenuGuideEntry(
            id: "misc.mute",
            group: "Misc",
            label: "Mute",
            codes: [0x8D],
            vendorKeywords: [],
            aliases: ["Mute", "Audio mute", "Sound off", "Silence"],
            note: "Some displays use non-standard 0/1 mute encoding.",
            isProtected: false,
            suggestDiscover: false
        ),
        MenuGuideEntry(
            id: "misc.volume",
            group: "Misc",
            label: "Volume",
            codes: [0x62],
            vendorKeywords: [],
            aliases: ["Volume", "Audio volume", "Speaker", "Sound"],
            note: "Adjusts speaker or audio-out volume when exposed by this display.",
            isProtected: false,
            suggestDiscover: false
        ),
        MenuGuideEntry(
            id: "misc.mprt",
            group: "Misc",
            label: "MPRT",
            codes: [],
            vendorKeywords: ["mprt", "motion blur", "blur reduction", "strobe"],
            aliases: ["MPRT", "Motion picture response time", "Motion blur reduction", "Backlight strobing"],
            note: "Not present on every model; if supported, usually vendor-specific or OSD-only.",
            isProtected: false,
            suggestDiscover: true
        ),

        // Reset
        MenuGuideEntry(
            id: "reset.image-auto-adjust",
            group: "Reset",
            label: "Image Auto Adjust",
            codes: [],
            vendorKeywords: [],
            aliases: ["Image Auto Adjust", "Auto Adjust", "Auto Setup", "Auto Image", "Auto Config"],
            note: "One-shot auto-adjust command; intentionally not offered in Glim.",
            isProtected: true,
            suggestDiscover: false
        ),
        MenuGuideEntry(
            id: "reset.color-auto-adjust",
            group: "Reset",
            label: "Color Auto Adjust",
            codes: [],
            vendorKeywords: [],
            aliases: ["Color Auto Adjust", "Colour Auto Adjust", "Auto Color", "Auto Colour", "Auto White Balance"],
            note: "One-shot colour calibration command; intentionally not offered in Glim.",
            isProtected: true,
            suggestDiscover: false
        ),
        MenuGuideEntry(
            id: "reset.reset",
            group: "Reset",
            label: "Reset",
            codes: [0x04, 0x05, 0x06, 0x08, 0x0A, 0x01],
            vendorKeywords: [],
            aliases: ["Reset", "Factory Reset", "Restore Defaults", "Restore Factory", "Degauss"],
            note: "Protected reset commands are blocked to avoid unintended resets.",
            isProtected: true,
            suggestDiscover: false
        ),
        MenuGuideEntry(
            id: "reset.auto-powerdown",
            group: "Reset",
            label: "Auto Powerdown",
            codes: [],
            vendorKeywords: ["auto powerdown", "auto power down", "auto power off", "auto standby", "sleep timer"],
            aliases: ["Auto Powerdown", "Auto Power Down", "Auto Power Off", "Auto Standby", "Auto Sleep", "Sleep Timer"],
            note: "Separate from Power (0xD6). Auto power-down timers vary by model and usually lack a standard mapping.",
            isProtected: false,
            suggestDiscover: true
        ),
        MenuGuideEntry(
            id: "reset.timecount",
            group: "Reset",
            label: "Timecount",
            codes: [],
            vendorKeywords: ["timecount", "time count", "usage time", "panel time", "on time", "power on time"],
            aliases: ["Timecount", "Time Count", "Usage Time", "Usage Timer", "Panel Hours", "On Time"],
            note: "On-time counter if present on your model; usually OSD-only or vendor-specific.",
            isProtected: false,
            suggestDiscover: true
        ),
        MenuGuideEntry(
            id: "reset.od-overdrive",
            group: "Reset",
            label: "OD / Overdrive",
            codes: [],
            vendorKeywords: ["overdrive", "od", "response time"],
            aliases: ["OD", "Overdrive", "OD Overdrive", "Response Time", "Pixel Overdrive"],
            note: "Response-time overdrive varies by model and usually has no standard DDC mapping.",
            isProtected: false,
            suggestDiscover: true
        ),

        // OSD
        MenuGuideEntry(
            id: "osd.language",
            group: "OSD",
            label: "Language",
            codes: [0xCC],
            vendorKeywords: [],
            aliases: ["Language", "OSD Language", "Menu Language", "OSD"],
            note: "Read-only in Glim when reported; changes are blocked for safety.",
            isProtected: false,
            suggestDiscover: false
        ),
        MenuGuideEntry(
            id: "osd.h-pos",
            group: "OSD",
            label: "OSD H.Pos.",
            codes: [],
            vendorKeywords: ["osd h pos", "osd horizontal", "menu horizontal", "menu h pos"],
            aliases: ["OSD H.Pos.", "OSD H.Pos", "OSD H Pos", "OSD Horizontal", "Menu H.Pos"],
            note: "Moves the on-screen menu itself — separate from Image H.Position (0x20).",
            isProtected: false,
            suggestDiscover: true
        ),
        MenuGuideEntry(
            id: "osd.v-pos",
            group: "OSD",
            label: "OSD V.Pos.",
            codes: [],
            vendorKeywords: ["osd v pos", "osd vertical", "menu vertical", "menu v pos"],
            aliases: ["OSD V.Pos.", "OSD V.Pos", "OSD V Pos", "OSD Vertical", "Menu V.Pos"],
            note: "Moves the on-screen menu itself — separate from Image V.Position (0x30).",
            isProtected: false,
            suggestDiscover: true
        ),
        MenuGuideEntry(
            id: "osd.timer",
            group: "OSD",
            label: "OSD timer",
            codes: [],
            vendorKeywords: ["osd timer", "osd timeout", "menu timeout", "menu timer", "osd time"],
            aliases: ["OSD timer", "OSD timeout", "Menu timer", "Menu timeout", "OSD display time"],
            note: "Controls how long the monitor menu stays visible; usually OSD-only or vendor-specific.",
            isProtected: false,
            suggestDiscover: true
        ),
        MenuGuideEntry(
            id: "osd.transparency",
            group: "OSD",
            label: "Transparency",
            codes: [],
            vendorKeywords: ["transparency", "osd transparency", "menu transparency", "osd opacity"],
            aliases: ["Transparency", "OSD Transparency", "Menu Transparency", "OSD Opacity"],
            note: "Menu background opacity if present; usually OSD-only or vendor-specific.",
            isProtected: false,
            suggestDiscover: true
        ),

        // Color Temp
        MenuGuideEntry(
            id: "color-temp.user",
            group: "Color Temp",
            label: "User",
            codes: [0x14, 0x0C],
            vendorKeywords: [],
            aliases: ["User", "User 1", "Color Temp", "Color Temp.", "Color Temperature", "Colour Temp", "Colour Temperature", "Colour preset", "Color preset"],
            note: "Choose a User preset in Colour preset (0x14) or adjust Colour temperature (0x0C) when available.",
            isProtected: false,
            suggestDiscover: false
        ),
        MenuGuideEntry(
            id: "color-temp.red",
            group: "Color Temp",
            label: "Red",
            codes: [0x16],
            vendorKeywords: [],
            aliases: ["Red", "Red gain", "R gain", "RGB", "RGB gain", "Color Temp Red", "Colour Temp Red"],
            note: "Adjusts red gain; on many models it only applies in a User colour mode.",
            isProtected: false,
            suggestDiscover: false
        ),
        MenuGuideEntry(
            id: "color-temp.green",
            group: "Color Temp",
            label: "Green",
            codes: [0x18],
            vendorKeywords: [],
            aliases: ["Green", "Green gain", "G gain", "RGB", "RGB gain", "Color Temp Green", "Colour Temp Green"],
            note: "Adjusts green gain; on many models it only applies in a User colour mode.",
            isProtected: false,
            suggestDiscover: false
        ),
        MenuGuideEntry(
            id: "color-temp.blue",
            group: "Color Temp",
            label: "Blue",
            codes: [0x1A],
            vendorKeywords: [],
            aliases: ["Blue", "Blue gain", "B gain", "RGB", "RGB gain", "Color Temp Blue", "Colour Temp Blue"],
            note: "Adjusts blue gain; on many models it only applies in a User colour mode.",
            isProtected: false,
            suggestDiscover: false
        ),
        MenuGuideEntry(
            id: "color-temp.hdr",
            group: "Color Temp",
            label: "HDR",
            codes: [],
            vendorKeywords: ["hdr", "hdr10", "high dynamic range", "displayhdr"],
            aliases: ["HDR", "HDR10", "High Dynamic Range", "HDR Mode", "DisplayHDR"],
            note: "HDR toggles vary by model and often have no standard DDC mapping. Check macOS Display settings too.",
            isProtected: false,
            suggestDiscover: true
        ),

        // Image
        MenuGuideEntry(
            id: "image.h-position",
            group: "Image",
            label: "H.Position",
            codes: [0x20],
            vendorKeywords: [],
            aliases: ["H.Position", "H Position", "H.Pos", "H Pos", "Horizontal position", "Image H.Position", "Image Horizontal Position"],
            note: "Image position only — separate from OSD H.Pos. May be inactive on HDMI.",
            isProtected: false,
            suggestDiscover: false
        ),
        MenuGuideEntry(
            id: "image.v-position",
            group: "Image",
            label: "V.Position",
            codes: [0x30],
            vendorKeywords: [],
            aliases: ["V.Position", "V Position", "V.Pos", "V Pos", "Vertical position", "Image V.Position", "Image Vertical Position"],
            note: "Image position only — separate from OSD V.Pos. May be inactive on HDMI.",
            isProtected: false,
            suggestDiscover: false
        ),
        MenuGuideEntry(
            id: "image.clock",
            group: "Image",
            label: "Clock",
            codes: [0x0E],
            vendorKeywords: [],
            aliases: ["Clock", "Image Clock", "Pixel Clock", "H.Clock"],
            note: "Analogue timing adjustment; may be inactive on HDMI.",
            isProtected: false,
            suggestDiscover: false
        ),
        MenuGuideEntry(
            id: "image.phase",
            group: "Image",
            label: "Phase",
            codes: [0x3E],
            vendorKeywords: [],
            aliases: ["Phase", "Image Phase", "Clock Phase", "Fine Tune"],
            note: "Analogue timing adjustment; may be inactive on HDMI.",
            isProtected: false,
            suggestDiscover: false
        ),
        MenuGuideEntry(
            id: "image.aspect",
            group: "Image",
            label: "Aspect",
            codes: [0x86],
            vendorKeywords: ["aspect", "aspect ratio", "scaling", "image ratio"],
            aliases: ["Aspect", "Aspect ratio", "Image Aspect", "Scaling", "Image Ratio"],
            note: "Not all models expose aspect ratio over DDC; some use a vendor code or OSD-only setting.",
            isProtected: false,
            suggestDiscover: true
        ),
        MenuGuideEntry(
            id: "image.adaptive-sync",
            group: "Image",
            label: "Adaptive Sync",
            codes: [],
            vendorKeywords: ["adaptive sync", "vrr", "variable refresh"],
            aliases: ["Adaptive Sync", "VRR", "Variable Refresh Rate", "Variable Refresh"],
            note: "Adaptive Sync / VRR varies by model and usually has no standard DDC mapping.",
            isProtected: false,
            suggestDiscover: true
        ),

        // Picture
        MenuGuideEntry(
            id: "picture.brightness",
            group: "Picture",
            label: "Brightness",
            codes: [0x10],
            vendorKeywords: [],
            aliases: ["Brightness", "Luminance", "Picture Brightness"],
            note: "May be locked by HDR or certain picture presets.",
            isProtected: false,
            suggestDiscover: false
        ),
        MenuGuideEntry(
            id: "picture.contrast",
            group: "Picture",
            label: "Contrast",
            codes: [0x12],
            vendorKeywords: [],
            aliases: ["Contrast", "Picture Contrast"],
            note: "May be locked by HDR or certain picture presets.",
            isProtected: false,
            suggestDiscover: false
        ),
        MenuGuideEntry(
            id: "picture.backlight",
            group: "Picture",
            label: "Backlight",
            codes: [0x13, 0x6B],
            vendorKeywords: ["backlight"],
            aliases: ["Backlight", "White backlight", "Backlight level"],
            note: "Many displays combine backlight into Brightness (0x10) instead of reporting 0x13 or 0x6B.",
            isProtected: false,
            suggestDiscover: true
        ),
        MenuGuideEntry(
            id: "picture.low-blue-ray",
            group: "Picture",
            label: "Low Blue Ray",
            codes: [],
            vendorKeywords: ["low blue", "blue light", "eye care", "eye saver"],
            aliases: ["Low Blue Ray", "Low Blue Light", "Low Blue", "Blue Light", "Blue Light Filter", "Eye Care", "Eye Saver"],
            note: "Not present on every model; if supported, usually vendor-specific or OSD-only.",
            isProtected: false,
            suggestDiscover: true
        ),
        MenuGuideEntry(
            id: "picture.eco-rts",
            group: "Picture",
            label: "ECO / RTS",
            codes: [],
            vendorKeywords: ["eco", "rts", "power saving"],
            aliases: ["ECO", "RTS", "ECO RTS", "ECO Mode", "RTS Mode", "Power Saving"],
            note: "If present, ECO/RTS may appear under Display mode (0xDC), a vendor code, or OSD-only.",
            isProtected: false,
            suggestDiscover: true
        ),
        MenuGuideEntry(
            id: "picture.dcr",
            group: "Picture",
            label: "DCR",
            codes: [],
            vendorKeywords: ["dcr", "dynamic contrast"],
            aliases: ["DCR", "Dynamic Contrast", "Dynamic Contrast Ratio"],
            note: "Dynamic contrast ratio if present; usually OSD-only or vendor-specific.",
            isProtected: false,
            suggestDiscover: true
        )
    ]

    static func resolve(
        readings: [Int: Reading],
        available: Set<Int>,
        missed: Set<Int>,
        silent: Set<Int>,
        caps: [Int: [Int]],
        mappings: [Int: Mapping],
        hasScan: Bool,
        query: String = ""
    ) -> [MenuGuideResolvedGroup] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let resolvedAll = entries.compactMap { entry -> MenuGuideResolvedEntry? in
            let resolved = resolveEntry(
                entry,
                readings: readings,
                available: available,
                missed: missed,
                silent: silent,
                caps: caps,
                mappings: mappings,
                hasScan: hasScan
            )
            guard !trimmed.isEmpty else { return resolved }
            var fields = [entry.label, entry.group] + entry.aliases + entry.codes.map(Hardware.hex)
            if let glimLabel = resolved.glimLabel { fields.append(glimLabel) }
            if let location = resolved.location { fields.append(location) }
            for code in resolved.matchedCodes {
                fields.append(Hardware.hex(code))
                if let name = mappings[code]?.name { fields.append(name) }
            }
            return Hardware.searchMatches(query: trimmed, fields: fields) ? resolved : nil
        }

        return groupOrder.compactMap { groupName in
            let groupEntries = resolvedAll.filter { $0.entry.group == groupName }
            return groupEntries.isEmpty ? nil : MenuGuideResolvedGroup(name: groupName, entries: groupEntries)
        }
    }

    static func resolveEntry(
        _ entry: MenuGuideEntry,
        readings: [Int: Reading],
        available: Set<Int>,
        missed: Set<Int>,
        silent: Set<Int>,
        caps: [Int: [Int]],
        mappings: [Int: Mapping],
        hasScan: Bool
    ) -> MenuGuideResolvedEntry {
        if entry.isProtected {
            let advertised = entry.codes.filter { caps[$0] != nil }.sorted()
            return MenuGuideResolvedEntry(
                entry: entry,
                status: .protected(advertisedCodes: advertised),
                glimLabel: advertised.isEmpty ? nil : advertised.compactMap { Hardware.writeOnlyNames[$0] }.joined(separator: ", "),
                location: nil,
                matchedCodes: advertised
            )
        }

        let presentCodes = entry.codes.filter { readings[$0] != nil }
        if !presentCodes.isEmpty {
            let label = presentCodes.map { mappings[$0]?.name ?? Hardware.names[$0] ?? Hardware.hex($0) }
                .joined(separator: ", ")
            let locations = uniqueGroups(for: presentCodes, available: available)
            let status: MenuGuideStatus
            if presentCodes.contains(where: { available.contains($0) && !missed.contains($0) }) {
                status = .available(verifiedVendor: false)
            } else if presentCodes.contains(where: { available.contains($0) && missed.contains($0) }) {
                status = .cached(isAvailable: true, verifiedVendor: false)
            } else if presentCodes.contains(where: { !missed.contains($0) }) {
                status = .readOnly(verifiedVendor: false)
            } else {
                status = .cached(isAvailable: false, verifiedVendor: false)
            }
            return MenuGuideResolvedEntry(
                entry: entry,
                status: status,
                glimLabel: label,
                location: locations,
                matchedCodes: presentCodes
            )
        }

        if let match = matchingVendorMapping(keywords: entry.vendorKeywords, mappings: mappings) {
            let code = match.code
            let mapping = match.mapping
            if readings[code] != nil {
                let isAvail = available.contains(code)
                let loc = Hardware.group(for: code, available: isAvail)
                let status: MenuGuideStatus
                if !mapping.verified {
                    status = .mappedNoReading(verified: false, code: code, label: mapping.name)
                } else if missed.contains(code) {
                    status = .cached(isAvailable: isAvail, verifiedVendor: true)
                } else if isAvail {
                    status = .available(verifiedVendor: true)
                } else {
                    status = .readOnly(verifiedVendor: true)
                }
                return MenuGuideResolvedEntry(
                    entry: entry,
                    status: status,
                    glimLabel: mapping.name,
                    location: loc,
                    matchedCodes: [code]
                )
            } else if mapping.verified && (silent.contains(code) || caps[code] != nil) {
                return MenuGuideResolvedEntry(
                    entry: entry,
                    status: .advertisedNoReply(codes: [code], verifiedVendor: true),
                    glimLabel: mapping.name,
                    location: nil,
                    matchedCodes: [code]
                )
            } else {
                return MenuGuideResolvedEntry(
                    entry: entry,
                    status: .mappedNoReading(verified: mapping.verified, code: code, label: mapping.name),
                    glimLabel: mapping.name,
                    location: nil,
                    matchedCodes: [code]
                )
            }
        }

        let silentOrAdv = entry.codes.filter { silent.contains($0) || caps[$0] != nil }.sorted()
        if !silentOrAdv.isEmpty {
            let label = silentOrAdv.compactMap { Hardware.names[$0] }.joined(separator: ", ")
            return MenuGuideResolvedEntry(
                entry: entry,
                status: .advertisedNoReply(codes: silentOrAdv, verifiedVendor: false),
                glimLabel: label.isEmpty ? nil : label,
                location: nil,
                matchedCodes: silentOrAdv
            )
        }

        if !hasScan {
            let defaultLabel = entry.codes.compactMap { Hardware.names[$0] }.joined(separator: ", ")
            return MenuGuideResolvedEntry(
                entry: entry,
                status: .notScanned,
                glimLabel: defaultLabel.isEmpty ? nil : defaultLabel,
                location: nil,
                matchedCodes: entry.codes
            )
        }

        let defaultLabel = entry.codes.compactMap { Hardware.names[$0] }.joined(separator: ", ")
        return MenuGuideResolvedEntry(
            entry: entry,
            status: .unavailable(suggestDiscover: entry.suggestDiscover),
            glimLabel: defaultLabel.isEmpty ? nil : defaultLabel,
            location: nil,
            matchedCodes: entry.codes
        )
    }

    private static func uniqueGroups(for codes: [Int], available: Set<Int>) -> String {
        var seen = Set<String>()
        var result: [String] = []
        for code in codes {
            let group = Hardware.group(for: code, available: available.contains(code))
            if seen.insert(group).inserted {
                result.append(group)
            }
        }
        return result.joined(separator: ", ")
    }

    private static func matchingVendorMapping(
        keywords: [String],
        mappings: [Int: Mapping]
    ) -> (code: Int, mapping: Mapping)? {
        guard !keywords.isEmpty else { return nil }
        let candidates = mappings
            .filter { (0xE0...0xFF).contains($0.key) && mappingMatches(name: $0.value.name, keywords: keywords) }
            .sorted { lhs, rhs in
                if lhs.value.verified != rhs.value.verified {
                    return lhs.value.verified && !rhs.value.verified
                }
                return lhs.key < rhs.key
            }
        guard let first = candidates.first else { return nil }
        return (first.key, first.value)
    }

    private static func mappingMatches(name: String, keywords: [String]) -> Bool {
        let nameTokens = Hardware.normalizeSearch(name).split(separator: " ").map(String.init)
        let nameJoined = nameTokens.joined(separator: " ")
        return keywords.contains { keyword in
            let kw = Hardware.normalizeSearch(keyword)
            guard !kw.isEmpty else { return false }
            if kw.contains(" ") {
                return nameJoined.contains(kw)
            }
            return nameTokens.contains { $0 == kw }
        }
    }
}
