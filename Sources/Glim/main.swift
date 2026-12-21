import SwiftUI
import Carbon

@MainActor final class App: NSObject, NSApplicationDelegate {
    let store = Store()
    let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    let panel = NSWindow(contentRect: .zero, styleMask: [.titled, .closable, .miniaturizable, .resizable],
                      backing: .buffered, defer: false)
    private static let maxProfileSlots = 9
    private var hotKeyHandlerInstalled = false
    private var spaceShortcut: EventHotKeyRef?
    private var registeredSpaceBinding: SmartKeyChord?
    private var profileShortcuts: [Int: EventHotKeyRef] = [:]
    private var registeredProfileBindings: [Int: SmartKeyChord] = [:]
    private var smartController: SmartController?
    private var smartKeyTap: SmartKeyTap?
    private var isSmokeTest = false
    private var lifecycleObservers: [NSObjectProtocol] = []
    private var workspaceObservers: [NSObjectProtocol] = []
    var shortcuts: [EventHotKeyRef] {
        ([spaceShortcut].compactMap { $0 }) + profileShortcuts.keys.sorted().compactMap { profileShortcuts[$0] }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        if let parsed = CLICommand.parse(CommandLine.arguments) {
            let exitCode = runCLI(parsed)
            exit(exitCode)
        }

        isSmokeTest = CommandLine.arguments.contains("--smoke-test")
        if Bundle.main.object(forInfoDictionaryKey: "CFBundleIconFile") == nil,
           let icon = GlimBrand.appIconImage {
            NSApp.applicationIconImage = icon
        }
        item.button?.image = GlimBrand.menuBarTemplateImage
            ?? NSImage(systemSymbolName: "sun.max.circle", accessibilityDescription: "Glim")
        item.button?.imagePosition = .imageOnly
        item.button?.target = self
        item.button?.action = #selector(toggle)
        panel.title = "Glim"
        panel.collectionBehavior = [.fullScreenPrimary]
        panel.isReleasedWhenClosed = false
        panel.appearance = NSAppearance(named: .darkAqua)
        let bar = NSMenu()
        let application = NSMenu(title: "Glim")
        bar.addItem(withTitle: "", action: nil, keyEquivalent: "").submenu = application
        let about = application.addItem(withTitle: "About Glim", action: #selector(showAbout), keyEquivalent: "")
        about.target = self
        application.addItem(.separator())
        application.addItem(withTitle: "Hide Glim", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        application.addItem(withTitle: "Quit Glim", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        let edit = NSMenu(title: "Edit")
        bar.addItem(withTitle: "", action: nil, keyEquivalent: "").submenu = edit
        for (name, key) in [("Cut", "x"), ("Copy", "c"), ("Paste", "v"), ("Select All", "a")] {
            edit.addItem(withTitle: name, action: NSSelectorFromString(name == "Select All" ? "selectAll:" : name.lowercased() + ":"), keyEquivalent: key)
        }
        let window = NSMenu(title: "Window")
        bar.addItem(withTitle: "", action: nil, keyEquivalent: "").submenu = window
        window.addItem(withTitle: "Minimize", action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")
        window.addItem(withTitle: "Close", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        NSApp.mainMenu = bar
        NSApp.windowsMenu = window
        store.onProfilesChanged = { [weak self] in self?.syncProfileShortcuts() }
        store.refresh(startDimmed: CommandLine.arguments.contains("--software-dimming"))
        if store.software, let option = CommandLine.arguments.first(where: { $0.hasPrefix("--shade=") }),
           let level = Int(option.dropFirst(8)), (0...100).contains(level) { store.update(level) }
        NotificationCenter.default.addObserver(self, selector: #selector(refresh),
            name: NSApplication.didChangeScreenParametersNotification, object: nil)
        register()
        installSmartKeyLifecycle()
        if CommandLine.arguments.contains("--hardware") && !store.id.isEmpty { store.hardwareOpen = true }
        show()
        if isSmokeTest {
            DispatchQueue.main.asyncAfter(deadline: .now() + 3) {
                print("Palette", self.panel.frame.size, "visible", self.panel.isVisible,
                      "hotkeys", self.shortcuts.count, self.store.status,
                      self.store.brightness ?? -1, self.store.contrast ?? -1)
                NSApp.terminate(nil)
            }
        }
    }

    private func loadStored<T: Decodable>(_ key: String, displayID: String) -> T? {
        guard let data = UserDefaults.standard.data(forKey: key + displayID) else { return nil }
        return try? JSONDecoder().decode(T.self, from: data)
    }

    private func printJSON(_ object: Any) {
        guard let data = try? JSONSerialization.data(withJSONObject: object, options: [.prettyPrinted, .sortedKeys]) else {
            fputs("Failed to serialize JSON output\n", stderr)
            return
        }
        print(String(decoding: data, as: UTF8.self))
    }

    private func failCLI(_ message: String, json: Bool) -> Int32 {
        if json {
            printJSON(["ok": false, "error": message])
        } else {
            fputs("Error: \(message)\n", stderr)
        }
        return 1
    }

    private func runCLI(_ parsed: Result<CLICommand, CLIError>) -> Int32 {
        let command: CLICommand
        switch parsed {
        case .failure(let error):
            return failCLI(error.message, json: CommandLine.arguments.contains("--json"))
        case .success(let value):
            command = value
        }

        let displays = Monitor.connected()
        let ddc = DDC()

        switch command.action {
        case .scan:
            let targets: [Monitor]
            if let q = command.displayQuery {
                guard let match = CLICommand.selectDisplay(from: displays, query: q) else {
                    return failCLI("Display not found for '\(q)'", json: command.json)
                }
                targets = [match]
            } else {
                targets = displays
            }
            var jsonDisplays: [[String: Any]] = []
            for display in targets {
                let savedMappings: [Int: Mapping] = loadStored("mappings", displayID: display.id) ?? [:]
                let savedProbes: Set<Int> = loadStored("vendorProbes", displayID: display.id) ?? []
                let extra = savedProbes.union(savedMappings.keys)
                let (caps, readings) = ddc.scan(display.id, extra: extra)
                let infoCodes = readings.keys.filter { Hardware.info.contains($0) }.sorted()
                let writeOnlyCodes = Set(caps.keys).intersection(Hardware.writeOnly).sorted()
                let silentCodes = Set(caps.keys).subtracting(readings.keys).subtracting(Hardware.writeOnly).sorted()

                if command.json {
                    var readableObj: [String: Any] = [:]
                    for code in readings.keys.sorted() {
                        if let r = readings[code] {
                            var entry: [String: Any] = [
                                "name": savedMappings[code]?.name ?? Hardware.names[code] ?? "Vendor",
                                "value": r.value,
                                "max": r.max
                            ]
                            if let decoded = Hardware.infoValue(code, r.value) {
                                entry["decoded"] = decoded
                            }
                            readableObj[Hardware.hex(code)] = entry
                        }
                    }
                    jsonDisplays.append([
                        "name": display.name,
                        "vendor": display.vendor,
                        "model": display.model,
                        "advertisedCount": caps.count,
                        "readableCount": readings.count,
                        "readings": readableObj,
                        "info": infoCodes.map(Hardware.hex),
                        "writeOnly": writeOnlyCodes.map(Hardware.hex),
                        "silent": silentCodes.map(Hardware.hex)
                    ])
                } else {
                    print(display.name, caps.count, "advertised", readings.count, "readable")
                    for code in readings.keys.sorted() {
                        if let r = readings[code] {
                            let label = Hardware.infoValue(code, r.value).map { " (\($0))" } ?? ""
                            print(Hardware.hex(code), savedMappings[code]?.name ?? Hardware.names[code] ?? "Vendor", r.value, r.max, label)
                        }
                    }
                    if !infoCodes.isEmpty {
                        print("info:", infoCodes.map(Hardware.hex).joined(separator: " "))
                    }
                    if !writeOnlyCodes.isEmpty {
                        print("writeOnly (not queried):", writeOnlyCodes.map(Hardware.hex).joined(separator: " "))
                    }
                    if !silentCodes.isEmpty {
                        print("silent:", silentCodes.map(Hardware.hex).joined(separator: " "))
                    }
                }
            }
            if command.json {
                printJSON(["ok": true, "displays": jsonDisplays])
            }
            return 0

        case .get(let code):
            guard !Hardware.writeOnly.contains(code) else {
                return failCLI("\(Hardware.hex(code)) is a write-only reset code and cannot be queried.", json: command.json)
            }
            guard let display = CLICommand.selectDisplay(from: displays, query: command.displayQuery) else {
                return failCLI("No matching external display connected.", json: command.json)
            }
            guard let reading = ddc.pair(display.id, code) else {
                return failCLI("Could not read \(Hardware.hex(code)) on \(display.name).", json: command.json)
            }
            let savedMappings: [Int: Mapping] = loadStored("mappings", displayID: display.id) ?? [:]
            let name = savedMappings[code]?.name ?? Hardware.names[code] ?? Hardware.hex(code)
            if command.json {
                var obj: [String: Any] = [
                    "ok": true,
                    "display": display.name,
                    "code": Hardware.hex(code),
                    "name": name,
                    "value": reading.value,
                    "max": reading.max
                ]
                if let decoded = Hardware.infoValue(code, reading.value) {
                    obj["decoded"] = decoded
                }
                printJSON(obj)
            } else {
                print("\(Hardware.hex(code)) \(name): \(reading.value) / \(reading.max)")
            }
            return 0

        case .set(let code, let value):
            guard let display = CLICommand.selectDisplay(from: displays, query: command.displayQuery) else {
                return failCLI("No matching external display connected.", json: command.json)
            }
            let cache: DisplayCache = loadStored("displayCache.v1", displayID: display.id) ?? DisplayCache()
            let savedMappings: [Int: Mapping] = loadStored("mappings", displayID: display.id) ?? [:]
            guard let current = ddc.pair(display.id, code) else {
                return failCLI("Could not read \(Hardware.hex(code)) before writing.", json: command.json)
            }
            let safety = ControlSafety.safety(
                code: code,
                value: value,
                current: current,
                advertised: cache.capabilities[code],
                mapping: savedMappings[code],
                muteEncoding: cache.muteEncoding
            )
            guard safety != .never else {
                return failCLI("Refused: \(Hardware.hex(code)) is blocked by safety rules.", json: command.json)
            }
            guard Hardware.allows(
                code, current, value,
                cache.capabilities[code], savedMappings[code],
                muteEncoding: cache.muteEncoding
            ) else {
                return failCLI("Refused: \(value) is outside allowed range/choices for \(Hardware.hex(code)).", json: command.json)
            }
            let result = ddc.applyBatch(
                display: display.id,
                actions: [BatchActionRequest(code: code, value: value, baseline: current)],
                caps: cache.capabilities,
                mappings: savedMappings,
                muteEncoding: cache.muteEncoding
            )
            guard let outcome = result.results.first else {
                return failCLI("Write failed.", json: command.json)
            }
            switch outcome.outcome {
            case .applied(let readback):
                if command.json {
                    printJSON(["ok": true, "display": display.name, "code": Hardware.hex(code), "value": readback.value, "max": readback.max])
                } else {
                    print("Set \(Hardware.hex(code)) to \(readback.value) / \(readback.max) on \(display.name)")
                }
                return 0
            case .drifted(let fresh):
                return failCLI("Control changed to \(fresh.value) before write.", json: command.json)
            case .unconfirmed(let readback):
                return failCLI("Write sent but readback was unconfirmed (\(readback?.value.description ?? "none")).", json: command.json)
            case .failed(let reason):
                return failCLI(reason, json: command.json)
            }

        case .preset(let name):
            guard let display = CLICommand.selectDisplay(from: displays, query: command.displayQuery) else {
                return failCLI("No matching external display connected.", json: command.json)
            }
            let savedProfiles: [Profile] = loadStored("profiles", displayID: display.id) ?? []
            let profiles = Profile.restored(savedProfiles)
            guard let profile = profiles.first(where: { $0.name.caseInsensitiveCompare(name) == .orderedSame }) else {
                return failCLI("Preset '\(name)' not found on \(display.name).", json: command.json)
            }
            let cache: DisplayCache = loadStored("displayCache.v1", displayID: display.id) ?? DisplayCache()
            let savedMappings: [Int: Mapping] = loadStored("mappings", displayID: display.id) ?? [:]

            var targets: [(code: Int, raw: Int)] = []
            var skippedNames: [String] = []
            let extra = profile.actions ?? [:]
            if let light = ddc.pair(display.id, 0x10), let level = Level(light.value, light.max) {
                targets.append((0x10, extra[0x10] ?? level.target(profile.brightness)))
            } else if extra[0x10] != nil {
                skippedNames.append(Hardware.names[0x10] ?? "Brightness")
            }
            if let rawContrast = extra[0x12] {
                targets.append((0x12, rawContrast))
            } else if let c = profile.contrast {
                if let contrast = ddc.pair(display.id, 0x12), let level = Level(contrast.value, contrast.max) {
                    targets.append((0x12, level.target(c)))
                } else {
                    skippedNames.append(Hardware.names[0x12] ?? "Contrast")
                }
            }
            for code in Profile.orderedRecallCodes(Array(extra.keys)) where code != 0x10 && code != 0x12 {
                guard let val = extra[code] else { continue }
                targets.append((code, val))
            }
            targets.sort { Hardware.presetFirstOrder($0.code, $1.code) }

            var requests: [BatchActionRequest] = []
            for item in targets {
                let title = savedMappings[item.code]?.name ?? Hardware.names[item.code] ?? Hardware.hex(item.code)
                if item.code != 0x10 && item.code != 0x12 && (Profile.snapshotExcludedCodes.contains(item.code) || (0xE0...0xFF).contains(item.code)) {
                    skippedNames.append(title)
                    continue
                }
                guard let current = ddc.pair(display.id, item.code) else {
                    skippedNames.append(title)
                    continue
                }
                if item.code == 0x8D {
                    let effective = cache.muteEncoding ?? Hardware.muteEncoding(for: current, advertised: cache.capabilities[0x8D], stored: nil)
                    if case .binary(mutedValue: nil) = effective {
                        skippedNames.append(title)
                        continue
                    }
                }
                let safety = ControlSafety.safety(
                    code: item.code, value: item.raw, current: current,
                    advertised: cache.capabilities[item.code],
                    mapping: savedMappings[item.code],
                    muteEncoding: cache.muteEncoding
                )
                guard safety != .never,
                      Hardware.allows(item.code, current, item.raw, cache.capabilities[item.code], savedMappings[item.code], muteEncoding: cache.muteEncoding) else {
                    skippedNames.append(title)
                    continue
                }
                requests.append(BatchActionRequest(code: item.code, value: item.raw, baseline: current))
            }
            guard !requests.isEmpty else {
                return failCLI("No applicable controls found for preset '\(profile.name)'.", json: command.json)
            }
            let result = ddc.applyBatch(
                display: display.id,
                actions: requests,
                caps: cache.capabilities,
                mappings: savedMappings,
                muteEncoding: cache.muteEncoding,
                ignoreBaselineDrift: true
            )
            let appliedCount = result.results.filter { if case .applied = $0.outcome { return true }; return false }.count
            let totalCount = result.results.count + skippedNames.count
            let ok = appliedCount == totalCount
            if command.json {
                var payload: [String: Any] = [
                    "ok": ok,
                    "display": display.name,
                    "preset": profile.name,
                    "applied": appliedCount,
                    "total": totalCount
                ]
                if !skippedNames.isEmpty { payload["skipped"] = skippedNames }
                printJSON(payload)
            } else {
                let note = skippedNames.isEmpty ? "" : " (skipped: \(skippedNames.joined(separator: ", ")))"
                print("Applied preset '\(profile.name)' (\(appliedCount)/\(totalCount)) on \(display.name)\(note)")
            }
            return ok ? 0 : 1
        }
    }

    private func installSmartKeyLifecycle() {
        let settingsObserver = NotificationCenter.default.addObserver(
            forName: .glimSmartSettingsChanged,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.smartSettingsChanged() }
        }
        lifecycleObservers.append(settingsObserver)

        guard !isSmokeTest else { return }

        let controller = SmartController(store: store)
        let tap = SmartKeyTap(controller: controller)
        smartController = controller
        smartKeyTap = tap
        _ = SmartAccessibilityMonitor.shared

        let refreshObserver = NotificationCenter.default.addObserver(
            forName: .glimSmartKeyRefreshRequested,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.smartKeyTap?.refresh(forcePublishStatus: true) }
        }
        lifecycleObservers.append(refreshObserver)

        controller.refresh()
        tap.refresh(forcePublishStatus: true)

        let activeObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didBecomeActiveNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                if let tap = self?.smartKeyTap {
                    tap.refresh(forcePublishStatus: true)
                } else {
                    SmartAccessibilityMonitor.shared.syncObservedTrust()
                }
            }
        }
        lifecycleObservers.append(activeObserver)

        let wsCenter = NSWorkspace.shared.notificationCenter
        let sleepObserver = wsCenter.addObserver(
            forName: NSWorkspace.willSleepNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.smartKeyTap?.setSleeping(true) }
        }
        let wakeObserver = wsCenter.addObserver(
            forName: NSWorkspace.didWakeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.smartController?.refresh()
                self?.smartKeyTap?.setSleeping(false)
            }
        }
        workspaceObservers.append(contentsOf: [sleepObserver, wakeObserver])
    }

    private func smartSettingsChanged() {
        syncProfileShortcuts()
        smartController?.refresh()
        smartKeyTap?.refresh()
    }

    @objc func refresh() {
        store.refresh()
        smartController?.refresh()
        smartKeyTap?.refresh()
    }

    func applicationWillTerminate(_ notification: Notification) {
        SmartAccessibilityMonitor.shared.stop()
        smartKeyTap?.stop()
        smartController?.stop()
        unregisterAllHotKeys()
        for observer in lifecycleObservers {
            NotificationCenter.default.removeObserver(observer)
        }
        lifecycleObservers.removeAll()
        let wsCenter = NSWorkspace.shared.notificationCenter
        for observer in workspaceObservers {
            wsCenter.removeObserver(observer)
        }
        workspaceObservers.removeAll()
    }
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        show()
        return true
    }
    @objc func showAbout() {
        let style = NSMutableParagraphStyle()
        style.alignment = .center
        let credits = NSAttributedString(
            string: GlimBrand.tagline,
            attributes: [
                .font: NSFont.systemFont(ofSize: 12, weight: .regular),
                .foregroundColor: NSColor.secondaryLabelColor,
                .paragraphStyle: style
            ]
        )
        var options: [NSApplication.AboutPanelOptionKey: Any] = [
            .applicationName: "Glim",
            .credits: credits
        ]
        if let icon = GlimBrand.appIconImage ?? NSApp.applicationIconImage {
            options[.applicationIcon] = icon
        }
        NSApp.orderFrontStandardAboutPanel(options: options)
        NSApp.activate(ignoringOtherApps: true)
    }

    @objc func toggle() {
        if panel.attachedSheet != nil { show(); return }
        if panel.isKeyWindow && NSApp.isActive { panel.orderOut(nil) }
        else { show() }
    }
    func show() {
        if panel.contentView as? NSHostingView<Palette> == nil {
            let view = NSHostingView(rootView: Palette(store: store) { [weak self] in self?.panel.orderOut(nil) })
            view.sizingOptions = []
            panel.contentView = view
            panel.contentMinSize = NSSize(width: 640, height: 480)
            let space = NSScreen.main?.visibleFrame.size ?? NSSize(width: 1200, height: 900)
            panel.setContentSize(NSSize(width: min(1000, space.width - 60), height: min(780, space.height - 70)))
            panel.center()
            panel.setFrameAutosaveName("GlimDashboard")
        }
        if panel.isMiniaturized { panel.deminiaturize(nil) }
        NSApp.activate(ignoringOtherApps: true)
        panel.makeKeyAndOrderFront(nil)
    }
    func handle(_ index: Int) {
        guard panel.attachedSheet == nil, !(store.snapshotOpen && panel.isVisible) else { return }
        if index == 0 { toggle(); return }
        let position = index - 1
        guard (!store.hardwareOpen && !store.chatOpen || !panel.isVisible),
              !store.occupied,
              store.brightness != nil,
              store.profiles.indices.contains(position) else {
            NSSound.beep()
            return
        }
        store.apply(store.profiles[position])
    }
    private func bindingChord(for action: String) -> SmartKeyChord? {
        guard let binding = SmartSettings.shared.bindings[action] else { return nil }
        return SmartKeyChord(
            keyCode: binding.keyCode,
            modifiers: binding.modifiers & SmartKeyDecoder.relevantCarbonModifiers
        )
    }

    private func unregisterAllHotKeys() {
        if let ref = spaceShortcut {
            UnregisterEventHotKey(ref)
            spaceShortcut = nil
        }
        registeredSpaceBinding = nil
        for ref in profileShortcuts.values {
            UnregisterEventHotKey(ref)
        }
        profileShortcuts.removeAll()
        registeredProfileBindings.removeAll()
    }

    func register() {
        if !hotKeyHandlerInstalled {
            var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
            InstallEventHandler(GetApplicationEventTarget(), { _, event, _ in
                var hotkey = EventHotKeyID()
                let result = GetEventParameter(event, EventParamName(kEventParamDirectObject),
                    EventParamType(typeEventHotKeyID), nil, MemoryLayout<EventHotKeyID>.size, nil, &hotkey)
                guard result == noErr, hotkey.signature == 0x474C494D else { return OSStatus(eventNotHandledErr) }
                let index = Int(hotkey.id)
                DispatchQueue.main.async { (NSApp.delegate as? App)?.handle(index) }
                return noErr
            }, 1, &spec, nil, nil)
            hotKeyHandlerInstalled = true
        }
        syncProfileShortcuts()
    }

    func syncProfileShortcuts() {
        guard hotKeyHandlerInstalled else { return }
        let desiredCount = min(Self.maxProfileSlots, store.profiles.count)
        let desiredSpace = bindingChord(for: SmartKeyAction.dashboard)

        // Pass 1: unregister removed or changed hotkeys first so binding swaps succeed cleanly.
        if spaceShortcut != nil, registeredSpaceBinding != desiredSpace {
            if let ref = spaceShortcut { UnregisterEventHotKey(ref) }
            spaceShortcut = nil
            registeredSpaceBinding = nil
        }
        for slot in profileShortcuts.keys.sorted() {
            let desired = slot <= desiredCount ? bindingChord(for: SmartKeyAction.favourite(slot)) : nil
            if desired == nil || registeredProfileBindings[slot] != desired {
                if let ref = profileShortcuts.removeValue(forKey: slot) {
                    UnregisterEventHotKey(ref)
                }
                registeredProfileBindings.removeValue(forKey: slot)
            }
        }

        // Pass 2: register dashboard and active favourite slots from SmartSettings.shared.bindings.
        var unavailable: [String] = []
        if spaceShortcut == nil, let chord = desiredSpace {
            var ref: EventHotKeyRef?
            let id = EventHotKeyID(signature: 0x474C494D, id: 0)
            if RegisterEventHotKey(UInt32(chord.keyCode), chord.modifiers, id,
                                   GetApplicationEventTarget(), 0, &ref) == noErr, let ref {
                spaceShortcut = ref
                registeredSpaceBinding = chord
            } else {
                unavailable.append(SmartKeyFormatter.label(for: chord))
            }
        }
        if desiredCount >= 1 {
            for slot in 1...desiredCount {
                guard profileShortcuts[slot] == nil,
                      let chord = bindingChord(for: SmartKeyAction.favourite(slot)) else { continue }
                var ref: EventHotKeyRef?
                let id = EventHotKeyID(signature: 0x474C494D, id: UInt32(slot))
                if RegisterEventHotKey(UInt32(chord.keyCode), chord.modifiers, id,
                                       GetApplicationEventTarget(), 0, &ref) == noErr, let ref {
                    profileShortcuts[slot] = ref
                    registeredProfileBindings[slot] = chord
                } else {
                    unavailable.append(SmartKeyFormatter.label(for: chord))
                }
            }
        }
        if unavailable.isEmpty {
            if store.warning.hasPrefix("Shortcut unavailable") { store.warning = "" }
        } else {
            store.warning = "Shortcut unavailable · " + unavailable.joined(separator: ", ")
        }
    }
}

MainActor.assumeIsolated {
    if !CommandLine.arguments.contains("--smoke-test") {
        LegacyMigration.runIfNeeded()
    }
    let app = NSApplication.shared
    let delegate = App()
    app.delegate = delegate
    app.setActivationPolicy(CLICommand.isHeadless(CommandLine.arguments) ? .accessory : .regular)
    withExtendedLifetime(delegate) { app.run() }
}
