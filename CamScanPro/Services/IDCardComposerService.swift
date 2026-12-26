import UIKit

/// 证件扫描模板类型
enum IDCardTemplate: String, CaseIterable, Identifiable, Sendable {
    case chinaIDCard = "chinaIDCard"
    case passport = "passport"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .chinaIDCard: return "居民身份证（正反面）"
        case .passport: return "护照 / 单页证件"
        }
    }

    var shortName: String {
        switch self {
        case .chinaIDCard: return "身份证"
        case .passport: return "护照/证件"
        }
    }

    var requiresBackSide: Bool {
        self == .chinaIDCard
    }
}

/// 防盗水印密度
enum WatermarkDensity: String, CaseIterable, Identifiable, Sendable {
    case sparse = "sparse"
    case medium = "medium"
    case dense = "dense"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .sparse: return "稀疏"
        case .medium: return "适中"
        case .dense: return "密集"
        }
    }

    var horizontalSpacing: CGFloat {
        switch self {
        case .sparse: return 540
        case .medium: return 380
        case .dense: return 270
        }
    }

    var verticalSpacing: CGFloat {
        switch self {
        case .sparse: return 360
        case .medium: return 240
        case .dense: return 170
        }
    }
}

/// 防盗水印配置
struct WatermarkConfig: Equatable, Sendable {
    var isEnabled: Bool = true
    var text: String = "仅限办理相关业务使用，复印无效"
    var opacity: Double = 0.24
    var angleDegrees: Double = -28
    var density: WatermarkDensity = .medium
    var colorHex: String = "#334155"
}

/// 证件拼页与防盗水印合成引擎（按标准 A4 比例 1240 x 1754 @ 150 DPI 渲染）
enum IDCardComposerService {
    /// A4 高清画布尺寸（150 DPI，兼顾打印清晰度与内存占用）
    static let a4CanvasSize = CGSize(width: 1240, height: 1754)

    static func composeA4(
        template: IDCardTemplate,
        frontImage: UIImage?,
        backImage: UIImage?,
        watermark: WatermarkConfig
    ) -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1.0
        let renderer = UIGraphicsImageRenderer(size: a4CanvasSize, format: format)

