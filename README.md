# Kiok

纯端上的 iOS 漫画阅读器（SwiftUI，无服务端）。本地阅读器 + 扩展源（Mihon / Keiyoushi 仓库目录 + 端上规则引擎），目标是对齐 KiokuYomi 的原版体验：**导入扩展源 → 安装站点 → 搜索 → 阅读**，全部在设备本地完成。

## 功能（v2.0）

### 本地书库（底线功能）

- **导入**：CBZ / ZIP 压缩包、PDF、图片文件夹（系统「文件」选择器多选）；也可以把文件拷贝到「文件」App → 我的 iPhone → Kiok
- **书架**：封面网格、继续阅读横向条、阅读进度百分比、删除；长按卡片删除
- **阅读器**：竖向连续滚动（默认）、左右翻页（UIPageViewController + 双击 / 双指缩放）、日漫从右往左、滑杆跳页、阅读器内切换模式、屏幕常亮、自动续读

### 扩展源（纯端上）

- **添加仓库**：支持 Keiyoushi / Mihon 格式的 `index.pb`（gzip + protobuf）与 `index.json`，自动把 GitHub `blob` / `raw` 链接转成 raw 地址
  - 示例：`https://github.com/keiyoushi/extensions/raw/repo/index.pb`（实测 1838 个扩展 / 2961 个源）
- **仓库详情**：扩展列表、按名称 / 包名 / 语言筛选、屏蔽成人内容开关、安装 / 卸载站点、刷新仓库
- **聚合搜索**：在扩展源页搜索框输入关键词，并发查询所有已安装且有规则包的站点
- **详情与阅读**：漫画详情、章节列表、在线阅读器（竖向 / 左右翻页 / 从右往左 / 缩放 / 章节切换 / 进度记忆）
- **规则包**：安装扩展后按包名（`matchPackages`）匹配规则包；内置 2 个规则，也支持导入 JSON 规则包（链接或粘贴）
  - `mangapill`（`eu.kanade.tachiyomi.extension.en.mangapill`）：HTML + CSS 选择器解析，**已实测**
  - `mangadex`（`eu.kanade.tachiyomi.extension.all.mangadex`）：调用 MangaDex 官方 API（搜索 / 章节 / at-home 图片服务器）

> **为什么不是直接运行 Keiyoushi APK？**
> Keiyoushi 扩展本体是 Android APK（Kotlin 编译成 `classes.dex`），iOS 没有 JVM，无法原生执行；原版 KiokuYomi 同样是在端上用自有规则包实现（社区 `.kyyrule` 还是加密的，第三方无法复用）。Kiok 的做法是：**兼容扩展仓库目录 + 自研端上规则引擎**。因此不是 1838 个扩展都能直接搜，只有匹配到规则包的站点可用，其余会标记「缺少规则」。

### 界面（Apple HIG + Liquid Glass）

- 系统标准组件：`NavigationStack`、`TabView`（书架 / 扩展源 / 设置）、`Form`、`List`、`ContentUnavailableView`、`Menu`、`Slider`、`.searchable`
- iOS 26 使用原生 Liquid Glass（`glassEffect(_:in:)`、`Glass.interactive()`、`.glass` 按钮样式、标签栏滚动最小化）；iOS 17–25 自动降级为 `ultraThinMaterial` / 边框按钮
- 内容层不使用 Liquid Glass，仅用于标签栏、工具栏与阅读器悬浮控件
- 最小点按区域 44 × 44 pt；间距 8 / 12 / 16 / 20；连续曲率圆角；安全区避让；Dynamic Type 文案；VoiceOver 标签；减弱动态效果
- 系统 SF Pro 字体、SF Symbols 图标

## 目录结构

