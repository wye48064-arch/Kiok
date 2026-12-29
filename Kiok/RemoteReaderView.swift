import SwiftUI
import UIKit

// MARK: - 在线竖向连续滚动

struct RemoteVerticalReaderView: View {
    let pages: [URL]
    let referer: String?
    @Binding var currentPage: Int
    @Binding var jumpRequest: ReaderJump?
    let startPage: Int
    let onTap: () -> Void

    @State private var trackingEnabled = false

    var body: some View {
        GeometryReader { geo in
            ScrollViewReader { proxy in
                ScrollView(.vertical, showsIndicators: false) {
                    LazyVStack(spacing: 0) {
                        ForEach(Array(pages.enumerated()), id: \.offset) { index, url in
                            RemotePageView(url: url, referer: referer, pageIndex: index)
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
                    let target = min(max(startPage, 0), max(pages.count - 1, 0))
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
                        proxy.scrollTo(target, anchor: .top)
                    }
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                        trackingEnabled = true
                    }
                }
                .onChange(of: jumpRequest) { _, newValue in
                    guard let request = newValue else { return }
                    let target = min(max(request.page, 0), max(pages.count - 1, 0))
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

struct RemotePageView: View {
    let url: URL
    let referer: String?
    let pageIndex: Int

    @State private var image: UIImage?
    @State private var failed = false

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
                    Text("第 \(pageIndex + 1) 页加载失败")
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
        .task(id: url) {
            if image != nil { return }
            failed = false
            let loaded = await RemoteImageLoader.shared.image(for: url, referer: referer)
            guard !Task.isCancelled else { return }
            if let loaded = loaded {
                image = loaded
            } else {
                failed = true
            }
        }
    }
}

// MARK: - 在线左右翻页（UIPageViewController）

struct RemotePagedReaderView: UIViewControllerRepresentable {
    let pages: [URL]
    let referer: String?
    @Binding var currentPage: Int
    @Binding var jumpRequest: ReaderJump?
    let rightToLeft: Bool
    let onTap: () -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }

    func makeUIViewController(context: Context) -> UIPageViewController {
        let vc = UIPageViewController(
            transitionStyle: .scroll,
            navigationOrientation: .horizontal,
            options: nil
        )
        context.coordinator.pageController = vc
        context.coordinator.rtl = rightToLeft
        vc.dataSource = context.coordinator
        vc.delegate = context.coordinator
        let start = min(max(currentPage, 0), max(pages.count - 1, 0))
        context.coordinator.currentIndex = start
        vc.setViewControllers(
            [context.coordinator.makeController(index: start)],
            direction: .forward,
            animated: false,
            completion: nil
        )
        return vc
    }

    func updateUIViewController(_ vc: UIPageViewController, context: Context) {
        context.coordinator.parent = self
        context.coordinator.handleUpdate()
    }

    final class Coordinator: NSObject, UIPageViewControllerDataSource, UIPageViewControllerDelegate {
        var parent: RemotePagedReaderView
        weak var pageController: UIPageViewController?
        var currentIndex: Int = 0
        var rtl: Bool = false
        private var lastHandledJump: UUID?

        init(_ parent: RemotePagedReaderView) {
            self.parent = parent
        }

        private var maxIndex: Int {
            max(parent.pages.count - 1, 0)
        }

        func makeController(index: Int) -> RemoteZoomPageController {
            RemoteZoomPageController(
                pages: parent.pages,
                referer: parent.referer,
                pageIndex: index,
                onTap: parent.onTap
            )
        }

        private func direction(goingForward: Bool) -> UIPageViewController.NavigationDirection {
            if rtl {
                return goingForward ? .reverse : .forward
            }
            return goingForward ? .forward : .reverse
        }

        private func go(to index: Int, animated: Bool) {
            guard let vc = pageController else { return }
            let target = min(max(index, 0), maxIndex)
            let goingForward = target >= currentIndex
            currentIndex = target
            vc.setViewControllers([makeController(index: target)], direction: direction(goingForward: goingForward), animated: animated, completion: nil)
        }

        func handleUpdate() {
            guard let vc = pageController else { return }

            if rtl != parent.rightToLeft {
                rtl = parent.rightToLeft
                let shown = (vc.viewControllers?.first as? RemoteZoomPageController)?.pageIndex ?? currentIndex
                currentIndex = shown
                vc.setViewControllers([makeController(index: shown)], direction: .forward, animated: false, completion: nil)
            }

            if let request = parent.jumpRequest, request.token != lastHandledJump {
                lastHandledJump = request.token
                let target = min(max(request.page, 0), maxIndex)
                let shown = (vc.viewControllers?.first as? RemoteZoomPageController)?.pageIndex
                if shown != target {
                    go(to: target, animated: true)
                } else {
                    currentIndex = target
                }
            }
        }

        // MARK: UIPageViewControllerDataSource

        func pageViewController(_ pageViewController: UIPageViewController, viewControllerBefore viewController: UIViewController) -> UIViewController? {
            guard let current = viewController as? RemoteZoomPageController else { return nil }
            let candidate = rtl ? current.pageIndex + 1 : current.pageIndex - 1
            guard candidate >= 0, candidate <= maxIndex else { return nil }
            return makeController(index: candidate)
        }

        func pageViewController(_ pageViewController: UIPageViewController, viewControllerAfter viewController: UIViewController) -> UIViewController? {
            guard let current = viewController as? RemoteZoomPageController else { return nil }
            let candidate = rtl ? current.pageIndex - 1 : current.pageIndex + 1
            guard candidate >= 0, candidate <= maxIndex else { return nil }
            return makeController(index: candidate)
        }

        // MARK: UIPageViewControllerDelegate

        func pageViewController(_ pageViewController: UIPageViewController, didFinishAnimating finished: Bool, previousViewControllers: [UIViewController], transitionCompleted completed: Bool) {
            guard completed,
                  let current = pageViewController.viewControllers?.first as? RemoteZoomPageController else { return }
            currentIndex = current.pageIndex
            if parent.currentPage != currentIndex {
                parent.currentPage = currentIndex
            }
        }
    }
}

// MARK: - 在线单页控制器（双击 / 双指缩放）

final class RemoteZoomPageController: UIViewController, UIScrollViewDelegate {
    let pages: [URL]
    let referer: String?
    let pageIndex: Int
    private let onTap: () -> Void

    private let scrollView = UIScrollView()
    private let imageView = UIImageView()
    private let spinner = UIActivityIndicatorView(style: .large)
    private let errorLabel = UILabel()
    private var lastContainerSize: CGSize = .zero

    init(pages: [URL], referer: String?, pageIndex: Int, onTap: @escaping () -> Void) {
        self.pages = pages
        self.referer = referer
        self.pageIndex = pageIndex
        self.onTap = onTap
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .black

        scrollView.frame = view.bounds
        scrollView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        scrollView.backgroundColor = .black
        scrollView.delegate = self
        scrollView.minimumZoomScale = 1
        scrollView.maximumZoomScale = 4
        scrollView.showsHorizontalScrollIndicator = false
        scrollView.showsVerticalScrollIndicator = false
        scrollView.bouncesZoom = true
        scrollView.contentInsetAdjustmentBehavior = .never
        view.addSubview(scrollView)

        imageView.contentMode = .scaleAspectFit
        imageView.clipsToBounds = true
        scrollView.addSubview(imageView)

        spinner.color = .white
        spinner.hidesWhenStopped = true
        spinner.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(spinner)

        errorLabel.textColor = .white
        errorLabel.font = .preferredFont(forTextStyle: .subheadline)
        errorLabel.textAlignment = .center
        errorLabel.numberOfLines = 0
        errorLabel.isHidden = true
        errorLabel.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(errorLabel)

        NSLayoutConstraint.activate([
            spinner.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            spinner.centerYAnchor.constraint(equalTo: view.centerYAnchor),
            errorLabel.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            errorLabel.centerYAnchor.constraint(equalTo: view.centerYAnchor),
            errorLabel.leadingAnchor.constraint(greaterThanOrEqualTo: view.leadingAnchor, constant: 24),
            errorLabel.trailingAnchor.constraint(lessThanOrEqualTo: view.trailingAnchor, constant: -24)
        ])

        let single = UITapGestureRecognizer(target: self, action: #selector(handleSingleTap))
        single.numberOfTapsRequired = 1
        let double = UITapGestureRecognizer(target: self, action: #selector(handleDoubleTap(_:)))
        double.numberOfTapsRequired = 2
        single.require(toFail: double)
        scrollView.addGestureRecognizer(single)
        scrollView.addGestureRecognizer(double)

        loadImage()
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        scrollView.frame = view.bounds
        let size = view.bounds.size
        guard size.width > 0, size.height > 0 else { return }
        if size != lastContainerSize {
            lastContainerSize = size
            if imageView.image != nil {
                scrollView.setZoomScale(1, animated: false)
                layoutImage()
            }
        }
    }

    private func loadImage() {
        guard pageIndex >= 0, pageIndex < pages.count, imageView.image == nil else { return }
        let url = pages[pageIndex]
        let referer = self.referer
        spinner.startAnimating()
        Task { @MainActor [weak self] in
            let image = await RemoteImageLoader.shared.image(for: url, referer: referer)
            guard let self = self else { return }
            self.spinner.stopAnimating()
            if let image = image {
                self.errorLabel.isHidden = true
                self.imageView.image = image
                self.layoutImage()
            } else {
                self.errorLabel.text = "无法加载第 \(self.pageIndex + 1) 页"
                self.errorLabel.isHidden = false
            }
        }
    }

    private func layoutImage() {
        guard let image = imageView.image else { return }
        let size = view.bounds.size
        guard size.width > 0, size.height > 0 else { return }
        let iw = max(image.size.width, 1)
        let ih = max(image.size.height, 1)
        let scale = min(size.width / iw, size.height / ih)
        let fitted = CGSize(width: max(floor(iw * scale), 1), height: max(floor(ih * scale), 1))

        scrollView.zoomScale = 1
        imageView.frame = CGRect(origin: .zero, size: fitted)
        scrollView.contentSize = fitted
        scrollView.minimumZoomScale = 1
        scrollView.maximumZoomScale = 4
        centerImage()
    }

    private func centerImage() {
        let boundsSize = scrollView.bounds.size
        var frame = imageView.frame
        if frame.size.width < boundsSize.width {
            frame.origin.x = (boundsSize.width - frame.size.width) / 2
        } else {
            frame.origin.x = 0
        }
        if frame.size.height < boundsSize.height {
            frame.origin.y = (boundsSize.height - frame.size.height) / 2
        } else {
            frame.origin.y = 0
        }
        imageView.frame = frame
    }

    func viewForZooming(in scrollView: UIScrollView) -> UIView? {
        imageView
    }

    func scrollViewDidZoom(_ scrollView: UIScrollView) {
        centerImage()
    }

    @objc private func handleSingleTap() {
        onTap()
    }

    @objc private func handleDoubleTap(_ gesture: UITapGestureRecognizer) {
        if scrollView.zoomScale > 1.01 {
            scrollView.setZoomScale(1, animated: true)
            return
        }
        let targetScale: CGFloat = 2.5
        let size = scrollView.bounds.size
        guard size.width > 0, size.height > 0 else { return }
        let point = gesture.location(in: imageView)
        let w = size.width / targetScale
        let h = size.height / targetScale
        let rect = CGRect(x: point.x - w / 2, y: point.y - h / 2, width: w, height: h)
        scrollView.zoom(to: rect, animated: true)
    }
}
