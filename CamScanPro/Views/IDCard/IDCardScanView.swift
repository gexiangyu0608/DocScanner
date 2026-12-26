import PhotosUI
import SwiftData
import SwiftUI

/// 证件扫描工作流：支持居民身份证正反面 / 护照拼页到标准 A4，并实时预览防盗水印
struct IDCardScanView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext

    var onSaved: ((ScannedDocument) -> Void)?

    @State private var template: IDCardTemplate = .chinaIDCard
    @State private var frontImage: UIImage?
    @State private var backImage: UIImage?
    @State private var watermark = WatermarkConfig()

    @State private var activeCaptureSlot: CaptureSlot?
    @State private var showScanner = false
    @State private var showPhotoPicker = false
    @State private var selectedPhotoItem: PhotosPickerItem?
    @State private var showUnsupportedAlert = false
    @State private var documentTitle = ""

    private enum CaptureSlot {
        case front
        case back
    }

    private var previewImage: UIImage {
        IDCardComposerService.composeA4(
            template: template,
            frontImage: frontImage,
            backImage: backImage,
            watermark: watermark
        )
    }

    private var canSave: Bool {
        if template.requiresBackSide {
            return frontImage != nil || backImage != nil
        }
        return frontImage != nil
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 18) {
                    // 1. 证件模板切换
                    Picker("证件类型", selection: $template) {
                        ForEach(IDCardTemplate.allCases) { item in
                            Text(item.shortName).tag(item)
                        }
                    }
                    .pickerStyle(.segmented)
                    .padding(.horizontal)

                    // 2. A4 拼页实时预览
                    VStack(spacing: 8) {
                        Image(uiImage: previewImage)
                            .resizable()
                            .scaledToFit()
                            .frame(maxHeight: 360)
                            .clipShape(RoundedRectangle(cornerRadius: 12))
                            .shadow(color: .black.opacity(0.12), radius: 10, y: 4)

                        Text("标准 A4 排版预览（可直接导出打印）")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .padding(.horizontal)

                    // 3. 正反面采集按钮
                    HStack(spacing: 12) {
                        captureSlotCard(
                            title: template == .chinaIDCard ? "人像面（正面）" : "证件信息页",
                            image: frontImage,
                            slot: .front
                        )
                        if template.requiresBackSide {
                            captureSlotCard(
                                title: "国徽面（反面）",
                                image: backImage,
                                slot: .back
                            )
                        }
                    }
                    .padding(.horizontal)

                    // 4. 防盗水印配置卡片
                    VStack(alignment: .leading, spacing: 14) {
                        Toggle(isOn: $watermark.isEnabled) {
                            Label("添加防盗水印", systemImage: "shield.lefthalf.filled")
                                .font(.headline)
                        }

                        if watermark.isEnabled {
                            TextField("输入水印用途说明", text: $watermark.text)
                                .textFieldStyle(.roundedBorder)

                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: 8) {
                                    watermarkPresetButton("仅限办理入职使用，复印无效")
                                    watermarkPresetButton("仅限租房签约使用，他用无效")
                                    watermarkPresetButton("仅限银行开户使用，复印无效")
                                }
                            }

                            VStack(alignment: .leading, spacing: 4) {
                                HStack {
                                    Text("水印透明度")
                                        .font(.subheadline)
                                        .foregroundStyle(.secondary)
                                    Spacer()
                                    Text("\(Int(watermark.opacity * 100))%")
                                        .font(.caption.monospacedDigit())
                                        .foregroundStyle(.secondary)
                                }
                                Slider(value: $watermark.opacity, in: 0.08...0.55, step: 0.02)
                            }

                            HStack {
                                Text("平铺密度")
                                    .font(.subheadline)
                                    .foregroundStyle(.secondary)
                                Spacer()
                                Picker("密度", selection: $watermark.density) {
                                    ForEach(WatermarkDensity.allCases) { d in
                                        Text(d.displayName).tag(d)
                                    }
                                }
                                .pickerStyle(.segmented)
                                .frame(width: 190)
                            }
                        }
                    }
                    .padding()
                    .background(Color(.secondarySystemBackground))
                    .clipShape(RoundedRectangle(cornerRadius: 16))
                    .padding(.horizontal)
                }
                .padding(.vertical)
            }
            .navigationTitle("证件扫描拼页")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("关闭") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("生成文档") {
                        saveComposedDocument()
                    }
                    .fontWeight(.semibold)
                    .disabled(!canSave)
                }
            }
            .fullScreenCover(isPresented: $showScanner) {
                DocumentScannerView(
                    onComplete: { images in
                        if let first = images.first {
                            assignCapturedImage(first)
                        }
                        showScanner = false
                    },
                    onCancel: { showScanner = false },
                    onError: { _ in showScanner = false }
                )
                .ignoresSafeArea()
            }
            .photosPicker(isPresented: $showPhotoPicker, selection: $selectedPhotoItem, matching: .images)
            .onChange(of: selectedPhotoItem) { _, newValue in
                guard let newValue else { return }
                Task {
                    if let data = try? await newValue.loadTransferable(type: Data.self),
                       let uiImage = UIImage(data: data) {
                        await MainActor.run {
                            assignCapturedImage(uiImage)
                            selectedPhotoItem = nil
                        }
                    }
                }
            }
            .alert("当前设备不支持相机扫描", isPresented: $showUnsupportedAlert) {
                Button("从相册选择") { showPhotoPicker = true }
                Button("取消", role: .cancel) {}
            } message: {
                Text("模拟器或无相机设备无法打开文档扫描仪，您可以直接从相册导入证件照片进行 A4 拼页与水印预览。")
            }
        }
    }

    private func captureSlotCard(title: String, image: UIImage?, slot: CaptureSlot) -> some View {
        VStack(spacing: 10) {
            ZStack {
                RoundedRectangle(cornerRadius: 12)
                    .fill(Color(.tertiarySystemBackground))
                    .frame(height: 92)

                if let image {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFill()
                        .frame(height: 92)
                        .clipShape(RoundedRectangle(cornerRadius: 12))
                } else {
                    VStack(spacing: 4) {
                        Image(systemName: "person.text.rectangle")
                            .font(.title2)
                            .foregroundStyle(.secondary)
                        Text("未采集")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }
            }

            Text(title)
                .font(.caption.weight(.medium))
                .lineLimit(1)

            HStack(spacing: 8) {
                Button {
                    activeCaptureSlot = slot
                    if DocumentScannerView.isSupported {
                        showScanner = true
                    } else {
                        showUnsupportedAlert = true
                    }
                } label: {
                    Label("扫描", systemImage: "camera.viewfinder")
                        .font(.caption)
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)

                Button {
                    activeCaptureSlot = slot
                    showPhotoPicker = true
                } label: {
                    Image(systemName: "photo")
                        .font(.caption)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }
        }
        .padding(10)
        .background(Color(.secondarySystemBackground))
        .clipShape(RoundedRectangle(cornerRadius: 14))
    }

    private func watermarkPresetButton(_ text: String) -> some View {
        Button(text) {
            watermark.text = text
        }
        .font(.caption)
        .buttonStyle(.bordered)
        .controlSize(.small)
    }

    private func assignCapturedImage(_ image: UIImage) {
        let normalized = image.normalizedOrientation()
        switch activeCaptureSlot {
        case .front, .none:
            frontImage = normalized
        case .back:
            backImage = normalized
        }
    }

    private func saveComposedDocument() {
        let composed = previewImage
        guard let fileName = ImageStorageService.shared.savePageImage(composed, compressionQuality: 0.92) else {
            return
        }
        let formatter = DateFormatter()
        formatter.dateFormat = "MMdd_HHmm"
        let title = "\(template.shortName)复印件_\(formatter.string(from: Date()))"

        let page = ScannedPage(
            pageIndex: 0,
            imageFileName: fileName,
            filter: .original
        )
        let doc = ScannedDocument(
            title: title,
            category: .idCard,
            pages: [page]
        )
        modelContext.insert(doc)
        try? modelContext.save()
        onSaved?(doc)
        dismiss()
    }
}