        return renderer.image { ctx in
            let cg = ctx.cgContext

            // 1. 白色 A4 纸底
            UIColor.white.setFill()
            cg.fill(CGRect(origin: .zero, size: a4CanvasSize))

            // 2. 绘制证件图（按真实物理比例缩放排版）
            switch template {
            case .chinaIDCard:
                // 中国二代身份证实际尺寸：85.6mm x 54.0mm（A4 宽度 210mm，约占 A4 宽度的 41%~58% 视觉舒适区）
                // 为便于复印清晰阅读，按 1.25x 放大到约 660 x 416 px，上下居中排列
                let cardWidth: CGFloat = 660
                let cardHeight: CGFloat = 416
                let x = (a4CanvasSize.width - cardWidth) / 2
                let topRect = CGRect(x: x, y: 310, width: cardWidth, height: cardHeight)
                let bottomRect = CGRect(x: x, y: 950, width: cardWidth, height: cardHeight)

                drawCardSlot(
                    image: frontImage,
                    in: topRect,
                    placeholder: "身份证人像面",
                    context: cg
                )
                drawCardSlot(
                    image: backImage,
                    in: bottomRect,
                    placeholder: "身份证国徽面",
                    context: cg
                )

            case .passport:
                // 护照展开页实际尺寸约 125mm x 176mm，居中放置于 A4 上半区
                let cardWidth: CGFloat = 860
                let cardHeight: CGFloat = 620
                let rect = CGRect(
                    x: (a4CanvasSize.width - cardWidth) / 2,
                    y: 420,
                    width: cardWidth,
                    height: cardHeight
                )
                drawCardSlot(
                    image: frontImage,
                    in: rect,
                    placeholder: "护照信息页 / 证件页",
                    context: cg
                )
            }

            // 3. 平铺防盗水印
            if watermark.isEnabled && !watermark.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                drawTiledWatermark(watermark, in: CGRect(origin: .zero, size: a4CanvasSize), context: cg)
            }
        }
    }

    private static func drawCardSlot(
        image: UIImage?,
        in rect: CGRect,
        placeholder: String,
        context: CGContext
    ) {
        let cornerRadius: CGFloat = 20
        let clipPath = UIBezierPath(roundedRect: rect, cornerRadius: cornerRadius)

        context.saveGState()
        if let image {
            clipPath.addClip()
            let drawRect = aspectFillRect(for: image.size, inside: rect)
            image.draw(in: drawRect)
            context.restoreGState()

            // 极细描边增强打印边界感
            UIColor(white: 0.82, alpha: 1).setStroke()
            clipPath.lineWidth = 2
            clipPath.stroke()
        } else {
            UIColor(white: 0.96, alpha: 1).setFill()
            clipPath.fill()

            UIColor(white: 0.78, alpha: 1).setStroke()
            clipPath.lineWidth = 3
            let dash: [CGFloat] = [12, 8]
            clipPath.setLineDash(dash, count: 2, phase: 0)
            clipPath.stroke()

            let attrs: [NSAttributedString.Key: Any] = [
                .font: UIFont.systemFont(ofSize: 30, weight: .medium),
                .foregroundColor: UIColor(white: 0.55, alpha: 1)
            ]
            let ns = NSString(string: placeholder)
            let textSize = ns.size(withAttributes: attrs)
            ns.draw(
                at: CGPoint(x: rect.midX - textSize.width / 2, y: rect.midY - textSize.height / 2),
                withAttributes: attrs
            )
            context.restoreGState()
        }
    }

    private static func drawTiledWatermark(
        _ config: WatermarkConfig,
        in bounds: CGRect,
        context: CGContext
    ) {
        context.saveGState()
        context.clip(to: bounds)

        let baseColor = UIColor(hex: config.colorHex).withAlphaComponent(CGFloat(config.opacity))
        let attrs: [NSAttributedString.Key: Any] = [
            .font: UIFont.systemFont(ofSize: 32, weight: .semibold),
            .foregroundColor: baseColor
        ]
        let nsText = NSString(string: config.text)
        let textSize = nsText.size(withAttributes: attrs)

        let stepX = max(config.density.horizontalSpacing, textSize.width + 80)
        let stepY = config.density.verticalSpacing
        let radians = CGFloat(config.angleDegrees) * .pi / 180.0

        // 以画布中心为原点旋转，扩大覆盖区域保证四个角落都有均匀水印
        context.translateBy(x: bounds.midX, y: bounds.midY)
        context.rotate(by: radians)

        let diagonal = hypot(bounds.width, bounds.height)
        let startX = -diagonal * 0.75
        let endX = diagonal * 0.75
        let startY = -diagonal * 0.75
        let endY = diagonal * 0.75

        var row = 0
        var y = startY
        while y <= endY {
            let offsetX: CGFloat = (row % 2 == 0) ? 0 : stepX * 0.5
            var x = startX + offsetX
            while x <= endX {
                nsText.draw(at: CGPoint(x: x - textSize.width / 2, y: y - textSize.height / 2), withAttributes: attrs)
                x += stepX
            }
            y += stepY
            row += 1
        }

        context.restoreGState()
    }

    private static func aspectFillRect(for imageSize: CGSize, inside container: CGRect) -> CGRect {
        guard imageSize.width > 0, imageSize.height > 0 else { return container }
        let widthRatio = container.width / imageSize.width
        let heightRatio = container.height / imageSize.height
        let scale = max(widthRatio, heightRatio)
        let width = imageSize.width * scale
        let height = imageSize.height * scale
        return CGRect(
            x: container.midX - width / 2,
            y: container.midY - height / 2,
            width: width,
            height: height
        )
    }
}
