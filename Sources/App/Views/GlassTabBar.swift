import SwiftUI
import UIKit

/// Kumone / Telegram LiquidLens-inspired floating glass capsule tab bar for iOS 16–25.
/// Supports both tap-to-switch (with re-tap to popToRoot) and dragging the indicator pill across tabs.
public struct GlassTabBar: View {
    @Binding var selection: MainDestination
    let onReselect: (MainDestination) -> Void

    @Environment(\.palette) private var palette
    @Environment(\.colorScheme) private var colorScheme
    @State private var dragTabIndex: Int?
    @State private var dragFraction: CGFloat?

    private let tabs = MainDestination.allCases
    private let itemWidth: CGFloat = 92
    private let barHeight: CGFloat = 60

    public init(selection: Binding<MainDestination>, onReselect: @escaping (MainDestination) -> Void) {
        self._selection = selection
        self.onReselect = onReselect
    }

    public var body: some View {
        let totalWidth = itemWidth * CGFloat(tabs.count) + 8
        let activeIdx = dragTabIndex ?? (tabs.firstIndex(of: selection) ?? 0)
        let pillCenterX: CGFloat = {
            if let frac = dragFraction {
                let minX = 4 + itemWidth / 2
                let maxX = totalWidth - 4 - itemWidth / 2
                return minX + (maxX - minX) * max(0, min(1, frac))
            }
            return 4 + itemWidth * (CGFloat(activeIdx) + 0.5)
        }()

        ZStack(alignment: .leading) {
            // Sliding translucent lens pill
            Capsule(style: .continuous)
                .fill(colorScheme == .dark ? Color.white.opacity(0.11) : Color.black.opacity(0.075))
                .frame(width: itemWidth - 6, height: barHeight - 8)
                .position(x: pillCenterX, y: barHeight / 2)
                .animation(.spring(response: 0.34, dampingFraction: 0.82), value: activeIdx)
                .animation(.interactiveSpring(response: 0.16, dampingFraction: 0.9), value: dragFraction)

            HStack(spacing: 0) {
                ForEach(Array(tabs.enumerated()), id: \.element.id) { idx, item in
                    let isSelected = (activeIdx == idx)
                    VStack(spacing: 3) {
                        Image(systemName: isSelected ? item.activeIcon : item.icon)
                            .font(.system(size: 19, weight: isSelected ? .semibold : .regular))
                        Text(item.title)
                            .font(.system(size: 10.5, weight: isSelected ? .semibold : .medium))
                    }
                    .foregroundStyle(isSelected ? palette.primary : palette.textSecondary)
                    .frame(width: itemWidth, height: barHeight)
                    .contentShape(Rectangle())
                    .onTapGesture {
                        if selection == item {
                            onReselect(item)
                        } else {
                            UISelectionFeedbackGenerator().selectionChanged()
                            withAnimation(AppAnimation.spring) {
                                selection = item
                            }
                        }
                    }
                }
            }
            .padding(.horizontal, 4)
        }
        .frame(width: totalWidth, height: barHeight)
        .compatGlass(interactive: true, in: Capsule(style: .continuous))
        .shadow(color: .black.opacity(colorScheme == .dark ? 0.38 : 0.12), radius: 14, y: 6)
        .gesture(
            DragGesture(minimumDistance: 12)
                .onChanged { value in
                    let usable = max(1, totalWidth - itemWidth)
                    let x = value.location.x - itemWidth / 2
                    let frac = max(0, min(1, x / usable))
                    dragFraction = frac
                    let nearest = Int((frac * CGFloat(tabs.count - 1)).rounded())
                    if nearest != dragTabIndex && tabs.indices.contains(nearest) {
                        dragTabIndex = nearest
                        UISelectionFeedbackGenerator().selectionChanged()
                        selection = tabs[nearest]
                    }
                }
                .onEnded { _ in
                    withAnimation(.spring(response: 0.34, dampingFraction: 0.82)) {
                        dragFraction = nil
                        dragTabIndex = nil
                    }
                }
        )
    }
}
