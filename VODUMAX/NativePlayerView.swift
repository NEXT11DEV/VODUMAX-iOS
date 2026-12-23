import SwiftUI
import AVKit
import AVFoundation

struct StreamRequest: Identifiable, Equatable {
    let id = UUID()
    let url: URL
    let referer: String?
    let userAgent: String?
    let title: String?
}

// MARK: - Surface wrapping AVPlayerLayer
private final class PlayerUIView: UIView {
    override static var layerClass: AnyClass { AVPlayerLayer.self }
    var playerLayer: AVPlayerLayer { layer as! AVPlayerLayer }
}

private struct PlayerSurfaceView: UIViewRepresentable {
    let player: AVPlayer
    let videoGravity: AVLayerVideoGravity

    func makeUIView(context: Context) -> PlayerUIView {
        let view = PlayerUIView()
        view.backgroundColor = .black
        view.playerLayer.player = player
        view.playerLayer.videoGravity = videoGravity
        return view
    }

    func updateUIView(_ uiView: PlayerUIView, context: Context) {
        uiView.playerLayer.player = player
        uiView.playerLayer.videoGravity = videoGravity
    }
}

// MARK: - Native AirPlay Picker
private struct AirPlayButton: UIViewRepresentable {
    func makeUIView(context: Context) -> AVRoutePickerView {
        let picker = AVRoutePickerView()
        picker.tintColor = UIColor(red: 0.204, green: 0.827, blue: 0.600, alpha: 1)
        picker.activeTintColor = UIColor(red: 0.063, green: 0.725, blue: 0.506, alpha: 1)
        picker.prioritizesVideoDevices = true
        return picker
    }
    func updateUIView(_ uiView: AVRoutePickerView, context: Context) {}
}

// MARK: - Track Option
private struct MediaTrackOption: Identifiable {
    let id: String
    let title: String
    let option: AVMediaSelectionOption?
}

// MARK: - Player Controller
private final class CinemaPlayerController: ObservableObject {
    let player: AVPlayer
    private var timeObserver: Any?
    private var statusObserver: NSKeyValueObservation?
    private var bufferObserver: NSKeyValueObservation?
    private var durationObserver: NSKeyValueObservation?

    @Published var isPlaying = false
    @Published var isBuffering = true
    @Published var currentTime: Double = 0
    @Published var duration: Double = 0
    @Published var isSeeking = false
    @Published var playbackRate: Float = 1.0
    @Published var isLandscape = false
    @Published var isAspectFill = false
    @Published var errorMessage: String?

    @Published var subtitleTracks: [MediaTrackOption] = []
    @Published var selectedSubtitleID: String = "off"
    @Published var audioTracks: [MediaTrackOption] = []
    @Published var selectedAudioID: String = ""

    private var subtitleGroup: AVMediaSelectionGroup?
    private var audioGroup: AVMediaSelectionGroup?

    init(stream: StreamRequest) {
        var headers: [String: String] = [:]
        if let referer = stream.referer, !referer.isEmpty {
            headers["Referer"] = referer
            if let refURL = URL(string: referer), let scheme = refURL.scheme, let host = refURL.host {
                headers["Origin"] = "\(scheme)://\(host)"
            }
        }
        if let ua = stream.userAgent, !ua.isEmpty {
            headers["User-Agent"] = ua
        }

        let asset = headers.isEmpty
            ? AVURLAsset(url: stream.url)
            : AVURLAsset(url: stream.url, options: ["AVURLAssetHTTPHeaderFieldsKey": headers])

        let item = AVPlayerItem(asset: asset)
        item.preferredForwardBufferDuration = 10
        self.player = AVPlayer(playerItem: item)
        self.player.automaticallyWaitsToMinimizeStalling = true

        configureAudioSession()
        observePlayer(item: item, asset: asset)
        self.player.play()
        self.isPlaying = true
    }

