import SwiftData
import SwiftUI

/// 签名库与新建手写签名弹窗
struct SignatureLibrarySheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @Query(sort: \SavedSignature.createdAt, order: .reverse) private var savedSignatures: [SavedSignature]

    var onSelectSignature: (String) -> Void

    @State private var isCreatingNew = false
    @State private var strokes: [SignatureStroke] = []
    @State private var selectedColorHex = "#111111"
    @State private var lineWidth: CGFloat = 4.0

    private let inkColors: [(name: String, hex: String)] = [
        ("纯黑", "#111111"),
        ("签字蓝", "#1D4ED8"),
        ("印章红", "#DC2626")
    ]

    var body: some View {
        NavigationStack {
            Group {
                if isCreatingNew || savedSignatures.isEmpty {
                    signatureCreatorView
                } else {
                    signatureListView
                }
            }
            .navigationTitle(isCreatingNew || savedSignatures.isEmpty ? "手写签名" : "我的签名库")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
                if !isCreatingNew && !savedSignatures.isEmpty {
                    ToolbarItem(placement: .primaryAction) {
                        Button {
                            strokes = []
                            isCreatingNew = true
                        } label: {
                            Label("新建", systemImage: "plus")
                        }
                    }
                }
            }
        }
    }

    private var signatureListView: some View {
        List {
            Section("轻点选择签名添加到当前页") {
                ForEach(savedSignatures) { sig in
                    Button {
                        onSelectSignature(sig.imageFileName)
                        dismiss()
                    } label: {
                        HStack(spacing: 14) {
                            if let image = ImageStorageService.shared.loadSignatureImage(named: sig.imageFileName) {
                                Image(uiImage: image)
                                    .resizable()
                                    .scaledToFit()
                                    .frame(height: 54)
                                    .frame(maxWidth: 160, alignment: .leading)
                                    .padding(6)
                                    .background(Color(.secondarySystemBackground))
                                    .clipShape(RoundedRectangle(cornerRadius: 8))
                            }
                            VStack(alignment: .leading, spacing: 4) {
                                Text(sig.name)
                                    .font(.headline)
                                    .foregroundStyle(.primary)
                                Text(sig.createdAt.formatted(date: .abbreviated, time: .shortened))
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            Image(systemName: "plus.circle.fill")
                                .foregroundStyle(.tint)
                                .font(.title3)
                        }
                        .padding(.vertical, 4)
                    }
                }
                .onDelete(perform: deleteSignatures)
            }
        }
    }

    private var signatureCreatorView: some View {
        VStack(spacing: 16) {
            Text("请在下方空白区域手写您的签名")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .padding(.top, 8)

            ZStack {
                RoundedRectangle(cornerRadius: 16)
                    .fill(Color.white)
                    .shadow(color: .black.opacity(0.06), radius: 8, y: 2)
                    .overlay(
                        RoundedRectangle(cornerRadius: 16)
                            .stroke(Color.gray.opacity(0.25), style: StrokeStyle(lineWidth: 1, dash: [6, 4]))
                    )

                if strokes.isEmpty {
                    Text("在此处书写签名")
                        .font(.title2)
                        .foregroundStyle(Color.gray.opacity(0.32))
                }

                DrawingCanvasView(
                    strokes: $strokes,
                    inkColorHex: selectedColorHex,
                    lineWidth: lineWidth
                )
                .clipShape(RoundedRectangle(cornerRadius: 16))
            }
            .frame(height: 260)
            .padding(.horizontal)

            // 笔触颜色与粗细控制
            VStack(spacing: 14) {
                HStack(spacing: 18) {
                    Text("墨水颜色")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    Spacer()
                    ForEach(inkColors, id: \.hex) { item in
                        Button {
                            selectedColorHex = item.hex
                        } label: {
                            Circle()
                                .fill(Color(hex: item.hex))
                                .frame(width: 28, height: 28)
                                .overlay(
                                    Circle()
                                        .stroke(Color.accentColor, lineWidth: selectedColorHex == item.hex ? 3 : 0)
                                        .padding(-4)
                                )
                        }
                    }
                }

                HStack(spacing: 12) {
                    Text("笔触粗细")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    Slider(value: $lineWidth, in: 2...9, step: 0.5)
                    Text(String(format: "%.1f", lineWidth))
                        .font(.caption.monospacedDigit())
                        .frame(width: 28)
                }
            }
            .padding()
            .background(Color(.secondarySystemBackground))
            .clipShape(RoundedRectangle(cornerRadius: 14))
            .padding(.horizontal)

            HStack(spacing: 12) {
                Button {
                    if !strokes.isEmpty { strokes.removeLast() }
                } label: {
                    Label("撤销", systemImage: "arrow.uturn.backward")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .disabled(strokes.isEmpty)

                Button(role: .destructive) {
                    strokes.removeAll()
                } label: {
                    Label("清空", systemImage: "trash")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .disabled(strokes.isEmpty)
            }
            .padding(.horizontal)

            Spacer()

            Button {
                saveAndApplySignature()
            } label: {
                Text("保存并使用签名")
                    .font(.headline)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
            }
            .buttonStyle(.borderedProminent)
            .disabled(strokes.isEmpty)
            .padding(.horizontal)
            .padding(.bottom, 16)
        }
    }

    private func saveAndApplySignature() {
        guard let rendered = DrawingCanvasView.renderSignatureImage(from: strokes),
              let fileName = ImageStorageService.shared.saveSignatureImage(rendered) else {
            return
        }
        let saved = SavedSignature(
            name: "签名 \(savedSignatures.count + 1)",
            imageFileName: fileName
        )
        modelContext.insert(saved)
        try? modelContext.save()
        onSelectSignature(fileName)
        dismiss()
    }

    private func deleteSignatures(at offsets: IndexSet) {
        let items = offsets.map { savedSignatures[$0] }
        let imageNames = Set(items.map(\.imageFileName))
        items.forEach { modelContext.delete($0) }
        try? modelContext.save()
        // 已签在文档上的签名仍需要图片，只清理没有页面使用的
        modelContext.deleteUnusedSignatureImages(named: imageNames)
    }
}
