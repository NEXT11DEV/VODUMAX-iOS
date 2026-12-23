import SwiftUI

extension View {
    @ViewBuilder
    func emeraldGlass<S: Shape>(_ shape: S) -> some View {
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
    @StateObject private var configManager = RemoteConfigManager()
    @Environment(\.openURL) private var openURL

    @State private var selectedTabID: String = "home"
    @State private var tabCommand: TabNavigationCommand?
    @State private var directURLCommand: DirectURLCommand?
    @State private var reloadToken = 0
    @State private var isLoading = true
    @State private var errorText: String?
    @State private var blockedCount = 0
    @State private var detectedStream: StreamRequest?
    @State private var activeStream: StreamRequest?

    @State private var localAdBlockOverride: Bool?
    @State private var localAutoPlayerOverride: Bool?
    @State private var showControlHub = false
    @State private var showUpdatePopup = false
    @State private var announcementDismissed = false

    private var cfg: RemoteConfig { configManager.config }
    private var primaryGreen: Color { Color(hex: cfg.primaryColor, fallback: Color(red: 0.063, green: 0.725, blue: 0.506)) }
    private var accentMint: Color { Color(hex: cfg.accentColor, fallback: Color(red: 0.204, green: 0.827, blue: 0.600)) }
    private var bgDark: Color { Color(hex: cfg.backgroundColor, fallback: Color(red: 0.024, green: 0.055, blue: 0.039)) }

    private var effectiveAdBlock: Bool { localAdBlockOverride ?? cfg.adBlockEnabled }
    private var effectiveAutoPlayer: Bool { localAutoPlayerOverride ?? cfg.autoNativePlayer }

    var body: some View {
        ZStack {
            ambientEmeraldBackground

            WebView(
                homeURLString: cfg.homeURL,
                adBlockEnabled: effectiveAdBlock,
                hideWebBottomBar: cfg.hideWebBottomBar,
                extraBlockedDomains: cfg.extraBlockedDomains,
                customCSS: cfg.customCSS,
                customJS: cfg.customJS,
                autoOpenNativePlayer: effectiveAutoPlayer,
                reloadToken: $reloadToken,
                tabCommand: $tabCommand,
                directURLCommand: $directURLCommand,
                isLoading: $isLoading,
                errorText: $errorText,
                blockedCount: $blockedCount,
                detectedStream: $detectedStream,
                activeStream: $activeStream
            )
            .ignoresSafeArea()

            VStack(spacing: 10) {
                topEmeraldBar
                if cfg.announcementEnabled && !announcementDismissed && !cfg.announcementText.isEmpty {
                    announcementBanner
                        .transition(.move(edge: .top).combined(with: .opacity))
                }
                Spacer()
                if let stream = detectedStream, errorText == nil {
                    openNativePlayerButton(stream)
                        .transition(.scale.combined(with: .opacity))
                }
                nativeLiquidGlassTabBar
            }

            if isLoading && errorText == nil {
                loadingBadge
            }

            if let err = errorText {
                errorCard(err)
            }

            if cfg.maintenanceMode {
                maintenanceOverlay
            } else if showUpdatePopup || configManager.isForceUpdateRequired {
                updatePopupOverlay
            }
        }
        .environment(\.layoutDirection, .rightToLeft)
        .onAppear {
            if let first = cfg.tabs.first {
                selectedTabID = first.id
            }
            configManager.fetch { _ in
                if configManager.needsUpdate || configManager.isForceUpdateRequired {
                    withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) {
                        showUpdatePopup = true
                    }
                }
            }
        }
        .onChange(of: selectedTabID) { newID in
            if let tab = cfg.tabs.first(where: { $0.id == newID }) {
                let nextToken = (tabCommand?.token ?? 0) + 1
                tabCommand = TabNavigationCommand(tab: tab, token: nextToken)
            }
        }
        .sheet(isPresented: $showControlHub) {
            controlHubSheet
                .environment(\.layoutDirection, .rightToLeft)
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
                        .frame(width: 42, height: 42)
                        .emeraldGlass(Circle())
                        .overlay(Circle().stroke(primaryGreen.opacity(0.45), lineWidth: 1))
                }
                .padding(.top, 16)
                .padding(.leading, 18)
            }
        }
    }

    private var ambientEmeraldBackground: some View {
        ZStack {
            bgDark.ignoresSafeArea()
            RadialGradient(
                gradient: Gradient(colors: [primaryGreen.opacity(0.18), .clear]),
                center: .top,
                startRadius: 20,
                endRadius: 420
            )
            .ignoresSafeArea()
        }
    }

    private var topEmeraldBar: some View {
        HStack(spacing: 10) {
            if cfg.showBlockedCounter {
                HStack(spacing: 6) {
                    Image(systemName: effectiveAdBlock ? "shield.checkered" : "shield.slash")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundColor(effectiveAdBlock ? accentMint : .white.opacity(0.5))
                    Text("\(blockedCount)")
                        .font(.system(size: 12, weight: .bold, design: .rounded))
                        .foregroundColor(.white)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 7)
                .emeraldGlass(Capsule())
                .overlay(Capsule().stroke(primaryGreen.opacity(0.35), lineWidth: 0.8))
            }

            Spacer()

            HStack(spacing: 6) {
                Circle()
                    .fill(primaryGreen)
                    .frame(width: 7, height: 7)
                    .shadow(color: primaryGreen, radius: 5)
                Text(cfg.appName)
                    .font(.system(size: 12, weight: .bold))
                    .foregroundColor(.white.opacity(0.95))
            }
            .padding(.horizontal, 13)
            .padding(.vertical, 7)
            .emeraldGlass(Capsule())
            .overlay(Capsule().stroke(primaryGreen.opacity(0.28), lineWidth: 0.8))

            Spacer()

            Button {
                showControlHub = true
            } label: {
                ZStack(alignment: .topTrailing) {
                    Image(systemName: "slider.horizontal.3")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundColor(accentMint)
                        .frame(width: 34, height: 34)
                        .emeraldGlass(Circle())
                        .overlay(Circle().stroke(primaryGreen.opacity(0.4), lineWidth: 0.8))

                    if configManager.needsUpdate {
                        Circle()
                            .fill(primaryGreen)
                            .frame(width: 9, height: 9)
                            .offset(x: 2, y: -2)
                    }
                }
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 14)
        .padding(.top, 6)
    }

    private var announcementBanner: some View {
        HStack(spacing: 10) {
            Image(systemName: "megaphone.fill")
                .font(.system(size: 13, weight: .bold))
                .foregroundColor(accentMint)

            Text(cfg.announcementText)
                .font(.system(size: 12, weight: .semibold))
                .foregroundColor(.white)
                .lineLimit(2)
                .onTapGesture {
                    if let url = URL(string: cfg.announcementURL), !cfg.announcementURL.isEmpty {
                        openURL(url)
                    }
                }

            Spacer(minLength: 4)

            Button {
                withAnimation { announcementDismissed = true }
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundColor(.white.opacity(0.75))
                    .frame(width: 24, height: 24)
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .emeraldGlass(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(primaryGreen.opacity(0.45), lineWidth: 1)
        )
        .padding(.horizontal, 14)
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
            .padding(.horizontal, 22)
            .padding(.vertical, 11)
            .background(
                LinearGradient(
                    colors: [accentMint, primaryGreen],
                    startPoint: .leading,
                    endPoint: .trailing
                )
            )
            .clipShape(Capsule())
            .shadow(color: primaryGreen.opacity(0.55), radius: 12, y: 4)
        }
        .buttonStyle(.plain)
        .padding(.bottom, 4)
    }

    @ViewBuilder
    private var nativeLiquidGlassTabBar: some View {
        #if compiler(>=6.2)
        if #available(iOS 26.0, *) {
            TabView(selection: $selectedTabID) {
                ForEach(cfg.tabs) { tab in
                    if tab.isSearch == true {
                        Tab(tab.title, systemImage: tab.icon, value: tab.id, role: .search) {
                            Color.clear.allowsHitTesting(false)
                        }
                    } else {
                        Tab(tab.title, systemImage: tab.icon, value: tab.id) {
                            Color.clear.allowsHitTesting(false)
                        }
                    }
                }
            }
            .tint(primaryGreen)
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
            ForEach(cfg.tabs) { tab in
                Button {
                    selectedTabID = tab.id
                } label: {
                    VStack(spacing: 4) {
                        Image(systemName: tab.icon)
                            .font(.system(size: 16, weight: selectedTabID == tab.id ? .bold : .regular))
                        Text(tab.title)
                            .font(.system(size: 10, weight: selectedTabID == tab.id ? .bold : .medium))
                    }
                    .foregroundColor(selectedTabID == tab.id ? accentMint : .white.opacity(0.65))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .emeraldGlass(Capsule())
        .overlay(Capsule().stroke(primaryGreen.opacity(0.32), lineWidth: 0.9))
        .padding(.horizontal, 14)
        .padding(.bottom, 6)
    }

    private var controlHubSheet: some View {
        NavigationView {
            ZStack {
                ambientEmeraldBackground

                ScrollView {
                    VStack(spacing: 14) {
                        HStack(spacing: 12) {
                            ZStack {
                                Circle()
                                    .fill(primaryGreen.opacity(0.18))
                                    .frame(width: 52, height: 52)
                                Image(systemName: "sparkles.tv.fill")
                                    .font(.system(size: 22))
                                    .foregroundColor(accentMint)
                            }
                            VStack(alignment: .leading, spacing: 3) {
                                Text(cfg.appName)
                                    .font(.system(size: 18, weight: .bold))
                                    .foregroundColor(.white)
                                Text("الإصدار \(configManager.currentAppVersion) • آخر نسخة \(cfg.latestVersion)")
                                    .font(.system(size: 12))
                                    .foregroundColor(.white.opacity(0.65))
                            }
                            Spacer()
                        }
                        .padding(16)
                        .emeraldGlass(RoundedRectangle(cornerRadius: 20, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).stroke(primaryGreen.opacity(0.3), lineWidth: 1))

                        VStack(spacing: 12) {
                            Toggle(isOn: Binding(
                                get: { effectiveAdBlock },
                                set: { localAdBlockOverride = $0 }
                            )) {
                                Label("حظر الإعلانات والنوافذ (\(blockedCount))", systemImage: "shield.checkered")
                                    .foregroundColor(.white)
                                    .font(.system(size: 14, weight: .semibold))
                            }
                            .tint(primaryGreen)

                            Divider().background(Color.white.opacity(0.12))

                            Toggle(isOn: Binding(
                                get: { effectiveAutoPlayer },
                                set: { localAutoPlayerOverride = $0 }
                            )) {
                                Label("التشغيل التلقائي بالمشغل الداخلي", systemImage: "play.rectangle.fill")
                                    .foregroundColor(.white)
                                    .font(.system(size: 14, weight: .semibold))
                            }
                            .tint(primaryGreen)
                        }
                        .padding(16)
                        .emeraldGlass(RoundedRectangle(cornerRadius: 20, style: .continuous))

                        if !cfg.extraItems.isEmpty {
                            VStack(spacing: 10) {
                                ForEach(cfg.extraItems) { item in
                                    Button {
                                        showControlHub = false
                                        if item.openExternally == true, let u = URL(string: item.url), !item.url.isEmpty {
                                            openURL(u)
                                        } else {
                                            let next = (directURLCommand?.token ?? 0) + 1
                                            directURLCommand = DirectURLCommand(urlString: item.url, token: next)
                                        }
                                    } label: {
                                        HStack(spacing: 12) {
                                            Image(systemName: item.icon)
                                                .font(.system(size: 17, weight: .semibold))
                                                .foregroundColor(accentMint)
                                                .frame(width: 34, height: 34)
                                                .background(primaryGreen.opacity(0.16))
                                                .clipShape(Circle())

                                            VStack(alignment: .leading, spacing: 2) {
                                                Text(item.title)
                                                    .font(.system(size: 14, weight: .bold))
                                                    .foregroundColor(.white)
                                                if let sub = item.subtitle, !sub.isEmpty {
                                                    Text(sub)
                                                        .font(.system(size: 11))
                                                        .foregroundColor(.white.opacity(0.62))
                                                }
                                            }
                                            Spacer()
                                            if let badge = item.badge, !badge.isEmpty {
                                                Text(badge)
                                                    .font(.system(size: 10, weight: .bold))
                                                    .foregroundColor(.black)
                                                    .padding(.horizontal, 8)
                                                    .padding(.vertical, 3)
                                                    .background(accentMint)
                                                    .clipShape(Capsule())
                                            }
                                            Image(systemName: "chevron.left")
                                                .font(.system(size: 12, weight: .semibold))
                                                .foregroundColor(.white.opacity(0.45))
                                        }
                                        .padding(14)
                                        .emeraldGlass(RoundedRectangle(cornerRadius: 16, style: .continuous))
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }

                        VStack(spacing: 10) {
                            Button {
                                reloadToken += 1
                                showControlHub = false
                            } label: {
                                Label("إعادة تحميل الصفحة", systemImage: "arrow.clockwise")
                                    .font(.system(size: 14, weight: .bold))
                                    .foregroundColor(.white)
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 13)
                                    .emeraldGlass(RoundedRectangle(cornerRadius: 14, style: .continuous))
                            }
                            .buttonStyle(.plain)

                            Button {
                                configManager.fetch { _ in
                                    if configManager.needsUpdate || configManager.isForceUpdateRequired {
                                        showControlHub = false
                                        showUpdatePopup = true
                                    }
                                }
                            } label: {
                                HStack(spacing: 8) {
                                    if configManager.isRefreshing {
                                        ProgressView().tint(.black)
                                    } else {
                                        Image(systemName: "arrow.triangle.2.circlepath")
                                    }
                                    Text("تحديث الإعدادات وفحص التحديثات")
                                }
                                .font(.system(size: 14, weight: .bold))
                                .foregroundColor(.black)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 13)
                                .background(LinearGradient(colors: [accentMint, primaryGreen], startPoint: .leading, endPoint: .trailing))
                                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(16)
                }
            }
            .navigationTitle("لوحة التحكم")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("إغلاق") { showControlHub = false }
                        .foregroundColor(accentMint)
                }
            }
        }
        .preferredColorScheme(.dark)
    }

    private var updatePopupOverlay: some View {
        ZStack {
            Color.black.opacity(0.65).ignoresSafeArea()
            VStack(spacing: 16) {
                ZStack {
                    Circle()
                        .fill(primaryGreen.opacity(0.2))
                        .frame(width: 68, height: 68)
                    Image(systemName: "arrow.down.app.fill")
                        .font(.system(size: 30))
                        .foregroundColor(accentMint)
                }

                Text(cfg.updateTitle)
                    .font(.system(size: 20, weight: .bold))
                    .foregroundColor(.white)

                Text("v\(configManager.currentAppVersion)  →  v\(cfg.latestVersion)")
                    .font(.system(size: 12, weight: .bold, design: .monospaced))
                    .foregroundColor(accentMint)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 5)
                    .background(primaryGreen.opacity(0.18))
                    .clipShape(Capsule())

                Text(cfg.updateMessage)
                    .font(.system(size: 14))
                    .foregroundColor(.white.opacity(0.8))
                    .multilineTextAlignment(.center)

                Button {
                    if let url = URL(string: cfg.updateURL) {
                        openURL(url)
                    }
                } label: {
                    Text("تحديث الآن")
                        .font(.system(size: 15, weight: .bold))
                        .foregroundColor(.black)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 13)
                        .background(LinearGradient(colors: [accentMint, primaryGreen], startPoint: .leading, endPoint: .trailing))
                        .clipShape(Capsule())
                }
                .buttonStyle(.plain)

                if !configManager.isForceUpdateRequired {
                    Button {
                        withAnimation { showUpdatePopup = false }
                    } label: {
                        Text("لاحقاً")
                            .font(.system(size: 14, weight: .medium))
                            .foregroundColor(.white.opacity(0.7))
                            .padding(.vertical, 6)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(26)
            .emeraldGlass(RoundedRectangle(cornerRadius: 28, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 28, style: .continuous).stroke(primaryGreen.opacity(0.45), lineWidth: 1.2))
            .padding(26)
        }
    }

    private var maintenanceOverlay: some View {
        ZStack {
            ambientEmeraldBackground
            VStack(spacing: 16) {
                Image(systemName: "wrench.and.screwdriver.fill")
                    .font(.system(size: 46))
                    .foregroundColor(accentMint)
                Text(cfg.maintenanceTitle)
                    .font(.system(size: 22, weight: .bold))
                    .foregroundColor(.white)
                Text(cfg.maintenanceMessage)
                    .font(.system(size: 14))
                    .foregroundColor(.white.opacity(0.78))
                    .multilineTextAlignment(.center)
                Button {
                    configManager.fetch()
                } label: {
                    Text("إعادة المحاولة")
                        .font(.system(size: 15, weight: .bold))
                        .foregroundColor(.black)
                        .padding(.horizontal, 30)
                        .padding(.vertical, 12)
                        .background(primaryGreen)
                        .clipShape(Capsule())
                }
                .buttonStyle(.plain)
            }
            .padding(28)
            .emeraldGlass(RoundedRectangle(cornerRadius: 28, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 28, style: .continuous).stroke(primaryGreen.opacity(0.4), lineWidth: 1))
            .padding(26)
        }
    }

    private var loadingBadge: some View {
        VStack(spacing: 14) {
            ProgressView()
                .progressViewStyle(.circular)
                .tint(accentMint)
                .scaleEffect(1.3)
            Text("جاري التحميل…")
                .foregroundColor(.white.opacity(0.9))
                .font(.system(size: 14, weight: .semibold))
        }
        .padding(.horizontal, 28)
        .padding(.vertical, 22)
        .emeraldGlass(RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).stroke(primaryGreen.opacity(0.35), lineWidth: 1))
    }

    private func errorCard(_ err: String) -> some View {
        VStack(spacing: 16) {
            Image(systemName: "wifi.exclamationmark")
                .font(.system(size: 42))
                .foregroundColor(accentMint)
            Text("تعذّر الاتصال")
                .font(.system(size: 20, weight: .bold))
                .foregroundColor(.white)
            Text(err)
                .font(.system(size: 13))
                .foregroundColor(.white.opacity(0.65))
                .multilineTextAlignment(.center)
            Button {
                errorText = nil
                isLoading = true
                reloadToken += 1
            } label: {
                Text("إعادة المحاولة")
                    .font(.system(size: 15, weight: .bold))
                    .foregroundColor(.black)
                    .padding(.horizontal, 28)
                    .padding(.vertical, 12)
                    .background(LinearGradient(colors: [accentMint, primaryGreen], startPoint: .leading, endPoint: .trailing))
                    .clipShape(Capsule())
            }
            .buttonStyle(.plain)
        }
        .padding(28)
        .emeraldGlass(RoundedRectangle(cornerRadius: 28, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 28, style: .continuous).stroke(primaryGreen.opacity(0.35), lineWidth: 1))
        .padding(30)
    }
}
