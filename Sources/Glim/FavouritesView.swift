import SwiftUI
import UniformTypeIdentifiers

// MARK: - Formatting & Styling Helpers

enum FavouriteFormatting {
    static func title(for code: Int, mappings: [Int: Mapping]) -> String {
        mappings[code]?.name ?? Hardware.names[code] ?? Hardware.hex(code)
    }

    static func value(
        code: Int,
        raw: Int,
        readings: [Int: Reading],
        mappings: [Int: Mapping],
        muteEncoding: MuteEncoding?
    ) -> String {
        if code == 0x0C {
            return Hardware.displayValue(code, raw, step: readings[0x0B]?.value)
        }
        if Hardware.continuous.contains(code) {
            if let max = readings[code]?.max, max > 0 {
                return max == 100 ? "\(raw)%" : "\(raw) / \(max)"
            }
            return String(raw)
        }
        return Hardware.label(code, raw, muteEncoding: muteEncoding, mapping: mappings[code])
    }

    static func sortedCodes(_ values: [Int: Int]) -> [Int] {
        values.keys.sorted { a, b in
            let rankA = a == 0x10 ? 0 : a == 0x12 ? 1 : 2
            let rankB = b == 0x10 ? 0 : b == 0x12 ? 1 : 2
            if rankA != rankB { return rankA < rankB }
            return a < b
        }
    }

    static func extraCodes(in profile: Profile) -> [Int] {
        (profile.actions ?? [:]).keys
            .filter { $0 != 0x10 && $0 != 0x12 }
            .sorted()
    }

    static func style(for id: Int) -> (symbol: String, color: Color) {
        switch id {
        case 1: return ("scope", mint)
        case 2: return ("book.fill", gold)
        case 3: return ("moon.stars.fill", .purple)
        case 4: return ("film", coral)
        case 5: return ("camera.fill", sky)
        case 6: return ("sparkles", GlimTheme.rose)
        case 7: return ("sun.horizon.fill", .orange)
        case 8: return ("paintpalette.fill", Color(red: 0.42, green: 0.78, blue: 0.96))
        case 9: return ("bookmark.fill", mint)
        default: return ("bookmark.fill", sky)
        }
    }

    static func realSlot(for profileID: Int, in profiles: [Profile]) -> Int? {
        guard let index = profiles.firstIndex(where: { $0.id == profileID }) else { return nil }
        return index + 1
    }

    static func isCustom(_ profile: Profile) -> Bool {
        profile.id > 4
    }
}

// MARK: - Favourite Tile

struct FavouriteTile: View {
    let profile: Profile
    let slot: Int
    let isFocusedMatch: Bool
    let isBusyOrLocked: Bool
    let isDisplayMissing: Bool
    let isFiltering: Bool
    let canReorder: Bool
    let canMoveEarlier: Bool
    let canMoveLater: Bool
    @Binding var draggingID: Int?
    @Binding var dropTargetID: Int?
    let onApply: () -> Void
    let onEdit: () -> Void
    let onDelete: (() -> Void)?
    let onMoveEarlier: () -> Void
    let onMoveLater: () -> Void
    let onDropMove: (Int, Int) -> Void

    @ObservedObject private var smart = SmartSettings.shared
    @State private var isHovering = false
    @State private var isHoveringGrip = false

    private var slotShortcut: String {
        smart.displayString(for: SmartSettings.favouriteKey(slot))
    }

    private var slotSpokenShortcut: String {
        smart.spokenString(for: SmartSettings.favouriteKey(slot))
    }

    private var style: (symbol: String, color: Color) {
        FavouriteFormatting.style(for: profile.id)
    }

    private var extraCount: Int {
        FavouriteFormatting.extraCodes(in: profile).count
    }

    private var isDropTarget: Bool {
        canReorder && dropTargetID == profile.id && draggingID != profile.id
    }

    private var subtitle: String {
        var parts = ["\(profile.brightness)%"]
        if let contrast = profile.contrast {
            parts.append("Contrast \(contrast)%")
        }
        return parts.joined(separator: " · ")
    }

