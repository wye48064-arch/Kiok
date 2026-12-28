import Foundation
import SwiftUI
import UIKit
import PDFKit
import ZIPFoundation

@MainActor
final class LibraryStore: ObservableObject {
    @Published var books: [Book] = []
    @Published var isImporting: Bool = false
    @Published var importMessage: String? = nil

    init() {
        Self.prepareDirectories()
        load()
    }

    // MARK: - 存储

    nonisolated static func prepareDirectories() {
        let fm = FileManager.default
        try? fm.createDirectory(at: AppPaths.books, withIntermediateDirectories: true)
        try? fm.createDirectory(at: AppPaths.covers, withIntermediateDirectories: true)
    }

    func load() {
        guard let data = try? Data(contentsOf: AppPaths.metadata) else {
            books = []
            return
        }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        books = (try? decoder.decode([Book].self, from: data)) ?? []
    }

    func save() {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        if let data = try? encoder.encode(books) {
            try? data.write(to: AppPaths.metadata, options: .atomic)
        }
    }

    // MARK: - 计算属性

    var sortedBooks: [Book] {
        books.sorted { a, b in
            let da = a.lastReadAt ?? a.addedAt
            let db = b.lastReadAt ?? b.addedAt
            return da > db
        }
    }

    var recentBooks: [Book] {
        books
            .filter { $0.lastReadAt != nil }
            .sorted { ($0.lastReadAt ?? .distantPast) > ($1.lastReadAt ?? .distantPast) }
    }

    var totalSize: Int64 {
        books.reduce(0) { $0 + $1.fileSize }
    }

    // MARK: - 导入

    func importURLs(_ urls: [URL]) {
        guard !isImporting, !urls.isEmpty else { return }
        isImporting = true
        Task {
            var imported = 0
            var failures: [String] = []
            for url in urls {
                do {
                    let book = try await self.importOne(url: url)
                    self.books.insert(book, at: 0)
                    imported += 1
                    self.save()
                } catch {
                    failures.append("\(url.lastPathComponent)（\(error.localizedDescription)）")
                }
            }
            self.isImporting = false
            if failures.isEmpty {
                self.importMessage = "已导入 \(imported) 本漫画"
            } else {
                self.importMessage = "成功 \(imported) 本，失败 \(failures.count) 本：\n" + failures.joined(separator: "\n")
            }
        }
    }

    private func importOne(url: URL) async throws -> Book {
        try await Task.detached(priority: .userInitiated) {
            try LibraryStore.buildBook(from: url)
        }.value
    }

    nonisolated static let imageExtensions: Set<String> = [
        "jpg", "jpeg", "png", "webp", "gif", "bmp", "tif", "tiff", "heic", "heif", "avif"
    ]

    nonisolated static func buildBook(from url: URL) throws -> Book {
        let fm = FileManager.default
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }

        var isDir: ObjCBool = false
        fm.fileExists(atPath: url.path, isDirectory: &isDir)

        if isDir.boolValue {
            return try buildFolderBook(from: url)
        }

