import SwiftUI
import UIKit

public struct CoverImage: View {
    let urlString: String?
    var size: CGFloat = 56
    var cornerRadius: CGFloat = 10
    var onImageLoaded: ((UIImage) -> Void)? = nil

    @Environment(\.palette) private var palette
    @State private var loadedImage: UIImage?
    @State private var loadedUrl: String?
    @State private var reloadToken: Int = 0

    public init(
        urlString: String?,
        size: CGFloat = 56,
        cornerRadius: CGFloat = 10,
        onImageLoaded: ((UIImage) -> Void)? = nil
    ) {
        self.urlString = urlString
        self.size = size
        self.cornerRadius = cornerRadius
        self.onImageLoaded = onImageLoaded
        if let urlString, !urlString.isEmpty {
            let px = Int(ceil(size * 2.0))
            if let hit = ImageCache.shared.cachedImage(for: urlString, maxPixel: px) {
                self._loadedImage = State(initialValue: hit)
                self._loadedUrl = State(initialValue: urlString)
            }
        }
    }

    public var body: some View {
        let maxPixel = Int(ceil(size * 2.0))
        let displayImage: UIImage? = {
            if let img = loadedImage, loadedUrl == urlString {
                return img
            }
            return urlString.flatMap { ImageCache.shared.cachedImage(for: $0, maxPixel: maxPixel) }
        }()
        Group {
            if let img = displayImage {
                Image(uiImage: img)
                    .resizable()
                    .scaledToFill()
            } else {
                placeholder
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        .onReceive(NotificationCenter.default.publisher(for: .xmproPurgeCoverBitmaps)) { _ in
            loadedImage = nil
            loadedUrl = nil
        }
        .onReceive(NotificationCenter.default.publisher(for: .xmproRestoreCoverBitmaps)) { _ in
            reloadToken &+= 1
        }
        .onDisappear {
            loadedImage = nil
            loadedUrl = nil
        }
        .task(id: "\(urlString ?? "")|\(reloadToken)") {
            guard let targetUrl = urlString, !targetUrl.isEmpty else {
                loadedImage = nil
                loadedUrl = nil
                return
            }
            if loadedUrl != targetUrl {
                loadedImage = nil
                loadedUrl = nil
            }
            if let hit = ImageCache.shared.cachedImage(for: targetUrl, maxPixel: maxPixel) {
                loadedImage = hit
                loadedUrl = targetUrl
                onImageLoaded?(hit)
                return
            }
            if let img = await ImageCache.shared.loadImage(urlString: targetUrl, maxPixel: maxPixel),
               !Task.isCancelled,
               urlString == targetUrl {
                loadedImage = img
                loadedUrl = targetUrl
                onImageLoaded?(img)
            }
        }
    }

    private var placeholder: some View {
        ZStack {
            Color.primary.opacity(0.06)
            Image(systemName: "waveform")
                .font(.system(size: max(14, size * 0.28)))
                .foregroundStyle(palette.textSecondary.opacity(0.45))
        }
    }
}

public struct SquareCoverImage: View {
    let urlString: String?
    var maxPixel: Int = 340
    var cornerRadius: CGFloat = 10

    @Environment(\.palette) private var palette
    @State private var loadedImage: UIImage?
    @State private var loadedUrl: String?
    @State private var reloadToken: Int = 0

    public init(urlString: String?, maxPixel: Int = 340, cornerRadius: CGFloat = 10) {
        self.urlString = urlString
        self.maxPixel = maxPixel
        self.cornerRadius = cornerRadius
        if let urlString, !urlString.isEmpty,
           let hit = ImageCache.shared.cachedImage(for: urlString, maxPixel: maxPixel) {
            self._loadedImage = State(initialValue: hit)
            self._loadedUrl = State(initialValue: urlString)
        }
    }

    public var body: some View {
        let displayImage: UIImage? = {
            if let img = loadedImage, loadedUrl == urlString {
                return img
            }
            return urlString.flatMap { ImageCache.shared.cachedImage(for: $0, maxPixel: maxPixel) }
        }()
        Color.primary.opacity(0.06)
            .aspectRatio(1, contentMode: .fit)
            .overlay {
                if let img = displayImage {
                    Image(uiImage: img)
                        .resizable()
                        .scaledToFill()
                } else {
                    Image(systemName: "waveform")
                        .font(.system(size: 26))
                        .foregroundStyle(palette.textSecondary.opacity(0.4))
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            .onReceive(NotificationCenter.default.publisher(for: .xmproPurgeCoverBitmaps)) { _ in
                loadedImage = nil
                loadedUrl = nil
            }
            .onReceive(NotificationCenter.default.publisher(for: .xmproRestoreCoverBitmaps)) { _ in
                reloadToken &+= 1
            }
            .onDisappear {
                loadedImage = nil
                loadedUrl = nil
            }
            .task(id: "\(urlString ?? "")|\(reloadToken)") {
                guard let targetUrl = urlString, !targetUrl.isEmpty else {
                    loadedImage = nil
                    loadedUrl = nil
                    return
                }
                if loadedUrl != targetUrl {
                    loadedImage = nil
                    loadedUrl = nil
                }
                if let hit = ImageCache.shared.cachedImage(for: targetUrl, maxPixel: maxPixel) {
                    loadedImage = hit
                    loadedUrl = targetUrl
                    return
                }
                if let img = await ImageCache.shared.loadImage(urlString: targetUrl, maxPixel: maxPixel),
                   !Task.isCancelled,
                   urlString == targetUrl {
                    loadedImage = img
                    loadedUrl = targetUrl
                }
            }
    }
}

public struct PillChip: View {
    let title: String
    let selected: Bool
    var compact: Bool = false
    let action: () -> Void

    @Environment(\.palette) private var palette

    public var body: some View {
        Button(action: action) {
            Text(title)
                .font(compact ? .caption.weight(selected ? .semibold : .medium) : .subheadline.weight(selected ? .semibold : .medium))
                .foregroundStyle(selected ? palette.onPrimaryContainer : palette.textPrimary)
                .padding(.horizontal, compact ? 11 : 14)
                .padding(.vertical, compact ? 6 : 7)
                .background(
                    Capsule(style: .continuous)
                        .fill(selected ? palette.primaryContainer : palette.cardHigh)
                )
        }
        .buttonStyle(.plain)
    }
}

public struct DownloadBadge: View {
    @Environment(\.palette) private var palette

    public var body: some View {
        Text("已下载")
            .font(.caption2.weight(.semibold))
            .foregroundStyle(palette.primary)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(
                Capsule().fill(palette.primary.opacity(0.14))
            )
    }
}

public struct ToastBanner: View {
    let message: String
    @Environment(\.palette) private var palette

    public var body: some View {
        Text(message)
            .font(.subheadline.weight(.medium))
            .foregroundStyle(palette.isDark ? Color.black : Color.white)
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .background(
                Capsule(style: .continuous)
                    .fill(palette.isDark ? Color.white.opacity(0.92) : Color.black.opacity(0.84))
            )
            .shadow(color: .black.opacity(0.18), radius: 8, y: 4)
            .transition(.move(edge: .bottom).combined(with: .opacity))
    }
}

public struct TierGridSheet: View {
    let title: String
    let total: Int
    let currentStart: Int
    let currentEnd: Int
    let onSelectRange: (Int, Int) -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.palette) private var palette
    @State private var startInput: String = ""
    @State private var endInput: String = ""
    @State private var inputError: String?

    private let columns = Array(repeating: GridItem(.flexible(), spacing: 10), count: 3)

    public var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    // Quick 100-episode tier grid
                    let tiers = Formatters.tiers(total: total, step: 100)
                    LazyVGrid(columns: columns, spacing: 10) {
                        ForEach(Array(tiers.enumerated()), id: \.offset) { _, tier in
                            let isSelected = (currentStart == tier.start && currentEnd == tier.end)
                            Button {
                                onSelectRange(tier.start, tier.end)
                                dismiss()
                            } label: {
                                Text("\(tier.start)-\(tier.end)")
                                    .font(.subheadline.monospacedDigit().weight(isSelected ? .semibold : .medium))
                                    .foregroundStyle(isSelected ? palette.onPrimaryContainer : palette.textPrimary)
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 12)
                                    .background(
                                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                                            .fill(isSelected ? palette.primaryContainer : palette.cardHigh)
                                    )
                            }
                            .buttonStyle(.plain)
                        }
                    }

                    Divider()

                    // Custom start/end range
                    VStack(alignment: .leading, spacing: 10) {
                        Text("自定义区间（共 \(total) 集）")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(palette.textPrimary)
                        HStack(spacing: 10) {
                            TextField("起始集", text: $startInput)
                                .keyboardType(.numberPad)
                                .textFieldStyle(.roundedBorder)
                            Text("至")
                                .foregroundStyle(palette.textSecondary)
                            TextField("结束集", text: $endInput)
                                .keyboardType(.numberPad)
                                .textFieldStyle(.roundedBorder)
                        }
                        if let inputError {
                            Text(inputError)
                                .font(.caption)
                                .foregroundStyle(.red)
                        }
                        HStack(spacing: 10) {
                            Button("显示全部") {
                                onSelectRange(1, total)
                                dismiss()
                            }
                            .buttonStyle(.bordered)

                            Spacer()

                            Button("查看区间") {
                                applyCustomRange()
                            }
                            .buttonStyle(.borderedProminent)
                            .tint(palette.primary)
                        }
                    }
                }
                .padding()
            }
            .background(palette.background)
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("关闭") { dismiss() }
                }
            }
            .onAppear {
                startInput = String(currentStart)
                endInput = String(currentEnd)
            }
        }
    }

    private func applyCustomRange() {
        let s = Int(startInput.trimmingCharacters(in: .whitespaces)) ?? 0
        let e = Int(endInput.trimmingCharacters(in: .whitespaces)) ?? 0
        guard s >= 1, e >= s, e <= total else {
            inputError = "请输入 1 到 \(total) 之间的有效起止集数"
            return
        }
        onSelectRange(s, e)
        dismiss()
    }
}
