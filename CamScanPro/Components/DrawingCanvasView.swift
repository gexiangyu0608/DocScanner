import SwiftUI
import UIKit

/// 单条手写笔迹数据
struct SignatureStroke: Identifiable, Sendable {
    let id = UUID()
    var points: [CGPoint]
    var colorHex: String
    var lineWidth: CGFloat
}

/// 原生平滑手写签名画板（支持二次贝塞尔平滑插值与透明背景 PNG 导出）
struct DrawingCanvasView: View {
    @Binding var strokes: [SignatureStroke]
    var inkColorHex: String
    var lineWidth: CGFloat

    @State private var currentPoints: [CGPoint] = []

    var body: some View {
        GeometryReader { _ in
            Canvas { context, _ in
                for stroke in strokes {
                    draw(points: stroke.points, color: Color(hex: stroke.colorHex), lineWidth: stroke.lineWidth, in: &context)
                }
                if !currentPoints.isEmpty {
                    draw(points: currentPoints, color: Color(hex: inkColorHex), lineWidth: lineWidth, in: &context)
                }
            }
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0, coordinateSpace: .local)
                    .onChanged { value in
                        currentPoints.append(value.location)
                    }
                    .onEnded { _ in
                        if !currentPoints.isEmpty {
                            strokes.append(
                                SignatureStroke(
                                    points: currentPoints,
                                    colorHex: inkColorHex,
                                    lineWidth: lineWidth
                                )
                            )
                            currentPoints = []
                        }
                    }
            )
        }
    }

    private func draw(points: [CGPoint], color: Color, lineWidth: CGFloat, in context: inout GraphicsContext) {
        guard !points.isEmpty else { return }
        var path = Path()
        if points.count == 1 {
            let p = points[0]
            path.addEllipse(in: CGRect(x: p.x - lineWidth / 2, y: p.y - lineWidth / 2, width: lineWidth, height: lineWidth))
            context.fill(path, with: .color(color))
            return
        }

        path.move(to: points[0])
        for index in 1..<points.count {
            let prev = points[index - 1]
            let curr = points[index]
            let mid = CGPoint(x: (prev.x + curr.x) / 2, y: (prev.y + curr.y) / 2)
            path.addQuadCurve(to: mid, control: prev)
        }
        if let last = points.last {
            path.addLine(to: last)
        }

        context.stroke(
            path,
            with: .color(color),
            style: StrokeStyle(lineWidth: lineWidth, lineCap: .round, lineJoin: .round)
        )
    }

    /// 将手写笔迹自动裁切空白边界并渲染为高分辨率透明背景 UIImage
    static func renderSignatureImage(from strokes: [SignatureStroke]) -> UIImage? {
        let allPoints = strokes.flatMap(\.points)
        guard !allPoints.isEmpty else { return nil }

        let maxLine = strokes.map(\.lineWidth).max() ?? 4
        let padding: CGFloat = maxLine * 2 + 16

        let minX = (allPoints.map(\.x).min() ?? 0) - padding
        let maxX = (allPoints.map(\.x).max() ?? 0) + padding
        let minY = (allPoints.map(\.y).min() ?? 0) - padding
        let maxY = (allPoints.map(\.y).max() ?? 0) + padding

        let rawWidth = max(maxX - minX, 40)
        let rawHeight = max(maxY - minY, 40)
        let scale: CGFloat = 3.0 // 高清导出，放大到 A4 不模糊
        let renderSize = CGSize(width: rawWidth * scale, height: rawHeight * scale)

        let format = UIGraphicsImageRendererFormat()
        format.scale = 1.0
        format.opaque = false

        let renderer = UIGraphicsImageRenderer(size: renderSize, format: format)
        return renderer.image { ctx in
            let cg = ctx.cgContext
            cg.scaleBy(x: scale, y: scale)
            cg.translateBy(x: -minX, y: -minY)

            for stroke in strokes where !stroke.points.isEmpty {
                let uiColor = UIColor(hex: stroke.colorHex)
                if stroke.points.count == 1 {
                    let p = stroke.points[0]
                    uiColor.setFill()
                    cg.fillEllipse(in: CGRect(
                        x: p.x - stroke.lineWidth / 2,
                        y: p.y - stroke.lineWidth / 2,
                        width: stroke.lineWidth,
                        height: stroke.lineWidth
                    ))
                    continue
                }

                let path = UIBezierPath()
                path.lineCapStyle = .round
                path.lineJoinStyle = .round
                path.lineWidth = stroke.lineWidth

                path.move(to: stroke.points[0])
                for index in 1..<stroke.points.count {
                    let prev = stroke.points[index - 1]
                    let curr = stroke.points[index]
                    let mid = CGPoint(x: (prev.x + curr.x) / 2, y: (prev.y + curr.y) / 2)
                    path.addQuadCurve(to: mid, controlPoint: prev)
                }
                if let last = stroke.points.last {
                    path.addLine(to: last)
                }

                uiColor.setStroke()
                path.stroke()
            }
        }
    }
}
