import SwiftUI

public enum ShomerColors {
    public static let accent = Color(red: 0.141, green: 0.416, blue: 0.922) // #246AEB
    public static let accentBright = Color(red: 0.282, green: 0.525, blue: 0.980) // #4886FA
    public static let warn = Color(red: 0.910, green: 0.349, blue: 0.047)
    public static let ok = Color(red: 0.086, green: 0.639, blue: 0.290)
    public static let bad = Color(red: 0.851, green: 0.176, blue: 0.125)

    public static func barColor(status: String) -> Color {
        switch status {
        case "ok", "free": return accent
        case "low", "cooldown": return warn
        default: return .secondary
        }
    }

    public static func pacingColor(_ zone: PacingZone) -> Color {
        switch zone {
        case .green: return ok
        case .amber: return warn
        case .red: return bad
        }
    }

    public static func brandColor(for domain: String) -> Color {
        let hex: [String: UInt32] = [
            "youtube.com": 0xFF8FA3, "tiktok.com": 0x6EDCD9, "instagram.com": 0xC4A5FF,
            "reddit.com": 0xFFAD7A, "x.com": 0x90B4FA, "twitter.com": 0x7CC4FA,
            "facebook.com": 0x7DA8F8, "netflix.com": 0xFA9198, "hulu.com": 0x7BE3B5,
            "twitch.tv": 0xB5A0FF, "pinterest.com": 0xF794AD, "amazon.com": 0xFFC278,
            "linkedin.com": 0x7FB5F0, "discord.com": 0x9BA6FF, "spotify.com": 0x7CE0A6,
        ]
        if let v = hex[domain.lowercased()] {
            return Color(red: Double((v >> 16) & 255) / 255, green: Double((v >> 8) & 255) / 255, blue: Double(v & 255) / 255)
        }
        let palette: [Color] = [
            Color(red: 0.49, green: 0.66, blue: 0.97), // light periwinkle blue
            Color(red: 0.43, green: 0.86, blue: 0.85), // airy pastel aqua
            Color(red: 0.77, green: 0.65, blue: 1.00), // light lilac pastel
            Color(red: 0.48, green: 0.89, blue: 0.71), // fresh pastel mint
            Color(red: 1.00, green: 0.68, blue: 0.48), // warm pastel apricot
            Color(red: 1.00, green: 0.56, blue: 0.64), // soft pastel rose
        ]
        let hash = domain.unicodeScalars.reduce(7) { ($0 &* 31 &+ Int($1.value)) }
        return palette[abs(hash) % palette.count]
    }
}

public extension Animation {
    static let shomer = Animation.smooth(duration: 0.32)
}

public struct ShomerRing: View {
    public var progress: Double
    public var lineWidth: CGFloat
    public var color: Color

    public init(progress: Double, lineWidth: CGFloat = 12, color: Color = ShomerColors.accent) {
        self.progress = max(0, min(1, progress))
        self.lineWidth = lineWidth
        self.color = color
    }

    public var body: some View {
        ZStack {
            Circle()
                .stroke(Color.primary.opacity(0.08), lineWidth: lineWidth)
            Circle()
                .trim(from: 0, to: progress)
                .stroke(color, style: StrokeStyle(lineWidth: lineWidth, lineCap: progress > 0.01 ? .round : .butt))
                .rotationEffect(.degrees(-90))
                .animation(.shomer, value: progress)
        }
    }
}

public struct PacingPill: View {
    public let pacing: PacingRuntime

    public init(pacing: PacingRuntime) {
        self.pacing = pacing
    }

    public var body: some View {
        let c = ShomerColors.pacingColor(pacing.zone)
        HStack(spacing: 4) {
            Circle().fill(c).frame(width: 6, height: 6)
            Text(pacing.sessionSec >= 60 ? "\(ShomerFormat.hm(Double(pacing.sessionSec) / 60.0)) · \(String(format: "%.1f×", pacing.multiplier))" : "\(String(format: "%.1f×", pacing.multiplier)) pace")
                .font(.caption.weight(.semibold))
                .monospacedDigit()
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(c.opacity(0.14), in: Capsule())
        .foregroundStyle(c)
    }
}

public struct LimitChip: View {
    public let limit: LimitStatus
    public let nextReset: Double

    public init(limit: LimitStatus, nextReset: Double) {
        self.limit = limit
        self.nextReset = nextReset
    }

    public var body: some View {
        let info: (String, Color) = {
            if !limit.applies { return ("Not today", .secondary) }
            switch limit.status {
            case "focus": return ("Focus", .secondary)
            case "quiet": return ("Quiet hours", .secondary)
            case "cooldown":
                if let u = limit.pacing?.cooldownUntil { return ("Break · \(ShomerFormat.timeOf(u))", ShomerColors.warn) }
                return ("Break", ShomerColors.warn)
            case "off": return ("Blocked · \(ShomerFormat.timeOf(nextReset))", .secondary)
            case "low": return ("\(ShomerFormat.hm(limit.leftSec / 60)) left", ShomerColors.warn)
            default: return ("\(ShomerFormat.hm(limit.leftSec / 60)) left", ShomerColors.accent)
            }
        }()

        Text(info.0)
            .font(.caption.weight(.semibold))
            .monospacedDigit()
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(info.1.opacity(0.13), in: Capsule())
            .foregroundStyle(info.1)
    }
}

/// Fetches a site's favicon via the provided URL (authenticated local/LAN endpoint or data URI) with quiet globe fallback.
public struct SiteIconView: View {
    public let domain: String
    public let url: URL?
    public var size: CGFloat

