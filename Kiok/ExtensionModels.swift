import Foundation

// MARK: - 扩展仓库与站点

enum ContentRating: String, Codable {
    case safe
    case mixed
    case nsfw

    var label: String {
        switch self {
        case .safe: return "安全"
        case .mixed: return "混合"
        case .nsfw: return "成人"
        }
    }

    var isAdult: Bool { self == .nsfw }
}

struct RepoSource: Codable, Hashable, Identifiable {
    var id: String
    var name: String
    var lang: String
    var homeURL: String
}

struct RepoExtension: Codable, Hashable, Identifiable {
    var pkg: String
    var name: String
    var version: String
    var versionCode: Int
    var iconURL: String?
    var apkURL: String?
    var jarURL: String?
    var rating: ContentRating
    var sources: [RepoSource]

    var id: String { pkg }

    var isAdult: Bool { rating == .nsfw }

    var primaryLang: String {
        if sources.count > 1 { return "多语言" }
        let lang = sources.first?.lang ?? "all"
        return lang == "all" ? "多语言" : lang.uppercased()
    }

    var sourceSummary: String {
        if sources.count > 1 { return "\(sources.count) 个源" }
        return sources.first?.lang.uppercased() ?? "—"
    }
}

struct ExtensionRepo: Codable, Identifiable, Hashable {
    var id: UUID = UUID()
    var url: String
    var name: String
    var iconURL: String?
    var extensions: [RepoExtension]
    var updatedAt: Date = Date()

    var displayHost: String {
        URL(string: url)?.host ?? url
    }
}

struct InstalledSite: Codable, Identifiable, Hashable {
    var pkg: String
    var name: String
    var version: String
    var versionCode: Int
    var lang: String
    var iconURL: String?
    var repoName: String
    var sourceID: String?
    var sourceName: String?
    var homeURL: String?
    var installedAt: Date = Date()

    var id: String { pkg }
}

// MARK: - 规则包（纯端上解析规则）

struct RuleSearch: Codable, Hashable {
    var urlTemplate: String
    var itemSelector: String
    var titleSelector: String
    var hrefSelector: String
    var coverSelector: String?
}

struct RuleManga: Codable, Hashable {
    var titleSelector: String?
    var coverSelector: String?
    var descriptionSelector: String?
    var authorSelector: String?
    var statusSelector: String?
    var chapterSelector: String
    var chapterHrefSelector: String
    var reverseChapters: Bool

    init(
        titleSelector: String? = nil,
        coverSelector: String? = nil,
        descriptionSelector: String? = nil,
        authorSelector: String? = nil,
        statusSelector: String? = nil,
        chapterSelector: String,
        chapterHrefSelector: String,
        reverseChapters: Bool = false
    ) {
        self.titleSelector = titleSelector
        self.coverSelector = coverSelector
        self.descriptionSelector = descriptionSelector
        self.authorSelector = authorSelector
        self.statusSelector = statusSelector
        self.chapterSelector = chapterSelector
        self.chapterHrefSelector = chapterHrefSelector
        self.reverseChapters = reverseChapters
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        titleSelector = try c.decodeIfPresent(String.self, forKey: .titleSelector)
        coverSelector = try c.decodeIfPresent(String.self, forKey: .coverSelector)
        descriptionSelector = try c.decodeIfPresent(String.self, forKey: .descriptionSelector)
        authorSelector = try c.decodeIfPresent(String.self, forKey: .authorSelector)
        statusSelector = try c.decodeIfPresent(String.self, forKey: .statusSelector)
        chapterSelector = try c.decode(String.self, forKey: .chapterSelector)
        chapterHrefSelector = try c.decode(String.self, forKey: .chapterHrefSelector)
        reverseChapters = try c.decodeIfPresent(Bool.self, forKey: .reverseChapters) ?? false
    }
}

struct RulePages: Codable, Hashable {
    var imageSelector: String
}

