import SwiftUI

private final class WeakStoreBox: @unchecked Sendable {
    weak var value: Store?
    init(_ value: Store) { self.value = value }
}

@MainActor final class Store: ObservableObject {
    @Published var hardwareOpen = false
    @Published var hardwareInitialTab = 0
    @Published var snapshotOpen = false
    @Published var chatOpen = false
    var onProfilesChanged: (() -> Void)?
    var onFeedback: ((_ displayID: String, _ title: String, _ symbol: String, _ value: Int?, _ detail: String?, _ isError: Bool) -> Void)?
    var onIdle: (() -> Void)?
    var onCacheChanged: ((_ displayID: String) -> Void)?
    @Published var chatMessages: [ChatMessage] = []
    @Published var chatDraft = ""
    @Published private(set) var chatBusy = false
    @Published private(set) var chatStream: ChatStreamState?
    @Published var chatError: ChatError?
    @Published var chatProvider: String = {
        let saved = UserDefaults.standard.string(forKey: "advisor") ?? ""
        return Advisor.providers.contains(saved) ? saved : Advisor.defaultProvider
    }()
    @Published var chatApplyMode: ChatApplyMode = {
        let saved = UserDefaults.standard.string(forKey: "chatApplyMode") ?? ChatApplyMode.auto.rawValue
        return ChatApplyMode(rawValue: saved) ?? .auto
    }()
    @Published var screens = Monitor.connected()
    @Published var id = ""
    @Published private(set) var layout = DashboardLayout()
    var available: Set<Int> {
        Set(readings.compactMap { code, r in
            if Hardware.continuous.contains(code) && r.max > 0 && r.value <= r.max { return code }
            return Hardware.choices(code, r, caps[code], mappings[code], muteEncoding: cache.muteEncoding).isEmpty ? nil : code
        })
    }
    var newControls: Set<Int> { layout.newControls(in: available) }
    var pinned: [Int] { layout.visible(in: available) }
    func pin(_ code: Int, enabled: Bool) {
        guard available.contains(code) else { return }
        layout.pin(code, enabled: enabled)
        save(layout, "dashboard")
    }
    func reviewNewControls() {
        layout.markSeen(available)
        save(layout, "dashboard")
    }
    func resetLayout() {
        let currentSeen = layout.seen
        layout = DashboardLayout()
        layout.markSeen(currentSeen)
        save(layout, "dashboard")
    }
    func openDiscover() {
        hardwareInitialTab = 1
        chatOpen = false
        hardwareOpen = true
    }
    func openHardwareSettings(tab: Int = 0) {
        hardwareInitialTab = tab
        chatOpen = false
        hardwareOpen = true
    }
    @Published var profiles = Profile.defaults
    @Published var model = PreferenceModel()
    private let shade = Shade()
    @Published private(set) var software = false
    @Published var brightness: Int?
    @Published var contrast: Int?
    @Published var status = ""
    @Published var busy = false
    @Published var query = ""
    @Published var row = 0
    @Published var warning = ""
    @Published private(set) var cache = DisplayCache()
    var caps: [Int: [Int]] { cache.capabilities }
    var readings: [Int: Reading] { cache.readings }
    @Published var mappings = [Int: Mapping]()
    @Published var hardwareStatus = ""
    @Published var probes = Set<Int>()
    @Published private(set) var sliders = SliderQueue()
    @Published private(set) var failedSliders = Set<Int>()
    private var learnBrightness = false
    var occupied: Bool { busy || sliders.active }
    private let queue = DispatchQueue(label: "local.glim.ddc")
    private var generation = 0
    var hardwareRevision: Int { generation }
    private var chatGeneration = 0
    private var chatTask: Task<Void, Never>?
    private var streamFlushTask: Task<Void, Never>?
    private var pendingStreamText = ""
    private var activeStreamMessageID: UUID?
    private var activeStreamPrompt: String?
    private var queuedBatch: (chatGeneration: Int, messageID: UUID)?
    private var activeBatchRun = false
    private var hour: Int { Calendar.current.component(.hour, from: Date()) }
    var suggestion: Int? { model.suggestion(hour: hour) }
    var matches: [Profile] { profiles.filter { query.isEmpty || $0.name.localizedCaseInsensitiveContains(query) } }
    var snapshotValues: [Int: Int] {
        Profile.snapshotValues(
            readings: readings,
            missed: cache.missed,
            caps: caps,
            mappings: mappings,
            muteEncoding: cache.muteEncoding
        )
    }
    var snapshotIssue: String? {
        Profile.snapshotIssue(
            displayID: id,
            software: software,
            occupied: occupied,
            hasScan: cache.lastScan != nil,
            values: snapshotValues,
            profileCount: profiles.count
        )
    }
    func requestSnapshot() {
        if let issue = snapshotIssue {
            snapshotOpen = false
            status = issue
            return
        }
        snapshotOpen = true
    }
    func saveSnapshot(name: String) -> String? {
        if let issue = snapshotIssue {
            return issue
        }
        let cleanName: String
        switch Profile.validateName(name, in: profiles) {
        case .success(let valid):
            cleanName = valid
        case .failure(let error):
            return error.localizedDescription
        }
        guard let nextID = Profile.nextID(in: profiles),
              let profile = Profile.makeSnapshot(
                  id: nextID,
                  name: cleanName,
                  values: snapshotValues,
                  readings: readings
              ) else {
            return "Could not create a favourite from the current cached settings."
        }
        profiles.append(profile)
        save(profiles, "profiles")
        query = ""
        row = 0
        hardwareStatus = ""
        status = "Saved " + cleanName
        snapshotOpen = false
        onProfilesChanged?()
        return nil
    }
    func moveProfile(fromID: Int, toID: Int) {
        let updated = Profile.moving(profiles, fromID: fromID, toID: toID)
        guard updated != profiles else { return }
        profiles = updated
        save(profiles, "profiles")
        query = ""
        row = 0
        onProfilesChanged?()
    }
    func deleteProfile(id: Int) {
        guard let updated = Profile.removing(profiles, id: id),
              let removed = profiles.first(where: { $0.id == id }) else { return }
        profiles = updated
        save(profiles, "profiles")
        query = ""
        row = 0
        hardwareStatus = ""
        status = "Deleted " + removed.name
        onProfilesChanged?()
    }
    var lastUndoableBatchMessageID: UUID? {
        chatMessages.last { $0.batch?.undoable == true && $0.batch?.displayID == id && $0.batch?.provider == chatProvider }?.id
    }

