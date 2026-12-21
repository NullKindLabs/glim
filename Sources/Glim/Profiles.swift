import Foundation

enum ProfileNameError: Error, Equatable, LocalizedError {
    case empty
    case tooLong(Int)
    case duplicate(String)

    var errorDescription: String? {
        switch self {
        case .empty:
            return "Enter a name for this favourite."
        case .tooLong(let max):
            return "Name must be \(max) characters or fewer."
        case .duplicate(let name):
            return "A favourite named “\(name)” already exists."
        }
    }
}

struct Profile: Codable, Equatable, Identifiable {
    static let maxCount = 9
    static let maxNameLength = 40
    static let legacyIDs = 1...4
    static let customIDs = 5...9
    static let validIDs = 1...9

    var id: Int
    var name: String
    var brightness: Int
    var contrast: Int?
    var actions: [Int: Int]?

    var isCustom: Bool { id > 4 }

    init(id: Int, name: String, brightness: Int, contrast: Int? = nil, actions: [Int: Int]? = nil) {
        self.id = id
        self.name = name
        self.brightness = brightness
        self.contrast = contrast
        self.actions = actions
    }

    private enum CodingKeys: String, CodingKey {
        case id, name, brightness, contrast, actions
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(Int.self, forKey: .id)
        name = try container.decode(String.self, forKey: .name)
        brightness = try container.decode(Int.self, forKey: .brightness)
        contrast = try container.decodeIfPresent(Int.self, forKey: .contrast)
        actions = try container.decodeIfPresent([Int: Int].self, forKey: .actions)
    }

    static let defaults = [
        Profile(id: 1, name: "Focus", brightness: 65),
        Profile(id: 2, name: "Reading", brightness: 45),
        Profile(id: 3, name: "Night", brightness: 20),
        Profile(id: 4, name: "Cinema", brightness: 80)
    ]

    static let snapshotExcludedCodes: Set<Int> = {
        Set([0x20, 0x30, 0x0E, 0x3E, 0x86])
            .union(ControlSafety.neverCodes)
            .union(Hardware.writeOnly)
    }()

    static func isValid(_ profile: Profile) -> Bool {
        guard validIDs.contains(profile.id),
              !profile.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              (0...100).contains(profile.brightness),
              (0...100).contains(profile.contrast ?? 0) else {
            return false
        }
        if let actions = profile.actions {
            guard actions.allSatisfy({ (0...255).contains($0.key) && (0...65535).contains($0.value) }) else {
                return false
            }
        }
        return true
    }

    static func restored(_ saved: [Profile]) -> [Profile] {
        var counts: [Int: Int] = [:]
        for profile in saved {
            counts[profile.id, default: 0] += 1
        }
        let validOrdered = saved.filter { profile in
            counts[profile.id] == 1 && isValid(profile)
        }
        let presentIDs = Set(validOrdered.map(\.id))
        let missingDefaults = defaults.filter { !presentIDs.contains($0.id) }
        if missingDefaults.isEmpty {
            return Array(validOrdered.prefix(maxCount))
        }
        let presentLegacy = validOrdered.filter { legacyIDs.contains($0.id) }.map(\.id)
        let hasCustomReordering = presentLegacy != presentLegacy.sorted() || validOrdered.contains { $0.id > 4 }
        if !hasCustomReordering {
            let byID = Dictionary(uniqueKeysWithValues: validOrdered.map { ($0.id, $0) })
            return defaults.map { byID[$0.id] ?? $0 }
        }
        return Array((validOrdered + missingDefaults).prefix(maxCount))
    }

    static func normalizedName(_ raw: String) -> String {
        raw.trimmingCharacters(in: .whitespacesAndNewlines)
            .split(whereSeparator: { $0.isWhitespace })
            .joined(separator: " ")
    }

    static func validateName(
        _ raw: String,
        in profiles: [Profile],
        excludingID: Int? = nil
    ) -> Result<String, ProfileNameError> {
        let name = normalizedName(raw)
        guard !name.isEmpty else { return .failure(.empty) }
        guard name.count <= maxNameLength else { return .failure(.tooLong(maxNameLength)) }
        if profiles.contains(where: {
            $0.id != excludingID && normalizedName($0.name).caseInsensitiveCompare(name) == .orderedSame
        }) {
            return .failure(.duplicate(name))
        }
        return .success(name)
    }

    static func nextID(in profiles: [Profile]) -> Int? {
        guard profiles.count < maxCount else { return nil }
        let used = Set(profiles.map(\.id))
        return customIDs.first { !used.contains($0) }
    }

    static func moving(_ profiles: [Profile], fromID: Int, toID: Int) -> [Profile] {
        guard fromID != toID,
              let fromIndex = profiles.firstIndex(where: { $0.id == fromID }),
              let toIndex = profiles.firstIndex(where: { $0.id == toID }) else {
            return profiles
        }
        var updated = profiles
        let moved = updated.remove(at: fromIndex)
        updated.insert(moved, at: toIndex)
        return updated
    }

    static func removing(_ profiles: [Profile], id: Int) -> [Profile]? {
        guard id > 4, let index = profiles.firstIndex(where: { $0.id == id }) else {
            return nil
        }
        var updated = profiles
        updated.remove(at: index)
        return updated
    }

