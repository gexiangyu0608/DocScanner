import Foundation
import SwiftData

/// 扫描文档中的单页数据
@Model
final class ScannedPage {
    var id: UUID
    var pageIndex: Int
    /// 存储在沙盒中的原始图片文件名
    var imageFileName: String
    /// 滤镜类型（存储 rawValue 保证 SwiftData 兼容）
    var filterRawValue: String
    /// 顺时针旋转角度（0, 90, 180, 270）
    var rotationDegrees: Int
    /// JSON 序列化的 [PageAnnotation]
    var annotationsData: Data?
    /// JSON 序列化的 PageQuad；nil 表示未裁剪
    var cropData: Data?
    var createdAt: Date

    var document: ScannedDocument?

    init(
        id: UUID = UUID(),
        pageIndex: Int,
        imageFileName: String,
        filter: ScanFilterType = .enhanced,
        rotationDegrees: Int = 0,
        annotations: [PageAnnotation] = [],
        crop: PageQuad? = nil,
        createdAt: Date = Date()
    ) {
        self.id = id
        self.pageIndex = pageIndex
        self.imageFileName = imageFileName
        self.filterRawValue = filter.rawValue
        self.rotationDegrees = rotationDegrees
        self.annotationsData = try? JSONEncoder().encode(annotations)
        self.cropData = crop.flatMap { try? JSONEncoder().encode($0) }
        self.createdAt = createdAt
    }

    var filter: ScanFilterType {
        get { ScanFilterType(rawValue: filterRawValue) ?? .original }
        set { filterRawValue = newValue.rawValue }
    }

    var crop: PageQuad? {
        get {
            guard let cropData,
                  let quad = try? JSONDecoder().decode(PageQuad.self, from: cropData),
                  quad.isValid else { return nil }
            return quad
        }
        set { cropData = newValue.flatMap { try? JSONEncoder().encode($0) } }
    }

    var annotations: [PageAnnotation] {
        get {
            guard let data = annotationsData else { return [] }
            return (try? JSONDecoder().decode([PageAnnotation].self, from: data)) ?? []
        }
        set {
            annotationsData = try? JSONEncoder().encode(newValue)
        }
    }
}

/// 渲染单页所需数据的值类型快照，可安全传到后台线程，也用于判断是否需要重新渲染
struct PageSnapshot: Equatable, Sendable {
    let imageFileName: String
    let crop: PageQuad?
    let filter: ScanFilterType
    let rotationDegrees: Int
    let annotations: [PageAnnotation]

    init(_ page: ScannedPage) {
        imageFileName = page.imageFileName
        crop = page.crop
        filter = page.filter
        rotationDegrees = page.rotationDegrees
        annotations = page.annotations
    }
}