    func refresh(startDimmed: Bool = false) {
        screens = Monitor.connected()
        let previous = UserDefaults.standard.string(forKey: "display") ?? ""
        let next = screens.first { $0.id == previous }?.id ?? screens.first?.id ?? ""
        if next == id && !next.isEmpty && !startDimmed {
            if software, let brightness { _ = shade.set(brightness, on: id) }
            return
        }
        select(next, startDimmed: startDimmed)
    }

    func select(_ key: String, startDimmed: Bool = false) {
        let keepShade = software && key == id && !key.isEmpty
        let previous = brightness
        shade.clear()
        software = keepShade || (startDimmed && !key.isEmpty)
        sliders = SliderQueue()
        failedSliders = []
        learnBrightness = false
        id = key
        generation += 1
        snapshotOpen = false
        resetChat(clearDraft: true)
        busy = false
        activeBatchRun = false
        layout = load("dashboard") ?? DashboardLayout()
        cache = load("displayCache.v1") ?? DisplayCache()
        probes = load("vendorProbes") ?? []
        hardwareStatus = ""
        mappings = load("mappings") ?? [:]
        brightness = nil
        contrast = nil
        query = ""
        row = 0
        if !id.isEmpty { UserDefaults.standard.set(id, forKey: "display") }
        let saved: [Profile] = load("profiles") ?? []
        profiles = Profile.restored(saved)
        onProfilesChanged?()
        model = load("learning") ?? PreferenceModel()
        if software { update(startDimmed ? 50 : previous ?? 100) }
        else { restoreLevels() }
        onCacheChanged?(id)
        if !occupied && !activeBatchRun { onIdle?() }
    }

    func setSoftware(_ enabled: Bool) {
        guard !occupied, !id.isEmpty else { return }
        hardwareStatus = ""
        shade.clear()
        software = enabled
        if enabled {
            snapshotOpen = false
            contrast = nil
            update(50)
        } else {
            restoreLevels()
        }
        onCacheChanged?(id)
    }

    private func restoreLevels() {
        syncLevels()
        status = id.isEmpty ? "Connect an external monitor" :
            cache.lastScan == nil ? "Scan to load hardware controls" : "Saved monitor values"
    }

    private func saveCache() {
        save(cache, "displayCache.v1")
        syncLevels()
        onCacheChanged?(id)
    }

    private func emitFeedback(
        displayID: String,
        title: String,
        symbol: String,
        value: Int?,
        detail: String?,
        isError: Bool
    ) {
        guard !displayID.isEmpty else { return }
        onFeedback?(displayID, title, symbol, value, detail, isError)
    }

    func cachedDisplayCache(for displayID: String) -> DisplayCache {
        guard !displayID.isEmpty else { return DisplayCache() }
        if displayID == id { return cache }
        return load("displayCache.v1", for: displayID) ?? DisplayCache()
    }

    func cachedMappings(for displayID: String) -> [Int: Mapping] {
        guard !displayID.isEmpty else { return [:] }
        if displayID == id { return mappings }
        return load("mappings", for: displayID) ?? [:]
    }

    func isSoftwareDimming(displayID: String) -> Bool {
        software && !displayID.isEmpty && displayID == id
    }

    @discardableResult
    func applySoftwareDimming(_ percent: Int, on displayID: String) -> Bool {
        guard software, !displayID.isEmpty, displayID == id else { return false }
        let clamped = min(100, max(0, percent))
        guard shade.set(clamped, on: displayID) else {
            shade.clear()
            brightness = nil
            status = "Dimmer unavailable · Refresh displays"
            return false
        }
        brightness = clamped
        status = "Software dimming · 100% clears the shade"
        return true
    }

    func runSerialDDC(_ work: @escaping @Sendable () -> Void) {
        queue.async(execute: work)
    }

    func recordExternalReading(
        displayID: String,
        code: Int,
        reading: Reading?,
        expectedGeneration: Int? = nil
    ) {
        guard !displayID.isEmpty else { return }
        if displayID == id {
            if let expectedGeneration, generation != expectedGeneration { return }
            cache.verify(code, reading)
            saveCache()
            return
        }
        var externalCache: DisplayCache = load("displayCache.v1", for: displayID) ?? DisplayCache()
        externalCache.verify(code, reading)
        save(externalCache, "displayCache.v1", for: displayID)
        onCacheChanged?(displayID)
    }

