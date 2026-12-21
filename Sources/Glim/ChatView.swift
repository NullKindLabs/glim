import SwiftUI

struct ChatView: View {
    @ObservedObject var store: Store
    @FocusState private var composerFocused: Bool
    @State private var settingsOpen = false
    @State private var apiKey = ""
    @State private var settingsNote = ""
    @State private var hasOpenAIKey = false
    @State private var cliPath: String?

    private let suggestions: [(title: String, prompt: String, symbol: String, isLocal: Bool)] = [
        (Advisor.whatCanYouDoPrompt, Advisor.whatCanYouDoPrompt, "sparkles", true),
        ("Explain my settings", "Explain my current display settings", "info.circle", false),
        ("Night reading setup", "Suggest a comfortable setup for night reading", "moon.stars", false),
        ("Why is brightness locked?", "Why might DDC brightness be locked?", "lock.open", false)
    ]

    private var trimmedDraft: String {
        store.chatDraft.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var controlSummary: String? {
        guard !store.id.isEmpty else { return nil }
        if store.readings.isEmpty { return "Not scanned" }
        let count = SliderDescriptor.available(
            readings: store.readings,
            mappings: store.mappings,
            missed: store.cache.missed,
            caps: store.caps,
            muteEncoding: store.cache.muteEncoding
        ).count
        return "\(count) control\(count == 1 ? "" : "s")"
    }

    private var canUndoWithShortcut: Bool {
        store.lastUndoableBatchMessageID != nil && !store.occupied && (!composerFocused || store.chatDraft.isEmpty)
    }

    var body: some View {
        GeometryReader { geo in
            let compact = geo.size.width < 760
            VStack(spacing: 0) {
                header(compact: compact, width: geo.size.width)
                Divider()
                displayBar(compact: compact)
                Divider()
                conversation(compact: compact)
                Divider()
                composer(compact: compact)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(ChatPalette.canvas)
            .background {
                // Hidden shortcut bindings for ⌘. (cancel stream) and ⌘Z (undo last hardware batch).
                Group {
                    Button("") { store.cancelChat() }
                        .keyboardShortcut(".", modifiers: .command)
                        .disabled(!store.chatBusy)
                    Button("") { store.undoLastChatBatch() }
                        .keyboardShortcut("z", modifiers: .command)
                        .disabled(!canUndoWithShortcut)
                }
                .frame(width: 0, height: 0)
                .opacity(0)
                .accessibilityHidden(true)
            }
            .preferredColorScheme(.dark)
            .tint(coral)
            .onAppear { composerFocused = true }
            .onExitCommand {
                if settingsOpen {
                    settingsOpen = false
                } else if store.chatBusy {
                    store.cancelChat()
                } else {
                    store.chatOpen = false
                }
            }
            .sheet(isPresented: $settingsOpen) {
                settingsSheet
            }
        }
    }

    // MARK: - Header & Display Bar

    private func header(compact: Bool, width: CGFloat) -> some View {
        HStack(spacing: compact ? 8 : 12) {
            Button {
                store.chatOpen = false
            } label: {
                if compact {
                    Image(systemName: "chevron.left")
                } else {
                    Label("Dashboard", systemImage: "chevron.left")
                }
            }
            .buttonStyle(GlimButtonStyle(.secondary))
            .help("Back to dashboard (⌘[)")
            .accessibilityLabel("Back to dashboard")
            .keyboardShortcut("[", modifiers: .command)

            HStack(spacing: compact ? 8 : 10) {
                ChatSparkBadge(size: compact ? 26 : 30, iconSize: compact ? 12 : 14)
                Text("Ask Glim")
                    .font(.system(size: compact ? 16 : 18, weight: .bold))
                    .tracking(-0.3)
                    .lineLimit(1)
            }

            Spacer(minLength: 8)

            applyModeToggle

            GlimChoice(
                title: store.chatProvider,
                items: Advisor.providers,
                selected: store.chatProvider,
                select: store.setChatProvider
            )
            .help("Choose AI provider (switching clears chat context)")

            Button {
                refreshProviderStatus()
                settingsOpen = true
            } label: {
                if compact {
                    Image(systemName: "gearshape")
                } else {
                    Label("Settings", systemImage: "gearshape")
                }
            }
            .buttonStyle(GlimButtonStyle(.secondary))
            .help("Provider settings")
            .accessibilityLabel("Provider settings")

            Button {
                store.resetChat(clearDraft: false)
                composerFocused = true
            } label: {
                if compact {
                    Image(systemName: "square.and.pencil")
                } else {
                    Label("New chat", systemImage: "square.and.pencil")
                }
            }
            .buttonStyle(GlimButtonStyle(.secondary))
            .disabled(store.chatMessages.isEmpty && store.chatError == nil && !store.chatBusy)
            .help("Start a new chat")
            .accessibilityLabel("New chat")
        }
        .padding(.horizontal, compact ? 14 : 22)
        .frame(height: compact ? 54 : 62)
        .background(alignment: .trailing) {
            if width >= 780 {
                Spectrum()
                    .frame(width: 220, height: 62)
                    .opacity(0.24)
                    .padding(.trailing, 180)
            }
        }
        .clipped()
    }

    private var applyModeToggle: some View {
        HStack(spacing: 2) {
            ForEach(ChatApplyMode.allCases, id: \.self) { mode in
                let selected = store.chatApplyMode == mode
                Button {
                    store.setChatApplyMode(mode)
                } label: {
                    Text(mode.title)
                        .font(.system(size: 11.5, weight: selected ? .semibold : .medium))
                        .foregroundStyle(selected ? .white : GlimTheme.muted)
                        .padding(.horizontal, 10)
                        .frame(height: 26)
                        .background(
                            Capsule(style: .continuous)
                                .fill(selected ? coral.opacity(0.24) : .clear)
                        )
                        .overlay(
                            Capsule(style: .continuous)
                                .strokeBorder(selected ? coral.opacity(0.45) : .clear, lineWidth: 1)
                        )
                        .contentShape(Capsule(style: .continuous))
                }
                .buttonStyle(.plain)
                .accessibilityLabel("\(mode.title) apply mode")
                .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
            }
        }
        .padding(3)
        .background(Color.white.opacity(0.055), in: Capsule(style: .continuous))
        .overlay(Capsule(style: .continuous).strokeBorder(GlimTheme.stroke, lineWidth: 1))
        .help("Auto applies safe explicit requests instantly with Undo. Manual waits for Apply on every change.")
    }

    private func displayBar(compact: Bool) -> some View {
        let busy = store.chatBusy || store.occupied
        return HStack(spacing: compact ? 8 : 10) {
            HStack(spacing: 6) {
                Circle()
                    .fill(store.id.isEmpty ? Color.gray : mint)
                    .frame(width: 6, height: 6)
                    .accessibilityHidden(true)
                if !compact {
                    Text("Display")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.secondary)
                }
                GlimDisplaySwitcher(
                    screens: store.screens,
                    selectedID: store.id,
                    compact: true,
                    select: { if $0 != store.id { store.select($0) } }
                )
                .disabled(busy)
                .help("Switch active display (resets conversation)")
            }
            .layoutPriority(1)

            if !compact, let summary = controlSummary {
                Text(summary)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 2)
                    .background(Color.white.opacity(0.05), in: Capsule())
            }

            Spacer(minLength: 8)

            HStack(spacing: 4) {
                Image(systemName: "arrow.triangle.2.circlepath")
                    .font(.system(size: 10, weight: .medium))
                    .accessibilityHidden(true)
                Text("Switching resets conversation")
                    .font(.caption)
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
            .foregroundStyle(.secondary)
        }
        .padding(.horizontal, compact ? 14 : 22)
        .padding(.vertical, 6)
        .frame(minHeight: 38)
        .background(Color.white.opacity(0.024))
    }

    // MARK: - Conversation

    private func conversation(compact: Bool) -> some View {
        let isEmpty = store.chatMessages.isEmpty && !store.chatBusy && store.chatError == nil
        return ScrollViewReader { proxy in
            ScrollView {
                VStack(spacing: 0) {
                    if isEmpty {
                        emptyState(compact: compact)
                    } else {
                        VStack(alignment: .leading, spacing: compact ? 10 : 12) {
                            ForEach(store.chatMessages) { message in
                                ChatMessageBubble(
                                    message: message,
                                    streamState: store.chatStream,
                                    compact: compact,
                                    onCancelStream: { store.cancelChat() },
                                    onRetry: { prompt in store.sendChat(prompt) },
                                    onLocalAction: { action in
                                        if action == .openDiscover { store.openDiscover() }
                                    }
                                ) { batch in
                                    if batch.state.isPending {
                                        batchPendingCard(messageID: message.id, batch: batch)
                                    } else {
                                        batchInlinePills(messageID: message.id, batch: batch)
                                    }
                                }
                                .id(message.id)
                            }
                            if let error = store.chatError {
                                errorBanner(error)
                                    .padding(.top, 8)
                                    .id("error")
                            }
                        }
                        .frame(maxWidth: ChatPalette.maxTranscriptWidth, alignment: .leading)
                        .padding(.horizontal, compact ? 14 : 24)
                        .padding(.top, compact ? 8 : 14)
                        .padding(.bottom, compact ? 16 : 24)
                    }
                    Color.clear.frame(height: 1).id("bottom")
                }
                .frame(maxWidth: .infinity)
            }
            .onChange(of: store.chatMessages.last?.id) {
                guard let last = store.chatMessages.last else { return }
                DispatchQueue.main.async {
                    withAnimation(.easeOut(duration: 0.2)) {
                        if last.role == .assistant && !last.isStreaming {
                            proxy.scrollTo(last.id, anchor: .top)
                        } else {
                            proxy.scrollTo("bottom", anchor: .bottom)
                        }
                    }
                }
            }
            .onChange(of: store.chatMessages.last?.text.count) {
                guard store.chatMessages.last?.isStreaming == true else { return }
                DispatchQueue.main.async {
                    proxy.scrollTo("bottom", anchor: .bottom)
                }
            }
            .onChange(of: store.chatError) {
                guard store.chatError != nil else { return }
                DispatchQueue.main.async {
                    withAnimation(.easeOut(duration: 0.18)) {
                        proxy.scrollTo("error", anchor: .bottom)
                    }
                }
            }
        }
    }

    private func emptyState(compact: Bool) -> some View {
        VStack(spacing: compact ? 10 : 18) {
            ZStack {
                Circle()
                    .fill(
                        RadialGradient(
                            colors: [GlimTheme.glint.opacity(0.20), coral.opacity(0.14), .clear],
                            center: .center,
                            startRadius: 4,
                            endRadius: compact ? 28 : 54
                        )
                    )
                    .frame(width: compact ? 48 : 100, height: compact ? 48 : 100)
                ChatSparkBadge(size: compact ? 36 : 52, iconSize: compact ? 16 : 24)
            }
            .padding(.top, compact ? 4 : 24)

            VStack(spacing: compact ? 4 : 6) {
                Text("Ask about your display")
                    .font(.system(size: compact ? 18 : 23, weight: .bold))
                    .tracking(-0.4)
                Text(emptySubtitle)
                    .font(compact ? .callout : .body)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 480)
            }

            LazyVGrid(
                columns: [
                    GridItem(.flexible(), spacing: 10),
                    GridItem(.flexible(), spacing: 10)
                ],
                spacing: compact ? 8 : 10
            ) {
                ForEach(suggestions, id: \.title) { item in
                    suggestionButton(item, compact: compact)
                }
            }
            .frame(maxWidth: 560)

            Text("“\(Advisor.whatCanYouDoPrompt)” and missing-feature checks stay local with zero provider requests.")
                .font(.caption2)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .padding(.horizontal, compact ? 16 : 24)
        .padding(.vertical, compact ? 8 : 28)
        .frame(maxWidth: ChatPalette.maxTranscriptWidth)
    }

    private var emptySubtitle: String {
        if store.id.isEmpty {
            return "Connect an external display to adjust settings, or ask general monitor questions."
        }
        if store.readings.isEmpty {
            return "Ask monitor questions now, or press Scan on the dashboard to detect controls."
        }
        if store.chatApplyMode == .auto {
            return "Auto mode applies safe explicit requests instantly with Undo. Advice and risky changes always wait for Apply."
        }
        return "Manual mode is active. Every proposed adjustment waits for Apply or Dismiss."
    }

    private func suggestionButton(
        _ item: (title: String, prompt: String, symbol: String, isLocal: Bool),
        compact: Bool
    ) -> some View {
        Button {
            store.sendChat(item.prompt)
            composerFocused = true
        } label: {
            HStack(spacing: 7) {
                Image(systemName: item.symbol)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(item.isLocal ? coral : .secondary)
                Text(item.title)
                    .font(.system(size: compact ? 12.5 : 13, weight: .medium))
                Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(GlimButtonStyle(item.isLocal ? .assistant : .secondary))
        .disabled(store.chatBusy)
    }

    // MARK: - Inline Action Pills (Auto-applied / active / undone) & Pending Card

    private func batchInlinePills(messageID: UUID, batch: ChatActionBatch) -> some View {
        let (dotColor, statusText) = batchPillSummary(batch)
        return VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                ForEach(batch.actions) { action in
                    actionCapsule(action: action, state: batch.state)
                }
                Spacer(minLength: 4)
            }
            HStack(spacing: 8) {
                HStack(spacing: 5) {
                    Circle().fill(dotColor).frame(width: 6, height: 6).accessibilityHidden(true)
                    Text(statusText)
                        .font(.system(size: 11, weight: .medium).monospacedDigit())
                        .foregroundStyle(dotColor == .secondary ? .secondary : dotColor)
                        .lineLimit(2)
                }
                Spacer(minLength: 8)
                if batch.undoable {
                    Button {
                        store.undoChatBatch(messageID: messageID)
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "arrow.uturn.backward")
                                .font(.system(size: 9.5, weight: .semibold))
                            Text("Undo")
                                .font(.system(size: 11, weight: .semibold))
                        }
                        .foregroundStyle(Color.white.opacity(0.92))
                        .padding(.horizontal, 9)
                        .frame(height: 22)
                        .background(Color.white.opacity(0.08), in: Capsule())
                        .overlay(Capsule().strokeBorder(Color.white.opacity(0.16), lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                    .disabled(store.occupied)
                    .help("Revert changes (⌘Z)")
                    .accessibilityLabel("Undo \(batch.label)")
                } else if batch.state.isQueued {
                    Button("Cancel") {
                        store.dismissChatBatch(messageID: messageID)
                    }
                    .buttonStyle(.plain)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.secondary)
                }
            }
        }
    }

    private func actionCapsule(action: ChatAction, state: ChatActionState) -> some View {
        let name = Advisor.controlTitle(code: action.code, mappings: store.mappings)
        let targetFormatted = Advisor.formattedValue(
            code: action.code,
            value: action.value,
            max: action.baseline.max,
            muteEncoding: store.cache.muteEncoding,
            mapping: store.mappings[action.code]
        )
        let accent: Color = {
            switch state {
            case .applied: return mint
            case .partial: return gold
            case .failed, .stale: return coral
            case .queued, .applying, .undoing: return sky
            case .undone, .dismissed: return .secondary
            case .pending: return coral
            }
        }()
        return HStack(spacing: 5) {
            Circle()
                .fill(accent)
                .frame(width: 5, height: 5)
                .accessibilityHidden(true)
            Text(name)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(Color.white.opacity(0.86))
                .lineLimit(1)
            Text(targetFormatted)
                .font(.system(size: 11, weight: .semibold).monospacedDigit())
                .foregroundStyle(accent)
        }
        .padding(.horizontal, 9)
        .frame(height: 22)
        .background(accent.opacity(0.10), in: Capsule(style: .continuous))
        .overlay(Capsule(style: .continuous).strokeBorder(accent.opacity(0.26), lineWidth: 1))
    }

    private func batchPillSummary(_ batch: ChatActionBatch) -> (Color, String) {
        switch batch.state {
        case .pending:
            return (coral, "Pending approval")
        case .queued:
            return (sky, "Waiting for monitor…")
        case .applying(let done):
            return (sky, "Applying \(done)/\(batch.actions.count)…")
        case .applied:
            return (mint, "✓ Verified" + (batch.autoApplied ? " · Auto" : ""))
        case .partial(_, let note):
            return (gold, "Partial · \(note)")
        case .failed(let reason):
            return (coral, reason)
        case .undoing:
            return (sky, "Reverting…")
        case .undone(let note):
            return (.secondary, note.map { "Undone · \($0)" } ?? "Undone · previous values restored")
        case .dismissed:
            return (.secondary, "Dismissed · no change sent")
        case .stale(let reason):
            return (.secondary, reason)
        }
    }

    private func batchPendingCard(messageID: UUID, batch: ChatActionBatch) -> some View {
        let staleReason = Advisor.stalenessReason(
            batch,
            currentDisplayID: store.id,
            currentProvider: store.chatProvider,
            readings: store.readings,
            caps: store.caps,
            mappings: store.mappings,
            muteEncoding: store.cache.muteEncoding
        )
        let canApply = staleReason == nil && !store.chatBusy
        let borderColor = staleReason == nil ? coral.opacity(0.42) : stroke
        let badgeLabel = staleReason != nil ? "Stale" : batch.requiresConfirmation ? "Confirm" : "Proposed"
        let badgeColor: Color = staleReason != nil ? .secondary : batch.requiresConfirmation ? gold : coral

        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Text(batch.label)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                Spacer(minLength: 8)
                Text(badgeLabel)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(badgeColor)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 2.5)
                    .background(badgeColor.opacity(0.14), in: Capsule())
            }

