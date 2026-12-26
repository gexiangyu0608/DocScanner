import SwiftUI

/// 首次打开时的功能引导
struct OnboardingView: View {
    /// 启动页消失后才开始播放示意动画
    let isVisible: Bool
    let onFinish: () -> Void

    private enum Step: Int, CaseIterable, Identifiable {
        case crop, enhance, export

        var id: Int { rawValue }

        var title: String {
            switch self {
            case .crop: "自动切边"
            case .enhance: "智能增强"
            case .export: "签名与导出"
            }
        }

        var message: String {
            switch self {
            case .crop: "拍照或从相册导入后，自动找到纸张边缘并拉正。不准时，拖动四角就能调整。"
            case .enhance: "去掉阴影和发黄，让字迹更清楚。也可以换成黑白或灰度。"
            case .export: "在页面上加签名和文字，然后导出 PDF，或直接存进相册。"
            }
        }
    }

    @State private var step: Step = .crop

    private var isLastStep: Bool { step == Step.allCases.last }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Spacer()
                Button("跳过", action: onFinish)
                    .padding(.horizontal, 20)
                    .frame(minHeight: 44)
                    .opacity(isLastStep ? 0 : 1)
                    .disabled(isLastStep)
                    .accessibilityHidden(isLastStep)
            }

            TabView(selection: $step) {
                ForEach(Step.allCases) { item in
                    OnboardingPage(title: item.title, message: item.message) {
                        illustration(for: item)
                    }
                    .tag(item)
                }
            }
            .tabViewStyle(.page(indexDisplayMode: .never))

            VStack(spacing: 20) {
                pageIndicator
                Button(action: advance) {
                    Text(isLastStep ? "开始使用" : "下一步")
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 8)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .frame(maxWidth: 420)
            }
            .padding(.horizontal, 24)
            .padding(.vertical, 16)
        }
        .background(Color(.systemBackground).ignoresSafeArea())
    }

    private var pageIndicator: some View {
        HStack(spacing: 8) {
            ForEach(Step.allCases) { item in
                Capsule()
                    .fill(item == step ? Color.accentColor : Color(.systemGray4))
                    .frame(width: item == step ? 22 : 8, height: 8)
            }
        }
        .animation(.easeOut(duration: 0.2), value: step)
        .accessibilityElement()
        .accessibilityLabel("第 \(step.rawValue + 1) 页，共 \(Step.allCases.count) 页")
    }

    @ViewBuilder
    private func illustration(for item: Step) -> some View {
        let isActive = isVisible && step == item
        switch item {
        case .crop: CropIllustration(isActive: isActive)
        case .enhance: EnhanceIllustration(isActive: isActive)
        case .export: ExportIllustration(isActive: isActive)
        }
    }

    private func advance() {
        if let next = Step(rawValue: step.rawValue + 1) {
            withAnimation { step = next }
        } else {
            onFinish()
        }
    }
}

