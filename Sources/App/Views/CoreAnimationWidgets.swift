import SwiftUI
import UIKit

// MARK: - Zero-CPU CoreAnimation Marquee Text (Kumone-inspired)

public struct MarqueeText: UIViewRepresentable {
    public let text: String
    public let font: UIFont
    public let color: UIColor
    public var speed: CGFloat = 34
    public var pauseDuration: CFTimeInterval = 2.0

    public init(text: String, font: UIFont, color: UIColor, speed: CGFloat = 34, pauseDuration: CFTimeInterval = 2.0) {
        self.text = text
        self.font = font
        self.color = color
        self.speed = speed
        self.pauseDuration = pauseDuration
    }

    public func makeUIView(context: Context) -> MarqueeContainerView {
        MarqueeContainerView()
    }

    public func updateUIView(_ uiView: MarqueeContainerView, context: Context) {
        uiView.configure(text: text, font: font, color: color, speed: speed, pauseDuration: pauseDuration)
    }

    public func sizeThatFits(_ proposal: ProposedViewSize, uiView: MarqueeContainerView, context: Context) -> CGSize? {
        let height = ceil(font.lineHeight)
        let width = proposal.width ?? uiView.intrinsicTextWidth
        return CGSize(width: width, height: height)
    }
}

public final class MarqueeContainerView: UIView {
    private let textLayer1 = CATextLayer()
    private let textLayer2 = CATextLayer()
    private let contentContainer = CALayer()
    private let fadeMask = CAGradientLayer()

    private var currentText = ""
    private var currentFont = UIFont.systemFont(ofSize: 16, weight: .semibold)
    private var currentColor = UIColor.label
    private var currentSpeed: CGFloat = 34
    private var currentPause: CFTimeInterval = 2.0
    private var laidOutSignature = ""
    public private(set) var intrinsicTextWidth: CGFloat = 0

    override init(frame: CGRect) {
        super.init(frame: frame)
        clipsToBounds = true
        layer.addSublayer(contentContainer)
        for tl in [textLayer1, textLayer2] {
            tl.contentsScale = UIScreen.main.scale
            tl.alignmentMode = .left
            tl.isWrapped = false
            contentContainer.addSublayer(tl)
        }
        fadeMask.startPoint = CGPoint(x: 0, y: 0.5)
        fadeMask.endPoint = CGPoint(x: 1, y: 0.5)
        fadeMask.colors = [
            UIColor.clear.cgColor,
            UIColor.black.cgColor,
            UIColor.black.cgColor,
            UIColor.clear.cgColor,
        ]
    }

    required init?(coder: NSCoder) { fatalError() }

    public func configure(text: String, font: UIFont, color: UIColor, speed: CGFloat, pauseDuration: CFTimeInterval) {
        let changed = (text != currentText || font != currentFont || color != currentColor)
        currentText = text
        currentFont = font
        currentColor = color
        currentSpeed = speed
        currentPause = pauseDuration
        if changed {
            intrinsicTextWidth = ceil((text as NSString).size(withAttributes: [.font: font]).width)
            laidOutSignature = ""
            setNeedsLayout()
        }
    }

    public override func layoutSubviews() {
        super.layoutSubviews()
        let sig = "\(currentText)|\(Int(bounds.width))|\(Int(bounds.height))"
        guard sig != laidOutSignature, bounds.width > 0, bounds.height > 0 else { return }
        laidOutSignature = sig

        contentContainer.removeAllAnimations()
        let h = ceil(currentFont.lineHeight)
        let y = (bounds.height - h) / 2
        let gap: CGFloat = 44

        for tl in [textLayer1, textLayer2] {
            tl.string = currentText
            tl.font = currentFont
            tl.fontSize = currentFont.pointSize
            tl.foregroundColor = currentColor.cgColor
        }

        if intrinsicTextWidth <= bounds.width + 1 {
            layer.mask = nil
            textLayer1.frame = CGRect(x: 0, y: y, width: bounds.width, height: h)
            textLayer2.isHidden = true
            contentContainer.frame = bounds
            return
        }

        textLayer2.isHidden = false
        let cycleDistance = intrinsicTextWidth + gap
        contentContainer.frame = CGRect(x: 0, y: 0, width: cycleDistance * 2, height: bounds.height)
        textLayer1.frame = CGRect(x: 0, y: y, width: intrinsicTextWidth + 4, height: h)
        textLayer2.frame = CGRect(x: cycleDistance, y: y, width: intrinsicTextWidth + 4, height: h)

        fadeMask.frame = bounds
        let edge = min(0.08, 12.0 / max(1, bounds.width))
        fadeMask.locations = [0, NSNumber(value: edge), NSNumber(value: 1 - edge), 1]
        layer.mask = fadeMask

        let scrollDuration = CFTimeInterval(cycleDistance / max(12, currentSpeed))
        let totalDuration = currentPause + scrollDuration
        let pauseFraction = currentPause / totalDuration

        let anim = CAKeyframeAnimation(keyPath: "transform.translation.x")
        anim.values = [0, 0, -cycleDistance]
        anim.keyTimes = [0, NSNumber(value: pauseFraction), 1]
        anim.duration = totalDuration
        anim.repeatCount = .infinity
        anim.isRemovedOnCompletion = false
        contentContainer.add(anim, forKey: "marquee")
    }
}

// MARK: - Zero-CPU CoreAnimation Equalizer Bars (Kumone-inspired)

public struct PlayingIndicator: UIViewRepresentable {
    public let isPlaying: Bool
    public let color: UIColor

    public init(isPlaying: Bool, color: UIColor) {
        self.isPlaying = isPlaying
        self.color = color
    }

