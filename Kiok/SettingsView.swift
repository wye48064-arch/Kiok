import SwiftUI

/// 设置页：系统 `Form` + 分组内嵌列表样式，全部使用标准控件（Picker / Toggle / LabeledContent）
struct SettingsView: View {
    @EnvironmentObject private var library: LibraryStore
    @EnvironmentObject private var extensions: ExtensionsStore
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
                    Text("「日漫从右往左」只在左右翻页模式下生效，也可以在阅读器里随时切换。本地与在线章节共用这些设置。")
                }

                Section {
                    LabeledContent("已安装站点", value: "\(extensions.installed.count) 个")
                    LabeledContent("规则包", value: "\(extensions.allRules.count) 个")
                    LabeledContent("仓库", value: "\(extensions.repos.count) 个")
                } header: {
                    Text("扩展源")
                } footer: {
                    Text("扩展源索引解析、规则匹配、搜索与图片加载全部在设备本地完成，不经过任何代理服务器。")
                }

                Section {
                    LabeledContent("漫画 AI 翻译", value: "规划中")
                    LabeledContent("自动上色", value: "规划中")
                } header: {
                    Text("AI 能力")
                } footer: {
                    Text("后续版本将接入端侧页面文字识别与翻译（使用你自备的翻译服务 API Key），不会把漫画图片上传到本项目服务器。")
                }

                Section {
                    LabeledContent("漫画数量", value: "\(library.books.count) 本")
                    LabeledContent("占用空间", value: Self.formatBytes(library.totalSize))
                } header: {
                    Text("本地书库")
                } footer: {
                    Text("书库保存在「文件」App → 我的 iPhone → Kiok → KiokLibrary。")
                }

                Section {
                    LabeledContent("版本", value: "2.0（本地阅读 + 扩展源）")
                } header: {
                    Text("关于")
                } footer: {
                    Text("纯端上漫画阅读器：本地 CBZ / ZIP / PDF / 图片文件夹阅读，加上 Mihon / Keiyoushi 扩展目录与端上规则引擎。")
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
