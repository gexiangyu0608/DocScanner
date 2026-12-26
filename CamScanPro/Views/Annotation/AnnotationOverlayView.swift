import SwiftUI

/// 扫描页面上的交互式批注叠加层（支持拖拽位置、选中、删除，与导出坐标 1:1 映射）
struct AnnotationOverlayView: View {
    @Binding var annotations: [PageAnnotation]
    @Binding var selectedAnnotationID: UUID?
    let canvasSize: CGSize

    var body: some View {
        ZStack {
            Color.clear
                .contentShape(Rectangle())
                .onTapGesture {
                    selectedAnnotationID = nil
                }

            ForEach($annotations) { $annotation in
                AnnotationItemView(
                    annotation: $annotation,
                    isSelected: selectedAnnotationID == annotation.id,
                    canvasSize: canvasSize,
                    onSelect: { selectedAnnotationID = annotation.id },
                    onDelete: {
                        annotations.removeAll { $0.id == annotation.id }
                        if selectedAnnotationID == annotation.id {
                            selectedAnnotationID = nil
                        }
                    }
                )
            }
        }
        .frame(width: canvasSize.width, height: canvasSize.height)
    }
}

private struct AnnotationItemView: View {
    @Binding var annotation: PageAnnotation
    let isSelected: Bool
    let canvasSize: CGSize
    let onSelect: () -> Void
    let onDelete: () -> Void

    @State private var dragStartNorm: CGPoint?

    var body: some View {
        let posX = CGFloat(annotation.normalizedX) * canvasSize.width
        let posY = CGFloat(annotation.normalizedY) * canvasSize.height

        contentView
            .padding(6)
            .overlay(
                RoundedRectangle(cornerRadius: 6)
                    .stroke(
                        isSelected ? Color.accentColor : Color.clear,
                        style: StrokeStyle(lineWidth: 1.5, dash: [5, 3])
                    )
            )
            .overlay(alignment: .topTrailing) {
                if isSelected {
                    Button(action: onDelete) {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 18))
                            .foregroundStyle(.white, .red)
                    }
                    .offset(x: 9, y: -9)
                }
            }
            .rotationEffect(.degrees(annotation.rotationDegrees))
            .position(x: posX, y: posY)
            .onTapGesture {
                onSelect()
            }
            .gesture(
                DragGesture()
                    .onChanged { value in
                        onSelect()
                        if dragStartNorm == nil {
                            dragStartNorm = CGPoint(x: annotation.normalizedX, y: annotation.normalizedY)
                        }
                        guard let start = dragStartNorm, canvasSize.width > 0, canvasSize.height > 0 else { return }
                        let newX = start.x + value.translation.width / canvasSize.width
                        let newY = start.y + value.translation.height / canvasSize.height
                        annotation.normalizedX = min(max(Double(newX), 0.05), 0.95)
                        annotation.normalizedY = min(max(Double(newY), 0.05), 0.95)
                    }
                    .onEnded { _ in
                        dragStartNorm = nil
                    }
            )
    }

    @ViewBuilder
    private var contentView: some View {
        switch annotation.kind {
        case .signature:
            if let name = annotation.signatureImageName,
               let image = ImageStorageService.shared.loadSignatureImage(named: name) {
                let targetWidth = CGFloat(annotation.normalizedWidth) * canvasSize.width
                let aspect = image.size.height / max(image.size.width, 1)
                Image(uiImage: image)
                    .resizable()
                    .scaledToFit()
                    .frame(width: targetWidth, height: targetWidth * aspect)
            }

        case .text, .date:
            let fontSize = max(10, CGFloat(annotation.fontScale) * canvasSize.width)
            Text(annotation.text ?? "")
                .font(.system(size: fontSize, weight: .semibold))
                .foregroundStyle(Color(hex: annotation.colorHex))
                .fixedSize()
        }
    }
}
