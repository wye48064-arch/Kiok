import SwiftUI

/// 扩展源页：已安装站点 + 仓库管理 + 规则包 + 聚合搜索
struct ExtensionsView: View {
    @EnvironmentObject private var extensions: ExtensionsStore

    @State private var searchText = ""
    @State private var searchTask: Task<Void, Never>?
    @State private var results: [MangaSearchResult] = []
    @State private var searchFailures: [String] = []
    @State private var isSearching = false
    @State private var didSearch = false

    @State private var showAddRepo = false
    @State private var showRuleImport = false
    @State private var siteToDelete: InstalledSite?
    @State private var showDeleteSite = false

    private var trimmedQuery: String {
        searchText.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var body: some View {
        NavigationStack {
            Group {
                if trimmedQuery.isEmpty {
                    mainList
                } else {
                    searchList
                }
            }
            .navigationTitle("扩展源")
            .searchable(
                text: $searchText,
                placement: .navigationBarDrawer(displayMode: .always),
                prompt: "搜索已安装站点的漫画"
            )
            .onChange(of: searchText) { _, newValue in
                scheduleSearch(newValue)
            }
            .onSubmit(of: .search) {
                searchTask?.cancel()
                let query = trimmedQuery
                guard !query.isEmpty else { return }
                isSearching = true
                searchTask = Task { await runSearch(query) }
            }
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Button {
                            showAddRepo = true
                        } label: {
                            Label("添加仓库", systemImage: "plus")
                        }
                        Button {
                            showRuleImport = true
                        } label: {
                            Label("导入规则包", systemImage: "doc.badge.plus")
                        }
                    } label: {
                        Label("更多操作", systemImage: "ellipsis.circle")
                    }
                }
            }
            .sheet(isPresented: $showAddRepo) {
                AddRepoSheet()
            }
            .sheet(isPresented: $showRuleImport) {
                RuleImportSheet()
            }
            .navigationDestination(for: ExtensionRepo.self) { repo in
                RepoDetailView(repoID: repo.id)
            }
            .navigationDestination(for: MangaSearchResult.self) { result in
                MangaDetailView(result: result)
            }
            .alert(
                "提示",
                isPresented: Binding(
                    get: { extensions.statusMessage != nil },
                    set: { if !$0 { extensions.statusMessage = nil } }
                )
            ) {
                Button("好", role: .cancel) { extensions.statusMessage = nil }
            } message: {
                Text(extensions.statusMessage ?? "")
            }
            .confirmationDialog(
                "卸载「\(siteToDelete?.name ?? "")」？",
                isPresented: $showDeleteSite,
                titleVisibility: .visible
            ) {
                Button("卸载站点", role: .destructive) {
                    if let site = siteToDelete {
                        extensions.uninstall(site)
                    }
                    siteToDelete = nil
                }
                Button("取消", role: .cancel) {
                    siteToDelete = nil
                }
            } message: {
                Text("只会移除已安装站点记录，不影响书架里的本地漫画。")
            }
        }
    }

    // MARK: - 主列表

    private var mainList: some View {
        List {
            installedSection
            reposSection
            rulesSection
        }
        .listStyle(.insetGrouped)
    }

    @ViewBuilder
    private var installedSection: some View {
        Section {
            if extensions.installed.isEmpty {
                VStack(alignment: .leading, spacing: 10) {
                    Label("还没有安装站点", systemImage: "puzzlepiece.extension")
                        .font(.headline)
                    Text("先添加扩展源仓库（例如 Keiyoushi 索引），再从仓库里安装站点。")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    Button {
                        showAddRepo = true
                    } label: {
                        Label("添加仓库", systemImage: "plus")
                    }
                    .buttonStyle(.borderedProminent)
                }
                .padding(.vertical, 8)
            } else {
                ForEach(extensions.installed) { site in
                    installedRow(site)
                        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                            Button(role: .destructive) {
                                siteToDelete = site
                                showDeleteSite = true
                            } label: {
                                Label("卸载", systemImage: "trash")
                            }
                        }
                }
            }
        } header: {
            Text("已安装站点")
        } footer: {
            Text("只有匹配到规则包的站点才能搜索和阅读；未匹配的站点会保留在列表里并标记「缺少规则」。")
        }
    }

    private func installedRow(_ site: InstalledSite) -> some View {
        let hasRule = extensions.rule(for: site) != nil
        return HStack(spacing: 12) {
            RemoteImageView(urlString: site.iconURL, referer: nil, contentMode: .fill)
                .frame(width: 40, height: 40)
                .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 3) {
                Text(site.name)
                    .font(.body.weight(.medium))
                    .lineLimit(1)
                Text("v\(site.version) · \(site.lang) · \(site.repoName)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }

            Spacer(minLength: 8)

            if hasRule {
                Label("可搜索", systemImage: "checkmark.circle.fill")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.green)
            } else {
                Label("缺少规则", systemImage: "exclamationmark.triangle.fill")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.orange)
            }
        }
        .padding(.vertical, 2)
    }

    @ViewBuilder
    private var reposSection: some View {
        Section {
            if extensions.repos.isEmpty {
                Text("还没有仓库。点击下方「添加仓库」，粘贴 Keiyoushi 或 Mihon 格式的索引地址。")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            } else {
                ForEach(extensions.repos) { repo in
                    NavigationLink(value: repo) {
                        repoRow(repo)
                    }
                    .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                        Button(role: .destructive) {
                            extensions.removeRepo(repo)
                        } label: {
                            Label("移除", systemImage: "trash")
                        }
                    }
                }
            }

            Button {
                showAddRepo = true
            } label: {
                Label("添加仓库", systemImage: "plus")
            }
        } header: {
            Text("仓库")
        } footer: {
            Text("支持 index.pb（gzip protobuf）与 index.json。添加仓库只同步扩展目录元数据，不会执行 APK 代码。")
        }
    }

    private func repoRow(_ repo: ExtensionRepo) -> some View {
        HStack(spacing: 12) {
            RemoteImageView(urlString: repo.iconURL, referer: nil, contentMode: .fit)
                .frame(width: 36, height: 36)
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 2) {
                Text(repo.name)
                    .font(.body.weight(.medium))
                    .lineLimit(1)
                Text("\(repo.extensions.count) 个扩展 · \(repo.displayHost)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }

            if extensions.refreshingRepoID == repo.id {
                Spacer(minLength: 4)
                ProgressView()
                    .controlSize(.small)
            }
        }
    }

    @ViewBuilder
    private var rulesSection: some View {
        Section {
            ForEach(extensions.allRules) { rule in
                HStack(alignment: .top, spacing: 12) {
                    Image(systemName: rule.engine == "mangadex" ? "network" : "doc.text.magnifyingglass")
                        .font(.body)
                        .foregroundStyle(Color.accentColor)
                        .frame(width: 28, height: 24)

                    VStack(alignment: .leading, spacing: 2) {
                        Text(rule.name)
                            .font(.subheadline.weight(.medium))
                        Text("\(rule.id) · v\(rule.version) · \(rule.engine)")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        if let notes = rule.notes, !notes.isEmpty {
                            Text(notes)
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                                .lineLimit(2)
                        }
                    }

                    Spacer(minLength: 4)

                    if extensions.customRules.contains(where: { $0.id == rule.id }) {
                        Button(role: .destructive) {
                            extensions.removeCustomRule(rule)
                        } label: {
                            Image(systemName: "trash")
                        }
                        .buttonStyle(.borderless)
                        .accessibilityLabel("删除自定义规则")
                    }
                }
                .padding(.vertical, 2)
            }

            Button {
                showRuleImport = true
            } label: {
                Label("导入规则包", systemImage: "doc.badge.plus")
            }
        } header: {
            Text("规则包（\(extensions.allRules.count)）")
        } footer: {
            Text("规则包决定站点如何搜索、取章节和取图。内置 MangaPill（HTML 解析）与 MangaDex（官方 API），也可以导入 JSON 规则。")
        }
    }

    // MARK: - 搜索结果

    @ViewBuilder
    private var searchList: some View {
        List {
            if isSearching && results.isEmpty {
                Section {
                    HStack(spacing: 10) {
                        ProgressView()
                        Text("正在搜索…")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                }
            }

            if !searchFailures.isEmpty {
                Section {
                    ForEach(searchFailures, id: \.self) { failure in
                        Label(failure, systemImage: "exclamationmark.triangle")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                }
            }

            if didSearch && !isSearching && results.isEmpty {
                Section {
                    ContentUnavailableView {
                        Label("没有找到结果", systemImage: "magnifyingglass")
                    } description: {
                        Text("换个关键词试试，或确认已安装站点有匹配的规则包。")
                    }
                    .listRowBackground(Color.clear)
                }
            }

            if !results.isEmpty {
                Section {
                    ForEach(results) { result in
                        NavigationLink(value: result) {
                            SearchResultRow(result: result, referer: referer(for: result.sitePkg))
                        }
                    }
                } header: {
                    Text(isSearching ? "正在搜索…（已有 \(results.count) 条）" : "共 \(results.count) 条结果")
                }
            }
        }
        .listStyle(.insetGrouped)
    }

    private func referer(for pkg: String) -> String? {
        guard let site = extensions.site(forPkg: pkg) else { return nil }
        if let value = extensions.rule(for: site)?.referer, !value.isEmpty { return value }
        return site.homeURL
    }

    private func scheduleSearch(_ raw: String) {
        searchTask?.cancel()
        let query = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else {
            results = []
            searchFailures = []
            didSearch = false
            isSearching = false
            return
        }
        isSearching = true
        searchTask = Task {
            try? await Task.sleep(nanoseconds: 400_000_000)
            if Task.isCancelled { return }
            await runSearch(query)
        }
    }

    @MainActor
    private func runSearch(_ query: String) async {
        let outcome = await extensions.searchAll(query: query)
        guard !Task.isCancelled else { return }
        results = outcome.results
        searchFailures = outcome.failures
        isSearching = false
        didSearch = true
    }
}

// MARK: - 搜索结果行

private struct SearchResultRow: View {
    let result: MangaSearchResult
    let referer: String?

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            RemoteImageView(urlString: result.coverURL, referer: referer, contentMode: .fill)
                .frame(width: 56, height: 80)
                .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 4) {
                Text(result.title)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(.primary)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)

                if let author = result.author, !author.isEmpty {
                    Text(author)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }

                HStack(spacing: 6) {
                    Text(result.siteName)
                        .font(.caption2.weight(.medium))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Color(.tertiarySystemFill), in: Capsule())
                    if let status = result.status, !status.isEmpty {
                        Text(status)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }
            }

            Spacer(minLength: 0)
        }
        .padding(.vertical, 2)
    }
}