    private func load<T: Decodable>(_ key: String) -> T? {
        load(key, for: id)
    }
    private func save<T: Encodable>(_ item: T, _ key: String) {
        save(item, key, for: id)
    }
    private func load<T: Decodable>(_ key: String, for displayID: String) -> T? {
        guard let data = UserDefaults.standard.data(forKey: key + displayID) else { return nil }
        return try? JSONDecoder().decode(T.self, from: data)
    }
    private func save<T: Encodable>(_ item: T, _ key: String, for displayID: String) {
        UserDefaults.standard.set(try? JSONEncoder().encode(item), forKey: key + displayID)
    }
    func edit(_ profile: Profile) {
        guard let index = profiles.firstIndex(where: { $0.id == profile.id }) else { return }
        let existing = profiles[index]
        let cleanName: String
        switch Profile.validateName(profile.name, in: profiles, excludingID: profile.id) {
        case .success(let valid):
            cleanName = valid
        case .failure(let error):
            status = error.localizedDescription
            return
        }
        var updated = profile
        updated.name = cleanName
        updated.brightness = min(100, max(0, profile.brightness))
        updated.contrast = profile.contrast.map { min(100, max(0, $0)) }
        if var actions = updated.actions {
            if updated.brightness != existing.brightness {
                actions.removeValue(forKey: 0x10)
            }
            if updated.contrast != existing.contrast {
                actions.removeValue(forKey: 0x12)
            }
            updated.actions = actions.isEmpty ? nil : actions
        }
        profiles[index] = updated
        save(profiles, "profiles")
        query = ""
        row = 0
        hardwareStatus = ""
        status = "Saved " + cleanName
    }
    func apply(_ p: Profile) {
        guard !occupied else {
            emitFeedback(
                displayID: id,
                title: p.name,
                symbol: "hourglass",
                value: brightness,
                detail: "Busy · Wait for current adjustment",
                isError: true
            )
            return
        }
        if software {
            if let extra = p.actions, !extra.isEmpty {
                status = "Turn off Software dimming to apply \(p.name)"
                emitFeedback(
                    displayID: id,
                    title: p.name,
                    symbol: "exclamationmark.triangle.fill",
                    value: brightness,
                    detail: status,
                    isError: true
                )
                return
            }
            guard brightness != nil else {
                emitFeedback(
                    displayID: id,
                    title: p.name,
                    symbol: "exclamationmark.triangle.fill",
                    value: nil,
                    detail: "Brightness unavailable",
                    isError: true
                )
                return
            }
            update(p.brightness, p.contrast, label: p.name)
            return
        }
        guard brightness != nil else {
            emitFeedback(
                displayID: id,
                title: p.name,
                symbol: "exclamationmark.triangle.fill",
                value: nil,
                detail: cache.lastScan == nil ? "Scan to load controls" : "Brightness unavailable",
                isError: true
            )
            return
        }
        guard let extra = p.actions, !extra.isEmpty else {
            update(p.brightness, p.contrast, label: p.name)
            return
        }
        let display = id, token = generation
        let snapshotCaps = caps
        let snapshotMappings = mappings
        let snapshotMuteEncoding = cache.muteEncoding
        let snapshotReadings = readings
        var requests: [BatchActionRequest] = []
        var skipped: [String] = []

        if let light = snapshotReadings[0x10], let level = Level(light.value, light.max) {
            let target = extra[0x10] ?? level.target(p.brightness)
            if Hardware.allows(0x10, light, target, snapshotCaps[0x10], snapshotMappings[0x10], muteEncoding: snapshotMuteEncoding) {
                requests.append(BatchActionRequest(code: 0x10, value: target, baseline: light))
            } else {
                skipped.append(Hardware.names[0x10] ?? "Brightness")
            }
        } else if extra[0x10] != nil {
            skipped.append(Hardware.names[0x10] ?? "Brightness")
        }

        if let targetContrast = extra[0x12] {
            if let contrast = snapshotReadings[0x12],
               Hardware.allows(0x12, contrast, targetContrast, snapshotCaps[0x12], snapshotMappings[0x12], muteEncoding: snapshotMuteEncoding) {
                requests.append(BatchActionRequest(code: 0x12, value: targetContrast, baseline: contrast))
            } else {
                skipped.append(Hardware.names[0x12] ?? "Contrast")
            }
        } else if let c = p.contrast {
            if let contrast = snapshotReadings[0x12], let level = Level(contrast.value, contrast.max) {
                requests.append(BatchActionRequest(code: 0x12, value: level.target(c), baseline: contrast))
            } else {
                skipped.append(Hardware.names[0x12] ?? "Contrast")
            }
        }

        for code in Profile.orderedRecallCodes(Array(extra.keys)) where code != 0x10 && code != 0x12 {
            let title = snapshotMappings[code]?.name ?? Hardware.names[code] ?? Hardware.hex(code)
            guard let target = extra[code],
                  !Profile.snapshotExcludedCodes.contains(code),
                  !(0xE0...0xFF).contains(code),
                  let r = snapshotReadings[code] else {
                skipped.append(title)
                continue
            }
            if code == 0x8D {
                let effective = snapshotMuteEncoding ?? Hardware.muteEncoding(for: r, advertised: snapshotCaps[0x8D], stored: nil)
                if case .binary(mutedValue: nil) = effective {
                    skipped.append(title)
                    continue
                }
            }
            let safety = ControlSafety.safety(
                code: code, value: target, current: r,
                advertised: snapshotCaps[code], mapping: snapshotMappings[code],
                muteEncoding: snapshotMuteEncoding
            )
            guard safety != .never,
                  Hardware.allows(code, r, target, snapshotCaps[code], snapshotMappings[code], muteEncoding: snapshotMuteEncoding) else {
                skipped.append(title)
                continue
            }
            requests.append(BatchActionRequest(code: code, value: target, baseline: r))
        }
        guard !requests.isEmpty else {
            status = skipped.isEmpty
                ? "No applicable settings for \(p.name)"
                : "Skipped \(p.name) · \(skipped.joined(separator: ", "))"
            emitFeedback(
                displayID: display,
                title: p.name,
                symbol: "exclamationmark.triangle.fill",
                value: brightness,
                detail: status,
                isError: true
            )
            return
        }
        requests = Profile.orderedRecallRequests(requests)
        let skippedNames = skipped
        let totalCount = requests.count + skippedNames.count
        busy = true
        status = "Applying \(p.name)…"
        queue.async {
            let outcome = DDC().applyBatch(
                display: display,
                actions: requests,
                caps: snapshotCaps,
                mappings: snapshotMappings,
                muteEncoding: snapshotMuteEncoding,
                ignoreBaselineDrift: true
            )
            DispatchQueue.main.async {
                guard token == self.generation else { return }
                self.busy = false
                for (code, reading) in outcome.appliedReadings { self.cache.verify(code, reading) }
                for (code, reading) in outcome.refreshedPictureReadings { self.cache.verify(code, reading) }
                self.saveCache()
                var appliedCount = 0
                var failedNames: [String] = []
                for result in outcome.results {
                    if case .applied = result.outcome {
                        appliedCount += 1
                    } else {
                        failedNames.append(snapshotMappings[result.code]?.name ?? Hardware.names[result.code] ?? Hardware.hex(result.code))
                    }
                }
                let issues = skippedNames + failedNames
                if appliedCount == totalCount && issues.isEmpty {
                    self.status = "Monitor acknowledged \(p.name)"
                    self.emitFeedback(
                        displayID: display,
                        title: p.name,
                        symbol: "sparkles",
                        value: self.brightness,
                        detail: "Applied",
                        isError: false
                    )
                } else {
                    let detail = issues.isEmpty ? "" : " · " + issues.joined(separator: ", ")
                    self.status = "Applied \(appliedCount)/\(totalCount) for \(p.name)\(detail)"
                    self.emitFeedback(
                        displayID: display,
                        title: p.name,
                        symbol: "exclamationmark.triangle.fill",
                        value: self.brightness,
                        detail: "Applied \(appliedCount)/\(totalCount)\(detail)",
                        isError: true
                    )
                }
                self.drainQueuedBatchIfReady()
            }
        }
    }
    func update(_ b: Int? = nil, _ c: Int? = nil, label: String = "", learn: Bool = false) {
        guard !occupied else { return }
        hardwareStatus = ""
        generation += 1
        guard software || b != nil || c != nil else { return }
        let token = generation, display = id
        guard !display.isEmpty else { busy = false; status = "Connect an external monitor"; return }
        if software {
            busy = false
            let target = b ?? 100
            guard shade.set(target, on: display) else {
                shade.clear()
                brightness = nil
                status = "Dimmer unavailable · Refresh displays"
                if !label.isEmpty {
                    emitFeedback(
                        displayID: display,
                        title: label,
                        symbol: "exclamationmark.triangle.fill",
                        value: nil,
                        detail: status,
                        isError: true
                    )
                }
                return
            }
            brightness = target
            status = c == nil ? "Software dimming · 100% clears the shade" : "Software dimming · Contrast skipped"
            if !label.isEmpty {
                emitFeedback(
                    displayID: display,
                    title: label,
                    symbol: "sparkles",
                    value: target,
                    detail: c == nil ? "Software dimming" : "Software dimming · Contrast skipped",
                    isError: false
                )
            }
            return
        }
        busy = true
        let writing = b != nil || c != nil
        status = writing ? "Applying…" : "Reading monitor…"
        queue.async {
            let ddc = DDC()
            let ok = ddc.apply(display, brightness: b, contrast: c)
            let light = b == nil ? nil : ddc.pair(display, 0x10)
            let contrast = c == nil ? nil : ddc.pair(display, 0x12)
            DispatchQueue.main.async {
                guard token == self.generation else { return }
                self.busy = false
                if b != nil { self.cache.verify(0x10, light) }
                if c != nil { self.cache.verify(0x12, contrast) }
                self.saveCache()
                if !ok || (b != nil && light == nil) || (c != nil && contrast == nil) {
                    self.status = "Unconfirmed · Check DDC/CI"
                    if !label.isEmpty {
                        self.emitFeedback(
                            displayID: display,
                            title: label,
                            symbol: "exclamationmark.triangle.fill",
                            value: self.brightness,
                            detail: self.status,
                            isError: true
                        )
                    }
                } else {
                    self.status = "Monitor acknowledged adjustment"
                    if !label.isEmpty {
                        self.emitFeedback(
                            displayID: display,
                            title: label,
                            symbol: "sparkles",
                            value: self.brightness,
                            detail: "Applied",
                            isError: false
                        )
                    }
                    if learn, let light = self.brightness {
                        self.model.record(brightness: light, hour: self.hour)
                        self.save(self.model, "learning")
                    }
                }
                self.drainQueuedBatchIfReady()
            }
        }
    }
}

