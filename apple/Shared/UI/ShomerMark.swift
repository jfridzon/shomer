import SwiftUI

/// The Shomer mark: exact 1024x1024 geometry of the Hebrew letter shin padlock.
/// Supports both `lift` (vertical lift with anchored left leg) and `pivot` (mechanical swing around left leg).
public struct ShomerMarkView: View, Animatable {
    public var isOpen: Bool
    public var style: LockAnimStyle
    public var tint: Color
    public var animatedHeadroom: Bool

    private var progress: CGFloat

    public var animatableData: CGFloat {
        get { progress }
        set { progress = newValue }
    }

    public init(isOpen: Bool, style: LockAnimStyle = .lift, tint: Color = ShomerColors.accent, animatedHeadroom: Bool = true) {
        self.isOpen = isOpen
        self.style = style
        self.tint = tint
        self.animatedHeadroom = animatedHeadroom
        self.progress = isOpen ? 1 : 0
    }

    public var body: some View {
        Canvas { context, size in
            let vbX: CGFloat = 290
            let vbY: CGFloat = animatedHeadroom ? 140 : 245
            let vbW: CGFloat = 452
            let vbH: CGFloat = animatedHeadroom ? 647 : 542

            let scale = min(size.width / vbW, size.height / vbH)
            let drawW = vbW * scale
            let drawH = vbH * scale
            let tx = (size.width - drawW) / 2 - vbX * scale
            let ty = (size.height - drawH) / 2 - vbY * scale

            context.translateBy(x: tx, y: ty)
            context.scaleBy(x: scale, y: scale)

            context.fill(ShomerMarkGeometry.bodyPath(), with: .color(tint))

            if style == .pivot {
                let p = max(0, min(1, progress))
                let pop = 10.0 * sin(min(1, p * 1.6) * .pi * 0.5)
                let angle = -26.0 * p
                let pivot = CGPoint(x: 396.0, y: 444.50)
                var shackle = ShomerMarkGeometry.shacklePath(lift: 0)
                let toOrigin = CGAffineTransform(translationX: -pivot.x, y: -pivot.y)
                let rot = CGAffineTransform(rotationAngle: angle * .pi / 180.0)
                let back = CGAffineTransform(translationX: pivot.x, y: pivot.y - pop)
                shackle = shackle.applying(toOrigin.concatenating(rot).concatenating(back))
                context.fill(shackle, with: .color(tint))
            } else {
                let lift = -105.0 * progress
                context.fill(ShomerMarkGeometry.shacklePath(lift: lift), with: .color(tint))
            }
        }
        .aspectRatio(animatedHeadroom ? (452.0 / 647.0) : (452.0 / 542.0), contentMode: .fit)
    }
}

public struct InteractiveShomerMark: View {
    public var style: LockAnimStyle
    public var sound: LockSoundPreset
    public var size: CGFloat
    public var startOpen: Bool

    @State private var isOpen: Bool
    @State private var isBusy = false
    @State private var isHovering = false
    @State private var isPressed = false
    @State private var scaleX: CGFloat = 1
    @State private var scaleY: CGFloat = 1
    @State private var yOffset: CGFloat = 0
    @State private var tiltDeg: Double = 0

    public init(style: LockAnimStyle, sound: LockSoundPreset, size: CGFloat = 96, startOpen: Bool = false) {
        self.style = style
        self.sound = sound
        self.size = size
        self.startOpen = startOpen
        _isOpen = State(initialValue: startOpen)
    }

