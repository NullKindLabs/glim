import AppKit
import SwiftUI

/// Non-activating, per-display floating HUD for brightness, volume, presets, mute, and status feedback.
@MainActor
final class SmartHUD {
    static let shared = SmartHUD()

    private enum Constants {
        static let accent = Color(red: 255 / 255, green: 101 / 255, blue: 79 / 255)    // #FF654F
        static let accentWarm = Color(red: 255 / 255, green: 213 / 255, blue: 159 / 255) // #FFD59F
        static let baseWidth: CGFloat = 312
        static let shadowInset: CGFloat = 36
        static let topMargin: CGFloat = 28
        static let bottomMargin: CGFloat = 44
        static let defaultDuration: TimeInterval = 1.5
        static let minDuration: TimeInterval = 0.25
        static let minScale: CGFloat = 0.7
        static let maxScale: CGFloat = 1.6
        static let showDuration: TimeInterval = 0.22
        static let hideDuration: TimeInterval = 0.20
        static let reducedFadeInDuration: TimeInterval = 0.12
        static let reducedFadeOutDuration: TimeInterval = 0.12
        static let slideOffset: CGFloat = 12
    }

    enum Position: String {
        case top
        case center
        case bottom

        init(raw: String) {
            switch raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
            case "top": self = .top
            case "center": self = .center
            case "bottom": self = .bottom
            default: self = .bottom
            }
        }
    }

    private final class Entry {
        let key: String
        let panel: SmartHUDPanel
        let hostingView: SmartHUDHostingView<SmartHUDRootView>
        let model: SmartHUDModel
        var screen: NSScreen
        var hideTask: Task<Void, Never>?
        var fadeOutTask: Task<Void, Never>?
        var generation: UInt64 = 0
        var lastVisibleFrame: CGRect
        var lastPosition: Position
        var lastScale: CGFloat
        var needsDeferredRelayout = false
        var pendingScale: CGFloat?

        init(
            key: String,
            screen: NSScreen,
            panel: SmartHUDPanel,
            hostingView: SmartHUDHostingView<SmartHUDRootView>,
            model: SmartHUDModel,
            position: Position,
            scale: CGFloat
        ) {
            self.key = key
            self.screen = screen
            self.panel = panel
            self.hostingView = hostingView
            self.model = model
            self.lastVisibleFrame = screen.visibleFrame
            self.lastPosition = position
            self.lastScale = scale
        }
    }

    private var entries: [String: Entry] = [:]
    private var screenObserver: NSObjectProtocol?

    private init() {
        screenObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.handleScreenParametersChanged()
            }
        }
    }

    func show(
        screen: NSScreen,
        title: String,
        symbol: String,
        value: Int?,
        detail: String? = nil,
        onChange: ((Int) -> Void)? = nil
    ) {
        let settings = SmartSettings.shared
        guard settings.hudEnabled else {
            dismissAll()
            return
        }

        let key = Self.screenKey(for: screen)
        let position = Position(raw: settings.hudPosition)
        let scale = Self.clampedScale(settings.hudScale)
        let duration = Self.clampedDuration(settings.hudDuration)
        let reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        let clampedValue = value.map { min(100, max(0, $0)) }
        let displayName = Self.normalizedDisplayName(for: screen)
        let presented = Self.normalizedPresentation(
            title: title,
            symbol: symbol,
            detail: detail,
            screenName: screen.localizedName,
            displayName: displayName
        )

        let entry = entries[key] ?? createEntry(
            key: key,
            screen: screen,
            position: position,
            scale: scale
        )

        entry.generation &+= 1
        entry.screen = screen
        cancelFadeOut(for: entry)

        let model = entry.model
        let shouldRelayout =
            !entry.panel.isVisible ||
            entry.lastVisibleFrame != screen.visibleFrame ||
            entry.lastPosition != position ||
            abs(entry.lastScale - scale) > 0.001

        if model.isDragging {
            // Keep the active drag's presentation, value, scale, and callback locked
            // so concurrent updates (e.g. volume or mute) cannot swap callbacks mid-drag.
            model.position = position
            model.reduceMotion = reduceMotion
            if shouldRelayout {
                entry.needsDeferredRelayout = true
                entry.pendingScale = scale
            } else {
                entry.pendingScale = nil
            }
            cancelHide(for: entry)
            if !model.isPresented {
                model.isPresented = true
            }
            if !entry.panel.isVisible {
                entry.panel.orderFrontRegardless()
            }
            return
        }

        model.title = presented.title
        model.symbol = symbol
        model.displayName = displayName
        model.detail = presented.detail
        model.onChange = onChange
        model.position = position
        model.reduceMotion = reduceMotion
        model.scale = scale
        model.value = clampedValue
        model.lastEmittedValue = clampedValue

        let wasVisible = entry.panel.isVisible && model.isPresented
        layout(entry: entry, screen: screen, position: position, scale: scale)

        if !entry.panel.isVisible {
            entry.panel.orderFrontRegardless()
        }

        if !wasVisible {
            let anim = Self.showAnimation(reduceMotion: reduceMotion)
            withAnimation(anim) {
                model.isPresented = true
            }
        } else {
            model.isPresented = true
        }

        scheduleHide(for: entry, after: duration)
    }

    func dismissAll() {
        let allEntries = Array(entries.values)
        for entry in allEntries {
            dismiss(entry: entry, immediate: false)
        }
    }

    // MARK: - Internal helpers (exposed as internal for offline QA inspection)

    var activePanelCount: Int {
        entries.values.filter { $0.panel.isVisible }.count
    }

    func panel(for screen: NSScreen) -> NSPanel? {
        entries[Self.screenKey(for: screen)]?.panel
    }

    func cardFrame(for screen: NSScreen) -> CGRect? {
        guard let entry = entries[Self.screenKey(for: screen)] else { return nil }
        let inset = Constants.shadowInset
        return entry.panel.frame.insetBy(dx: inset, dy: inset)
    }

    func isDragging(on screen: NSScreen) -> Bool {
        entries[Self.screenKey(for: screen)]?.model.isDragging ?? false
    }

    func displayedValue(on screen: NSScreen) -> Int? {
        entries[Self.screenKey(for: screen)]?.model.value
    }

    func simulateDragBegin(on screen: NSScreen) {
        guard let entry = entries[Self.screenKey(for: screen)] else { return }
        handleDragChanged(true, for: entry)
    }

    func simulateDragValue(_ value: Int, on screen: NSScreen) {
        guard let entry = entries[Self.screenKey(for: screen)] else { return }
        handleValueEdited(value, for: entry)
    }

    func simulateDragEnd(on screen: NSScreen) {
        guard let entry = entries[Self.screenKey(for: screen)] else { return }
        handleDragChanged(false, for: entry)
    }

    func renderView(for screen: NSScreen) -> NSView? {
        entries[Self.screenKey(for: screen)]?.hostingView
    }

    static func computeCardFrame(
        cardSize: CGSize,
        visibleFrame: CGRect,
        position: Position,
        scale: CGFloat
    ) -> CGRect {
        let safeTop = Constants.topMargin * scale
        let safeBottom = Constants.bottomMargin * scale
        let sideMargin: CGFloat = 16

        let maxX = max(visibleFrame.minX + sideMargin, visibleFrame.maxX - cardSize.width - sideMargin)
        let centeredX = visibleFrame.midX - cardSize.width / 2
        let x = min(max(centeredX, visibleFrame.minX + sideMargin), maxX)

        let rawY: CGFloat
        switch position {
        case .top:
            rawY = visibleFrame.maxY - cardSize.height - safeTop
        case .center:
            rawY = visibleFrame.midY - cardSize.height / 2
        case .bottom:
            rawY = visibleFrame.minY + safeBottom
        }

        let maxY = max(visibleFrame.minY + sideMargin, visibleFrame.maxY - cardSize.height - sideMargin)
        let y = min(max(rawY, visibleFrame.minY + sideMargin), maxY)

        return CGRect(x: x.rounded(), y: y.rounded(), width: cardSize.width.rounded(), height: cardSize.height.rounded())
    }

    // MARK: - Entry Lifecycle

    private func createEntry(
        key: String,
        screen: NSScreen,
        position: Position,
        scale: CGFloat
    ) -> Entry {
        let model = SmartHUDModel()
        let panel = SmartHUDPanel(
            contentRect: CGRect(x: 0, y: 0, width: Constants.baseWidth + Constants.shadowInset * 2, height: 150),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.isReleasedWhenClosed = false
        panel.isFloatingPanel = true
        panel.hidesOnDeactivate = false
        panel.becomesKeyOnlyIfNeeded = true
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.ignoresMouseEvents = false
        panel.acceptsMouseMovedEvents = true
        panel.appearance = NSAppearance(named: .darkAqua)
        panel.level = NSWindow.Level(rawValue: NSWindow.Level.statusBar.rawValue + 1)
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        panel.animationBehavior = .none

        weak var weakEntry: Entry?
        let rootView = SmartHUDRootView(
            model: model,
            onValueChange: { [weak self] newValue in
                guard let self, let entry = weakEntry else { return }
                self.handleValueEdited(newValue, for: entry)
            },
            onDragChanged: { [weak self] dragging in
                guard let self, let entry = weakEntry else { return }
                self.handleDragChanged(dragging, for: entry)
            }
        )

        let hostingView = SmartHUDHostingView(rootView: rootView)
        hostingView.sizingOptions = []
        hostingView.wantsLayer = true
        hostingView.layer?.backgroundColor = NSColor.clear.cgColor
        panel.contentView = hostingView

        let entry = Entry(
            key: key,
            screen: screen,
            panel: panel,
            hostingView: hostingView,
            model: model,
            position: position,
            scale: scale
        )
        weakEntry = entry
        entries[key] = entry
        return entry
    }

    private func layout(entry: Entry, screen: NSScreen, position: Position, scale: CGFloat) {
        let inset = Constants.shadowInset
        let cardWidth = (Constants.baseWidth * scale).rounded()

        entry.hostingView.setFrameSize(NSSize(width: cardWidth + inset * 2, height: 420))
        entry.hostingView.layoutSubtreeIfNeeded()
        let fitted = entry.hostingView.fittingSize
        let totalSize = CGSize(
            width: cardWidth + inset * 2,
            height: max(fitted.height, 92 * scale + inset * 2).rounded()
        )
        let cardSize = CGSize(
            width: cardWidth,
            height: max(1, totalSize.height - inset * 2)
        )

        let cardRect = Self.computeCardFrame(
            cardSize: cardSize,
            visibleFrame: screen.visibleFrame,
            position: position,
            scale: scale
        )
        let panelRect = CGRect(
            x: cardRect.minX - inset,
            y: cardRect.minY - inset,
            width: totalSize.width,
            height: totalSize.height
        )

        entry.panel.setFrame(panelRect, display: true)
        entry.hostingView.setFrameSize(totalSize)
        entry.hostingView.layoutSubtreeIfNeeded()
        entry.lastVisibleFrame = screen.visibleFrame
        entry.lastPosition = position
        entry.lastScale = scale
        entry.needsDeferredRelayout = false
        entry.pendingScale = nil
    }

    private func handleValueEdited(_ rawValue: Int, for entry: Entry) {
        let clamped = min(100, max(0, rawValue))
        entry.model.value = clamped
        guard entry.model.lastEmittedValue != clamped else { return }
        entry.model.lastEmittedValue = clamped
        entry.model.onChange?(clamped)
    }

    private func handleDragChanged(_ dragging: Bool, for entry: Entry) {
        guard entry.model.isDragging != dragging else { return }
        entry.model.isDragging = dragging
        if dragging {
            cancelHide(for: entry)
            cancelFadeOut(for: entry)
            if !entry.model.isPresented {
                entry.model.isPresented = true
            }
        } else {
            if entry.needsDeferredRelayout {
                let targetScale = entry.pendingScale ?? entry.model.scale
                entry.pendingScale = nil
                entry.model.scale = targetScale
                layout(
                    entry: entry,
                    screen: entry.screen,
                    position: entry.model.position,
                    scale: targetScale
                )
            }
            let duration = Self.clampedDuration(SmartSettings.shared.hudDuration)
            scheduleHide(for: entry, after: duration)
        }
    }

    private func scheduleHide(for entry: Entry, after duration: TimeInterval) {
        cancelHide(for: entry)
        let token = entry.generation
        entry.hideTask = Task { @MainActor [weak self, weak entry] in
            let nanos = UInt64(max(0, duration) * 1_000_000_000)
            do {
                try await Task.sleep(nanoseconds: nanos)
            } catch {
                return
            }
            guard let self, let entry, !Task.isCancelled else { return }
            guard entry.generation == token, !entry.model.isDragging else { return }
            self.dismiss(entry: entry, immediate: false)
        }
    }

    private func dismiss(entry: Entry, immediate: Bool) {
        cancelHide(for: entry)
        cancelFadeOut(for: entry)
        entry.generation &+= 1
        entry.model.isDragging = false
        entry.model.onChange = nil
        entry.needsDeferredRelayout = false
        entry.pendingScale = nil

        if immediate || !entry.panel.isVisible {
            entry.model.isPresented = false
            entry.panel.orderOut(nil)
            return
        }

        let reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        entry.model.reduceMotion = reduceMotion
        let anim = Self.hideAnimation(reduceMotion: reduceMotion)
        let exitDuration = reduceMotion ? Constants.reducedFadeOutDuration : Constants.hideDuration
        let token = entry.generation

        withAnimation(anim) {
            entry.model.isPresented = false
        }

        entry.fadeOutTask = Task { @MainActor [weak entry] in
            let nanos = UInt64((exitDuration + 0.03) * 1_000_000_000)
            do {
                try await Task.sleep(nanoseconds: nanos)
            } catch {
                return
            }
            guard let entry, !Task.isCancelled else { return }
            guard entry.generation == token else { return }
            entry.panel.orderOut(nil)
        }
    }

    private func cancelHide(for entry: Entry) {
        entry.hideTask?.cancel()
        entry.hideTask = nil
    }

    private func cancelFadeOut(for entry: Entry) {
        entry.fadeOutTask?.cancel()
        entry.fadeOutTask = nil
    }

    private func handleScreenParametersChanged() {
        let connected = Dictionary(
            uniqueKeysWithValues: NSScreen.screens.map { (Self.screenKey(for: $0), $0) }
        )

        for (key, entry) in entries {
            guard let activeScreen = connected[key] else {
                dismiss(entry: entry, immediate: true)
                entries.removeValue(forKey: key)
                continue
            }
            entry.screen = activeScreen
            if entry.panel.isVisible && !entry.model.isDragging {
                layout(
                    entry: entry,
                    screen: activeScreen,
                    position: Position(raw: SmartSettings.shared.hudPosition),
                    scale: Self.clampedScale(SmartSettings.shared.hudScale)
                )
            }
        }
    }

    private static func showAnimation(reduceMotion: Bool) -> Animation {
        reduceMotion
            ? .easeOut(duration: Constants.reducedFadeInDuration)
            : .spring(response: Constants.showDuration, dampingFraction: 0.86)
    }

    private static func hideAnimation(reduceMotion: Bool) -> Animation {
        reduceMotion
            ? .easeIn(duration: Constants.reducedFadeOutDuration)
            : .easeIn(duration: Constants.hideDuration)
    }

    private static func screenKey(for screen: NSScreen) -> String {
        if let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? UInt32 {
            return "display-\(number)"
        }
        return "screen-\(ObjectIdentifier(screen).hashValue)"
    }

    private static func normalizedDisplayName(for screen: NSScreen) -> String {
        let trimmed = screen.localizedName.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? "Display" : trimmed
    }

    private static func normalizedDetail(_ detail: String?) -> String? {
        guard let detail else { return nil }
        let trimmed = detail.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    private static func normalizedPresentation(
        title: String,
        symbol: String,
        detail: String?,
        screenName: String,
        displayName: String
    ) -> (title: String, detail: String?) {
        let trimmedTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedScreenName = screenName.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanedDetail = normalizedDetail(detail)

        let matchesScreenName =
            trimmedTitle.isEmpty ||
            (!trimmedScreenName.isEmpty && trimmedTitle.caseInsensitiveCompare(trimmedScreenName) == .orderedSame)

        guard matchesScreenName else {
            return (trimmedTitle, cleanedDetail)
        }

        let fallbackTitle = trimmedTitle.isEmpty ? displayName : trimmedTitle
        guard let cleanedDetail else {
            return (inferredActionTitle(for: symbol) ?? fallbackTitle, nil)
        }

        let segments = cleanedDetail
            .components(separatedBy: "·")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }

        guard !segments.isEmpty else {
            return (inferredActionTitle(for: symbol) ?? fallbackTitle, nil)
        }

        var actionTitle: String?
        var detailParts: [String] = []
        var extraParts: [String] = []

        func appendUnique(_ part: String, to list: inout [String]) {
            if !list.contains(where: { $0.caseInsensitiveCompare(part) == .orderedSame }) {
                list.append(part)
            }
        }

        for segment in segments {
            switch segment.lowercased() {
            case "brightness":
                if actionTitle == nil {
                    actionTitle = "Brightness"
                }
            case "fine brightness":
                if actionTitle == nil {
                    actionTitle = "Brightness"
                }
                appendUnique("Fine", to: &detailParts)
            case "software dimming":
                actionTitle = "Software dimming"
            case "dimmer unavailable":
                actionTitle = "Software dimming"
                appendUnique("Unavailable", to: &detailParts)
            case "volume":
                if actionTitle == nil {
                    actionTitle = "Volume"
                }
            case "mute":
                if actionTitle == nil {
                    actionTitle = "Mute"
                }
            case "muted":
                actionTitle = "Muted"
            case "unmuted":
                actionTitle = "Unmuted"
            case "brightness unconfirmed":
                actionTitle = "Brightness"
                appendUnique("Unconfirmed", to: &detailParts)
            case "volume unconfirmed":
                actionTitle = "Volume"
                appendUnique("Unconfirmed", to: &detailParts)
            case "mute unconfirmed":
                actionTitle = "Mute"
                appendUnique("Unconfirmed", to: &detailParts)
            case "linked":
                appendUnique("Linked", to: &detailParts)
            case "queued":
                appendUnique("Queued", to: &detailParts)
            default:
                appendUnique(segment, to: &extraParts)
            }
        }

        let resolvedTitle: String
        let remainingDetailParts: [String]

        if let actionTitle {
            resolvedTitle = actionTitle
            remainingDetailParts = detailParts + extraParts
        } else if let inferred = inferredActionTitle(for: symbol), extraParts.isEmpty {
            resolvedTitle = inferred
            remainingDetailParts = detailParts
        } else if let firstExtra = extraParts.first {
            resolvedTitle = firstExtra
            remainingDetailParts = detailParts + Array(extraParts.dropFirst())
        } else if let firstDetail = detailParts.first {
            resolvedTitle = firstDetail
            remainingDetailParts = Array(detailParts.dropFirst())
        } else {
            resolvedTitle = fallbackTitle
            remainingDetailParts = []
        }

        let resolvedDetail = remainingDetailParts.isEmpty
            ? nil
            : remainingDetailParts.joined(separator: " · ")

        return (resolvedTitle, resolvedDetail)
    }

    private static func inferredActionTitle(for symbol: String) -> String? {
        let lower = symbol.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if lower.hasPrefix("sun.") {
            return "Brightness"
        }
        if lower.hasPrefix("speaker.slash") {
            return "Muted"
        }
        if lower.hasPrefix("speaker.") {
            return "Volume"
        }
        return nil
    }

    private static func clampedDuration(_ value: Double) -> TimeInterval {
        guard value.isFinite else { return Constants.defaultDuration }
        return max(Constants.minDuration, value)
    }

    private static func clampedScale(_ value: Double) -> CGFloat {
        guard value.isFinite else { return 1.0 }
        return CGFloat(min(max(value, Double(Constants.minScale)), Double(Constants.maxScale)))
    }
}