    private var cardAccessibilityLabel: String {
        var parts = [profile.name, "\(profile.brightness) percent"]
        if let contrast = profile.contrast {
            parts.append("contrast \(contrast) percent")
        }
        if extraCount > 0 {
            parts.append("\(extraCount) extra setting\(extraCount == 1 ? "" : "s")")
        }
        parts.append("shortcut \(slotSpokenShortcut)")
        return parts.joined(separator: ", ")
    }

    private let cardShape = RoundedRectangle(cornerRadius: 11, style: .continuous)

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                dragGrip

                Button(action: onApply) {
                    HStack(spacing: 9) {
                        ZStack {
                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                .fill(style.color.opacity(0.15))
                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                .strokeBorder(style.color.opacity(0.26), lineWidth: 1)
                            Image(systemName: style.symbol)
                                .font(.system(size: 11.5, weight: .semibold))
                                .foregroundStyle(style.color)
                        }
                        .frame(width: 24, height: 24)
                        .accessibilityHidden(true)

                        Text(profile.name)
                            .font(.system(size: 13.5, weight: .semibold))
                            .foregroundStyle(GlimTheme.ink)
                            .lineLimit(1)
                            .truncationMode(.tail)

                        Spacer(minLength: 4)

                        ShortcutBadge(label: slotShortcut)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(isBusyOrLocked)
                .accessibilityLabel(cardAccessibilityLabel)
                .accessibilityHint(isBusyOrLocked ? "Scan or wait for current action to finish" : "Applies \(profile.name)")
            }

            HStack(spacing: 6) {
                HStack(spacing: 5) {
                    Text(subtitle)
                        .font(.system(size: 11.5, weight: .medium).monospacedDigit())
                        .foregroundStyle(GlimTheme.muted)
                        .lineLimit(1)
                        .truncationMode(.tail)

                    if extraCount > 0 {
                        Text("+\(extraCount)")
                            .font(.system(size: 10, weight: .semibold).monospacedDigit())
                            .foregroundStyle(sky)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1.5)
                            .background(sky.opacity(0.12), in: Capsule(style: .continuous))
                            .overlay(Capsule(style: .continuous).strokeBorder(sky.opacity(0.26), lineWidth: 1))
                            .fixedSize()
                            .help("\(extraCount) extra captured setting\(extraCount == 1 ? "" : "s")")
                    }
                }

                Spacer(minLength: 4)

                HStack(spacing: 2) {
                    tileIconButton(
                        symbol: "chevron.left",
                        label: "Move \(profile.name) earlier",
                        help: isFiltering ? "Clear search to reorder" : "Move earlier",
                        disabled: !canReorder || !canMoveEarlier,
                        action: onMoveEarlier
                    )
                    tileIconButton(
                        symbol: "chevron.right",
                        label: "Move \(profile.name) later",
                        help: isFiltering ? "Clear search to reorder" : "Move later",
                        disabled: !canReorder || !canMoveLater,
                        action: onMoveLater
                    )
                    tileIconButton(
                        symbol: "pencil",
                        label: "Edit \(profile.name)",
                        help: "Edit mode",
                        disabled: isDisplayMissing,
                        action: onEdit
                    )
                    if let onDelete {
                        tileIconButton(
                            symbol: "trash",
                            label: "Delete \(profile.name)",
                            help: "Delete custom mode",
                            tint: coral,
                            disabled: isDisplayMissing,
                            action: onDelete
                        )
                    }
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 11)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background {
            ZStack {
                cardShape.fill(isDropTarget ? sky.opacity(0.12) : GlimTheme.surface)
                if isHovering {
                    cardShape.fill(Color.white.opacity(0.03))
                }
                RadialGradient(
                    stops: [
                        .init(color: style.color.opacity(isHovering ? 0.11 : 0.065), location: 0),
                        .init(color: .clear, location: 1)
                    ],
                    center: UnitPoint(x: 0.08, y: 0.10),
                    startRadius: 0,
                    endRadius: 150
                )
            }
            .clipShape(cardShape)
        }
        .overlay {
            cardShape.strokeBorder(
                isDropTarget
                    ? sky.opacity(0.85)
                    : isFocusedMatch
                        ? coral.opacity(0.75)
                        : isHovering
                            ? GlimTheme.strokeHover
                            : stroke,
                lineWidth: isDropTarget ? 1.5 : 1
            )
        }
        .onHover { isHovering = $0 }
        .animation(.easeOut(duration: 0.13), value: isHovering)
        .animation(.easeOut(duration: 0.12), value: isDropTarget)
        .onDrop(
            of: [FavouriteDrag.type],
            delegate: FavouriteDropDelegate(
                targetID: profile.id,
                canReorder: canReorder,
                draggingID: $draggingID,
                dropTargetID: $dropTargetID,
                onDropMove: onDropMove
            )
        )
        .onDisappear {
            if draggingID == profile.id { draggingID = nil }
            if dropTargetID == profile.id { dropTargetID = nil }
        }
        .contextMenu {
            Button {
                onApply()
            } label: {
                Label("Apply \(profile.name)", systemImage: "play.fill")
            }
            .disabled(isBusyOrLocked)

            Divider()

            Button(action: onMoveEarlier) {
                Label("Move earlier", systemImage: "arrow.left")
            }
            .disabled(!canReorder || !canMoveEarlier)

            Button(action: onMoveLater) {
                Label("Move later", systemImage: "arrow.right")
            }
            .disabled(!canReorder || !canMoveLater)

            Button(action: onEdit) {
                Label("Edit…", systemImage: "pencil")
            }
            .disabled(isDisplayMissing)

            if let onDelete {
                Divider()
                Button(role: .destructive, action: onDelete) {
                    Label("Delete…", systemImage: "trash")
                }
                .disabled(isDisplayMissing)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityAction(named: Text("Move earlier")) {
            if canReorder && canMoveEarlier { onMoveEarlier() }
        }
        .accessibilityAction(named: Text("Move later")) {
            if canReorder && canMoveLater { onMoveLater() }
        }
    }

    @ViewBuilder
    private var dragGrip: some View {
        let grip = Image(systemName: "line.3.horizontal")
            .font(.system(size: 11, weight: .semibold))
            .foregroundStyle(
                canReorder
                    ? (isHoveringGrip ? GlimTheme.ink : GlimTheme.muted.opacity(0.65))
                    : GlimTheme.muted.opacity(0.22)
            )
            .frame(width: 16, height: 24)
            .background(
                RoundedRectangle(cornerRadius: 5, style: .continuous)
                    .fill(Color.white.opacity(canReorder && isHoveringGrip ? 0.08 : 0))
            )
            .contentShape(Rectangle())
            .onHover { isHoveringGrip = $0 }
            .help(canReorder ? "Drag to reorder" : isFiltering ? "Clear search to reorder" : "Reordering unavailable")
            .accessibilityHidden(true)

        if canReorder {
            grip.onDrag {
                draggingID = profile.id
                return FavouriteDrag.itemProvider(for: profile.id)
            } preview: {
                dragPreview
            }
        } else {
            grip
        }
    }

    private var dragPreview: some View {
        HStack(spacing: 8) {
            Image(systemName: style.symbol)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(style.color)
            Text(profile.name)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(GlimTheme.ink)
            ShortcutBadge(label: slotShortcut)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(GlimTheme.popover, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(GlimTheme.strokeHover, lineWidth: 1))
        .preferredColorScheme(.dark)
    }

    private func tileIconButton(
        symbol: String,
        label: String,
        help: String,
        tint: Color = GlimTheme.muted,
        disabled: Bool,
        action: @escaping () -> Void
    ) -> some View {
        TileIconButton(symbol: symbol, label: label, help: help, tint: tint, action: action)
            .disabled(disabled)
    }
}

private struct TileIconButton: View {
    let symbol: String
    let label: String
    let help: String
    let tint: Color
    let action: () -> Void

    @Environment(\.isEnabled) private var isEnabled
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 10.5, weight: .semibold))
                .foregroundStyle(
                    hovering && isEnabled
                        ? (tint == GlimTheme.muted ? GlimTheme.ink : tint)
                        : tint.opacity(isEnabled ? 0.78 : 0.25)
                )
                .frame(width: 22, height: 22)
                .background(
                    Circle().fill(Color.white.opacity(hovering && isEnabled ? 0.09 : 0))
                )
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .help(help)
        .accessibilityLabel(label)
    }
}

