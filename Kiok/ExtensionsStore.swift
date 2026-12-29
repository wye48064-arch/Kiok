import Foundation
import SwiftUI

/// 扩展源与规则包的状态管理（仓库、已安装站点、自定义规则、阅读进度）
@MainActor
final class ExtensionsStore: ObservableObject {
    @Published var repos: [ExtensionRepo] = []
    @Published var installed: [InstalledSite] = []
    @Published var customRules: [RulePackage] = []
    @Published var progress: [String: ReadingProgress] = [:]
    @Published var refreshingRepoID: UUID?
    @Published var statusMessage: String?

    private let reposURL: URL
    private let stateURL: URL

    private struct StateSnapshot: Codable {
        var installed: [InstalledSite] = []
        var customRules: [RulePackage] = []
        var progress: [String: ReadingProgress] = [:]
    }

    init() {
        let root = AppPaths.root
        try? FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        reposURL = root.appendingPathComponent("repos.json")
        stateURL = root.appendingPathComponent("extensions.json")
        load()
    }

    // MARK: - 持久化

    private func load() {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        if let data = try? Data(contentsOf: reposURL),
           let savedRepos = try? decoder.decode([ExtensionRepo].self, from: data) {
            repos = savedRepos
        }
        if let data = try? Data(contentsOf: stateURL),
           let snapshot = try? decoder.decode(StateSnapshot.self, from: data) {
            installed = snapshot.installed
            customRules = snapshot.customRules
            progress = snapshot.progress
        }
    }

    private func saveRepos() {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        if let data = try? encoder.encode(repos) {
            try? data.write(to: reposURL, options: .atomic)
        }
    }

    private func saveState() {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let snapshot = StateSnapshot(installed: installed, customRules: customRules, progress: progress)
        if let data = try? encoder.encode(snapshot) {
            try? data.write(to: stateURL, options: .atomic)
        }
    }

    // MARK: - 规则

    /// 自定义规则优先于内置规则，方便用户用同名 id 覆盖内置规则
    var allRules: [RulePackage] {
        var seen = Set<String>()
        var output: [RulePackage] = []
        for rule in customRules + RuleCatalog.builtIn where !seen.contains(rule.id) {
            seen.insert(rule.id)
            output.append(rule)
        }
        return output
    }

    func rule(for site: InstalledSite) -> RulePackage? {
        allRules.first { $0.matches(pkg: site.pkg) }
    }

    func hasRule(forPkg pkg: String) -> Bool {
        allRules.contains { $0.matches(pkg: pkg) }
    }

    func site(forPkg pkg: String) -> InstalledSite? {
        installed.first { $0.pkg == pkg }
    }

    func importRule(jsonString: String) throws -> RulePackage {
        let trimmed = jsonString.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let data = trimmed.data(using: .utf8) else {
            throw SourceError.parse("规则内容为空")
        }
        let rule: RulePackage
        do {
            rule = try JSONDecoder().decode(RulePackage.self, from: data)
        } catch {
            throw SourceError.parse("规则 JSON 解析失败：\(error.localizedDescription)")
        }
        try validate(rule)
        if let index = customRules.firstIndex(where: { $0.id == rule.id }) {
            customRules[index] = rule
        } else {
            customRules.append(rule)
        }
        saveState()
        return rule
    }

