import PhotosUI
import SwiftData
import SwiftUI

/// 应用首页：快捷扫描入口（文档扫描 / 证件拼页 / 相册导入）+ 全部文档管理
struct HomeView: View {
    @Environment(\.modelContext) private var modelContext
    @Query(sort: \ScannedDocument.updatedAt, order: .reverse) private var documents: [ScannedDocument]

    @State private var searchText = ""
    @State private var selectedCategory: DocumentCategory? = nil
    @State private var navigationPath = NavigationPath()

    @State private var showDocumentScanner = false
    @State private var showIDCardScanner = false
    @State private var showPhotoPicker = false
    @State private var selectedPhotoItems: [PhotosPickerItem] = []
    @State private var importProgress: PhotoBatchProgress?
    @State private var showUnsupportedAlert = false

    private var filteredDocuments: [ScannedDocument] {
        documents.filter { doc in
            let matchCategory = selectedCategory == nil || doc.category == selectedCategory
            let matchQuery = searchText.isEmpty || doc.title.localizedCaseInsensitiveContains(searchText)
            return matchCategory && matchQuery
        }
    }

    var body: some View {
        NavigationStack(path: $navigationPath) {
            List {
                // 顶部快捷功能区
                Section {
                    quickActionsBar
                        .listRowInsets(EdgeInsets(top: 6, leading: 0, bottom: 6, trailing: 0))
                        .listRowBackground(Color.clear)
                }

                // 分类筛选胶囊
                Section {
                    categoryFilterBar
                        .listRowInsets(EdgeInsets(top: 0, leading: 0, bottom: 0, trailing: 0))
                        .listRowBackground(Color.clear)
                }

                // 文档列表
                Section("最近文档（\(filteredDocuments.count)）") {
                    if filteredDocuments.isEmpty {
                        ContentUnavailableView(
                            searchText.isEmpty ? "还没有扫描文档" : "未找到匹配文档",
                            systemImage: "doc.text.viewfinder",
                            description: Text(searchText.isEmpty ? "点击上方「文档扫描」或「证件扫描」开始使用" : "换个关键词试试")
                        )
                        .listRowBackground(Color.clear)
                    } else {
                        ForEach(filteredDocuments) { doc in
                            NavigationLink(value: doc) {
                                DocumentCardView(document: doc)
                            }
                        }
                        .onDelete(perform: deleteDocuments)
                    }
                }
            }
            .listStyle(.insetGrouped)
            .navigationTitle("文档扫描")
            .searchable(text: $searchText, prompt: "搜索文档名称")
            .navigationDestination(for: ScannedDocument.self) { doc in
                DocumentDetailView(document: doc)
            }
            .fullScreenCover(isPresented: $showDocumentScanner) {
                DocumentScannerView(
                    onComplete: { images in
                        showDocumentScanner = false
                        createDocument(from: images)
                    },
                    onCancel: { showDocumentScanner = false },
                    onError: { _ in showDocumentScanner = false }
                )
                .ignoresSafeArea()
            }
            .sheet(isPresented: $showIDCardScanner) {
                IDCardScanView { savedDoc in
                    navigationPath.append(savedDoc)
                }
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
                importProgress = PhotoBatchProgress(title: "正在导入并切边", current: 1, total: items.count)
                Task { @MainActor in
                    // 相册收起动画未结束就跳转，详情页的标题会丢失
                    async let pickerDismissed: Void? = try? Task.sleep(for: .milliseconds(800))
                    let imported = await PhotoImportService.importPages(from: items) {
                        importProgress?.current = $0
                    }
                    _ = await pickerDismissed
                    importProgress = nil
                    createDocument(with: imported.enumerated().map { index, page in
                        ScannedPage(pageIndex: index, imageFileName: page.fileName, filter: .enhanced, crop: page.crop)
                    })
                }
            }
            .alert("当前设备不支持相机扫描", isPresented: $showUnsupportedAlert) {
                Button("从相册导入") { showPhotoPicker = true }
                Button("取消", role: .cancel) {}
            } message: {
                Text("iOS 模拟器不包含相机硬件，您可以先通过「相册导入」或「证件扫描」体验完整的滤镜、签名、水印与 PDF 导出功能。")
            }
        }
        .photoBatchOverlay(importProgress)
    }

