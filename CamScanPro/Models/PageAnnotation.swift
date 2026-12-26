import Foundation
import SwiftUI

/// 批注类型：手写签名、文字、日期
enum AnnotationKind: String, Codable, Sendable {
    case signature
    case text
    case date
}

/// 叠加在扫描页面上的单个批注（使用 0...1 归一化坐标，适配不同分辨率渲染与导出）
struct PageAnnotation: Identifiable, Codable, Equatable, Sendable {
    var id: UUID = UUID()
    var kind: AnnotationKind

    /// 归一化中心点 X（0.0 ~ 1.0）
    var normalizedX: Double = 0.5
    /// 归一化中心点 Y（0.0 ~ 1.0）
    var normalizedY: Double = 0.5
    /// 相对页面宽度的归一化宽度（0.05 ~ 0.9）
    var normalizedWidth: Double = 0.32
    /// 旋转角度（度）
    var rotationDegrees: Double = 0.0
    /// 随页面旋转累计的 90° 次数（0~3），已包含在 rotationDegrees 中。可选类型以兼容旧数据
    var quarterTurns: Int?

    /// 当 kind == .signature 时，对应 ImageStorageService 中保存的 PNG 文件名
    var signatureImageName: String?
    /// 当 kind == .text 或 .date 时的文本内容
    var text: String?
    /// 文本颜色十六进制（如 "#111111" / "#1D4ED8" / "#DC2626"）
    var colorHex: String = "#111111"
    /// 相对页面宽度的基础字号比例
    var fontScale: Double = 0.042

    /// 用户手动微调的角度（不含随页面旋转的部分）
    var fineRotationDegrees: Double {
        get { rotationDegrees - Double(quarterTurns ?? 0) * 90 }
        set { rotationDegrees = newValue + Double(quarterTurns ?? 0) * 90 }
    }

    /// 页面顺时针旋转 90° 时同步变换，使批注相对页面内容保持不动
    /// - Parameter pageSize: 旋转前页面的显示尺寸
    mutating func rotateClockwiseWithPage(pageSize: CGSize) {
        (normalizedX, normalizedY) = (1 - normalizedY, normalizedX)

        let fine = fineRotationDegrees
        quarterTurns = ((quarterTurns ?? 0) + 1) % 4
        fineRotationDegrees = fine

        // 大小以页面宽度为基准，旋转后宽度变为原高度，需换算以保持实际大小
        guard pageSize.width > 0, pageSize.height > 0 else { return }
        let ratio = Double(pageSize.width / pageSize.height)
        normalizedWidth *= ratio
        fontScale *= ratio
    }

    /// 页面裁剪范围改变时同步变换，使批注仍对准原来的内容；落到新页面之外的会移到边缘
    /// - Parameters:
    ///   - quarterTurns: 页面当前的顺时针旋转次数
    ///   - widthRatio: 旧页面宽度 / 新页面宽度
    mutating func moveWithCrop(from old: PageQuad, to new: PageQuad, quarterTurns: Int, widthRatio: Double) {
        let point = CGPoint(x: normalizedX, y: normalizedY).rotatedClockwise(quarterTurns: -quarterTurns)
        if let onImage = old.imagePoint(fromPage: point), let onPage = new.pagePoint(fromImage: onImage) {
            let moved = onPage.rotatedClockwise(quarterTurns: quarterTurns)
            normalizedX = min(max(Double(moved.x), 0.05), 0.95)
            normalizedY = min(max(Double(moved.y), 0.05), 0.95)
        }
        normalizedWidth *= widthRatio
        fontScale *= widthRatio
    }
}

extension [PageAnnotation] {
    var signatureImageNames: Set<String> {
        Set(compactMap(\.signatureImageName))
    }
}

extension Color {
    init(hex: String) {
        let cleaned = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        var int: UInt64 = 0
        Scanner(string: cleaned).scanHexInt64(&int)
        let r, g, b: UInt64
        switch cleaned.count {
        case 6:
            (r, g, b) = ((int >> 16) & 0xFF, (int >> 8) & 0xFF, int & 0xFF)
        default:
            (r, g, b) = (17, 17, 17)
        }
        self.init(
            .sRGB,
            red: Double(r) / 255.0,
            green: Double(g) / 255.0,
            blue: Double(b) / 255.0,
            opacity: 1.0
        )
    }
}

extension UIColor {
    convenience init(hex: String) {
        let cleaned = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        var int: UInt64 = 0
        Scanner(string: cleaned).scanHexInt64(&int)
        let r, g, b: UInt64
        switch cleaned.count {
        case 6:
            (r, g, b) = ((int >> 16) & 0xFF, (int >> 8) & 0xFF, int & 0xFF)
        default:
            (r, g, b) = (17, 17, 17)
        }
        self.init(
            red: CGFloat(r) / 255.0,
            green: CGFloat(g) / 255.0,
            blue: CGFloat(b) / 255.0,
            alpha: 1.0
        )
    }
}
