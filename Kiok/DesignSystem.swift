import SwiftUI

/// 尺寸与间距规范（对齐 HIG / Apple Design Resources）
enum KiokMetrics {
    /// HIG 最小可点按区域：44 × 44 pt
    static let touchTarget: CGFloat = 44
    /// 标准内容边距：16 pt
    static let margin: CGFloat = 16
    /// 紧凑间距：8 pt
    static let compactSpacing: CGFloat = 8
    /// 常规间距：12 pt
    static let regularSpacing: CGFloat = 12
    /// 区块间距：20 pt
    static let sectionSpacing: CGFloat = 20
    /// 封面 / 卡片圆角
    static let cardCornerRadius: CGFloat = 10
    /// 面板圆角（连续曲率）
    static let panelCornerRadius: CGFloat = 28
}

// MARK: - Liquid Glass / 标准材质

extension View {
    /// 给浮在内容之上的控件加材质：
    /// - iOS 26+：调用系统原生 Liquid Glass（`glassEffect`），不叠加任何手绘高光、描边或阴影
    /// - iOS 17–25：降级为系统 `ultraThinMaterial` 磨砂材质
    ///
    /// 仅用于导航 / 控制层（悬浮按钮、工具条、阅读器浮层），不用于内容层卡片。
    @ViewBuilder
    func kiokGlass<S: Shape>(in shape: S, tint: Color? = nil, interactive: Bool = false) -> some View {
        #if compiler(>=6.2)
        if #available(iOS 26.0, *) {
            modifier(KiokNativeGlass(shape: shape, tint: tint, interactive: interactive))
        } else {
            background(.ultraThinMaterial, in: shape)
        }
        #else
        background(.ultraThinMaterial, in: shape)
        #endif
    }

    /// 系统玻璃按钮（iOS 26+ 为 `.glass` / `.glassProminent`，旧系统降级为 `.bordered` / `.borderedProminent`）
    @ViewBuilder
    func kiokSystemGlassButton(prominent: Bool = false) -> some View {
        #if compiler(>=6.2)
        if #available(iOS 26.0, *) {
            if prominent {
                buttonStyle(.glassProminent)
            } else {
                buttonStyle(.glass)
            }
        } else if prominent {
            buttonStyle(.borderedProminent)
        } else {
            buttonStyle(.bordered)
        }
        #else
        if prominent {
            buttonStyle(.borderedProminent)
        } else {
            buttonStyle(.bordered)
        }
        #endif
    }
}

#if compiler(>=6.2)
@available(iOS 26.0, *)
private struct KiokNativeGlass<S: Shape>: ViewModifier {
    let shape: S
    let tint: Color?
    let interactive: Bool

    func body(content: Content) -> some View {
        var glass: Glass = .regular
        if let tint {
            glass = glass.tint(tint)
        }
        if interactive {
            glass = glass.interactive()
        }
        return content.glassEffect(glass, in: shape)
    }
}
#endif
