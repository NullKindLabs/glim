import SwiftUI

struct DashboardTile: View {
    let title: String
    let symbol: String
    let accent: Color
    let value: Int
    let maximum: Int
    let formatted: String
    let stale: Bool
    let onChange: (Int) -> Void
    let unpin: () -> Void

    @Environment(\.isEnabled) private var isEnabled
    @State private var isHovering = false
    @State private var isHoveringUnpin = false

    private static let fill = GlimTheme.graphite
    private static let stroke = Color(red: 41 / 255, green: 43 / 255, blue: 47 / 255)
    private static let strokeHover = GlimTheme.strokeHover
    private static let ink = GlimTheme.ink
    private static let mute = GlimTheme.muted
    private static let warning = Color(red: 1, green: 197 / 255, blue: 51 / 255)
    private static let cardShape = RoundedRectangle(cornerRadius: 12, style: .continuous)

    private var canSlide: Bool { maximum > 0 }

    private var sliderBinding: Binding<Double> {
        let ceiling = max(1, maximum)
        let clamped = min(max(value, 0), ceiling)
        return Binding(
            get: { Double(clamped) },
            set: { next in
                guard maximum > 0 else { return }
                let rounded = Int(next.rounded())
                onChange(min(max(rounded, 0), maximum))
            }
        )
    }

    var body: some View {
        let activeHover = isHovering && isEnabled
        let activeUnpinHover = isHoveringUnpin && isEnabled

        VStack(alignment: .leading, spacing: 0) {
            header(unpinHover: activeUnpinHover)
            Spacer(minLength: 8)
            readout
            Spacer(minLength: 8)
            slider
        }
        .padding(16)
        .frame(minWidth: 230, maxWidth: .infinity, minHeight: 136, maxHeight: 136, alignment: .topLeading)
        .background {
            ZStack {
                Self.cardShape.fill(Self.fill)
                RadialGradient(
                    stops: [
                        .init(
                            color: accent.opacity(isEnabled ? (activeHover ? 0.18 : 0.13) : 0.05),
                            location: 0
                        ),
                        .init(
                            color: accent.opacity(isEnabled ? 0.04 : 0.01),
                            location: 0.45
                        ),
                        .init(color: .clear, location: 1)
                    ],
                    center: UnitPoint(x: 0.08, y: 0.06),
                    startRadius: 0,
                    endRadius: 200
                )
            }
            .clipShape(Self.cardShape)
        }
        .overlay {
            Self.cardShape.strokeBorder(
                activeHover ? Self.strokeHover : Self.stroke,
                lineWidth: 1
            )
        }
        .contentShape(Self.cardShape)
        .onHover { isHovering = $0 }
        .animation(.easeOut(duration: 0.14), value: activeHover)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(title)
    }

    private func header(unpinHover: Bool) -> some View {
        HStack(spacing: 10) {
            ZStack {
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(accent.opacity(isEnabled ? 0.15 : 0.07))
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .strokeBorder(accent.opacity(isEnabled ? 0.24 : 0.10), lineWidth: 1)
                Image(systemName: symbol)
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(accent.opacity(isEnabled ? 1 : 0.45))
            }
            .frame(width: 26, height: 26)
            .accessibilityHidden(true)

            Text(title)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(Self.ink.opacity(isEnabled ? 1 : 0.45))
                .lineLimit(1)
                .truncationMode(.tail)

            Spacer(minLength: 4)

            Button(action: unpin) {
                Image(systemName: "minus.circle")
                    .font(.system(size: 13.5, weight: .regular))
                    .foregroundStyle(
                        unpinHover
                            ? Self.ink
                            : Self.mute.opacity(isEnabled ? 0.8 : 0.35)
                    )
                    .frame(width: 22, height: 22)
                    .background(
                        Circle()
                            .fill(Color.white.opacity(unpinHover ? 0.08 : 0))
                    )
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .onHover { isHoveringUnpin = $0 }
            .help("Unpin \(title)")
            .accessibilityLabel("Unpin \(title)")
        }
        .frame(maxWidth: .infinity)
    }

    private var readout: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(formatted)
                .font(.system(size: 26, weight: .medium))
                .monospacedDigit()
                .tracking(-0.3)
                .foregroundStyle(Self.ink.opacity(isEnabled ? 1 : 0.45))
                .lineLimit(1)
                .minimumScaleFactor(0.75)

            Spacer(minLength: 4)

            if stale {
                staleBadge
            }
        }
        .frame(maxWidth: .infinity)
    }

    private var staleBadge: some View {
        HStack(spacing: 4) {
            Circle()
                .fill(Self.warning.opacity(isEnabled ? 1 : 0.5))
                .frame(width: 5, height: 5)
                .accessibilityHidden(true)
            Text("Cached")
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(Self.warning.opacity(isEnabled ? 1 : 0.5))
        }
        .padding(.horizontal, 7)
        .padding(.vertical, 2.5)
        .background(
            RoundedRectangle(cornerRadius: 5, style: .continuous)
                .fill(Self.warning.opacity(isEnabled ? 0.15 : 0.07))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 5, style: .continuous)
                .strokeBorder(Self.warning.opacity(isEnabled ? 0.26 : 0.12), lineWidth: 1)
        )
        .fixedSize()
        .help("Cached reading — no fresh value from display")
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Stale reading")
        .accessibilityHint("Showing the last cached value")
    }

    private var slider: some View {
        let upperBound = Double(max(1, maximum))
        return Slider(value: sliderBinding, in: 0...upperBound)
            .tint(accent)
            .labelsHidden()
            .frame(maxWidth: .infinity)
            .disabled(!canSlide)
            .accessibilityLabel(title)
            .accessibilityValue(stale ? "\(formatted), stale reading" : formatted)
    }
}
