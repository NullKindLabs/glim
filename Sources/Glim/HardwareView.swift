import SwiftUI
import UniformTypeIdentifiers

struct VendorMapDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.json] }
    var data: Data

    init(data: Data = Data()) {
        self.data = data
    }

    init(configuration: ReadConfiguration) throws {
        guard let contents = configuration.file.regularFileContents else {
            throw VendorMap.ValidationError.invalidJSON
        }
        self.data = contents
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}

struct HardwareView: View {
    @ObservedObject var store: Store
    @State private var section = "All controls"
    @State private var showHelp = false
    private func dismiss() { store.hardwareOpen = false }
    @State private var tab = 0
    @AppStorage("liveHardwareSliders") private var live = true
    @State private var pending = [Int: Int]()
    @State private var applying = false
    @State private var baseline = [Int: Reading]()
    @State private var custom = ""
    @State private var name = ""
    @State private var search = ""
    @State private var showMenuGuide = false
    @State private var guideSearch = ""
    @State private var proposal: Change?
    @State private var exporting = false
    @State private var importing = false
    @State private var exportDocument = VendorMapDocument()
    @State private var pendingImport: VendorMap?
    @State private var importError: String?

    struct Change: Identifiable {
        let id = UUID()
        let code: Int
        let value: Int
    }

    private var activeMonitor: Monitor? {
        store.screens.first { $0.id == store.id }
    }

