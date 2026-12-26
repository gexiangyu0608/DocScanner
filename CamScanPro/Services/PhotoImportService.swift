import PhotosUI
import SwiftUI

/// 相册导入：保存原图，并在能确定画面里有纸张时自动切边
enum PhotoImportService {
    struct ImportedPage: Sendable {
        let fileName: String
        /// nil 表示没有识别到纸张，保留整张图片
        let crop: PageQuad?
    }

    /// 在后台逐张处理，避免多张大图同时占用内存；读取失败的图片会被跳过
    static func importPages(
        from items: [PhotosPickerItem],
        onProgress: @MainActor @Sendable (Int) -> Void
    ) async -> [ImportedPage] {
        var pages: [ImportedPage] = []
        for (index, item) in items.enumerated() {
            await onProgress(index + 1)
            if let data = try? await item.loadTransferable(type: Data.self),
               let page = await importPage(from: data) {
                pages.append(page)
            }
        }
        return pages
    }

    static func importPage(from data: Data) async -> ImportedPage? {
        // 四角坐标以方向归正后的图片为准，与保存到沙盒的原图一致
        guard let image = UIImage(data: data)?.normalizedOrientation(),
              let fileName = ImageStorageService.shared.savePageImage(image) else {
            return nil
        }
        var crop: PageQuad?
        if let cgImage = image.cgImage {
            crop = await DocumentEdgeDetector.detect(in: cgImage, onlyIfConfident: true)
        }
        return ImportedPage(fileName: fileName, crop: crop)
    }
}

/// 批量处理图片（导入、保存到相册）的进度
struct PhotoBatchProgress: Equatable {
    let title: String
    var current: Int
    let total: Int
}

extension View {
    /// 处理期间盖住界面并显示进度，防止重复操作
    func photoBatchOverlay(_ progress: PhotoBatchProgress?) -> some View {
        overlay {
            if let progress {
                ZStack {
                    Color.black.opacity(0.25).ignoresSafeArea()
                    ProgressView("\(progress.title) \(progress.current)/\(progress.total)")
                        .padding(24)
                        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16))
                }
            }
        }
    }
}
