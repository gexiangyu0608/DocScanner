import Foundation
import PDFKit
import UIKit

/// 将多页扫描文档导出为高质量标准 A4 PDF 文件
enum PDFExportService {
    /// 标准 A4 尺寸（72 DPI 下的点数）
    static let a4PageSize = CGSize(width: 595.2, height: 841.8)
    /// 嵌入图片的长边上限，约合 A4 上 210 DPI，打印足够清晰
    private static let maxPixelLength: CGFloat = 2400
    private static let jpegQuality: CGFloat = 0.85

    /// 将已按顺序排列的页面导出为 PDF，返回临时文件 URL
    /// 逐页加载、渲染、写入，内存占用不随页数增长
    static func exportPDF(title: String, pages: [PageSnapshot]) -> URL? {
        guard !pages.isEmpty else { return nil }
        let fileName = sanitizedFileName(title)
        let format = UIGraphicsPDFRendererFormat()
        format.documentInfo = [
            kCGPDFContextCreator as String: "文档扫描",
            kCGPDFContextTitle as String: fileName
        ]

        let outputURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("\(fileName)_\(Int(Date().timeIntervalSince1970)).pdf")
        let renderer = UIGraphicsPDFRenderer(
            bounds: CGRect(origin: .zero, size: a4PageSize),
            format: format
        )

        var writtenPages = 0
        do {
            try renderer.writePDF(to: outputURL) { context in
                for page in pages {
                    autoreleasepool {
                        guard let image = ImageFilterService.shared.renderFinalPage(page) else { return }
                        draw(image, in: context)
                        writtenPages += 1
                    }
                }
            }
        } catch {
            return nil
        }
        guard writtenPages > 0 else {
            try? FileManager.default.removeItem(at: outputURL)
            return nil
        }
        return outputURL
    }

    private static func draw(_ image: UIImage, in context: UIGraphicsPDFRendererContext) {
        let isLandscape = image.size.width > image.size.height
        let pageBounds = isLandscape
            ? CGRect(x: 0, y: 0, width: a4PageSize.height, height: a4PageSize.width)
            : CGRect(origin: .zero, size: a4PageSize)
        context.beginPage(withBounds: pageBounds, pageInfo: [:])

        // 白色纸张底色
        UIColor.white.setFill()
        context.fill(pageBounds)

        // 等比居中适配页面（保留轻微白边）
        let rect = aspectFitRect(for: image.size, inside: pageBounds.insetBy(dx: 12, dy: 12))
        guard let compressed = compressedImage(image) else {
            image.draw(in: rect)
            return
        }
        let cg = context.cgContext
        cg.saveGState()
        cg.translateBy(x: rect.minX, y: rect.maxY)
        cg.scaleBy(x: 1, y: -1)
        cg.draw(compressed, in: CGRect(origin: .zero, size: rect.size))
        cg.restoreGState()
    }

    /// 压成 JPEG 后原样嵌入 PDF；直接绘制位图会无损存储，体积大好几倍
    private static func compressedImage(_ image: UIImage) -> CGImage? {
        let pixelSize = CGSize(width: image.size.width * image.scale, height: image.size.height * image.scale)
        let ratio = min(1, maxPixelLength / max(pixelSize.width, pixelSize.height, 1))
        var source = image
        if ratio < 1 {
            let target = CGSize(
                width: (pixelSize.width * ratio).rounded(),
                height: (pixelSize.height * ratio).rounded()
            )
            let format = UIGraphicsImageRendererFormat()
            format.scale = 1
            format.opaque = true
            source = UIGraphicsImageRenderer(size: target, format: format).image { _ in
                image.draw(in: CGRect(origin: .zero, size: target))
            }
        }
        guard let data = source.jpegData(compressionQuality: jpegQuality),
              let provider = CGDataProvider(data: data as CFData) else {
            return nil
        }
        return CGImage(
            jpegDataProviderSource: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent
        )
    }

    private static func aspectFitRect(for imageSize: CGSize, inside container: CGRect) -> CGRect {
        guard imageSize.width > 0, imageSize.height > 0 else { return container }
        let widthRatio = container.width / imageSize.width
        let heightRatio = container.height / imageSize.height
        let scale = min(widthRatio, heightRatio)
        let width = imageSize.width * scale
        let height = imageSize.height * scale
        return CGRect(
            x: container.midX - width / 2,
            y: container.midY - height / 2,
            width: width,
            height: height
        )
    }

    private static func sanitizedFileName(_ raw: String) -> String {
        let invalid = CharacterSet(charactersIn: "/:\\?%*|\"<>")
        let cleaned = raw.components(separatedBy: invalid).joined(separator: "_")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return cleaned.isEmpty ? "扫描文档" : cleaned
    }
}
