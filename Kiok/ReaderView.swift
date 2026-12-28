import SwiftUI

/// 阅读器：黑色全屏画布 + 悬浮 Liquid Glass 控制层
///
/// 控制层只放最重要的元素：关闭、页码、进度滑杆、翻页模式 / 方向切换。
/// 所有可点按区域 ≥ 44 × 44 pt，并落在安全区内，避开灵动岛与主屏幕指示条。
struct ReaderView: View {
    @EnvironmentObject private var library: LibraryStore
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    let bookID: UUID

    @AppStorage("reader.mode") private var storedMode: String = ReaderMode.vertical.rawValue
    @AppStorage("reader.rtl") private var storedRTL: Bool = false
    @AppStorage("reader.keepAwake") private var storedKeepAwake: Bool = true

    @State private var page: Int = 0
    @State private var jumpRequest: ReaderJump?
    @State private var showChrome: Bool = true
    @State private var didSetup: Bool = false
    @State private var sliderValue: Double = 0
    @State private var isScrubbing: Bool = false

    private var book: Book? {
        library.books.first { $0.id == bookID }
    }

    private var isPaged: Bool {
        storedMode == ReaderMode.paged.rawValue
    }

    private var isRTL: Bool {
        storedRTL && isPaged
    }

    private var isCompactHeight: Bool {
        verticalSizeClass == .compact
    }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            if let book = book {
                if didSetup {
                    readerContent(book)
                }
                if showChrome {
                    chromeOverlay(book)
                        .transition(.opacity)
                }
            } else {
                ContentUnavailableView {
                    Label("找不到这本漫画", systemImage: "book.closed")
                } description: {
                    Text("它可能已被删除。")
                }
                .environment(\.colorScheme, .dark)
            }
        }
        .statusBarHidden(true)
        .persistentSystemOverlays(.hidden)
        .onAppear {
            setup()
        }
        .onDisappear {
            UIApplication.shared.isIdleTimerDisabled = false
        }
        .onChange(of: page) { _, newValue in
            guard didSetup else { return }
            library.updateProgress(bookID: bookID, page: newValue)
            if !isScrubbing {
                sliderValue = Double(newValue)
            }
        }
    }

    // MARK: - 生命周期

    private func setup() {
        guard !didSetup, let book = book else { return }
        let start = min(max(book.lastPage, 0), max(book.pageCount - 1, 0))
        page = start
        sliderValue = Double(start)
        if storedKeepAwake {
            UIApplication.shared.isIdleTimerDisabled = true
        }
        library.markOpened(bookID: bookID)
        didSetup = true
    }

    // MARK: - 阅读区域

    @ViewBuilder
    private func readerContent(_ book: Book) -> some View {
        if isPaged {
            PagedReaderView(
                book: book,
                currentPage: $page,
                jumpRequest: $jumpRequest,
                rightToLeft: isRTL,
                onTap: toggleChrome
            )
            .ignoresSafeArea()
        } else {
            VerticalReaderView(
                book: book,
                currentPage: $page,
                jumpRequest: $jumpRequest,
                startPage: page,
                onTap: toggleChrome
            )
            .ignoresSafeArea()
        }
    }

    private func toggleChrome() {
        if reduceMotion {
            showChrome.toggle()
        } else {
            withAnimation(.snappy(duration: 0.22)) {
                showChrome.toggle()
            }
        }
    }

    // MARK: - 悬浮控制层

    private func chromeOverlay(_ book: Book) -> some View {
        VStack(spacing: 0) {
            topControls(book)
                .padding(.horizontal, KiokMetrics.margin)
                .padding(.top, isCompactHeight ? 4 : 8)

            Spacer(minLength: 0)

            bottomControls(book)
                .padding(.horizontal, KiokMetrics.margin)
                .padding(.bottom, isCompactHeight ? 4 : 8)
        }
        // 控制层始终按深色外观渲染，保证叠在白色漫画页上仍可读
        .environment(\.colorScheme, .dark)
    }

    private func topControls(_ book: Book) -> some View {
        HStack(alignment: .center, spacing: 12) {
            Button {
                dismiss()
            } label: {
                Image(systemName: "xmark")
                    .font(.body.weight(.semibold))
                    .foregroundStyle(.primary)
                    .frame(width: KiokMetrics.touchTarget, height: KiokMetrics.touchTarget)
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .kiokGlass(in: Circle(), interactive: true)
            .accessibilityLabel("关闭阅读器")

            Spacer(minLength: 0)

            Text(pageIndicatorText(book))
                .font(.subheadline.weight(.semibold).monospacedDigit())
                .foregroundStyle(.primary)
                .padding(.horizontal, 14)
                .frame(minWidth: KiokMetrics.touchTarget, minHeight: 36)
                .kiokGlass(in: Capsule())
                .accessibilityLabel("第 \(pageIndicatorNumber(book)) 页，共 \(book.pageCount) 页")
        }
    }

    private func bottomControls(_ book: Book) -> some View {
        VStack(spacing: isCompactHeight ? 6 : 12) {
            progressRow(book)

            Divider()

            optionsRow(book)
        }
        .foregroundStyle(.primary)
        .padding(isCompactHeight ? 10 : 14)
        .kiokGlass(in: RoundedRectangle(cornerRadius: KiokMetrics.panelCornerRadius, style: .continuous))
    }

    private func progressRow(_ book: Book) -> some View {
        HStack(spacing: 4) {
            Button {
                step(-1)
            } label: {
                Image(systemName: "chevron.left")
                    .font(.body.weight(.semibold))
                    .frame(width: KiokMetrics.touchTarget, height: KiokMetrics.touchTarget)
                    .contentShape(Rectangle())
            }
            .disabled(page <= 0)
            .opacity(page <= 0 ? 0.4 : 1)
            .accessibilityLabel("上一页")

            Slider(
                value: $sliderValue,
                in: 0...Double(max(book.pageCount - 1, 1)),
                step: 1,
                onEditingChanged: { editing in
                    isScrubbing = editing
                    if !editing {
                        jump(to: Int(sliderValue.rounded()))
                    }
                }
            )
            .accessibilityLabel("阅读进度")
            .accessibilityValue("第 \(pageIndicatorNumber(book)) 页，共 \(book.pageCount) 页")

            Button {
                step(1)
            } label: {
                Image(systemName: "chevron.right")
                    .font(.body.weight(.semibold))
                    .frame(width: KiokMetrics.touchTarget, height: KiokMetrics.touchTarget)
                    .contentShape(Rectangle())
            }
            .disabled(page >= book.pageCount - 1)
            .opacity(page >= book.pageCount - 1 ? 0.4 : 1)
            .accessibilityLabel("下一页")
        }
    }

    private func optionsRow(_ book: Book) -> some View {
        HStack(spacing: 10) {
            Button {
                toggleMode()
            } label: {
                Label(
                    isPaged ? "竖向滚动" : "左右翻页",
                    systemImage: isPaged ? "arrow.up.arrow.down" : "book"
                )
                .font(.footnote.weight(.semibold))
                .padding(.horizontal, 12)
                .frame(minHeight: 36)
                .background(Color.white.opacity(0.14), in: Capsule())
                .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(isPaged ? "切换为竖向连续滚动" : "切换为左右翻页")

            if isPaged {
                Button {
                    storedRTL.toggle()
                } label: {
                    Label(
                        storedRTL ? "从右往左" : "从左往右",
                        systemImage: "arrow.left.arrow.right"
                    )
                    .font(.footnote.weight(.semibold))
                    .padding(.horizontal, 12)
                    .frame(minHeight: 36)
                    .background(
                        storedRTL ? Color.accentColor : Color.white.opacity(0.14),
                        in: Capsule()
                    )
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("阅读方向")
                .accessibilityValue(storedRTL ? "从右往左" : "从左往右")
            }

            Spacer(minLength: 8)

            if !isCompactHeight {
                Text(book.title)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
        }
    }

    private func pageIndicatorNumber(_ book: Book) -> Int {
        min(page + 1, max(book.pageCount, 1))
    }

    private func pageIndicatorText(_ book: Book) -> String {
        "\(pageIndicatorNumber(book)) / \(book.pageCount)"
    }

    // MARK: - 翻页

    private func step(_ delta: Int) {
        jump(to: page + delta)
    }

    private func jump(to target: Int) {
        guard let book = book else { return }
        let clamped = min(max(target, 0), max(book.pageCount - 1, 0))
        jumpRequest = ReaderJump(page: clamped)
        if !isPaged {
            page = clamped
        }
    }

    private func toggleMode() {
        guard let book = book else { return }
        let clamped = min(max(page, 0), max(book.pageCount - 1, 0))
        storedMode = isPaged ? ReaderMode.vertical.rawValue : ReaderMode.paged.rawValue
        // 切换模式后保持当前页
        jumpRequest = ReaderJump(page: clamped)
        sliderValue = Double(clamped)
    }
}