// MARK: - Non-activating AppKit Window & First-Mouse Hosting View

private final class SmartHUDPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

private final class SmartHUDHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

// MARK: - View Model

@MainActor
private final class SmartHUDModel: ObservableObject {
    @Published var title: String = ""
    @Published var symbol: String = "sun.max.fill"
    @Published var value: Int? = nil
    @Published var displayName: String = "Display"
    @Published var detail: String? = nil
    @Published var position: SmartHUD.Position = .bottom
    @Published var scale: CGFloat = 1.0
    @Published var isPresented: Bool = false
    @Published var reduceMotion: Bool = false
    @Published var isDragging: Bool = false

    var onChange: ((Int) -> Void)?
    var lastEmittedValue: Int?
}

// MARK: - SwiftUI Presentation

private struct SmartHUDRootView: View {
    @ObservedObject var model: SmartHUDModel
    let onValueChange: (Int) -> Void
    let onDragChanged: (Bool) -> Void

    private static let shadowInset: CGFloat = 36
    private static let baseWidth: CGFloat = 312
    private static let slideDistance: CGFloat = 12

    private var slideOffsetY: CGFloat {
        guard !model.reduceMotion, !model.isPresented else { return 0 }
        switch model.position {
        case .top: return -Self.slideDistance
        case .center: return 8
        case .bottom: return Self.slideDistance
        }
    }

