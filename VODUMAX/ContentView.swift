import SwiftUI

extension View {
    @ViewBuilder
    func zakaGlass<S: Shape>(_ shape: S) -> some View {
        #if compiler(>=6.2)
        if #available(iOS 26.0, *) {
            self.glassEffect(.regular, in: shape)
        } else {
            self.background(.ultraThinMaterial, in: shape)
        }
        #else
        self.background(.ultraThinMaterial, in: shape)
        #endif
    }
}

struct ContentView: View {
    @State private var selectedTab: AppTab = .home
    @State private var tabCommand: (tab: AppTab, token: Int) = (.home, 0)
    @State private var reloadToken = 0
    @State private var isLoading = true
    @State private var errorText: String?
    @State private var blockedCount = 0
    @State private var detectedStream: StreamRequest?
    @State private var activeStream: StreamRequest?
    @State private var autoOpenNativePlayer = true

    private let bg = Color(red: 0.043, green: 0.043, blue: 0.063)
    private let gold = Color(red: 0.93, green: 0.74, blue: 0.27)

    var body: some View {
        ZStack {
            bg.ignoresSafeArea()

            WebView(
                reloadToken: $reloadToken,
                tabCommand: $tabCommand,
                isLoading: $isLoading,
                errorText: $errorText,
                blockedCount: $blockedCount,
                detectedStream: $detectedStream,
                activeStream: $activeStream,
                autoOpenNativePlayer: autoOpenNativePlayer
            )
            .ignoresSafeArea()

            VStack(spacing: 10) {
                topStatusBar
                Spacer()
                if let stream = detectedStream, errorText == nil {
                    openNativePlayerButton(stream)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }
                nativeLiquidGlassTabBar
            }

            if isLoading && errorText == nil {
                loadingBadge
            }

            if let err = errorText {
                errorCard(err)
            }
        }
        .environment(\.layoutDirection, .rightToLeft)
        .onChange(of: selectedTab) { newTab in
            tabCommand = (newTab, tabCommand.token + 1)
        }
        .fullScreenCover(item: $activeStream) { stream in
            ZStack(alignment: .topLeading) {
                Color.black.ignoresSafeArea()
                NativePlayerView(stream: stream)
                    .ignoresSafeArea()

                Button {
                    activeStream = nil
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 16, weight: .bold))
                        .foregroundColor(.white)
                        .frame(width: 40, height: 40)
                        .zakaGlass(Circle())
                }
                .padding(.top, 16)
                .padding(.leading, 18)
            }
        }
    }

    private var topStatusBar: some View {
        HStack {
            HStack(spacing: 6) {
                Image(systemName: "shield.checkered")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundColor(gold)
                Text("\(blockedCount)")
                    .font(.system(size: 12, weight: .semibold, design: .rounded))
                    .foregroundColor(.white.opacity(0.92))
            }
            .padding(.horizontal, 11)
            .padding(.vertical, 6)
            .zakaGlass(Capsule())

            Spacer()

            Button {
                reloadToken += 1
            } label: {
                Image(systemName: "arrow.clockwise")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(.white.opacity(0.92))
                    .frame(width: 32, height: 32)
                    .zakaGlass(Circle())
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 16)
        .padding(.top, 6)
    }

    private func openNativePlayerButton(_ stream: StreamRequest) -> some View {
        Button {
            activeStream = stream
        } label: {
            HStack(spacing: 8) {
                Image(systemName: "play.fill")
                    .font(.system(size: 13, weight: .bold))
                Text("تشغيل بالمشغل الداخلي")
                    .font(.system(size: 14, weight: .bold))
            }
            .foregroundColor(.black)
            .padding(.horizontal, 20)
            .padding(.vertical, 10)
            .background(gold)
            .clipShape(Capsule())
            .shadow(color: gold.opacity(0.35), radius: 10, y: 4)
        }
        .buttonStyle(.plain)
        .padding(.bottom, 4)
    }

    @ViewBuilder
    private var nativeLiquidGlassTabBar: some View {
        #if compiler(>=6.2)
        if #available(iOS 26.0, *) {
            TabView(selection: $selectedTab) {
                Tab(AppTab.home.title, systemImage: AppTab.home.systemImage, value: AppTab.home) {
                    Color.clear.allowsHitTesting(false)
                }
                Tab(AppTab.movies.title, systemImage: AppTab.movies.systemImage, value: AppTab.movies) {
                    Color.clear.allowsHitTesting(false)
                }
                Tab(AppTab.series.title, systemImage: AppTab.series.systemImage, value: AppTab.series) {
                    Color.clear.allowsHitTesting(false)
                }
                Tab(AppTab.library.title, systemImage: AppTab.library.systemImage, value: AppTab.library) {
                    Color.clear.allowsHitTesting(false)
                }
                Tab(AppTab.search.title, systemImage: AppTab.search.systemImage, value: AppTab.search, role: .search) {
                    Color.clear.allowsHitTesting(false)
                }
            }
            .tint(gold)
            .frame(height: 82)
        } else {
            legacyTabBar
        }
        #else
        legacyTabBar
        #endif
    }

    private var legacyTabBar: some View {
        HStack(spacing: 4) {
            ForEach(AppTab.allCases, id: \.self) { tab in
                Button {
                    selectedTab = tab
                } label: {
                    VStack(spacing: 4) {
                        Image(systemName: tab.systemImage)
                            .font(.system(size: 16, weight: selectedTab == tab ? .bold : .regular))
                        Text(tab.title)
                            .font(.system(size: 10, weight: selectedTab == tab ? .bold : .medium))
                    }
                    .foregroundColor(selectedTab == tab ? gold : .white.opacity(0.68))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .zakaGlass(Capsule())
        .padding(.horizontal, 14)
        .padding(.bottom, 6)
    }

    private var loadingBadge: some View {
        VStack(spacing: 14) {
            ProgressView()
                .progressViewStyle(.circular)
                .tint(.white)
                .scaleEffect(1.25)
            Text("جاري التحميل…")
                .foregroundColor(.white.opacity(0.85))
                .font(.system(size: 14, weight: .medium))
        }
        .padding(.horizontal, 26)
        .padding(.vertical, 22)
        .zakaGlass(RoundedRectangle(cornerRadius: 22, style: .continuous))
    }

    private func errorCard(_ err: String) -> some View {
        VStack(spacing: 16) {
            Image(systemName: "wifi.exclamationmark")
                .font(.system(size: 42))
                .foregroundColor(.white.opacity(0.85))
            Text("تعذّر الاتصال")
                .font(.system(size: 20, weight: .bold))
                .foregroundColor(.white)
            Text(err)
                .font(.system(size: 13))
                .foregroundColor(.white.opacity(0.6))
                .multilineTextAlignment(.center)
            Button {
                errorText = nil
                isLoading = true
                reloadToken += 1
            } label: {
                Text("إعادة المحاولة")
                    .font(.system(size: 16, weight: .bold))
                    .foregroundColor(.black)
                    .padding(.horizontal, 28)
                    .padding(.vertical, 12)
                    .background(gold)
                    .clipShape(Capsule())
            }
            .buttonStyle(.plain)
        }
        .padding(28)
        .zakaGlass(RoundedRectangle(cornerRadius: 28, style: .continuous))
        .padding(30)
    }
}
