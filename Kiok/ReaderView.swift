import SwiftUI

struct ReaderView: View {
    @EnvironmentObject private var library: LibraryStore
    @Environment(\.dismiss) private var dismiss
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
                Text("漫画不存在或已被删除")
                    .foregroundStyle(.white)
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
        withAnimation(.easeInOut(duration: 0.15)) {
            showChrome.toggle()
        }
    }

    // MARK: - 控制层

    private func chromeOverlay(_ book: Book) -> some View {
        VStack(spacing: 0) {
            topBar(book)
            Spacer(minLength: 0)
            bottomBar(book)
        }
    }

    private func topBar(_ book: Book) -> some View {
        HStack(spacing: 14) {
            Button {
                dismiss()
            } label: {
                Image(systemName: "xmark")
                    .font(.headline.weight(.semibold))
                    .frame(width: 40, height: 40)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel("关闭")

            Text(book.title)
                .font(.subheadline.weight(.semibold))
                .lineLimit(1)

            Spacer(minLength: 6)

            Text("\(min(page + 1, max(book.pageCount, 1))) / \(book.pageCount)")
                .font(.subheadline.monospacedDigit())
                .foregroundStyle(.white.opacity(0.8))
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(
            Color.black.opacity(0.78)
                .ignoresSafeArea(edges: .top)
        )
    }

    private func bottomBar(_ book: Book) -> some View {
        VStack(spacing: 8) {
            HStack(spacing: 8) {
                Button {
                    step(-1)
                } label: {
                    Image(systemName: "chevron.left")
                        .font(.headline.weight(.semibold))
                        .frame(width: 40, height: 40)
                        .contentShape(Rectangle())
                }
                .disabled(page <= 0)
                .opacity(page <= 0 ? 0.35 : 1)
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
                .tint(.white)

                Button {
                    step(1)
                } label: {
                    Image(systemName: "chevron.right")
                        .font(.headline.weight(.semibold))
                        .frame(width: 40, height: 40)
                        .contentShape(Rectangle())
                }
                .disabled(page >= book.pageCount - 1)
                .opacity(page >= book.pageCount - 1 ? 0.35 : 1)
                .accessibilityLabel("下一页")
            }

            HStack(spacing: 10) {
                Button {
                    toggleMode()
                } label: {
                    Label(
                        isPaged ? "改为竖向滚动" : "改为左右翻页",
                        systemImage: isPaged ? "arrow.up.arrow.down" : "book"
                    )
                    .font(.footnote.weight(.medium))
                    .padding(.horizontal, 12)
                    .padding(.vertical, 7)
                    .background(Color.white.opacity(0.14), in: Capsule())
                }

                if isPaged {
                    Button {
                        storedRTL.toggle()
                    } label: {
                        Label(
                            storedRTL ? "从右往左：开" : "从右往左：关",
                            systemImage: "arrow.left.arrow.right"
                        )
                        .font(.footnote.weight(.medium))
                        .padding(.horizontal, 12)
                        .padding(.vertical, 7)
                        .background(
                            storedRTL ? Color.accentColor.opacity(0.85) : Color.white.opacity(0.14),
                            in: Capsule()
                        )
                    }
                }

                Spacer()
            }
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 12)
        .padding(.top, 10)
        .padding(.bottom, 8)
        .background(
            Color.black.opacity(0.78)
                .ignoresSafeArea(edges: .bottom)
        )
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