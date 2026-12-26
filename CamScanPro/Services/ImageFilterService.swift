import CoreImage
import CoreImage.CIFilterBuiltins
import UIKit

/// CoreImage 扫描增强滤镜与批注高清合成渲染引擎
final class ImageFilterService: @unchecked Sendable {
    static let shared = ImageFilterService()

    private let context = CIContext(options: [.useSoftwareRenderer: false])

    private init() {}

    /// 裁剪拉正、应用扫描滤镜并执行顺时针旋转
    func process(image: UIImage, crop: PageQuad?, filter: ScanFilterType, rotationDegrees: Int = 0) -> UIImage {
        let base = self.crop(image: image.normalizedOrientation(), to: crop)
        let filtered = applyFilter(filter, to: base)
        return rotate(image: filtered, degrees: rotationDegrees)
    }

    /// 完整渲染单页：裁剪 + 滤镜 + 旋转 + 叠加所有签名与文字/日期批注（用于最终导出 PDF 或保存图片）
    func renderFinalPage(
        originalImage: UIImage,
        crop: PageQuad?,
        filter: ScanFilterType,
        rotationDegrees: Int,
        annotations: [PageAnnotation]
    ) -> UIImage {
        let processed = process(image: originalImage, crop: crop, filter: filter, rotationDegrees: rotationDegrees)
        guard !annotations.isEmpty else { return processed }
        return composite(annotations: annotations, onto: processed)
    }

    /// 读取原图并渲染整页，供批量导出使用；原图不进缓存，避免大图堆积
    func renderFinalPage(_ page: PageSnapshot) -> UIImage? {
        guard let original = ImageStorageService.shared.loadPageImage(
            named: page.imageFileName,
            keepInCache: false
        ) else {
            return nil
        }
        return renderFinalPage(
            originalImage: original,
            crop: page.crop,
            filter: page.filter,
            rotationDegrees: page.rotationDegrees,
            annotations: page.annotations
        )
    }

    /// 在后台渲染列表/网格用的小尺寸预览（滤镜 + 旋转 + 批注）
    func renderThumbnail(for page: PageSnapshot, maxPixelSize: Int) async -> UIImage? {
        guard !Task.isCancelled,
              let small = ImageStorageService.shared.loadPageThumbnail(
                named: page.imageFileName,
                maxPixelSize: maxPixelSize
              ) else {
            return nil
        }
        return renderFinalPage(
            originalImage: small,
            crop: page.crop,
            filter: page.filter,
            rotationDegrees: page.rotationDegrees,
            annotations: page.annotations
        )
    }

    // MARK: - 裁剪拉正

    /// 裁剪并旋转后页面的像素尺寸（不实际渲染）
    func pageSize(originalSize: CGSize, crop: PageQuad?, rotationDegrees: Int) -> CGSize {
        var size = originalSize
        if let crop {
            let blank = CIImage(color: .white).cropped(to: CGRect(origin: .zero, size: originalSize))
            size = corrected(blank, to: crop)?.extent.integral.size ?? originalSize
        }
        return rotationDegrees % 180 == 0 ? size : CGSize(width: size.height, height: size.width)
    }

    private func crop(image: UIImage, to quad: PageQuad?) -> UIImage {
        guard let quad,
              let input = CIImage(image: image),
              let output = corrected(input, to: quad) else {
            return image
        }
        // 拉正后最外圈像素是半透明的，垫白底以免导出时变成黑边
        let extent = output.extent.integral
        let opaque = output.composited(over: CIImage(color: .white).cropped(to: extent))
        guard let cgImage = context.createCGImage(opaque, from: extent) else { return image }
        return UIImage(cgImage: cgImage, scale: image.scale, orientation: .up)
    }

    private func corrected(_ input: CIImage, to quad: PageQuad) -> CIImage? {
        let extent = input.extent
        // CoreImage 的原点在左下角
        func point(_ p: CGPoint) -> CGPoint {
            CGPoint(x: extent.minX + p.x * extent.width, y: extent.minY + (1 - p.y) * extent.height)
        }
        let correction = CIFilter.perspectiveCorrection()
        correction.inputImage = input
        correction.topLeft = point(quad.topLeft)
        correction.topRight = point(quad.topRight)
        correction.bottomRight = point(quad.bottomRight)
        correction.bottomLeft = point(quad.bottomLeft)
        guard let output = correction.outputImage, !output.extent.isEmpty, !output.extent.isInfinite else {
            return nil
        }
        return output
    }

    // MARK: - CoreImage 滤镜管线

