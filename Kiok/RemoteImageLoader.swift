import UIKit
import CryptoKit
import SwiftUI

/// 在线图片加载器：内存 NSCache + 磁盘缓存（Caches/RemoteImages）
final class RemoteImageLoader: @unchecked Sendable {
    static let shared = RemoteImageLoader()

    private let cache = NSCache<NSString, UIImage>()
    private let session: URLSession
    private let diskDirectory: URL

    private init() {
        cache.countLimit = 32
        cache.totalCostLimit = 256 * 1024 * 1024
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 20
        config.timeoutIntervalForResource = 50
        config.httpMaximumConnectionsPerHost = 6
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        session = URLSession(configuration: config)
        let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        diskDirectory = caches.appendingPathComponent("RemoteImages", isDirectory: true)
        try? FileManager.default.createDirectory(at: diskDirectory, withIntermediateDirectories: true)
    }

    func cachedImage(for url: URL) -> UIImage? {
        cache.object(forKey: url.absoluteString as NSString)
    }

    func image(for url: URL, referer: String? = nil) async -> UIImage? {
        let key = url.absoluteString as NSString
        if let cached = cache.object(forKey: key) {
            return cached
        }

        let fileURL = diskDirectory.appendingPathComponent(Self.fileName(for: url.absoluteString))
        if let data = try? Data(contentsOf: fileURL), let image = UIImage(data: data) {
            cache.setObject(image, forKey: key, cost: data.count)
            return image
        }

        var request = URLRequest(url: url)
        request.setValue(SourceHTTP.userAgent, forHTTPHeaderField: "User-Agent")
        request.setValue("image/webp,image/apng,image/*,*/*;q=0.8", forHTTPHeaderField: "Accept")
        if let referer = referer, !referer.isEmpty {
            request.setValue(referer, forHTTPHeaderField: "Referer")
        }
        do {
            let (data, response) = try await session.data(for: request)
            guard let http = response as? HTTPURLResponse,
                  (200..<300).contains(http.statusCode),
                  let image = UIImage(data: data) else {
                return nil
            }
            cache.setObject(image, forKey: key, cost: data.count)
            try? data.write(to: fileURL, options: .atomic)
            return image
        } catch {
            return nil
        }
    }

    func prefetch(_ urls: [URL], referer: String? = nil) {
        for url in urls.prefix(2) {
            Task.detached(priority: .utility) {
                _ = await RemoteImageLoader.shared.image(for: url, referer: referer)
            }
        }
    }

    func clearCache() {
        cache.removeAllObjects()
        try? FileManager.default.removeItem(at: diskDirectory)
        try? FileManager.default.createDirectory(at: diskDirectory, withIntermediateDirectories: true)
    }

    private static func fileName(for text: String) -> String {
        let digest = SHA256.hash(data: Data(text.utf8))
        return digest.map { String(format: "%02x", $0) }.joined()
    }
}

/// 远程图片视图（带内存 / 磁盘缓存与加载占位）
struct RemoteImageView: View {
    let urlString: String?
    var referer: String? = nil
    var contentMode: ContentMode = .fill

    @State private var image: UIImage?
    @State private var failed = false

    var body: some View {
        GeometryReader { geo in
            ZStack {
                Color(.tertiarySystemFill)
                if let image = image {
                    Image(uiImage: image)
                        .resizable()
                        .aspectRatio(contentMode: contentMode)
                        .frame(width: geo.size.width, height: geo.size.height)
                        .clipped()
                } else if failed {
                    Image(systemName: "photo")
                        .font(.title3)
                        .foregroundStyle(.tertiary)
                } else {
                    ProgressView()
                        .controlSize(.small)
                }
            }
            .frame(width: geo.size.width, height: geo.size.height)
        }
        .task(id: urlString) {
            await load()
        }
    }

    private func load() async {
        guard let urlString = urlString, let url = URL(string: urlString) else {
            image = nil
            failed = true
            return
        }
        if let cached = RemoteImageLoader.shared.cachedImage(for: url) {
            image = cached
            failed = false
            return
        }
        failed = false
        let loaded = await RemoteImageLoader.shared.image(for: url, referer: referer)
        guard !Task.isCancelled else { return }
        if let loaded = loaded {
            image = loaded
            failed = false
        } else {
            image = nil
            failed = true
        }
    }
}