    private var scaleTransform: CGFloat {
        guard !model.reduceMotion, !model.isPresented else { return 1.0 }
        return model.position == .center ? 0.955 : 0.985
    }

    var body: some View {
        SmartHUDCardView(
            title: model.title,
            symbol: model.symbol,
            value: model.value,
            displayName: model.displayName,
            detail: model.detail,
            scale: model.scale,
            isInteractive: model.onChange != nil && model.value != nil,
            isDragging: model.isDragging,
            onValueChange: onValueChange,
            onDragChanged: onDragChanged
        )
        .frame(width: (Self.baseWidth * model.scale).rounded())
        .fixedSize(horizontal: false, vertical: true)
        .scaleEffect(scaleTransform)
        .offset(y: slideOffsetY)
        .opacity(model.isPresented ? 1 : 0)
        .padding(Self.shadowInset)
        .background(Color.clear)
    }
}

private struct SmartHUDCardView: View {
    let title: String
    let symbol: String
    let value: Int?
    let displayName: String
    let detail: String?
    let scale: CGFloat
    let isInteractive: Bool
    let isDragging: Bool
    let onValueChange: (Int) -> Void
    let onDragChanged: (Bool) -> Void

    private static let coral = Color(red: 255 / 255, green: 101 / 255, blue: 79 / 255)      // #FF654F
    private static let warmGlint = Color(red: 255 / 255, green: 213 / 255, blue: 159 / 255) // #FFD59F
    private static let graphite = Color(red: 26 / 255, green: 27 / 255, blue: 31 / 255)     // #1A1B1F
    private static let obsidian = Color(red: 8 / 255, green: 9 / 255, blue: 11 / 255)       // #08090B
    private static let ink = Color(red: 247 / 255, green: 247 / 255, blue: 245 / 255)       // #F7F7F5
    private static let secondaryInk = Color.white.opacity(0.60)
    private static let subtleInk = Color.white.opacity(0.76)