extension Store {
    func scan() {
        guard !occupied, !id.isEmpty else { return }
        save(probes, "vendorProbes")
        busy = true
        hardwareStatus = "Reading display capabilities…"
        status = hardwareStatus
        let token = generation, display = id, codes = probes.union(mappings.keys).union(readings.keys.filter { $0 >= 0xE0 })
        queue.async {
            let (caps, readings) = DDC().scan(display, extra: codes)
            DispatchQueue.main.async {
                guard self.generation == token else { return }
                self.busy = false
                let hadSeen = !self.layout.seen.isEmpty
                self.cache.merge(caps, readings)
                self.saveCache()
                if !hadSeen && !self.available.isEmpty {
                    self.layout.markSeen(self.available)
                    self.save(self.layout, "dashboard")
                }
                let silentNote = self.cache.silent.isEmpty ? "" : " · \(self.cache.silent.count) silent"
                self.hardwareStatus = readings.isEmpty ? "No replies · Previous values retained" : "\(readings.count) refreshed\(silentNote)"
                if !self.software { self.status = self.hardwareStatus }
                self.drainQueuedBatchIfReady()
            }
        }
    }
    private func syncLevels() {
        guard !software else { return }
        brightness = readings[16].flatMap { Level($0.value, $0.max)?.percent }
        contrast = readings[18].flatMap { Level($0.value, $0.max)?.percent }
    }
    func setMuteMutedValue(_ mutedValue: Int?) {
        cache.muteEncoding = .binary(mutedValue: mutedValue)
        saveCache()
        hardwareStatus = mutedValue.map { "Mute encoding saved (\($0) = Muted)" } ?? "Mute encoding reset to unconfirmed"
    }
    func remember(_ code: Int, name: String, before: Int) {
        guard code >= 0xE0, let current = readings[code]?.value, current != before, !name.isEmpty else { return }
        let values = Set((mappings[code]?.values ?? []) + [before, current])
        mappings[code] = Mapping(name: name, values: values.sorted(), verified: true)
        save(mappings, "mappings")
    }
    func forget(_ code: Int) {
        mappings.removeValue(forKey: code)
        save(mappings, "mappings")
    }
    func importMappings(_ imported: [Int: Mapping]) {
        for (code, var mapping) in imported where (0xE0...0xFF).contains(code) {
            mapping.verified = false // Imported mappings always start unverified.
            mappings[code] = mapping
        }
        save(mappings, "mappings")
        hardwareStatus = "Imported \(imported.count) unverified vendor mapping\(imported.count == 1 ? "" : "s")"
    }
    func verifyMapping(_ code: Int) {
        guard !occupied, !id.isEmpty, let mapping = mappings[code], (0xE0...0xFF).contains(code) else { return }
        busy = true
        hardwareStatus = "Verifying \(Hardware.hex(code))…"
        let token = generation, display = id
        queue.async {
            let result = DDC().verifyVendorMapping(display: display, code: code, mapping: mapping)
            DispatchQueue.main.async {
                guard self.generation == token else { return }
                self.busy = false
                if let r = result.reading {
                    self.cache.verify(code, r)
                    self.saveCache()
                }
                if result.verified, var updated = self.mappings[code] {
                    updated.verified = true
                    self.mappings[code] = updated
                    self.save(self.mappings, "mappings")
                    self.hardwareStatus = "Verified \(Hardware.hex(code)) (current value \(result.reading?.value ?? 0) matches mapping)"
                } else if let r = result.reading {
                    self.hardwareStatus = "Not verified · \(Hardware.hex(code)) reported \(r.value), not in mapped values"
                } else {
                    self.hardwareStatus = "Not verified · \(Hardware.hex(code)) did not reply"
                }
                self.drainQueuedBatchIfReady()
            }
        }
    }
    func write(_ code: Int, _ target: Int) {
        guard !occupied, let old = readings[code], !id.isEmpty,
              Hardware.allows(code, old, target, caps[code], mappings[code], muteEncoding: cache.muteEncoding) else { return }
        busy = true
        hardwareStatus = "Writing \(Hardware.hex(code))…"
        status = hardwareStatus
        let token = generation, display = id
        queue.async {
            let d = DDC()
            let fresh = d.pair(display, code)
            let sent = fresh == old && d.run(["display", display, "set", Hardware.hex(code), String(target)]) != nil
            Thread.sleep(forTimeInterval: 0.2)
            let result = d.pair(display, code)
            DispatchQueue.main.async {
                guard self.generation == token else { return }
                self.busy = false
                self.cache.verify(code, result)
                self.saveCache()
                let label = Hardware.label(code, target, muteEncoding: self.cache.muteEncoding, mapping: self.mappings[code])
                self.hardwareStatus = !sent ? "Write skipped or failed · Scan again" :
                    result?.value == target ? "Monitor reported \(label) · Check the physical result" : "Sent · Readback unconfirmed"
                self.drainQueuedBatchIfReady()
            }
        }
    }
}

