import SwiftData
import SwiftUI

/// 单页精修编辑器：支持 5 种扫描滤镜、90° 旋转、手写签名、文字/日期批注与高清导出
struct PageEditorView: View {
    @Environment(\.modelContext) private var modelContext
    @Bindable var page: ScannedPage

    @State private var originalImage: UIImage?
    @State private var processedImage: UIImage?
    @State private var annotations: [PageAnnotation] = []
    @State private var selectedAnnotationID: UUID?

    @State private var editorTab: EditorTab = .filter
    @State private var showSignatureSheet = false
    @State private var showCropView = false
    @State private var textAnnotationKind: AnnotationKind?
    @State private var shareItems: [Any] = []
    @State private var showShareSheet = false
    @State private var isExporting = false
    @State private var toastMessage: String?

    private enum EditorTab: String, CaseIterable, Identifiable {
        case filter = "滤镜增强"
        case annotate = "签名与批注"

        var id: String { rawValue }
    }

    var body: some View {
        VStack(spacing: 0) {
            // 顶部模式切换
            Picker("编辑模式", selection: $editorTab) {
                ForEach(EditorTab.allCases) { tab in
                    Text(tab.rawValue).tag(tab)
                }
            }
            .pickerStyle(.segmented)
            .padding(.horizontal)
            .padding(.vertical, 8)

            // 中央画布区（图像 + 1:1 映射批注层）
            GeometryReader { geo in
                ZStack {
                    Color(.systemGroupedBackground)

                    if let displayImage = processedImage ?? originalImage {
                        let fitted = fittedSize(for: displayImage.size, in: geo.size.insetBy(dx: 20, dy: 16))
                        ZStack {
                            Image(uiImage: displayImage)
                                .resizable()
                                .scaledToFit()
                                .frame(width: fitted.width, height: fitted.height)
                                .shadow(color: .black.opacity(0.14), radius: 8, y: 3)

                            AnnotationOverlayView(
                                annotations: $annotations,
                                selectedAnnotationID: $selectedAnnotationID,
                                canvasSize: fitted
                            )
                        }
                        .frame(width: fitted.width, height: fitted.height)
                    } else {
                        ProgressView("加载页面中...")
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }

            // 选中批注时的微调控制条（缩放 + 旋转）
            if let selectedIndex = selectedAnnotationIndex {
                selectedAnnotationControls(for: selectedIndex)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }

            // 底部工具栏
            bottomToolbar
                .background(.ultraThinMaterial)
        }
        .navigationTitle("第 \(page.pageIndex + 1) 页")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                Button {
                    showCropView = true
                } label: {
                    Label("裁剪", systemImage: "crop")
                }
                .disabled(originalImage == nil)

                Button {
                    rotatePage()
                } label: {
                    Image(systemName: "rotate.right")
                }

                Menu {
                    Button {
                        sharePagePDF()
                    } label: {
                        Label("分享当前页 PDF", systemImage: "square.and.arrow.up")
                    }
                    Button {
                        saveToPhotos()
                    } label: {
                        Label("保存图片到相册", systemImage: "photo.badge.arrow.down")
                    }
                } label: {
                    if isExporting {
                        ProgressView()
                    } else {
                        Image(systemName: "ellipsis.circle")
                    }
                }
                .disabled(isExporting)
            }
        }
        .overlay(alignment: .top) {
            if let toastMessage {
                Text(toastMessage)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                    .background(Color.black.opacity(0.8))
                    .clipShape(Capsule())
                    .padding(.top, 12)
                    .transition(.opacity)
            }
        }
        .fullScreenCover(isPresented: $showCropView) {
            if let originalImage {
                PageCropView(
                    image: originalImage,
                    quarterTurns: page.rotationDegrees / 90,
                    initialCrop: page.crop,
                    onDone: applyCrop
                )
            }
        }
        .sheet(isPresented: $showSignatureSheet) {
            SignatureLibrarySheet { signatureFileName in
                let newAnnotation = PageAnnotation(
                    kind: .signature,
                    normalizedX: 0.65,
                    normalizedY: 0.78,
                    normalizedWidth: 0.34,
                    rotationDegrees: 0,
                    signatureImageName: signatureFileName
                )
                annotations.append(newAnnotation)
                selectedAnnotationID = newAnnotation.id
                persistAnnotations()
            }
        }
        .sheet(item: $textAnnotationKind) { kind in
            TextAnnotationSheet(initialKind: kind) { newAnnotation in
                annotations.append(newAnnotation)
                selectedAnnotationID = newAnnotation.id
                persistAnnotations()
            }
        }
        .sheet(isPresented: $showShareSheet) {
            ShareSheet(items: shareItems)
        }
        .onAppear {
            annotations = page.annotations
            loadAndProcessImage()
        }
        .onChange(of: annotations) { _, _ in
            persistAnnotations()
        }
    }