/// 竖屏上图下文，横屏左图右文；字号很大时可以滚动
private struct OnboardingPage<Illustration: View>: View {
    let title: String
    let message: String
    @ViewBuilder let illustration: Illustration
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        GeometryReader { proxy in
            let isWide = proxy.size.width > proxy.size.height
            let layout = isWide
                ? AnyLayout(HStackLayout(spacing: 32))
                : AnyLayout(VStackLayout(spacing: 32))
            ScrollView {
                layout {
                    illustration
                        .frame(width: 180, height: 250)
                        .scaleEffect(artScale(in: proxy.size, isWide: isWide))
                        .frame(maxWidth: .infinity)
                        .frame(height: artHeight(in: proxy.size, isWide: isWide))
                        .background(
                            Color.accentColor.opacity(colorScheme == .dark ? 0.28 : 0.12),
                            in: RoundedRectangle(cornerRadius: 28)
                        )
                        .clipShape(RoundedRectangle(cornerRadius: 28))
                        .accessibilityHidden(true)

                    VStack(alignment: .leading, spacing: 12) {
                        Text(title)
                            .font(.largeTitle.bold())
                            .accessibilityAddTraits(.isHeader)
                        Text(message)
                            .font(.body)
                            .foregroundStyle(.secondary)
                            .lineSpacing(4)
                    }
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(maxWidth: isWide ? 900 : 560)
                .padding(.horizontal, 24)
                .frame(maxWidth: .infinity, minHeight: proxy.size.height)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
    }

    private func artHeight(in size: CGSize, isWide: Bool) -> CGFloat {
        isWide ? max(size.height - 16, 120) : min(size.height * 0.6, 520)
    }

    private func artScale(in size: CGSize, isWide: Bool) -> CGFloat {
        artHeight(in: size, isWide: isWide) / 340
    }
}

// MARK: - 示意图（均按 180×250 绘制）

/// 倾斜的纸张被识别四角后拉正
private struct CropIllustration: View {
    let isActive: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isStraight = false

    var body: some View {
        PaperArt()
            .overlay {
                Rectangle().stroke(Color.accentColor, lineWidth: 3)
            }
            .overlay {
                GeometryReader { proxy in
                    ForEach(0..<4, id: \.self) { index in
                        Circle()
                            .fill(.white)
                            .stroke(Color.accentColor, lineWidth: 3)
                            .frame(width: 20, height: 20)
                            .position(
                                x: index % 2 == 0 ? 0 : proxy.size.width,
                                y: index < 2 ? 0 : proxy.size.height
                            )
                    }
                }
            }
            .rotation3DEffect(.degrees(isStraight ? 0 : 32), axis: (x: 1, y: 0.25, z: 0), perspective: 0.7)
            .rotationEffect(.degrees(isStraight ? 0 : -11))
            .task(id: isActive) {
                await play(isActive: isActive, reduceMotion: reduceMotion, delay: 0.7) { isStraight = $0 }
            }
    }
}

/// 左半是发黄有阴影的原图，右半是增强后的效果
private struct EnhanceIllustration: View {
    let isActive: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isEnhanced = false

    var body: some View {
        let split: CGFloat = isEnhanced ? 90 : 180
        ZStack(alignment: .leading) {
            PaperArt()
            PaperArt(paper: Color(red: 0.80, green: 0.77, blue: 0.69), inkOpacity: 0.45)
                .overlay {
                    LinearGradient(
                        colors: [.black.opacity(0.34), .black.opacity(0.04)],
                        startPoint: .bottomLeading, endPoint: .topTrailing
                    )
                    .clipShape(RoundedRectangle(cornerRadius: 9))
                }
                .mask(alignment: .leading) { Rectangle().frame(width: split) }
            Capsule()
                .fill(Color.accentColor)
                .frame(width: 4, height: 274)
                .offset(x: split - 2)
        }
        .frame(width: 180, height: 250)
        .task(id: isActive) {
            await play(isActive: isActive, reduceMotion: reduceMotion, delay: 0.4) { isEnhanced = $0 }
        }
    }
}

/// 签好名的页面，输出为 PDF 或相册图片
private struct ExportIllustration: View {
    let isActive: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isExported = false

    var body: some View {
        PaperArt()
            .overlay(alignment: .bottomTrailing) {
                SignatureScribble()
                    .trim(from: 0, to: isExported ? 1 : 0)
                    .stroke(Color.accentColor, style: StrokeStyle(lineWidth: 3.5, lineCap: .round, lineJoin: .round))
                    .frame(width: 60, height: 30)
                    .padding(.trailing, 22)
                    .padding(.bottom, 56)
            }
            .overlay(alignment: .bottom) {
                HStack(spacing: 14) {
                    tile("PDF", icon: "doc.richtext.fill")
                    tile("相册", icon: "photo.fill")
                }
                .fixedSize()
                .offset(y: isExported ? 26 : 60)
                .opacity(isExported ? 1 : 0)
            }
            .task(id: isActive) {
                await play(isActive: isActive, reduceMotion: reduceMotion, delay: 0.4) { isExported = $0 }
            }
    }

    private func tile(_ title: String, icon: String) -> some View {
        HStack(spacing: 7) {
            Image(systemName: icon)
            Text(title)
        }
        .font(.system(size: 17, weight: .semibold))
        .foregroundStyle(.white)
        .frame(width: 104, height: 52)
        .background(Color.accentColor, in: RoundedRectangle(cornerRadius: 14))
        .overlay { RoundedRectangle(cornerRadius: 14).stroke(.white, lineWidth: 3) }
    }
}

private struct SignatureScribble: Shape {
    func path(in rect: CGRect) -> Path {
        func point(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
            CGPoint(x: rect.minX + rect.width * x, y: rect.minY + rect.height * y)
        }
        var path = Path()
        path.move(to: point(0, 0.75))
        path.addCurve(to: point(0.30, 0.55), control1: point(0.12, -0.35), control2: point(0.30, -0.10))
        path.addCurve(to: point(0.48, 0.50), control1: point(0.28, 1.20), control2: point(0.40, 0.95))
        path.addCurve(to: point(0.68, 0.55), control1: point(0.56, 0.10), control2: point(0.62, 0.95))
        path.addCurve(to: point(1.0, 0.40), control1: point(0.76, 0.10), control2: point(0.84, 0.85))
        return path
    }
}

/// 翻到该页时播放一次动画，离开后复位；开启“减弱动态效果”时直接显示结果
@MainActor
private func play(
    isActive: Bool, reduceMotion: Bool, delay: Double, update: (Bool) -> Void
) async {
    if reduceMotion {
        update(true)
        return
    }
    guard isActive else {
        update(false)
        return
    }
    try? await Task.sleep(for: .seconds(delay))
    guard !Task.isCancelled else { return }
    withAnimation(.easeInOut(duration: 0.8)) { update(true) }
}

#Preview {
    OnboardingView(isVisible: true) {}
}
