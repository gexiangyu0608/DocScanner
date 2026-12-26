import SwiftUI

/// 添加文字或日期批注弹窗
struct TextAnnotationSheet: View {
    @Environment(\.dismiss) private var dismiss

    let initialKind: AnnotationKind
    var onAdd: (PageAnnotation) -> Void

    @State private var text: String = ""
    @State private var colorHex: String = "#111111"
    @State private var fontScale: Double = 0.045

    private let colors: [(name: String, hex: String)] = [
        ("纯黑", "#111111"),
        ("签字蓝", "#1D4ED8"),
        ("印章红", "#DC2626"),
        ("深灰", "#475569")
    ]

    private var datePresets: [String] {
        let now = Date()
        let f1 = DateFormatter(); f1.dateFormat = "yyyy-MM-dd"
        let f2 = DateFormatter(); f2.dateFormat = "yyyy年MM月dd日"
        let f3 = DateFormatter(); f3.dateFormat = "yyyy/MM/dd"
        return [f1.string(from: now), f2.string(from: now), f3.string(from: now)]
    }

    var body: some View {
        NavigationStack {
            Form {
                Section(initialKind == .date ? "日期内容" : "批注文字") {
                    TextField(initialKind == .date ? "例如：2026年12月09日" : "输入要添加的文字批注", text: $text)
                        .font(.body)

                    if initialKind == .date {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 8) {
                                ForEach(datePresets, id: \.self) { preset in
                                    Button(preset) {
                                        text = preset
                                    }
                                    .buttonStyle(.bordered)
                                    .font(.caption)
                                }
                            }
                            .padding(.vertical, 4)
                        }
                    }
                }

                Section("样式设置") {
                    HStack {
                        Text("文字颜色")
                        Spacer()
                        ForEach(colors, id: \.hex) { item in
                            Button {
                                colorHex = item.hex
                            } label: {
                                Circle()
                                    .fill(Color(hex: item.hex))
                                    .frame(width: 26, height: 26)
                                    .overlay(
                                        Circle()
                                            .stroke(Color.accentColor, lineWidth: colorHex == item.hex ? 3 : 0)
                                            .padding(-3)
                                    )
                            }
                            .buttonStyle(.plain)
                        }
                    }

                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text("字体大小")
                            Spacer()
                            Text("\(Int(fontScale * 1000))%")
                                .font(.caption.monospacedDigit())
                                .foregroundStyle(.secondary)
                        }
                        Slider(value: $fontScale, in: 0.025...0.085, step: 0.005)
                    }
                }

                Section("预览") {
                    HStack {
                        Spacer()
                        Text(text.isEmpty ? "示例文字" : text)
                            .font(.system(size: CGFloat(fontScale * 480), weight: .semibold))
                            .foregroundStyle(Color(hex: colorHex))
                            .padding(.vertical, 10)
                        Spacer()
                    }
                }
            }
            .navigationTitle(initialKind == .date ? "添加日期" : "添加文字批注")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("添加") {
                        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
                        guard !trimmed.isEmpty else { return }
                        let annotation = PageAnnotation(
                            kind: initialKind,
                            normalizedX: 0.5,
                            normalizedY: 0.72,
                            normalizedWidth: 0.36,
                            rotationDegrees: 0,
                            text: trimmed,
                            colorHex: colorHex,
                            fontScale: fontScale
                        )
                        onAdd(annotation)
                        dismiss()
                    }
                    .disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
            .onAppear {
                if initialKind == .date && text.isEmpty {
                    text = datePresets.first ?? ""
                }
            }
        }
    }
}