// MARK: - Drag & Drop Delegate

private enum FavouriteDrag {
    static let type: UTType = UTType(
        tag: "application/x-glim-favourite-id",
        tagClass: .mimeType,
        conformingTo: .data
    ) ?? UTType(exportedAs: "local.glim.monitor.favourite-id", conformingTo: .data)

    private static let processToken = UUID()

    private struct Payload: Codable {
        let id: Int
        let token: UUID
    }

    static func itemProvider(for profileID: Int) -> NSItemProvider {
        let provider = NSItemProvider()
        let data = try? JSONEncoder().encode(Payload(id: profileID, token: processToken))
        provider.registerDataRepresentation(for: type, visibility: .ownProcess) { completion in
            completion(data, nil)
            return nil
        }
        return provider
    }

    static func decode(_ data: Data) -> Int? {
        guard let payload = try? JSONDecoder().decode(Payload.self, from: data),
              payload.token == processToken else {
            return nil
        }
        return payload.id
    }
}

private struct FavouriteDropDelegate: DropDelegate {
    let targetID: Int
    let canReorder: Bool
    @Binding var draggingID: Int?
    @Binding var dropTargetID: Int?
    let onDropMove: (Int, Int) -> Void

    func validateDrop(info: DropInfo) -> Bool {
        canReorder && info.hasItemsConforming(to: [FavouriteDrag.type])
    }