    var codes: [Int] { store.readings.keys.sorted() }
    func title(_ c: Int) -> String {
        store.mappings[c]?.name ?? Hardware.names[c] ?? Hardware.writeOnlyNames[c] ?? "Vendor control"
    }
    func choices(_ c: Int, _ r: Reading) -> [Int] {
        Hardware.choices(c, r, store.caps[c], store.mappings[c], muteEncoding: store.cache.muteEncoding)
    }
    private let groups = ["Picture", "Colour", "Audio", "Display", "System", "Read only"]
    private let icons = ["sun.max", "paintpalette", "speaker.wave.2", "display", "gearshape", "lock"]
    private var locked: Bool { !pending.isEmpty || store.occupied }
    private func group(_ code: Int) -> String {
        Hardware.group(for: code, available: store.available.contains(code))
    }
    private var hasSearch: Bool {
        !search.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
    private var hasScan: Bool {
        store.cache.lastScan != nil || !store.readings.isEmpty || !store.caps.isEmpty
    }
    private func matches(_ c: Int) -> Bool {
        Hardware.matchesControl(code: c, title: title(c), query: search)
    }
    private func filtered(_ name: String) -> [Int] {
        if name == "Pinned" { return store.pinned.filter(matches) }
        return codes.filter { matches($0) && (name == "All controls" || group($0) == name) }
    }

    private var advertisedWriteOnly: [Int] {
        Set(store.caps.keys).intersection(Hardware.writeOnly).sorted()
    }

    private var silentCodes: [Int] {
        store.cache.silent.sorted()
    }

    private var allGuideGroups: [MenuGuideResolvedGroup] {
        MenuGuide.resolve(
            readings: store.readings,
            available: store.available,
            missed: store.cache.missed,
            silent: store.cache.silent,
            caps: store.caps,
            mappings: store.mappings,
            hasScan: hasScan
        )
    }

    private var effectiveGuideQuery: String {
        hasSearch ? search : guideSearch
    }

    private var guideGroups: [MenuGuideResolvedGroup] {
        MenuGuide.resolve(
            readings: store.readings,
            available: store.available,
            missed: store.cache.missed,
            silent: store.cache.silent,
            caps: store.caps,
            mappings: store.mappings,
            hasScan: hasScan,
            query: effectiveGuideQuery
        )
    }

    private var guideMatchCount: Int {
        guideGroups.reduce(0) { $0 + $1.entries.count }
    }

    private var guideSummaryText: String {
        let entries = allGuideGroups.flatMap(\.entries)
        guard hasScan else {
            return "Common menu labels mapped to Glim · Scan to check status"
        }
        let availableCount = entries.filter {
            if case .available = $0.status { return true }
            return false
        }.count
        let protectedCount = entries.filter {
            if case .protected = $0.status { return true }
            return false
        }.count
        return "\(availableCount) available · \(protectedCount) protected · Labels vary by model"
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            GeometryReader { geo in
                let wide = geo.size.width >= 840
                HStack(spacing: 0) {
                    if wide {
                        ScrollView { navigation.padding(14) }
                            .frame(width: 196).background(GlimTheme.chrome)
                        Divider()
                    }
                    VStack(spacing: 0) {
                        if !wide { compactNav }
                        if tab == 0 { controls }
                        else {
                            ScrollView {
                                discovery
                                    .frame(maxWidth: 780, alignment: .leading)
                                    .padding(22)
                            }
                        }
                    }.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                        .disabled(store.busy)
                }
            }
            Divider()
            HStack {
                if store.occupied { ProgressView().controlSize(.small) }
                else { Image(systemName: "waveform.path.ecg").foregroundStyle(mint) }
                Text(store.hardwareStatus.isEmpty ? "Saved monitor values" : store.hardwareStatus)
                    .lineLimit(1).help(store.hardwareStatus)
                Spacer()
                Text(store.cache.summary).foregroundStyle(.secondary).lineLimit(1).help(store.cache.summary)
            }.font(.callout).padding(.horizontal, 20).frame(height: 42)
        }
        .background(GlimTheme.obsidian)
        .preferredColorScheme(.dark).tint(coral).buttonStyle(.plain)
        .onAppear {
            if store.hardwareInitialTab != 0 {
                tab = store.hardwareInitialTab
                store.hardwareInitialTab = 0
            }
        }
        .onChange(of: store.hardwareInitialTab) {
            if store.hardwareInitialTab != 0 {
                tab = store.hardwareInitialTab
                store.hardwareInitialTab = 0
            }
        }
        .onExitCommand {
            if !search.isEmpty { search = "" }
            else if showMenuGuide && !guideSearch.isEmpty { guideSearch = "" }
            else if pending.isEmpty { dismiss() }
        }
        .onChange(of: store.sliders.active) {
            if applying && !store.sliders.active {
                pending = pending.filter { store.failedSliders.contains($0.key) }
                applying = false
            }
        }
        .onChange(of: store.id) { dismiss() }
        .alert(item: $proposal) { p in
            let proposed = p.code == 0x0C
                ? Hardware.displayValue(p.code, p.value, step: store.readings[0x0B]?.value)
                : Hardware.label(p.code, p.value, muteEncoding: store.cache.muteEncoding, mapping: store.mappings[p.code])
            let message = "Set \(title(p.code)) (\(Hardware.hex(p.code))) to \(proposed)? " +
                (p.code == 0x60 ? "Changing input may disconnect this Mac. Use the monitor buttons to return." :
                 p.code == 0xD6 ? "The display may turn off and require its physical power button." :
                 p.code >= 0xE0 ? (store.mappings[p.code]?.verified == true
                     ? "Verified vendor setting. Check the physical result."
                     : "Unverified vendor setting. Confirm-only until verified in Discover.") :
                 "Check the result on your display.")
            return Alert(
                title: Text("Apply hardware change?"),
                message: Text(message),
                primaryButton: .default(Text("Apply")) { store.write(p.code, p.value) },
                secondaryButton: .cancel()
            )
        }
        .alert(
            "Model mismatch",
            isPresented: Binding(
                get: { pendingImport != nil },
                set: { if !$0 { pendingImport = nil } }
            ),
            presenting: pendingImport
        ) { vendorMap in
            Button("Import as unverified") {
                store.importMappings(vendorMap.toUnverifiedMappings())
                pendingImport = nil
            }
            Button("Cancel", role: .cancel) { pendingImport = nil }
        } message: { vendorMap in
            Text("This file was exported from “\(vendorMap.monitor.modelName)”, which does not match the active display. Imported mappings always start unverified (confirm-only) until verified.")
        }
        .alert(
            "Could not import vendor map",
            isPresented: Binding(
                get: { importError != nil },
                set: { if !$0 { importError = nil } }
            )
        ) {
            Button("OK", role: .cancel) { importError = nil }
        } message: {
            Text(importError ?? "")
        }
        .fileExporter(
            isPresented: $exporting,
            document: exportDocument,
            contentType: .json,
            defaultFilename: exportFilename
        ) { result in
            if case .failure(let err) = result {
                store.hardwareStatus = "Export failed: \(err.localizedDescription)"
            } else {
                store.hardwareStatus = "Vendor map exported (no serial or UUID included)"
            }
        }
        .fileImporter(
            isPresented: $importing,
            allowedContentTypes: [.json],
            allowsMultipleSelection: false
        ) { result in
            handleImport(result)
        }
    }

