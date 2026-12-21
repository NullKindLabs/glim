import AppKit
import SwiftUI

enum GlimTheme {
    static let obsidian = Color(red: 8 / 255, green: 9 / 255, blue: 11 / 255)      // #08090B
    static let graphite = Color(red: 26 / 255, green: 27 / 255, blue: 31 / 255)    // #1A1B1F
    static let ink = Color(red: 247 / 255, green: 247 / 255, blue: 245 / 255)      // #F7F7F5
    static let coral = Color(red: 255 / 255, green: 101 / 255, blue: 79 / 255)     // #FF654F
    static let glint = Color(red: 255 / 255, green: 213 / 255, blue: 159 / 255)    // #FFD59F
    static let mint = Color(red: 85 / 255, green: 214 / 255, blue: 160 / 255)      // #55D6A0
    static let markTop = Color(red: 255 / 255, green: 171 / 255, blue: 112 / 255)  // #FFAB70
    static let markBottom = Color(red: 235 / 255, green: 64 / 255, blue: 88 / 255) // #EB4058
    static let chrome = Color(red: 14 / 255, green: 15 / 255, blue: 18 / 255)
    static let rose = markBottom
    static let popover = Color(red: 20 / 255, green: 21 / 255, blue: 25 / 255)
    static let surface = graphite
    static let stroke = Color.white.opacity(0.11)
    static let strokeHover = Color.white.opacity(0.20)
    static let muted = Color(red: 166 / 255, green: 168 / 255, blue: 174 / 255)
    static let rowHover = Color.white.opacity(0.08)
    static let divider = Color.white.opacity(0.08)
    static let field = Color.white.opacity(0.055)
}

enum GlimBrand {
    static let tagline = "Everything your external monitor needs, in one place."

    static let lockupImage: NSImage? = loadImage(named: "lockup-dark", ext: "png")
    static let markImage: NSImage? = loadImage(named: "mark", ext: "png")
    static let appIconImage: NSImage? = loadImage(named: "Glim", ext: "icns")
    static let menuBarTemplateImage: NSImage? = {
        guard let source = loadImage(named: "mark-ink", ext: "png"),
              let copy = source.copy() as? NSImage else {
            return nil
        }
        copy.size = NSSize(width: 18, height: 18)
        copy.isTemplate = true
        copy.accessibilityDescription = "Glim"
        return copy
    }()

    private static func loadImage(named name: String, ext: String) -> NSImage? {
        if let url = Bundle.main.url(forResource: name, withExtension: ext),
           let image = NSImage(contentsOf: url) {
            return image
        }
        // Fallback for bare SwiftPM binaries launched outside a .app bundle.
        for url in fallbackURLs(named: name, ext: ext) {
            if let image = NSImage(contentsOf: url) {
                return image
            }
        }
        return nil
    }

    private static func fallbackURLs(named name: String, ext: String) -> [URL] {
        let filename = "\(name).\(ext)"
        let fm = FileManager.default
        var roots: [URL] = []

        if let execURL = Bundle.main.executableURL?.resolvingSymlinksInPath() {
            var dir = execURL.deletingLastPathComponent()
            for _ in 0..<4 {
                roots.append(dir)
                let parent = dir.deletingLastPathComponent()
                if parent == dir { break }
                dir = parent
            }
        }
        roots.append(URL(fileURLWithPath: fm.currentDirectoryPath, isDirectory: true))

        var candidates: [URL] = []
        var seen = Set<String>()
        for root in roots {
            let url = root.appendingPathComponent("assets/glim/\(filename)")
            if seen.insert(url.path).inserted, fm.fileExists(atPath: url.path) {
                candidates.append(url)
            }
        }
        return candidates
    }
}

struct GlimBrandMarkView: View {
    var size: CGFloat = 20

