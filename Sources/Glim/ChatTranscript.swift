import AppKit
import SwiftUI

enum ChatPalette {
    static let canvas = GlimTheme.obsidian
    static let assistantCard = GlimTheme.graphite
    static let assistantStroke = Color.white.opacity(0.085)
    static let codeSurface = GlimTheme.chrome
    static let codeStroke = Color.white.opacity(0.09)
    static let userFillTop = Color(red: 52 / 255, green: 26 / 255, blue: 26 / 255)
    static let userFillBottom = Color(red: 38 / 255, green: 21 / 255, blue: 23 / 255)
    static let userStroke = coral.opacity(0.32)
    static let bodyInk = GlimTheme.ink.opacity(0.92)
    static let codeInk = GlimTheme.glint
    static let inlineCodeFill = Color.white.opacity(0.085)
    static let maxTranscriptWidth: CGFloat = 760
}

// MARK: - Shared Spark Avatar

struct ChatSparkBadge: View {
    let size: CGFloat
    let iconSize: CGFloat

    var body: some View {
        GlimBrandMarkBadge(size: size, markSize: size * 0.66)
    }
}

// MARK: - Transcript Rows

struct ChatMessageBubble<BatchContent: View>: View {
    let message: ChatMessage
    let streamState: ChatStreamState?
    let compact: Bool
    let onCancelStream: () -> Void
    let onRetry: ((String) -> Void)?
    let onLocalAction: ((ChatLocalAction) -> Void)?
    @ViewBuilder let batchContent: (ChatActionBatch) -> BatchContent

    var body: some View {
        if message.role == .user {
            userBubble
        } else if message.isStreaming, let streamState, streamState.messageID == message.id {
            ChatStreamingTurn(
                message: message,
                stream: streamState,
                compact: compact,
                cancel: onCancelStream
            )
        } else {
            assistantTurn
        }
    }

    private var userBubble: some View {
        HStack {
            Spacer(minLength: compact ? 36 : 96)
            Text(verbatim: message.text)
                .font(.system(size: 13.5))
                .lineSpacing(3)
                .foregroundStyle(Color.white.opacity(0.96))
                .textSelection(.enabled)
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .background(
                    LinearGradient(
                        colors: [ChatPalette.userFillTop, ChatPalette.userFillBottom],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    in: RoundedRectangle(cornerRadius: 16, style: .continuous)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .strokeBorder(ChatPalette.userStroke, lineWidth: 1)
                )
        }
        .padding(.top, 8)
    }

    private var assistantTurn: some View {
        let isStopped = message.notice == "Stopped · no changes made"
        let hasInlineBatch = message.batch.map { !$0.state.isPending } ?? false
        let hasPendingCard = message.batch.map { $0.state.isPending } ?? false

        return VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 8) {
                    ChatSparkBadge(size: 22, iconSize: 10)
                    Text("Glim")
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(Color.white.opacity(0.92))
                    if message.isLocal {
                        Text("Local")
                            .font(.system(size: 10.5, weight: .semibold))
                            .foregroundStyle(mint)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(mint.opacity(0.12), in: Capsule())
                    }
                    Spacer(minLength: 8)
                    if !message.text.isEmpty {
                        ChatCopyButton(text: message.text)
                    }
                }

                if !message.text.isEmpty {
                    ChatMarkdownView(text: message.text)
                }

                if let action = message.actionButton, let onLocalAction {
                    HStack(spacing: 8) {
                        Button {
                            onLocalAction(action)
                        } label: {
                            Label(
                                action == .openDiscover ? "Open Discover" : "Open Settings",
                                systemImage: "scope"
                            )
                            .font(.system(size: 12, weight: .semibold))
                        }
                        .buttonStyle(GlimButtonStyle(.secondary))
                    }
                }

                if hasInlineBatch, let batch = message.batch {
                    Divider().overlay(Color.white.opacity(0.06))
                    batchContent(batch)
                }

                if (message.notice?.isEmpty == false) || message.retryPrompt != nil {
                    Divider().overlay(Color.white.opacity(0.06))
                    HStack(alignment: .center, spacing: 8) {
                        if let notice = message.notice, !notice.isEmpty {
                            Image(systemName: message.isLocal ? "checkmark.shield" : isStopped ? "stop.circle" : "info.circle")
                                .foregroundStyle(message.isLocal ? mint : isStopped ? .secondary : gold)
                            Text(verbatim: notice)
                                .foregroundStyle(.secondary)
                                .lineLimit(2)
                        }
                        Spacer(minLength: 6)
                        if let retryPrompt = message.retryPrompt, let onRetry {
                            Button("Retry") {
                                onRetry(retryPrompt)
                            }
                            .buttonStyle(GlimButtonStyle(.secondary))
                        }
                    }
                    .font(.caption)
                }
            }
            .padding(.horizontal, compact ? 14 : 17)
            .padding(.vertical, compact ? 12 : 14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                ChatPalette.assistantCard,
                in: RoundedRectangle(cornerRadius: 14, style: .continuous)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(ChatPalette.assistantStroke, lineWidth: 1)
            )

