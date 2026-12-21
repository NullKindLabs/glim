import SwiftUI

let coral = GlimTheme.coral
let sky = Color(red:0.34,green:0.76,blue:1)
let mint = GlimTheme.mint
let gold = Color(red:1,green:0.77,blue:0.2)
let stroke = GlimTheme.stroke

struct Spectrum: View {
    var body: some View {
        Canvas { context, size in
            for i in 0..<38 {
                let t = Double(i)/37
                var line = Path()
                for x in stride(from:0.0,through:size.width+2,by:2) {
                    let f = x/size.width
                    let y = 0.5 + (t-0.5)*0.54 + 0.22*sin(8*f+3*t) + 0.09*cos(14*f-2*t)
                    let p = CGPoint(x:x,y:size.height*y)
                    if x == 0 { line.move(to:p) } else { line.addLine(to:p) }
                }
                context.stroke(line,with:.linearGradient(Gradient(colors:[.clear,coral.opacity(0.75),GlimTheme.markTop.opacity(0.8),coral.opacity(0.25)]),startPoint:.zero,endPoint:CGPoint(x:size.width,y:0)),lineWidth:0.9)
            }
        }.accessibilityHidden(true)
    }
}

struct Palette: View {
    @ObservedObject var store: Store
    @ObservedObject private var smart = SmartSettings.shared
    @FocusState private var focused: Bool
    @State private var editing: Profile?
    @State private var deleting: Profile?
    @State private var proposal: HardwareView.Change?
    @State private var settingsOpen = false
    @State private var draggingFavouriteID: Int?
    @State private var dropTargetFavouriteID: Int?
    let hide: () -> Void