    private func configureAudioSession() {
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playback, mode: .moviePlayback, options: [.allowAirPlay, .allowBluetooth])
        try? session.setActive(true)
    }

    private func observePlayer(item: AVPlayerItem, asset: AVURLAsset) {
        statusObserver = item.observe(\.status, options: [.new, .initial]) { [weak self] itm, _ in
            DispatchQueue.main.async {
                guard let self = self else { return }
                switch itm.status {
                case .readyToPlay:
                    self.isBuffering = false
                    self.errorMessage = nil
                    let secs = CMTimeGetSeconds(itm.duration)
                    if secs.isFinite && secs > 0 { self.duration = secs }
                    self.loadTracks(from: asset, item: itm)
                case .failed:
                    self.isBuffering = false
                    self.errorMessage = itm.error?.localizedDescription ?? "تعذّر تشغيل الفيديو"
                default:
                    self.isBuffering = true
                }
            }
        }

        bufferObserver = item.observe(\.isPlaybackLikelyToKeepUp, options: [.new]) { [weak self] itm, _ in
            DispatchQueue.main.async {
                self?.isBuffering = !itm.isPlaybackLikelyToKeepUp
            }
        }

        durationObserver = item.observe(\.duration, options: [.new]) { [weak self] itm, _ in
            let secs = CMTimeGetSeconds(itm.duration)
            if secs.isFinite && secs > 0 {
                DispatchQueue.main.async { self?.duration = secs }
            }
        }

        let interval = CMTime(seconds: 0.4, preferredTimescale: CMTimeScale(NSEC_PER_SEC))
        timeObserver = player.addPeriodicTimeObserver(forInterval: interval, queue: .main) { [weak self] time in
            guard let self = self, !self.isSeeking else { return }
            let secs = CMTimeGetSeconds(time)
            if secs.isFinite && secs >= 0 { self.currentTime = secs }
            self.isPlaying = self.player.rate > 0
        }
    }

    private func loadTracks(from asset: AVURLAsset, item: AVPlayerItem) {
        if let legible = asset.mediaSelectionGroup(forMediaCharacteristic: .legible) {
            self.subtitleGroup = legible
            var list: [MediaTrackOption] = [MediaTrackOption(id: "off", title: "إيقاف الترجمة", option: nil)]
            var autoArabic: MediaTrackOption?

            for (idx, opt) in legible.options.enumerated() {
                let code = opt.extendedLanguageTag?.lowercased() ?? ""
                let name = opt.displayName
                let itemOpt = MediaTrackOption(id: "sub_\(idx)", title: name, option: opt)
                list.append(itemOpt)
                if autoArabic == nil && (code.hasPrefix("ar") || name.lowercased().contains("arab") || name.contains("عرب")) {
                    autoArabic = itemOpt
                }
            }
            self.subtitleTracks = list

            if let ar = autoArabic, let raw = ar.option {
                item.select(raw, in: legible)
                self.selectedSubtitleID = ar.id
            }
        }

        if let audible = asset.mediaSelectionGroup(forMediaCharacteristic: .audible) {
            self.audioGroup = audible
            var list: [MediaTrackOption] = []
            for (idx, opt) in audible.options.enumerated() {
                list.append(MediaTrackOption(id: "aud_\(idx)", title: opt.displayName, option: opt))
            }
            self.audioTracks = list
            if let current = item.selectedMediaOption(in: audible),
               let idx = audible.options.firstIndex(of: current) {
                self.selectedAudioID = "aud_\(idx)"
            }
        }
    }

    func selectSubtitle(_ track: MediaTrackOption) {
        guard let item = player.currentItem, let group = subtitleGroup else { return }
        item.select(track.option, in: group)
        selectedSubtitleID = track.id
    }

    func selectAudio(_ track: MediaTrackOption) {
        guard let item = player.currentItem, let group = audioGroup, let opt = track.option else { return }
        item.select(opt, in: group)
        selectedAudioID = track.id
    }

    func togglePlayPause() {
        if player.rate > 0 {
            player.pause()
            isPlaying = false
        } else {
            player.play()
            player.rate = playbackRate
            isPlaying = true
        }
    }

    func skip(by seconds: Double) {
        let target = max(0, min(duration > 0 ? duration : currentTime + seconds, currentTime + seconds))
        seek(to: target)
    }

    func seek(to seconds: Double) {
        currentTime = seconds
        let cm = CMTime(seconds: seconds, preferredTimescale: 600)
        player.seek(to: cm, toleranceBefore: .zero, toleranceAfter: .zero)
    }

    func setRate(_ rate: Float) {
        playbackRate = rate
        if isPlaying { player.rate = rate }
    }

    func toggleOrientation() {
        isLandscape.toggle()
        let mask: UIInterfaceOrientationMask = isLandscape ? .landscapeRight : .portrait
        Self.requestOrientation(mask)
    }

    static func requestOrientation(_ mask: UIInterfaceOrientationMask) {
        if #available(iOS 16.0, *) {
            guard let scene = UIApplication.shared.connectedScenes
                .compactMap({ $0 as? UIWindowScene })
                .first else { return }
            scene.requestGeometryUpdate(.iOS(interfaceOrientations: mask)) { _ in }
            scene.windows.first?.rootViewController?.setNeedsUpdateOfSupportedInterfaceOrientations()
        } else {
            let value = (mask == .landscapeRight)
                ? UIInterfaceOrientation.landscapeRight.rawValue
                : UIInterfaceOrientation.portrait.rawValue
            UIDevice.current.setValue(value, forKey: "orientation")
        }
    }

    func cleanup() {
        if let obs = timeObserver {
            player.removeTimeObserver(obs)
            timeObserver = nil
        }
        statusObserver = nil
        bufferObserver = nil
        durationObserver = nil
        player.pause()
        Self.requestOrientation(.portrait)
    }
}

