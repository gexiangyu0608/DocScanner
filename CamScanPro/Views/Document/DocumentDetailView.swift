import PhotosUI
import SwiftData
import SwiftUI

/// 多页文档详情页：预览页面网格、追加扫描/相册导入、重命名、导出多页 PDF
struct DocumentDetailView: View {
    @Environment(\.modelContext) private var modelContext
    @Bindable var document: ScannedDocument

    @State private var showScanner = false
    @State private var showPhotoPicker = false
    @State private var selectedPhotoItems: [PhotosPickerItem] = []
    @State private var batchProgress: PhotoBatchProgress?
    @State private var showUnsupportedAlert = false

    @State private var showRenameAlert = false
    @State private var renameText = ""

    @State private var shareItems: [Any] = []
    @State private var showShareSheet = false
    @State private var isExporting = false
    @State private var exportMessage: String?

    private let columns = [
        GridItem(.flexible(), spacing: 14),
        GridItem(.flexible(), spacing: 14)
    ]

    var body: some View {
        ScrollView {
            if document.sortedPages.isEmpty {
                ContentUnavailableView(
                    "暂无扫描页面",
                    systemImage: "doc.viewfinder",
                    description: Text("点击下方按钮开始拍摄或从相册导入")
                )
                .padding(.top, 80)
            } else {
                LazyVGrid(columns: columns, spacing: 16) {
                    ForEach(document.sortedPages) { page in
                        NavigationLink {
                            PageEditorView(page: page)
                        } label: {
                            PageThumbnailCell(page: page)
                        }
                        .buttonStyle(.plain)
                        .contextMenu {
                            Button(role: .destructive) {
                                deletePage(page)
                            } label: {
                                Label("删除此页", systemImage: "trash")
                            }
                        }
                    }
                }
                .padding()
            }
        }
        .navigationTitle(document.title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                Button {
                    renameText = document.title
                    showRenameAlert = true
                } label: {
                    Image(systemName: "pencil")
                }

                Menu {
                    Button {
                        exportDocumentPDF()
                    } label: {
                        Label("导出 PDF", systemImage: "doc.richtext")
                    }
                    Button {
                        savePagesToPhotos()
                    } label: {
                        Label("保存图片到相册", systemImage: "photo.badge.arrow.down")
                    }
                } label: {
                    if isExporting {
                        ProgressView()
                    } else {
                        Label("导出", systemImage: "square.and.arrow.up")
                    }
                }
                .disabled(document.pages.isEmpty || isExporting || batchProgress != nil)
            }
        }
        .safeAreaInset(edge: .bottom) {
            HStack(spacing: 12) {
                Button {
                    if DocumentScannerView.isSupported {
                        showScanner = true
                    } else {
                        showUnsupportedAlert = true
                    }
                } label: {
                    Label("继续扫描", systemImage: "camera.viewfinder")
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                }
                .buttonStyle(.borderedProminent)

                Button {
                    showPhotoPicker = true
                } label: {
                    Label("相册追加", systemImage: "photo.on.rectangle.angled")
                        .font(.subheadline.weight(.medium))
                        .padding(.vertical, 12)
                        .padding(.horizontal, 14)
                }
                .buttonStyle(.bordered)
            }
            .padding(.horizontal)
            .padding(.vertical, 10)
            .background(.ultraThinMaterial)
        }
        .fullScreenCover(isPresented: $showScanner) {
            DocumentScannerView(
                onComplete: { images in
                    appendPages(from: images)
                    showScanner = false
                },
                onCancel: { showScanner = false },
                onError: { _ in showScanner = false }
            )
            .ignoresSafeArea()
        }
        .photosPicker(
            isPresented: $showPhotoPicker,
            selection: $selectedPhotoItems,
            maxSelectionCount: 20,
            matching: .images
        )
        .onChange(of: selectedPhotoItems) { _, items in
            guard !items.isEmpty else { return }
            selectedPhotoItems = []
            batchProgress = PhotoBatchProgress(title: "正在导入并切边", current: 1, total: items.count)
            Task { @MainActor in
                let imported = await PhotoImportService.importPages(from: items) {
                    batchProgress?.current = $0
                }
                batchProgress = nil
                appendPages(imported)
            }
        }
        .alert("重命名文档", isPresented: $showRenameAlert) {
            TextField("输入新文档名称", text: $renameText)
            Button("取消", role: .cancel) {}
            Button("保存") {
                let trimmed = renameText.trimmingCharacters(in: .whitespacesAndNewlines)
                if !trimmed.isEmpty {
                    document.title = trimmed
                    document.updatedAt = Date()
                    try? modelContext.save()
                }
            }
        }
        .alert("当前设备不支持相机扫描", isPresented: $showUnsupportedAlert) {
            Button("从相册追加") { showPhotoPicker = true }
            Button("取消", role: .cancel) {}
        } message: {
            Text("模拟器不支持 VisionKit 相机扫描，请点击「相册追加」测试多页编辑与 PDF 导出。")
        }
        .sheet(isPresented: $showShareSheet) {
            ShareSheet(items: shareItems)
        }
        .photoBatchOverlay(batchProgress)
        .navigationBarBackButtonHidden(batchProgress != nil)
        .alert(exportMessage ?? "", isPresented: Binding(
            get: { exportMessage != nil },
            set: { if !$0 { exportMessage = nil } }
        )) {
            Button("好", role: .cancel) {}
        }
    }

    private func appendPages(from images: [UIImage]) {
        // 相机扫描的图片已由系统切好边
        appendPages(images.compactMap { image in
            ImageStorageService.shared.savePageImage(image).map {
                PhotoImportService.ImportedPage(fileName: $0, crop: nil)
            }
        })
    }

    private func appendPages(_ newPages: [PhotoImportService.ImportedPage]) {
        guard !newPages.isEmpty else { return }
        let firstIndex = (document.sortedPages.last?.pageIndex ?? -1) + 1
        for (offset, page) in newPages.enumerated() {
            document.pages.append(ScannedPage(
                pageIndex: firstIndex + offset, imageFileName: page.fileName, filter: .enhanced, crop: page.crop
            ))
        }
        document.updatedAt = Date()
        try? modelContext.save()
    }

    private func deletePage(_ page: ScannedPage) {
        let signatureNames = page.annotations.signatureImageNames
        ImageStorageService.shared.deletePageImage(named: page.imageFileName)
        document.pages.removeAll { $0.id == page.id }
        modelContext.delete(page)
        for (idx, p) in document.sortedPages.enumerated() {
            p.pageIndex = idx
        }
        document.updatedAt = Date()
        try? modelContext.save()
        modelContext.deleteUnusedSignatureImages(named: signatureNames)
    }

    private func exportDocumentPDF() {
        isExporting = true
        // SwiftData 模型不能跨线程访问，先在主线程取出值类型快照
        let title = document.title
        let pages = document.sortedPages.map(PageSnapshot.init)
        DispatchQueue.global(qos: .userInitiated).async {
            let pdfURL = PDFExportService.exportPDF(title: title, pages: pages)
            DispatchQueue.main.async {
                isExporting = false
                if let pdfURL {
                    shareItems = [pdfURL]
                    showShareSheet = true
                } else {
                    exportMessage = "导出失败，请重试"
                }
            }
        }
    }

    private func savePagesToPhotos() {
        let pages = document.sortedPages.map(PageSnapshot.init)
        batchProgress = PhotoBatchProgress(title: "正在保存到相册", current: 1, total: pages.count)
        Task { @MainActor in
            let savedCount = await PhotoLibrarySaver.save(pages: pages) {
                batchProgress?.current = $0
            }
            batchProgress = nil
            switch savedCount {
            case nil:
                exportMessage = "没有相册权限，请在系统设置中允许"
            case pages.count:
                exportMessage = "已保存 \(pages.count) 张图片到相册"
            case let count?:
                exportMessage = "已保存 \(count) 张，\(pages.count - count) 张保存失败"
            }
        }
    }
}

