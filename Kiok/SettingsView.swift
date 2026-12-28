import SwiftUI

struct SettingsView: View {
    @EnvironmentObject private var library: LibraryStore
    @AppStorage("reader.mode") private var storedMode: String = ReaderMode.vertical.rawValue
    @AppStorage("reader.rtl") private var rightToLeft: Bool = false
    @AppStorage("reader.keepAwake") private var keepAwake: Bool = true

    var body: some View {
        NavigationStack {
            Form {
                Section("阅读") {
                    Picker("默认阅读模式", selection: $storedMode) {
                        Text("竖向连续滚动").tag(ReaderMode.vertical.rawValue)
                        Text("左右翻页").tag(ReaderMode.paged.rawValue)
                    }
                    Toggle("翻页从右往左（日漫）", isOn: $rightToLeft)
                    Toggle("阅读时屏幕常亮", isOn: $keepAwake)
                }

                Section("书库") {
                    LabeledContent("漫画数量", value: "\(library.books.count) 本")
                    LabeledContent("占用空间", value: Self.formatBytes(library.totalSize))
                    Text("书库位于「文件」App → 我的 iPhone → Kiok → KiokLibrary。")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }

                Section("关于") {
                    LabeledContent("版本", value: "1.0（第一版 · 本地阅读器）")
                    Text("纯本地漫画阅读器。扩展源（规则源）入口将在后续版本接入。")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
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