// MARK: - Full Cinema Player View
struct NativePlayerView: View {
    let stream: StreamRequest
    var onClose: (() -> Void)? = nil

    @StateObject private var controller: CinemaPlayerController
    @State private var showControls = true
    @State private var isLocked = false
    @State private var hideTask: DispatchWorkItem?
    @State private var showSubtitles = false

    private let primaryGreen = Color(red: 0.063, green: 0.725, blue: 0.506)
    private let accentMint = Color(red: 0.204, green: 0.827, blue: 0.600)

    init(stream: StreamRequest, onClose: (() -> Void)? = nil) {
        self.stream = stream
        self.onClose = onClose
        _controller = StateObject(wrappedValue: CinemaPlayerController(stream: stream))
    }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            PlayerSurfaceView(
                player: controller.player,
                videoGravity: controller.isAspectFill ? .resizeAspectFill : .resizeAspect
            )
            .ignoresSafeArea()
            .onTapGesture {
                withAnimation(.easeInOut(duration: 0.2)) {
                    showControls.toggle()
                }
                scheduleAutoHide()
            }

            if controller.isBuffering && controller.errorMessage == nil {
                ProgressView()
                    .progressViewStyle(.circular)
                    .tint(accentMint)
                    .scaleEffect(1.5)
            }

