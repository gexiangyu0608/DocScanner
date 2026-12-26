import CoreImage
import CoreImage.CIFilterBuiltins
import CoreGraphics
import Foundation

/// 文档增强：先估计每处纸面的亮度并除掉（去阴影、去偏色），再压深笔迹、推白纸面与背面透字
final class DocumentEnhancer: @unchecked Sendable {
    static let shared = DocumentEnhancer()

    enum Style: CaseIterable {
        /// 纸白、笔迹深，保留红蓝等彩色笔迹
        case color
        /// 同上，但只输出黑白
        case blackAndWhite
        /// 只去阴影并轻微提亮，保留照片层次
        case soft
    }

    /// 不做色彩管理，直接在 sRGB 编码值上计算，与色调映射表保持一致
    private let context = CIContext(options: [.workingColorSpace: NSNull()])
    private let toneCubes: [Style: Data]

    private static let cubeSize = 48

    private init() {
        toneCubes = Dictionary(uniqueKeysWithValues: Style.allCases.map { ($0, Self.makeCube($0)) })
    }

    func enhance(_ cgImage: CGImage, style: Style) -> CGImage? {
        let input = CIImage(cgImage: cgImage)
        let flattened = divideByPaper(input)
        let output = toneMap(style == .soft ? flattened : sharpenStrokes(flattened), style: style)
        let colorSpace = cgImage.colorSpace.flatMap { $0.model == .rgb ? $0 : nil }
            ?? CGColorSpace(name: CGColorSpace.sRGB)!
        return context.createCGImage(output, from: input.extent, format: .RGBA8, colorSpace: colorSpace)
    }

    // MARK: - 步骤

    /// 在缩小图上抹掉笔迹得到纸面亮度，再用原图除以它
    private func divideByPaper(_ input: CIImage) -> CIImage {
        let scale = min(1, 400 / max(input.extent.width, input.extent.height))
        let small = input.clampedToExtent()
            .applyingFilter("CILanczosScaleTransform", parameters: ["inputScale": scale])

        let dilate = CIFilter.morphologyMaximum()
        dilate.inputImage = small
        dilate.radius = 5
        let erode = CIFilter.morphologyMinimum()
        erode.inputImage = dilate.outputImage
        erode.radius = 5
        let blur = CIFilter.gaussianBlur()
        blur.inputImage = erode.outputImage
        blur.radius = 6

        guard let paper = blur.outputImage?
            .transformed(by: CGAffineTransform(scaleX: 1 / scale, y: 1 / scale))
            .cropped(to: input.extent) else {
            return input
        }
        let divide = CIFilter.divideBlendMode()
        divide.inputImage = paper
        divide.backgroundImage = input
        return divide.outputImage?.cropped(to: input.extent) ?? input
    }

    /// 只增强细线条（笔迹、横线）；透字较宽且柔和，几乎不受影响
    private func sharpenStrokes(_ image: CIImage) -> CIImage {
        let sharpen = CIFilter.unsharpMask()
        sharpen.inputImage = image.clampedToExtent()
        sharpen.radius = Float(max(image.extent.width, image.extent.height) / 1900 * 3)
        sharpen.intensity = 1.1
        return sharpen.outputImage?.cropped(to: image.extent) ?? image
    }

    private func toneMap(_ image: CIImage, style: Style) -> CIImage {
        let cube = CIFilter.colorCube()
        cube.inputImage = image
        cube.cubeDimension = Float(Self.cubeSize)
        cube.cubeData = toneCubes[style] ?? Data()
        return cube.outputImage ?? image
    }

    // MARK: - 色调映射表

    private static func makeCube(_ style: Style) -> Data {
        var values: [Float] = []
        values.reserveCapacity(cubeSize * cubeSize * cubeSize * 4)
        let last = Float(cubeSize - 1)
        for b in 0..<cubeSize {
            for g in 0..<cubeSize {
                for r in 0..<cubeSize {
                    let out = tone(SIMD3(Float(r) / last, Float(g) / last, Float(b) / last), style: style)
                    values.append(contentsOf: [out.x, out.y, out.z, 1])
                }
            }
        }
        return values.withUnsafeBytes { Data($0) }
    }

    /// 输入为除掉光照后的颜色（纸面约为 1）
    private static func tone(_ c: SIMD3<Float>, style: Style) -> SIMD3<Float> {
        let luma = 0.299 * c.x + 0.587 * c.y + 0.114 * c.z
        if style == .soft {
            // 0.05~0.96 拉伸到全范围，颜色按比例保留
            return ((c - 0.05) / 0.91).clamped(lowerBound: .zero, upperBound: .one)
        }

        let low = c.min(), chroma = c.max() - low
        // 一半看亮度、一半看最暗通道，让浅色的彩色笔迹也算作笔迹
        let level = 0.5 * luma + 0.5 * low
        let paper = pow(min(max((level - 0.45) / (0.90 - 0.45), 0), 1), 1.3)
        guard style == .color else { return SIMD3(repeating: paper) }

        // 笔迹颜色：红色保持鲜明，蓝色压成深蓝，偏色很弱的归为黑色
        let saturation = smoothstep(chroma, 0.10, 0.30)
        let redness = smoothstep(c.x - c.z, 0.08, 0.25)
        var hue = (c - low) / max(chroma, 0.001)
        hue.z = min(hue.z, hue.z * (1 - redness) + hue.y * redness)
        let ink = hue * (saturation * (0.32 + 0.42 * redness))
        return (SIMD3(repeating: paper) + (1 - paper) * ink).clamped(lowerBound: .zero, upperBound: .one)
    }

    private static func smoothstep(_ x: Float, _ a: Float, _ b: Float) -> Float {
        let t = min(max((x - a) / (b - a), 0), 1)
        return t * t * (3 - 2 * t)
    }
}
