import SwiftUI

/// 应用根视图：启动页（每次冷启动）→ 引导页（仅首次）→ 首页
struct RootView: View {
    @AppStorage("hasCompletedOnboarding") private var hasCompletedOnboarding = false
    @State private var showSplash = true

    var body: some View {
        ZStack {
            // 首页在启动页下面同时加载，不额外拖慢启动
            HomeView()
                .accessibilityHidden(showSplash || !hasCompletedOnboarding)

            if !hasCompletedOnboarding {
                OnboardingView(isVisible: !showSplash) {
                    hasCompletedOnboarding = true
                }
                .accessibilityHidden(showSplash)
                .transition(.opacity)
                .zIndex(1)
            }

            if showSplash {
                SplashView { showSplash = false }
                    .transition(.opacity)
                    .zIndex(2)
            }
        }
        .animation(.easeOut(duration: 0.35), value: showSplash)
        .animation(.easeOut(duration: 0.35), value: hasCompletedOnboarding)
    }
}