    func importRule(from urlString: String) async throws -> RulePackage {
        let trimmed = urlString.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: trimmed),
              let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "https" else {
            throw SourceError.invalidURL
        }
        let data = try await SourceHTTP.fetchData(url, accept: "application/json, text/plain, */*")
        let text = String(data: data, encoding: .utf8) ?? String(decoding: data, as: UTF8.self)
        return try importRule(jsonString: text)
    }

    func removeCustomRule(_ rule: RulePackage) {
        customRules.removeAll { $0.id == rule.id }
        saveState()
    }

    private func validate(_ rule: RulePackage) throws {
        guard !rule.id.isEmpty else { throw SourceError.parse("规则缺少 id") }
        guard !rule.matchPackages.isEmpty else { throw SourceError.parse("规则缺少 matchPackages（要匹配的扩展包名）") }
        if rule.engine == "mangadex" { return }
        guard rule.engine == "html" else {
            throw SourceError.parse("不支持的规则引擎：\(rule.engine)（目前支持 html、mangadex）")
        }
        guard rule.search != nil, rule.manga != nil, rule.pages != nil else {
            throw SourceError.parse("HTML 规则必须包含 search、manga、pages 三段配置")
        }
        guard !rule.baseURL.isEmpty, URL(string: rule.baseURL) != nil else {
            throw SourceError.parse("规则缺少有效的 baseURL")
        }
    }

    // MARK: - 仓库

    nonisolated static func fetchRepo(url: URL) async throws -> ExtensionRepo {
        let data = try await SourceHTTP.fetchData(url, accept: "*/*")
        return try KeiyoushiIndexParser.parse(data: data, url: url.absoluteString)
    }

    func addRepo(urlString: String) async throws {
        let url = try RepoURLNormalizer.normalize(urlString)
        if repos.contains(where: { $0.url == url.absoluteString }) {
            throw SourceError.parse("这个仓库已经添加过了")
        }
        let repo = try await Self.fetchRepo(url: url)
        repos.append(repo)
        saveRepos()
    }

    func refreshRepo(id: UUID) async {
        guard let existing = repos.first(where: { $0.id == id }) else { return }
        refreshingRepoID = id
        defer { refreshingRepoID = nil }
        do {
            guard let url = URL(string: existing.url) else { throw SourceError.invalidURL }
            let fresh = try await Self.fetchRepo(url: url)
            guard let index = repos.firstIndex(where: { $0.id == id }) else { return }
            var updated = fresh
            updated.id = id
            repos[index] = updated
            saveRepos()
            statusMessage = "已刷新「\(updated.name)」，共 \(updated.extensions.count) 个扩展"
        } catch {
            statusMessage = "刷新仓库失败：\(error.localizedDescription)"
        }
    }

    func removeRepo(_ repo: ExtensionRepo) {
        repos.removeAll { $0.id == repo.id }
        saveRepos()
    }

    // MARK: - 安装站点

    func install(_ ext: RepoExtension, repoName: String) {
        guard !installed.contains(where: { $0.pkg == ext.pkg }) else { return }
        let primary = ext.sources.first(where: { $0.lang != "all" }) ?? ext.sources.first
        let site = InstalledSite(
            pkg: ext.pkg,
            name: ext.name,
            version: ext.version,
            versionCode: ext.versionCode,
            lang: ext.primaryLang,
            iconURL: ext.iconURL,
            repoName: repoName,
            sourceID: primary?.id,
            sourceName: primary?.name,
            homeURL: primary?.homeURL,
            installedAt: Date()
        )
        installed.append(site)
        saveState()
    }

    func uninstall(_ site: InstalledSite) {
        installed.removeAll { $0.pkg == site.pkg }
        saveState()
    }

    func isInstalled(pkg: String) -> Bool {
        installed.contains { $0.pkg == pkg }
    }

    // MARK: - 搜索 / 详情 / 图片

    struct SearchOutcome {
        var results: [MangaSearchResult]
        var failures: [String]
    }

    func searchAll(query: String) async -> SearchOutcome {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return SearchOutcome(results: [], failures: []) }
        guard !installed.isEmpty else {
            return SearchOutcome(results: [], failures: ["还没有安装站点。请先在下方「仓库」里添加扩展源，再安装站点。"])
        }

        var targets: [(site: InstalledSite, rule: RulePackage)] = []
        var failures: [String] = []
        for site in installed {
            if let rule = rule(for: site) {
                targets.append((site, rule))
            } else {
                failures.append("\(site.name)：缺少匹配的规则包，已跳过")
            }
        }
        guard !targets.isEmpty else {
            return SearchOutcome(results: [], failures: failures)
        }

        let collected = await withTaskGroup(of: SiteSearchOutcome.self) { group -> [SiteSearchOutcome] in
            for (index, target) in targets.enumerated() {
                let site = target.site
                let rule = target.rule
                group.addTask {
                    do {
                        let items = try await RuleEngine.search(query: trimmed, site: site, rule: rule)
                        return SiteSearchOutcome(index: index, items: items, error: nil)
                    } catch {
                        return SiteSearchOutcome(index: index, items: [], error: error.localizedDescription)
                    }
                }
            }
            var output: [SiteSearchOutcome] = []
            for await item in group {
                output.append(item)
            }
            return output
        }

        var results: [MangaSearchResult] = []
        for item in collected.sorted(by: { $0.index < $1.index }) {
            if let error = item.error {
                failures.append("\(targets[item.index].site.name)：\(error)")
            }
            results.append(contentsOf: item.items)
        }
        return SearchOutcome(results: results, failures: failures)
    }

    func loadDetail(for result: MangaSearchResult) async throws -> MangaDetail {
        guard let site = site(forPkg: result.sitePkg) else {
            throw SourceError.parse("站点未安装或已移除")
        }
        guard let rule = rule(for: site) else {
            throw SourceError.noRule
        }
        return try await RuleEngine.loadDetail(result: result, site: site, rule: rule)
    }

    func loadPages(chapter: MangaChapter, sitePkg: String) async throws -> [URL] {
        guard let site = site(forPkg: sitePkg) else {
            throw SourceError.parse("站点未安装或已移除")
        }
        guard let rule = rule(for: site) else {
            throw SourceError.noRule
        }
        return try await RuleEngine.loadPages(chapter: chapter, site: site, rule: rule)
    }

    // MARK: - 阅读进度

    func progress(for mangaID: String) -> ReadingProgress? {
        progress[mangaID]
    }

    func updateProgress(result: MangaSearchResult, chapter: MangaChapter, page: Int, totalPages: Int) {
        let item = ReadingProgress(
            mangaID: result.id,
            mangaTitle: result.title,
            sitePkg: result.sitePkg,
            siteName: result.siteName,
            coverURL: result.coverURL,
            chapterID: chapter.id,
            chapterTitle: chapter.title,
            page: max(page, 0),
            totalPages: max(totalPages, 0),
            updatedAt: Date()
        )
        progress[result.id] = item
        saveState()
    }
}

// MARK: - 聚合搜索的单个站点结果

private struct SiteSearchOutcome: Sendable {
    let index: Int
    let items: [MangaSearchResult]
    let error: String?
}

// MARK: - 仓库地址规范化

enum RepoURLNormalizer {
    /// 把 GitHub 网页链接（blob / raw）转换成可直接拉取的 raw 地址
    static func normalize(_ input: String) throws -> URL {
        var text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { throw SourceError.invalidURL }
        if text.hasPrefix("github.com/") {
            text = "https://" + text
        }
        guard var comps = URLComponents(string: text), let host = comps.host?.lowercased() else {
            throw SourceError.invalidURL
        }
        if host == "github.com" || host == "www.github.com" {
            let parts = comps.path.split(separator: "/").map(String.init)
            if parts.count >= 5 && (parts[2] == "blob" || parts[2] == "raw") {
                let owner = parts[0]
                let repo = parts[1]
                let rest = parts[3...].joined(separator: "/")
                comps.host = "raw.githubusercontent.com"
                comps.path = "/\(owner)/\(repo)/\(rest)"
            }
        }
        guard let url = comps.url else { throw SourceError.invalidURL }
        return url
    }
}