    func dropEntered(info: DropInfo) {
        guard canReorder,
              info.hasItemsConforming(to: [FavouriteDrag.type]),
              draggingID != targetID else { return }
        dropTargetID = targetID
    }

    func dropExited(info: DropInfo) {
        if dropTargetID == targetID {
            dropTargetID = nil
        }
    }

    func dropUpdated(info: DropInfo) -> DropProposal? {
        guard canReorder, info.hasItemsConforming(to: [FavouriteDrag.type]) else {
            return DropProposal(operation: .forbidden)
        }
        return DropProposal(operation: .move)
    }

    func performDrop(info: DropInfo) -> Bool {
        draggingID = nil
        dropTargetID = nil
        guard canReorder,
              let provider = info.itemProviders(for: [FavouriteDrag.type]).first,
              provider.hasItemConformingToTypeIdentifier(FavouriteDrag.type.identifier) else {
            return false
        }

        let targetID = self.targetID
        let onDropMove = self.onDropMove
        _ = provider.loadDataRepresentation(for: FavouriteDrag.type) { data, _ in
            guard let data,
                  let fromID = FavouriteDrag.decode(data),
                  fromID != targetID else { return }
            DispatchQueue.main.async {
                onDropMove(fromID, targetID)
            }
        }
        return true
    }
}

// MARK: - Snapshot Sheet

struct SnapshotSheet: View {
    @ObservedObject var store: Store
    @ObservedObject private var smart = SmartSettings.shared
    @Environment(\.dismiss) private var dismiss
    @FocusState private var nameFocused: Bool
    @State private var name = ""
    @State private var saveError: String?

