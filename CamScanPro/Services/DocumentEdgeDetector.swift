import Accelerate
import CoreGraphics
import Foundation
import Vision

/// 在照片中自动识别纸张的四个角
enum DocumentEdgeDetector {
    /// 在后台识别；没有找到可用的四边形时返回 nil
    /// - Parameter onlyIfConfident: 导入时自动切边传 true：系统不确定画面里有纸张（如风景照）就不切
    static func detect(in cgImage: CGImage, onlyIfConfident: Bool = false) async -> PageQuad? {
        #if targetEnvironment(simulator)
        // 模拟器里的系统识别对任何图片都返回同一个假结果（置信度也不可信），只用自己的边缘算法
        guard let quad = PageEdgeRefiner(cgImage)?.refine(nil) else { return nil }
        return !onlyIfConfident || looksLikePaper(quad, in: cgImage) ? quad : nil
        #else
        let (seed, confidence) = systemQuad(in: cgImage)
        if onlyIfConfident && (seed == nil || confidence < 0.5) { return nil }
        guard let refiner = PageEdgeRefiner(cgImage) else { return seed }
        return refiner.refine(seed) ?? seed
        #endif
    }

    /// 框内多数位置是明亮、接近无色的纸面；实测纸张在 0.6 以上，风景照在 0.1 以下
    private static func looksLikePaper(_ quad: PageQuad, in cgImage: CGImage) -> Bool {
        let side = 160
        var pixels = [UInt8](repeating: 0, count: side * side * 4)
        let drawn = pixels.withUnsafeMutableBytes { buffer -> Bool in
            guard let context = CGContext(
                data: buffer.baseAddress, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4,
                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
            ) else { return false }
            context.draw(cgImage, in: CGRect(x: 0, y: 0, width: side, height: side))
            return true
        }
        guard drawn else { return false }

        var paper = 0, total = 0
        for row in 1..<40 {
            for column in 1..<40 {
                guard let point = quad.imagePoint(
                    fromPage: CGPoint(x: Double(column) / 40, y: Double(row) / 40)
                ) else { continue }
                let x = min(max(Int(point.x * CGFloat(side)), 0), side - 1)
                let y = min(max(Int(point.y * CGFloat(side)), 0), side - 1)
                let rgb = pixels[((y * side + x) * 4)..<((y * side + x) * 4 + 3)].map(Int.init)
                let high = rgb.max() ?? 0, low = rgb.min() ?? 0
                total += 1
                if high > 90, (high - low) * 100 < high * 22 { paper += 1 }
            }
        }
        return total > 0 && Double(paper) / Double(total) > 0.35
    }

    /// 系统文档识别：单张纸很准，但会把叠在一起的几张纸当成一张
    private static func systemQuad(in cgImage: CGImage) -> (quad: PageQuad?, confidence: Float) {
        let request = VNDetectDocumentSegmentationRequest()
        guard (try? VNImageRequestHandler(cgImage: cgImage).perform([request])) != nil,
              let result = request.results?.first else {
            return (nil, 0)
        }
        // Vision 的原点在左下角
        func flipped(_ p: CGPoint) -> CGPoint { CGPoint(x: p.x, y: 1 - p.y) }
        let quad = PageQuad(
            topLeft: flipped(result.topLeft),
            topRight: flipped(result.topRight),
            bottomRight: flipped(result.bottomRight),
            bottomLeft: flipped(result.bottomLeft)
        )
        return (quad.isValid ? quad : nil, result.confidence)
    }
}

/// 逐边修正四边形，用于区分叠放的纸张。
/// 1. 有明暗落差的边（阴影、深色桌面）直接按落差定位；
/// 2. 白纸压白纸没有落差，则找"外侧笔迹被截断、内侧空白"的位置，即上层纸的边缘。
private struct PageEdgeRefiner {
    private typealias Side = (start: CGPoint, end: CGPoint)

    private struct Evidence {
        /// 边两侧的明暗落差（多数位置都要有）
        var step: Double
        /// 边线上、紧邻内侧、紧邻外侧有笔迹的比例
        var onLine: Double
        var inside: Double
        var outside: Double
    }

    private static let longSide: CGFloat = 640
    private static let strongStep = 12.0

    private let width: Int
    private let height: Int
    private let gray: [UInt8]
    private let ink: [Bool]