```
Kiok/
├── project.yml                       # XcodeGen 工程定义（Xcode 工程由它生成，不入库）
├── .github/workflows/ios-build.yml   # 云端编译并产出未签名 IPA（全中文步骤）
└── Kiok/
    ├── KiokApp.swift                 # 入口，注入 LibraryStore / ExtensionsStore
    ├── Models.swift                  # Book 模型、本地路径
    ├── LibraryStore.swift            # 本地书库：导入（CBZ/ZIP/PDF/文件夹）、封面、进度、删除
    ├── PageLoader.swift              # 本地分页图片加载（NSCache + 预取下一页）
    ├── DesignSystem.swift            # HIG 尺寸常量 + Liquid Glass / 材质降级
    ├── RootView.swift                # 底部三个 Tab：书架 / 扩展源 / 设置
    ├── LibraryView.swift             # 书架界面
    ├── ReaderView.swift              # 本地阅读器外壳 + 悬浮玻璃控制层
    ├── VerticalReaderView.swift      # 本地竖向连续滚动
    ├── PagedReaderView.swift         # 本地左右翻页 + 缩放
    ├── ExtensionModels.swift         # 仓库 / 扩展 / 站点 / 规则包 / 进度模型
    ├── ProtobufIndex.swift           # index.pb 解析（gzip 解压 + protobuf 线格式）+ index.json 解析
    ├── ExtensionCatalog.swift        # 内置规则包：MangaPill（HTML）、MangaDex（API）
    ├── RuleEngine.swift              # 规则引擎：SwiftSoup CSS 选择器 + MangaDex 适配器
    ├── ExtensionsStore.swift         # 仓库 / 站点 / 规则 / 搜索 / 进度状态与持久化
    ├── ExtensionsView.swift          # 扩展源主页：聚合搜索、站点、仓库、规则包
    ├── RepoDetailView.swift          # 仓库详情：扩展列表与安装
    ├── MangaDetailView.swift         # 漫画详情与章节列表
    ├── OnlineReaderView.swift        # 在线阅读器（竖向 / 翻页 / 缩放 / 章节切换 / 进度）
    ├── RemoteReaderView.swift        # 在线分页与缩放组件（UIPageViewController）
    ├── RemoteImageLoader.swift       # 在线图片内存 + 磁盘缓存、RemoteImageView
    └── SettingsView.swift            # 设置（阅读 / 扩展源 / AI 能力 / 书库 / 关于）
```

## 规则包 JSON 格式

```json
{
  "id": "mangapill",
  "name": "MangaPill 规则",
  "version": "1.0",
  "engine": "html",
  "matchPackages": ["eu.kanade.tachiyomi.extension.en.mangapill"],
  "baseURL": "https://mangapill.com",
  "referer": "https://mangapill.com/",
  "search": {
    "urlTemplate": "https://mangapill.com/search?q={query}",
    "itemSelector": ".my-3.grid > div",
    "titleSelector": "div.font-black",
    "hrefSelector": "a[href^='/manga/']@href",
    "coverSelector": "img@data-src"
  },
  "manga": {
    "titleSelector": "h1",
    "coverSelector": "img@data-src",
    "descriptionSelector": "p.text--secondary",
    "chapterSelector": "#chapters a",
    "chapterHrefSelector": "@href",
    "reverseChapters": true
  },
  "pages": {
    "imageSelector": "img.js-page@data-src"
  }
}
```

- 选择器使用 CSS 语法；`@属性名` 取属性（如 `img@data-src`），不带 `@` 取文本；`||` 分隔多个候选选择器
- `engine` 支持 `html`（SwiftSoup 解析）与 `mangadex`（官方 API）
- 自定义规则优先于内置规则（同 `id` 覆盖）

## 构建与安装

1. 推送到 `main` 分支（或在 Actions 页手动运行「构建未签名 IPA」）。
2. 工作流跑在 `macos-26` 镜像（自带 Xcode 26 / iOS 26 SDK），编译出兼容 iOS 17+ 的包；旧版 Xcode 下 Liquid Glass 分支会自动降级。
3. 在 Actions 运行记录底部下载产物 `Kiok-unsigned-ipa`，解压得到 `Kiok-unsigned.ipa`。
4. 用你自己的签名工具（AltStore / SideStore / 企业签 / 开发者证书等）重签后安装。

本地构建（macOS + Xcode）：

```bash
brew install xcodegen
xcodegen generate
open Kiok.xcodeproj
```

## 依赖

- iOS 17.0+
- [ZIPFoundation](https://github.com/weichsel/ZIPFoundation)（解压 CBZ / ZIP）
- [SwiftSoup](https://github.com/scinfu/SwiftSoup)（HTML 解析）
- UIKit、SwiftUI、PDFKit、Compression、CryptoKit（系统框架）

## 路线图与已知限制

| 阶段 | 内容 | 状态 |
| --- | --- | --- |
| 1 | 本地阅读器（CBZ/ZIP/PDF/文件夹、书架、竖向 / 翻页 / RTL / 缩放、进度） | ✅ v1.0 |
| 2 | 扩展源：导入仓库 → 安装站点 → 搜索 → 章节 → 阅读（规则引擎 + 内置规则 + 导入规则包） | ✅ v2.0（内置规则 2 个） |
| 3 | 规则生态扩展：更多内置规则、规则在线更新、章节离线下载、WebView 验证 Cookie | 待开发 |
| 4 | AI 翻译（端侧 OCR + 翻译，自备 API Key）、自动上色 | 待开发 |

已知限制：

- 不能直接执行 Keiyoushi 扩展 APK；没有规则包的站点不可搜索
- 网页站点改版可能导致 HTML 规则失效，需要更新规则
- 未签名 IPA 需自行重签；GitHub Actions 的 macOS runner 在高峰期可能排队
