import SwiftUI

/// 设置页：系统 `Form` + 分组内嵌列表样式，全部使用标准控件（Picker / Toggle / LabeledContent）
struct SettingsView: View {
    @EnvironmentObject private var library: LibraryStore
    @AppStorage("reader.mode") private var storedMode: String = ReaderMode.vertical.rawValue
    @AppStorage("reader.rtl") private var rightToLeft: Bool = false
    @AppStorage("reader.keepAwake") private var keepAwake: Bool = true

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("默认阅读模式", selection: $storedMode) {
                        Label("竖向连续滚动", systemImage: "arrow.up.arrow.down")
                            .tag(ReaderMode.vertical.rawValue)
                        Label("左右翻页", systemImage: "book")
                            .tag(ReaderMode.paged.rawValue)
                    }

                    Toggle("日漫从右往左", isOn: $rightToLeft)

                    Toggle("阅读时屏幕常亮", isOn: $keepAwake)
                } header: {
                    Text("阅读")
                } footer: {
                    Text("「日漫从右往左」只在左右翻页模式下生效，也可以在阅读器里随时切换。")
                }

                Section {
                    LabeledContent("漫画数量", value: "\(library.books.count) 本")
                    LabeledContent("占用空间", value: Self.formatBytes(library.totalSize))
                } header: {
                    Text("书库")
                } footer: {
                    Text("书库保存在「文件」App → 我的 iPhone → Kiok → KiokLibrary。")
                }

                Section {
                    LabeledContent("版本", value: "1.0（本地阅读器）")
                } header: {
                    Text("关于")
                } footer: {
                    Text("纯本地漫画阅读器。扩展源（规则源）入口将在后续版本接入。")
                }
            }
            .navigationTitle("设置")
        }
    }

    static func formatBytes(_ bytes: Int64) -> String {
        let formatter = ByteCountFormatter()
        formatter.countStyle = .file
        return formatter.string(fromByteCount: bytes)
    }
}