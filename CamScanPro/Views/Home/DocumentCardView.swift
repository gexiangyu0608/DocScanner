import SwiftUI

/// 首页文档列表卡片
struct DocumentCardView: View {
    let document: ScannedDocument
    @State private var coverImage: UIImage?

    var body: some View {
        HStack(spacing: 14) {
            ZStack {
                RoundedRectangle(cornerRadius: 10)
                    .fill(Color(.tertiarySystemFill))
                    .frame(width: 62, height: 82)

                if let coverImage {
                    Image(uiImage: coverImage)
                        .resizable()
                        .scaledToFill()
                        .frame(width: 62, height: 82)
                        .clipShape(RoundedRectangle(cornerRadius: 10))
                } else {
                    Image(systemName: document.category.badgeIcon)
                        .font(.title2)
                        .foregroundStyle(.secondary)
                }
            }

            VStack(alignment: .leading, spacing: 6) {
                Text(document.title)
                    .font(.headline)
                    .lineLimit(1)

                HStack(spacing: 8) {
                    Label(document.category.displayName, systemImage: document.category.badgeIcon)
                        .font(.caption2.weight(.medium))
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3)
                        .background(
                            document.category == .idCard
                                ? Color.orange.opacity(0.16)
                                : Color.accentColor.opacity(0.14)
                        )
                        .foregroundStyle(document.category == .idCard ? .orange : .accentColor)
                        .clipShape(Capsule())

                    Text("\(document.pages.count) 页")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Text(document.updatedAt.formatted(date: .abbreviated, time: .shortened))
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
            }

            Spacer()
        }
        .padding(.vertical, 4)
        .task(id: coverPage) {
            guard let coverPage else {
                coverImage = nil
                return
            }
            let rendered = await ImageFilterService.shared.renderThumbnail(for: coverPage, maxPixelSize: 400)
            if let rendered, !Task.isCancelled {
                coverImage = rendered
            }
        }
    }

    private var coverPage: PageSnapshot? {
        document.sortedPages.first.map(PageSnapshot.init)
    }
}