    var body: some View {
        GeometryReader { windowBounds in
            Group {
                if store.chatOpen {
                    ChatView(store: store)
                } else if store.hardwareOpen {
                    HardwareView(store: store)
                } else {
                    dashboard
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background {
                Button {
                    if editing == nil, deleting == nil, proposal == nil, !store.snapshotOpen {
                        settingsOpen = true
                    }
                } label: {
                    EmptyView()
                }
                .buttonStyle(.plain)
                .keyboardShortcut(",", modifiers: .command)
                .opacity(0)
                .frame(width: 0, height: 0)
                .accessibilityHidden(true)
            }
            .sheet(isPresented: $settingsOpen) {
                SmartSettingsView(
                    store: store,
                    maxWidth: windowBounds.size.width,
                    maxHeight: windowBounds.size.height,
                    onClose: { settingsOpen = false }
                )
            }
        }
        .sheet(isPresented: $store.snapshotOpen) {
            SnapshotSheet(store: store)
        }
        .sheet(item: $editing) { p in
            Editor(
                profile: p,
                slot: FavouriteFormatting.realSlot(for: p.id, in: store.profiles),
                readings: store.readings,
                mappings: store.mappings,
                muteEncoding: store.cache.muteEncoding,
                save: store.edit,
                delete: FavouriteFormatting.isCustom(p) ? { store.deleteProfile(id: p.id) } : nil
            )
        }
        .onChange(of: store.id) {
            editing = nil
            deleting = nil
            proposal = nil
            draggingFavouriteID = nil
            dropTargetFavouriteID = nil
            store.snapshotOpen = false
        }
        .onChange(of: store.profiles) {
            if let current = editing, !store.profiles.contains(where: { $0.id == current.id }) {
                editing = nil
            }
            if let target = deleting, !store.profiles.contains(where: { $0.id == target.id }) {
                deleting = nil
            }
            if store.matches.isEmpty {
                store.row = 0
            } else if store.row >= store.matches.count {
                store.row = store.matches.count - 1
            }
        }
        .alert(item: $deleting) { p in
            let slot = FavouriteFormatting.realSlot(for: p.id, in: store.profiles) ?? p.id
            let shortcut = smart.displayString(for: SmartSettings.favouriteKey(slot))
            return Alert(
                title: Text("Delete “\(p.name)”?"),
                message: Text("This removes the custom favourite mode at \(shortcut). Your monitor settings won’t change."),
                primaryButton: .destructive(Text("Delete")) { store.deleteProfile(id: p.id) },
                secondaryButton: .cancel()
            )
        }
    }
    private var dashboard: some View {
        VStack(spacing:0) {
            header.padding(.horizontal,24).frame(height:70)
            Divider()
            GeometryReader { bounds in
            ScrollView {
                VStack(alignment:.leading,spacing:20) {
                    display
                    HStack {
                        Text("Quick controls").font(.title3.bold())
                        Spacer()
                        Toggle("Software dimming",isOn:Binding(get:{ store.software },set:store.setSoftware))
                            .toggleStyle(.switch).controlSize(.small).disabled(store.occupied || store.id.isEmpty)
                        Divider().frame(height:18)
                        customize
                        if moreControlCount > 0 {
                            Button { store.openHardwareSettings() } label: {
                                Text("+\(moreControlCount) more")
                                    .font(.system(size: 11.5, weight: .semibold).monospacedDigit())
                                    .foregroundStyle(GlimTheme.muted)
                                    .padding(.horizontal, 9)
                                    .frame(minHeight: 30)
                                    .background(Color.white.opacity(0.05), in: Capsule(style: .continuous))
                                    .overlay(Capsule(style: .continuous).strokeBorder(GlimTheme.stroke, lineWidth: 1))
                            }
                            .buttonStyle(.plain)
                            .disabled(store.occupied || store.id.isEmpty)
                            .help("View all detected controls in Hardware settings")
                            .accessibilityLabel("\(moreControlCount) more controls available in Hardware settings")
                        }
                    }
                    if !store.newControls.isEmpty {
                        HStack(spacing: 10) {
                            Image(systemName: "sparkle.magnifyingglass")
                                .foregroundStyle(sky)
                            Text("\(store.newControls.count) new control\(store.newControls.count == 1 ? "" : "s") · Review")
                                .font(.callout.weight(.medium))
                                .foregroundStyle(.white)
                            Spacer()
                            Button("Review") {
                                store.reviewNewControls()
                                store.openHardwareSettings()
                            }
                            .buttonStyle(GlimButtonStyle(.secondary))
                            Button {
                                store.reviewNewControls()
                            } label: {
                                Image(systemName: "xmark")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(.secondary)
                                    .padding(4)
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("Dismiss new controls banner")
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 9)
                        .background(sky.opacity(0.10), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 11, style: .continuous).strokeBorder(sky.opacity(0.26), lineWidth: 1))
                    }
                    if store.pinned.isEmpty && !store.software {
                        empty
                    } else {
                        LazyVGrid(columns:columns(bounds.size.width),spacing:12) {
                            if store.software {
                                DashboardTile(title:"Software brightness",symbol:"sun.min.fill",accent:gold,value:store.brightness ?? 100,maximum:100,formatted:"\(store.brightness ?? 100)%",stale:false,onChange:{ store.moveLevel(16,percent:$0) },unpin:{ store.setSoftware(false) })
                            }
                            ForEach(store.pinned,id:\.self) { c in
                                if let r = store.readings[c] { tile(c,r) }
                            }
                        }.disabled(store.busy)
                    }
                    if !store.software, let s = store.suggestion, store.brightness != nil {
                        Button { store.update(s) } label: {
                            HStack(spacing: 6) {
                                Image(systemName: "sparkles").font(.system(size: 11.5, weight: .semibold))
                                Text("Suggested brightness · \(s)%")
                                Image(systemName: "arrow.right").font(.system(size: 11, weight: .semibold))
                            }
                            .font(.system(size: 12.5, weight: .medium))
                            .foregroundStyle(sky)
                            .padding(.horizontal, 12)
                            .frame(minHeight: 30)
                            .background(sky.opacity(0.11), in: Capsule(style: .continuous))
                            .overlay(Capsule(style: .continuous).strokeBorder(sky.opacity(0.26), lineWidth: 1))
                        }
                        .disabled(store.occupied)
                        .accessibilityLabel("Apply suggested brightness \(s) percent")
                    }
                    favourites
                }.padding(24)
            }
            }
            Divider()
            HStack {
                if store.occupied { ProgressView().controlSize(.small) }
                else { Image(systemName:"waveform.path.ecg").foregroundStyle(mint) }
                Text(store.warning.isEmpty ? message : store.warning).lineLimit(1)
                Spacer()
                Text("Show dashboard").foregroundStyle(.secondary)
                key(smart.displayString(for: "dashboard"))
            }.font(.callout).padding(.horizontal,24).frame(height:42)
        }
        .background(GlimTheme.obsidian)
        .preferredColorScheme(.dark).buttonStyle(.plain)
        .onAppear { focused = true }
        .onExitCommand(perform:hide)
        .alert(item:$proposal) { p in
            let warning = p.code == 0x60 || p.code == 0xD6 ? " You may need the monitor buttons to reconnect." : p.code >= 224 ? " Experimental vendor mapping." : ""
            return Alert(title:Text("Change \(title(p.code))?"),message:Text(Hardware.label(p.code,p.value) + warning),primaryButton:.default(Text("Apply")) { store.write(p.code,p.value) },secondaryButton:.cancel())
        }
    }

    private func columns(_ width: CGFloat) -> [GridItem] {
        let capacity = max(1,Int((width-36)/247))
        let count = max(1,store.pinned.count + (store.software ? 1 : 0))
        let rows = (count+capacity-1)/capacity
        let balanced = (count+rows-1)/rows
        return Array(repeating:GridItem(.flexible(),spacing:12),count:max(min(capacity,2),balanced))
    }
    private var message: String {
        if store.occupied { return store.busy ? store.status : store.hardwareStatus }
        return store.hardwareStatus.isEmpty ? store.status : store.hardwareStatus
    }
    private var header: some View {
        HStack(spacing: 10) {
            ViewThatFits(in: .horizontal) {
                VStack(alignment: .leading, spacing: 2) {
                    GlimBrandLockupView(height: 28)
                    Text(GlimBrand.tagline)
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(GlimTheme.glint.opacity(0.82))
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                }
                .fixedSize(horizontal: true, vertical: false)
                .accessibilityElement(children: .combine)
                .accessibilityLabel("Glim, \(GlimBrand.tagline)")

                GlimBrandLockupView(height: 28)
                    .fixedSize(horizontal: true, vertical: false)
            }
            Spacer(minLength: 10)
            HStack(spacing: 10) {
                Button { store.chatOpen = true } label: {
                    Label("Ask Glim", systemImage: "sparkles")
                }
                .buttonStyle(GlimButtonStyle(.assistant))
                .keyboardShortcut("a", modifiers: [.command, .shift])
                .fixedSize()
                .disabled(store.occupied)
                .help("Ask Glim (⌘⇧A)")
                .accessibilityLabel("Ask Glim")
                .accessibilityHint("Opens the AI assistant")

                Button { store.hardwareOpen = true } label: {
                    Label("Hardware settings", systemImage: "slider.horizontal.3")
                }
                .buttonStyle(GlimButtonStyle(.secondary))
                .keyboardShortcut("h", modifiers: [.command, .shift])
                .fixedSize()
                .disabled(store.occupied || store.id.isEmpty)
                .help("Hardware settings (⌘⇧H)")

                Button { settingsOpen = true } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "keyboard")
                            .font(.system(size: 13, weight: .semibold))
                        Image(systemName: "gearshape.fill")
                            .font(.system(size: 10.5, weight: .semibold))
                            .foregroundStyle(coral)
                    }
                }
                .buttonStyle(GlimButtonStyle(.secondary))
                .fixedSize()
                .help("Keyboard & Display settings (⌘,)")
                .accessibilityLabel("Keyboard and Display settings")
                .accessibilityHint("Opens shortcuts, linked displays, HUD, and startup settings")

                Button { store.scan() } label: {
                    Label("Scan", systemImage: "viewfinder")
                }
                .buttonStyle(GlimButtonStyle(.primary))
                .fixedSize()
                .disabled(store.occupied || store.id.isEmpty)
            }
            .layoutPriority(1)
        }
    }
    private var displaySummary: String {
        guard let date = store.cache.lastScan else { return "Press Scan to load controls" }
        return "\(store.available.count) adjustable · Last scan \(date.formatted(date:.abbreviated,time:.shortened))"
    }
    private var display: some View {
        HStack(spacing:16) {
            ZStack {
                RoundedRectangle(cornerRadius:12, style: .continuous)
                    .fill(.white.opacity(0.055))
                RoundedRectangle(cornerRadius:12, style: .continuous)
                    .strokeBorder(.white.opacity(0.10), lineWidth: 1)
                Image(systemName:"display").font(.system(size:28,weight:.light))
                    .foregroundStyle(store.id.isEmpty ? GlimTheme.muted : .white)
            }
            .frame(width:56,height:56)
            .accessibilityHidden(true)

            VStack(alignment:.leading,spacing:8) {
                HStack(spacing:6) {
                    Circle().fill(store.id.isEmpty ? .gray : mint).frame(width:7,height:7)
                    Text(store.id.isEmpty ? "OFFLINE" : "ACTIVE DISPLAY").font(.system(size:10,weight:.semibold)).tracking(1.5).foregroundStyle(.secondary)
                }
                GlimDisplaySwitcher(screens: store.screens, selectedID: store.id, select: { store.select($0) })
                    .frame(maxWidth: 320, alignment: .leading)
                    .disabled(store.occupied)
                Text(displaySummary).font(.callout).foregroundStyle(.secondary).lineLimit(2)
            }
            Spacer(minLength: 12)
        }.padding(20).frame(maxWidth:.infinity,minHeight:118)
        .background(alignment:.trailing) {
            GeometryReader { geo in
                Spectrum()
                    .frame(width: max(0, min(geo.size.width * 0.44, geo.size.width - 340)))
                    .mask(LinearGradient(colors: [.clear, .black.opacity(0.7), .black], startPoint: .leading, endPoint: .trailing))
                    .frame(maxWidth: .infinity, alignment: .trailing)
            }
        }
        .background(LinearGradient(colors:[GlimTheme.graphite.opacity(0.92),Color(red:0.16,green:0.055,blue:0.060)],startPoint:.leading,endPoint:.trailing))
        .clipShape(RoundedRectangle(cornerRadius:14, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius:14, style: .continuous).strokeBorder(stroke, lineWidth: 1))
    }
    private var moreControlCount: Int {
        max(0, store.available.count - store.pinned.count)
    }
    private var customize: some View {
        GlimAddControlsButton(
            available: store.available.sorted(),
            pinned: Set(store.pinned),
            titleForCode: title,
            styleForCode: controlStyle,
            groupForCode: { Hardware.group(for: $0, available: true) },
            toggle: { store.pin($0, enabled: $1) },
            restoreDefaults: { store.resetLayout() },
            displayID: store.id
        )
        .disabled(store.available.isEmpty || store.occupied)
    }
    private var empty: some View {
        VStack(spacing:10) {
            Image(systemName:"slider.horizontal.3").font(.title).foregroundStyle(coral)
            Text(store.id.isEmpty ? "No display selected" : store.available.isEmpty ? "Scan to find hardware controls" : "Choose controls from Add controls")
                .font(.headline)
            Text("Your layout is saved for each display.").foregroundStyle(.secondary)
        }.frame(maxWidth:.infinity,minHeight:145).background(.white.opacity(0.04),in:RoundedRectangle(cornerRadius:12))
    }
    private func title(_ c:Int) -> String { store.mappings[c]?.name ?? Hardware.names[c] ?? Hardware.hex(c) }
    @ViewBuilder private func tile(_ c:Int,_ r:Reading) -> some View {
        let (symbol,accent) = controlStyle(c)
        let v = store.sliders.targets[c] ?? r.value
        let stale = store.cache.missed.contains(c)
        if Hardware.continuous.contains(c) {
            let formatted = c == 12 ? Hardware.displayValue(c,v,step:store.readings[11]?.value) :
                r.max == 100 ? "\(v)%" : "\(v) / \(r.max)"
            DashboardTile(title:store.software && c == 16 ? "Hardware brightness" : title(c),symbol:symbol,accent:accent,value:v,maximum:r.max,formatted:formatted,stale:stale,onChange:{ store.adjust([c:$0],learn:c == 16 && !store.software) },unpin:{ store.pin(c,enabled:false) })
        } else {
            let options = Hardware.choices(c, r, store.caps[c], store.mappings[c], muteEncoding: store.cache.muteEncoding).map { option in
                GlimMenuOption(id: option, title: Hardware.label(c, option, muteEncoding: store.cache.muteEncoding, mapping: store.mappings[c]))
            }
            let cardShape = RoundedRectangle(cornerRadius: 12, style: .continuous)
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 10) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .fill(accent.opacity(0.15))
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .strokeBorder(accent.opacity(0.24), lineWidth: 1)
                        Image(systemName: symbol)
                            .font(.system(size: 12.5, weight: .semibold))
                            .foregroundStyle(accent)
                    }
                    .frame(width: 26, height: 26)
                    .accessibilityHidden(true)

                    Text(title(c))
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(GlimTheme.ink)
                        .lineLimit(1)
                        .truncationMode(.tail)

                    Spacer(minLength: 4)

                    Button { store.pin(c, enabled: false) } label: {
                        Image(systemName: "minus.circle")
                            .font(.system(size: 13.5))
                            .foregroundStyle(GlimTheme.muted.opacity(0.8))
                            .frame(width: 22, height: 22)
                            .contentShape(Circle())
                    }
                    .help("Remove from dashboard")
                    .accessibilityLabel("Unpin \(title(c))")
                }

                Spacer(minLength: 8)

                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(Hardware.label(c, v, muteEncoding: store.cache.muteEncoding, mapping: store.mappings[c]))
                        .font(.system(size: 24, weight: .medium))
                        .tracking(-0.3)
                        .foregroundStyle(GlimTheme.ink)
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)

                    Spacer(minLength: 4)

                    if stale {
                        HStack(spacing: 4) {
                            Circle().fill(gold).frame(width: 5, height: 5).accessibilityHidden(true)
                            Text("Cached").font(.system(size: 11, weight: .medium)).foregroundStyle(gold)
                        }
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2.5)
                        .background(RoundedRectangle(cornerRadius: 5, style: .continuous).fill(gold.opacity(0.15)))
                        .overlay(RoundedRectangle(cornerRadius: 5, style: .continuous).strokeBorder(gold.opacity(0.26), lineWidth: 1))
                        .fixedSize()
                        .accessibilityLabel("Stale reading")
                    }
                }

                Spacer(minLength: 8)

                GlimOptionMenu(
                    title: stale ? "Cached · Change…" : "Change…",
                    options: options,
                    selected: v,
                    heading: title(c),
                    accessibilityLabel: "Change \(title(c))",
                    accessibilityHint: "Opens options for \(title(c))",
                    expands: true,
                    select: { proposal = .init(code: c, value: $0) }
                )
                .disabled(store.occupied)
            }
            .padding(16)
            .frame(minWidth: 230, maxWidth: .infinity, minHeight: 136, maxHeight: 136, alignment: .topLeading)
            .background {
                ZStack {
                    cardShape.fill(GlimTheme.surface)
                    RadialGradient(
                        stops: [
                            .init(color: accent.opacity(0.12), location: 0),
                            .init(color: accent.opacity(0.03), location: 0.45),
                            .init(color: .clear, location: 1)
                        ],
                        center: UnitPoint(x: 0.08, y: 0.06),
                        startRadius: 0,
                        endRadius: 200
                    )
                }
                .clipShape(cardShape)
            }
            .overlay(cardShape.strokeBorder(GlimTheme.stroke, lineWidth: 1))
            .accessibilityElement(children: .contain)
            .accessibilityLabel(title(c))
        }
    }
    private var favourites: some View {
        let isFiltering = !store.query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        let canReorder = !isFiltering && !store.occupied && store.profiles.count > 1
        let snapshotIssue = store.snapshotIssue
        let isFull = store.profiles.count >= 9

        return VStack(alignment:.leading,spacing:12) {
            HStack(spacing: 10) {
                HStack(spacing: 8) {
                    Text("Favourite modes")
                        .font(.title3.bold())
                        .lineLimit(1)
                    Text("\(store.profiles.count)/9")
                        .font(.system(size: 11, weight: .semibold).monospacedDigit())
                        .foregroundStyle(isFull ? gold : GlimTheme.muted)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2.5)
                        .background((isFull ? gold : Color.white).opacity(isFull ? 0.14 : 0.06), in: Capsule(style: .continuous))
                        .overlay(Capsule(style: .continuous).strokeBorder((isFull ? gold : Color.white).opacity(isFull ? 0.28 : 0.10), lineWidth: 1))
                        .accessibilityLabel("\(store.profiles.count) of 9 favourite modes")
                }
                .fixedSize()

                Spacer(minLength: 8)

                Button {
                    store.requestSnapshot()
                } label: {
                    Label("Save snapshot", systemImage: "camera")
                }
                .buttonStyle(GlimButtonStyle(.secondary))
                .fixedSize()
                .disabled(snapshotIssue != nil || store.occupied)
                .help(snapshotIssue ?? "Save current display settings as a favourite mode")
                .accessibilityLabel("Save snapshot")
                .accessibilityHint(snapshotIssue ?? "Opens a preview to save current display settings as a favourite mode")

                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                    TextField("Search modes", text: $store.query)
                        .textFieldStyle(.plain)
                        .focused($focused)
                        .accessibilityLabel("Search modes")
                        .onSubmit { if store.matches.indices.contains(store.row) { store.apply(store.matches[store.row]) } }
                        .onChange(of: store.query) {
                            store.row = 0
                            draggingFavouriteID = nil
                            dropTargetFavouriteID = nil
                        }
                        .onKeyPress(.downArrow) { move(1); return .handled }
                        .onKeyPress(.upArrow) { move(-1); return .handled }
                    if !store.query.isEmpty {
                        Button {
                            store.query = ""
                            store.row = 0
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .font(.system(size: 12))
                                .foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Clear search")
                    }
                }
                .padding(.horizontal, 9)
                .padding(.vertical, 7)
                .frame(minWidth: 140, idealWidth: 175, maxWidth: 195)
                .background(.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(stroke, lineWidth: 1))
            }

            if isFiltering {
                HStack(spacing: 6) {
                    Image(systemName: "line.3.horizontal.decrease.circle")
                        .font(.system(size: 11.5))
                        .foregroundStyle(GlimTheme.muted)
                    Text("Filtered · showing real shortcut positions. Clear search to reorder.")
                        .font(.caption)
                        .foregroundStyle(GlimTheme.muted)
                }
            }

            if store.matches.isEmpty {
                HStack(spacing: 10) {
                    Image(systemName: "magnifyingglass")
                        .foregroundStyle(GlimTheme.muted)
                    Text("No matching modes")
                        .foregroundStyle(.secondary)
                    Spacer()
                    if isFiltering {
                        Button("Clear search") {
                            store.query = ""
                            store.row = 0
                        }
                        .buttonStyle(GlimButtonStyle(.secondary))
                    }
                }
                .padding(14)
                .background(GlimTheme.surface, in: RoundedRectangle(cornerRadius: 11, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 11, style: .continuous).strokeBorder(stroke, lineWidth: 1))
            } else {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 220), spacing: 12)], spacing: 12) {
                    ForEach(Array(store.matches.enumerated()), id: \.element.id) { i, p in
                        let realIndex = store.profiles.firstIndex(where: { $0.id == p.id })
                        let realSlot = (realIndex ?? i) + 1
                        let canEarlier = canReorder && (realIndex ?? 0) > 0
                        let canLater = canReorder && realIndex.map { $0 + 1 < store.profiles.count } == true

                        FavouriteTile(
                            profile: p,
                            slot: realSlot,
                            isFocusedMatch: focused && store.row == i,
                            isBusyOrLocked: store.occupied || store.brightness == nil,
                            isDisplayMissing: store.id.isEmpty,
                            isFiltering: isFiltering,
                            canReorder: canReorder,
                            canMoveEarlier: canEarlier,
                            canMoveLater: canLater,
                            draggingID: $draggingFavouriteID,
                            dropTargetID: $dropTargetFavouriteID,
                            onApply: { store.row = i; store.apply(p) },
                            onEdit: { editing = p },
                            onDelete: FavouriteFormatting.isCustom(p) ? { deleting = p } : nil,
                            onMoveEarlier: {
                                guard let idx = store.profiles.firstIndex(where: { $0.id == p.id }), idx > 0 else { return }
                                let targetID = store.profiles[idx - 1].id
                                withAnimation(.easeInOut(duration: 0.16)) {
                                    store.moveProfile(fromID: p.id, toID: targetID)
                                }
                            },
                            onMoveLater: {
                                guard let idx = store.profiles.firstIndex(where: { $0.id == p.id }), idx + 1 < store.profiles.count else { return }
                                let targetID = store.profiles[idx + 1].id
                                withAnimation(.easeInOut(duration: 0.16)) {
                                    store.moveProfile(fromID: p.id, toID: targetID)
                                }
                            },
                            onDropMove: { fromID, toID in
                                withAnimation(.easeInOut(duration: 0.16)) {
                                    store.moveProfile(fromID: fromID, toID: toID)
                                }
                            }
                        )
                    }
                }
            }
        }
    }
    private func move(_ step:Int) {
        let n = max(1,store.matches.count)
        store.row = (store.row + n + step) % n
    }
    private func key(_ label:String) -> some View {
        ShortcutBadge(label: label)
    }
}

func controlStyle(_ c:Int) -> (String,Color) {
        switch c {
        case 16: return ("sun.max.fill",gold)
        case 18: return ("circle.lefthalf.filled",sky)
        case 98: return ("speaker.wave.2.fill",mint)
        case 135: return ("viewfinder",.purple)
        case 12: return ("thermometer.medium",coral)
        case 22: return ("drop.fill",coral)
        case 24: return ("drop.fill",mint)
        case 26: return ("drop.fill",sky)
        case 96: return ("cable.connector",sky)
        default: return ("slider.horizontal.3",.orange)
        }
    }
