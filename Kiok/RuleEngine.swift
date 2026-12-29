import Foundation
import SwiftSoup

// MARK: - 通用 HTTP

struct SourceHTTP {
    static let userAgent = "Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Mobile/15E148 Safari/604.1"

    static func fetchData(_ url: URL, referer: String? = nil, accept: String? = nil) async throws -> Data {
        var request = URLRequest(url: url)
        request.timeoutInterval = 25
        request.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        if let accept = accept {
            request.setValue(accept, forHTTPHeaderField: "Accept")
        }
        if let referer = referer, !referer.isEmpty {
            request.setValue(referer, forHTTPHeaderField: "Referer")
        }
        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            guard let http = response as? HTTPURLResponse else {
                throw SourceError.network("无效的服务器响应")
            }
            guard (200..<300).contains(http.statusCode) else {
                throw SourceError.http(http.statusCode)
            }
            return data
        } catch let error as SourceError {
            throw error
        } catch {
            throw SourceError.network(error.localizedDescription)
        }
    }

    static func fetchString(_ url: URL, referer: String? = nil) async throws -> String {
        let data = try await fetchData(
            url,
            referer: referer,
            accept: "text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8"
        )
        return String(data: data, encoding: .utf8) ?? String(decoding: data, as: UTF8.self)
    }

    static func fetchJSON(_ url: URL) async throws -> [String: Any] {
        let data = try await fetchData(url, referer: nil, accept: "application/json")
        let raw: Any
        do {
            raw = try JSONSerialization.jsonObject(with: data)
        } catch {
            throw SourceError.parse("接口返回的数据不是有效的 JSON")
        }
        guard let object = raw as? [String: Any] else {
            throw SourceError.parse("接口返回的数据不是有效的 JSON")
        }
        return object
    }
}

// MARK: - 规则引擎入口

enum RuleEngine {
    static func search(query: String, site: InstalledSite, rule: RulePackage) async throws -> [MangaSearchResult] {
        if rule.engine == "mangadex" {
            return try await MangaDexAdapter.search(query: query, site: site)
        }
        return try await HTMLRuleAdapter.search(query: query, site: site, rule: rule)
    }

    static func loadDetail(result: MangaSearchResult, site: InstalledSite, rule: RulePackage) async throws -> MangaDetail {
        if rule.engine == "mangadex" {
            return try await MangaDexAdapter.loadDetail(result: result, site: site)
        }
        return try await HTMLRuleAdapter.loadDetail(result: result, site: site, rule: rule)
    }

    static func loadPages(chapter: MangaChapter, site: InstalledSite, rule: RulePackage) async throws -> [URL] {
        if rule.engine == "mangadex" {
            return try await MangaDexAdapter.loadPages(chapter: chapter, site: site)
        }
        return try await HTMLRuleAdapter.loadPages(chapter: chapter, site: site, rule: rule)
    }
}

// MARK: - HTML 规则适配器（SwiftSoup + CSS 选择器）

enum HTMLRuleAdapter {

    static func search(query: String, site: InstalledSite, rule: RulePackage) async throws -> [MangaSearchResult] {
        guard let search = rule.search else {
            throw SourceError.parse("规则缺少搜索配置（search）")
        }
        let encoded = query.addingPercentEncoding(withAllowedCharacters: queryAllowed) ?? query
        let urlString = search.urlTemplate.replacingOccurrences(of: "{query}", with: encoded)
        guard let url = URL(string: urlString) else {
            throw SourceError.invalidURL
        }
        let html = try await SourceHTTP.fetchString(url, referer: referer(rule: rule, site: site))
        let doc = try parseDocument(html, baseURL: url)
        let items = try doc.select(search.itemSelector)

        var results: [MangaSearchResult] = []
        var seen = Set<String>()
        for item in items {
            if results.count >= 48 { break }
            guard let title = selectString(in: item, selector: search.titleSelector), !title.isEmpty else { continue }
            guard let href = selectString(in: item, selector: search.hrefSelector), !href.isEmpty else { continue }
            guard let detailURL = resolveURL(href, base: url) else { continue }
            if seen.contains(detailURL) { continue }
            seen.insert(detailURL)

            var cover: String?
            if let coverSelector = search.coverSelector,
               let rawCover = selectString(in: item, selector: coverSelector) {
                cover = resolveURL(rawCover, base: url)
            }

            results.append(MangaSearchResult(
                id: "\(site.pkg)|\(detailURL)",
                sitePkg: site.pkg,
                siteName: site.name,
                title: title,
                url: detailURL,
                coverURL: cover,
                author: nil,
                status: nil,
                description: nil,
                tags: []
            ))
        }
        return results
    }

