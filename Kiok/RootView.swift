import SwiftUI

/// 底部标签页栏：书架 / 扩展源 / 设置
///
/// iOS 26+ 由系统自动渲染为悬浮的 Liquid Glass 标签页栏，
/// 并在向下滚动时自动最小化；旧系统保持标准标签页栏。
struct RootView: View {
    var body: some View {
        TabView {
            LibraryView()
                .tabItem {
                    Label("书架", systemImage: "books.vertical.fill")
                }

            ExtensionsView()
                .tabItem {
                    Label("扩展源", systemImage: "puzzlepiece.extension.fill")
                }

            SettingsView()
                .tabItem {
                    Label("设置", systemImage: "gearshape.fill")
                }
        }
        .modifier(KiokTabBarModifier())
    }
}

private struct KiokTabBarModifier: ViewModifier {
    func body(content: Content) -> some View {
        #if compiler(>=6.2)
        if #available(iOS 26.0, *) {
            content.tabBarMinimizeBehavior(.onScrollDown)
        } else {
            content
        }
        #else
        content
        #endif
    }
}
