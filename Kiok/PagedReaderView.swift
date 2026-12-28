import SwiftUI
import UIKit

// MARK: - 左右翻页（UIPageViewController）

struct PagedReaderView: UIViewControllerRepresentable {
    let book: Book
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
        let start = min(max(currentPage, 0), max(book.pageCount - 1, 0))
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
        var parent: PagedReaderView
        weak var pageController: UIPageViewController?
        var currentIndex: Int = 0
        var rtl: Bool = false
        private var lastHandledJump: UUID?

        init(_ parent: PagedReaderView) {
            self.parent = parent
        }

        private var maxIndex: Int {
            max(parent.book.pageCount - 1, 0)
        }

        func makeController(index: Int) -> ZoomPageController {
            let vc = ZoomPageController()
            vc.book = parent.book
            vc.pageIndex = index
            vc.onSingleTap = parent.onTap
            return vc
        }

        /// 根据阅读方向返回物理翻页动画方向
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
            let controller = makeController(index: target)
            vc.setViewControllers([controller], direction: direction(goingForward: goingForward), animated: animated, completion: nil)
        }

        /// SwiftUI 状态变化（跳页请求 / RTL 切换）时同步到 UIPageViewController
        func handleUpdate() {
            guard let vc = pageController else { return }

            if rtl != parent.rightToLeft {
                rtl = parent.rightToLeft
                let shown = (vc.viewControllers?.first as? ZoomPageController)?.pageIndex ?? currentIndex
                currentIndex = shown
                vc.setViewControllers([makeController(index: shown)], direction: .forward, animated: false, completion: nil)
            }

            if let req = parent.jumpRequest, req.token != lastHandledJump {
                lastHandledJump = req.token
                let target = min(max(req.page, 0), maxIndex)
                let shown = (vc.viewControllers?.first as? ZoomPageController)?.pageIndex
                if shown != target {
                    go(to: target, animated: true)
                } else {
                    currentIndex = target
                }
            }
        }

        // MARK: UIPageViewControllerDataSource

        func pageViewController(_ pageViewController: UIPageViewController, viewControllerBefore viewController: UIViewController) -> UIViewController? {
            guard let current = viewController as? ZoomPageController else { return nil }
            // 从右往左阅读时，「下一页（index + 1）」在物理左侧
            let candidate = rtl ? current.pageIndex + 1 : current.pageIndex - 1
            guard candidate >= 0, candidate <= maxIndex else { return nil }
            return makeController(index: candidate)
        }

        func pageViewController(_ pageViewController: UIPageViewController, viewControllerAfter viewController: UIViewController) -> UIViewController? {
            guard let current = viewController as? ZoomPageController else { return nil }
            let candidate = rtl ? current.pageIndex - 1 : current.pageIndex + 1
            guard candidate >= 0, candidate <= maxIndex else { return nil }
            return makeController(index: candidate)
        }

        // MARK: UIPageViewControllerDelegate

        func pageViewController(_ pageViewController: UIPageViewController, didFinishAnimating finished: Bool, previousViewControllers: [UIViewController], transitionCompleted completed: Bool) {
            guard completed,
                  let current = pageViewController.viewControllers?.first as? ZoomPageController else { return }
            currentIndex = current.pageIndex
            if parent.currentPage != currentIndex {
                parent.currentPage = currentIndex
            }
        }
    }
}

// MARK: - 单页控制器（支持双击 / 双指缩放）

final class ZoomPageController: UIViewController, UIScrollViewDelegate {
    var book: Book?
    var pageIndex: Int = 0
    var onSingleTap: (() -> Void)?

    private let scrollView = UIScrollView()
    private let imageView = UIImageView()
    private let spinner = UIActivityIndicatorView(style: .large)
    private let errorLabel = UILabel()
    private var loadToken = UUID()
    private var lastContainerSize: CGSize = .zero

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

    // MARK: 加载

    private func loadImage() {
        guard let book = book, imageView.image == nil else { return }
        let token = UUID()
        loadToken = token
        spinner.startAnimating()
        let index = pageIndex
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let image = PageLoader.shared.pageImage(for: book, page: index)
            DispatchQueue.main.async {
                guard let self = self, self.loadToken == token else { return }
                self.spinner.stopAnimating()
                if let image = image {
                    self.errorLabel.isHidden = true
                    self.imageView.image = image
                    self.layoutImage()
                } else {
                    self.errorLabel.text = "无法加载第 \(index + 1) 页"
                    self.errorLabel.isHidden = false
                }
            }
        }
    }

    // MARK: 布局 / 缩放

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

    // MARK: 手势

    @objc private func handleSingleTap() {
        onSingleTap?()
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