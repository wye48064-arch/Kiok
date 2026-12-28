import SwiftUI
import UIKit
import UniformTypeIdentifiers

struct OpenedBook: Identifiable {
    let id: UUID
}

/// 书架页：大标题 + 系统工具栏菜单 + 继续阅读横向条 + 自适应封面网格
struct LibraryView: View {
    @EnvironmentObject private var library: LibraryStore
    @State private var showFileImporter = false
    @State private var showFolderImporter = false
    @State private var openedBook: OpenedBook?
    @State private var bookToDelete: Book?
    @State private var showDeleteConfirm = false

    /// 自适应列宽：iPhone 双列 / 三列，iPad 更多列
    private let columns = [
        GridItem(.adaptive(minimum: 108, maximum: 168), spacing: KiokMetrics.margin, alignment: .top)
    ]

    var body: some View {
        NavigationStack {
            ZStack {
                Color(.systemBackground)
                    .ignoresSafeArea()

                if library.books.isEmpty {
                    emptyState
                } else {
                    libraryContent
                }

                if library.isImporting {
                    importingOverlay
                }
            }
            .navigationTitle("书架")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Button {
                            showFileImporter = true
                        } label: {
                            Label("导入文件（CBZ / ZIP / PDF）", systemImage: "doc")
                        }
                        Button {
                            showFolderImporter = true
                        } label: {
                            Label("导入文件夹（图片）", systemImage: "folder")
                        }
                    } label: {
                        Label("导入漫画", systemImage: "plus")
                    }
                    .disabled(library.isImporting)
                }
            }
            .fileImporter(
                isPresented: $showFileImporter,
                allowedContentTypes: [.zip, .pdf],
                allowsMultipleSelection: true
            ) { result in
                handleFileResult(result)
            }
            .fileImporter(
                isPresented: $showFolderImporter,
                allowedContentTypes: [.folder],
                allowsMultipleSelection: false
            ) { result in
                handleFileResult(result)
            }
            .fullScreenCover(item: $openedBook) { item in
                ReaderView(bookID: item.id)
                    .environmentObject(library)
            }
            .confirmationDialog(
                "删除《\(bookToDelete?.title ?? "")》？",
                isPresented: $showDeleteConfirm,
                titleVisibility: .visible
            ) {
                Button("删除", role: .destructive) {
                    if let book = bookToDelete {
                        library.delete(book)
                    }
                    bookToDelete = nil
                }
                Button("取消", role: .cancel) {
                    bookToDelete = nil
                }
            } message: {
                Text("会同时删除本地文件和阅读进度，无法恢复。")
            }
            .alert(
                "导入结果",
                isPresented: Binding(
                    get: { library.importMessage != nil },
                    set: { if !$0 { library.importMessage = nil } }
                )
            ) {
                Button("好", role: .cancel) { library.importMessage = nil }
            } message: {
                Text(library.importMessage ?? "")
            }
        }
    }

    // MARK: - 内容

    private var libraryContent: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: KiokMetrics.sectionSpacing) {
                if !library.recentBooks.isEmpty {
                    continueSection
                }
                allBooksSection
            }
            .padding(.top, 4)
            .padding(.bottom, 24)
        }
    }

    private var continueSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionHeader(title: "继续阅读")

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(alignment: .top, spacing: 14) {
                    ForEach(library.recentBooks) { book in
                        Button {
                            openedBook = OpenedBook(id: book.id)
                        } label: {
                            ContinueCard(book: book)
                        }
                        .buttonStyle(.plain)
                        .contextMenu {
                            deleteButton(for: book)
                        }
                    }
                }
                .padding(.horizontal, KiokMetrics.margin)
            }
        }
    }

    private var allBooksSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                SectionHeader(title: "全部漫画")
                Spacer()
                Text("\(library.books.count) 本")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .padding(.trailing, KiokMetrics.margin)
            }

            LazyVGrid(columns: columns, spacing: 18) {
                ForEach(library.sortedBooks) { book in
                    Button {
                        openedBook = OpenedBook(id: book.id)
                    } label: {
                        BookCard(book: book)
                    }
                    .buttonStyle(.plain)
                    .contextMenu {
                        deleteButton(for: book)
                    }
                }
            }
            .padding(.horizontal, KiokMetrics.margin)
        }
    }

    @ViewBuilder
    private func deleteButton(for book: Book) -> some View {
        Button(role: .destructive) {
            bookToDelete = book
            showDeleteConfirm = true
        } label: {
            Label("删除", systemImage: "trash")
        }
    }

    private var emptyState: some View {
        ContentUnavailableView {
            Label("书架还是空的", systemImage: "books.vertical")
        } description: {
            Text("导入 CBZ、ZIP、PDF 文件或图片文件夹开始阅读。\n也可以用「文件」App 把漫画拷贝到「我的 iPhone → Kiok」。")
        } actions: {
            Button {
                showFileImporter = true
            } label: {
                Label("导入漫画", systemImage: "plus")
            }
            .kiokSystemGlassButton(prominent: true)
            .controlSize(.large)
            .disabled(library.isImporting)
        }
    }

    private var importingOverlay: some View {
        VStack(spacing: 12) {
            ProgressView()
                .controlSize(.large)
            Text("正在导入…")
                .font(.subheadline.weight(.medium))
        }
        .padding(.horizontal, 28)
        .padding(.vertical, 22)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .accessibilityElement(children: .combine)
        .accessibilityLabel("正在导入")
    }

    private func handleFileResult(_ result: Result<[URL], Error>) {
        switch result {
        case .success(let urls):
            if !urls.isEmpty {
                library.importURLs(urls)
            }
        case .failure(let error):
            library.importMessage = "选择文件失败：\(error.localizedDescription)"
        }
    }
}

