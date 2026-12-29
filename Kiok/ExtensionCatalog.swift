import Foundation

/// 内置规则包目录
///
/// Keiyoushi 扩展本体是 Android APK，iOS 无法直接执行；
/// 因此这里用「规则包」描述站点的搜索 / 章节 / 图片解析方式，
/// 安装扩展后按包名匹配对应规则包即可在端上完成搜索与阅读。
enum RuleCatalog {
    static let builtIn: [RulePackage] = [mangaPill, mangaDex]

    /// MangaPill：HTML 解析（已实测）
    static let mangaPill = RulePackage(
        id: "mangapill",
        name: "MangaPill 规则",
        version: "1.0",
        engine: "html",
        matchPackages: ["eu.kanade.tachiyomi.extension.en.mangapill"],
        baseURL: "https://mangapill.com",
        referer: "https://mangapill.com/",
        search: RuleSearch(
            urlTemplate: "https://mangapill.com/search?q={query}",
            itemSelector: ".my-3.grid > div",
            titleSelector: "div.font-black",
            hrefSelector: "a[href^='/manga/']@href",
            coverSelector: "img@data-src"
        ),
        manga: RuleManga(
            titleSelector: "h1",
            coverSelector: "img@data-src",
            descriptionSelector: "p.text--secondary",
            authorSelector: nil,
            statusSelector: nil,
            chapterSelector: "#chapters a",
            chapterHrefSelector: "@href",
            reverseChapters: true
        ),
        pages: RulePages(imageSelector: "img.js-page@data-src"),
        notes: "内置规则：解析 MangaPill 的搜索页、漫画页与章节页。"
    )

    /// MangaDex：官方 JSON API
    static let mangaDex = RulePackage(
        id: "mangadex",
        name: "MangaDex 规则",
        version: "1.0",
        engine: "mangadex",
        matchPackages: ["eu.kanade.tachiyomi.extension.all.mangadex"],
        baseURL: "https://mangadex.org",
        referer: "https://mangadex.org/",
        search: nil,
        manga: nil,
        pages: nil,
        notes: "内置规则：调用 MangaDex 官方 API（搜索 / 章节 / at-home 图片服务器）。"
    )
}
