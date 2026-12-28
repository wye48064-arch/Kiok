import SwiftUI

struct RootView: View {
    var body: some View {
        TabView {
            LibraryView()
                .tabItem { Label("书架", systemImage: "books.vertical") }
            ExtensionsView()
                .tabItem { Label("扩展源", systemImage: "puzzlepiece.extension") }
            SettingsView()
                .tabItem { Label("设置", systemImage: "gearshape") }
        }
    }
}