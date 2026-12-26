import SwiftUI

/// 裁剪界面：自动识别纸张四角，可拖动微调，完成后由渲染管线拉正
struct PageCropView: View {
    @Environment(\.dismiss) private var dismiss

    /// 未旋转、未裁剪的原图
    let image: UIImage
    /// 页面当前的顺时针旋转次数，裁剪界面按同样方向显示
    let quarterTurns: Int
    let initialCrop: PageQuad?
    /// 返回 nil 表示使用整张图片
    let onDone: (PageQuad?) -> Void

    @State private var quad = PageQuad.full
    @State private var preview: UIImage?
    @State private var isDetecting = false
    @State private var hint = "拖动四角，对齐纸张边缘"
    @State private var activeCorner: Int?
    @State private var dragStart: CGPoint?

    private static let cornerNames = ["左上角", "右上角", "右下角", "左下角"]
    private static let canvasSpace = "cropCanvas"

    var body: some View {
        NavigationStack {
            VStack(spacing: 14) {
                GeometryReader { geo in
                    ZStack {
                        if let preview {
                            canvas(preview, size: fittedSize(for: preview.size, in: geo.size))
                        } else {
                            ProgressView().tint(.white)
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                .padding(28)

                Text(hint)
                    .font(.footnote)
                    .foregroundStyle(.white.opacity(0.8))

                HStack(spacing: 12) {
                    Button {
                        Task { await detectEdges() }
                    } label: {
                        Label("自动识别", systemImage: "viewfinder")
                            .frame(maxWidth: .infinity)
                    }
                    .disabled(isDetecting)

                    Button {
                        quad = .full
                        hint = "已选择整张图片"
                    } label: {
                        Label("整张图片", systemImage: "rectangle.dashed")
                            .frame(maxWidth: .infinity)
                    }
                }
                .buttonStyle(.bordered)
                .controlSize(.large)
                .tint(.white)
                .padding(.horizontal)
                .padding(.bottom, 12)
            }
            .background(Color.black.ignoresSafeArea())
            .navigationTitle("裁剪")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarColorScheme(.dark, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") {
                        onDone(quad == .full ? nil : quad)
                        dismiss()
                    }
                    .disabled(preview == nil || isDetecting)
                }
            }
        }
        .preferredColorScheme(.dark)
        .task {
            if let initialCrop { quad = initialCrop }
            preview = await Self.makePreview(image, quarterTurns: quarterTurns)
            if initialCrop == nil { await detectEdges() }
        }
    }

    // MARK: - 画布

    private func canvas(_ preview: UIImage, size: CGSize) -> some View {
        let points = quad.corners.map { corner -> CGPoint in
            let p = corner.rotatedClockwise(quarterTurns: quarterTurns)
            return CGPoint(x: p.x * size.width, y: p.y * size.height)
        }
        let outline = Path { path in
            path.addLines(points)
            path.closeSubpath()
        }

        return ZStack {
            Image(uiImage: preview)
                .resizable()

            // 压暗选区之外的部分
            Path { path in
                path.addRect(CGRect(origin: .zero, size: size))
                path.addPath(outline)
            }
            .fill(Color.black.opacity(0.5), style: FillStyle(eoFill: true))

            outline.stroke(Color.accentColor, lineWidth: 2)

            ForEach(0..<4, id: \.self) { index in
                cornerHandle(index, at: points[index], canvasSize: size)
            }

            if let activeCorner {
                loupe(preview, at: points[activeCorner], canvasSize: size)
            }
        }
        .frame(width: size.width, height: size.height)
        .coordinateSpace(name: Self.canvasSpace)
    }

    private func cornerHandle(_ index: Int, at point: CGPoint, canvasSize: CGSize) -> some View {
        Circle()
            .fill(Color.white.opacity(activeCorner == index ? 0.25 : 0.9))
            .overlay(Circle().stroke(Color.accentColor, lineWidth: 3))
            .frame(width: 24, height: 24)
            .frame(width: 52, height: 52) // 放大可触摸范围
            .contentShape(Circle())
            .accessibilityElement()
            .accessibilityLabel(Self.cornerNames[(index + quarterTurns) % 4])
            .position(point)
            .gesture(
                DragGesture(minimumDistance: 0, coordinateSpace: .named(Self.canvasSpace))
                    .onChanged { value in
                        // 同一时间只处理一个角，避免多指互相干扰
                        guard activeCorner == nil || activeCorner == index else { return }
                        if dragStart == nil {
                            dragStart = point
                            activeCorner = index
                        }
                        guard let dragStart, canvasSize.width > 0, canvasSize.height > 0 else { return }
                        let target = CGPoint(
                            x: (dragStart.x + value.translation.width) / canvasSize.width,
                            y: (dragStart.y + value.translation.height) / canvasSize.height
                        )
                        .clampedToUnit
                        .rotatedClockwise(quarterTurns: -quarterTurns)
                        if let moved = quad.movingCorner(index, to: target) {
                            quad = moved
                        }
                    }
                    .onEnded { _ in
                        guard activeCorner == index else { return }
                        dragStart = nil
                        activeCorner = nil
                    }
            )
    }

    /// 拖动时的放大镜，避免手指挡住纸角
    private func loupe(_ preview: UIImage, at point: CGPoint, canvasSize: CGSize) -> some View {
        let diameter: CGFloat = 116
        let zoom: CGFloat = 3
        let onLeft = point.x > canvasSize.width / 2
        return Image(uiImage: preview)
            .resizable()
            .frame(width: canvasSize.width * zoom, height: canvasSize.height * zoom)
            .offset(
                x: (canvasSize.width / 2 - point.x) * zoom,
                y: (canvasSize.height / 2 - point.y) * zoom
            )
            .frame(width: diameter, height: diameter)
            .background(Color.black)
            .clipShape(Circle())
            .overlay(Circle().stroke(Color.white, lineWidth: 2))
            .overlay(
                Image(systemName: "plus")
                    .font(.title3.weight(.light))
                    .foregroundStyle(Color.accentColor)
            )
            .position(
                x: onLeft ? diameter / 2 : canvasSize.width - diameter / 2,
                y: point.y < diameter * 1.5 ? canvasSize.height - diameter / 2 : diameter / 2
            )
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }

    // MARK: - 识别与预览

    private func detectEdges() async {
        isDetecting = true
        hint = "正在识别纸张边缘…"
        var detected: PageQuad?
        if let cgImage = image.normalizedOrientation().cgImage {
            detected = await DocumentEdgeDetector.detect(in: cgImage)
        }
        isDetecting = false
        guard !Task.isCancelled else { return }
        if let detected {
            quad = detected
            hint = "已自动识别，不准的话请拖动四角调整"
        } else {
            hint = "没有识别到纸张边缘，请拖动四角调整"
        }
    }

    private static func makePreview(_ image: UIImage, quarterTurns: Int) async -> UIImage? {
        let ratio = min(1, 2000 / max(image.size.width, image.size.height, 1))
        let target = CGSize(width: image.size.width * ratio, height: image.size.height * ratio)
        let small = await image.byPreparingThumbnail(ofSize: target) ?? image
        return ImageFilterService.shared.rotate(image: small, degrees: quarterTurns * 90)
    }

    private func fittedSize(for imageSize: CGSize, in container: CGSize) -> CGSize {
        guard imageSize.width > 0, imageSize.height > 0 else { return .zero }
        let scale = min(container.width / imageSize.width, container.height / imageSize.height)
        return CGSize(width: max(imageSize.width * scale, 0), height: max(imageSize.height * scale, 0))
    }
}
