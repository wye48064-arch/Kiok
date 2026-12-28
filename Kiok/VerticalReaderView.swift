import SwiftUI
import UIKit

/// 一次跳页请求（带唯一 token，保证连续跳到同一页也能触发）
struct ReaderJump: Equatable {
    let token = UUID()
    let page: Int
}

// MARK: - 竖向连续滚动

struct VerticalReaderView: View {
    let book: Book
    @Binding var currentPage: Int
    @Binding var jumpRequest: ReaderJump?
    let startPage: Int
    let onTap: () -> Void

    /// 初始定位完成前忽略 onAppear 上报的页码，避免把进度覆盖成第 0 页
    @State private var trackingEnabled = false

    var body: some View {
        GeometryReader { geo in
            ScrollViewReader { proxy in
                ScrollView(.vertical, showsIndicators: false) {
                    LazyVStack(spacing: 0) {
                        ForEach(0..<max(book.pageCount, 1), id: \.self) { index in
                            ReaderPageView(book: book, page: index)
                                .frame(width: geo.size.width)
                                .id(index)
                                .contentShape(Rectangle())
                                .onTapGesture {
                                    onTap()
                                }
                                .onAppear {
                                    if trackingEnabled && currentPage != index {
                                        currentPage = index
                                    }
                                }
                        }
                    }
                    .frame(maxWidth: .infinity)
                }
                .background(Color.black)
                .onAppear {
                    let target = min(max(startPage, 0), max(book.pageCount - 1, 0))
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
                        proxy.scrollTo(target, anchor: .top)
                    }
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                        trackingEnabled = true
                    }
                }
                .onChange(of: jumpRequest) { _, newValue in
                    guard let req = newValue else { return }
                    let target = min(max(req.page, 0), max(book.pageCount - 1, 0))
                    DispatchQueue.main.async {
                        withAnimation(.easeOut(duration: 0.18)) {
                            proxy.scrollTo(target, anchor: .top)
                        }
                    }
                }
            }
        }
        .background(Color.black)
    }
}

// MARK: - 单页（竖向滚动中的一页）

struct ReaderPageView: View {
    let book: Book
    let page: Int

    @State private var image: UIImage?
    @State private var failed: Bool = false

    var body: some View {
        ZStack {
            if let image = image {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFit()
                    .frame(maxWidth: .infinity)
            } else if failed {
                VStack(spacing: 8) {
                    Image(systemName: "exclamationmark.triangle")
                        .font(.title2)
                    Text("第 \(page + 1) 页加载失败")
                        .font(.footnote)
                }
                .foregroundStyle(.white.opacity(0.6))
                .frame(maxWidth: .infinity)
                .frame(height: 420)
            } else {
                ProgressView()
                    .tint(.white.opacity(0.7))
                    .frame(maxWidth: .infinity)
                    .frame(height: 420)
            }
        }
        .frame(maxWidth: .infinity)
        .task(id: page) {
            if image != nil { return }
            failed = false
            let b = book
            let p = page
            let loaded: UIImage? = await Task.detached(priority: .userInitiated) {
                PageLoader.shared.pageImage(for: b, page: p)
            }.value
            guard !Task.isCancelled else { return }
            if let loaded = loaded {
                image = loaded
            } else {
                failed = true
            }
        }
    }
}