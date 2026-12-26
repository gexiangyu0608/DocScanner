import CoreGraphics
import Foundation

/// 裁剪四边形：原图（未旋转）上的四个角，0...1 归一化坐标，原点在左上角
struct PageQuad: Codable, Equatable, Sendable {
    /// 依次为左上、右上、右下、左下
    private(set) var corners: [CGPoint]

    static let full = PageQuad(
        topLeft: CGPoint(x: 0, y: 0),
        topRight: CGPoint(x: 1, y: 0),
        bottomRight: CGPoint(x: 1, y: 1),
        bottomLeft: CGPoint(x: 0, y: 1)
    )

    init(topLeft: CGPoint, topRight: CGPoint, bottomRight: CGPoint, bottomLeft: CGPoint) {
        corners = [topLeft, topRight, bottomRight, bottomLeft].map(\.clampedToUnit)
    }

    var topLeft: CGPoint { corners[0] }
    var topRight: CGPoint { corners[1] }
    var bottomRight: CGPoint { corners[2] }
    var bottomLeft: CGPoint { corners[3] }

    /// 四角按顺序构成凸四边形且面积不过小，才能正确拉正
    var isValid: Bool {
        guard corners.count == 4 else { return false }
        var doubledArea: CGFloat = 0
        for i in 0..<4 {
            let a = corners[i], b = corners[(i + 1) % 4], c = corners[(i + 2) % 4]
            let cross = (b.x - a.x) * (c.y - b.y) - (b.y - a.y) * (c.x - b.x)
            guard cross > 0.005 else { return false }
            doubledArea += a.x * b.y - b.x * a.y
        }
        return doubledArea / 2 > 0.02
    }

    /// 移动一个角；结果无效（四边形翻折或过小）时返回 nil
    func movingCorner(_ index: Int, to point: CGPoint) -> PageQuad? {
        var copy = self
        copy.corners[index] = point.clampedToUnit
        return copy.isValid ? copy : nil
    }

    // MARK: - 裁剪后页面坐标 <-> 原图坐标（透视变换）

    /// 裁剪后页面上的点 → 原图上的点
    func imagePoint(fromPage p: CGPoint) -> CGPoint? {
        Self.apply(pageToImage, to: p)
    }

    /// 原图上的点 → 裁剪后页面上的点
    func pagePoint(fromImage p: CGPoint) -> CGPoint? {
        let m = pageToImage
        // 3x3 伴随矩阵即为（相差一个比例的）逆变换
        let inverse = [
            m[4] * m[8] - m[5] * m[7], m[2] * m[7] - m[1] * m[8], m[1] * m[5] - m[2] * m[4],
            m[5] * m[6] - m[3] * m[8], m[0] * m[8] - m[2] * m[6], m[2] * m[3] - m[0] * m[5],
            m[3] * m[7] - m[4] * m[6], m[1] * m[6] - m[0] * m[7], m[0] * m[4] - m[1] * m[3]
        ]
        return Self.apply(inverse, to: p)
    }

    /// 单位正方形到四边形的透视矩阵（行优先）
    private var pageToImage: [CGFloat] {
        let (p0, p1, p2, p3) = (topLeft, topRight, bottomRight, bottomLeft)
        let dx1 = p1.x - p2.x, dx2 = p3.x - p2.x, sx = p0.x - p1.x + p2.x - p3.x
        let dy1 = p1.y - p2.y, dy2 = p3.y - p2.y, sy = p0.y - p1.y + p2.y - p3.y
        let det = dx1 * dy2 - dx2 * dy1
        let g = (sx * dy2 - dx2 * sy) / det
        let h = (dx1 * sy - sx * dy1) / det
        return [
            p1.x - p0.x + g * p1.x, p3.x - p0.x + h * p3.x, p0.x,
            p1.y - p0.y + g * p1.y, p3.y - p0.y + h * p3.y, p0.y,
            g, h, 1
        ]
    }

    private static func apply(_ m: [CGFloat], to p: CGPoint) -> CGPoint? {
        let w = m[6] * p.x + m[7] * p.y + m[8]
        guard w.isFinite, w > 1e-6 else { return nil }
        return CGPoint(
            x: (m[0] * p.x + m[1] * p.y + m[2]) / w,
            y: (m[3] * p.x + m[4] * p.y + m[5]) / w
        )
    }
}

extension CGPoint {
    var clampedToUnit: CGPoint {
        CGPoint(x: min(max(x, 0), 1), y: min(max(y, 0), 1))
    }

    /// 归一化坐标随页面顺时针旋转若干个 90°（负数为逆时针）
    func rotatedClockwise(quarterTurns: Int) -> CGPoint {
        var p = self
        for _ in 0..<(((quarterTurns % 4) + 4) % 4) {
            p = CGPoint(x: 1 - p.y, y: p.x)
        }
        return p
    }
}
