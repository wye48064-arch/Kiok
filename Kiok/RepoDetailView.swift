import SwiftUI

/// 仓库详情：浏览扩展目录，安装 / 卸载站点
struct RepoDetailView: View {
    @EnvironmentObject private var extensions: ExtensionsStore
    let repoID: UUID

    @State private var filterText = ""
    @State private var showAdult = false

    private var repo: ExtensionRepo? {
        extensions.repos.first { $0.id == repoID }
    }

    private var filteredExtensions: [RepoExtension] {
        guard let repo = repo else { return [] }
        let query = filterText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return repo.extensions.filter { ext in
            if !showAdult && ext.isAdult { return false }
            if query.isEmpty { return true }
            if ext.name.lowercased().contains(query) { return true }
            if ext.pkg.lowercased().contains(query) { return true }
            return ext.sources.contains { $0.lang.lowercased() == query }
        }
    }

    var body: some View {
        Group {
            if let repo = repo {
                content(repo)
            } else {
                ContentUnavailableView {
                    Label("仓库已移除", systemImage: "tray")
                } description: {
                    Text("它可能已被删除，返回上一页重新添加。")
                }
            }
        }
        .navigationTitle(repo?.name ?? "仓库")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    Task { await extensions.refreshRepo(id: repoID) }
                } label: {
                    if extensions.refreshingRepoID == repoID {
                        ProgressView()
                            .controlSize(.small)
                    } else {
                        Image(systemName: "arrow.clockwise")
                    }
                }
                .disabled(extensions.refreshingRepoID == repoID)
                .accessibilityLabel("刷新仓库")
            }
        }
    }

    private func content(_ repo: ExtensionRepo) -> some View {
        let list = filteredExtensions
        return List {
            Section {
                HStack(spacing: 12) {
                    RemoteImageView(urlString: repo.iconURL, referer: nil, contentMode: .fit)
                        .frame(width: 44, height: 44)
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                        .accessibilityHidden(true)

                    VStack(alignment: .leading, spacing: 3) {
                        Text(repo.name)
                            .font(.headline)
                        Text("\(repo.extensions.count) 个扩展 · 更新于 \(Self.dateText(repo.updatedAt))")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Text(repo.url)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }
                }

                Toggle("显示成人内容（\(repo.extensions.filter { $0.isAdult }.count)）", isOn: $showAdult)
            }

            Section {
                if list.isEmpty {
                    ContentUnavailableView {
                        Label("没有匹配的扩展", systemImage: "magnifyingglass")
                    } description: {
                        Text("换个关键词，或打开「显示成人内容」。")
                    }
                    .listRowBackground(Color.clear)
                } else {
                    ForEach(list) { ext in
                        extensionRow(ext, repo: repo)
                    }
                }
            } header: {
                HStack {
                    Text("扩展")
                    Spacer()
                    Text("\(list.count) / \(repo.extensions.count)")
                }
            } footer: {
                Text("安装只是记录站点元数据；真正搜索与阅读由本机规则包完成。标记「缺少规则」的站点安装后暂不可用。")
            }
        }
        .listStyle(.insetGrouped)
        .searchable(
            text: $filterText,
            placement: .navigationBarDrawer(displayMode: .always),
            prompt: "筛选扩展名称或语言"
        )
    }

    private func extensionRow(_ ext: RepoExtension, repo: ExtensionRepo) -> some View {
        let installed = extensions.isInstalled(pkg: ext.pkg)
        let hasRule = extensions.hasRule(forPkg: ext.pkg)
        return HStack(alignment: .top, spacing: 12) {
            RemoteImageView(urlString: ext.iconURL, referer: nil, contentMode: .fill)
                .frame(width: 40, height: 40)
                .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 3) {
                Text(ext.name)
                    .font(.subheadline.weight(.medium))
                    .lineLimit(1)
                Text("v\(ext.version) · \(ext.primaryLang) · \(ext.sourceSummary)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                if !hasRule {
                    Text("缺少规则包，安装后暂不可搜索")
                        .font(.caption2)
                        .foregroundStyle(.orange)
                }
            }

            Spacer(minLength: 8)

            if installed {
                Button("卸载") {
                    if let site = extensions.site(forPkg: ext.pkg) {
                        extensions.uninstall(site)
                    }
                }
                .font(.footnote.weight(.medium))
                .buttonStyle(.bordered)
                .controlSize(.small)
                .tint(.red)
            } else {
                Button("安装") {
                    extensions.install(ext, repoName: repo.name)
                }
                .font(.footnote.weight(.semibold))
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
            }
        }
        .padding(.vertical, 2)
    }

    private static func dateText(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.dateStyle = .short
        formatter.timeStyle = .short
        return formatter.string(from: date)
    }
}