    public init(domain: String, url: URL?, size: CGFloat = 24) {
        self.domain = domain
        self.url = url
        self.size = size
    }

    public var body: some View {
        Group {
            if let url {
                if url.scheme == "data",
                   let comma = url.absoluteString.firstIndex(of: ","),
                   let data = Data(base64Encoded: String(url.absoluteString[url.absoluteString.index(after: comma)...])),
                   let img = platformImage(from: data) {
                    img.resizable().scaledToFit()
                } else {
                    AsyncImage(url: url) { phase in
                        switch phase {
                        case .success(let image):
                            image.resizable().scaledToFit()
                        default:
                            fallbackGlobe
                        }
                    }
                }
            } else {
                fallbackGlobe
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: size * 0.24, style: .continuous))
    }

    private var fallbackGlobe: some View {
        Image(systemName: "globe")
            .resizable()
            .scaledToFit()
            .padding(size * 0.14)
            .foregroundStyle(.secondary)
    }

    private func platformImage(from data: Data) -> Image? {
        #if os(iOS)
        guard let ui = UIImage(data: data) else { return nil }
        return Image(uiImage: ui)
        #elseif os(macOS)
        guard let ns = NSImage(data: data) else { return nil }
        return Image(nsImage: ns)
        #endif
    }
}

// MARK: - Liquid Glass & Interactive Tile Modifiers

public struct ShomerGlassModifier: ViewModifier {
    public let cornerRadius: CGFloat
    public let interactive: Bool

    @Environment(\.colorScheme) private var colorScheme
    private static let snapMode = ProcessInfo.processInfo.environment["SHOMER_SNAP"] != nil

    public func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        if Self.snapMode {
            content
                .background(
                    colorScheme == .dark ? Color.white.opacity(0.065) : Color.white.opacity(0.76),
                    in: shape
                )
                .overlay(shape.strokeBorder(Color.primary.opacity(0.10), lineWidth: 0.75))
        } else if #available(macOS 26.0, iOS 26.0, *) {
            content
                .glassEffect(interactive ? .regular.interactive() : .regular, in: shape)
        } else {
            content
                .background(.regularMaterial, in: shape)
                .overlay(shape.strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.75))
        }
    }
}

public struct ShomerInteractiveTileModifier: ViewModifier {
    public let cornerRadius: CGFloat
    @State private var hovering = false

    public func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        content
            .modifier(ShomerGlassModifier(cornerRadius: cornerRadius, interactive: true))
            .overlay(
                shape.strokeBorder(ShomerColors.accent.opacity(hovering ? 0.36 : 0.08), lineWidth: hovering ? 1.2 : 0.6)
            )
            .scaleEffect(hovering ? 1.008 : 1.0)
            .animation(.spring(response: 0.24, dampingFraction: 0.76), value: hovering)
            .onHover { hovering = $0 }
    }
}

public extension View {
    func shomerGlass(cornerRadius: CGFloat = 20, interactive: Bool = false) -> some View {
        modifier(ShomerGlassModifier(cornerRadius: cornerRadius, interactive: interactive))
    }

    func shomerInteractiveTile(cornerRadius: CGFloat = 18) -> some View {
        modifier(ShomerInteractiveTileModifier(cornerRadius: cornerRadius))
    }

    @ViewBuilder
    func shomerGlassContainer(spacing: CGFloat = 14) -> some View {
        if #available(macOS 26.0, iOS 26.0, *) {
            GlassEffectContainer(spacing: spacing) { self }
        } else {
            self
        }
    }

    @ViewBuilder
    func shomerGlassPill(accented: Bool = false) -> some View {
        if #available(macOS 26.0, iOS 26.0, *) {
            if accented {
                self.glassEffect(.regular.tint(ShomerColors.accent).interactive(), in: Capsule())
            } else {
                self.glassEffect(.regular.interactive(), in: Capsule())
            }
        } else {
            self.background(accented ? ShomerColors.accent.opacity(0.22) : Color.primary.opacity(0.08), in: Capsule())
        }
    }
}

public struct ShomerAmbientBackdrop: View {
    public init() {}

    public var body: some View {
        ZStack {
            #if os(macOS)
            Color(nsColor: .windowBackgroundColor)
            #else
            Color(.systemGroupedBackground)
            #endif
            RadialGradient(
                colors: [ShomerColors.accent.opacity(0.14), .clear],
                center: .topLeading,
                startRadius: 20,
                endRadius: 520
            )
            RadialGradient(
                colors: [ShomerColors.accentBright.opacity(0.10), .clear],
                center: .bottomTrailing,
                startRadius: 20,
                endRadius: 480
            )
        }
        .ignoresSafeArea()
    }
}