// MARK: - 添加仓库

private struct AddRepoSheet: View {
    @EnvironmentObject private var extensions: ExtensionsStore
    @Environment(\.dismiss) private var dismiss

    @State private var urlText = ""
    @State private var isWorking = false
    @State private var errorText: String?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("https://github.com/keiyoushi/extensions/raw/repo/index.pb", text: $urlText)
                        .keyboardType(.URL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    Button("填入 Keiyoushi 官方仓库地址") {
                        urlText = "https://github.com/keiyoushi/extensions/raw/repo/index.pb"
                    }
                    .font(.footnote)
                } header: {
                    Text("仓库地址")
                } footer: {
                    Text("支持 Mihon / Keiyoushi 格式的 index.pb 或 index.json 索引地址。添加后仅同步扩展目录元数据，扩展代码不会在设备上执行。")
                }

                if let errorText = errorText {
                    Section {
                        Label(errorText, systemImage: "exclamationmark.triangle")
                            .font(.footnote)
                            .foregroundStyle(.red)
                    }
                }

                Section {
                    Button {
                        Task { await add() }
                    } label: {
                        HStack(spacing: 8) {
                            if isWorking {
                                ProgressView()
                                    .controlSize(.small)
                            }
                            Text(isWorking ? "正在获取索引…" : "添加仓库")
                        }
                    }
                    .disabled(urlText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || isWorking)
                }
            }
            .navigationTitle("添加仓库")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
            }
        }
    }

    @MainActor
    private func add() async {
        isWorking = true
        errorText = nil
        do {
            try await extensions.addRepo(urlString: urlText)
            dismiss()
        } catch {
            errorText = error.localizedDescription
            isWorking = false
        }
    }
}

