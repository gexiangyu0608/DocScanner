import SwiftUI

/// 启动页：扫描线扫过纸面，字迹由淡变清
struct SplashView: View {
    let onFinish: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var progress: CGFloat = 0

    // 与 App 图标一致的黑白灰
    private static let paper = Color(white: 0.92)
    private static let title = Color(white: 0.35)
    private static let ink = Color(white: 0.16)
    private let paperSize = CGSize(width: 104, height: 144)

    var body: some View {
        ZStack {
            // 与 LaunchScreen.storyboard 同色，衔接时不会闪烁
            Color.black.ignoresSafeArea()

            VStack(spacing: 36) {
                mark
                VStack(spacing: 8) {
                    Text("文档扫描")
                        .font(.largeTitle.bold())
                    Text("拍照即成文档")
                        .font(.body)
                        .opacity(0.85)
                }
                .foregroundStyle(.white)
            }
            .padding()
        }
        .overlay(alignment: .bottom) {
            Text("Created By Joker Ge")
                .font(.footnote)
                .foregroundStyle(.white.opacity(0.85))
                .padding(.bottom, 24)
        }
        .accessibilityElement(children: .combine)
        .task {
            if reduceMotion {
                progress = 1
            } else {
                withAnimation(.easeInOut(duration: 0.85).delay(0.1)) { progress = 1 }
            }
            try? await Task.sleep(for: .milliseconds(1100))
            onFinish()
        }
    }

    private var mark: some View {
        ZStack(alignment: .top) {
            PaperArt(paper: Self.paper, title: Self.title, ink: Self.ink, inkOpacity: 0.25)
            PaperArt(paper: Self.paper, title: Self.title, ink: Self.ink)
                .mask(alignment: .top) {
                    Rectangle().frame(height: paperSize.height * progress)
                }
            Capsule()
                .fill(.white)
                .frame(width: paperSize.width + 36, height: 3)
                .shadow(color: .white.opacity(0.9), radius: 6)
                .offset(y: paperSize.height * progress - 1.5)
                .opacity(progress < 1 ? 1 : 0)
        }
        .frame(width: paperSize.width, height: paperSize.height)
        .padding(20)
        .overlay {
            ScanFrame(length: 26)
                .stroke(Color(white: 0.78), style: StrokeStyle(lineWidth: 5, lineCap: .round, lineJoin: .round))
        }
        .accessibilityHidden(true)
    }
}

/// 示意用的一页文档
struct PaperArt: View {
    var paper: Color = .white
    var title: Color = .accentColor
    var ink = Color(red: 0.13, green: 0.17, blue: 0.26)
    var inkOpacity: Double = 1

    private static let lineWidths: [CGFloat] = [0.46, 0.74, 0.66, 0.74, 0.54, 0.70, 0.38]

    var body: some View {
        GeometryReader { proxy in
            let width = proxy.size.width
            VStack(alignment: .leading, spacing: width * 0.085) {
                ForEach(Self.lineWidths.indices, id: \.self) { index in
                    Capsule()
                        .fill(index == 0 ? title : ink)
                        .frame(width: width * Self.lineWidths[index], height: width * (index == 0 ? 0.07 : 0.045))
                }
            }
            .opacity(inkOpacity)
            .padding(width * 0.13)
            .frame(width: width, height: proxy.size.height, alignment: .topLeading)
            .background(paper, in: RoundedRectangle(cornerRadius: width * 0.05))
        }
    }
}

/// 取景框的四个直角
struct ScanFrame: Shape {
    var length: CGFloat

    func path(in rect: CGRect) -> Path {
        var path = Path()
        let corners: [(CGPoint, CGFloat, CGFloat)] = [
            (CGPoint(x: rect.minX, y: rect.minY), 1, 1),
            (CGPoint(x: rect.maxX, y: rect.minY), -1, 1),
            (CGPoint(x: rect.maxX, y: rect.maxY), -1, -1),
            (CGPoint(x: rect.minX, y: rect.maxY), 1, -1)
        ]
        for (corner, dx, dy) in corners {
            path.move(to: CGPoint(x: corner.x + dx * length, y: corner.y))
            path.addLine(to: corner)
            path.addLine(to: CGPoint(x: corner.x, y: corner.y + dy * length))
        }
        return path
    }
}

#Preview {
    SplashView {}
}