    private var cornerRadius: CGFloat { 18 * scale }
    private var cardShape: RoundedRectangle {
        RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
    }

    private var hasShortDetail: Bool {
        guard let detail else { return false }
        return detail.count <= 22 && !detail.contains("\n")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 11 * scale) {
            if let value {
                sliderHeader(value: value)
                SmartHUDSlider(
                    value: value,
                    scale: scale,
                    isEnabled: isInteractive,
                    isDragging: isDragging,
                    accessibilityLabel: title,
                    onChange: onValueChange,
                    onDragChanged: onDragChanged
                )
                footerRow
            } else {
                compactHeader
            }
        }
        .padding(.horizontal, 17 * scale)
        .padding(.vertical, 14 * scale)
        .background {
            backdrop
                .shadow(color: .black.opacity(0.42), radius: 11, x: 0, y: 5)
                .shadow(color: .black.opacity(0.24), radius: 2.5, x: 0, y: 1.5)
        }
        .overlay { borderOverlay }
        .environment(\.colorScheme, .dark)
    }

    private func sliderHeader(value: Int) -> some View {
        HStack(spacing: 11 * scale) {
            iconBadge

            Text(title)
                .font(.system(size: 14 * scale, weight: .semibold))
                .tracking(-0.15)
                .foregroundStyle(Self.ink)
                .lineLimit(1)
                .truncationMode(.tail)

            Spacer(minLength: 8 * scale)

            HStack(alignment: .firstTextBaseline, spacing: 1.5 * scale) {
                Text("\(value)")
                    .font(.system(size: 19 * scale, weight: .semibold).monospacedDigit())
                    .tracking(-0.35)
                    .foregroundStyle(Self.ink)
                Text("%")
                    .font(.system(size: 12.5 * scale, weight: .medium))
                    .foregroundStyle(Self.secondaryInk)
            }
            .fixedSize()
            .accessibilityLabel("\(value) percent")
        }
    }

    private var compactHeader: some View {
        VStack(alignment: .leading, spacing: 8 * scale) {
            HStack(spacing: 11 * scale) {
                iconBadge

                VStack(alignment: .leading, spacing: 2.5 * scale) {
                    Text(title)
                        .font(.system(size: 14 * scale, weight: .semibold))
                        .tracking(-0.15)
                        .foregroundStyle(Self.ink)
                        .lineLimit(1)
                        .truncationMode(.tail)

                    displayLabel
                }

                Spacer(minLength: 4 * scale)

                if let detail, hasShortDetail {
                    detailPill(detail)
                }
            }

            if let detail, !hasShortDetail {
                Text(detail)
                    .font(.system(size: 11.5 * scale, weight: .medium))
                    .foregroundStyle(Self.subtleInk)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.leading, 45 * scale)
            }
        }
    }

    private var footerRow: some View {
        VStack(alignment: .leading, spacing: 5 * scale) {
            HStack(spacing: 8 * scale) {
                displayLabel
                Spacer(minLength: 6 * scale)
                if let detail, hasShortDetail {
                    detailPill(detail)
                }
            }

            if let detail, !hasShortDetail {
                Text(detail)
                    .font(.system(size: 11 * scale, weight: .medium))
                    .foregroundStyle(Self.subtleInk)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var iconBadge: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 10 * scale, style: .continuous)
                .fill(Self.coral.opacity(0.16))
            RoundedRectangle(cornerRadius: 10 * scale, style: .continuous)
                .strokeBorder(Self.coral.opacity(0.32), lineWidth: 1)
            Image(systemName: symbol)
                .font(.system(size: 15 * scale, weight: .semibold))
                .foregroundStyle(Self.coral)
        }
        .frame(width: 34 * scale, height: 34 * scale)
        .accessibilityHidden(true)
    }

    private var displayLabel: some View {
        HStack(spacing: 4.5 * scale) {
            Image(systemName: "display")
                .font(.system(size: 10 * scale, weight: .medium))
                .foregroundStyle(Self.secondaryInk.opacity(0.85))
                .accessibilityHidden(true)
            Text(displayName)
                .font(.system(size: 11.5 * scale, weight: .medium))
                .foregroundStyle(Self.secondaryInk)
                .lineLimit(1)
                .truncationMode(.tail)
        }
    }

    private func detailPill(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 10.5 * scale, weight: .semibold))
            .foregroundStyle(Self.subtleInk)
            .lineLimit(1)
            .padding(.horizontal, 7.5 * scale)
            .padding(.vertical, 2.5 * scale)
            .background(Color.white.opacity(0.08), in: Capsule(style: .continuous))
            .overlay(
                Capsule(style: .continuous)
                    .strokeBorder(Color.white.opacity(0.11), lineWidth: 1)
            )
            .fixedSize()
    }

    private var backdrop: some View {
        ZStack {
            SmartHUDVisualEffect(cornerRadius: cornerRadius)

            cardShape.fill(
                LinearGradient(
                    colors: [
                        Self.graphite.opacity(0.84),
                        Self.obsidian.opacity(0.90)
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
            )

            cardShape.fill(
                RadialGradient(
                    stops: [
                        .init(color: Self.coral.opacity(0.16), location: 0),
                        .init(color: Self.warmGlint.opacity(0.06), location: 0.42),
                        .init(color: .clear, location: 1)
                    ],
                    center: UnitPoint(x: 0.09, y: 0.06),
                    startRadius: 0,
                    endRadius: 190 * scale
                )
            )

            cardShape.fill(
                LinearGradient(
                    colors: [Color.white.opacity(0.08), .clear],
                    startPoint: .top,
                    endPoint: UnitPoint(x: 0.5, y: 0.34)
                )
            )
        }
        .clipShape(cardShape)
    }

    private var borderOverlay: some View {
        cardShape.strokeBorder(
            LinearGradient(
                colors: [
                    Color.white.opacity(0.24),
                    Color.white.opacity(0.09),
                    Color.white.opacity(0.06)
                ],
                startPoint: .top,
                endPoint: .bottom
            ),
            lineWidth: 1
        )
    }
}

private struct SmartHUDSlider: View {
    let value: Int
    let scale: CGFloat
    let isEnabled: Bool
    let isDragging: Bool
    let accessibilityLabel: String
    let onChange: (Int) -> Void
    let onDragChanged: (Bool) -> Void

    @State private var isHovering = false
    @State private var localDragActive = false

    private static let coral = Color(red: 255 / 255, green: 101 / 255, blue: 79 / 255)      // #FF654F
    private static let warmGlint = Color(red: 255 / 255, green: 213 / 255, blue: 159 / 255) // #FFD59F
    private static let ink = Color(red: 247 / 255, green: 247 / 255, blue: 245 / 255)       // #F7F7F5

    private var active: Bool { isDragging || localDragActive }
    private var fraction: CGFloat { CGFloat(min(100, max(0, value))) / 100.0 }

    var body: some View {
        let trackHeight = 6 * scale
        let baseThumb = 16 * scale
        let thumbDiameter = (active ? baseThumb * 1.12 : (isHovering && isEnabled ? baseThumb * 1.06 : baseThumb))
        let hitHeight = max(22, 22 * scale)

        GeometryReader { geo in
            let width = max(1, geo.size.width)
            let travel = max(0, width - baseThumb)
            let thumbCenterX = baseThumb / 2 + travel * fraction
            let fillWidth = max(fraction > 0 ? trackHeight : 0, min(width, thumbCenterX))

            ZStack(alignment: .leading) {
                Capsule(style: .continuous)
                    .fill(Color.white.opacity(0.13))
                    .overlay(
                        Capsule(style: .continuous)
                            .strokeBorder(Color.white.opacity(0.07), lineWidth: 0.75)
                    )
                    .frame(height: trackHeight)

                Capsule(style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [Self.warmGlint, Self.coral],
                            startPoint: .leading,
                            endPoint: .trailing
                        )
                    )
                    .frame(width: fillWidth, height: trackHeight)
                    .shadow(color: Self.coral.opacity(active ? 0.52 : 0.30), radius: 5, x: 0, y: 0)

                Circle()
                    .fill(
                        LinearGradient(
                            colors: [Self.ink, Color(white: 0.92)],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                    .overlay(
                        Circle()
                            .strokeBorder(
                                Self.coral.opacity(active ? 0.90 : (isHovering && isEnabled ? 0.65 : 0.38)),
                                lineWidth: active ? 2.0 : 1.25
                            )
                    )
                    .frame(width: thumbDiameter, height: thumbDiameter)
                    .shadow(color: .black.opacity(0.42), radius: active ? 5 : 3, x: 0, y: 1.5)
                    .position(x: thumbCenterX, y: hitHeight / 2)
                    .animation(.easeOut(duration: 0.12), value: active)
                    .animation(.easeOut(duration: 0.12), value: isHovering)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { gesture in
                        guard isEnabled else { return }
                        if !localDragActive {
                            localDragActive = true
                            onDragChanged(true)
                        }
                        let raw = (gesture.location.x - baseThumb / 2) / max(1, travel)
                        let percent = Int((min(1, max(0, raw)) * 100).rounded())
                        onChange(percent)
                    }
                    .onEnded { _ in
                        guard localDragActive else { return }
                        localDragActive = false
                        onDragChanged(false)
                    }
            )
            .onHover { hovering in
                isHovering = hovering
            }
        }
        .frame(height: hitHeight)
        .opacity(isEnabled ? 1.0 : 0.88)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityLabel)
        .accessibilityValue("\(value) percent")
        .accessibilityAdjustableAction { direction in
            guard isEnabled else { return }
            switch direction {
            case .increment:
                onChange(min(100, value + 5))
            case .decrement:
                onChange(max(0, value - 5))
            @unknown default:
                break
            }
        }
    }
}

private struct SmartHUDVisualEffect: NSViewRepresentable {
    let cornerRadius: CGFloat

    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = .hudWindow
        view.blendingMode = .behindWindow
        view.state = .active
        view.appearance = NSAppearance(named: .darkAqua)
        view.wantsLayer = true
        view.layer?.cornerRadius = cornerRadius
        view.layer?.cornerCurve = .continuous
        view.layer?.masksToBounds = true
        return view
    }

    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {
        nsView.state = .active
        nsView.appearance = NSAppearance(named: .darkAqua)
        nsView.layer?.cornerRadius = cornerRadius
        nsView.layer?.cornerCurve = .continuous
        nsView.layer?.masksToBounds = true
    }
}
