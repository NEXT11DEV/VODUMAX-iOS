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

struct NativePlayerView: UIViewControllerRepresentable {
    let stream: StreamRequest

    func makeUIViewController(context: Context) -> AVPlayerViewController {
        configureAudioSession()

        let controller = AVPlayerViewController()
        controller.allowsPictureInPicturePlayback = true
        if #available(iOS 14.2, *) {
            controller.canStartPictureInPictureAutomaticallyFromInline = true
        }
        controller.entersFullScreenWhenPlaybackBegins = true
        controller.exitsFullScreenWhenPlaybackEnds = false
        controller.showsPlaybackControls = true
        controller.videoGravity = .resizeAspect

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

        let asset: AVURLAsset
        if headers.isEmpty {
            asset = AVURLAsset(url: stream.url)
        } else {
            asset = AVURLAsset(url: stream.url, options: ["AVURLAssetHTTPHeaderFieldsKey": headers])
        }

        let item = AVPlayerItem(asset: asset)
        let player = AVPlayer(playerItem: item)
        player.automaticallyWaitsToMinimizeStalling = true

        controller.player = player
        player.play()
        return controller
    }

    func updateUIViewController(_ uiViewController: AVPlayerViewController, context: Context) {}

    static func dismantleUIViewController(_ uiViewController: AVPlayerViewController, coordinator: ()) {
        uiViewController.player?.pause()
        uiViewController.player = nil
    }

    private func configureAudioSession() {
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playback, mode: .moviePlayback, options: [.allowAirPlay, .allowBluetooth])
        try? session.setActive(true)
    }
}