extension Store {
    func moveLevel(_ code: Int, percent: Int) {
        if software {
            if code == 0x10 { update(percent) }
            return
        }
        guard let r = readings[code], let level = Level(r.value, r.max) else { return }
        adjust([code: level.target(percent)], learn: code == 0x10)
    }

    func adjust(_ values: [Int: Int], learn: Bool = false) {
        guard !busy, !id.isEmpty else { return }
        let start = !sliders.active
        if start { failedSliders = [] }
        for code in values.keys.sorted() {
            guard let target = values[code], let r = readings[code],
                  Hardware.continuous.contains(code),
                  Hardware.allows(code, r, target, nil, nil) else { continue }
            sliders.request(code, target)
            if code == 0x10 && learn { learnBrightness = true }
        }
        if start && sliders.active { sendNext() }
    }

    private func sendNext() {
        guard let (code, target) = sliders.next, let r = readings[code] else { return }
        let display = id, token = generation
        hardwareStatus = "Adjusting " + (Hardware.names[code] ?? Hardware.hex(code)) + "…"
        queue.async {
            let result = DDC().adjust(display, code: code, target: target, expectedMax: r.max)
            DispatchQueue.main.async {
                guard self.generation == token else { return }
                self.cache.verify(code, result)
                self.sliders.finish(code, target)
                if result?.value == target { self.failedSliders.remove(code) }
                else { self.failedSliders.insert(code) }
                if self.sliders.active { self.sendNext(); return }
                self.saveCache()
                if self.learnBrightness, !self.failedSliders.contains(0x10), let value = self.brightness {
                    self.model.record(brightness: value, hour: self.hour)
                    self.save(self.model, "learning")
                }
                self.learnBrightness = false
                let failures = self.failedSliders.sorted().map { Hardware.names[$0] ?? Hardware.hex($0) }
                self.hardwareStatus = failures.isEmpty ? "Monitor confirmed slider values" :
                    "Unconfirmed · " + failures.joined(separator: ", ")
                self.status = self.hardwareStatus
                self.drainQueuedBatchIfReady()
            }
        }
    }
}

extension Store {
    func setChatProvider(_ provider: String) {
        guard Advisor.providers.contains(provider), provider != chatProvider else { return }
        chatProvider = provider
        UserDefaults.standard.set(provider, forKey: "advisor")
        resetChat(clearDraft: false)
    }

    func setChatApplyMode(_ mode: ChatApplyMode) {
        guard mode != chatApplyMode else { return }
        chatApplyMode = mode
        UserDefaults.standard.set(mode.rawValue, forKey: "chatApplyMode")
    }

    func resetChat(clearDraft: Bool = false) {
        chatGeneration += 1
        chatTask?.cancel()
        chatTask = nil
        cancelStreamFlush(flushPending: false)
        chatBusy = false
        chatStream = nil
        activeStreamMessageID = nil
        activeStreamPrompt = nil
        queuedBatch = nil
        chatMessages = []
        chatError = nil
        if clearDraft { chatDraft = "" }
    }