    private var selectedAnnotationIndex: Int? {
        guard let selectedAnnotationID else { return nil }
        return annotations.firstIndex { $0.id == selectedAnnotationID }
    }

    @ViewBuilder
    private func selectedAnnotationControls(for index: Int) -> some View {
        let item = annotations[index]
        VStack(spacing: 8) {
            HStack(spacing: 12) {
                Text("大小")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                if item.kind == .signature {
                    Slider(
                        value: Binding(
                            get: { annotations[index].normalizedWidth },
                            set: { annotations[index].normalizedWidth = $0 }
                        ),
                        in: 0.12...0.75
                    )
                } else {
                    Slider(
                        value: Binding(
                            get: { annotations[index].fontScale },
                            set: { annotations[index].fontScale = $0 }
                        ),
                        in: 0.022...0.095
                    )
                }
                Text("角度")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Slider(
                    value: Binding(
                        get: { annotations[index].fineRotationDegrees },
                        set: { annotations[index].fineRotationDegrees = $0 }
                    ),
                    in: -45...45
                )
                .frame(width: 90)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
        }
        .background(Color(.secondarySystemBackground))
    }

    @ViewBuilder
    private var bottomToolbar: some View {
        switch editorTab {
        case .filter:
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 12) {
                    ForEach(ScanFilterType.allCases) { filter in
                        let isSelected = page.filter == filter
                        Button {
                            page.filter = filter
                            page.document?.updatedAt = Date()
                            try? modelContext.save()
                            reprocessImage()
                        } label: {
                            VStack(spacing: 6) {
                                Image(systemName: filter.systemImage)
                                    .font(.title3)
                                    .frame(width: 48, height: 48)
                                    .background(isSelected ? Color.accentColor : Color(.secondarySystemFill))
                                    .foregroundStyle(isSelected ? .white : .primary)
                                    .clipShape(RoundedRectangle(cornerRadius: 12))

                                Text(filter.displayName)
                                    .font(.caption)
                                    .foregroundStyle(isSelected ? Color.accentColor : .secondary)
                            }
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
            }

        case .annotate:
            HStack(spacing: 12) {
                annotationActionButton(title: "手写签名", icon: "signature") {
                    showSignatureSheet = true
                }
                annotationActionButton(title: "添加文字", icon: "textformat") {
                    textAnnotationKind = .text
                }
                annotationActionButton(title: "插入日期", icon: "calendar") {
                    textAnnotationKind = .date
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
        }
    }

    private func annotationActionButton(title: String, icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 6) {
                Image(systemName: icon)
                    .font(.title3)
                Text(title)
                    .font(.caption.weight(.medium))
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 10)
            .background(Color(.secondarySystemFill))
            .clipShape(RoundedRectangle(cornerRadius: 12))
        }
        .buttonStyle(.plain)
    }

    private func loadAndProcessImage() {
        originalImage = ImageStorageService.shared.loadPageImage(named: page.imageFileName)
        reprocessImage()
    }

    private func reprocessImage() {
        guard let originalImage else { return }
        let crop = page.crop
        let filter = page.filter
        let rotation = page.rotationDegrees
        DispatchQueue.global(qos: .userInitiated).async {
            let result = ImageFilterService.shared.process(
                image: originalImage,
                crop: crop,
                filter: filter,
                rotationDegrees: rotation
            )
            DispatchQueue.main.async {
                // 连续点击时丢弃过期结果，避免画面方向与批注不一致
                guard page.crop == crop, page.filter == filter, page.rotationDegrees == rotation else { return }
                self.processedImage = result
            }
        }
    }

    private func rotatePage() {
        // 图片未加载时无法换算批注大小，不允许旋转
        guard let originalImage else { return }
        let pageSize = ImageFilterService.shared.pageSize(
            originalSize: originalImage.size,
            crop: page.crop,
            rotationDegrees: page.rotationDegrees
        )
        for index in annotations.indices {
            annotations[index].rotateClockwiseWithPage(pageSize: pageSize)
        }
        page.rotationDegrees = (page.rotationDegrees + 90) % 360
        persistAnnotations()
        reprocessImage()
    }

    private func applyCrop(_ newCrop: PageQuad?) {
        guard let originalImage, newCrop != page.crop else { return }
        func pageWidth(_ crop: PageQuad?) -> CGFloat {
            ImageFilterService.shared.pageSize(
                originalSize: originalImage.size,
                crop: crop,
                rotationDegrees: page.rotationDegrees
            ).width
        }
        let oldCrop = page.crop
        let widthRatio = Double(pageWidth(oldCrop) / max(pageWidth(newCrop), 1))
        for index in annotations.indices {
            annotations[index].moveWithCrop(
                from: oldCrop ?? .full,
                to: newCrop ?? .full,
                quarterTurns: page.rotationDegrees / 90,
                widthRatio: widthRatio
            )
        }
        page.crop = newCrop
        persistAnnotations()
        reprocessImage()
    }

    private func persistAnnotations() {
        let removedSignatures = page.annotations.signatureImageNames
            .subtracting(annotations.signatureImageNames)
        page.annotations = annotations
        page.document?.updatedAt = Date()
        try? modelContext.save()
        modelContext.deleteUnusedSignatureImages(named: removedSignatures)
    }

    private func renderCompositeImage() -> UIImage? {
        guard let originalImage else { return nil }
        return ImageFilterService.shared.renderFinalPage(
            originalImage: originalImage,
            crop: page.crop,
            filter: page.filter,
            rotationDegrees: page.rotationDegrees,
            annotations: annotations
        )
    }

    private func sharePagePDF() {
        isExporting = true
        // SwiftData 模型不能跨线程访问，先在主线程取出值类型快照
        let title = "\(page.document?.title ?? "扫描文档")_第\(page.pageIndex + 1)页"
        let snapshot = PageSnapshot(page)
        DispatchQueue.global(qos: .userInitiated).async {
            let pdfURL = PDFExportService.exportPDF(title: title, pages: [snapshot])
            DispatchQueue.main.async {
                isExporting = false
                if let pdfURL {
                    shareItems = [pdfURL]
                    showShareSheet = true
                } else {
                    showToast("导出失败，请重试")
                }
            }
        }
    }

    private func saveToPhotos() {
        guard let finalImage = renderCompositeImage() else { return }
        Task { @MainActor in
            switch await PhotoLibrarySaver.save(finalImage) {
            case .saved:
                showToast("已保存到系统相册")
            case .permissionDenied:
                showToast("没有相册权限，请在系统设置中允许")
            case .failed:
                showToast("保存失败，请重试")
            }
        }
    }

    private func showToast(_ text: String) {
        withAnimation { toastMessage = text }
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.0) {
            withAnimation { toastMessage = nil }
        }
    }

    private func fittedSize(for imageSize: CGSize, in container: CGSize) -> CGSize {
        guard imageSize.width > 0, imageSize.height > 0, container.width > 0, container.height > 0 else {
            return .zero
        }
        let scale = min(container.width / imageSize.width, container.height / imageSize.height)
        return CGSize(width: imageSize.width * scale, height: imageSize.height * scale)
    }
}

extension AnnotationKind: Identifiable {
    var id: String { rawValue }
}

private extension CGSize {
    func insetBy(dx: CGFloat, dy: CGFloat) -> CGSize {
        CGSize(width: max(width - dx * 2, 1), height: max(height - dy * 2, 1))
    }
}