    private var trimmedName: String {
        name.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var snapshotRows: [(code: Int, raw: Int, title: String, formatted: String)] {
        let values = store.snapshotValues
        return FavouriteFormatting.sortedCodes(values).compactMap { code in
            guard let raw = values[code] else { return nil }
            let label = FavouriteFormatting.title(for: code, mappings: store.mappings)
            let formatted = FavouriteFormatting.value(
                code: code,
                raw: raw,
                readings: store.readings,
                mappings: store.mappings,
                muteEncoding: store.cache.muteEncoding
            )
            return (code: code, raw: raw, title: label, formatted: formatted)
        }
    }

    private var activeError: String? {
        saveError ?? store.snapshotIssue
    }

    private var nextSlotLabel: String? {
        let next = store.profiles.count + 1
        return next <= 9 ? smart.displayString(for: SmartSettings.favouriteKey(next)) : nil
    }

    private var nextSlotSpokenLabel: String {
        let next = min(9, max(1, store.profiles.count + 1))
        return smart.spokenString(for: SmartSettings.favouriteKey(next))
    }

    private var canSave: Bool {
        !trimmedName.isEmpty && store.snapshotIssue == nil && !store.occupied && !snapshotRows.isEmpty
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            header

            sourceNotice

            VStack(alignment: .leading, spacing: 6) {
                Text("Mode name")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(GlimTheme.muted)
                TextField("e.g. Late night, Coding, Reference", text: $name)
                    .textFieldStyle(.plain)
                    .font(.system(size: 13.5))
                    .foregroundStyle(GlimTheme.ink)
                    .padding(.horizontal, 11)
                    .padding(.vertical, 8)
                    .background(GlimTheme.field, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .strokeBorder(nameFocused ? sky.opacity(0.65) : GlimTheme.stroke, lineWidth: 1)
                    )
                    .focused($nameFocused)
                    .onChange(of: name) {
                        if saveError != nil { saveError = nil }
                    }
                    .accessibilityLabel("Snapshot mode name")
            }

            previewSection

            if let error = activeError {
                HStack(alignment: .top, spacing: 8) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.system(size: 12))
                        .foregroundStyle(coral)
                        .padding(.top, 1)
                    Text(error)
                        .font(.system(size: 12))
                        .foregroundStyle(GlimTheme.ink)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 11)
                .padding(.vertical, 8)
                .background(coral.opacity(0.11), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(coral.opacity(0.32), lineWidth: 1))
                .accessibilityElement(children: .combine)
                .accessibilityLabel("Error: \(error)")
            }