    init?(_ image: CGImage) {
        let scale = min(1, Self.longSide / CGFloat(max(image.width, image.height)))
        let w = Int((CGFloat(image.width) * scale).rounded())
        let h = Int((CGFloat(image.height) * scale).rounded())
        guard w > 60, h > 60 else { return nil }

        var pixels = [UInt8](repeating: 0, count: w * h)
        let drawn = pixels.withUnsafeMutableBytes { buffer -> Bool in
            guard let context = CGContext(
                data: buffer.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w,
                space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue
            ) else { return false }
            context.interpolationQuality = .high
            context.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
            return true
        }
        guard drawn else { return nil }

        // 抹掉笔迹得到纸面亮度，比纸面暗 10% 以上的像素视为笔迹
        var paper = pixels
        for pass in 0..<3 {
            var source = paper
            source.withUnsafeMutableBytes { src in
                paper.withUnsafeMutableBytes { dst in
                    var s = vImage_Buffer(data: src.baseAddress, height: vImagePixelCount(h), width: vImagePixelCount(w), rowBytes: w)
                    var d = vImage_Buffer(data: dst.baseAddress, height: vImagePixelCount(h), width: vImagePixelCount(w), rowBytes: w)
                    let edge = vImage_Flags(kvImageEdgeExtend)
                    switch pass {
                    case 0: vImageMax_Planar8(&s, &d, nil, 0, 0, 13, 13, vImage_Flags(kvImageNoFlags))
                    case 1: vImageMin_Planar8(&s, &d, nil, 0, 0, 13, 13, vImage_Flags(kvImageNoFlags))
                    default: vImageBoxConvolve_Planar8(&s, &d, nil, 0, 0, 15, 15, 0, edge)
                    }
                }
            }
        }
        width = w
        height = h
        gray = pixels
        ink = zip(pixels, paper).map { Double($0) < Double($1) * 0.90 }
    }

    func refine(_ seed: PageQuad?) -> PageQuad? {
        let corners = (seed ?? .full).corners.map { CGPoint(x: $0.x * CGFloat(width), y: $0.y * CGFloat(height)) }
        // 上、右、下、左，顺时针
        var sides: [Side] = (0..<4).map { (corners[$0], corners[($0 + 1) % 4]) }
        let short = Double(min(width, height))
        var weak: [Int] = []

        for i in 0..<4 {
            // 原来的边附近就有明显落差时只微调，避免跳到页面内部的图框上
            let near = Int(short * 0.03)
            var found = search(sides[i], from: -near, through: near) { $0.step }
            if found.evidence.step < Self.strongStep {
                found = search(sides[i], from: -near, through: Int(short * 0.22)) { $0.step }
            }
            if found.evidence.step >= Self.strongStep {
                sides[i] = found.side
            } else {
                weak.append(i)
            }
        }
        var inferred: Set<Int> = []
        for round in 0..<2 {
            for i in weak.reversed() {
                guard let trimmed = trimmedSide(i, of: sides) else { continue }
                let opposite = sides[(i + 2) % 4]
                let found = search(
                    trimmed,
                    from: round == 0 ? -Int(short * 0.05) : -12,
                    through: round == 0 ? Int(short * 0.2) : 12
                ) { evidence, side, offset in
                    // 外侧整条都是笔迹说明那是一条平行的横线，不是被截断的内容
                    guard evidence.outside < 0.6 else { return -9 }
                    return min(evidence.outside, 0.2) - 3 * evidence.onLine - 2 * evidence.inside
                        - 0.5 * offset / (short * 0.2) // 线索相近时取靠外的
                        - Self.angle(between: side, and: opposite)
                }
                let e = found.evidence
                if e.outside > 0.04, e.onLine < 0.05, e.inside < 0.1 {
                    sides[i] = found.side
                    inferred.insert(i)
                }
            }
        }
        // 系统没识别到时，四条边都要有线索才算找到纸张
        if seed == nil && inferred.count < weak.count { return nil }
        // 推断出来的边向外推到旁边纸张的笔迹为止，避免切到本页靠边的字
        for i in inferred {
            if let trimmed = trimmedSide(i, of: sides) { sides[i] = expanded(trimmed) }
        }

        let points = (0..<4).compactMap { intersection(sides[($0 + 3) % 4], sides[$0]) }
        guard points.count == 4 else { return nil }
        let unit = points.map { CGPoint(x: $0.x / CGFloat(width), y: $0.y / CGFloat(height)) }
        guard unit.allSatisfy({ (-0.1...1.1).contains($0.x) && (-0.1...1.1).contains($0.y) }) else { return nil }
        let quad = PageQuad(topLeft: unit[0], topRight: unit[1], bottomRight: unit[2], bottomLeft: unit[3])
        return quad.isValid ? quad : nil
    }

    // MARK: - 搜索

    private func search(
        _ side: Side, from: Int, through: Int, score: (Evidence) -> Double
    ) -> (side: Side, evidence: Evidence) {
        search(side, from: from, through: through) { evidence, _, _ in score(evidence) }
    }