            VStack(spacing: 6) {
                ForEach(batch.actions) { action in
                    let name = Advisor.controlTitle(code: action.code, mappings: store.mappings)
                    let (icon, accent) = controlStyle(action.code)
                    let currentValue = (staleReason == nil ? store.readings[action.code]?.value : nil) ?? action.baseline.value
                    let from = Advisor.formattedValue(code: action.code, value: currentValue, max: action.baseline.max, muteEncoding: store.cache.muteEncoding, mapping: store.mappings[action.code])
                    let to = Advisor.formattedValue(code: action.code, value: action.value, max: action.baseline.max, muteEncoding: store.cache.muteEncoding, mapping: store.mappings[action.code])
                    HStack(spacing: 8) {
                        Image(systemName: icon)
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundStyle(accent)
                            .frame(width: 22, height: 22)
                            .background(accent.opacity(0.14), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                        Text(name)
                            .font(.callout.weight(.medium))
                            .lineLimit(1)
                        Text(Hardware.hex(action.code))
                            .font(.caption2.monospaced())
                            .foregroundStyle(.secondary)
                        Spacer(minLength: 8)
                        Text(from)
                            .font(.callout.monospacedDigit())
                            .foregroundStyle(.secondary)
                        Image(systemName: "arrow.right")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(.secondary)
                        Text(to)
                            .font(.callout.weight(.semibold).monospacedDigit())
                            .foregroundStyle(.white)
                    }
                }
            }

            HStack(spacing: 8) {
                if let staleReason {
                    Image(systemName: "clock.badge.exclamationmark")
                        .foregroundStyle(.secondary)
                    Text(staleReason)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                    Spacer()
                    Button("Dismiss") {
                        store.dismissChatBatch(messageID: messageID)
                    }
                    .buttonStyle(GlimButtonStyle(.secondary))
                } else {
                    Text(batch.requiresConfirmation ? "Requires explicit confirmation" : "Not applied yet")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button("Dismiss") {
                        store.dismissChatBatch(messageID: messageID)
                    }
                    .buttonStyle(GlimButtonStyle(.secondary))
                    Button(store.occupied ? "Queue" : "Apply") {
                        store.applyChatBatch(messageID: messageID)
                    }
                    .buttonStyle(GlimButtonStyle(.primary))
                    .disabled(!canApply)
                }
            }
        }
        .padding(12)
        .frame(maxWidth: 520, alignment: .leading)
        .background(ChatPalette.assistantCard, in: RoundedRectangle(cornerRadius: 13, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 13, style: .continuous).strokeBorder(borderColor, lineWidth: 1))
    }

    private func errorBanner(_ error: ChatError) -> some View {
        HStack(alignment: .center, spacing: 10) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(coral)
            Text(error.message)
                .font(.callout)
                .foregroundStyle(.primary)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 8)
            if let retryPrompt = error.retryPrompt {
                Button("Retry") {
                    store.sendChat(retryPrompt)
                }
                .buttonStyle(GlimButtonStyle(.secondary))
                .disabled(store.chatBusy)
            }
            Button {
                store.chatError = nil
            } label: {
                Image(systemName: "xmark")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .padding(4)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Dismiss error")
        }
        .padding(12)
        .background(coral.opacity(0.09), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(coral.opacity(0.32)))
    }

    // MARK: - Composer

    private func composer(compact: Bool) -> some View {
        VStack(spacing: 7) {
            HStack(alignment: .bottom, spacing: 10) {
                TextField(
                    "Ask about your display or request a change…",
                    text: $store.chatDraft,
                    axis: .vertical
                )
                .textFieldStyle(.plain)
                .font(.system(size: 13.5))
                .lineLimit(1...(compact ? 4 : 5))
                .focused($composerFocused)
                .padding(.vertical, 6)
                .padding(.leading, 4)
                .onKeyPress(keys: [.return], phases: .down) { press in
                    if press.modifiers.contains(.shift) ||
                        press.modifiers.contains(.command) ||
                        press.modifiers.contains(.option) {
                        return .ignored
                    }
                    if !store.chatBusy && !trimmedDraft.isEmpty {
                        store.sendChat()
                    }
                    return .handled
                }

                if store.chatBusy {
                    Button {
                        store.cancelChat()
                    } label: {
                        Image(systemName: "stop.fill")
                            .font(.system(size: 11, weight: .bold))
                    }
                    .buttonStyle(ComposerActionStyle(kind: .stop))
                    .accessibilityLabel("Stop request")
                    .help("Stop request (Esc or ⌘.)")
                } else {
                    Button {
                        store.sendChat()
                    } label: {
                        Image(systemName: "arrow.up")
                            .font(.system(size: 13, weight: .bold))
                    }
                    .buttonStyle(ComposerActionStyle(kind: .send))
                    .disabled(trimmedDraft.isEmpty)
                    .accessibilityLabel("Send message")
                    .help("Send message (Return)")
                }
            }
            .padding(.leading, 12)
            .padding(.trailing, 8)
            .padding(.vertical, 8)
            .background(ChatPalette.assistantCard, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(composerFocused ? coral.opacity(0.45) : stroke, lineWidth: 1)
            )
            .shadow(color: composerFocused ? coral.opacity(0.08) : .clear, radius: 10, x: 0, y: 2)
            .animation(.easeOut(duration: 0.14), value: composerFocused)

            HStack(alignment: .top, spacing: 8) {
                Image(systemName: "lock.shield")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .padding(.top, 1)
                Text(disclosureText)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 4)
                if !compact {
                    Text(store.chatBusy ? "Esc / ⌘. stop" : "Return send · ⇧Return newline · ⌘Z undo")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .fixedSize()
                }
            }
        }
        .frame(maxWidth: ChatPalette.maxTranscriptWidth)
        .padding(.horizontal, compact ? 14 : 24)
        .padding(.top, compact ? 8 : 10)
        .padding(.bottom, compact ? 8 : 12)
        .frame(maxWidth: .infinity)
        .background(ChatPalette.canvas)
    }

    private var disclosureText: String {
        if store.chatProvider == "OpenAI" {
            return "Streams via OpenAI (\(Advisor.openAIModel), store: false). Avoid secrets. Local checks answer without requests."
        }
        if store.chatProvider == "Claude Code" {
            return "Streams via Claude Code CLI (prompt sent over stdin, tools disabled). Avoid secrets. Local checks answer without requests."
        }
        return "Streams via Antigravity CLI (--mode plan --sandbox, prompt passed as process argument). Avoid secrets. Local checks answer without requests."
    }

    // MARK: - Settings Sheet

    private var settingsSheet: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                ChatSparkBadge(size: 28, iconSize: 13)
                Text("Provider settings")
                    .font(.headline)
                Spacer()
                Button("Done") {
                    settingsOpen = false
                }
                .buttonStyle(GlimButtonStyle(.secondary))
                .keyboardShortcut(.cancelAction)
            }

            VStack(alignment: .leading, spacing: 8) {
                Text("Provider")
                    .font(.subheadline.weight(.medium))
                GlimChoice(
                    title: store.chatProvider,
                    items: Advisor.providers,
                    selected: store.chatProvider,
                    select: store.setChatProvider
                )
                Text("Switching provider clears the current chat context.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Divider()

            if store.chatProvider == "OpenAI" {
                openAISettings
            } else {
                cliSettings
            }

            if !settingsNote.isEmpty {
                Text(settingsNote)
                    .font(.callout)
                    .foregroundStyle(settingsNote.contains("saved") || settingsNote.contains("removed") ? mint : coral)
            }
        }
        .padding(22)
        .frame(width: 440)
        .background(ChatPalette.canvas)
        .preferredColorScheme(.dark)
        .onAppear { refreshProviderStatus() }
        .onChange(of: store.chatProvider) {
            apiKey = ""
            settingsNote = ""
            refreshProviderStatus()
        }
        .onDisappear {
            apiKey = ""
            settingsNote = ""
        }
    }

    private var openAISettings: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 6) {
                Circle()
                    .fill(hasOpenAIKey ? mint : gold)
                    .frame(width: 7, height: 7)
                Text(hasOpenAIKey ? "API key saved in macOS Keychain" : "No OpenAI API key saved")
                    .font(.callout.weight(.medium))
            }

            SecureField("OpenAI API key", text: $apiKey)
                .textFieldStyle(.roundedBorder)

            HStack(spacing: 10) {
                Button("Save to Keychain") {
                    saveOpenAIKey(apiKey)
                }
                .buttonStyle(GlimButtonStyle(.primary))
                .disabled(apiKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)

                Button("Remove key") {
                    saveOpenAIKey("")
                }
                .buttonStyle(GlimButtonStyle(.secondary))
                .disabled(!hasOpenAIKey)
            }

            Text("Stored locally in Keychain (WhenUnlockedThisDeviceOnly) and never added to chat. Streams via \(Advisor.openAIModel) with store: false. Usage charges may apply.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var cliSettings: some View {
        let isAgy = store.chatProvider == "Antigravity"
        let binary = isAgy ? "agy" : "claude"
        let details = isAgy
            ? "Runs non-interactively with --mode plan --sandbox --disable-slash-commands --output-format stream-json. Prompts are passed via -p — avoid secrets."
            : "Runs non-interactively with --output-format stream-json --include-partial-messages --verbose --tools \"\" --strict-mcp-config --no-session-persistence. Prompts are sent over stdin so they stay out of process listings."
        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                Circle()
                    .fill(cliPath != nil ? mint : gold)
                    .frame(width: 7, height: 7)
                Text(cliPath != nil ? "CLI found: \(cliPath!)" : "\(binary) not found")
                    .font(.callout.weight(.medium))
                    .lineLimit(1)
                    .truncationMode(.middle)
            }

            Text("Install \(binary) in ~/.local/bin, /opt/homebrew/bin, or /usr/local/bin and sign in from Terminal before asking Glim.")
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            Text(details + " Your provider account, retention, and billing apply.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func refreshProviderStatus() {
        if store.chatProvider == "OpenAI" {
            hasOpenAIKey = Advisor.hasSavedKey()
            cliPath = nil
        } else {
            hasOpenAIKey = false
            cliPath = Advisor.cliBinaryPath(for: store.chatProvider)
        }
    }

    private func saveOpenAIKey(_ value: String) {
        do {
            try Advisor.save(value)
            let cleared = value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            apiKey = ""
            hasOpenAIKey = Advisor.hasSavedKey()
            settingsNote = cleared ? "Key removed from Keychain." : "Key saved to Keychain."
        } catch {
            apiKey = ""
            settingsNote = error.localizedDescription
        }
    }
}