    private var exportFilename: String {
        let base = (activeMonitor?.name ?? "display")
            .lowercased()
            .replacingOccurrences(of: " ", with: "-")
            .filter { $0.isLetter || $0.isNumber || $0 == "-" }
        return "\(base.isEmpty ? "display" : base).glim-vendor-map.json"
    }

    private var header: some View {
        HStack(spacing: 14) {
            Button { dismiss() } label: {
                Image(systemName: "chevron.left").font(.system(size: 13.5, weight: .semibold))
            }
            .buttonStyle(GlimIconButtonStyle())
            .help("Back to dashboard (⌘[)")
            .accessibilityLabel("Back to dashboard")
            .disabled(!pending.isEmpty)
            .keyboardShortcut("[", modifiers: .command)

            HStack(spacing: 12) {
                GlimBrandMarkBadge(size: 36, markSize: 22)
                VStack(alignment: .leading, spacing: 3) {
                    Text("Hardware settings").font(.system(size: 21, weight: .bold)).lineLimit(1)
                    HStack(spacing: 6) {
                        Circle().fill(mint).frame(width: 6, height: 6)
                        Text(activeMonitor?.name ?? "Display").lineLimit(1)
                    }.font(.callout).foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 10)
            if !pending.isEmpty {
                Button("Discard") { pending.removeAll() }
                    .buttonStyle(GlimButtonStyle(.secondary))
                    .fixedSize()
                    .disabled(store.occupied)
                Button { applying = true; store.adjust(pending) } label: {
                    Label("Apply (\(pending.count))", systemImage: "checkmark")
                }
                .buttonStyle(GlimButtonStyle(.primary))
                .fixedSize()
                .disabled(store.occupied)
            } else {
                Button { store.scan() } label: {
                    Label("Scan", systemImage: "viewfinder")
                }
                .buttonStyle(GlimButtonStyle(.primary))
                .fixedSize()
                .disabled(locked)
            }
        }.padding(.horizontal, 22).frame(height: 78)
        .background(alignment: .trailing) { Spectrum().frame(width: 245, height: 78).opacity(0.36).padding(.trailing, 80) }
        .clipped()
    }

    private func sectionCount(_ label: String) -> Int {
        if label == "Pinned" { return store.pinned.count }
        if label == "All controls" { return codes.count }
        return codes.filter { group($0) == label }.count
    }

    private func sectionIcon(_ label: String) -> String {
        if label == "All controls" { return "square.grid.2x2" }
        if label == "Pinned" { return "pin" }
        if let index = groups.firstIndex(of: label) { return icons[index] }
        return "slider.horizontal.3"
    }

    private func nav(_ label: String, _ icon: String, _ page: Int = 0) -> some View {
        let selected = tab == page && (tab != 0 || section == label)
        return Button { tab = page; section = label; search = "" } label: {
            HStack(spacing: 9) {
                Image(systemName: icon).frame(width: 18).foregroundStyle(selected ? coral : .secondary)
                Text(label).font(.system(size: 13, weight: selected ? .semibold : .regular)).lineLimit(1)
                Spacer(minLength: 4)
                if page == 0 {
                    Text(String(sectionCount(label))).font(.callout.monospacedDigit()).foregroundStyle(.secondary)
                }
            }.padding(.horizontal, 10).frame(minHeight: 34)
        }
        .buttonStyle(GlimNavItemStyle(selected: selected))
        .disabled(store.occupied || (page != 0 && !pending.isEmpty))
        .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
    }

    private var navigation: some View {
        VStack(alignment: .leading, spacing: 4) {
            nav("All controls", "square.grid.2x2")
            nav("Pinned", "pin")
            Divider().padding(.vertical, 8)
            ForEach(groups.indices, id: \.self) { i in nav(groups[i], icons[i]) }
            Divider().padding(.vertical, 8)
            nav("Discover", "scope", 1)
        }
    }

    private var compactNav: some View {
        let items = ["All controls", "Pinned"] + groups
        let sectionOptions = items.map { name in
            GlimMenuOption(
                id: name,
                title: name,
                symbol: sectionIcon(name),
                accent: coral,
                count: sectionCount(name)
            )
        }
        let discoverSelected = tab == 1
        return HStack(spacing: 10) {
            GlimOptionMenu(
                title: tab == 0 ? section : "Controls",
                options: sectionOptions,
                selected: tab == 0 ? section : nil,
                heading: "Sections",
                triggerSymbol: tab == 0 ? sectionIcon(section) : "square.grid.2x2",
                triggerAccent: tab == 0 ? coral : GlimTheme.muted,
                accessibilityLabel: "Control section",
                accessibilityHint: "Choose which group of hardware controls to view",
                expands: true,
                popoverMinWidth: 232,
                select: { name in
                    section = name
                    tab = 0
                    search = ""
                }
            )
            .frame(minWidth: 168, maxWidth: 210)
            Spacer(minLength: 8)
            Button {
                tab = 1
                search = ""
            } label: {
                Label("Discover", systemImage: "scope")
                    .font(.system(size: 13, weight: discoverSelected ? .semibold : .medium))
                    .foregroundStyle(discoverSelected ? coral : GlimTheme.ink)
                    .padding(.horizontal, 12)
                    .frame(minHeight: 34)
            }
            .buttonStyle(GlimNavItemStyle(selected: discoverSelected, isCapsule: true))
            .fixedSize()
            .disabled(store.occupied || !pending.isEmpty)
            .accessibilityLabel("Discover vendor controls")
            .accessibilityAddTraits(discoverSelected ? [.isButton, .isSelected] : .isButton)
        }.padding(.horizontal, 20).padding(.top, 12).disabled(store.occupied)
    }

    var controls: some View {
        VStack(spacing: 14) {
            HStack(spacing: 14) {
                HStack {
                    Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                    TextField("Search by name or code", text: $search).textFieldStyle(.plain)
                        .accessibilityLabel("Search by name or code")
                    if !search.isEmpty { Button { search = "" } label: { Image(systemName: "xmark.circle.fill") }.accessibilityLabel("Clear search") }
                }.padding(.horizontal, 12).frame(height: 36).surface()
                Toggle("Live sliders", isOn: $live).toggleStyle(.switch).controlSize(.small)
                    .disabled(store.sliders.active || !pending.isEmpty)
                Button { showHelp.toggle() } label: {
                    Image(systemName: "questionmark").font(.system(size: 13, weight: .semibold))
                }
                .buttonStyle(GlimIconButtonStyle())
                .help("About hardware adjustments")
                .accessibilityLabel("About hardware adjustments")
                .popover(isPresented: $showHelp, arrowEdge: .bottom) {
                    Text("Live sliders write immediately. Turn them off to apply several changes together. Hardware changes may persist after quitting. Software dimming is separate.\n\n" + (Hardware.pictureHint(store.readings) ?? "Scan to load controls."))
                        .font(.system(size: 13))
                        .foregroundStyle(GlimTheme.ink)
                        .lineSpacing(3)
                        .frame(width: 300)
                        .padding(18)
                        .background(GlimTheme.popover)
                        .preferredColorScheme(.dark)
                        .presentationBackground(GlimTheme.popover)
                }
            }.padding(.horizontal, 20).padding(.top, 18)
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 18) {
                    ForEach(section == "All controls" ? groups : [section], id: \.self) { name in
                        let items = filtered(name)
                        if !items.isEmpty {
                            VStack(alignment: .leading, spacing: 9) {
                                Text(name).font(.headline)
                                VStack(spacing: 0) {
                                    ForEach(items, id: \.self) { code in
                                        if let reading = store.readings[code] { row(code, reading) }
                                        if code != items.last { Divider().padding(.horizontal, 14) }
                                    }
                                }.surface()
                            }
                        }
                    }

                    if (section == "All controls" || section == "Read only") && !hasSearch {
                        diagnosticsSection
                    }

                    if section == "All controls" && (!hasSearch || !guideGroups.isEmpty) {
                        menuGuideSection
                    }

                    let showingGuideMatches = section == "All controls" && hasSearch && !guideGroups.isEmpty
                    if filtered(section).isEmpty && !showingGuideMatches && (section != "Read only" || (advertisedWriteOnly.isEmpty && silentCodes.isEmpty)) {
                        Text(codes.isEmpty ? "Press Scan to read the monitor’s controls." : section == "Pinned" && !hasSearch ? "Pin a control from All controls to show it on your dashboard." : "No matching controls.")
                            .foregroundStyle(.secondary).padding(.vertical, 24)
                    }
                }.padding(.horizontal, 20).padding(.bottom, 20)
            }.id(section)
        }
    }

    @ViewBuilder
    private var diagnosticsSection: some View {
        if !advertisedWriteOnly.isEmpty {
            VStack(alignment: .leading, spacing: 9) {
                Text("Reset actions · not offered").font(.headline)
                VStack(spacing: 0) {
                    ForEach(advertisedWriteOnly, id: \.self) { code in
                        HStack(spacing: 12) {
                            Image(systemName: "arrow.counterclockwise.circle")
                                .foregroundStyle(.secondary)
                                .frame(width: 32, height: 32)
                                .background(Color.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 8))
                            VStack(alignment: .leading, spacing: 2) {
                                Text(Hardware.writeOnlyNames[code] ?? Hardware.hex(code))
                                    .fontWeight(.medium)
                                Text(Hardware.hex(code))
                                    .font(.caption.monospaced())
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            Text("Reset action · not offered")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        .padding(.horizontal, 14)
                        .frame(height: 52)
                        if code != advertisedWriteOnly.last { Divider().padding(.horizontal, 14) }
                    }
                }.surface()
            }
        }

        if !silentCodes.isEmpty {
            DisclosureGroup("Advertised · no reply (\(silentCodes.count))") {
                Text(silentCodes.map(Hardware.hex).joined(separator: "  "))
                    .font(.callout.monospaced())
                    .textSelection(.enabled)
                    .padding(.top, 4)
            }
            .foregroundStyle(.secondary)
        }
    }

    private var menuGuideSection: some View {
        let expanded = showMenuGuide || hasSearch
        return VStack(spacing: 0) {
            if hasSearch {
                HStack(spacing: 10) {
                    Image(systemName: "list.bullet.rectangle")
                        .foregroundStyle(coral)
                    Text("Monitor menu guide")
                        .font(.callout.weight(.semibold))
                    Text("\(guideMatchCount) match\(guideMatchCount == 1 ? "" : "es")")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                    Spacer(minLength: 8)
                    Text("Labels vary by model")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
            } else {
                Button {
                    showMenuGuide.toggle()
                } label: {
                    HStack(spacing: 12) {
                        Image(systemName: "list.bullet.rectangle")
                            .foregroundStyle(.secondary)
                            .frame(width: 28, height: 28)
                            .background(Color.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 7))
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Monitor menu guide")
                                .font(.callout.weight(.medium))
                                .foregroundStyle(GlimTheme.ink)
                            Text(guideSummaryText)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                        Spacer(minLength: 8)
                        Image(systemName: expanded ? "chevron.down" : "chevron.right")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(.secondary)
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Monitor menu guide")
                .accessibilityHint(expanded ? "Collapse monitor menu guide" : "Expand monitor menu guide")
            }

            if expanded {
                Divider().padding(.horizontal, 14)
                VStack(alignment: .leading, spacing: 12) {
                    if !hasSearch {
                        HStack(spacing: 8) {
                            Image(systemName: "magnifyingglass")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            TextField("Filter menu guide", text: $guideSearch)
                                .textFieldStyle(.plain)
                                .font(.callout)
                                .accessibilityLabel("Filter menu guide")
                            if !guideSearch.isEmpty {
                                Button { guideSearch = "" } label: {
                                    Image(systemName: "xmark.circle.fill")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                                .accessibilityLabel("Clear menu guide filter")
                            }
                        }
                        .padding(.horizontal, 10)
                        .frame(height: 30)
                        .background(GlimTheme.field, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(GlimTheme.stroke, lineWidth: 1))

                        Text("Common menu labels vary by model. Status reflects your last scan — no extra scans or writes are performed.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }

                    if guideGroups.isEmpty {
                        Text("No matching menu guide entries.")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                            .padding(.vertical, 6)
                    } else {
                        ForEach(guideGroups) { group in
                            VStack(alignment: .leading, spacing: 6) {
                                Text(group.name)
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(.secondary)
                                    .padding(.top, group.id == guideGroups.first?.id ? 0 : 4)
                                VStack(spacing: 0) {
                                    ForEach(group.entries) { resolved in
                                        guideRow(resolved)
                                        if resolved.id != group.entries.last?.id {
                                            Divider().padding(.horizontal, 10)
                                        }
                                    }
                                }
                                .background(Color.white.opacity(0.03), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                                .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(GlimTheme.divider, lineWidth: 1))
                            }
                        }
                    }
                }
                .padding(14)
            }
        }
        .surface()
    }

    private func guideRow(_ resolved: MenuGuideResolvedEntry) -> some View {
        HStack(alignment: .center, spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(resolved.entry.label)
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(GlimTheme.ink)
                        .lineLimit(1)
                    if !resolved.matchedCodes.isEmpty {
                        Text(resolved.matchedCodes.map(Hardware.hex).joined(separator: ", "))
                            .font(.caption2.monospaced())
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
                Text(guideSubtitle(resolved))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 8)
            if resolved.status.offersDiscover {
                Button("Discover") {
                    tab = 1
                }
                .font(.caption.weight(.medium))
                .foregroundStyle(coral)
                .padding(.horizontal, 8)
                .padding(.vertical, 3.5)
                .background(coral.opacity(0.12), in: Capsule())
                .overlay(Capsule().strokeBorder(coral.opacity(0.28), lineWidth: 1))
                .buttonStyle(.plain)
                .fixedSize()
                .accessibilityLabel("Open Discover for \(resolved.entry.label)")
            }
            guideBadge(resolved.status)
                .fixedSize()
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
    }

    private func guideSubtitle(_ resolved: MenuGuideResolvedEntry) -> String {
        var parts: [String] = []
        if let label = resolved.glimLabel {
            if let location = resolved.location {
                parts.append("Glim: \(label) (\(location))")
            } else {
                parts.append("Glim: \(label)")
            }
        }
        if !resolved.entry.note.isEmpty {
            parts.append(resolved.entry.note)
        }
        return parts.joined(separator: " · ")
    }

    private func guideBadge(_ status: MenuGuideStatus) -> some View {
        let color: Color
        let symbol: String?
        switch status {
        case .available:
            color = mint
            symbol = nil
        case .cached, .advertisedNoReply:
            color = gold
            symbol = nil
        case .mappedNoReading(let verified, _, _):
            color = verified ? sky : gold
            symbol = nil
        case .protected:
            color = GlimTheme.muted
            symbol = "lock.fill"
        case .readOnly, .unavailable, .notScanned:
            color = GlimTheme.muted
            symbol = nil
        }
        return HStack(spacing: 4) {
            if let symbol {
                Image(systemName: symbol)
                    .font(.system(size: 9))
            }
            Text(status.badge)
                .font(.caption2.weight(.semibold))
        }
        .foregroundStyle(color)
        .padding(.horizontal, 7)
        .padding(.vertical, 3)
        .background(color.opacity(0.12), in: Capsule())
    }

    private func row(_ c: Int, _ r: Reading) -> some View {
        let (icon, accent) = controlStyle(c)
        let pinned = store.pinned.contains(c)
        let isBinaryMute = c == 0x8D && (store.cache.muteEncoding?.isBinary == true)
        return HStack(spacing: 12) {
            Image(systemName: icon).foregroundStyle(accent).frame(width: 32, height: 32)
                .background(accent.opacity(0.12), in: RoundedRectangle(cornerRadius: 8))
            VStack(alignment: .leading, spacing: 3) {
                Text(title(c)).fontWeight(.medium).lineLimit(1).help(title(c))
                HStack(spacing: 6) {
                    Text(Hardware.hex(c)).font(.caption.monospaced()).foregroundStyle(.secondary)
                    if let alias = Hardware.matchedAlias(code: c, title: title(c), query: search) {
                        Text(alias).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    }
                    if store.cache.missed.contains(c) { Text("Cached").font(.caption).foregroundStyle(gold) }
                    if isBinaryMute {
                        Text("0/1").font(.caption2.monospaced()).foregroundStyle(gold)
                    }
                    if c >= 0xE0, let mapping = store.mappings[c], !mapping.verified {
                        Text("Unverified").font(.caption2.weight(.medium)).foregroundStyle(gold)
                    }
                }
            }.frame(width: 156, alignment: .leading)
            if Hardware.continuous.contains(c), r.max > 0, r.value <= r.max {
                let target = pending[c] ?? store.sliders.targets[c] ?? r.value
                RawSlider(reading: r, code: c, step: store.readings[0x0B]?.value, target: target, staged: pending[c] != nil) { value in
                    if live { store.adjust([c: value]) }
                    else { pending[c] = value == r.value ? nil : value }
                }.disabled(applying).tint(accent)
            } else {
                Spacer(minLength: 8)
                let options = choices(c, r).map { v in
                    GlimMenuOption(id: v, title: Hardware.label(c, v, muteEncoding: store.cache.muteEncoding, mapping: store.mappings[c]))
                }
                if !options.isEmpty {
                    HStack(spacing: 8) {
                        if isBinaryMute {
                            Menu {
                                Button("0 = Muted, 1 = Unmuted") { store.setMuteMutedValue(0) }
                                Button("1 = Muted, 0 = Unmuted") { store.setMuteMutedValue(1) }
                                Button("Clear confirmation") { store.setMuteMutedValue(nil) }
                            } label: {
                                Image(systemName: "questionmark.circle")
                                    .foregroundStyle(gold)
                                    .help("Confirm which value mutes this monitor")
                            }
                            .menuStyle(.borderlessButton)
                            .fixedSize()
                        }
                        GlimOptionMenu(
                            title: Hardware.label(c, r.value, muteEncoding: store.cache.muteEncoding, mapping: store.mappings[c]),
                            options: options,
                            selected: r.value,
                            heading: title(c),
                            accessibilityLabel: title(c),
                            accessibilityHint: "Choose a value for \(title(c))",
                            expands: true,
                            popoverMinWidth: 204,
                            select: { v in proposal = Change(code: c, value: v) }
                        )
                        .frame(width: 180)
                        .disabled(store.sliders.active || !pending.isEmpty)
                    }
                } else if let decoded = Hardware.infoValue(c, r.value) {
                    Text("\(decoded) · \(r.value)")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                } else {
                    Text("Read only · \(r.value)").foregroundStyle(.secondary)
                }
            }
            if store.available.contains(c) {
                Button { store.pin(c, enabled: !pinned) } label: {
                    Image(systemName: pinned ? "pin.fill" : "pin").foregroundStyle(pinned ? coral : .secondary)
                        .frame(width: 24, height: 28).contentShape(Rectangle())
                }
                .help(pinned ? "Remove from dashboard" : "Pin to dashboard")
                .accessibilityLabel(pinned ? "Unpin \(title(c)) from dashboard" : "Pin \(title(c)) to dashboard")
            } else { Image(systemName: "lock").foregroundStyle(.secondary).frame(width: 24).accessibilityLabel("Read only") }
        }.padding(.horizontal, 14).frame(height: 60)
    }

    var discovery: some View {
        VStack(alignment: .leading, spacing: 18) {
            Label("Discover", systemImage: "scope").font(.title2.bold())
            VStack(alignment: .leading, spacing: 14) {
                Text("Compare monitor settings").font(.headline)
                Text("Scan, save a snapshot, then change one setting using the monitor buttons. Scan again to find changed codes. Reverse the change to confirm the match.").foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                HStack {
                    Button("Save snapshot") { baseline = store.readings.filter { !store.cache.missed.contains($0.key) } }
                        .buttonStyle(GlimButtonStyle(.secondary))
                        .disabled(codes.isEmpty)
                    if !baseline.isEmpty { Text("\(baseline.count) values saved").foregroundStyle(mint) }
                }
                if !baseline.isEmpty {
                    Divider()
                    TextField("Name a confirmed vendor setting", text: $name)
                        .textFieldStyle(.plain)
                        .padding(.horizontal, 10)
                        .frame(height: 34)
                        .background(GlimTheme.field, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(GlimTheme.stroke, lineWidth: 1))
                    let changed = codes.filter { !store.cache.missed.contains($0) && baseline[$0] != nil && baseline[$0]?.value != store.readings[$0]?.value }
                    if changed.isEmpty { Text("No changed values found.").foregroundStyle(.secondary) }
                    ForEach(changed, id: \.self) { c in
                        if let old = baseline[c], let r = store.readings[c] {
                            HStack {
                                Text("\(Hardware.hex(c))  \(title(c))   \(old.value) → \(r.value)")
                                Spacer()
                                if c >= 224 {
                                    Button("Save mapping") { store.remember(c, name: name, before: old.value); name = "" }
                                        .buttonStyle(GlimButtonStyle(.primary))
                                        .disabled(name.isEmpty)
                                }
                            }
                        }
                    }
                }
            }.padding(18).frame(maxWidth: .infinity, alignment: .leading).surface()

            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    Text("Saved mappings & vendor codes").font(.headline)
                    Spacer()
                    Button("Import") { importing = true }
                        .buttonStyle(GlimButtonStyle(.secondary))
                    Button("Export") { prepareExport() }
                        .buttonStyle(GlimButtonStyle(.secondary))
                        .disabled(store.mappings.isEmpty)
                }
                HStack {
                    TextField("E0–FF", text: $custom)
                        .textFieldStyle(.plain)
                        .padding(.horizontal, 10)
                        .frame(width: 90, height: 34)
                        .background(GlimTheme.field, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(GlimTheme.stroke, lineWidth: 1))
                    Button("Add to next scan") {
                        if let c = Int(custom, radix: 16) { store.probes.insert(c); custom = "" }
                    }
                    .buttonStyle(GlimButtonStyle(.secondary))
                    .disabled(!(224...255).contains(Int(custom, radix: 16) ?? 0))
                    Spacer()
                    Text("\(store.probes.count) selected").foregroundStyle(.secondary)
                }
                Toggle("Include all vendor codes in manual scans", isOn: Binding(
                    get: { store.probes.count == 32 }, set: { store.probes = $0 ? Set(224...255) : [] })).toggleStyle(.switch)

                ForEach(store.mappings.keys.sorted(), id: \.self) { c in
                    if let mapping = store.mappings[c] {
                        HStack(spacing: 10) {
                            VStack(alignment: .leading, spacing: 2) {
                                HStack(spacing: 6) {
                                    Text("\(Hardware.hex(c)) · \(title(c))")
                                        .fontWeight(.medium)
                                    Text(mapping.verified ? "Verified" : "Unverified · Confirm-only")
                                        .font(.caption2.weight(.semibold))
                                        .foregroundStyle(mapping.verified ? mint : gold)
                                        .padding(.horizontal, 7)
                                        .padding(.vertical, 2)
                                        .background((mapping.verified ? mint : gold).opacity(0.14), in: Capsule())
                                }
                                Text("Values: " + mapping.values.map { mapping.labels?[$0] ?? String($0) }.joined(separator: ", "))
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            if !mapping.verified {
                                Button("Verify") { store.verifyMapping(c) }
                                    .buttonStyle(GlimButtonStyle(.secondary))
                                    .help("Read \(Hardware.hex(c)) once to confirm current value is in the mapped list")
                            }
                            Button("Forget") { store.forget(c) }
                                .buttonStyle(GlimButtonStyle(.secondary))
                        }
                    }
                }

                if !silentCodes.isEmpty {
                    Divider()
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Advertised · no reply")
                            .font(.callout.weight(.medium))
                            .foregroundStyle(.secondary)
                        Text(silentCodes.map(Hardware.hex).joined(separator: "  "))
                            .font(.caption.monospaced())
                            .foregroundStyle(.secondary)
                            .textSelection(.enabled)
                    }
                }

                Text("Exports use glim.vendor-map/1 without serial numbers or UUIDs. Imported mappings always start unverified (blocked from AI, confirm-only here) until verified.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }.padding(18).frame(maxWidth: .infinity, alignment: .leading).surface()
        }
    }

    private func prepareExport() {
        let monitor = activeMonitor ?? Monitor(id: store.id, name: "External display")
        let map = VendorMap.build(monitor: monitor, cache: store.cache, mappings: store.mappings)
        do {
            let data = try map.encodePretty()
            exportDocument = VendorMapDocument(data: data)
            exporting = true
        } catch {
            store.hardwareStatus = "Could not encode vendor map: \(error.localizedDescription)"
        }
    }

    private func handleImport(_ result: Result<[URL], Error>) {
        switch result {
        case .failure(let error):
            importError = error.localizedDescription
        case .success(let urls):
            guard let url = urls.first else { return }
            let access = url.startAccessingSecurityScopedResource()
            defer { if access { url.stopAccessingSecurityScopedResource() } }
            do {
                let data = try Data(contentsOf: url)
                let map = try VendorMap.decodeStrict(data)
                if let current = activeMonitor, !map.modelMatches(current) {
                    pendingImport = map
                } else {
                    store.importMappings(map.toUnverifiedMappings())
                }
            } catch {
                importError = error.localizedDescription
            }
        }
    }
}

private struct RawSlider: View {
    let reading: Reading
    let code: Int
    let step: Int?
    let target: Int
    let staged: Bool
    let change: (Int) -> Void
    private func formatted(_ value: Int) -> String {
        if code == 0x0C { return Hardware.displayValue(code, value, step: step) }
        if reading.max == 100 { return "\(value)%" }
        return staged ? String(value) : "\(value) / \(reading.max)"
    }
    var body: some View {
        let value = Binding(get: { Double(target) }, set: { change(Int($0.rounded())) })
        Slider(value: value, in: 0...Double(reading.max))
            .accessibilityLabel(Hardware.names[code] ?? Hardware.hex(code))
        let current = formatted(target)
        let original = formatted(reading.value)
        Text(staged ? "\(original) → \(current)" : current)
            .monospacedDigit().foregroundStyle(staged ? Color.accentColor : Color.primary)
            .frame(width: staged ? 128 : 74, alignment: .trailing)
    }
}

private extension View {
    func surface() -> some View {
        background(GlimTheme.graphite, in: RoundedRectangle(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12).stroke(stroke))
    }
}