    private func applyFilter(_ filter: ScanFilterType, to image: UIImage) -> UIImage {
        switch filter {
        case .original:
            return image
        case .enhanced:
            return enhance(image, style: .color)
        case .blackAndWhite:
            return enhance(image, style: .blackAndWhite)
        case .lighten:
            return enhance(image, style: .soft)
        case .grayscale:
            return softGrayscale(image)
        }
    }

    private func enhance(_ image: UIImage, style: DocumentEnhancer.Style) -> UIImage {
        guard let input = image.cgImage,
              let output = DocumentEnhancer.shared.enhance(input, style: style) else {
            return image
        }
        return UIImage(cgImage: output, scale: image.scale, orientation: .up)
    }

    /// 柔和灰度：适合保留公章层次与表格灰阶
    private func softGrayscale(_ image: UIImage) -> UIImage {
        guard let input = CIImage(image: image) else { return image }
        let mono = CIFilter.photoEffectMono()
        mono.inputImage = input

        let controls = CIFilter.colorControls()
        controls.inputImage = mono.outputImage ?? input
        controls.contrast = 1.15
        controls.brightness = 0.03

        guard let output = controls.outputImage,
              let cgImage = context.createCGImage(output, from: input.extent) else {
            return image
        }
        return UIImage(cgImage: cgImage, scale: image.scale, orientation: .up)
    }

    // MARK: - 顺时针旋转（0 / 90 / 180 / 270）

    func rotate(image: UIImage, degrees: Int) -> UIImage {
        let normalized = ((degrees % 360) + 360) % 360
        guard normalized != 0 else { return image }

        let radians = CGFloat(normalized) * .pi / 180.0
        let newSize: CGSize = (normalized == 90 || normalized == 270)
            ? CGSize(width: image.size.height, height: image.size.width)
            : image.size

        let format = UIGraphicsImageRendererFormat()
        format.scale = 1.0
        let renderer = UIGraphicsImageRenderer(size: newSize, format: format)
        return renderer.image { ctx in
            ctx.cgContext.translateBy(x: newSize.width / 2, y: newSize.height / 2)
            ctx.cgContext.rotate(by: radians)
            image.draw(in: CGRect(
                x: -image.size.width / 2,
                y: -image.size.height / 2,
                width: image.size.width,
                height: image.size.height
            ))
        }
    }

    // MARK: - 批注合成渲染（与编辑页归一化坐标 1:1 对齐）

    private func composite(annotations: [PageAnnotation], onto image: UIImage) -> UIImage {
        let size = image.size
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1.0
        let renderer = UIGraphicsImageRenderer(size: size, format: format)

        return renderer.image { ctx in
            image.draw(in: CGRect(origin: .zero, size: size))
            let cg = ctx.cgContext

            for item in annotations {
                let center = CGPoint(
                    x: CGFloat(item.normalizedX) * size.width,
                    y: CGFloat(item.normalizedY) * size.height
                )
                let angle = CGFloat(item.rotationDegrees) * .pi / 180.0

                cg.saveGState()
                cg.translateBy(x: center.x, y: center.y)
                cg.rotate(by: angle)

                switch item.kind {
                case .signature:
                    if let name = item.signatureImageName,
                       let sigImage = ImageStorageService.shared.loadSignatureImage(named: name) {
                        let targetWidth = CGFloat(item.normalizedWidth) * size.width
                        let aspect = sigImage.size.height / max(sigImage.size.width, 1)
                        let targetHeight = targetWidth * aspect
                        let rect = CGRect(
                            x: -targetWidth / 2,
                            y: -targetHeight / 2,
                            width: targetWidth,
                            height: targetHeight
                        )
                        sigImage.draw(in: rect)
                    }

                case .text, .date:
                    if let text = item.text, !text.isEmpty {
                        let fontSize = max(14, CGFloat(item.fontScale) * size.width)
                        let font = UIFont.systemFont(ofSize: fontSize, weight: .semibold)
                        let color = UIColor(hex: item.colorHex)
                        let attrs: [NSAttributedString.Key: Any] = [
                            .font: font,
                            .foregroundColor: color
                        ]
                        let nsText = NSString(string: text)
                        let textSize = nsText.size(withAttributes: attrs)
                        let rect = CGRect(
                            x: -textSize.width / 2,
                            y: -textSize.height / 2,
                            width: textSize.width,
                            height: textSize.height
                        )
                        nsText.draw(in: rect, withAttributes: attrs)
                    }
                }

                cg.restoreGState()
            }
        }
    }
}
