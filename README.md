# Kiok

纯端上的 iOS 漫画阅读器（SwiftUI，无服务端）。第一版聚焦「本地书库 + 阅读器」，第二阶段接入扩展源（规则源）与 AI 翻译 / 自动上色。

## 第一版功能（v1.0）

- **导入**：CBZ / ZIP 压缩包、PDF、图片文件夹（支持系统「文件」选择器多选）；也可以直接把文件拷贝到「文件」App → 我的 iPhone → Kiok
- **书架**：封面网格、继续阅读、阅读进度百分比、删除；长按卡片删除
- **阅读器**
  - 竖向连续滚动（默认）
  - 左右翻页（UIPageViewController 分页，支持双击 / 双指缩放）
  - 日漫从右往左（翻页模式下生效）
  - 底部滑杆跳页、上一页 / 下一页按钮、阅读器内切换竖向 / 翻页
  - 屏幕常亮（可在设置里关闭）
  - 自动记住进度并续读
- **设置**：默认阅读模式、从右往左、常亮、书库统计
- **扩展源**：占位页（第二阶段接入）
- **界面（Apple HIG）**
  - 系统标准组件：`NavigationStack` 大标题、`TabView` 标签栏（书架 / 扩展源 / 设置，实心 SF Symbols）、`Form`、`ContentUnavailableView`、`Menu`、`ProgressView`、`Slider`、系统确认弹窗
  - 基础材质：iOS 26 运行时使用原生 Liquid Glass（`glassEffect(_:in:)`、`Glass.interactive()`）承载标签页栏与阅读器悬浮控件；iOS 17–25 自动降级为 `ultraThinMaterial`
  - 内容层（书架卡片、路线图、导入提示）只用系统背景色与标准材质，不给内容卡片套 Liquid Glass
  - 布局与安全区：内容延伸到标签栏 / 导航栏下方；阅读器控制层留在安全区内，避开灵动岛与主屏幕指示条；最小点按区域 44 × 44 pt；间距走 4 的倍数（8 / 12 / 16 / 20）
  - 适配：动态字体、自适应网格列数、横屏紧凑高度、减弱动态效果、VoiceOver 标签
  - 尺寸与字体遵循 Apple Design Resources：系统 SF Pro（Dynamic Type）、SF Symbols 图标、连续曲率圆角

## 目录结构

```
Kiok/
├── project.yml                 # XcodeGen 工程定义（Xcode 工程由它生成，不入库）
├── .github/workflows/ios-build.yml  # GitHub Actions：云端编译并产出未签名 IPA
└── Kiok/
    ├── KiokApp.swift           # 入口
    ├── Models.swift            # Book 模型、路径、通用工具
    ├── LibraryStore.swift      # 书库管理：导入（CBZ/ZIP/PDF/文件夹）、封面、进度、删除
    ├── PageLoader.swift        # 分页图片加载（NSCache + 预取下一页）
    ├── DesignSystem.swift      # HIG 尺寸常量 + Liquid Glass / 材质降级修饰器
    ├── RootView.swift          # 底部三个 Tab：书架 / 扩展源 / 设置
    ├── LibraryView.swift       # 书架界面
    ├── ReaderView.swift        # 阅读器外壳 + 悬浮玻璃控制层
    ├── VerticalReaderView.swift# 竖向连续滚动
    ├── PagedReaderView.swift   # 左右翻页 + 缩放
    ├── ExtensionsView.swift    # 扩展源占位页
    └── SettingsView.swift      # 设置
```

## 构建与安装

1. 推送到 `main` 分支（或在 Actions 页手动运行 `Build Unsigned IPA`）。
2. 工作流跑在 `macos-26` 镜像（自带 Xcode 26 / iOS 26 SDK），编译出同时兼容 iOS 17+ 的包。
3. 在 Actions 运行记录底部下载产物 `Kiok-unsigned-ipa`。
4. 解压得到 `Kiok-unsigned.ipa`，用你自己的签名工具（AltStore / SideStore / 企业签 / 开发者证书等）重签后安装到 iPhone。

本地构建（需要 macOS + Xcode 26，旧版 Xcode 15/16 没有 iOS 26 SDK，无法编译 Liquid Glass 分支）：

```bash
brew install xcodegen
xcodegen generate
open Kiok.xcodeproj
```

## 依赖

- iOS 17.0+
- [ZIPFoundation](https://github.com/weichsel/ZIPFoundation) 0.9.19+（解压 CBZ / ZIP）
- PDFKit、UIKit、SwiftUI（系统框架）

## 路线图

| 阶段 | 内容 | 状态 |
| --- | --- | --- |
| 1 | 本地阅读器（CBZ/ZIP/PDF/文件夹导入、书架、阅读器、进度） | ✅ v1.0 |
| 2 | 扩展源入口：纯端上规则源（JS 规则引擎，JavaScriptCore），支持粘贴规则源地址 → 安装站点 → 搜索 → 阅读 | 待开发 |
| 3 | AI 翻译（Vision OCR + 系统翻译框架）、自动上色 | 待开发 |

> 说明：Keiyoushi 官方扩展是 Kotlin/JVM 字节码，无法在 iOS 端直接原生运行；原版 App 也是在端上自行实现了兼容运行时。Kiok 的扩展源方案采用「自研 JS 规则引擎 + JSON 站点规则」，保持纯端上、无服务端。