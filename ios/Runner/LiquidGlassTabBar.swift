import SwiftUI
import UIKit

// MARK: - 数据模型

struct LiquidTabItem: Identifiable, Equatable {
    let id: Int
    let symbol: String
    let title: String

    init(id: Int, symbol: String, title: String) {
        self.id = id
        self.symbol = symbol
        self.title = title
    }
}

/// 供 Flutter 与 SwiftUI 双向同步的选中状态。
final class LiquidTabBarModel: ObservableObject {
    @Published var selection: Int
    let items: [LiquidTabItem]
    var onSelect: ((Int) -> Void)?

    init(items: [LiquidTabItem], selection: Int) {
        self.items = items
        self.selection = selection
    }

    func select(_ index: Int) {
        guard index >= 0, index < items.count else { return }
        guard index != selection else { return }
        withAnimation(.spring(response: 0.42, dampingFraction: 0.76)) {
            selection = index
        }
        onSelect?(index)
    }
}

// MARK: - 官方 Liquid Glass 标签栏（iOS 26+）

/// 自定义底部工具栏的官方 Liquid Glass 实现。
///
/// - 使用 `GlassEffectContainer` 包裹整条工具栏与选中态玻璃胶囊，
///   相邻玻璃在同一容器内由系统自动做融合与形变，不会出现生硬的分层。
/// - 选中态玻璃通过 `glassEffectID` 绑定当前标签，切换标签时由系统在
///   两个位置之间做形态过渡（morph），不需要手写形变动画。
/// - `.regular.interactive()` 提供实时拾取下方颜色、折射、反光以及触摸时的动态形变；
///   这里不使用任何自定义高斯模糊来替代系统材质。
@available(iOS 26.0, *)
struct LiquidGlassTabBar: View {
    @ObservedObject var model: LiquidTabBarModel
    @Namespace private var selectionNamespace
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var selectionTint: Color {
        Color.accentColor.opacity(colorScheme == .dark ? 0.45 : 0.32)
    }

    var body: some View {
        GlassEffectContainer(spacing: 6) {
            // 一整块玻璃胶囊作为底，选中项是容器内另一块玻璃，两块玻璃由系统自动融合。
            HStack(spacing: 2) {
                ForEach(model.items) { item in
                    tabButton(item)
                }
            }
            .padding(5)
            .glassEffect(.regular.interactive(), in: Capsule())
        }
        .padding(.horizontal, 20)
        .padding(.bottom, 8)
        .animation(
            reduceMotion ? .none : .spring(response: 0.42, dampingFraction: 0.78),
            value: model.selection
        )
    }

    @ViewBuilder
    private func tabButton(_ item: LiquidTabItem) -> some View {
        let selected = model.selection == item.id
        Button {
            model.select(item.id)
        } label: {
            VStack(spacing: 3) {
                Image(systemName: item.symbol)
                    .font(.system(size: 19, weight: selected ? .semibold : .regular))
                Text(item.title)
                    .font(.system(size: 10.5, weight: selected ? .semibold : .regular))
                    .lineLimit(1)
            }
            .foregroundStyle(selected ? Color.accentColor : Color.primary.opacity(0.72))
            .frame(maxWidth: .infinity)
            .padding(.vertical, 9)
            .background {
                if selected {
                    // 同一 ID 在容器内移动，系统会自动完成玻璃的融合与形变过渡。
                    Color.clear
                        .glassEffect(
                            .regular.tint(selectionTint).interactive(),
                            in: Capsule()
                        )
                        .glassEffectID(item.id, in: selectionNamespace)
                }
            }
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(item.title)
        .accessibilityAddTraits(selected ? [.isSelected] : [])
    }
}

// MARK: - 低版本 / 降低透明度时的回退样式

struct LiquidTabBarFallback: View {
    @ObservedObject var model: LiquidTabBarModel
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        HStack(spacing: 6) {
            ForEach(model.items) { item in
                let selected = model.selection == item.id
                Button {
                    model.select(item.id)
                } label: {
                    VStack(spacing: 3) {
                        Image(systemName: item.symbol)
                            .font(.system(size: 19, weight: selected ? .semibold : .regular))
                        Text(item.title)
                            .font(.system(size: 10.5, weight: selected ? .semibold : .regular))
                            .lineLimit(1)
                    }
                    .foregroundStyle(selected ? Color.accentColor : Color.secondary)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 9)
                    .background(
                        Capsule().fill(
                            selected
                                ? Color.white.opacity(colorScheme == .dark ? 0.22 : 0.92)
                                : Color.clear
                        )
                    )
                }
                .buttonStyle(.plain)
            }
        }
        .padding(6)
        .background(.ultraThinMaterial, in: Capsule())
        .overlay(Capsule().stroke(Color.white.opacity(0.45), lineWidth: 0.8))
        .shadow(color: Color.black.opacity(0.12), radius: 16, y: 8)
        .padding(.horizontal, 20)
        .padding(.bottom, 8)
    }
}

/// 宿主视图：按系统版本与辅助透明度设置选择官方玻璃或回退样式。
struct LiquidTabBarHost: View {
    @ObservedObject var model: LiquidTabBarModel
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    var body: some View {
        if #available(iOS 26.0, *), !reduceTransparency {
            LiquidGlassTabBar(model: model)
        } else {
            LiquidTabBarFallback(model: model)
        }
    }
}