            if let err = controller.errorMessage {
                VStack(spacing: 14) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.system(size: 40))
                        .foregroundColor(accentMint)
                    Text(err)
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundColor(.white)
                        .multilineTextAlignment(.center)
                    Button("إغلاق") {
                        controller.cleanup()
                        onClose?()
                    }
                    .font(.system(size: 14, weight: .bold))
                    .foregroundColor(.black)
                    .padding(.horizontal, 26)
                    .padding(.vertical, 10)
                    .background(primaryGreen)
                    .clipShape(Capsule())
                }
                .padding(24)
            }

            if showControls {
                if isLocked {
                    unlockButtonOverlay
                } else {
                    fullControlsOverlay
                }
            }
        }
        .statusBar(hidden: !showControls)
        .onAppear { scheduleAutoHide() }
        .onDisappear { controller.cleanup() }
        .environment(\.layoutDirection, .rightToLeft)
    }

    private var unlockButtonOverlay: some View {
        VStack {
            Spacer()
            Button {
                withAnimation { isLocked = false }
                scheduleAutoHide()
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "lock.open.fill")
                    Text("إلغاء القفل")
                }
                .font(.system(size: 14, weight: .bold))
                .foregroundColor(.white)
                .padding(.horizontal, 20)
                .padding(.vertical, 11)
                .background(Color.black.opacity(0.65))
                .overlay(Capsule().stroke(primaryGreen.opacity(0.7), lineWidth: 1))
                .clipShape(Capsule())
            }
            .padding(.bottom, 40)
        }
    }

    private var fullControlsOverlay: some View {
        ZStack {
            LinearGradient(
                colors: [Color.black.opacity(0.72), .clear, .clear, Color.black.opacity(0.85)],
                startPoint: .top,
                endPoint: .bottom
            )
            .ignoresSafeArea()
            .allowsHitTesting(false)

            VStack {
                topBar
                Spacer()
                centerButtons
                Spacer()
                bottomBar
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 16)
        }
    }

    private var topBar: some View {
        HStack(spacing: 12) {
            Button {
                controller.cleanup()
                onClose?()
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 16, weight: .bold))
                    .foregroundColor(.white)
                    .frame(width: 40, height: 40)
                    .background(Color.black.opacity(0.5))
                    .overlay(Circle().stroke(primaryGreen.opacity(0.4), lineWidth: 1))
                    .clipShape(Circle())
            }

            if let title = stream.title, !title.isEmpty {
                Text(title)
                    .font(.system(size: 14, weight: .bold))
                    .foregroundColor(.white)
                    .lineLimit(1)
            }

            Spacer()

            AirPlayButton()
                .frame(width: 34, height: 34)

            Button {
                withAnimation { isLocked = true }
                scheduleAutoHide()
            } label: {
                Image(systemName: "lock.fill")
                    .font(.system(size: 14, weight: .bold))
                    .foregroundColor(.white)
                    .frame(width: 36, height: 36)
                    .background(Color.black.opacity(0.45))
                    .clipShape(Circle())
            }
        }
    }

    private var centerButtons: some View {
        HStack(spacing: 42) {
            Button {
                controller.skip(by: 10)
                scheduleAutoHide()
            } label: {
                Image(systemName: "goforward.10")
                    .font(.system(size: 30, weight: .semibold))
                    .foregroundColor(.white)
                    .shadow(radius: 4)
            }

            Button {
                controller.togglePlayPause()
                scheduleAutoHide()
            } label: {
                ZStack {
                    Circle()
                        .fill(primaryGreen.opacity(0.92))
                        .frame(width: 68, height: 68)
                        .shadow(color: primaryGreen.opacity(0.6), radius: 14)
                    Image(systemName: controller.isPlaying ? "pause.fill" : "play.fill")
                        .font(.system(size: 28, weight: .bold))
                        .foregroundColor(.black)
                }
            }

            Button {
                controller.skip(by: -10)
                scheduleAutoHide()
            } label: {
                Image(systemName: "gobackward.10")
                    .font(.system(size: 30, weight: .semibold))
                    .foregroundColor(.white)
                    .shadow(radius: 4)
            }
        }
    }

    private var bottomBar: some View {
        VStack(spacing: 10) {
            HStack(spacing: 10) {
                Text(formatTime(controller.currentTime))
                    .font(.system(size: 12, weight: .semibold, design: .monospaced))
                    .foregroundColor(.white)

                Slider(
                    value: Binding(
                        get: { controller.currentTime },
                        set: { controller.currentTime = $0 }
                    ),
                    in: 0...max(controller.duration, 1),
                    onEditingChanged: { editing in
                        controller.isSeeking = editing
                        if !editing {
                            controller.seek(to: controller.currentTime)
                        }
                        scheduleAutoHide()
                    }
                )
                .tint(primaryGreen)

                Text(formatTime(controller.duration))
                    .font(.system(size: 12, weight: .semibold, design: .monospaced))
                    .foregroundColor(.white.opacity(0.8))
            }

            HStack(spacing: 14) {
                // قائمة السرعة
                Menu {
                    ForEach([Float(0.75), 1.0, 1.25, 1.5, 2.0], id: \.self) { rate in
                        Button {
                            controller.setRate(rate)
                        } label: {
                            HStack {
                                Text("\(rate, specifier: "%.2g")x")
                                if controller.playbackRate == rate {
                                    Image(systemName: "checkmark")
                                }
                            }
                        }
                    }
                } label: {
                    Label("\(controller.playbackRate, specifier: "%.2g")x", systemImage: "speedometer")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundColor(.white)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 7)
                        .background(Color.white.opacity(0.14))
                        .clipShape(Capsule())
                }

                // قائمة الترجمات العربية وغيرها
                if !controller.subtitleTracks.isEmpty {
                    Menu {
                        ForEach(controller.subtitleTracks) { track in
                            Button {
                                controller.selectSubtitle(track)
                            } label: {
                                HStack {
                                    Text(track.title)
                                    if controller.selectedSubtitleID == track.id {
                                        Image(systemName: "checkmark")
                                    }
                                }
                            }
                        }
                    } label: {
                        Label("الترجمة", systemImage: "captions.bubble.fill")
                            .font(.system(size: 12, weight: .bold))
                            .foregroundColor(controller.selectedSubtitleID == "off" ? .white : accentMint)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 7)
                            .background(Color.white.opacity(0.14))
                            .clipShape(Capsule())
                    }
                }

                // مسار الصوت
                if controller.audioTracks.count > 1 {
                    Menu {
                        ForEach(controller.audioTracks) { track in
                            Button {
                                controller.selectAudio(track)
                            } label: {
                                HStack {
                                    Text(track.title)
                                    if controller.selectedAudioID == track.id {
                                        Image(systemName: "checkmark")
                                    }
                                }
                            }
                        }
                    } label: {
                        Label("الصوت", systemImage: "waveform")
                            .font(.system(size: 12, weight: .bold))
                            .foregroundColor(.white)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 7)
                            .background(Color.white.opacity(0.14))
                            .clipShape(Capsule())
                    }
                }

                Spacer()

                // زر ملائمة / ملء الشاشة
                Button {
                    withAnimation { controller.isAspectFill.toggle() }
                    scheduleAutoHide()
                } label: {
                    Image(systemName: controller.isAspectFill ? "rectangle.compress.vertical" : "rectangle.expand.vertical")
                        .font(.system(size: 15, weight: .bold))
                        .foregroundColor(.white)
                        .frame(width: 36, height: 36)
                        .background(Color.white.opacity(0.14))
                        .clipShape(Circle())
                }

                // زر التدوير وملء الشاشة الأفقي
                Button {
                    controller.toggleOrientation()
                    scheduleAutoHide()
                } label: {
                    Image(systemName: controller.isLandscape ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right")
                        .font(.system(size: 15, weight: .bold))
                        .foregroundColor(.black)
                        .frame(width: 38, height: 38)
                        .background(primaryGreen)
                        .clipShape(Circle())
                }
            }
        }
    }

    private func scheduleAutoHide() {
        hideTask?.cancel()
        let task = DispatchWorkItem {
            if controller.isPlaying && !controller.isSeeking {
                withAnimation(.easeInOut(duration: 0.25)) {
                    showControls = false
                }
            }
        }
        hideTask = task
        DispatchQueue.main.asyncAfter(deadline: .now() + 4.5, execute: task)
    }

    private func formatTime(_ seconds: Double) -> String {
        guard seconds.isFinite && seconds >= 0 else { return "00:00" }
        let total = Int(seconds)
        let h = total / 3600
        let m = (total % 3600) / 60
        let s = total % 60
        return h > 0 ? String(format: "%d:%02d:%02d", h, m, s) : String(format: "%02d:%02d", m, s)
    }
}