struct RulePackage: Codable, Identifiable, Hashable {
    var id: String
    var name: String
    var version: String
    var engine: String
    var matchPackages: [String]
    var baseURL: String
    var referer: String?
    var search: RuleSearch?
    var manga: RuleManga?
    var pages: RulePages?
    var notes: String?

    init(
        id: String,
        name: String,
        version: String = "1.0",
        engine: String = "html",
        matchPackages: [String] = [],
        baseURL: String = "",
        referer: String? = nil,
        search: RuleSearch? = nil,
        manga: RuleManga? = nil,
        pages: RulePages? = nil,
        notes: String? = nil
    ) {
        self.id = id
        self.name = name
        self.version = version
        self.engine = engine
        self.matchPackages = matchPackages
        self.baseURL = baseURL
        self.referer = referer
        self.search = search
        self.manga = manga
        self.pages = pages
        self.notes = notes
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        name = try c.decodeIfPresent(String.self, forKey: .name) ?? id
        version = try c.decodeIfPresent(String.self, forKey: .version) ?? "1.0"
        engine = try c.decodeIfPresent(String.self, forKey: .engine) ?? "html"
        matchPackages = try c.decodeIfPresent([String].self, forKey: .matchPackages) ?? []
        baseURL = try c.decodeIfPresent(String.self, forKey: .baseURL) ?? ""
        referer = try c.decodeIfPresent(String.self, forKey: .referer)
        search = try c.decodeIfPresent(RuleSearch.self, forKey: .search)
        manga = try c.decodeIfPresent(RuleManga.self, forKey: .manga)
        pages = try c.decodeIfPresent(RulePages.self, forKey: .pages)
        notes = try c.decodeIfPresent(String.self, forKey: .notes)
    }

    /// 判断规则是否匹配某个 Keiyoushi / Mihon 扩展包名（支持末尾 * 通配）
    func matches(pkg: String) -> Bool {
        matchPackages.contains { pattern in
            if pattern.hasSuffix("*") {
                return pkg.hasPrefix(String(pattern.dropLast()))
            }
            return pattern == pkg
        }
    }
}

// MARK: - 搜索结果 / 章节 / 进度

struct MangaSearchResult: Codable, Hashable, Identifiable {
    var id: String
    var sitePkg: String
    var siteName: String
    var title: String
    var url: String
    var coverURL: String?
    var author: String?
    var status: String?
    var description: String?
    var tags: [String] = []
}

struct MangaChapter: Codable, Hashable, Identifiable {
    var id: String
    var title: String
    var url: String
    var language: String?
    var pageCount: Int?
    var number: String?
}

struct MangaDetail: Hashable {
    var result: MangaSearchResult
    var chapters: [MangaChapter]
}

struct ReadingProgress: Codable, Hashable {
    var mangaID: String
    var mangaTitle: String
    var sitePkg: String
    var siteName: String
    var coverURL: String?
    var chapterID: String
    var chapterTitle: String
    var page: Int
    var totalPages: Int
    var updatedAt: Date = Date()

    var percent: Double {
        guard totalPages > 0 else { return 0 }
        return Double(min(page + 1, totalPages)) / Double(totalPages)
    }
}

// MARK: - 错误

enum SourceError: LocalizedError {
    case invalidURL
    case network(String)
    case http(Int)
    case parse(String)
    case noRule
    case empty(String)

    var errorDescription: String? {
        switch self {
        case .invalidURL:
            return "地址格式不正确"
        case .network(let message):
            return "网络请求失败：\(message)"
        case .http(let code):
            if code == 429 { return "请求过于频繁（HTTP 429），请稍后再试" }
            if code == 403 { return "站点拒绝了请求（HTTP 403）" }
            if code == 404 { return "页面不存在（HTTP 404）" }
            return "站点返回错误（HTTP \(code)）"
        case .parse(let message):
            return message
        case .noRule:
            return "该站点没有匹配的规则包，暂时无法搜索"
        case .empty(let message):
            return message
        }
    }
}