    var body: some View {
        Group {
            if let image = GlimBrand.markImage {
                Image(nsImage: image)
                    .resizable()
                    .interpolation(.high)
                    .scaledToFit()
            } else {
                GlimBrandMarkVector()
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

struct GlimBrandMarkBadge: View {
    var size: CGFloat = 36
    var markSize: CGFloat? = nil

    var body: some View {
        let resolvedMark = markSize ?? (size * 0.64)
        let corner = size * 0.28
        ZStack {
            RoundedRectangle(cornerRadius: corner, style: .continuous)
                .fill(GlimTheme.graphite)
            RoundedRectangle(cornerRadius: corner, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [GlimTheme.coral.opacity(0.18), GlimTheme.markBottom.opacity(0.10)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
            RoundedRectangle(cornerRadius: corner, style: .continuous)
                .strokeBorder(GlimTheme.coral.opacity(0.32), lineWidth: 1)
            GlimBrandMarkView(size: resolvedMark)
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

struct GlimBrandLockupView: View {
    var height: CGFloat = 28

    var body: some View {
        Group {
            if let image = GlimBrand.lockupImage {
                Image(nsImage: image)
                    .resizable()
                    .interpolation(.high)
                    .scaledToFit()
                    .frame(height: height)
                    .accessibilityLabel("Glim")
            } else {
                HStack(spacing: height * 0.22) {
                    GlimBrandMarkVector()
                        .frame(width: height, height: height)
                    Text("Glim")
                        .font(.system(size: height * 0.80, weight: .bold))
                        .tracking(-0.7)
                        .foregroundStyle(GlimTheme.ink)
                }
                .frame(height: height)
                .accessibilityElement(children: .combine)
            }
        }
    }
}

private struct GlimBrandMarkVector: View {
    var body: some View {
        Canvas { context, size in
            let scale = min(size.width, size.height) / 100
            let dx = (size.width - 100 * scale) / 2
            let dy = (size.height - 100 * scale) / 2
            context.translateBy(x: dx, y: dy)
            context.scaleBy(x: scale, y: scale)

            let barGrad = GraphicsContext.Shading.linearGradient(
                Gradient(colors: [GlimTheme.markTop, GlimTheme.coral, GlimTheme.markBottom]),
                startPoint: CGPoint(x: 0, y: 10),
                endPoint: CGPoint(x: 0, y: 90)
            )
            var bars = context
            bars.translateBy(x: 50, y: 50)
            bars.concatenate(CGAffineTransform(a: 1, b: 0, c: tan(-16 * .pi / 180), d: 1, tx: 0, ty: 0))
            bars.translateBy(x: -50, y: -50)
            for rect in [
                CGRect(x: 16, y: 31, width: 16, height: 46),
                CGRect(x: 42, y: 10, width: 16, height: 80),
                CGRect(x: 68, y: 45, width: 16, height: 32)
            ] {
                bars.fill(Path(roundedRect: rect, cornerRadius: 8), with: barGrad)
            }

            var glint = Path()
            glint.move(to: CGPoint(x: 83, y: 6))
            glint.addCurve(to: CGPoint(x: 99, y: 23), control1: CGPoint(x: 85, y: 18), control2: CGPoint(x: 88, y: 21))
            glint.addCurve(to: CGPoint(x: 83, y: 40), control1: CGPoint(x: 88, y: 25), control2: CGPoint(x: 85, y: 28))
            glint.addCurve(to: CGPoint(x: 67, y: 23), control1: CGPoint(x: 81, y: 28), control2: CGPoint(x: 78, y: 25))
            glint.addCurve(to: CGPoint(x: 83, y: 6), control1: CGPoint(x: 78, y: 21), control2: CGPoint(x: 81, y: 18))
            glint.closeSubpath()
            context.fill(glint, with: .color(GlimTheme.glint))
        }
        .accessibilityHidden(true)
    }
}

struct GlimButtonStyle: ButtonStyle {
    enum Kind { case primary, secondary, assistant }
    let kind: Kind

    init(_ kind: Kind = .secondary) {
        self.kind = kind
    }

    func makeBody(configuration: Configuration) -> some View {
        StyledButton(kind: kind, configuration: configuration)
    }

    private struct StyledButton: View {
        let kind: Kind
        let configuration: Configuration

        @Environment(\.isEnabled) private var isEnabled
        @Environment(\.isFocused) private var isFocused
        @State private var hovering = false

        private let shape = Capsule(style: .continuous)

        var body: some View {
            let activeHover = hovering && isEnabled
            let activePress = configuration.isPressed && isEnabled

            configuration.label
                .labelStyle(CompactLabelStyle())
                .font(.system(size: 13, weight: kind == .secondary ? .medium : .semibold))
                .lineLimit(1)
                .foregroundStyle(foreground(hover: activeHover))
                .padding(.horizontal, kind == .primary ? 16 : 14)
                .frame(minWidth: 34, minHeight: 34)
                .background { background(hover: activeHover, pressed: activePress) }
                .overlay { border(hover: activeHover, pressed: activePress) }
                .overlay { focusRing }
                .shadow(
                    color: shadowColor(hover: activeHover),
                    radius: kind == .assistant ? (activeHover ? 10 : 6) : 5,
                    x: 0,
                    y: activePress ? 0.5 : 2
                )
                .scaleEffect(activePress ? 0.975 : 1)
                .opacity(isEnabled ? 1 : 0.44)
                .contentShape(shape)
                .focusEffectDisabled()
                .onHover { hovering = $0 }
                .animation(.easeOut(duration: 0.13), value: activeHover)
                .animation(.easeOut(duration: 0.08), value: activePress)
        }

        private func foreground(hover: Bool) -> Color {
            switch kind {
            case .primary:
                return GlimTheme.obsidian
            case .secondary:
                return hover ? .white : GlimTheme.ink
            case .assistant:
                return hover ? .white : GlimTheme.ink
            }
        }

        @ViewBuilder
        private func background(hover: Bool, pressed: Bool) -> some View {
            switch kind {
            case .primary:
                shape.fill(
                    LinearGradient(
                        colors: pressed
                            ? [Color(white: 0.85), Color(white: 0.78)]
                            : hover
                                ? [Color.white, Color(white: 0.95)]
                                : [Color.white, Color(white: 0.89)],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
            case .secondary:
                shape.fill(
                    LinearGradient(
                        colors: pressed
                            ? [Color.white.opacity(0.06), Color.white.opacity(0.03)]
                            : hover
                                ? [Color.white.opacity(0.145), Color.white.opacity(0.08)]
                                : [Color.white.opacity(0.095), Color.white.opacity(0.048)],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
            case .assistant:
                ZStack {
                    shape.fill(GlimTheme.graphite)
                    shape.fill(
                        LinearGradient(
                            colors: pressed
                                ? [coral.opacity(0.20), GlimTheme.markBottom.opacity(0.16)]
                                : hover
                                    ? [coral.opacity(0.38), GlimTheme.markBottom.opacity(0.30)]
                                    : [coral.opacity(0.26), GlimTheme.markBottom.opacity(0.20)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                    shape.fill(
                        LinearGradient(
                            colors: [GlimTheme.glint.opacity(hover ? 0.14 : 0.08), .clear],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                }
            }
        }

        @ViewBuilder
        private func border(hover: Bool, pressed: Bool) -> some View {
            switch kind {
            case .primary:
                shape.strokeBorder(
                    LinearGradient(
                        colors: [Color.white.opacity(pressed ? 0.45 : 0.95), Color.white.opacity(0.22)],
                        startPoint: .top,
                        endPoint: .bottom
                    ),
                    lineWidth: 1
                )
            case .secondary:
                shape.strokeBorder(
                    LinearGradient(
                        colors: [
                            Color.white.opacity(hover ? 0.30 : 0.19),
                            Color.white.opacity(hover ? 0.11 : 0.06)
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    ),
                    lineWidth: 1
                )
            case .assistant:
                shape.strokeBorder(
                    LinearGradient(
                        colors: [
                            coral.opacity(hover ? 0.82 : pressed ? 0.45 : 0.62),
                            GlimTheme.rose.opacity(hover ? 0.72 : pressed ? 0.36 : 0.50)
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: 1
                )
            }
        }

        @ViewBuilder
        private var focusRing: some View {
            if isFocused && isEnabled {
                shape
                    .strokeBorder(
                        kind == .secondary ? Color.white.opacity(0.75) : coral.opacity(0.95),
                        lineWidth: 2
                    )
                    .padding(-3)
            }
        }

        private func shadowColor(hover: Bool) -> Color {
            guard isEnabled else { return .clear }
            switch kind {
            case .primary:
                return .black.opacity(hover ? 0.42 : 0.30)
            case .secondary:
                return .black.opacity(0.22)
            case .assistant:
                return coral.opacity(hover ? 0.28 : 0.16)
            }
        }
    }
}

struct GlimIconButtonStyle: ButtonStyle {
    var size: CGFloat = 34

    func makeBody(configuration: Configuration) -> some View {
        StyledIconButton(size: size, configuration: configuration)
    }

    private struct StyledIconButton: View {
        let size: CGFloat
        let configuration: Configuration

        @Environment(\.isEnabled) private var isEnabled
        @Environment(\.isFocused) private var isFocused
        @State private var hovering = false

        var body: some View {
            let activeHover = hovering && isEnabled
            let activePress = configuration.isPressed && isEnabled

            configuration.label
                .foregroundStyle(activeHover ? .white : GlimTheme.ink)
                .frame(width: size, height: size)
                .background(
                    Circle().fill(
                        LinearGradient(
                            colors: activePress
                                ? [Color.white.opacity(0.06), Color.white.opacity(0.03)]
                                : activeHover
                                    ? [Color.white.opacity(0.15), Color.white.opacity(0.08)]
                                    : [Color.white.opacity(0.095), Color.white.opacity(0.048)],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                )
                .overlay(
                    Circle().strokeBorder(
                        LinearGradient(
                            colors: [
                                Color.white.opacity(activeHover ? 0.29 : 0.18),
                                Color.white.opacity(activeHover ? 0.10 : 0.05)
                            ],
                            startPoint: .top,
                            endPoint: .bottom
                        ),
                        lineWidth: 1
                    )
                )
                .overlay {
                    if isFocused && isEnabled {
                        Circle().strokeBorder(Color.white.opacity(0.75), lineWidth: 2).padding(-3)
                    }
                }
                .scaleEffect(activePress ? 0.94 : 1)
                .opacity(isEnabled ? 1 : 0.42)
                .contentShape(Circle())
                .focusEffectDisabled()
                .onHover { hovering = $0 }
                .animation(.easeOut(duration: 0.12), value: activeHover)
                .animation(.easeOut(duration: 0.08), value: activePress)
        }
    }
}

private struct CompactLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 6.5) {
            configuration.icon
                .imageScale(.medium)
            configuration.title
        }
    }
}

struct GlimChoice: View {
    let title: String
    let items: [String]
    let selected: String
    let select: (String) -> Void

    init(title: String, items: [String], selected: String, select: @escaping (String) -> Void) {
        self.title = title
        self.items = items
        self.selected = selected
        self.select = select
    }

    var body: some View {
        GlimOptionMenu(
            title: title,
            options: items.map { GlimMenuOption(id: $0, title: $0) },
            selected: selected,
            expands: false,
            select: select
        )
    }
}

struct GlimMenuOption<ID: Hashable>: Identifiable {
    let id: ID
    let title: String
    var subtitle: String? = nil
    var symbol: String? = nil
    var accent: Color? = nil
    var count: Int? = nil
}

private struct DropdownTriggerButtonStyle: ButtonStyle {
    let isOpen: Bool
    let accent: Color
    let expands: Bool

    func makeBody(configuration: Configuration) -> some View {
        TriggerBody(
            isOpen: isOpen,
            accent: accent,
            expands: expands,
            configuration: configuration
        )
    }

    private struct TriggerBody: View {
        let isOpen: Bool
        let accent: Color
        let expands: Bool
        let configuration: Configuration

        @Environment(\.isEnabled) private var isEnabled
        @Environment(\.isFocused) private var isFocused
        @State private var hovering = false

        private let shape = RoundedRectangle(cornerRadius: 9, style: .continuous)

        var body: some View {
            let activeHover = hovering && isEnabled
            let activePress = configuration.isPressed && isEnabled

            configuration.label
                .foregroundStyle(activeHover || isOpen ? .white : GlimTheme.ink)
                .padding(.horizontal, 12)
                .frame(minHeight: 34)
                .frame(maxWidth: expands ? .infinity : nil, alignment: .leading)
                .background(
                    shape.fill(
                        LinearGradient(
                            colors: activePress
                                ? [Color.white.opacity(0.05), Color.white.opacity(0.025)]
                                : isOpen
                                    ? [Color.white.opacity(0.13), Color.white.opacity(0.07)]
                                    : activeHover
                                        ? [Color.white.opacity(0.12), Color.white.opacity(0.065)]
                                        : [Color.white.opacity(0.08), Color.white.opacity(0.042)],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                )
                .overlay(
                    shape.strokeBorder(
                        LinearGradient(
                            colors: isOpen
                                ? [accent.opacity(0.60), accent.opacity(0.32)]
                                : [
                                    Color.white.opacity(activeHover ? 0.28 : 0.17),
                                    Color.white.opacity(activeHover ? 0.10 : 0.06)
                                ],
                            startPoint: .top,
                            endPoint: .bottom
                        ),
                        lineWidth: 1
                    )
                )
                .overlay {
                    if isFocused && isEnabled {
                        shape.strokeBorder(accent.opacity(0.85), lineWidth: 2).padding(-2.5)
                    }
                }
                .scaleEffect(activePress ? 0.985 : 1)
                .opacity(isEnabled ? 1 : 0.44)
                .contentShape(shape)
                .focusEffectDisabled()
                .onHover { hovering = $0 }
                .animation(.easeOut(duration: 0.12), value: activeHover)
                .animation(.easeOut(duration: 0.08), value: activePress)
        }
    }
}

struct GlimNavItemStyle: ButtonStyle {
    let selected: Bool
    var isCapsule: Bool = false

    func makeBody(configuration: Configuration) -> some View {
        NavBody(selected: selected, isCapsule: isCapsule, configuration: configuration)
    }

    private struct NavBody: View {
        let selected: Bool
        let isCapsule: Bool
        let configuration: Configuration

        @Environment(\.isEnabled) private var isEnabled
        @Environment(\.isFocused) private var isFocused
        @State private var hovering = false

        var body: some View {
            let activeHover = hovering && isEnabled
            let activePress = configuration.isPressed && isEnabled
            let corner: CGFloat = isCapsule ? 17 : 8

            configuration.label
                .opacity(isEnabled ? 1 : 0.42)
                .background(
                    RoundedRectangle(cornerRadius: corner, style: .continuous)
                        .fill(
                            selected
                                ? coral.opacity(activeHover ? 0.18 : 0.14)
                                : activePress
                                    ? Color.white.opacity(0.05)
                                    : activeHover
                                        ? Color.white.opacity(0.075)
                                        : (isCapsule ? Color.white.opacity(0.055) : .clear)
                        )
                )
                .overlay(
                    RoundedRectangle(cornerRadius: corner, style: .continuous)
                        .strokeBorder(
                            selected
                                ? coral.opacity(activeHover ? 0.48 : 0.34)
                                : isCapsule
                                    ? (activeHover ? GlimTheme.strokeHover : GlimTheme.stroke)
                                    : (activeHover ? Color.white.opacity(0.09) : .clear),
                            lineWidth: 1
                        )
                )
                .overlay {
                    if isFocused && isEnabled {
                        RoundedRectangle(cornerRadius: corner, style: .continuous)
                            .strokeBorder(coral.opacity(0.85), lineWidth: 2)
                            .padding(-2)
                    }
                }
                .contentShape(RoundedRectangle(cornerRadius: corner, style: .continuous))
                .focusEffectDisabled()
                .onHover { hovering = $0 }
                .animation(.easeOut(duration: 0.12), value: activeHover)
        }
    }
}

struct GlimOptionMenu<ID: Hashable>: View {
    let title: String
    let options: [GlimMenuOption<ID>]
    let selected: ID?
    var heading: String? = nil
    var triggerSymbol: String? = nil
    var triggerAccent: Color? = nil
    var accessibilityLabel: String? = nil
    var accessibilityHint: String? = nil
    var expands: Bool = false
    var popoverMinWidth: CGFloat = 216
    let select: (ID) -> Void

    @Environment(\.isEnabled) private var isEnabled
    @State private var isOpen = false

    private var selectedTitle: String {
        if let selected, let match = options.first(where: { $0.id == selected }) {
            return match.title
        }
        return title
    }

    private var canOpen: Bool {
        isEnabled && !options.isEmpty
    }

    var body: some View {
        Button {
            guard canOpen else { return }
            isOpen.toggle()
        } label: {
            HStack(spacing: 7) {
                if let triggerSymbol {
                    Image(systemName: triggerSymbol)
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(triggerAccent ?? (isOpen ? coral : GlimTheme.muted))
                        .frame(width: 15)
                        .accessibilityHidden(true)
                }
                Text(title)
                    .font(.system(size: 13, weight: .medium))
                    .lineLimit(1)
                    .truncationMode(.tail)
                if expands {
                    Spacer(minLength: 6)
                }
                Image(systemName: "chevron.down")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(isOpen ? coral : GlimTheme.muted)
                    .rotationEffect(.degrees(isOpen ? 180 : 0))
                    .animation(.easeOut(duration: 0.16), value: isOpen)
                    .accessibilityHidden(true)
            }
        }
        .buttonStyle(DropdownTriggerButtonStyle(isOpen: isOpen, accent: coral, expands: expands))
        .disabled(!canOpen)
        .accessibilityLabel(accessibilityLabel ?? heading ?? title)
        .accessibilityValue(selectedTitle)
        .accessibilityHint(accessibilityHint ?? "Opens options menu")
        .onChange(of: isEnabled) {
            if !isEnabled { isOpen = false }
        }
        .onChange(of: options.count) {
            if options.isEmpty { isOpen = false }
        }
        .popover(isPresented: $isOpen, attachmentAnchor: .rect(.bounds), arrowEdge: .bottom) {
            OptionListPopover(
                heading: heading,
                options: options,
                selected: selected,
                minWidth: popoverMinWidth,
                onSelect: { id in
                    isOpen = false
                    select(id)
                },
                onClose: { isOpen = false }
            )
            .preferredColorScheme(.dark)
            .presentationBackground(GlimTheme.popover)
        }
    }
}

private struct PopoverScrollRequest<ID: Hashable>: Equatable {
    let id: ID
    let anchor: UnitPoint?
    let revision: Int
}

private struct PopoverHoverScrollGuard {
    private var originMouseLocation: CGPoint?
    private let moveThreshold: CGFloat = 4

    mutating func suppress() {
        originMouseLocation = NSEvent.mouseLocation
    }

    mutating func clear() {
        originMouseLocation = nil
    }

    mutating func allowHoverEnter() -> Bool {
        guard let origin = originMouseLocation else { return true }
        let current = NSEvent.mouseLocation
        guard hypot(current.x - origin.x, current.y - origin.y) >= moveThreshold else {
            return false
        }
        originMouseLocation = nil
        return true
    }

    mutating func noteHoverExit() {
        guard let origin = originMouseLocation else { return }
        let current = NSEvent.mouseLocation
        if hypot(current.x - origin.x, current.y - origin.y) >= moveThreshold {
            originMouseLocation = nil
        }
    }
}

private struct OptionListPopover<ID: Hashable>: View {
    let heading: String?
    let options: [GlimMenuOption<ID>]
    let selected: ID?
    let minWidth: CGFloat
    let onSelect: (ID) -> Void
    let onClose: () -> Void

    @FocusState private var listFocused: Bool
    @State private var highlightedIndex = 0
    @State private var hoveredID: ID?
    @State private var scrollRevision = 0
    @State private var scrollRequest: PopoverScrollRequest<ID>?
    @State private var hoverGuard = PopoverHoverScrollGuard()

    private var rowHeight: CGFloat {
        options.contains { $0.subtitle != nil } ? 46 : 36
    }

    private var listHeight: CGFloat {
        min(max(rowHeight, CGFloat(options.count) * rowHeight), 288)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let heading {
                HStack(spacing: 8) {
                    Text(heading)
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(GlimTheme.muted)
                        .lineLimit(1)
                    Spacer(minLength: 8)
                    Text("\(options.count)")
                        .font(.system(size: 10.5, weight: .medium).monospacedDigit())
                        .foregroundStyle(GlimTheme.muted)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 1.5)
                        .background(Color.white.opacity(0.07), in: Capsule())
                }
                .padding(.horizontal, 12)
                .padding(.top, 10)
                .padding(.bottom, 7)

                Rectangle().fill(GlimTheme.divider).frame(height: 1)
            }

            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(spacing: 2) {
                        ForEach(Array(options.enumerated()), id: \.element.id) { index, option in
                            row(option, index: index)
                                .id(option.id)
                        }
                    }
                    .padding(6)
                }
                .frame(height: listHeight + 12)
                .onChange(of: scrollRequest) {
                    guard let scrollRequest else { return }
                    withAnimation(.easeOut(duration: 0.1)) {
                        proxy.scrollTo(scrollRequest.id, anchor: scrollRequest.anchor)
                    }
                }
                .onAppear {
                    if let selected, let index = options.firstIndex(where: { $0.id == selected }) {
                        let targetID = options[index].id
                        highlightedIndex = index
                        hoverGuard.suppress()
                        DispatchQueue.main.async {
                            guard scrollRequest == nil,
                                  options.contains(where: { $0.id == targetID }) else { return }
                            hoverGuard.suppress()
                            proxy.scrollTo(targetID, anchor: .center)
                        }
                    } else {
                        highlightedIndex = 0
                    }
                }
            }
        }
        .frame(minWidth: minWidth, idealWidth: max(minWidth, 232), maxWidth: 320)
        .background(GlimTheme.popover)
        .focusable()
        .focused($listFocused)
        .focusEffectDisabled()
        .onAppear {
            DispatchQueue.main.async { listFocused = true }
        }
        .onKeyPress(.downArrow) { move(1); return .handled }
        .onKeyPress(.upArrow) { move(-1); return .handled }
        .onKeyPress(.home) { jump(to: 0); return .handled }
        .onKeyPress(.end) { jump(to: options.count - 1); return .handled }
        .onKeyPress(.return) { confirmHighlighted(); return .handled }
        .onKeyPress(.space) { confirmHighlighted(); return .handled }
        .onKeyPress(.escape) { onClose(); return .handled }
        .onExitCommand(perform: onClose)
    }

    private func row(_ option: GlimMenuOption<ID>, index: Int) -> some View {
        let isSelected = option.id == selected
        let isHighlighted = highlightedIndex == index
        let isHovered = hoveredID == option.id
        let accent = option.accent ?? coral

        return Button {
            hoverGuard.clear()
            highlightedIndex = index
            onSelect(option.id)
        } label: {
            HStack(spacing: 9) {
                if let symbol = option.symbol {
                    ZStack {
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .fill((isSelected ? accent : Color.white).opacity(isSelected ? 0.18 : 0.06))
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .strokeBorder((isSelected ? accent : Color.white).opacity(isSelected ? 0.30 : 0.08), lineWidth: 1)
                        Image(systemName: symbol)
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundStyle(isSelected ? accent : GlimTheme.muted)
                    }
                    .frame(width: 24, height: 24)
                    .accessibilityHidden(true)
                }

                VStack(alignment: .leading, spacing: 1.5) {
                    Text(option.title)
                        .font(.system(size: 13, weight: isSelected ? .semibold : .regular))
                        .foregroundStyle(isSelected || isHovered || isHighlighted ? .white : GlimTheme.ink)
                        .lineLimit(1)
                    if let subtitle = option.subtitle {
                        Text(subtitle)
                            .font(.system(size: 11))
                            .foregroundStyle(GlimTheme.muted)
                            .lineLimit(1)
                    }
                }

                Spacer(minLength: 8)

                if let count = option.count {
                    Text("\(count)")
                        .font(.system(size: 11.5, weight: .medium).monospacedDigit())
                        .foregroundStyle(GlimTheme.muted)
                }

                Image(systemName: "checkmark")
                    .font(.system(size: 11.5, weight: .bold))
                    .foregroundStyle(accent)
                    .opacity(isSelected ? 1 : 0)
                    .frame(width: 14)
                    .accessibilityHidden(true)
            }
            .padding(.horizontal, 9)
            .frame(maxWidth: .infinity, minHeight: option.subtitle != nil ? 44 : 34, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(
                        isHovered
                            ? GlimTheme.rowHover
                            : isHighlighted
                                ? Color.white.opacity(0.09)
                                : isSelected
                                    ? accent.opacity(0.10)
                                    : .clear
                    )
            )
            .overlay(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .strokeBorder(
                        isHighlighted && listFocused
                            ? accent.opacity(0.38)
                            : .clear,
                        lineWidth: 1
                    )
            )
            .contentShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
        }
        .buttonStyle(.plain)
        .onHover { inside in
            if inside {
                guard hoverGuard.allowHoverEnter() else { return }
                hoveredID = option.id
                highlightedIndex = index
            } else {
                hoverGuard.noteHoverExit()
                if hoveredID == option.id {
                    hoveredID = nil
                }
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(option.subtitle.map { "\(option.title), \($0)" } ?? option.title)
        .accessibilityValue(isSelected ? "Selected" : "")
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
    }

    private func move(_ delta: Int) {
        guard !options.isEmpty else { return }
        jump(to: (highlightedIndex + options.count + delta) % options.count)
    }

    private func jump(to index: Int) {
        guard !options.isEmpty else { return }
        let clamped = min(max(0, index), options.count - 1)
        hoveredID = nil
        hoverGuard.suppress()
        highlightedIndex = clamped
        scrollRevision += 1
        scrollRequest = PopoverScrollRequest(
            id: options[clamped].id,
            anchor: nil,
            revision: scrollRevision
        )
    }

    private func confirmHighlighted() {
        guard options.indices.contains(highlightedIndex) else { return }
        onSelect(options[highlightedIndex].id)
    }
}

struct GlimDisplaySwitcher: View {
    let screens: [Monitor]
    let selectedID: String
    var compact: Bool = false
    let select: (String) -> Void

    @Environment(\.isEnabled) private var isEnabled
    @FocusState private var triggerFocused: Bool
    @State private var isOpen = false
    @State private var hovering = false

    private var activeScreen: Monitor? {
        screens.first { $0.id == selectedID } ?? screens.first
    }

    private var hasDuplicateNames: Bool {
        Set(screens.map(\.name)).count < screens.count
    }

    private var displayOptions: [GlimMenuOption<String>] {
        screens.map { screen in
            let isActive = screen.id == selectedID
            let subtitle: String?
            if hasDuplicateNames {
                subtitle = isActive ? "Active · \(screen.id.prefix(8))" : "ID \(screen.id.prefix(8))"
            } else {
                subtitle = isActive ? "Active display" : nil
            }
            return GlimMenuOption(
                id: screen.id,
                title: screen.name,
                subtitle: subtitle,
                symbol: "display",
                accent: mint
            )
        }
    }

    var body: some View {
        if screens.isEmpty {
            Text(compact ? "No external display" : "Connect an external display")
                .font(compact ? .system(size: 12.5, weight: .medium) : .title2.bold())
                .foregroundStyle(compact ? GlimTheme.muted : .primary)
                .lineLimit(1)
                .frame(height: compact ? 30 : nil)
        } else {
            let activeHover = hovering && isEnabled
            let activeName = activeScreen?.name ?? "Select display"
            let shape = RoundedRectangle(cornerRadius: compact ? 9 : 10, style: .continuous)

            Button {
                guard isEnabled else { return }
                isOpen.toggle()
            } label: {
                HStack(spacing: compact ? 6 : 9) {
                    if compact {
                        Image(systemName: "display")
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundStyle(isOpen ? mint : GlimTheme.muted)
                            .accessibilityHidden(true)
                    }
                    Text(activeName)
                        .font(compact ? .system(size: 12.5, weight: .medium) : .title2.bold())
                        .foregroundStyle(activeHover || isOpen ? .white : GlimTheme.ink)
                        .lineLimit(1)
                        .truncationMode(.tail)
                    Image(systemName: "chevron.down")
                        .font(.system(size: compact ? 9.5 : 11, weight: compact ? .semibold : .bold))
                        .foregroundStyle(isOpen ? mint : GlimTheme.muted)
                        .frame(width: compact ? 14 : 22, height: compact ? 14 : 22)
                        .background {
                            if !compact {
                                Circle()
                                    .fill(Color.white.opacity(isOpen ? 0.16 : activeHover ? 0.12 : 0.075))
                            }
                        }
                        .rotationEffect(.degrees(isOpen ? 180 : 0))
                        .animation(.easeOut(duration: 0.16), value: isOpen)
                        .accessibilityHidden(true)
                }
                .padding(.horizontal, compact ? 10 : 11)
                .padding(.vertical, compact ? 0 : 4)
                .frame(height: compact ? 30 : nil)
                .background(
                    shape.fill(
                        LinearGradient(
                            colors: isOpen
                                ? [Color.white.opacity(0.13), Color.white.opacity(0.07)]
                                : activeHover
                                    ? [Color.white.opacity(0.115), Color.white.opacity(0.06)]
                                    : [Color.white.opacity(0.075), Color.white.opacity(0.04)],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                )
                .overlay(
                    shape.strokeBorder(
                        LinearGradient(
                            colors: isOpen
                                ? [mint.opacity(0.58), mint.opacity(0.30)]
                                : [
                                    Color.white.opacity(activeHover ? 0.26 : 0.16),
                                    Color.white.opacity(activeHover ? 0.10 : 0.06)
                                ],
                            startPoint: .top,
                            endPoint: .bottom
                        ),
                        lineWidth: 1
                    )
                )
                .overlay {
                    if triggerFocused && isEnabled {
                        shape
                            .strokeBorder(mint.opacity(0.85), lineWidth: 2)
                            .padding(-2)
                    }
                }
                .opacity(isEnabled ? 1 : 0.44)
                .contentShape(shape)
                .animation(.easeOut(duration: 0.12), value: activeHover)
            }
            .buttonStyle(.plain)
            .focused($triggerFocused)
            .focusEffectDisabled()
            .disabled(!isEnabled)
            .onHover { hovering = $0 }
            .accessibilityLabel("Active display")
            .accessibilityValue(activeName)
            .accessibilityHint("Opens connected displays switcher")
            .onChange(of: isEnabled) {
                if !isEnabled { isOpen = false }
            }
            .onChange(of: screens.isEmpty) {
                if screens.isEmpty { isOpen = false }
            }
            .popover(isPresented: $isOpen, attachmentAnchor: .rect(.bounds), arrowEdge: .bottom) {
                OptionListPopover(
                    heading: "Connected displays",
                    options: displayOptions,
                    selected: selectedID,
                    minWidth: 292,
                    onSelect: { id in
                        isOpen = false
                        guard id != selectedID else { return }
                        select(id)
                    },
                    onClose: { isOpen = false }
                )
                .preferredColorScheme(.dark)
                .presentationBackground(GlimTheme.popover)
            }
        }
    }
}

struct GlimAddControlsButton: View {
    let available: [Int]
    let pinned: Set<Int>
    let titleForCode: (Int) -> String
    let styleForCode: (Int) -> (String, Color)
    var groupForCode: (Int) -> String = { Hardware.group(for: $0, available: true) }
    let toggle: (Int, Bool) -> Void
    let restoreDefaults: () -> Void
    let displayID: String

    @Environment(\.isEnabled) private var isEnabled
    @FocusState private var triggerFocused: Bool
    @State private var isOpen = false
    @State private var hovering = false

    private var canOpen: Bool {
        isEnabled && !available.isEmpty
    }

    var body: some View {
        let activeHover = hovering && canOpen

        Button {
            guard canOpen else { return }
            isOpen.toggle()
        } label: {
            HStack(spacing: 6.5) {
                Image(systemName: "plus.circle")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(isOpen ? coral : GlimTheme.ink)
                Text("Add controls")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(activeHover || isOpen ? .white : GlimTheme.ink)
                    .lineLimit(1)
                if !available.isEmpty {
                    Text("\(pinned.count)")
                        .font(.system(size: 11, weight: .semibold).monospacedDigit())
                        .foregroundStyle(isOpen ? coral : GlimTheme.muted)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 1.5)
                        .background(
                            Capsule().fill((isOpen ? coral : Color.white).opacity(isOpen ? 0.18 : 0.08))
                        )
                }
            }
            .padding(.horizontal, 12)
            .frame(minHeight: 34)
            .background(
                Capsule(style: .continuous).fill(
                    LinearGradient(
                        colors: isOpen
                            ? [Color.white.opacity(0.13), Color.white.opacity(0.07)]
                            : activeHover
                                ? [Color.white.opacity(0.14), Color.white.opacity(0.075)]
                                : [Color.white.opacity(0.09), Color.white.opacity(0.045)],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
            )
            .overlay(
                Capsule(style: .continuous).strokeBorder(
                    LinearGradient(
                        colors: isOpen
                            ? [coral.opacity(0.62), coral.opacity(0.32)]
                            : [
                                Color.white.opacity(activeHover ? 0.28 : 0.18),
                                Color.white.opacity(activeHover ? 0.10 : 0.06)
                            ],
                        startPoint: .top,
                        endPoint: .bottom
                    ),
                    lineWidth: 1
                )
            )
            .overlay {
                if triggerFocused && canOpen {
                    Capsule(style: .continuous).strokeBorder(coral.opacity(0.9), lineWidth: 2).padding(-3)
                }
            }
            .opacity(canOpen ? 1 : 0.42)
            .contentShape(Capsule(style: .continuous))
            .animation(.easeOut(duration: 0.12), value: activeHover)
        }
        .buttonStyle(.plain)
        .fixedSize()
        .focused($triggerFocused)
        .focusEffectDisabled()
        .disabled(!canOpen)
        .onHover { hovering = $0 }
        .accessibilityLabel("Add controls")
        .accessibilityValue("\(pinned.count) of \(available.count) shown")
        .accessibilityHint("Opens multi-select list to show or hide dashboard controls")
        .onChange(of: isEnabled) {
            if !isEnabled { isOpen = false }
        }
        .onChange(of: displayID) {
            isOpen = false
        }
        .onChange(of: available.isEmpty) {
            if available.isEmpty { isOpen = false }
        }
        .popover(isPresented: $isOpen, attachmentAnchor: .rect(.bounds), arrowEdge: .bottom) {
            AddControlsPopover(
                available: available,
                pinned: pinned,
                titleForCode: titleForCode,
                styleForCode: styleForCode,
                groupForCode: groupForCode,
                toggle: toggle,
                restoreDefaults: restoreDefaults,
                onClose: { isOpen = false }
            )
            .preferredColorScheme(.dark)
            .presentationBackground(GlimTheme.popover)
        }
    }
}

private struct AddControlsPopover: View {
    let available: [Int]
    let pinned: Set<Int>
    let titleForCode: (Int) -> String
    let styleForCode: (Int) -> (String, Color)
    let groupForCode: (Int) -> String
    let toggle: (Int, Bool) -> Void
    let restoreDefaults: () -> Void
    let onClose: () -> Void

    @FocusState private var searchFocused: Bool
    @State private var search = ""
    @State private var highlightedIndex = 0
    @State private var hoveredCode: Int?
    @State private var restoreHover = false
    @State private var scrollRevision = 0
    @State private var scrollRequest: PopoverScrollRequest<Int>?
    @State private var hoverGuard = PopoverHoverScrollGuard()

    private var filtered: [Int] {
        let query = search.trimmingCharacters(in: .whitespacesAndNewlines)
        let matching = query.isEmpty ? available : available.filter { code in
            titleForCode(code).localizedCaseInsensitiveContains(query)
                || Hardware.hex(code).localizedCaseInsensitiveContains(query)
                || groupForCode(code).localizedCaseInsensitiveContains(query)
        }
        let order = Hardware.controlGroups
        return matching.sorted { a, b in
            let ga = order.firstIndex(of: groupForCode(a)) ?? order.count
            let gb = order.firstIndex(of: groupForCode(b)) ?? order.count
            if ga != gb { return ga < gb }
            return a < b
        }
    }

    private var groupedSections: [(name: String, items: [(index: Int, code: Int)])] {
        var result: [(name: String, items: [(index: Int, code: Int)])] = []
        for (idx, code) in filtered.enumerated() {
            let group = groupForCode(code)
            if let last = result.last, last.name == group {
                result[result.count - 1].items.append((idx, code))
            } else {
                result.append((group, [(idx, code)]))
            }
        }
        return result
    }

    private var listHeight: CGFloat {
        guard !filtered.isEmpty else { return 108 }
        let rowPixels = CGFloat(filtered.count) * 44
        let headerPixels = CGFloat(groupedSections.count) * 24
        return min(max(86, rowPixels + headerPixels), 340)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            searchField
            Rectangle().fill(GlimTheme.divider).frame(height: 1)
            controlList
            Rectangle().fill(GlimTheme.divider).frame(height: 1)
            footer
        }
        .frame(width: 304)
        .background(GlimTheme.popover)
        .onAppear {
            highlightedIndex = 0
            DispatchQueue.main.async { searchFocused = true }
        }
        .onChange(of: search) {
            highlightedIndex = 0
            hoveredCode = nil
            if let first = filtered.first {
                hoverGuard.suppress()
                requestScroll(to: first, anchor: .top)
            }
        }
        .onKeyPress(.downArrow) { move(1); return .handled }
        .onKeyPress(.upArrow) { move(-1); return .handled }
        .onKeyPress(.home) {
            guard !searchFocused else { return .ignored }
            jump(to: 0)
            return .handled
        }
        .onKeyPress(.end) {
            guard !searchFocused else { return .ignored }
            jump(to: filtered.count - 1)
            return .handled
        }
        .onKeyPress(.space) {
            guard !searchFocused else { return .ignored }
            toggleHighlighted()
            return .handled
        }
        .onKeyPress(.return) {
            guard !searchFocused else { return .ignored }
            toggleHighlighted()
            return .handled
        }
        .onKeyPress(.escape) {
            guard !searchFocused else { return .ignored }
            handleEscape()
            return .handled
        }
        .onExitCommand(perform: handleEscape)
    }

    private var header: some View {
        HStack(alignment: .center, spacing: 8) {
            Text("Add controls")
                .font(.system(size: 13.5, weight: .semibold))
                .foregroundStyle(.white)
            Spacer(minLength: 8)
            Text("\(pinned.count) of \(available.count) active")
                .font(.system(size: 11, weight: .medium).monospacedDigit())
                .foregroundStyle(GlimTheme.muted)
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .background(Color.white.opacity(0.06), in: Capsule())
                .overlay(Capsule().strokeBorder(Color.white.opacity(0.08), lineWidth: 1))
        }
        .padding(.horizontal, 14)
        .padding(.top, 13)
        .padding(.bottom, 10)
    }

    private var searchField: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(GlimTheme.muted)
                .accessibilityHidden(true)
            TextField("Search controls", text: $search)
                .textFieldStyle(.plain)
                .font(.system(size: 13))
                .focused($searchFocused)
                .onSubmit { toggleHighlighted() }
                .onKeyPress(.downArrow) { move(1); return .handled }
                .onKeyPress(.upArrow) { move(-1); return .handled }
                .onKeyPress(.escape) { handleEscape(); return .handled }
                .accessibilityLabel("Search controls")
            if !search.isEmpty {
                Button {
                    search = ""
                    searchFocused = true
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 12.5))
                        .foregroundStyle(GlimTheme.muted)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Clear search")
            }
        }
        .padding(.horizontal, 10)
        .frame(height: 32)
        .background(GlimTheme.field, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .strokeBorder(searchFocused ? coral.opacity(0.45) : GlimTheme.stroke, lineWidth: 1)
        )
        .padding(.horizontal, 12)
        .padding(.bottom, 11)
    }

    private var controlList: some View {
        Group {
            if filtered.isEmpty {
                VStack(spacing: 6) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 16, weight: .medium))
                        .foregroundStyle(GlimTheme.muted.opacity(0.75))
                    Text("No matching controls")
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(GlimTheme.muted)
                }
                .frame(maxWidth: .infinity)
                .frame(height: listHeight)
            } else {
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 2) {
                            ForEach(groupedSections, id: \.name) { section in
                                Text(section.name.uppercased())
                                    .font(.system(size: 10, weight: .semibold))
                                    .tracking(0.8)
                                    .foregroundStyle(GlimTheme.muted)
                                    .padding(.horizontal, 9)
                                    .padding(.top, section.name == groupedSections.first?.name ? 2 : 8)
                                    .padding(.bottom, 2)
                                ForEach(section.items, id: \.code) { entry in
                                    controlRow(entry.code, index: entry.index)
                                        .id(entry.code)
                                }
                            }
                        }
                        .padding(7)
                    }
                    .frame(height: listHeight + 14)
                    .onChange(of: scrollRequest) {
                        guard let scrollRequest else { return }
                        withAnimation(.easeOut(duration: 0.1)) {
                            proxy.scrollTo(scrollRequest.id, anchor: scrollRequest.anchor)
                        }
                    }
                }
            }
        }
    }

    private func controlRow(_ code: Int, index: Int) -> some View {
        let (symbol, accent) = styleForCode(code)
        let name = titleForCode(code)
        let isPinned = pinned.contains(code)
        let isHovered = hoveredCode == code
        let isHighlighted = highlightedIndex == index

        return Button {
            hoverGuard.clear()
            highlightedIndex = index
            toggle(code, !isPinned)
        } label: {
            HStack(spacing: 10) {
                ZStack {
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(accent.opacity(isPinned ? 0.18 : 0.11))
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .strokeBorder(accent.opacity(isPinned ? 0.34 : 0.20), lineWidth: 1)
                    Image(systemName: symbol)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(accent.opacity(isPinned ? 1 : 0.85))
                }
                .frame(width: 26, height: 26)
                .accessibilityHidden(true)

                VStack(alignment: .leading, spacing: 1.5) {
                    Text(name)
                        .font(.system(size: 13, weight: isPinned ? .medium : .regular))
                        .foregroundStyle(isPinned || isHovered || isHighlighted ? .white : GlimTheme.ink)
                        .lineLimit(1)
                    Text(Hardware.hex(code))
                        .font(.system(size: 10.5).monospaced())
                        .foregroundStyle(GlimTheme.muted)
                }

                Spacer(minLength: 8)

                Image(systemName: isPinned ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(isPinned ? coral : Color.white.opacity(0.24))
                    .accessibilityHidden(true)
            }
            .padding(.horizontal, 9)
            .frame(maxWidth: .infinity, minHeight: 42, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(
                        isHovered
                            ? GlimTheme.rowHover
                            : isHighlighted
                                ? Color.white.opacity(0.085)
                                : isPinned
                                    ? accent.opacity(0.06)
                                    : .clear
                    )
            )
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .strokeBorder(isHighlighted ? coral.opacity(0.32) : .clear, lineWidth: 1)
            )
            .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        }
        .buttonStyle(.plain)
        .onHover { inside in
            if inside {
                guard hoverGuard.allowHoverEnter() else { return }
                hoveredCode = code
                highlightedIndex = index
            } else {
                hoverGuard.noteHoverExit()
                if hoveredCode == code {
                    hoveredCode = nil
                }
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(name), \(Hardware.hex(code))")
        .accessibilityValue(isPinned ? "Shown on dashboard" : "Hidden")
        .accessibilityHint("Toggles this control on the dashboard")
        .accessibilityAddTraits(isPinned ? [.isButton, .isSelected] : .isButton)
    }

    private var footer: some View {
        Button {
            restoreDefaults()
        } label: {
            HStack(spacing: 8) {
                Image(systemName: "arrow.counterclockwise")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(restoreHover ? .white : GlimTheme.muted)
                Text("Restore suggested controls")
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(restoreHover ? .white : GlimTheme.ink)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 10)
            .frame(maxWidth: .infinity, minHeight: 32, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(restoreHover ? GlimTheme.rowHover : .clear)
            )
            .contentShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
        }
        .buttonStyle(.plain)
        .onHover { restoreHover = $0 }
        .padding(7)
        .accessibilityLabel("Restore suggested controls")
        .accessibilityHint("Resets quick controls for this display to suggested defaults")
    }

    private func move(_ delta: Int) {
        guard !filtered.isEmpty else { return }
        jump(to: (highlightedIndex + filtered.count + delta) % filtered.count)
    }

    private func jump(to index: Int) {
        guard !filtered.isEmpty else { return }
        let clamped = min(max(0, index), filtered.count - 1)
        hoveredCode = nil
        hoverGuard.suppress()
        highlightedIndex = clamped
        requestScroll(to: filtered[clamped], anchor: nil)
    }

    private func requestScroll(to code: Int, anchor: UnitPoint?) {
        scrollRevision += 1
        scrollRequest = PopoverScrollRequest(id: code, anchor: anchor, revision: scrollRevision)
    }

    private func toggleHighlighted() {
        guard filtered.indices.contains(highlightedIndex) else { return }
        let code = filtered[highlightedIndex]
        toggle(code, !pinned.contains(code))
    }

    private func handleEscape() {
        if !search.isEmpty {
            search = ""
        } else {
            onClose()
        }
    }
}