private struct ComposerActionStyle: ButtonStyle {
    enum Kind { case send, stop }
    let kind: Kind

    func makeBody(configuration: Configuration) -> some View {
        BodyView(kind: kind, configuration: configuration)
    }

    private struct BodyView: View {
        let kind: Kind
        let configuration: Configuration
        @Environment(\.isEnabled) private var isEnabled
        @State private var hovering = false

        var body: some View {
            let active = isEnabled
            let isSend = kind == .send
            configuration.label
                .foregroundStyle(isSend ? (active ? GlimTheme.obsidian : Color.white.opacity(0.35)) : coral)
                .frame(width: 32, height: 32)
                .background {
                    if isSend {
                        Circle().fill(
                            active
                                ? LinearGradient(
                                    colors: hovering
                                        ? [GlimTheme.glint, coral]
                                        : [GlimTheme.markTop, coral],
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                )
                                : LinearGradient(
                                    colors: [Color.white.opacity(0.08), Color.white.opacity(0.06)],
                                    startPoint: .top,
                                    endPoint: .bottom
                                )
                        )
                    } else {
                        Circle().fill(coral.opacity(hovering ? 0.24 : 0.16))
                    }
                }
                .overlay {
                    Circle().strokeBorder(
                        isSend
                            ? Color.white.opacity(active ? 0.18 : 0.06)
                            : coral.opacity(0.36),
                        lineWidth: 1
                    )
                }
                .shadow(color: isSend && active ? coral.opacity(hovering ? 0.36 : 0.22) : .clear, radius: 6, x: 0, y: 2)
                .scaleEffect(configuration.isPressed && active ? 0.94 : 1)
                .contentShape(Circle())
                .onHover { hovering = $0 }
                .animation(.easeOut(duration: 0.12), value: hovering)
                .animation(.easeOut(duration: 0.08), value: configuration.isPressed)
        }
    }
}