            HStack(spacing: 10) {
                Spacer()
                Button("Cancel") {
                    store.snapshotOpen = false
                    dismiss()
                }
                .buttonStyle(GlimButtonStyle(.secondary))
                .keyboardShortcut(.cancelAction)

                Button("Save snapshot") {
                    save()
                }
                .buttonStyle(GlimButtonStyle(.primary))
                .keyboardShortcut(.defaultAction)
                .disabled(!canSave)
            }
        }
        .padding(22)
        .frame(width: 400)
        .background(GlimTheme.popover)
        .preferredColorScheme(.dark)
        .onAppear {
            saveError = nil
            nameFocused = true
        }
        .onExitCommand {
            store.snapshotOpen = false
            dismiss()
        }
    }

    private var header: some View {
        HStack(spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(sky.opacity(0.15))
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .strokeBorder(sky.opacity(0.28), lineWidth: 1)
                Image(systemName: "camera.fill")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(sky)
            }
            .frame(width: 34, height: 34)
            .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 2) {
                Text("Save snapshot")
                    .font(.headline)
                    .foregroundStyle(GlimTheme.ink)
                Text("Store current display settings as a favourite mode")
                    .font(.caption)
                    .foregroundStyle(GlimTheme.muted)
            }

            Spacer(minLength: 4)

            if let slotLabel = nextSlotLabel {
                ShortcutBadge(label: slotLabel)
                    .help("Shortcut assigned to this new favourite")
                    .accessibilityLabel("Will be placed at \(nextSlotSpokenLabel)")
            }
        }
    }

    private var sourceNotice: some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: "info.circle.fill")
                .font(.system(size: 12))
                .foregroundStyle(sky)
                .padding(.top, 1)
                .accessibilityHidden(true)
            Text("Source: last known applied values. Press Scan first if you changed settings on the monitor.")
                .font(.system(size: 11.5))
                .foregroundStyle(GlimTheme.muted)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 11)
        .padding(.vertical, 8)
        .background(sky.opacity(0.08), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(sky.opacity(0.22), lineWidth: 1))
    }

    private var previewSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Settings to capture")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(GlimTheme.muted)
                Spacer()
                Text("\(snapshotRows.count) setting\(snapshotRows.count == 1 ? "" : "s")")
                    .font(.system(size: 11, weight: .semibold).monospacedDigit())
                    .foregroundStyle(snapshotRows.isEmpty ? GlimTheme.muted : GlimTheme.ink)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 2)
                    .background(Color.white.opacity(0.07), in: Capsule(style: .continuous))
                    .accessibilityLabel("\(snapshotRows.count) setting\(snapshotRows.count == 1 ? "" : "s") to capture")
            }

            if snapshotRows.isEmpty {
                HStack(spacing: 8) {
                    Image(systemName: "slider.horizontal.3")
                        .foregroundStyle(GlimTheme.muted)
                    Text("No captured settings available.")
                        .font(.callout)
                        .foregroundStyle(GlimTheme.muted)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(12)
                .background(GlimTheme.surface, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(GlimTheme.stroke, lineWidth: 1))
            } else {
                let list = VStack(spacing: 0) {
                    ForEach(Array(snapshotRows.enumerated()), id: \.element.code) { index, row in
                        let (symbol, accent) = controlStyle(row.code)
                        HStack(spacing: 10) {
                            Image(systemName: symbol)
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(accent)
                                .frame(width: 18)
                                .accessibilityHidden(true)

                            Text(row.title)
                                .font(.system(size: 12.5, weight: .medium))
                                .foregroundStyle(GlimTheme.ink)
                                .lineLimit(1)

                            Text(Hardware.hex(row.code))
                                .font(.system(size: 10.5).monospaced())
                                .foregroundStyle(GlimTheme.muted.opacity(0.75))

                            Spacer(minLength: 6)

                            Text(row.formatted)
                                .font(.system(size: 12.5, weight: .semibold).monospacedDigit())
                                .foregroundStyle(GlimTheme.ink)
                                .lineLimit(1)
                        }
                        .padding(.horizontal, 11)
                        .padding(.vertical, 7)
                        .accessibilityElement(children: .combine)
                        .accessibilityLabel("\(row.title), \(row.formatted)")

                        if index < snapshotRows.count - 1 {
                            Divider()
                                .background(GlimTheme.divider)
                                .padding(.leading, 39)
                        }
                    }
                }

                Group {
                    if snapshotRows.count > 6 {
                        ScrollView {
                            list
                        }
                        .frame(maxHeight: 210)
                    } else {
                        list
                    }
                }
                .background(GlimTheme.surface, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(GlimTheme.stroke, lineWidth: 1))
            }
        }
    }

    private func save() {
        guard !trimmedName.isEmpty else {
            saveError = "Enter a name for this favourite mode."
            return
        }
        if let error = store.saveSnapshot(name: trimmedName) {
            saveError = error
        } else {
            saveError = nil
        }
    }
}

// MARK: - Editor Sheet

struct Editor: View {
    @State var profile: Profile
    let originalName: String
    let slot: Int
    let readings: [Int: Reading]
    let mappings: [Int: Mapping]
    let muteEncoding: MuteEncoding?
    let save: (Profile) -> Void
    let delete: (() -> Void)?

    @ObservedObject private var smart = SmartSettings.shared
    @Environment(\.dismiss) private var dismiss
    @State private var confirmDelete = false
    @State private var hoveringDelete = false

    private var slotShortcut: String {
        smart.displayString(for: SmartSettings.favouriteKey(slot))
    }

    private var slotSpokenShortcut: String {
        smart.spokenString(for: SmartSettings.favouriteKey(slot))
    }

    init(
        profile: Profile,
        slot: Int? = nil,
        readings: [Int: Reading] = [:],
        mappings: [Int: Mapping] = [:],
        muteEncoding: MuteEncoding? = nil,
        save: @escaping (Profile) -> Void,
        delete: (() -> Void)? = nil
    ) {
        _profile = State(initialValue: profile)
        self.originalName = profile.name
        self.slot = slot ?? max(1, min(9, profile.id))
        self.readings = readings
        self.mappings = mappings
        self.muteEncoding = muteEncoding
        self.save = save
        self.delete = delete
    }

