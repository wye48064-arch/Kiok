import SwiftUI
import UIKit
import UniformTypeIdentifiers

struct OpenedBook: Identifiable {
    let id: UUID
}

struct LibraryView: View {
    @EnvironmentObject private var library: LibraryStore
    @State private var showFileImporter = false
    @State private var showFolderImporter = false
    @State private var openedBook: OpenedBook?
    @State private var bookToDelete: Book?
    @State private var showDeleteConfirm = false

    private let columns = [
        GridItem(.adaptive(minimum: 108, maximum: 160), spacing: 14, alignment: .top)
    ]

    var body: some View {
        NavigationStack {
            ZStack {
                ScrollView {
                    if library.books.isEmpty {
                        emptyState
                    } else {
                        content
                    }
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
                        Image(systemName: "plus")
                            .font(.title3.weight(.semibold))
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

    private var content: some View {
        VStack(alignment: .leading, spacing: 8) {
            if !library.recentBooks.isEmpty {
                Text("继续阅读")
                    .font(.headline)
                    .padding(.horizontal, 16)
                    .padding(.top, 8)

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(alignment: .top, spacing: 14) {
                        ForEach(library.recentBooks) { book in
                            Button {
                                openedBook = OpenedBook(id: book.id)
                            } label: {
                                RecentCard(book: book)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.bottom, 4)
                }
            }

            Text("全部漫画（\(library.books.count)）")
                .font(.headline)
                .padding(.horizontal, 16)
                .padding(.top, 10)

            LazyVGrid(columns: columns, spacing: 18) {
                ForEach(library.sortedBooks) { book in
                    Button {
                        openedBook = OpenedBook(id: book.id)
                    } label: {
                        BookCard(book: book)
                    }
                    .buttonStyle(.plain)
                    .contextMenu {
                        Button(role: .destructive) {
                            bookToDelete = book
                            showDeleteConfirm = true
                        } label: {
                            Label("删除", systemImage: "trash")
                        }
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 28)
        }
    }

    private var emptyState: some View {
        VStack(spacing: 14) {
            Image(systemName: "books.vertical")
                .font(.system(size: 52))
                .foregroundStyle(.secondary)
                .padding(.top, 120)
            Text("书架还是空的")
                .font(.title3.weight(.semibold))
            Text("点右上角「+」导入 CBZ / ZIP / PDF 文件或图片文件夹。\n也可以用「文件」App 把文件拷进「我的 iPhone → Kiok」。")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 32)
            Button {
                showFileImporter = true
            } label: {
                Label("导入漫画", systemImage: "plus")
                    .font(.headline)
                    .padding(.horizontal, 22)
                    .padding(.vertical, 10)
            }
            .buttonStyle(.borderedProminent)
            .padding(.top, 6)
        }
        .frame(maxWidth: .infinity)
    }

    private var importingOverlay: some View {
        VStack(spacing: 12) {
            ProgressView()
                .controlSize(.large)
            Text("正在导入…")
                .font(.subheadline)
        }
        .padding(24)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16))
        .shadow(radius: 12)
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

// MARK: - 卡片

struct BookCard: View {
    let book: Book

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ZStack(alignment: .bottomLeading) {
                CoverView(book: book)
                if book.isStarted {
                    Text(book.percentText)
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 3)
                        .background(.black.opacity(0.62), in: Capsule())
                        .padding(6)
                }
            }
            Text(book.title)
                .font(.footnote.weight(.medium))
                .lineLimit(2)
                .multilineTextAlignment(.leading)
                .foregroundStyle(.primary)
            Text("\(book.pageCount) 页")
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct RecentCard: View {
    let book: Book

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            CoverView(book: book)
                .frame(width: 92)
            Text(book.title)
                .font(.caption)
                .lineLimit(1)
                .frame(width: 92, alignment: .leading)
            Text("已读 \(book.percentText)")
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
        .frame(width: 92)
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
                    Image(systemName: "book.closed")
                        .font(.title2)
                        .foregroundStyle(.secondary)
                }
            }
            .frame(width: geo.size.width, height: geo.size.height)
        }
        .aspectRatio(2.0 / 3.0, contentMode: .fit)
        .clipShape(RoundedRectangle(cornerRadius: 8))
        .shadow(color: .black.opacity(0.12), radius: 3, x: 0, y: 1)
        .task(id: book.coverRelativePath) {
            guard let rel = book.coverRelativePath else {
                uiImage = nil
                return
            }
            let path = AppPaths.url(for: rel).path
            let image = await Task.detached(priority: .utility) {
                UIImage(contentsOfFile: path)
            }.value
            uiImage = image
        }
    }
}