    public func makeUIView(context: Context) -> PlayingBarsView {
        PlayingBarsView()
    }

    public func updateUIView(_ uiView: PlayingBarsView, context: Context) {
        uiView.configure(isPlaying: isPlaying, color: color)
    }
}

public final class PlayingBarsView: UIView {
    private var bars: [CALayer] = []
    private var active = false
    private var barColor: UIColor = .white

    override init(frame: CGRect) {
        super.init(frame: frame)
        for _ in 0..<3 {
            let l = CALayer()
            l.cornerRadius = 1.2
            l.anchorPoint = CGPoint(x: 0.5, y: 1.0)
            layer.addSublayer(l)
            bars.append(l)
        }
    }

    required init?(coder: NSCoder) { fatalError() }

    public func configure(isPlaying: Bool, color: UIColor) {
        barColor = color
        for b in bars { b.backgroundColor = color.cgColor }
        if active != isPlaying {
            active = isPlaying
            updateAnimations()
        }
    }

    public override func layoutSubviews() {
        super.layoutSubviews()
        let barW: CGFloat = 2.6
        let spacing: CGFloat = 2.2
        let totalW = CGFloat(bars.count) * barW + CGFloat(bars.count - 1) * spacing
        let startX = (bounds.width - totalW) / 2
        let h = bounds.height
        for (i, b) in bars.enumerated() {
            let x = startX + CGFloat(i) * (barW + spacing)
            b.bounds = CGRect(x: 0, y: 0, width: barW, height: h)
            b.position = CGPoint(x: x + barW / 2, y: h)
        }
        updateAnimations()
    }

    private func updateAnimations() {
        let durations: [CFTimeInterval] = [0.58, 0.44, 0.66]
        let minScales: [CGFloat] = [0.26, 0.34, 0.22]
        let maxScales: [CGFloat] = [0.95, 1.0, 0.85]
        for (i, b) in bars.enumerated() {
            b.removeAllAnimations()
            if active {
                let anim = CABasicAnimation(keyPath: "transform.scale.y")
                anim.fromValue = minScales[i]
                anim.toValue = maxScales[i]
                anim.duration = durations[i]
                anim.autoreverses = true
                anim.repeatCount = .infinity
                anim.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
                anim.isRemovedOnCompletion = false
                b.add(anim, forKey: "eq")
            } else {
                CATransaction.begin()
                CATransaction.setDisableActions(true)
                b.transform = CATransform3DMakeScale(1, 0.28, 1)
                CATransaction.commit()
            }
        }
    }
}

// MARK: - Apple Music / Kumone 4pt Minimal Scrubber

public struct NowPlayingScrubber: View {
    @ObservedObject var progress: PlaybackProgressStore
    let onSeek: (Int64) -> Void

    @State private var isDragging = false
    @State private var dragFraction: Double = 0

    public init(progress: PlaybackProgressStore, onSeek: @escaping (Int64) -> Void) {
        self.progress = progress
        self.onSeek = onSeek
    }

    public var body: some View {
        let total = max(1.0, Double(progress.durationMs))
        let liveFraction = max(0, min(1, Double(progress.positionMs) / total))
        let fraction = isDragging ? dragFraction : liveFraction
        let displayPosMs = Int64(fraction * total)
        let remainingMs = max(0, progress.durationMs - displayPosMs)

        VStack(spacing: 8) {
            GeometryReader { geo in
                let width = max(1, geo.size.width)
                let trackHeight: CGFloat = isDragging ? 7 : 4.5
                let knobSize: CGFloat = isDragging ? 13 : 0

                ZStack(alignment: .leading) {
                    Capsule(style: .continuous)
                        .fill(Color.white.opacity(0.24))
                        .frame(height: trackHeight)

                    Capsule(style: .continuous)
                        .fill(Color.white.opacity(isDragging ? 1.0 : 0.90))
                        .frame(width: max(trackHeight, width * fraction), height: trackHeight)

                    if isDragging {
                        Circle()
                            .fill(Color.white)
                            .frame(width: knobSize, height: knobSize)
                            .shadow(color: .black.opacity(0.28), radius: 4, y: 2)
                            .offset(x: max(0, min(width - knobSize, width * fraction - knobSize / 2)))
                    }
                }
                .frame(maxHeight: .infinity)
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { val in
                            if !isDragging {
                                withAnimation(AppAnimation.quick) { isDragging = true }
                            }
                            dragFraction = max(0, min(1, Double(val.location.x / width)))
                        }
                        .onEnded { val in
                            let finalFrac = max(0, min(1, Double(val.location.x / width)))
                            onSeek(Int64(finalFrac * total))
                            withAnimation(AppAnimation.quick) { isDragging = false }
                        }
                )
                .animation(AppAnimation.quick, value: isDragging)
            }
            .frame(height: 24)

            HStack {
                Text(Formatters.durationMs(displayPosMs))
                    .font(.caption2.monospacedDigit().weight(isDragging ? .semibold : .medium))
                    .foregroundStyle(Color.white.opacity(isDragging ? 0.95 : 0.62))
                Spacer()
                Text("-\(Formatters.durationMs(remainingMs))")
                    .font(.caption2.monospacedDigit().weight(.medium))
                    .foregroundStyle(Color.white.opacity(0.62))
            }
        }
    }
}

// MARK: - Lightweight Shimmer Skeleton

public struct SkeletonBox: View {
    var cornerRadius: CGFloat = 10
    @State private var shimmer = false

    public var body: some View {
        RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
            .fill(Color.primary.opacity(shimmer ? 0.10 : 0.05))
            .onAppear {
                withAnimation(.easeInOut(duration: 0.9).repeatForever(autoreverses: true)) {
                    shimmer = true
                }
            }
    }
}
