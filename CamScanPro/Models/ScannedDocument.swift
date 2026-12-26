import Foundation
import SwiftData

/// 扫描文档聚合根
@Model
final class ScannedDocument {
    var id: UUID
    var title: String
    var categoryRawValue: String
    var createdAt: Date
    var updatedAt: Date

    @Relationship(deleteRule: .cascade, inverse: \ScannedPage.document)
    var pages: [ScannedPage]

    init(
        id: UUID = UUID(),
        title: String,
        category: DocumentCategory = .general,
        createdAt: Date = Date(),
        updatedAt: Date = Date(),
        pages: [ScannedPage] = []
    ) {
        self.id = id
        self.title = title
        self.categoryRawValue = category.rawValue
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.pages = pages
    }

    var category: DocumentCategory {
        get { DocumentCategory(rawValue: categoryRawValue) ?? .general }
        set { categoryRawValue = newValue.rawValue }
    }

    var sortedPages: [ScannedPage] {
        pages.sorted { $0.pageIndex < $1.pageIndex }
    }
}

/// 已保存的可复用手写签名
@Model
final class SavedSignature {
    var id: UUID
    var name: String
    var imageFileName: String
    var createdAt: Date

    init(
        id: UUID = UUID(),
        name: String = "我的签名",
        imageFileName: String,
        createdAt: Date = Date()
    ) {
        self.id = id
        self.name = name
        self.imageFileName = imageFileName
        self.createdAt = createdAt
    }
}
