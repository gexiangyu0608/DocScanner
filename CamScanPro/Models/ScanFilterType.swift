import Foundation

/// 扫描文档的图像增强滤镜类型
enum ScanFilterType: String, Codable, CaseIterable, Identifiable, Sendable {
    case original = "original"
    case enhanced = "enhanced"
    case blackAndWhite = "blackAndWhite"
    case grayscale = "grayscale"
    case lighten = "lighten"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .original: return "原图"
        case .enhanced: return "智能增强"
        case .blackAndWhite: return "黑白文档"
        case .grayscale: return "柔和灰度"
        case .lighten: return "提亮去阴影"
        }
    }

    var systemImage: String {
        switch self {
        case .original: return "photo"
        case .enhanced: return "wand.and.stars"
        case .blackAndWhite: return "circle.lefthalf.filled"
        case .grayscale: return "square.stack.3d.down.forward"
        case .lighten: return "sun.max"
        }
    }
}

/// 文档分类
enum DocumentCategory: String, Codable, CaseIterable, Identifiable, Sendable {
    case general = "general"
    case idCard = "idCard"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .general: return "文档"
        case .idCard: return "证件"
        }
    }

    var badgeIcon: String {
        switch self {
        case .general: return "doc.text.fill"
        case .idCard: return "person.text.rectangle.fill"
        }
    }
}