// MARK: - 导入规则包

private struct RuleImportSheet: View {
    @EnvironmentObject private var extensions: ExtensionsStore
    @Environment(\.dismiss) private var dismiss

    @State private var urlText = ""
    @State private var jsonText = ""
    @State private var isWorking = false
    @State private var errorText: String?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("https://example.com/rule.json", text: $urlText)
                        .keyboardType(.URL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    Button {
                        Task { await importFromURL() }
                    } label: {
                        HStack(spacing: 8) {
                            if isWorking {
                                ProgressView()
                                    .controlSize(.small)
                            }
                            Text(isWorking ? "正在导入…" : "从链接导入")
                        }
                    }
                    .disabled(urlText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || isWorking)
                } header: {
                    Text("从链接导入")
                } footer: {
                    Text("规则包是 JSON 文件，通过 matchPackages 匹配 Keiyoushi 扩展包名。导入后仅在本机生效。")
                }

                Section {
                    TextEditor(text: $jsonText)
                        .font(.system(.caption, design: .monospaced))
                        .frame(minHeight: 180)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    Button("导入 JSON") {
                        importFromJSON()
                    }
                    .disabled(jsonText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                } header: {
                    Text("粘贴规则 JSON")
                } footer: {
                    Text("必填字段：id、matchPackages、engine（html 或 mangadex）、baseURL；html 规则还需要 search、manga、pages。选择器支持 CSS 语法，用 @属性名 取属性（如 img@data-src），用 || 分隔多个候选。")
                }

                if let errorText = errorText {
                    Section {
                        Label(errorText, systemImage: "exclamationmark.triangle")
                            .font(.footnote)
                            .foregroundStyle(.red)
                    }
                }
            }
            .navigationTitle("导入规则包")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
            }
        }
    }

    @MainActor
    private func importFromURL() async {
        isWorking = true
        errorText = nil
        do {
            _ = try await extensions.importRule(from: urlText)
            dismiss()
        } catch {
            errorText = error.localizedDescription
            isWorking = false
        }
    }

    private func importFromJSON() {
        errorText = nil
        do {
            _ = try extensions.importRule(jsonString: jsonText)
            dismiss()
        } catch {
            errorText = error.localizedDescription
        }
    }
}
