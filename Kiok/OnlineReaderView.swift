import SwiftUI
import UIKit

struct OnlineReaderContext: Identifiable {
    let id = UUID()
    let detail: MangaDetail
    let startIndex: Int
}

/// 在线章节阅读器：支持竖向连续滚动、左右翻页（含从右往左）、缩放、章节切换与进度记忆
struct OnlineReaderView: View {
    @EnvironmentObject private var extensions: ExtensionsStore
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.verticalSizeClass) private var verticalSizeClass

    @AppStorage("reader.mode") private var storedMode: String = ReaderMode.vertical.rawValue
    @AppStorage("reader.rtl") private var storedRTL: Bool = false
    @AppStorage("reader.keepAwake") private var storedKeepAwake: Bool = true

    let context: OnlineReaderContext

    @State private var chapterIndex: Int
    @State private var pages: [URL] = []
    @State private var isLoading: Bool = true
    @State private var errorText: String?
    @State private var page: Int = 0
    @State private var jumpRequest: ReaderJump?
    @State private var showChrome: Bool = true
    @State private var sliderValue: Double = 0
    @State private var isScrubbing: Bool = false
    @State private var loadToken = UUID()
    @State private var showChapterList: Bool = false

    init(context: OnlineReaderContext) {
        self.context = context
        let count = context.detail.chapters.count
        let start = min(max(context.startIndex, 0), max(count - 1, 0))
        _chapterIndex = State(initialValue: start)
    }

    // MARK: - 计算属性

    private var chapters: [MangaChapter] { context.detail.chapters }
    private var result: MangaSearchResult { context.detail.result }

    private var safeChapterIndex: Int {
        min(max(chapterIndex, 0), max(chapters.count - 1, 0))
    }

    private var currentChapter: MangaChapter {
        chapters[safeChapterIndex]
    }

    private var isPaged: Bool { storedMode == ReaderMode.paged.rawValue }
    private var isRTL: Bool { storedRTL && isPaged }
    private var isCompactHeight: Bool { verticalSizeClass == .compact }

    private var referer: String? {
        guard let site = extensions.site(forPkg: result.sitePkg) else { return nil }
        if let value = extensions.rule(for: site)?.referer, !value.isEmpty { return value }
        return site.homeURL
    }

    private var pageNumber: Int {
        min(page + 1, max(pages.count, 1))
    }

    // MARK: - 视图

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            if isLoading {
                loadingView
            } else if let errorText = errorText {
                errorView(errorText)
            } else if !pages.isEmpty {
                readerContent
                    .id(currentChapter.id)

                if showChrome {
                    chromeOverlay
                        .transition(.opacity)
                }
            }
        }
        .statusBarHidden(true)
        .persistentSystemOverlays(.hidden)
        .onAppear {
            setup()
        }
        .onDisappear {
            UIApplication.shared.isIdleTimerDisabled = false
        }
        .onChange(of: page) { _, newValue in
            guard !isLoading, !pages.isEmpty else { return }
            extensions.updateProgress(
                result: result,
                chapter: currentChapter,
                page: newValue,
                totalPages: pages.count
            )
            if !isScrubbing {
                sliderValue = Double(newValue)
            }
        }
        .sheet(isPresented: $showChapterList) {
            ChapterListSheet(
                chapters: chapters,
                currentIndex: safeChapterIndex,
                progress: extensions.progress(for: result.id)
            ) { index in
                showChapterList = false
                jumpToChapter(index)
            }
        }
    }

    private var loadingView: some View {
        VStack(spacing: 12) {
            ProgressView()
                .controlSize(.large)
                .tint(.white)
            Text("正在加载章节…")
                .font(.subheadline)
                .foregroundStyle(.white.opacity(0.8))
        }
    }

    private func errorView(_ message: String) -> some View {
        VStack(spacing: 14) {
            Image(systemName: "exclamationmark.triangle")
                .font(.largeTitle)
                .foregroundStyle(.white.opacity(0.8))
            Text(message)
                .font(.subheadline)
                .foregroundStyle(.white.opacity(0.8))
                .multilineTextAlignment(.center)
                .padding(.horizontal, 32)
            Button("重试") {
                loadChapter(restoreProgress: true)
            }
            .kiokSystemGlassButton(prominent: true)
            .controlSize(.large)
        }
    }

    @ViewBuilder
    private var readerContent: some View {
        if isPaged {
            RemotePagedReaderView(
                pages: pages,
                referer: referer,
                currentPage: $page,
                jumpRequest: $jumpRequest,
                rightToLeft: isRTL,
                onTap: toggleChrome
            )
            .ignoresSafeArea()
        } else {
            RemoteVerticalReaderView(
                pages: pages,
                referer: referer,
                currentPage: $page,
                jumpRequest: $jumpRequest,
                startPage: page,
                onTap: toggleChrome
            )
            .ignoresSafeArea()
        }
    }

    // MARK: - 生命周期与加载

    private func setup() {
        if storedKeepAwake {
            UIApplication.shared.isIdleTimerDisabled = true
        }
        loadChapter(restoreProgress: true)
    }

    private func loadChapter(restoreProgress: Bool) {
        let token = UUID()
        loadToken = token
        let chapter = currentChapter
        let saved = extensions.progress(for: result.id)
        let startPage = (restoreProgress && saved?.chapterID == chapter.id) ? (saved?.page ?? 0) : 0

        isLoading = true
        errorText = nil
        pages = []
        page = 0
        sliderValue = 0

        Task { @MainActor in
            do {
                let urls = try await extensions.loadPages(chapter: chapter, sitePkg: result.sitePkg)
                guard loadToken == token else { return }
                pages = urls
                let clamped = min(max(startPage, 0), max(urls.count - 1, 0))
                page = clamped
                sliderValue = Double(clamped)
                isLoading = false
                RemoteImageLoader.shared.prefetch(Array(urls.prefix(2)), referer: referer)
            } catch {
                guard loadToken == token else { return }
                errorText = error.localizedDescription
                isLoading = false
            }
        }
    }

    private func jumpToChapter(_ index: Int) {
        guard index >= 0, index < chapters.count, index != chapterIndex else { return }
        chapterIndex = index
        jumpRequest = nil
        showChrome = true
        loadChapter(restoreProgress: true)
    }

    // MARK: - 控制层

    private var chromeOverlay: some View {
        VStack(spacing: 0) {
            topControls
            Spacer(minLength: 0)
            bottomControls
        }
        .environment(\.colorScheme, .dark)
    }

    private var topControls: some View {
        HStack(alignment: .center, spacing: 10) {
            Button {
                dismiss()
            } label: {
                Image(systemName: "xmark")
                    .font(.body.weight(.semibold))
                    .foregroundStyle(.primary)
                    .frame(width: KiokMetrics.touchTarget, height: KiokMetrics.touchTarget)
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .kiokGlass(in: Circle(), interactive: true)
            .accessibilityLabel("关闭阅读器")

            Spacer(minLength: 0)

            VStack(spacing: 1) {
                Text(currentChapter.title)
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1)
                    .truncationMode(.middle)
                Text("\(pageNumber) / \(max(pages.count, 1))")
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 6)
            .frame(minHeight: 36)
            .kiokGlass(in: Capsule())
            .accessibilityElement(children: .combine)

            Spacer(minLength: 0)

            Button {
                showChapterList = true
            } label: {
                Image(systemName: "list.bullet")
                    .font(.body.weight(.semibold))
                    .foregroundStyle(.primary)
                    .frame(width: KiokMetrics.touchTarget, height: KiokMetrics.touchTarget)
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .kiokGlass(in: Circle(), interactive: true)
            .accessibilityLabel("章节列表")
        }
        .padding(.horizontal, KiokMetrics.margin)
        .padding(.top, isCompactHeight ? 4 : 8)
    }

    private var bottomControls: some View {
        VStack(spacing: isCompactHeight ? 6 : 12) {
            progressRow
            Divider()
            optionsRow
        }
        .foregroundStyle(.primary)
        .padding(isCompactHeight ? 10 : 14)
        .kiokGlass(in: RoundedRectangle(cornerRadius: KiokMetrics.panelCornerRadius, style: .continuous))
        .padding(.horizontal, KiokMetrics.margin)
        .padding(.bottom, isCompactHeight ? 4 : 8)
    }

    private var progressRow: some View {
        HStack(spacing: 4) {
            Button {
                step(-1)
            } label: {
                Image(systemName: "chevron.left")
                    .font(.body.weight(.semibold))
                    .frame(width: KiokMetrics.touchTarget, height: KiokMetrics.touchTarget)
                    .contentShape(Rectangle())
            }
            .disabled(page <= 0)
            .opacity(page <= 0 ? 0.4 : 1)
            .accessibilityLabel("上一页")

            Slider(
                value: $sliderValue,
                in: 0...Double(max(pages.count - 1, 1)),
                step: 1,
                onEditingChanged: { editing in
                    isScrubbing = editing
                    if !editing {
                        jump(to: Int(sliderValue.rounded()))
                    }
                }
            )
            .accessibilityLabel("阅读进度")
            .accessibilityValue("第 \(pageNumber) 页，共 \(pages.count) 页")

            Button {
                step(1)
            } label: {
                Image(systemName: "chevron.right")
                    .font(.body.weight(.semibold))
                    .frame(width: KiokMetrics.touchTarget, height: KiokMetrics.touchTarget)
                    .contentShape(Rectangle())
            }
            .disabled(page >= pages.count - 1)
            .opacity(page >= pages.count - 1 ? 0.4 : 1)
            .accessibilityLabel("下一页")
        }
    }

    private var optionsRow: some View {
        HStack(spacing: 8) {
            Button {
                toggleMode()
            } label: {
                Label(
                    isPaged ? "竖向滚动" : "左右翻页",
                    systemImage: isPaged ? "arrow.up.arrow.down" : "book"
                )
                .font(.footnote.weight(.semibold))
                .padding(.horizontal, 12)
                .frame(minHeight: 36)
                .background(Color.white.opacity(0.14), in: Capsule())
                .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(isPaged ? "切换为竖向连续滚动" : "切换为左右翻页")

            if isPaged {
                Button {
                    storedRTL.toggle()
                } label: {
                    Label(
                        storedRTL ? "从右往左" : "从左往右",
                        systemImage: "arrow.left.arrow.right"
                    )
                    .font(.footnote.weight(.semibold))
                    .padding(.horizontal, 12)
                    .frame(minHeight: 36)
                    .background(
                        storedRTL ? Color.accentColor : Color.white.opacity(0.14),
                        in: Capsule()
                    )
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("阅读方向")
                .accessibilityValue(storedRTL ? "从右往左" : "从左往右")
            }

            Spacer(minLength: 4)

            Button {
                jumpToChapter(chapterIndex - 1)
            } label: {
                Image(systemName: "backward.end")
                    .font(.footnote.weight(.bold))
                    .frame(width: 36, height: 36)
                    .contentShape(Rectangle())
            }
            .disabled(chapterIndex <= 0)
            .opacity(chapterIndex <= 0 ? 0.35 : 1)
            .accessibilityLabel("上一话")

            Button {
                jumpToChapter(chapterIndex + 1)
            } label: {
                Image(systemName: "forward.end")
                    .font(.footnote.weight(.bold))
                    .frame(width: 36, height: 36)
                    .contentShape(Rectangle())
            }
            .disabled(chapterIndex >= chapters.count - 1)
            .opacity(chapterIndex >= chapters.count - 1 ? 0.35 : 1)
            .accessibilityLabel("下一话")
        }
    }

    private func toggleChrome() {
        if reduceMotion {
            showChrome.toggle()
        } else {
            withAnimation(.snappy(duration: 0.22)) {
                showChrome.toggle()
            }
        }
    }

    // MARK: - 翻页

    private func step(_ delta: Int) {
        jump(to: page + delta)
    }

    private func jump(to target: Int) {
        let clamped = min(max(target, 0), max(pages.count - 1, 0))
        jumpRequest = ReaderJump(page: clamped)
        if !isPaged {
            page = clamped
        }
    }

    private func toggleMode() {
        let clamped = min(max(page, 0), max(pages.count - 1, 0))
        storedMode = isPaged ? ReaderMode.vertical.rawValue : ReaderMode.paged.rawValue
        jumpRequest = ReaderJump(page: clamped)
        sliderValue = Double(clamped)
    }
}

// MARK: - 章节列表

private struct ChapterListSheet: View {
    let chapters: [MangaChapter]
    let currentIndex: Int
    let progress: ReadingProgress?
    let onSelect: (Int) -> Void

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollViewReader { proxy in
                List {
                    ForEach(Array(chapters.enumerated()), id: \.element.id) { index, chapter in
                        Button {
                            onSelect(index)
                        } label: {
                            HStack(spacing: 12) {
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(chapter.title)
                                        .font(.subheadline)
                                        .foregroundStyle(.primary)
                                        .lineLimit(2)
                                        .multilineTextAlignment(.leading)

                                    Text(subtitle(for: chapter))
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                                Spacer(minLength: 8)
                                if index == currentIndex {
                                    Image(systemName: "checkmark.circle.fill")
                                        .foregroundStyle(Color.accentColor)
                                } else if let progress = progress, progress.chapterID == chapter.id {
                                    Text("读到 \(progress.page + 1) 页")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .id(index)
                    }
                }
                .listStyle(.plain)
                .onAppear {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
                        proxy.scrollTo(currentIndex, anchor: .center)
                    }
                }
            }
            .navigationTitle("章节（\(chapters.count)）")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { dismiss() }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    private func subtitle(for chapter: MangaChapter) -> String {
        var parts: [String] = []
        if let pages = chapter.pageCount, pages > 0 {
            parts.append("\(pages) 页")
        }
        let language = Self.languageLabel(chapter.language)
        if !language.isEmpty {
            parts.append(language)
        }
        return parts.isEmpty ? "章节" : parts.joined(separator: " · ")
    }

    static func languageLabel(_ code: String?) -> String {
        guard let code = code, !code.isEmpty, code != "all" else { return "" }
        switch code {
        case "zh": return "简中"
        case "zh-hk": return "繁中"
        case "en": return "EN"
        case "ja": return "日文"
        case "ko": return "韩文"
        default: return code.uppercased()
        }
    }
}