    private var quickActionsBar: some View {
        HStack(spacing: 12) {
            QuickActionTile(
                title: "文档扫描",
                subtitle: "自动切边增强",
                icon: "doc.viewfinder.fill",
                tint: .blue
            ) {
                if DocumentScannerView.isSupported {
                    showDocumentScanner = true
                } else {
                    showUnsupportedAlert = true
                }
            }

            QuickActionTile(
                title: "证件扫描",
                subtitle: "A4拼页·水印",
                icon: "person.text.rectangle.fill",
                tint: .orange
            ) {
                showIDCardScanner = true
            }

            QuickActionTile(
                title: "相册导入",
                subtitle: "多图转PDF",
                icon: "photo.on.rectangle.angled",
                tint: .teal
            ) {
                showPhotoPicker = true
            }
        }
    }

    private var categoryFilterBar: some View {
        HStack(spacing: 10) {
            filterChip(title: "全部", isSelected: selectedCategory == nil) {
                selectedCategory = nil
            }
            ForEach(DocumentCategory.allCases) { category in
                filterChip(title: category.displayName, isSelected: selectedCategory == category) {
                    selectedCategory = category
                }
            }
            Spacer()
        }
    }

    private func filterChip(title: String, isSelected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.subheadline.weight(isSelected ? .semibold : .regular))
                .padding(.horizontal, 14)
                .padding(.vertical, 6)
                .background(isSelected ? Color.accentColor : Color(.secondarySystemGroupedBackground))
                .foregroundStyle(isSelected ? .white : .primary)
                .clipShape(Capsule())
        }
        .buttonStyle(.plain)
    }

    private func createDocument(from images: [UIImage]) {
        var pages: [ScannedPage] = []
        for (idx, image) in images.enumerated() {
            if let fileName = ImageStorageService.shared.savePageImage(image) {
                pages.append(ScannedPage(pageIndex: idx, imageFileName: fileName, filter: .enhanced))
            }
        }
        createDocument(with: pages)
    }

    private func createDocument(with pages: [ScannedPage]) {
        guard !pages.isEmpty else { return }
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyyMMdd_HHmm"
        let title = "扫描文档_\(formatter.string(from: Date()))"

        let doc = ScannedDocument(title: title, category: .general, pages: pages)
        modelContext.insert(doc)
        try? modelContext.save()
        navigationPath.append(doc)
    }

    private func deleteDocuments(at offsets: IndexSet) {
        var signatureNames: Set<String> = []
        for doc in offsets.map({ filteredDocuments[$0] }) {
            for page in doc.pages {
                signatureNames.formUnion(page.annotations.signatureImageNames)
                ImageStorageService.shared.deletePageImage(named: page.imageFileName)
            }
            modelContext.delete(doc)
        }
        try? modelContext.save()
        modelContext.deleteUnusedSignatureImages(named: signatureNames)
    }
}

private struct QuickActionTile: View {
    let title: String
    let subtitle: String
    let icon: String
    let tint: Color
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 8) {
                Image(systemName: icon)
                    .font(.title2)
                    .foregroundStyle(.white)
                    .frame(width: 42, height: 42)
                    .background(tint.gradient)
                    .clipShape(RoundedRectangle(cornerRadius: 11))

                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.primary)
                    Text(subtitle)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(12)
            .background(Color(.secondarySystemGroupedBackground))
            .clipShape(RoundedRectangle(cornerRadius: 16))
        }
        .buttonStyle(.plain)
    }
}
