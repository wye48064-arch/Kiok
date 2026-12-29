import SwiftUI

/// 漫画详情页：封面、简介、章节列表，点击章节进入在线阅读器
struct MangaDetailView: View {
    @EnvironmentObject private var extensions: ExtensionsStore
    let result: MangaSearchResult

    @State private var detail: MangaDetail?
    @State private var isLoading: Bool = true
    @State private var errorText: String?
    @State private var readerContext: OnlineReaderContext?
    @State private var descriptionExpanded: Bool = false

    private var info: MangaSearchResult {
        detail?.result ?? result
    }

    private var referer: String? {
        guard let site = extensions.site(forPkg: result.sitePkg) else { return nil }
        if let value = extensions.rule(for: site)?.referer, !value.isEmpty { return value }
        return site.homeURL
    }

    var body: some View {
        List {
            Section {
                headerSection
            }

            if isLoading {
                Section {
                    HStack(spacing: 10) {
                        ProgressView()
                        Text("正在获取章节…")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    .padding(.vertical, 6)
                }
            } else if let errorText = errorText {
                Section {
                    VStack(alignment: .leading, spacing: 10) {
                        Label(errorText, systemImage: "exclamationmark.triangle")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                        Button("重试") {
                            Task { await load() }
                        }
                        .buttonStyle(.borderedProminent)
                    }
                    .padding(.vertical, 4)
                }
            } else if let detail = detail {
                Section {
                    ForEach(Array(detail.chapters.enumerated()), id: \.element.id) { index, chapter in
                        Button {
                            readerContext = OnlineReaderContext(detail: detail, startIndex: index)
                        } label: {
                            chapterRow(chapter)
                        }
                        .buttonStyle(.plain)
                    }
                } header: {
                    HStack {
                        Text("章节")
                        Spacer()
                        Text("\(detail.chapters.count) 话")
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle(result.title)
        .navigationBarTitleDisplayMode(.inline)
        .task(id: result.id) {
            await load()
        }
        .fullScreenCover(item: $readerContext) { context in
            OnlineReaderView(context: context)
                .environmentObject(extensions)
        }
    }

    // MARK: - 头部

    private var headerSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top, spacing: 14) {
                RemoteImageView(urlString: info.coverURL, referer: referer, contentMode: .fill)
                    .frame(width: 104, height: 150)
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .overlay {
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .strokeBorder(Color(.separator).opacity(0.35), lineWidth: 0.5)
                    }
                    .accessibilityHidden(true)

                VStack(alignment: .leading, spacing: 6) {
                    Text(info.title)
                        .font(.headline)
                        .foregroundStyle(.primary)
                        .fixedSize(horizontal: false, vertical: true)

                    if let author = info.author, !author.isEmpty {
                        Label(author, systemImage: "person")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }

                    if let status = info.status, !status.isEmpty {
                        Label(status, systemImage: "circle.dashed")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }

                    Label(info.siteName, systemImage: "puzzlepiece.extension")
                        .font(.caption)
                        .foregroundStyle(.secondary)

                    if let progress = extensions.progress(for: result.id) {
                        Text("读到 \(progress.chapterTitle) · 第 \(progress.page + 1)/\(max(progress.totalPages, 1)) 页")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(2)
                    }
                }
            }

            if !info.tags.isEmpty {
                Text(info.tags.joined(separator: " · "))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            if let description = info.description, !description.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    Text(description)
                        .font(.subheadline)
                        .foregroundStyle(.primary)
                        .lineLimit(descriptionExpanded ? nil : 5)
                        .fixedSize(horizontal: false, vertical: true)

                    Button(descriptionExpanded ? "收起" : "展开全部") {
                        withAnimation(.snappy(duration: 0.2)) {
                            descriptionExpanded.toggle()
                        }
                    }
                    .font(.footnote.weight(.medium))
                }
            }
        }
        .padding(.vertical, 4)
    }

    // MARK: - 章节行

    private func chapterRow(_ chapter: MangaChapter) -> some View {
        let progress = extensions.progress(for: result.id)
        let isCurrent = progress?.chapterID == chapter.id

        return HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text(chapter.title)
                    .font(.subheadline)
                    .foregroundStyle(.primary)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)

                HStack(spacing: 6) {
                    if let pages = chapter.pageCount, pages > 0 {
                        Text("\(pages) 页")
                    }
                    if let language = Self.languageLabel(chapter.language) {
                        Text(language)
                    }
                }
                .font(.caption)
                .foregroundStyle(.secondary)
            }

            Spacer(minLength: 8)

            if isCurrent {
                Image(systemName: "bookmark.fill")
                    .font(.footnote)
                    .foregroundStyle(Color.accentColor)
                    .accessibilityLabel("上次读到")
            }

            Image(systemName: "chevron.right")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.tertiary)
        }
        .contentShape(Rectangle())
    }

    // MARK: - 加载

    @MainActor
    private func load() async {
        isLoading = true
        errorText = nil
        do {
            let loaded = try await extensions.loadDetail(for: result)
            detail = loaded
            isLoading = false
        } catch {
            errorText = error.localizedDescription
            isLoading = false
        }
    }

    private static func languageLabel(_ code: String?) -> String? {
        guard let code = code, !code.isEmpty, code != "all" else { return nil }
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
