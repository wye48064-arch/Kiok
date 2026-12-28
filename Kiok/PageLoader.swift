import UIKit
import PDFKit
import ZIPFoundation

/// 按页读取图片（线程安全：内部串行队列 + NSCache）
final class PageLoader {
    static let shared = PageLoader()

    private let cache = NSCache<NSString, UIImage>()
    private let queue = DispatchQueue(label: "com.kiok.pageloader", qos: .userInitiated)
    private var entryCache: [UUID: [String]] = [:]

    private init() {
        cache.countLimit = 24
    }

    /// 读取某一页（同步阻塞，请在后台线程调用）
    func pageImage(for book: Book, page: Int) -> UIImage? {
        guard page >= 0, page < book.pageCount else { return nil }
        let key = "\(book.id.uuidString)-\(page)" as NSString
        if let cached = cache.object(forKey: key) {
            return cached
        }
        let image: UIImage? = queue.sync { () -> UIImage? in
            guard let image = self.load(book: book, page: page) else { return nil }
            self.cache.setObject(image, forKey: key)
            // 预取下一页，让连续阅读更顺
            if page + 1 < book.pageCount {
                let nextKey = "\(book.id.uuidString)-\(page + 1)" as NSString
                if self.cache.object(forKey: nextKey) == nil,
                   let nextImage = self.load(book: book, page: page + 1) {
                    self.cache.setObject(nextImage, forKey: nextKey)
                }
            }
            return image
        }
        return image
    }

    private func load(book: Book, page: Int) -> UIImage? {
        let bookURL = AppPaths.url(for: book.relativePath)
        switch book.kind {
        case .archive:
            return loadArchivePage(book: book, page: page, archiveURL: bookURL)
        case .pdf:
            return loadPDFPage(page: page, pdfURL: bookURL)
        case .folder:
            return loadFolderPage(book: book, page: page, folderURL: bookURL)
        }
    }

    private func entries(for book: Book) -> [String] {
        if let cached = entryCache[book.id] { return cached }
        let bookURL = AppPaths.url(for: book.relativePath)
        var list: [String] = []
        switch book.kind {
        case .archive:
            if let archive = try? Archive(url: bookURL, accessMode: .read) {
                list = LibraryStore.sortedImageEntries(in: archive)
            }
        case .folder:
            let fm = FileManager.default
            if let files = try? fm.contentsOfDirectory(at: bookURL, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles]) {
                list = files
                    .filter { LibraryStore.imageExtensions.contains($0.pathExtension.lowercased()) }
                    .map { $0.lastPathComponent }
                    .sorted { $0.localizedStandardCompare($1) == .orderedAscending }
            }
        case .pdf:
            break
        }
        entryCache[book.id] = list
        return list
    }

    private func loadArchivePage(book: Book, page: Int, archiveURL: URL) -> UIImage? {
        let paths = entries(for: book)
        guard page < paths.count,
              let archive = try? Archive(url: archiveURL, accessMode: .read),
              let entry = archive[paths[page]] else {
            return nil
        }
        let fm = FileManager.default
        let tmp = fm.temporaryDirectory.appendingPathComponent("kiok-page-\(UUID().uuidString)")
        defer { try? fm.removeItem(at: tmp) }
        do {
            _ = try archive.extract(entry, to: tmp)
        } catch {
            return nil
        }
        guard let data = try? Data(contentsOf: tmp) else { return nil }
        return UIImage(data: data)
    }

    private func loadPDFPage(page: Int, pdfURL: URL) -> UIImage? {
        guard let doc = PDFDocument(url: pdfURL), page < doc.pageCount, let pdfPage = doc.page(at: page) else {
            return nil
        }
        let bounds = pdfPage.bounds(for: .mediaBox)
        let maxWidth: CGFloat = 1242
        let scale = bounds.width > 0 ? maxWidth / bounds.width : 1
        let size = CGSize(width: maxWidth, height: max(bounds.height * scale, 1))
        return pdfPage.thumbnail(of: size, for: .mediaBox)
    }

    private func loadFolderPage(book: Book, page: Int, folderURL: URL) -> UIImage? {
        let files = entries(for: book)
        guard page < files.count else { return nil }
        let url = folderURL.appendingPathComponent(files[page])
        return UIImage(contentsOfFile: url.path)
    }

    func clearCache() {
        cache.removeAllObjects()
    }
}