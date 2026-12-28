import SwiftUI

/// 扩展源占位页：用系统 `ContentUnavailableView` 说明当前不可用的原因与后续计划
struct ExtensionsView: View {
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: KiokMetrics.sectionSpacing) {
                    ContentUnavailableView {
                        Label("扩展源即将推出", systemImage: "puzzlepiece.extension")
                    } description: {
                        Text("第二阶段将接入纯端上规则源：粘贴规则源地址、安装站点后，即可在 App 内搜索并阅读在线漫画。")
                    }

                    roadmapCard
                        .padding(.horizontal, KiokMetrics.margin)
                }
                .padding(.bottom, 24)
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle("扩展源")
        }
    }

    private var roadmapCard: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("版本路线图")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(.secondary)
                .padding(.horizontal, 16)
                .padding(.top, 14)
                .padding(.bottom, 8)

            Divider()
                .padding(.leading, 52)

            RoadmapRow(title: "本地书库与阅读器", status: .done)

            Divider()
                .padding(.leading, 52)

            RoadmapRow(title: "纯端上规则源（JS 规则引擎）", status: .planned)

            Divider()
                .padding(.leading, 52)

            RoadmapRow(title: "AI 翻译 · 自动上色", status: .planned)
        }
        .background(
            Color(.secondarySystemGroupedBackground),
            in: RoundedRectangle(cornerRadius: 16, style: .continuous)
        )
    }
}

private enum RoadmapStatus: Equatable {
    case done
    case planned

    var label: String {
        switch self {
        case .done: return "已完成"
        case .planned: return "待接入"
        }
    }

    var symbolName: String {
        switch self {
        case .done: return "checkmark.circle.fill"
        case .planned: return "clock"
        }
    }
}

private struct RoadmapRow: View {
    let title: String
    let status: RoadmapStatus

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: status.symbolName)
                .font(.title3)
                .foregroundStyle(status == .done ? Color.accentColor : Color.secondary)
                .frame(width: 24)
                .accessibilityHidden(true)

            Text(title)
                .font(.body)

            Spacer(minLength: 8)

            Text(status.label)
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 13)
        .accessibilityElement(children: .combine)
    }
}