// MARK: - 区块标题

private struct SectionHeader: View {
    let title: String

    var body: some View {
        Text(title)
            .font(.title3.weight(.bold))
            .padding(.horizontal, KiokMetrics.margin)
            .accessibilityAddTraits(.isHeader)
    }
}

// MARK: - 卡片

struct BookCard: View {
    let book: Book

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            CoverView(book: book)

            VStack(alignment: .leading, spacing: 3) {
                Text(book.title)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(.primary)
                    .lineLimit(2, reservesSpace: true)
                    .multilineTextAlignment(.leading)

                Text(subtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityHint("轻点阅读")
    }

    private var subtitle: String {
        if book.isFinished {
            return "已读完 · 共 \(book.pageCount) 页"
        }
        if book.isStarted {
            return "已读 \(book.percentText) · 共 \(book.pageCount) 页"
        }
        return "共 \(book.pageCount) 页"
    }
}

struct ContinueCard: View {
    let book: Book
    private let width: CGFloat = 112

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            CoverView(book: book)
                .frame(width: width)

            VStack(alignment: .leading, spacing: 5) {
                Text(book.title)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(.primary)
                    .lineLimit(1)

                ProgressView(value: book.progress)
                    .accessibilityHidden(true)

                Text("已读 \(book.percentText)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .frame(width: width, alignment: .leading)
        }
        .frame(width: width)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityHint("继续阅读")
    }
}

struct CoverView: View {
    let book: Book
    @State private var uiImage: UIImage?

    var body: some View {
        GeometryReader { geo in
            ZStack {
                Rectangle()
                    .fill(Color(.tertiarySystemFill))

                if let image = uiImage {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFill()
                        .frame(width: geo.size.width, height: geo.size.height)
                        .clipped()
                } else {
                    Image(systemName: "book.closed.fill")
                        .font(.title2)
                        .foregroundStyle(.tertiary)
                }
            }
            .frame(width: geo.size.width, height: geo.size.height)
        }
        .aspectRatio(2.0 / 3.0, contentMode: .fit)
        .clipShape(RoundedRectangle(cornerRadius: KiokMetrics.cardCornerRadius, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: KiokMetrics.cardCornerRadius, style: .continuous)
                .strokeBorder(Color(.separator).opacity(0.35), lineWidth: 0.5)
        }
        .accessibilityHidden(true)
        .task(id: book.coverRelativePath) {
            guard let rel = book.coverRelativePath else {
                uiImage = nil
                return
            }
            let path = AppPaths.url(for: rel).path
            let image = await Task.detached(priority: .utility) {
                UIImage(contentsOfFile: path)
            }.value
            if !Task.isCancelled {
                uiImage = image
            }
        }
    }
}