    static func loadDetail(result: MangaSearchResult, site: InstalledSite, rule: RulePackage) async throws -> MangaDetail {
        guard let manga = rule.manga else {
            throw SourceError.parse("规则缺少漫画详情配置（manga）")
        }
        guard let url = URL(string: result.url) else {
            throw SourceError.invalidURL
        }
        let html = try await SourceHTTP.fetchString(url, referer: referer(rule: rule, site: site))
        let doc = try parseDocument(html, baseURL: url)

        var updated = result
        if let selector = manga.titleSelector,
           let title = selectString(in: doc, selector: selector), !title.isEmpty {
            updated.title = title
        }
        if let selector = manga.coverSelector,
           let rawCover = selectString(in: doc, selector: selector) {
            updated.coverURL = resolveURL(rawCover, base: url) ?? updated.coverURL
        }
        if let selector = manga.descriptionSelector,
           let text = selectString(in: doc, selector: selector) {
            updated.description = text
        }
        if let selector = manga.authorSelector,
           let text = selectString(in: doc, selector: selector) {
            updated.author = text
        }
        if let selector = manga.statusSelector,
           let text = selectString(in: doc, selector: selector) {
            updated.status = text
        }

        let nodes = try doc.select(manga.chapterSelector)
        var chapters: [MangaChapter] = []
        var seen = Set<String>()
        for node in nodes {
            guard let title = selectString(in: node, selector: "."), !title.isEmpty else { continue }
            guard let href = selectString(in: node, selector: manga.chapterHrefSelector), !href.isEmpty else { continue }
            guard let chapterURL = resolveURL(href, base: url) else { continue }
            if seen.contains(chapterURL) { continue }
            seen.insert(chapterURL)
            chapters.append(MangaChapter(
                id: chapterURL,
                title: title,
                url: chapterURL,
                language: site.lang,
                pageCount: nil,
                number: parseChapterNumber(title)
            ))
        }
        if manga.reverseChapters {
            chapters.reverse()
        }
        guard !chapters.isEmpty else {
            throw SourceError.empty("没有解析到章节列表，站点页面结构可能已变化")
        }
        return MangaDetail(result: updated, chapters: chapters)
    }