            if hasPendingCard, let batch = message.batch {
                batchContent(batch)
            }
        }
        .padding(.trailing, compact ? 0 : 28)
        .padding(.top, 8)
    }
}

// MARK: - Streaming / Pending Turn (Zero Layout Jump)

struct ChatStreamingTurn: View {
    let message: ChatMessage
    let stream: ChatStreamState
    let compact: Bool
    let cancel: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var pulse = false
    @State private var shimmerPhase: CGFloat = -0.6
    @State private var lastAnnouncedPhase: AdvisorPhase?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            TimelineView(.periodic(from: stream.startedAt, by: 1)) { context in
                let elapsed = max(0, Int(context.date.timeIntervalSince(stream.startedAt)))
                let phaseText = stream.phase.label(elapsedSeconds: elapsed)

                HStack(spacing: 8) {
                    ChatSparkBadge(size: 22, iconSize: 10)
                    Text("Glim")
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(Color.white.opacity(0.92))

                    phasePill(label: phaseText)

                    Spacer(minLength: 8)

                    Text("\(elapsed)s")
                        .font(.system(size: 11, weight: .medium).monospacedDigit())
                        .foregroundStyle(.secondary)
                        .accessibilityLabel("Elapsed \(elapsed) seconds")

                    Button {
                        cancel()
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "stop.fill")
                                .font(.system(size: 8.5, weight: .bold))
                            Text("Stop")
                                .font(.system(size: 11.5, weight: .medium))
                        }
                        .foregroundStyle(coral)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 4)
                        .background(coral.opacity(0.14), in: Capsule())
                        .overlay(Capsule().strokeBorder(coral.opacity(0.32), lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                    .help("Stop request (Esc or ⌘.)")
                    .accessibilityLabel("Stop request")
                }
            }