private struct PageThumbnailCell: View {
    let page: ScannedPage
    @State private var thumbnail: UIImage?

    var body: some View {
        VStack(spacing: 8) {
            ZStack(alignment: .bottomTrailing) {
                RoundedRectangle(cornerRadius: 12)
                    .fill(Color(.secondarySystemBackground))
                    .aspectRatio(0.72, contentMode: .fit)
                    // 用 overlay 承载图片，格子大小不受图片比例影响
                    .overlay {
                        if let thumbnail {
                            // 竖页铺满格子；横页完整显示，避免两侧内容被裁掉
                            Image(uiImage: thumbnail)
                                .resizable()
                                .aspectRatio(
                                    contentMode: thumbnail.size.width > thumbnail.size.height ? .fit : .fill
                                )
                                .allowsHitTesting(false) // 溢出部分虽被裁掉，仍会抢走相邻页的点击
                        } else {
                            ProgressView()
                        }
                    }
                    .clipShape(RoundedRectangle(cornerRadius: 12))

                HStack(spacing: 4) {
                    if !page.annotations.isEmpty {
                        Image(systemName: "signature")
                            .font(.caption2)
                    }
                    Text("\(page.pageIndex + 1)")
                        .font(.caption2.weight(.bold))
                }
                .foregroundStyle(.white)
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(Color.black.opacity(0.65))
                .clipShape(Capsule())
                .padding(8)
            }
            .shadow(color: .black.opacity(0.08), radius: 5, y: 2)

            Text(page.filter.displayName)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .task(id: PageSnapshot(page)) {
            let rendered = await ImageFilterService.shared.renderThumbnail(for: PageSnapshot(page), maxPixelSize: 1000)
            if let rendered, !Task.isCancelled {
                thumbnail = rendered
            }
        }
    }
}
