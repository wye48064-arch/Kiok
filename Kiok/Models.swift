import Foundation
import UIKit

/// App 的本地文件位置（位于 Documents/KiokLibrary，可通过「文件」App 访问）
enum AppPaths {
    static let documents: URL = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
    static let root: URL = documents.appendingPathComponent("KiokLibrary", isDirectory: true)
    static let books: URL = root.appendingPathComponent("Books", isDirectory: true)
    static let covers: URL = root.appendingPathComponent("Covers", isDirectory: true)
    static let metadata: URL = root.appendingPathComponent("library.json")

    static func url(for relativePath: String) -> URL {
        root.appendingPathComponent(relativePath)
    }
}

enum BookKind: String, Codable {
    case archive   // CBZ / ZIP
    case pdf       // PDF
    case folder    // 图片文件夹
}

struct Book: Codable, Identifiable, Hashable {
    var id: UUID = UUID()
    var title: String
    var kind: BookKind
    /// 相对于 AppPaths.root 的路径，例如 "Books/xxx.cbz"
    var relativePath: String
    var pageCount: Int
    /// 上次读到的页码（从 0 开始）
    var lastPage: Int = 0
    var addedAt: Date = Date()
    var lastReadAt: Date? = nil
    /// 封面的相对路径，例如 "Covers/xxx.jpg"
    var coverRelativePath: String? = nil
    var fileSize: Int64 = 0

    var progress: Double {
        guard pageCount > 0 else { return 0 }
        return Double(min(lastPage + 1, pageCount)) / Double(pageCount)
    }

    var isStarted: Bool { lastReadAt != nil }

    var isFinished: Bool { pageCount > 0 && lastPage >= pageCount - 1 }

    var percentText: String {
        guard pageCount > 0 else { return "0%" }
        let p = Int((progress * 100).rounded())
        return "\(p)%"
    }
}

enum ReaderMode: String {
    case vertical
    case paged
}

enum ImportError: LocalizedError {
    case unsupported
    case noImages
    case unreadable

    var errorDescription: String? {
        switch self {
        case .unsupported:
            return "不支持的文件类型（第一版支持 CBZ、ZIP、PDF 和图片文件夹）"
        case .noImages:
            return "里面没有找到图片"
        case .unreadable:
            return "文件无法读取或已损坏"
        }
    }
}

extension UIImage {
    /// 等比缩小到最长边不超过 maxDimension
    func downscaled(maxDimension: CGFloat) -> UIImage {
        let maxSide = max(size.width, size.height)
        guard maxSide > maxDimension, maxSide > 0 else { return self }
        let scale = maxDimension / maxSide
        let newSize = CGSize(width: size.width * scale, height: size.height * scale)
        let format = UIGraphicsImageRendererFormat.default()
        format.scale = 1
        let renderer = UIGraphicsImageRenderer(size: newSize, format: format)
        return renderer.image { _ in
            draw(in: CGRect(origin: .zero, size: newSize))
        }
    }
}