    public var body: some View {
        ShomerMarkView(isOpen: isOpen, style: style)
            .frame(height: size)
            .scaleEffect(
                x: scaleX * (isPressed ? 0.90 : isHovering ? 1.04 : 1.0),
                y: scaleY * (isPressed ? 0.88 : isHovering ? 1.04 : 1.0)
            )
            .offset(y: yOffset + (isPressed ? 2.5 : isHovering ? -1.5 : 0))
            .rotationEffect(.degrees(tiltDeg))
            .shadow(color: ShomerColors.accent.opacity(isHovering ? 0.28 : 0), radius: isHovering ? 10 : 0, y: 2)
            .padding(2)
            .contentShape(Rectangle())
            .onHover { hovering in
                withAnimation(.spring(response: 0.26, dampingFraction: 0.72)) {
                    isHovering = hovering
                }
            }
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { _ in
                        if !isPressed {
                            withAnimation(.spring(response: 0.16, dampingFraction: 0.6)) {
                                isPressed = true
                            }
                        }
                    }
                    .onEnded { _ in
                        withAnimation(.spring(response: 0.22, dampingFraction: 0.52)) {
                            isPressed = false
                        }
                        replay()
                    }
            )
            .onAppear {
                if startOpen {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
                        withAnimation(.spring(response: 0.34, dampingFraction: 0.62)) {
                            isOpen = false
                        }
                    }
                }
            }
    }

    private func replay() {
        guard !isBusy else { return }
        isBusy = true
        let nextOpen = !isOpen

        // Whole-lock spring kick when popping open, then cushion slam when locking shut.
        withAnimation(.spring(response: 0.30, dampingFraction: 0.50)) {
            isOpen = nextOpen
            if nextOpen {
                scaleX = 1.04
                scaleY = 1.03
                yOffset = -3.5
                tiltDeg = -2.2
            } else {
                scaleX = 1.06
                scaleY = 0.92
                yOffset = 3.0
                tiltDeg = 1.6
            }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.16) {
            withAnimation(.spring(response: 0.34, dampingFraction: 0.58)) {
                scaleX = 1
                scaleY = 1
                yOffset = 0
                tiltDeg = 0
            }
        }

        if sound != .off {
            if nextOpen {
                ShomerSoundPlayer.shared.play(sound, unlock: true)
            } else {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.18) {
                    ShomerSoundPlayer.shared.play(sound, unlock: false)
                }
            }
        }

        DispatchQueue.main.asyncAfter(deadline: .now() + 0.52) {
            if isOpen {
                withAnimation(.spring(response: 0.26, dampingFraction: 0.54)) {
                    isOpen = false
                    scaleX = 1.06
                    scaleY = 0.91
                    yOffset = 3.2
                    tiltDeg = -1.6
                }
                if sound != .off {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.18) {
                        ShomerSoundPlayer.shared.play(sound, unlock: false)
                    }
                }
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.16) {
                    withAnimation(.spring(response: 0.36, dampingFraction: 0.55)) {
                        scaleX = 1
                        scaleY = 1
                        yOffset = 0
                        tiltDeg = 0
                    }
                    isBusy = false
                }
            } else {
                isBusy = false
            }
        }
    }
}

