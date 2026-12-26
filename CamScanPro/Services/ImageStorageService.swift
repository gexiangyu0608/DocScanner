import Foundation
import ImageIO
import Photos
import SwiftData
import UIKit

/// 管理扫描原图、签名透明图的本地沙盒存储
final class ImageStorageService: @unchecked Sendable {
    static let shared = ImageStorageService()

    private let fileManager = FileManager.default
    private let cache = NSCache<NSString, UIImage>()

    private init() {
        // 一张 1200 万像素图片解码后约 48 MB，必须按占用内存而不是张数限制
        cache.totalCostLimit = 150 * 1024 * 1024
        ensureDirectoriesExist()
    }

    private var baseDirectory: URL {
        let docs = fileManager.urls(for: .documentDirectory, in: .userDomainMask).first!
        return docs.appendingPathComponent("CamScanProMedia", isDirectory: true)
    }

    private var pagesDirectory: URL {
        baseDirectory.appendingPathComponent("Pages", isDirectory: true)
    }

    private var signaturesDirectory: URL {
        baseDirectory.appendingPathComponent("Signatures", isDirectory: true)
    }

    private func ensureDirectoriesExist() {
        try? fileManager.createDirectory(at: pagesDirectory, withIntermediateDirectories: true)
        try? fileManager.createDirectory(at: signaturesDirectory, withIntermediateDirectories: true)
    }

    // MARK: - 扫描页面图片

    @discardableResult
    func savePageImage(_ image: UIImage, compressionQuality: CGFloat = 0.88) -> String? {
        ensureDirectoriesExist()
        let normalized = image.normalizedOrientation()
        guard let data = normalized.jpegData(compressionQuality: compressionQuality) else {
            return nil
        }
        let fileName = "page_\(UUID().uuidString).jpg"
        let url = pagesDirectory.appendingPathComponent(fileName)
        do {
            try data.write(to: url, options: .atomic)
            return fileName
        } catch {
            return nil
        }
    }

    /// - Parameter keepInCache: 批量处理（如导出 PDF）时传 false，避免大图堆积
    func loadPageImage(named fileName: String, keepInCache: Bool = true) -> UIImage? {
        if let cached = cache.object(forKey: fileName as NSString) {
            return cached
        }
        let url = pagesDirectory.appendingPathComponent(fileName)
        guard let data = try? Data(contentsOf: url),
              let image = UIImage(data: data) else {
            return nil
        }
        if keepInCache {
            cache.setObject(image, forKey: fileName as NSString, cost: image.decodedByteCount)
        }
        return image
    }

    /// 直接从文件解码小尺寸图片，不经过全尺寸位图，也不占用大图缓存
    func loadPageThumbnail(named fileName: String, maxPixelSize: Int) -> UIImage? {
        let url = pagesDirectory.appendingPathComponent(fileName)
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixelSize
        ]
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let cgImage = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else {
            return nil
        }
        return UIImage(cgImage: cgImage)
    }

    func deletePageImage(named fileName: String) {
        cache.removeObject(forKey: fileName as NSString)
        let url = pagesDirectory.appendingPathComponent(fileName)
        try? fileManager.removeItem(at: url)
    }

    // MARK: - 手写签名图片（保留透明通道 PNG）

    @discardableResult
    func saveSignatureImage(_ image: UIImage) -> String? {
        ensureDirectoriesExist()
        guard let data = image.pngData() else { return nil }
        let fileName = "sig_\(UUID().uuidString).png"
        let url = signaturesDirectory.appendingPathComponent(fileName)
        do {
            try data.write(to: url, options: .atomic)
            cache.setObject(image, forKey: fileName as NSString, cost: image.decodedByteCount)
            return fileName
        } catch {
            return nil
        }
    }

    func loadSignatureImage(named fileName: String) -> UIImage? {
        if let cached = cache.object(forKey: fileName as NSString) {
            return cached
        }
        let url = signaturesDirectory.appendingPathComponent(fileName)
        guard let data = try? Data(contentsOf: url),
              let image = UIImage(data: data) else {
            return nil
        }
        cache.setObject(image, forKey: fileName as NSString, cost: image.decodedByteCount)
        return image
    }

    func deleteSignatureImage(named fileName: String) {
        cache.removeObject(forKey: fileName as NSString)
        let url = signaturesDirectory.appendingPathComponent(fileName)
        try? fileManager.removeItem(at: url)
    }
}

extension UIImage {
    /// 解码后的大致内存占用（每像素 4 字节）
    var decodedByteCount: Int {
        Int(size.width * scale * size.height * scale) * 4
    }

    /// 将相机拍摄的 EXIF 旋转方向烘焙进像素数据，防止 CoreImage 或导出时方向错乱
    func normalizedOrientation() -> UIImage {
        if imageOrientation == .up { return self }
        // 必须沿用图片自身的 scale：默认值是屏幕倍率（2x/3x），会把像素数放大 4~9 倍
        let format = UIGraphicsImageRendererFormat()
        format.scale = scale
        let renderer = UIGraphicsImageRenderer(size: size, format: format)
        return renderer.image { _ in
            draw(in: CGRect(origin: .zero, size: size))
        }
    }
}

extension ModelContext {
    /// 删除不再被签名库或任何页面批注引用的签名图片；仍在使用的会保留。
    /// 请在相关记录删除并保存之后调用。
    func deleteUnusedSignatureImages(named candidates: Set<String>) {
        guard !candidates.isEmpty,
              let signatures = try? fetch(FetchDescriptor<SavedSignature>()),
              let pages = try? fetch(FetchDescriptor<ScannedPage>()) else {
            return // 无法确认引用关系时宁可保留文件
        }
        var inUse = Set(signatures.map(\.imageFileName))
        for page in pages {
            inUse.formUnion(page.annotations.signatureImageNames)
        }
        for name in candidates.subtracting(inUse) {
            ImageStorageService.shared.deleteSignatureImage(named: name)
        }
    }
}

/// 写入系统相册，并如实返回结果
enum PhotoLibrarySaver {
    enum Outcome: Sendable {
        case saved
        case permissionDenied
        case failed
    }

    static func save(_ image: UIImage) async -> Outcome {
        let status = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
        guard status == .authorized || status == .limited else { return .permissionDenied }
        do {
            try await PHPhotoLibrary.shared().performChanges {
                _ = PHAssetChangeRequest.creationRequestForAsset(from: image)
            }
            return .saved
        } catch {
            return .failed
        }
    }

    /// 按页序逐张渲染并保存，返回成功张数；没有相册权限时返回 nil
    static func save(
        pages: [PageSnapshot],
        onProgress: @MainActor @Sendable (Int) -> Void
    ) async -> Int? {
        var savedCount = 0
        for (index, page) in pages.enumerated() {
            await onProgress(index + 1)
            guard let image = autoreleasepool(invoking: { ImageFilterService.shared.renderFinalPage(page) }) else {
                continue
            }
            switch await save(image) {
            case .saved: savedCount += 1
            case .permissionDenied: return nil
            case .failed: break
            }
        }
        return savedCount
    }
}