        let ext = url.pathExtension.lowercased()
        if ext == "pdf" {
            return try buildPDFBook(from: url, ext: ext)
        }
        if ext == "zip" || ext == "cbz" {
            return try buildArchiveBook(from: url, ext: ext)
        }
        throw ImportError.unsupported
    }

    // MARK: - 图片文件夹

    nonisolated private static func buildFolderBook(from url: URL) throws -> Book {
        let fm = FileManager.default
        let id = UUID()
        let destDir = AppPaths.books.appendingPathComponent(id.uuidString, isDirectory: true)
        try fm.createDirectory(at: destDir, withIntermediateDirectories: true)

        let images = collectImages(in: url)
        guard !images.isEmpty else {
            try? fm.removeItem(at: destDir)
            throw ImportError.noImages
        }

        var firstDest: URL? = nil
        for (index, src) in images.enumerated() {
            let ext = src.pathExtension.lowercased()
            let dst = destDir.appendingPathComponent(String(format: "%05d.%@", index, ext))
            try? fm.copyItem(at: src, to: dst)
            if firstDest == nil { firstDest = dst }
        }

        var coverPath: String? = nil
        if let first = firstDest, let image = UIImage(contentsOfFile: first.path) {
            coverPath = try? saveCover(image: image, bookID: id)
        }

        let title = url.lastPathComponent
        let size = directorySize(destDir)
        return Book(
            id: id,
            title: title,
            kind: .folder,
            relativePath: "Books/\(id.uuidString)",
            pageCount: images.count,
            coverRelativePath: coverPath,
            fileSize: size
        )
    }

    nonisolated private static func collectImages(in folder: URL) -> [URL] {
        let fm = FileManager.default
        var result: [URL] = []
        let keys: [URLResourceKey] = [.isRegularFileKey]
        if let enumerator = fm.enumerator(at: folder, includingPropertiesForKeys: keys, options: [.skipsHiddenFiles]) {
            for case let fileURL as URL in enumerator {
                let name = fileURL.lastPathComponent
                if name.hasPrefix(".") { continue }
                if fileURL.path.contains("__MACOSX") { continue }
                let ext = fileURL.pathExtension.lowercased()
                if imageExtensions.contains(ext) {
                    result.append(fileURL)
                }
            }
        }
        return result.sorted { $0.path.localizedStandardCompare($1.path) == .orderedAscending }
    }

    // MARK: - PDF

    nonisolated private static func buildPDFBook(from url: URL, ext: String) throws -> Book {
        let fm = FileManager.default
        let id = UUID()
        let dst = AppPaths.books.appendingPathComponent("\(id.uuidString).pdf")
        try? fm.removeItem(at: dst)
        try fm.copyItem(at: url, to: dst)

        guard let doc = PDFDocument(url: dst), doc.pageCount > 0 else {
            try? fm.removeItem(at: dst)
            throw ImportError.unreadable
        }

        var coverPath: String? = nil
        if let page = doc.page(at: 0) {
            let thumb = page.thumbnail(of: CGSize(width: 600, height: 900), for: .mediaBox)
            coverPath = try? saveCover(image: thumb, bookID: id)
        }

        let size = fileSize(of: dst)
        let title = url.deletingPathExtension().lastPathComponent
        return Book(
            id: id,
            title: title,
            kind: .pdf,
            relativePath: "Books/\(dst.lastPathComponent)",
            pageCount: doc.pageCount,
            coverRelativePath: coverPath,
            fileSize: size
        )
    }

    // MARK: - CBZ / ZIP

    nonisolated private static func buildArchiveBook(from url: URL, ext: String) throws -> Book {
        let fm = FileManager.default
        let id = UUID()
        let dst = AppPaths.books.appendingPathComponent("\(id.uuidString).\(ext)")
        try? fm.removeItem(at: dst)
        try fm.copyItem(at: url, to: dst)

        guard let archive = try? Archive(url: dst, accessMode: .read) else {
            try? fm.removeItem(at: dst)
            throw ImportError.unreadable
        }

        let paths = sortedImageEntries(in: archive)
        guard let firstPath = paths.first else {
            try? fm.removeItem(at: dst)
            throw ImportError.noImages
        }

        var coverPath: String? = nil
        if let entry = archive[firstPath] {
            let tmp = fm.temporaryDirectory.appendingPathComponent("kiok-cover-\(UUID().uuidString)")
            if (try? archive.extract(entry, to: tmp)) != nil {
                if let image = UIImage(contentsOfFile: tmp.path) {
                    coverPath = try? saveCover(image: image, bookID: id)
                }
            }
            try? fm.removeItem(at: tmp)
        }

        let size = fileSize(of: dst)
        let title = url.deletingPathExtension().lastPathComponent
        return Book(
            id: id,
            title: title,
            kind: .archive,
            relativePath: "Books/\(dst.lastPathComponent)",
            pageCount: paths.count,
            coverRelativePath: coverPath,
            fileSize: size
        )
    }

    nonisolated static func sortedImageEntries(in archive: Archive) -> [String] {
        let paths: [String] = archive.compactMap { entry -> String? in
            guard entry.type == .file else { return nil }
            let p = entry.path
            if p.hasPrefix("__MACOSX/") || p.contains("/__MACOSX/") { return nil }
            let last = (p as NSString).lastPathComponent
            if last.hasPrefix(".") { return nil }
            let e = (p as NSString).pathExtension.lowercased()
            return imageExtensions.contains(e) ? p : nil
        }
        return paths.sorted { $0.localizedStandardCompare($1) == .orderedAscending }
    }

    // MARK: - 封面

    nonisolated private static func saveCover(image: UIImage, bookID: UUID) throws -> String {
        let thumb = image.downscaled(maxDimension: 600)
        guard let data = thumb.jpegData(compressionQuality: 0.82) else {
            throw ImportError.unreadable
        }
        let rel = "Covers/\(bookID.uuidString).jpg"
        try data.write(to: AppPaths.covers.appendingPathComponent("\(bookID.uuidString).jpg"), options: .atomic)
        return rel
    }

    nonisolated private static func fileSize(of url: URL) -> Int64 {
        let attrs = try? FileManager.default.attributesOfItem(atPath: url.path)
        if let number = attrs?[.size] as? NSNumber {
            return number.int64Value
        }
        return 0
    }

    nonisolated private static func directorySize(_ dir: URL) -> Int64 {
        let fm = FileManager.default
        var total: Int64 = 0
        if let enumerator = fm.enumerator(at: dir, includingPropertiesForKeys: [.fileSizeKey]) {
            for case let fileURL as URL in enumerator {
                if let values = try? fileURL.resourceValues(forKeys: [.fileSizeKey]),
                   let size = values.fileSize {
                    total += Int64(size)
                }
            }
        }
        return total
    }

    // MARK: - 进度 / 删除

    func markOpened(bookID: UUID) {
        guard let idx = books.firstIndex(where: { $0.id == bookID }) else { return }
        books[idx].lastReadAt = Date()
        save()
    }

    func updateProgress(bookID: UUID, page: Int) {
        guard let idx = books.firstIndex(where: { $0.id == bookID }) else { return }
        let maxPage = max(books[idx].pageCount - 1, 0)
        let clamped = min(max(page, 0), maxPage)
        var changed = false
        if books[idx].lastPage != clamped {
            books[idx].lastPage = clamped
            changed = true
        }
        if books[idx].lastReadAt == nil {
            books[idx].lastReadAt = Date()
            changed = true
        }
        if changed {
            save()
        }
    }

    func delete(_ book: Book) {
        let fm = FileManager.default
        try? fm.removeItem(at: AppPaths.url(for: book.relativePath))
        if let cover = book.coverRelativePath {
            try? fm.removeItem(at: AppPaths.url(for: cover))
        }
        books.removeAll { $0.id == book.id }
        save()
    }
}