    static func loadPages(chapter: MangaChapter, site: InstalledSite, rule: RulePackage) async throws -> [URL] {
        guard let pages = rule.pages else {
            throw SourceError.parse("规则缺少图片解析配置（pages）")
        }
        guard let url = URL(string: chapter.url) else {
            throw SourceError.invalidURL
        }
        let html = try await SourceHTTP.fetchString(url, referer: referer(rule: rule, site: site))
        let doc = try parseDocument(html, baseURL: url)
        let nodes = try doc.select(pages.imageSelector)
        let attr = attributeName(from: pages.imageSelector) ?? "src"

        var urls: [URL] = []
        var seen = Set<String>()
        for node in nodes {
            var raw = ((try? node.attr(attr)) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            if raw.isEmpty && attr == "data-src" {
                raw = ((try? node.attr("src")) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            }
            if raw.isEmpty { continue }
            guard let absolute = resolveURL(raw, base: url), let imageURL = URL(string: absolute) else { continue }
            let scheme = imageURL.scheme?.lowercased() ?? ""
            if scheme != "http" && scheme != "https" { continue }
            if seen.contains(absolute) { continue }
            seen.insert(absolute)
            urls.append(imageURL)
        }
        guard !urls.isEmpty else {
            throw SourceError.empty("没有解析到章节图片，站点页面结构可能已变化")
        }
        return urls
    }

    // MARK: 选择器辅助

    /// 支持 "a@href"、"img@data-src"、"p.text" 以及用 "||" 分隔的多个候选选择器
    static func selectString(in element: Element, selector: String) -> String? {
        for part in selector.components(separatedBy: "||") {
            let trimmed = part.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.isEmpty { continue }
            if let value = selectSingle(in: element, selector: trimmed), !value.isEmpty {
                return value
            }
        }
        return nil
    }

    private static func selectSingle(in element: Element, selector: String) -> String? {
        var query = selector
        var attr: String?
        if let atIndex = selector.lastIndex(of: "@") {
            query = String(selector[..<atIndex]).trimmingCharacters(in: .whitespaces)
            attr = String(selector[selector.index(after: atIndex)...]).trimmingCharacters(in: .whitespaces)
        }
        let node: Element?
        if query.isEmpty || query == "." {
            node = element
        } else {
            node = try? element.selectFirst(query)
        }
        guard let node = node else { return nil }

        if let attr = attr, !attr.isEmpty {
            var value = ((try? node.attr(attr)) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            if value.isEmpty && attr == "data-src" {
                value = ((try? node.attr("src")) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            }
            return value.isEmpty ? nil : value
        }
        let text = ((try? node.text()) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return text.isEmpty ? nil : text
    }

    private static func attributeName(from selector: String) -> String? {
        guard let atIndex = selector.lastIndex(of: "@") else { return nil }
        let attr = String(selector[selector.index(after: atIndex)...]).trimmingCharacters(in: .whitespaces)
        return attr.isEmpty ? nil : attr
    }

    private static func parseDocument(_ html: String, baseURL: URL) throws -> Document {
        do {
            return try SwiftSoup.parse(html, baseURL.absoluteString)
        } catch {
            throw SourceError.parse("网页解析失败")
        }
    }

    private static func resolveURL(_ raw: String, base: URL) -> String? {
        let value = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if value.isEmpty { return nil }
        if value.hasPrefix("http://") || value.hasPrefix("https://") { return value }
        if value.hasPrefix("//") { return "https:" + value }
        if let url = URL(string: value, relativeTo: base) {
            return url.absoluteURL.absoluteString
        }
        return nil
    }

    private static func referer(rule: RulePackage, site: InstalledSite) -> String? {
        if let referer = rule.referer, !referer.isEmpty { return referer }
        if let home = site.homeURL, !home.isEmpty { return home }
        return rule.baseURL.isEmpty ? nil : rule.baseURL
    }

    private static let queryAllowed: CharacterSet = {
        var set = CharacterSet.urlQueryAllowed
        set.remove(charactersIn: "&+=?#")
        return set
    }()

    private static func parseChapterNumber(_ title: String) -> String? {
        let pattern = "([0-9]+(?:\\.[0-9]+)?)"
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return nil }
        let ns = title as NSString
        guard let match = regex.firstMatch(in: title, range: NSRange(location: 0, length: ns.length)) else { return nil }
        return ns.substring(with: match.range(at: 1))
    }
}

// MARK: - MangaDex 官方 API 适配器

enum MangaDexAdapter {
    private static let api = "https://api.mangadex.org"
    private static let uploads = "https://uploads.mangadex.org"

    static func search(query: String, site: InstalledSite) async throws -> [MangaSearchResult] {
        var items: [URLQueryItem] = [
            URLQueryItem(name: "title", value: query),
            URLQueryItem(name: "limit", value: "24"),
            URLQueryItem(name: "includes[]", value: "cover_art"),
            URLQueryItem(name: "includes[]", value: "author"),
            URLQueryItem(name: "order[relevance]", value: "desc")
        ]
        for rating in ["safe", "suggestive", "erotica", "pornographic"] {
            items.append(URLQueryItem(name: "contentRating[]", value: rating))
        }
        var comps = URLComponents(string: "\(api)/manga")
        comps?.queryItems = items
        guard let url = comps?.url else { throw SourceError.invalidURL }
        let json = try await SourceHTTP.fetchJSON(url)
        let data = json["data"] as? [[String: Any]] ?? []

        return data.compactMap { item -> MangaSearchResult? in
            guard let mangaID = item["id"] as? String,
                  let attrs = item["attributes"] as? [String: Any] else { return nil }
            let title = localizedString(attrs["title"]) ?? "未命名"
            let description = localizedString(attrs["description"])
            let status = statusLabel(attrs["status"] as? String)
            var author: String?
            var coverFile: String?
            if let relationships = item["relationships"] as? [[String: Any]] {
                for rel in relationships {
                    let type = rel["type"] as? String
                    if type == "cover_art", let a = rel["attributes"] as? [String: Any] {
                        coverFile = a["fileName"] as? String
                    }
                    if type == "author", let a = rel["attributes"] as? [String: Any], author == nil {
                        author = a["name"] as? String
                    }
                }
            }
            var cover: String?
            if let file = coverFile, !file.isEmpty {
                cover = "\(uploads)/covers/\(mangaID)/\(file).512.jpg"
            }
            var tags: [String] = []
            if let tagArray = attrs["tags"] as? [[String: Any]] {
                for tag in tagArray {
                    if let ta = tag["attributes"] as? [String: Any],
                       let name = localizedString(ta["name"]) {
                        tags.append(name)
                    }
                }
            }
            return MangaSearchResult(
                id: "\(site.pkg)|\(mangaID)",
                sitePkg: site.pkg,
                siteName: site.name,
                title: title,
                url: mangaID,
                coverURL: cover,
                author: author,
                status: status,
                description: description,
                tags: Array(tags.prefix(8))
            )
        }
    }

    static func loadDetail(result: MangaSearchResult, site: InstalledSite) async throws -> MangaDetail {
        let chapters = try await fetchChapters(mangaID: result.url)
        guard !chapters.isEmpty else {
            throw SourceError.empty("这部漫画暂时没有可读章节（可能只有外链章节）")
        }
        return MangaDetail(result: result, chapters: chapters)
    }

    static func loadPages(chapter: MangaChapter, site: InstalledSite) async throws -> [URL] {
        guard let url = URL(string: "\(api)/at-home/server/\(chapter.url)") else {
            throw SourceError.invalidURL
        }
        let json = try await SourceHTTP.fetchJSON(url)
        guard let baseURL = json["baseUrl"] as? String,
              let chapterObj = json["chapter"] as? [String: Any],
              let hash = chapterObj["hash"] as? String else {
            throw SourceError.parse("MangaDex 没有返回图片服务器")
        }
        var files = chapterObj["data"] as? [String] ?? []
        var path = "data"
        if files.isEmpty {
            files = chapterObj["dataSaver"] as? [String] ?? []
            path = "data-saver"
        }
        guard !files.isEmpty else {
            throw SourceError.empty("这一话没有可用图片")
        }
        let urls = files.compactMap { file -> URL? in
            let encoded = file.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? file
            return URL(string: "\(baseURL)/\(path)/\(hash)/\(encoded)")
        }
        guard !urls.isEmpty else {
            throw SourceError.empty("图片地址生成失败")
        }
        return urls
    }

    // MARK: 章节

    private static func fetchChapters(mangaID: String) async throws -> [MangaChapter] {
        let preferences: [[String]] = [["zh", "zh-hk"], ["en"], ["ja"], []]
        for languages in preferences {
            var collected: [MangaChapter] = []
            var offset = 0
            while offset < 1500 {
                var items: [URLQueryItem] = [
                    URLQueryItem(name: "limit", value: "500"),
                    URLQueryItem(name: "offset", value: "\(offset)"),
                    URLQueryItem(name: "order[chapter]", value: "asc"),
                    URLQueryItem(name: "order[volume]", value: "asc"),
                    URLQueryItem(name: "includes[]", value: "scanlation_group")
                ]
                for lang in languages {
                    items.append(URLQueryItem(name: "translatedLanguage[]", value: lang))
                }
                for rating in ["safe", "suggestive", "erotica", "pornographic"] {
                    items.append(URLQueryItem(name: "contentRating[]", value: rating))
                }
                var comps = URLComponents(string: "\(api)/manga/\(mangaID)/feed")
                comps?.queryItems = items
                guard let url = comps?.url else { throw SourceError.invalidURL }
                let json = try await SourceHTTP.fetchJSON(url)
                let data = json["data"] as? [[String: Any]] ?? []
                let total = (json["total"] as? Int) ?? data.count

                for item in data {
                    guard let chapterID = item["id"] as? String,
                          let attrs = item["attributes"] as? [String: Any] else { continue }
                    if attrs["externalUrl"] is String { continue }
                    let pageCount = (attrs["pages"] as? Int) ?? 0
                    if pageCount <= 0 { continue }
                    let chapterNumber = attrs["chapter"] as? String
                    let chapterTitle = attrs["title"] as? String
                    let title: String
                    if let number = chapterNumber, !number.isEmpty {
                        if let t = chapterTitle, !t.isEmpty {
                            title = "第 \(number) 话 · \(t)"
                        } else {
                            title = "第 \(number) 话"
                        }
                    } else if let t = chapterTitle, !t.isEmpty {
                        title = t
                    } else {
                        title = "章节"
                    }
                    collected.append(MangaChapter(
                        id: chapterID,
                        title: title,
                        url: chapterID,
                        language: attrs["translatedLanguage"] as? String,
                        pageCount: pageCount,
                        number: chapterNumber
                    ))
                }
                offset += 500
                if offset >= total || data.isEmpty { break }
            }
            if !collected.isEmpty { return collected }
        }
        return []
    }

    // MARK: 辅助

    private static func localizedString(_ value: Any?) -> String? {
        if let string = value as? String, !string.isEmpty { return string }
        if let dict = value as? [String: Any] {
            for key in ["zh", "zh-hans", "zh-hk", "zh-cn", "en", "ja", "ko"] {
                if let string = dict[key] as? String, !string.isEmpty { return string }
            }
            for (_, item) in dict {
                if let string = item as? String, !string.isEmpty { return string }
            }
        }
        return nil
    }

    private static func statusLabel(_ raw: String?) -> String? {
        switch raw {
        case "ongoing": return "连载中"
        case "completed": return "已完结"
        case "hiatus": return "休刊"
        case "cancelled": return "已取消"
        default: return raw
        }
    }
}