    /// 两个端点分别沿法线移动，先粗后细，返回得分最高的位置。正方向为页面内侧
    private func search(
        _ side: Side, from: Int, through: Int, score: (Evidence, Side, Double) -> Double
    ) -> (side: Side, evidence: Evidence) {
        var best = (u: 0, v: 0, score: -Double.infinity, evidence: evidence(along: side))
        func consider(_ u: Int, _ v: Int) {
            let candidate = offset(side, start: CGFloat(u), end: CGFloat(v))
            let found = evidence(along: candidate)
            let value = score(found, candidate, Double(u + v) / 2)
            if value > best.score { best = (u, v, value, found) }
        }
        let coarse = max(2, min(4, (through - from) / 12))
        for u in stride(from: from, through: through, by: coarse) {
            for v in stride(from: from, through: through, by: coarse) { consider(u, v) }
        }
        let center = best
        for u in (center.u - coarse)...(center.u + coarse) {
            for v in (center.v - coarse)...(center.v + coarse) { consider(u, v) }
        }
        return (offset(side, start: CGFloat(best.u), end: CGFloat(best.v)), best.evidence)
    }

    /// 两端交替外移，直到边线碰到笔迹
    private func expanded(_ side: Side) -> Side {
        var side = side
        var canMove = [true, true]
        for _ in 0..<16 where canMove.contains(true) {
            for end in 0..<2 where canMove[end] {
                let moved = offset(side, start: end == 0 ? -1 : 0, end: end == 1 ? -1 : 0)
                if evidence(along: moved).onLine <= 0.01 {
                    side = moved
                } else {
                    canMove[end] = false
                }
            }
        }
        return side
    }

    private func evidence(along side: Side) -> Evidence {
        let count = 100
        let n = normal(side)
        var steps: [Int] = []
        steps.reserveCapacity(count)
        var on = 0, inside = 0, outside = 0
        for i in 0..<count {
            let t = 0.06 + 0.88 * CGFloat(i) / CGFloat(count - 1)
            let x = side.start.x + (side.end.x - side.start.x) * t
            let y = side.start.y + (side.end.y - side.start.y) * t
            func index(_ d: Int) -> Int {
                let px = min(max(Int((x + n.x * CGFloat(d)).rounded()), 0), width - 1)
                let py = min(max(Int((y + n.y * CGFloat(d)).rounded()), 0), height - 1)
                return py * width + px
            }
            var difference = 0
            for d in 3...6 { difference += Int(gray[index(d)]) - Int(gray[index(-d)]) }
            steps.append(abs(difference))
            if (-1...1).contains(where: { ink[index($0)] }) { on += 1 }
            if (2...7).contains(where: { ink[index($0)] }) { inside += 1 }
            if (2...7).contains(where: { ink[index(-$0)] }) { outside += 1 }
        }
        steps.sort()
        return Evidence(
            step: Double(steps[count * 3 / 10]) / 4,
            onLine: Double(on) / Double(count),
            inside: Double(inside) / Double(count),
            outside: Double(outside) / Double(count)
        )
    }

    // MARK: - 几何

    /// 指向页面内侧的单位法线（四边按顺时针排列）
    private func normal(_ side: Side) -> CGPoint {
        let dx = side.end.x - side.start.x, dy = side.end.y - side.start.y
        let length = max(hypot(dx, dy), 0.001)
        return CGPoint(x: -dy / length, y: dx / length)
    }

    private func offset(_ side: Side, start: CGFloat, end: CGFloat) -> Side {
        let n = normal(side)
        return (
            CGPoint(x: side.start.x + n.x * start, y: side.start.y + n.y * start),
            CGPoint(x: side.end.x + n.x * end, y: side.end.y + n.y * end)
        )
    }

    /// 截到与相邻两边相交的长度
    private func trimmedSide(_ i: Int, of sides: [Side]) -> Side? {
        guard let start = intersection(sides[(i + 3) % 4], sides[i]),
              let end = intersection(sides[i], sides[(i + 1) % 4]) else { return nil }
        return (start, end)
    }

    private func intersection(_ a: Side, _ b: Side) -> CGPoint? {
        let d1 = CGPoint(x: a.end.x - a.start.x, y: a.end.y - a.start.y)
        let d2 = CGPoint(x: b.end.x - b.start.x, y: b.end.y - b.start.y)
        let det = d1.x * d2.y - d1.y * d2.x
        guard abs(det) > 0.001 else { return nil }
        let t = ((b.start.x - a.start.x) * d2.y - (b.start.y - a.start.y) * d2.x) / det
        return CGPoint(x: a.start.x + d1.x * t, y: a.start.y + d1.y * t)
    }

    /// 对边之间的夹角（弧度），平行时为 0
    private static func angle(between a: Side, and b: Side) -> Double {
        let first = atan2(Double(a.end.y - a.start.y), Double(a.end.x - a.start.x))
        let second = atan2(Double(b.start.y - b.end.y), Double(b.start.x - b.end.x))
        return abs(atan2(sin(first - second), cos(first - second)))
    }
}