            if message.text.isEmpty {
                skeletonBars
                    .transition(.opacity)
            } else {
                ChatStreamingMarkdownView(text: message.text, reduceMotion: reduceMotion)
                    .transition(.opacity)
            }
        }
        .padding(.horizontal, compact ? 14 : 17)
        .padding(.vertical, compact ? 12 : 14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            ChatPalette.assistantCard,
            in: RoundedRectangle(cornerRadius: 14, style: .continuous)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(ChatPalette.assistantStroke, lineWidth: 1)
        )
        .padding(.trailing, compact ? 0 : 28)
        .padding(.top, 8)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.18), value: message.text.isEmpty)
        .onAppear {
            startAnimations()
            announcePhase(stream.phase)
        }
        .onChange(of: stream.phase) {
            announcePhase(stream.phase)
        }
    }

    private func phasePill(label: String) -> some View {
        HStack(spacing: 6) {
            Circle()
                .fill(sky)
                .frame(width: 6, height: 6)
                .opacity(reduceMotion ? 0.9 : (pulse ? 1.0 : 0.35))
                .scaleEffect(reduceMotion ? 1.0 : (pulse ? 1.08 : 0.85))
                .accessibilityHidden(true)
            Text(label)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(Color.white.opacity(0.78))
                .lineLimit(1)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 3)
        .background(sky.opacity(0.10), in: Capsule())
        .overlay(Capsule().strokeBorder(sky.opacity(0.24), lineWidth: 1))
    }

    private var skeletonBars: some View {
        VStack(alignment: .leading, spacing: 8) {
            shimmerBar(fraction: 0.92)
            shimmerBar(fraction: 0.78)
            shimmerBar(fraction: 0.54)
        }
        .padding(.vertical, 2)
        .accessibilityHidden(true)
    }

    private func shimmerBar(fraction: CGFloat) -> some View {
        GeometryReader { geo in
            let w = max(40, geo.size.width * fraction)
            RoundedRectangle(cornerRadius: 4, style: .continuous)
                .fill(Color.white.opacity(0.065))
                .frame(width: w, height: 10)
                .overlay {
                    if !reduceMotion {
                        LinearGradient(
                            colors: [.clear, Color.white.opacity(0.09), .clear],
                            startPoint: UnitPoint(x: shimmerPhase - 0.35, y: 0.5),
                            endPoint: UnitPoint(x: shimmerPhase + 0.35, y: 0.5)
                        )
                        .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
                    }
                }
        }
        .frame(height: 10)
    }

    private func startAnimations() {
        guard !reduceMotion else { return }
        withAnimation(.easeInOut(duration: 1.2).repeatForever(autoreverses: true)) {
            pulse = true
        }
        withAnimation(.linear(duration: 1.6).repeatForever(autoreverses: false)) {
            shimmerPhase = 1.6
        }
    }

    private func announcePhase(_ phase: AdvisorPhase) {
        guard phase != lastAnnouncedPhase else { return }
        lastAnnouncedPhase = phase
        AccessibilityNotification.Announcement(phase.label()).post()
    }
}

private struct ChatStreamingMarkdownView: View {
    let text: String
    let reduceMotion: Bool
    @State private var caretVisible = true

    private var split: (settled: String, tail: String) {
        let normalized = text.replacingOccurrences(of: "\r\n", with: "\n")
        if let range = normalized.range(of: "\n\n", options: .backwards) {
            return (
                String(normalized[..<range.lowerBound]),
                String(normalized[range.upperBound...])
            )
        }
        return ("", normalized)
    }