    private var style: (symbol: String, color: Color) {
        FavouriteFormatting.style(for: profile.id)
    }

    private var extraCodes: [Int] {
        FavouriteFormatting.extraCodes(in: profile)
    }

    private var trimmedName: String {
        profile.name.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 12) {
                ZStack {
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .fill(style.color.opacity(0.15))
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .strokeBorder(style.color.opacity(0.28), lineWidth: 1)
                    Image(systemName: style.symbol)
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(style.color)
                }
                .frame(width: 34, height: 34)
                .accessibilityHidden(true)

                VStack(alignment: .leading, spacing: 2) {
                    Text("Edit favourite")
                        .font(.headline)
                        .foregroundStyle(GlimTheme.ink)
                    Text(FavouriteFormatting.isCustom(profile) ? "Custom mode" : "Built-in slot")
                        .font(.caption)
                        .foregroundStyle(GlimTheme.muted)
                }

                Spacer(minLength: 4)

                ShortcutBadge(label: slotShortcut)
                    .accessibilityLabel("Shortcut \(slotSpokenShortcut)")
            }

            VStack(alignment: .leading, spacing: 6) {
                Text("Mode name")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(GlimTheme.muted)
                TextField("Mode name", text: $profile.name)
                    .textFieldStyle(.plain)
                    .font(.system(size: 13.5))
                    .foregroundStyle(GlimTheme.ink)
                    .padding(.horizontal, 11)
                    .padding(.vertical, 8)
                    .background(GlimTheme.field, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(GlimTheme.stroke, lineWidth: 1))
            }

            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Label("Brightness", systemImage: "sun.max.fill")
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(GlimTheme.ink)
                    Spacer()
                    Text("\(profile.brightness)%")
                        .font(.system(size: 12.5, weight: .semibold).monospacedDigit())
                        .foregroundStyle(GlimTheme.ink)
                    Stepper("Brightness", value: $profile.brightness, in: 0...100)
                        .labelsHidden()
                        .controlSize(.small)
                }
                Slider(
                    value: Binding(get: { Double(profile.brightness) }, set: { profile.brightness = Int($0.rounded()) }),
                    in: 0...100,
                    step: 1
                )
                .tint(gold)
            }
            .padding(12)
            .background(GlimTheme.surface, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(GlimTheme.stroke, lineWidth: 1))

            VStack(alignment: .leading, spacing: 10) {
                Toggle(
                    isOn: Binding(
                        get: { profile.contrast != nil },
                        set: { profile.contrast = $0 ? 50 : nil }
                    )
                ) {
                    Label("Set contrast", systemImage: "circle.lefthalf.filled")
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(GlimTheme.ink)
                }
                .toggleStyle(.switch)
                .controlSize(.small)

                if let c = profile.contrast {
                    HStack {
                        Text("Contrast level")
                            .font(.caption)
                            .foregroundStyle(GlimTheme.muted)
                        Spacer()
                        Text("\(c)%")
                            .font(.system(size: 12.5, weight: .semibold).monospacedDigit())
                            .foregroundStyle(GlimTheme.ink)
                        Stepper(
                            "Contrast",
                            value: Binding(get: { profile.contrast ?? c }, set: { profile.contrast = $0 }),
                            in: 0...100
                        )
                        .labelsHidden()
                        .controlSize(.small)
                    }
                    Slider(
                        value: Binding(get: { Double(profile.contrast ?? c) }, set: { profile.contrast = Int($0.rounded()) }),
                        in: 0...100,
                        step: 1
                    )
                    .tint(sky)
                }
            }
            .padding(12)
            .background(GlimTheme.surface, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(GlimTheme.stroke, lineWidth: 1))

            if !extraCodes.isEmpty {
                preservedExtrasSection
            }

            HStack(spacing: 10) {
                if FavouriteFormatting.isCustom(profile), delete != nil {
                    Button {
                        confirmDelete = true
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "trash")
                                .font(.system(size: 12, weight: .semibold))
                            Text("Delete…")
                                .font(.system(size: 13, weight: .medium))
                        }
                        .foregroundStyle(coral)
                        .padding(.horizontal, 13)
                        .frame(minHeight: 34)
                        .background(coral.opacity(hoveringDelete ? 0.18 : 0.11), in: Capsule(style: .continuous))
                        .overlay(Capsule(style: .continuous).strokeBorder(coral.opacity(hoveringDelete ? 0.48 : 0.28), lineWidth: 1))
                        .contentShape(Capsule(style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .onHover { hoveringDelete = $0 }
                    .accessibilityLabel("Delete \(originalName)")
                }

                Spacer()

                Button("Cancel") { dismiss() }
                    .buttonStyle(GlimButtonStyle(.secondary))
                    .keyboardShortcut(.cancelAction)

                Button("Save") {
                    var updated = profile
                    updated.name = trimmedName
                    save(updated)
                    dismiss()
                }
                .buttonStyle(GlimButtonStyle(.primary))
                .keyboardShortcut(.defaultAction)
                .disabled(trimmedName.isEmpty)
            }
        }
        .padding(22)
        .frame(width: 372)
        .background(GlimTheme.popover)
        .preferredColorScheme(.dark)
        .alert("Delete “\(originalName)”?", isPresented: $confirmDelete) {
            Button("Delete", role: .destructive) {
                delete?()
                dismiss()
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This removes the custom favourite mode at \(slotShortcut). Your monitor settings won’t change.")
        }
    }

    private var preservedExtrasSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("Preserved extra settings")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(GlimTheme.muted)
                Spacer()
                Text("\(extraCodes.count)")
                    .font(.system(size: 10.5, weight: .semibold).monospacedDigit())
                    .foregroundStyle(sky)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 1.5)
                    .background(sky.opacity(0.12), in: Capsule(style: .continuous))
            }

            let list = VStack(spacing: 0) {
                ForEach(Array(extraCodes.enumerated()), id: \.element) { index, code in
                    if let raw = profile.actions?[code] {
                        let (symbol, accent) = controlStyle(code)
                        let title = FavouriteFormatting.title(for: code, mappings: mappings)
                        let formatted = FavouriteFormatting.value(
                            code: code,
                            raw: raw,
                            readings: readings,
                            mappings: mappings,
                            muteEncoding: muteEncoding
                        )
                        HStack(spacing: 8) {
                            Image(systemName: symbol)
                                .font(.system(size: 10.5, weight: .semibold))
                                .foregroundStyle(accent)
                                .frame(width: 16)
                                .accessibilityHidden(true)
                            Text(title)
                                .font(.system(size: 12, weight: .medium))
                                .foregroundStyle(GlimTheme.ink)
                                .lineLimit(1)
                            Spacer(minLength: 4)
                            Text(formatted)
                                .font(.system(size: 12, weight: .semibold).monospacedDigit())
                                .foregroundStyle(GlimTheme.muted)
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)

                        if index < extraCodes.count - 1 {
                            Divider()
                                .background(GlimTheme.divider)
                                .padding(.leading, 34)
                        }
                    }
                }
            }

            Group {
                if extraCodes.count > 4 {
                    ScrollView { list }
                        .frame(maxHeight: 132)
                } else {
                    list
                }
            }
            .background(GlimTheme.surface, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(GlimTheme.stroke, lineWidth: 1))

            Text("These captured settings stay unchanged when you save.")
                .font(.caption2)
                .foregroundStyle(GlimTheme.muted.opacity(0.85))
        }
    }
}

// MARK: - Shared Shortcut Badge

struct ShortcutBadge: View {
    let label: String

    var body: some View {
        Text(label)
            .font(.system(size: 11, weight: .medium))
            .monospacedDigit()
            .foregroundStyle(.secondary)
            .padding(.horizontal, 6)
            .padding(.vertical, 3)
            .background(.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 4, style: .continuous))
            .fixedSize()
    }
}