    static func isSnapshotSafeCode(_ code: Int) -> Bool {
        guard !(0xE0...0xFF).contains(code),
              !snapshotExcludedCodes.contains(code),
              !Hardware.writeOnly.contains(code),
              !Hardware.info.contains(code) else {
            return false
        }
        return Hardware.continuous.contains(code) || Hardware.discrete.contains(code)
    }

    static func snapshotValues(
        readings: [Int: Reading],
        missed: Set<Int>,
        caps: [Int: [Int]],
        mappings: [Int: Mapping],
        muteEncoding: MuteEncoding?
    ) -> [Int: Int] {
        var result: [Int: Int] = [:]
        for (code, reading) in readings {
            guard !missed.contains(code),
                  isSnapshotSafeCode(code) else {
                continue
            }
            let effectiveMuteEncoding: MuteEncoding?
            if code == 0x8D {
                let enc = muteEncoding ?? Hardware.muteEncoding(for: reading, advertised: caps[0x8D], stored: nil)
                if case .binary(let mutedValue) = enc, mutedValue == nil {
                    continue
                }
                effectiveMuteEncoding = enc
            } else {
                effectiveMuteEncoding = muteEncoding
            }
            if Hardware.continuous.contains(code) {
                guard reading.max > 0, (0...reading.max).contains(reading.value) else {
                    continue
                }
            } else if Hardware.discrete.contains(code) {
                if code == 0x14 || code == 0xDC {
                    guard let advertised = caps[code], advertised.contains(reading.value) else {
                        continue
                    }
                }
            } else {
                continue
            }
            let safety = ControlSafety.safety(
                code: code,
                value: reading.value,
                current: reading,
                advertised: caps[code],
                mapping: mappings[code],
                muteEncoding: effectiveMuteEncoding
            )
            guard safety != .never,
                  Hardware.allows(code, reading, reading.value, caps[code], mappings[code], muteEncoding: effectiveMuteEncoding) else {
                continue
            }
            result[code] = reading.value
        }
        return result
    }

    static func snapshotIssue(
        displayID: String,
        software: Bool,
        occupied: Bool,
        hasScan: Bool,
        values: [Int: Int],
        profileCount: Int
    ) -> String? {
        if displayID.isEmpty {
            return "Connect and select an external display first."
        }
        if software {
            return "Turn off Software dimming to save a hardware snapshot."
        }
        if occupied {
            return "Wait for the current monitor adjustment to finish."
        }
        if !hasScan {
            return "Scan the display first to load current hardware settings."
        }
        if values.isEmpty {
            return "No confirmed safe hardware settings are available to save."
        }
        if values[0x10] == nil {
            return "Brightness (0x10) is unconfirmed or missing. Scan the display first."
        }
        if profileCount >= maxCount {
            return "All \(maxCount) favourite slots are full. Delete a custom favourite first."
        }
        return nil
    }

    static func makeSnapshot(
        id: Int,
        name: String,
        values: [Int: Int],
        readings: [Int: Reading]
    ) -> Profile? {
        guard customIDs.contains(id),
              let rawBrightness = values[0x10],
              let light = readings[0x10],
              let brightnessLevel = Level(rawBrightness, light.max) else {
            return nil
        }
        let contrastPercent: Int? = values[0x12].flatMap { rawContrast in
            readings[0x12].flatMap { Level(rawContrast, $0.max)?.percent }
        }
        return Profile(
            id: id,
            name: name,
            brightness: brightnessLevel.percent,
            contrast: contrastPercent,
            actions: values
        )
    }

    static func orderedRecallCodes(_ codes: [Int]) -> [Int] {
        codes.sorted(by: Hardware.presetFirstOrder)
    }

    static func orderedRecallRequests(_ requests: [BatchActionRequest]) -> [BatchActionRequest] {
        requests.sorted { Hardware.presetFirstOrder($0.code, $1.code) }
    }
}

struct PreferenceModel: Codable {
    private static let bucketCount = 6
    private static let maxSamplesPerBucket = 12
    private var samples = [[Int]](repeating: [], count: bucketCount)

    private enum CodingKeys: String, CodingKey {
        case samples
    }

    init() {}

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let raw = try container.decode([[Int]].self, forKey: .samples)
        guard raw.count == Self.bucketCount else {
            throw DecodingError.dataCorruptedError(
                forKey: .samples,
                in: container,
                debugDescription: "Expected \(Self.bucketCount) sample buckets, got \(raw.count)."
            )
        }
        samples = raw.map { bucket in
            bucket.suffix(Self.maxSamplesPerBucket).map { min(100, max(0, $0)) }
        }
    }

    mutating func record(brightness: Int, hour: Int) {
        guard (0..<24).contains(hour) else { return }
        samples[hour/4].append(min(100,max(0,brightness)))
        samples[hour/4] = Array(samples[hour/4].suffix(Self.maxSamplesPerBucket))
    }
    func suggestion(hour: Int) -> Int? {
        guard (0..<24).contains(hour) else { return nil }
        let values = samples[hour/4]
        guard values.count >= 3 else { return nil }
        let weighted = values.enumerated().reduce(0) { $0 + ($1.offset+1) * $1.element }
        return weighted * 2 / (values.count * (values.count+1))
    }
}