    var body: some View {
        let parts = split
        VStack(alignment: .leading, spacing: 11) {
            if !parts.settled.isEmpty {
                ChatMarkdownView(text: parts.settled)
            }
            HStack(alignment: .bottom, spacing: 2) {
                Text(verbatim: parts.tail)
                    .font(.system(size: 13.5))
                    .foregroundStyle(ChatPalette.bodyInk)
                    .lineSpacing(4)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
                if !reduceMotion {
                    RoundedRectangle(cornerRadius: 1)
                        .fill(coral.opacity(caretVisible ? 0.85 : 0.15))
                        .frame(width: 2, height: 14)
                        .padding(.bottom, 2)
                        .accessibilityHidden(true)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .onAppear {
            guard !reduceMotion else { return }
            withAnimation(.easeInOut(duration: 0.55).repeatForever(autoreverses: true)) {
                caretVisible = false
            }
        }
    }
}

// MARK: - Copy Button

struct ChatCopyButton: View {
    let text: String
    @State private var copied = false
    @State private var hovering = false
    @State private var resetTask: Task<Void, Never>?

    var body: some View {
        Button {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(text, forType: .string)
            resetTask?.cancel()
            withAnimation(.easeOut(duration: 0.14)) {
                copied = true
            }
            resetTask = Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(1800))
                guard !Task.isCancelled else { return }
                withAnimation(.easeOut(duration: 0.18)) {
                    copied = false
                }
            }
        } label: {
            HStack(spacing: 4) {
                Image(systemName: copied ? "checkmark" : "doc.on.doc")
                    .font(.system(size: 10.5, weight: .semibold))
                Text(copied ? "Copied" : "Copy")
                    .font(.system(size: 11.5, weight: .medium))
            }
            .foregroundStyle(copied ? mint : hovering ? .white : Color.white.opacity(0.60))
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(
                copied
                    ? mint.opacity(0.13)
                    : Color.white.opacity(hovering ? 0.10 : 0.045),
                in: RoundedRectangle(cornerRadius: 7, style: .continuous)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .strokeBorder(
                        copied
                            ? mint.opacity(0.32)
                            : Color.white.opacity(hovering ? 0.18 : 0.08),
                        lineWidth: 1
                    )
            )
            .contentShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .onDisappear { resetTask?.cancel() }
        .accessibilityLabel(copied ? "Copied response" : "Copy response")
        .help(copied ? "Copied to clipboard" : "Copy response")
    }
}

// MARK: - Block + Inline Markdown Parser & Renderer

enum ChatMarkdownBlock: Equatable {
    struct ListItem: Equatable {
        let marker: String
        let text: String
        let depth: Int
    }

    case heading(level: Int, text: String)
    case paragraph(String)
    case bulletList([ListItem])
    case orderedList([ListItem])
    case blockquote(String)
    case codeBlock(language: String?, code: String)
    case divider
}

enum ChatMarkdown {
    static func parse(_ source: String) -> [ChatMarkdownBlock] {
        let normalized = source
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
        let lines = normalized.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)

        var blocks: [ChatMarkdownBlock] = []
        var paragraphLines: [String] = []
        var quoteLines: [String] = []
        var listKind: ListKind?
        var listItems: [ChatMarkdownBlock.ListItem] = []

        func flushParagraph() {
            guard !paragraphLines.isEmpty else { return }
            let joined = paragraphLines.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
            if !joined.isEmpty {
                blocks.append(.paragraph(joined))
            }
            paragraphLines.removeAll()
        }

        func flushQuote() {
            guard !quoteLines.isEmpty else { return }
            let joined = quoteLines.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
            if !joined.isEmpty {
                blocks.append(.blockquote(joined))
            }
            quoteLines.removeAll()
        }

        func flushList() {
            guard let kind = listKind, !listItems.isEmpty else { return }
            switch kind {
            case .bullet: blocks.append(.bulletList(listItems))
            case .ordered: blocks.append(.orderedList(listItems))
            }
            listKind = nil
            listItems.removeAll()
        }

        func flushAll() {
            flushParagraph()
            flushQuote()
            flushList()
        }

        var index = 0
        while index < lines.count {
            let line = lines[index]
            let trimmed = line.trimmingCharacters(in: .whitespaces)

            if let fence = parseFence(line) {
                flushAll()
                var codeLines: [String] = []
                index += 1
                while index < lines.count {
                    if isClosingFence(lines[index], character: fence.character, minLength: fence.length) {
                        index += 1
                        break
                    }
                    codeLines.append(lines[index])
                    index += 1
                }
                blocks.append(.codeBlock(language: fence.language, code: codeLines.joined(separator: "\n")))
                continue
            }

            if trimmed.isEmpty {
                flushAll()
                index += 1
                continue
            }

            if isHorizontalRule(trimmed) {
                flushAll()
                blocks.append(.divider)
                index += 1
                continue
            }

            if let heading = parseHeading(trimmed) {
                flushAll()
                blocks.append(.heading(level: heading.level, text: heading.text))
                index += 1
                continue
            }

            if let quoteText = parseBlockquote(trimmed) {
                flushParagraph()
                flushList()
                quoteLines.append(quoteText)
                index += 1
                continue
            }

            if let item = parseListItem(line) {
                flushParagraph()
                flushQuote()
                if listKind != item.kind {
                    flushList()
                    listKind = item.kind
                }
                listItems.append(ChatMarkdownBlock.ListItem(marker: item.marker, text: item.text, depth: item.depth))
                index += 1
                continue
            }

            if listKind != nil, !listItems.isEmpty, leadingSpaceCount(line) >= 2 {
                let last = listItems.removeLast()
                listItems.append(
                    ChatMarkdownBlock.ListItem(
                        marker: last.marker,
                        text: last.text + "\n" + trimmed,
                        depth: last.depth
                    )
                )
                index += 1
                continue
            }

            flushQuote()
            flushList()
            paragraphLines.append(trimmed)
            index += 1
        }

        flushAll()
        return blocks
    }

    static func inlineText(_ raw: String) -> AttributedString {
        let options = AttributedString.MarkdownParsingOptions(
            interpretedSyntax: .inlineOnlyPreservingWhitespace
        )
        guard var attributed = try? AttributedString(markdown: raw, options: options) else {
            return AttributedString(raw)
        }

        for run in Array(attributed.runs) {
            guard let intent = run.inlinePresentationIntent else { continue }
            if intent.contains(.code) {
                attributed[run.range][AttributeScopes.SwiftUIAttributes.FontAttribute.self] =
                    .system(size: 12.5, weight: intent.contains(.stronglyEmphasized) ? .semibold : .regular, design: .monospaced)
                attributed[run.range][AttributeScopes.SwiftUIAttributes.ForegroundColorAttribute.self] =
                    ChatPalette.codeInk
                attributed[run.range][AttributeScopes.SwiftUIAttributes.BackgroundColorAttribute.self] =
                    ChatPalette.inlineCodeFill
            } else if intent.contains(.stronglyEmphasized) {
                attributed[run.range][AttributeScopes.SwiftUIAttributes.ForegroundColorAttribute.self] = .white
            }
        }

        return attributed
    }

    private enum ListKind: Equatable {
        case bullet
        case ordered
    }

    private static func leadingSpaceCount(_ line: String) -> Int {
        var count = 0
        for ch in line {
            if ch == " " {
                count += 1
            } else if ch == "\t" {
                count += 2
            } else {
                break
            }
        }
        return count
    }

    private static func parseFence(_ line: String) -> (character: Character, length: Int, language: String?)? {
        guard leadingSpaceCount(line) <= 3 else { return nil }
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        guard let first = trimmed.first, first == "`" || first == "~" else { return nil }
        let count = trimmed.prefix { $0 == first }.count
        guard count >= 3 else { return nil }
        let info = trimmed.dropFirst(count).trimmingCharacters(in: .whitespaces)
        return (first, count, info.isEmpty ? nil : info)
    }

    private static func isClosingFence(_ line: String, character: Character, minLength: Int) -> Bool {
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        guard trimmed.count >= minLength else { return false }
        return trimmed.allSatisfy { $0 == character }
    }

    private static func isHorizontalRule(_ trimmed: String) -> Bool {
        let compact = trimmed.filter { !$0.isWhitespace }
        guard compact.count >= 3, let marker = compact.first, marker == "-" || marker == "*" || marker == "_" else {
            return false
        }
        return compact.allSatisfy { $0 == marker }
    }

    private static func parseHeading(_ trimmed: String) -> (level: Int, text: String)? {
        let hashes = trimmed.prefix { $0 == "#" }.count
        guard (1...6).contains(hashes) else { return nil }
        let afterHashes = trimmed.dropFirst(hashes)
        guard let first = afterHashes.first, first == " " || first == "\t" else { return nil }
        let text = afterHashes.trimmingCharacters(in: .whitespaces)
        return text.isEmpty ? nil : (hashes, text)
    }

    private static func parseBlockquote(_ trimmed: String) -> String? {
        guard trimmed.hasPrefix(">") else { return nil }
        var rest = trimmed.dropFirst()
        if rest.first == " " { rest = rest.dropFirst() }
        return String(rest)
    }

    private static func parseListItem(_ line: String) -> (kind: ListKind, marker: String, text: String, depth: Int)? {
        let indent = leadingSpaceCount(line)
        let depth = min(indent / 2, 3)
        let trimmed = line.trimmingCharacters(in: .whitespaces)

        for prefix in ["- ", "* ", "• "] where trimmed.hasPrefix(prefix) {
            let text = String(trimmed.dropFirst(prefix.count)).trimmingCharacters(in: .whitespaces)
            return text.isEmpty ? nil : (.bullet, "•", text, depth)
        }

        let digits = trimmed.prefix { $0.isNumber }
        guard !digits.isEmpty, digits.count <= 4 else { return nil }
        let remainder = trimmed.dropFirst(digits.count)
        guard let delimiter = remainder.first, delimiter == "." || delimiter == ")" else { return nil }
        let afterDelimiter = remainder.dropFirst()
        guard let space = afterDelimiter.first, space == " " || space == "\t" else { return nil }
        let text = afterDelimiter.trimmingCharacters(in: .whitespaces)
        guard !text.isEmpty else { return nil }
        return (.ordered, "\(digits).", text, depth)
    }
}

struct ChatMarkdownView: View {
    let blocks: [ChatMarkdownBlock]