public enum ShomerMarkGeometry {
    /// Body of the shin lock in v2 optically balanced 1024x1024 coordinates (left wall 67px, right wall 73px).
    public static func bodyPath() -> Path {
        var p = Path()
        // Outer U frame
        p.move(to: CGPoint(x: 319.00, y: 489.50))
        p.addLine(to: CGPoint(x: 360.00, y: 489.50))
        p.addQuadCurve(to: CGPoint(x: 373.00, y: 502.50), control: CGPoint(x: 373.00, y: 489.50))
        p.addLine(to: CGPoint(x: 373.00, y: 678.50))
        p.addArc(center: CGPoint(x: 394.00, y: 678.50), radius: 21.0, startAngle: .degrees(180), endAngle: .degrees(90), clockwise: true)
        p.addLine(to: CGPoint(x: 638.00, y: 699.50))
        p.addArc(center: CGPoint(x: 638.00, y: 684.50), radius: 15.0, startAngle: .degrees(90), endAngle: .degrees(0), clockwise: true)
        p.addLine(to: CGPoint(x: 653.00, y: 502.50))
        p.addQuadCurve(to: CGPoint(x: 666.00, y: 489.50), control: CGPoint(x: 653.00, y: 489.50))
        p.addLine(to: CGPoint(x: 713.00, y: 489.50))
        p.addQuadCurve(to: CGPoint(x: 726.00, y: 502.50), control: CGPoint(x: 726.00, y: 489.50))
        p.addLine(to: CGPoint(x: 726.00, y: 681.50))
        p.addArc(center: CGPoint(x: 638.00, y: 681.50), radius: 88.0, startAngle: .degrees(0), endAngle: .degrees(90), clockwise: false)
        p.addLine(to: CGPoint(x: 394.00, y: 769.50))
        p.addArc(center: CGPoint(x: 394.00, y: 681.50), radius: 88.0, startAngle: .degrees(90), endAngle: .degrees(180), clockwise: false)
        p.addLine(to: CGPoint(x: 306.00, y: 502.50))
        p.addQuadCurve(to: CGPoint(x: 319.00, y: 489.50), control: CGPoint(x: 306.00, y: 489.50))
        p.closeSubpath()

        // Inner curved middle leg + optically shifted keyhole node (+5px, exact SVG geometry)
        p.move(to: CGPoint(x: 370.00, y: 632.30))
        p.addCurve(to: CGPoint(x: 473.76, y: 565.38), control1: CGPoint(x: 432.13, y: 630.13), control2: CGPoint(x: 469.49, y: 606.04))
        // A 47.50 47.50 0 1 1 566.18 585.03 -> circle centered at (521.0, 570.38) radius 47.50
        let startAng = atan2(565.38 - 570.38, 473.76 - 521.0)
        let endAng = atan2(585.03 - 570.38, 566.18 - 521.0)
        p.addArc(center: CGPoint(x: 521.0, y: 570.38), radius: 47.50, startAngle: .radians(startAng), endAngle: .radians(endAng), clockwise: false)
        p.addCurve(to: CGPoint(x: 370.00, y: 670.10), control1: CGPoint(x: 551.78, y: 629.33), control2: CGPoint(x: 465.46, y: 666.77))
        p.closeSubpath()
        return p
    }

    /// Parametric shackle: `lift` shifts the arch & right leg vertically (0 = closed, -105 = open),
    /// while the left leg stays anchored down to y = 464.50.
    public static func shacklePath(lift: CGFloat) -> Path {
        let ya = 412.50 + lift
        let yrc = 452.50 + lift
        let yrb = 464.50 + lift
        let ylBot: CGFloat = 464.50
        let ylCap: CGFloat = 452.50

        var p = Path()
        p.move(to: CGPoint(x: 366.00, y: ylCap))
        p.addLine(to: CGPoint(x: 366.00, y: ya))
        p.addArc(center: CGPoint(x: 516.00, y: ya), radius: 150.0, startAngle: .degrees(180), endAngle: .degrees(0), clockwise: false)
        p.addLine(to: CGPoint(x: 666.00, y: yrc))
        p.addQuadCurve(to: CGPoint(x: 654.00, y: yrb), control: CGPoint(x: 666.00, y: yrb))
        p.addLine(to: CGPoint(x: 618.00, y: yrb))
        p.addQuadCurve(to: CGPoint(x: 606.00, y: yrc), control: CGPoint(x: 606.00, y: yrb))
        p.addLine(to: CGPoint(x: 606.00, y: ya))
        p.addArc(center: CGPoint(x: 516.00, y: ya), radius: 90.0, startAngle: .degrees(0), endAngle: .degrees(180), clockwise: true)
        p.addLine(to: CGPoint(x: 426.00, y: ylCap))
        p.addQuadCurve(to: CGPoint(x: 414.00, y: ylBot), control: CGPoint(x: 426.00, y: ylBot))
        p.addLine(to: CGPoint(x: 378.00, y: ylBot))
        p.addQuadCurve(to: CGPoint(x: 366.00, y: ylCap), control: CGPoint(x: 366.00, y: ylBot))
        p.closeSubpath()
        return p
    }
}
