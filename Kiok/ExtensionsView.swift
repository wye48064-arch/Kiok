import SwiftUI

struct ExtensionsView: View {
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 18) {
                    Image(systemName: "puzzlepiece.extension")
                        .font(.system(size: 46))
                        .foregroundStyle(.secondary)
                        .padding(.top, 40)
                    Text("扩展源")
                        .font(.title2.weight(.semibold))
                    Text("第二阶段接入：纯端上规则源（自研 JS 规则引擎）。\n届时在这里粘贴规则源地址 → 安装站点 → 搜索并阅读。")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 28)

                    VStack(alignment: .leading, spacing: 12) {
                        roadmapRow("1", "本地书库与阅读器", done: true)
                        roadmapRow("2", "纯端上规则源（JS 规则引擎）", done: false)
                        roadmapRow("3", "AI 翻译 / 自动上色", done: false)
                    }
                    .padding(16)
                    .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 14))
                    .padding(.horizontal, 24)
                }
                .frame(maxWidth: .infinity)
            }
            .navigationTitle("扩展源")
        }
    }

    private func roadmapRow(_ index: String, _ title: String, done: Bool) -> some View {
        HStack(spacing: 10) {
            Text(index)
                .font(.caption.weight(.bold))
                .frame(width: 22, height: 22)
                .background(done ? Color.accentColor : Color.secondary.opacity(0.25), in: Circle())
                .foregroundStyle(done ? Color.white : Color.secondary)
            Text(title)
                .font(.subheadline)
            Spacer()
            Text(done ? "已完成" : "待接入")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }
}