    init(text: String) {
        self.blocks = ChatMarkdown.parse(text)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 11) {
            ForEach(Array(blocks.enumerated()), id: \.offset) { index, block in
                blockView(block)
                    .padding(.top, topSpacing(for: block, at: index))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func topSpacing(for block: ChatMarkdownBlock, at index: Int) -> CGFloat {
        guard index > 0 else { return 0 }
        if case .heading = block { return 5 }
        return 0
    }

    @ViewBuilder
    private func blockView(_ block: ChatMarkdownBlock) -> some View {
        switch block {
        case .heading(let level, let text):
            Text(ChatMarkdown.inlineText(text))
                .font(.system(size: headingSize(level), weight: level >= 3 ? .semibold : .bold))
                .foregroundStyle(.white)
                .lineSpacing(2)
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)

        case .paragraph(let text):
            Text(ChatMarkdown.inlineText(text))
                .font(.system(size: 13.5))
                .foregroundStyle(ChatPalette.bodyInk)
                .lineSpacing(4)
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)

        case .bulletList(let items):
            VStack(alignment: .leading, spacing: 6) {
                ForEach(Array(items.enumerated()), id: \.offset) { _, item in
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(item.depth == 0 ? "•" : "◦")
                            .font(.system(size: item.depth == 0 ? 13.5 : 12, weight: .bold))
                            .foregroundStyle(item.depth == 0 ? coral.opacity(0.9) : Color.secondary)
                            .frame(width: 12, alignment: .center)
                        Text(ChatMarkdown.inlineText(item.text))
                            .font(.system(size: 13.5))
                            .foregroundStyle(ChatPalette.bodyInk)
                            .lineSpacing(4)
                            .textSelection(.enabled)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(.leading, CGFloat(item.depth) * 16)
                }
            }

        case .orderedList(let items):
            VStack(alignment: .leading, spacing: 6) {
                ForEach(Array(items.enumerated()), id: \.offset) { _, item in
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(item.marker)
                            .font(.system(size: 12.5, weight: .semibold).monospacedDigit())
                            .foregroundStyle(coral.opacity(0.9))
                            .frame(minWidth: 18, alignment: .trailing)
                        Text(ChatMarkdown.inlineText(item.text))
                            .font(.system(size: 13.5))
                            .foregroundStyle(ChatPalette.bodyInk)
                            .lineSpacing(4)
                            .textSelection(.enabled)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(.leading, CGFloat(item.depth) * 16)
                }
            }

        case .blockquote(let text):
            HStack(alignment: .top, spacing: 10) {
                RoundedRectangle(cornerRadius: 1.5, style: .continuous)
                    .fill(coral.opacity(0.65))
                    .frame(width: 3)
                Text(ChatMarkdown.inlineText(text))
                    .font(.system(size: 13.5))
                    .foregroundStyle(Color.white.opacity(0.80))
                    .lineSpacing(4)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.vertical, 2)

        case .codeBlock(let language, let code):
            VStack(alignment: .leading, spacing: 0) {
                if let language {
                    Text(language)
                        .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 12)
                        .padding(.top, 8)
                        .padding(.bottom, 4)
                }
                ScrollView(.horizontal, showsIndicators: false) {
                    Text(verbatim: code)
                        .font(.system(size: 12.5, design: .monospaced))
                        .foregroundStyle(ChatPalette.codeInk)
                        .lineSpacing(3)
                        .textSelection(.enabled)
                        .padding(.horizontal, 12)
                        .padding(.top, language == nil ? 10 : 4)
                        .padding(.bottom, 10)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .background(ChatPalette.codeSurface, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(ChatPalette.codeStroke, lineWidth: 1)
            )

        case .divider:
            Divider()
                .overlay(Color.white.opacity(0.08))
                .padding(.vertical, 2)
        }
    }

    private func headingSize(_ level: Int) -> CGFloat {
        switch level {
        case 1: return 17
        case 2: return 15.5
        default: return 14
        }
    }
}