    func cancelChat() {
        guard chatBusy else { return }
        chatGeneration += 1
        chatTask?.cancel()
        chatTask = nil
        flushPendingStreamText()
        cancelStreamFlush(flushPending: false)

        if let msgID = activeStreamMessageID,
           let index = chatMessages.firstIndex(where: { $0.id == msgID }) {
            chatMessages[index].isStreaming = false
            chatMessages[index].notice = "Stopped · no changes made"
            chatMessages[index].retryPrompt = activeStreamPrompt
        }

        chatBusy = false
        chatStream = nil
        activeStreamMessageID = nil
        activeStreamPrompt = nil
    }

    private func enqueueStreamDelta(_ chunk: String) {
        pendingStreamText.append(chunk)
        guard streamFlushTask == nil else { return }
        streamFlushTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(33))
            guard let self else { return }
            self.streamFlushTask = nil
            self.flushPendingStreamText()
        }
    }

    private func flushPendingStreamText() {
        guard !pendingStreamText.isEmpty,
              let msgID = activeStreamMessageID,
              let index = chatMessages.firstIndex(where: { $0.id == msgID }) else {
            pendingStreamText = ""
            return
        }
        let chunk = pendingStreamText
        pendingStreamText = ""
        chatMessages[index].text.append(chunk)
        if chatStream?.firstTokenAt == nil {
            chatStream?.firstTokenAt = Date()
        }
    }

    private func cancelStreamFlush(flushPending: Bool) {
        streamFlushTask?.cancel()
        streamFlushTask = nil
        if flushPending {
            flushPendingStreamText()
        } else {
            pendingStreamText = ""
        }
    }

    func sendChat(_ override: String? = nil) {
        let raw = (override ?? chatDraft).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !raw.isEmpty, !chatBusy else { return }
        guard !Advisor.containsSecret(raw) else {
            if override == nil { chatDraft = "" }
            chatError = ChatError(message: Advisor.Failure.secret.rawValue, retryPrompt: nil)
            return
        }

        let text = String(raw.prefix(Advisor.maxMessageLength))
        chatError = nil
        if override == nil { chatDraft = "" }

        if chatMessages.last?.role != .user || chatMessages.last?.text != text {
            chatMessages.append(ChatMessage(role: .user, text: text))
        }

        let displayName = screens.first { $0.id == id }?.name ?? ""
        if Advisor.isLocalDisplayQuestion(text) {
            chatMessages.append(ChatMessage(
                role: .assistant,
                text: Advisor.connectedDisplaysReply(
                    screens: screens,
                    selectedID: id,
                    builtInCount: Monitor.builtInCount()
                ),
                notice: "Answered locally · No provider request",
                isLocal: true
            ))
            return
        }

        if Advisor.isLocalCapabilityQuestion(text) {
            chatMessages.append(ChatMessage(
                role: .assistant,
                text: Advisor.capabilityReply(
                    displayName: displayName,
                    displayID: id,
                    readings: readings,
                    mappings: mappings,
                    missed: cache.missed,
                    caps: caps,
                    muteEncoding: cache.muteEncoding
                ),
                notice: "Answered locally · No provider request",
                isLocal: true
            ))
            return
        }

        if Advisor.isLocalSnapshotRequest(text) {
            let issue = snapshotIssue
            let count = snapshotValues.count
            if issue == nil {
                requestSnapshot()
            }
            chatMessages.append(ChatMessage(
                role: .assistant,
                text: Advisor.snapshotReply(
                    issue: issue,
                    count: count,
                    displayName: displayName
                ),
                notice: issue == nil
                    ? "Opened Save favourite locally · No provider request"
                    : "Answered locally · No provider request",
                isLocal: true
            ))
            return
        }

        if let missing = Advisor.unsupportedFeature(in: text, readings: readings, mappings: mappings) {
            chatMessages.append(ChatMessage(
                role: .assistant,
                text: missing.reply,
                notice: "Answered locally · \(missing.feature) not exposed over DDC/CI",
                isLocal: true,
                actionButton: .openDiscover
            ))
            return
        }

        let history = Array(chatMessages.dropLast())
        let hasRecentProposal = Advisor.hasRecentControlContext(history, readings: readings, mappings: mappings)
        let token = chatGeneration
        let display = id
        let provider = chatProvider
        let snapshotReadings = readings
        let snapshotMappings = mappings
        let snapshotMissed = cache.missed
        let snapshotCaps = caps
        let snapshotMuteEncoding = cache.muteEncoding

        // Insert streaming placeholder immediately so there is zero layout jump.
        let placeholder = ChatMessage(role: .assistant, text: "", isStreaming: true)
        let placeholderID = placeholder.id
        chatMessages.append(placeholder)
        activeStreamMessageID = placeholderID
        activeStreamPrompt = text
        chatBusy = true
        chatStream = ChatStreamState(
            phase: .checkingCache,
            startedAt: Date(),
            firstTokenAt: nil,
            messageID: placeholderID,
            provider: provider
        )

        let weakStore = WeakStoreBox(self)
        chatTask = Task { @MainActor [weak self] in
            do {
                let resolved = try await Advisor.askStreaming(
                    provider: provider,
                    message: text,
                    history: history,
                    hasRecentProposal: hasRecentProposal,
                    displayName: displayName,
                    displayID: display,
                    readings: snapshotReadings,
                    mappings: snapshotMappings,
                    missed: snapshotMissed,
                    caps: snapshotCaps,
                    muteEncoding: snapshotMuteEncoding
                ) { event in
                    Task { @MainActor in
                        guard let store = weakStore.value, store.chatGeneration == token else { return }
                        switch event {
                        case .phase(let phase):
                            store.chatStream?.phase = phase
                            if phase == .writing, store.chatStream?.firstTokenAt == nil {
                                store.chatStream?.firstTokenAt = Date()
                            }
                        case .textDelta(let delta):
                            store.enqueueStreamDelta(delta)
                        case .finished:
                            break
                        }
                    }
                }
                guard let self,
                      self.chatGeneration == token,
                      self.id == display,
                      self.chatProvider == provider else { return }

                self.cancelStreamFlush(flushPending: true)
                self.chatBusy = false
                self.chatTask = nil
                self.activeStreamMessageID = nil
                self.activeStreamPrompt = nil

                var batch = resolved.batch
                var notice = resolved.notice
                if let b = batch,
                   let staleReason = Advisor.stalenessReason(
                       b,
                       currentDisplayID: self.id,
                       currentProvider: self.chatProvider,
                       readings: self.readings,
                       caps: self.caps,
                       mappings: self.mappings,
                       muteEncoding: self.cache.muteEncoding
                   ) {
                    batch = nil
                    notice = staleReason
                }

                if let index = self.chatMessages.firstIndex(where: { $0.id == placeholderID }) {
                    self.chatMessages[index].text = resolved.reply
                    self.chatMessages[index].isStreaming = false
                    self.chatMessages[index].batch = batch
                    self.chatMessages[index].notice = notice
                }

                if var readyBatch = batch,
                   Advisor.shouldAutoApply(
                       mode: self.chatApplyMode,
                       userMessage: text,
                       hasRecentProposal: hasRecentProposal,
                       batch: readyBatch
                   ) {
                    readyBatch.autoApplied = true
                    if let index = self.chatMessages.firstIndex(where: { $0.id == placeholderID }) {
                        self.chatMessages[index].batch = readyBatch
                    }
                    self.applyChatBatch(messageID: placeholderID)
                } else {
                    self.chatStream = nil
                }
            } catch is CancellationError {
                guard let self, self.chatGeneration == token else { return }
                self.cancelStreamFlush(flushPending: true)
                self.chatBusy = false
                self.chatStream = nil
                self.activeStreamMessageID = nil
                self.activeStreamPrompt = nil
            } catch {
                guard let self,
                      self.chatGeneration == token,
                      self.id == display,
                      self.chatProvider == provider else { return }
                self.cancelStreamFlush(flushPending: true)
                if let index = self.chatMessages.firstIndex(where: { $0.id == placeholderID }) {
                    if self.chatMessages[index].text.isEmpty {
                        self.chatMessages.remove(at: index)
                    } else {
                        self.chatMessages[index].isStreaming = false
                        self.chatMessages[index].retryPrompt = text
                    }
                }
                self.chatBusy = false
                self.chatStream = nil
                self.activeStreamMessageID = nil
                self.activeStreamPrompt = nil
                self.chatError = ChatError(message: error.localizedDescription, retryPrompt: text)
            }
        }
    }

    func dismissChatBatch(messageID: UUID) {
        guard let index = chatMessages.firstIndex(where: { $0.id == messageID }),
              var batch = chatMessages[index].batch,
              batch.state.isPending || batch.state.isQueued else { return }
        if queuedBatch?.messageID == messageID { queuedBatch = nil }
        batch.state = .dismissed
        for i in batch.actions.indices { batch.actions[i].state = .dismissed }
        chatMessages[index].batch = batch
    }

    func applyChatBatch(messageID: UUID) {
        guard let index = chatMessages.firstIndex(where: { $0.id == messageID }),
              var batch = chatMessages[index].batch,
              batch.state.isPending || batch.state.isQueued else { return }

        if let reason = Advisor.stalenessReason(
            batch,
            currentDisplayID: id,
            currentProvider: chatProvider,
            readings: readings,
            caps: caps,
            mappings: mappings,
            muteEncoding: cache.muteEncoding
        ) {
            batch.state = .stale(reason)
            for i in batch.actions.indices { batch.actions[i].state = .stale(reason) }
            chatMessages[index].batch = batch
            chatStream = nil
            return
        }

        // If monitor bus is busy, queue the batch instead of dropping or failing it.
        if occupied || activeBatchRun {
            batch.state = .queued
            for i in batch.actions.indices { batch.actions[i].state = .queued }
            chatMessages[index].batch = batch
            queuedBatch = (chatGeneration, messageID)
            chatStream = nil
            return
        }

        let display = id
        let displayName = screens.first { $0.id == display }?.name ?? "display"
        let token = generation
        let chatToken = chatGeneration
        let snapshotCaps = caps
        let snapshotMappings = mappings
        let snapshotMuteEncoding = cache.muteEncoding
        let requests = batch.actions.map { BatchActionRequest(code: $0.code, value: $0.value, baseline: $0.baseline) }

        batch.state = .applying(done: 0)
        for i in batch.actions.indices { batch.actions[i].state = .applying(done: 0) }
        chatMessages[index].batch = batch
        clearUndoForOverlappingCodes(batch.touchedCodes, excluding: messageID)

        busy = true
        activeBatchRun = true
        hardwareStatus = "Applying \(batch.label)…"
        chatStream = ChatStreamState(
            phase: .applying(display: displayName),
            startedAt: Date(),
            firstTokenAt: nil,
            messageID: messageID,
            provider: chatProvider
        )

        queue.async {
            let outcome = DDC().applyBatch(
                display: display,
                actions: requests,
                caps: snapshotCaps,
                mappings: snapshotMappings,
                muteEncoding: snapshotMuteEncoding
            ) { done in
                DispatchQueue.main.async {
                    guard self.chatGeneration == chatToken,
                          self.generation == token,
                          let idx = self.chatMessages.firstIndex(where: { $0.id == messageID }),
                          var current = self.chatMessages[idx].batch else { return }
                    current.state = .applying(done: done)
                    self.chatMessages[idx].batch = current
                    if done >= requests.count {
                        self.chatStream?.phase = .verifying
                    }
                }
            }

            DispatchQueue.main.async {
                guard self.generation == token else { return }
                self.busy = false
                self.activeBatchRun = false
                self.chatStream = nil

                for (code, reading) in outcome.appliedReadings {
                    self.cache.verify(code, reading)
                }
                for (code, reading) in outcome.refreshedPictureReadings {
                    self.cache.verify(code, reading)
                }
                self.saveCache()

                if self.chatGeneration == chatToken,
                   let idx = self.chatMessages.firstIndex(where: { $0.id == messageID }),
                   var current = self.chatMessages[idx].batch {
                    guard current.displayID == self.id, current.provider == self.chatProvider else {
                        current.state = .stale("Display or provider changed before confirmation.")
                        self.chatMessages[idx].batch = current
                        self.drainQueuedBatchIfReady()
                        return
                    }

                    current.appliedReadings = outcome.appliedReadings
                    current.snapshotBaselines = outcome.snapshotBaselines

                    var appliedCount = 0
                    var notes: [String] = []
                    for (i, result) in outcome.results.enumerated() where current.actions.indices.contains(i) {
                        let name = Advisor.controlTitle(code: result.code, mappings: snapshotMappings)
                        switch result.outcome {
                        case .applied(let r):
                            appliedCount += 1
                            current.actions[i].state = .applied([result.code: r])
                        case .drifted(let r):
                            current.actions[i].state = .stale("\(name) changed to \(r.value) before applying")
                            notes.append("\(name) drifted — skipped")
                        case .unconfirmed(let r):
                            let detail = r.map {
                                Advisor.formattedValue(code: result.code, value: $0.value, max: $0.max, muteEncoding: snapshotMuteEncoding, mapping: snapshotMappings[result.code])
                            } ?? "no reply"
                            current.actions[i].state = .failed("Unconfirmed (\(detail))")
                            notes.append("\(name) unconfirmed")
                        case .failed(let reason):
                            current.actions[i].state = .failed(reason)
                            notes.append("\(name): \(reason)")
                        }
                    }

                    if appliedCount == outcome.results.count && notes.isEmpty {
                        current.state = .applied(outcome.appliedReadings)
                    } else if appliedCount > 0 {
                        current.state = .partial(outcome.appliedReadings, note: notes.joined(separator: " · "))
                    } else if outcome.results.allSatisfy({ if case .drifted = $0.outcome { return true }; return false }) {
                        current.state = .stale(notes.isEmpty ? "Controls changed before applying" : notes.joined(separator: " · "))
                    } else {
                        current.state = .failed(notes.isEmpty ? "Could not apply changes" : notes.joined(separator: " · "))
                    }

                    let changedSomething = outcome.snapshotBaselines.contains { code, base in
                        if let after = outcome.appliedReadings[code] { return after.value != base.value }
                        return false
                    }
                    current.undoable = changedSomething
                    if changedSomething {
                        self.clearUndoForOverlappingCodes(current.touchedCodes, excluding: messageID)
                    }
                    self.chatMessages[idx].batch = current
                    self.hardwareStatus = notes.isEmpty ? "Applied \(current.label)" : notes.joined(separator: " · ")
                }

                self.drainQueuedBatchIfReady()
            }
        }
    }

    func undoLastChatBatch() {
        guard let messageID = lastUndoableBatchMessageID else { return }
        undoChatBatch(messageID: messageID)
    }

    func undoChatBatch(messageID: UUID) {
        guard !occupied, !activeBatchRun,
              let index = chatMessages.firstIndex(where: { $0.id == messageID }),
              var batch = chatMessages[index].batch,
              batch.undoable,
              batch.displayID == id,
              batch.provider == chatProvider,
              !batch.snapshotBaselines.isEmpty else { return }

        batch.undoable = false
        batch.state = .undoing
        chatMessages[index].batch = batch

        let display = id
        let token = generation
        let chatToken = chatGeneration
        let baselines = batch.snapshotBaselines
        let expected = batch.appliedReadings
        let snapshotCaps = caps
        let snapshotMappings = mappings
        let snapshotMuteEncoding = cache.muteEncoding

        busy = true
        activeBatchRun = true
        hardwareStatus = "Undoing \(batch.label)…"

        queue.async {
            let result = DDC().undoBatch(
                display: display,
                baselines: baselines,
                expected: expected,
                caps: snapshotCaps,
                mappings: snapshotMappings,
                muteEncoding: snapshotMuteEncoding
            )
            DispatchQueue.main.async {
                guard self.generation == token else { return }
                self.busy = false
                self.activeBatchRun = false
                for (code, reading) in result.restored {
                    self.cache.verify(code, reading)
                }
                self.saveCache()

                if self.chatGeneration == chatToken,
                   let idx = self.chatMessages.firstIndex(where: { $0.id == messageID }),
                   var current = self.chatMessages[idx].batch {
                    var notes: [String] = []
                    for code in result.skipped.keys.sorted() {
                        if let note = result.skipped[code] { notes.append(note) }
                    }
                    for code in result.failed.keys.sorted() {
                        if let note = result.failed[code] { notes.append(note) }
                    }
                    let summary = notes.isEmpty ? nil : notes.joined(separator: " · ")
                    current.state = .undone(summary)
                    current.undoable = false
                    self.chatMessages[idx].batch = current
                    self.hardwareStatus = summary ?? "Reverted \(current.label)"
                }
                self.drainQueuedBatchIfReady()
            }
        }
    }

    private func clearUndoForOverlappingCodes(_ codes: Set<Int>, excluding messageID: UUID) {
        guard !codes.isEmpty else { return }
        for i in chatMessages.indices where chatMessages[i].id != messageID {
            guard var batch = chatMessages[i].batch, batch.undoable else { continue }
            if !batch.touchedCodes.isDisjoint(with: codes) {
                batch.undoable = false
                chatMessages[i].batch = batch
            }
        }
    }

    private func drainQueuedBatchIfReady() {
        guard !occupied, !activeBatchRun else { return }
        if let pending = queuedBatch {
            queuedBatch = nil
            if pending.chatGeneration == chatGeneration {
                applyChatBatch(messageID: pending.messageID)
                return
            }
        }
        onIdle?()
    }
}
