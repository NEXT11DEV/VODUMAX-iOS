import SwiftUI
import WebKit

let kDefaultHomeURL = URL(string: "https://vodu-max-4kq7.web.zaka.live/")!

final class WeakScriptMessageHandler: NSObject, WKScriptMessageHandler {
    weak var delegate: WKScriptMessageHandler?
    init(_ delegate: WKScriptMessageHandler) {
        self.delegate = delegate
    }
    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        delegate?.userContentController(userContentController, didReceive: message)
    }
}

struct TabNavigationCommand: Equatable {
    let tab: RemoteTabConfig
    let token: Int
}

struct DirectURLCommand: Equatable {
    let urlString: String
    let token: Int
}

struct WebView: UIViewRepresentable {
    var homeURLString: String
    var adBlockEnabled: Bool
    var hideWebBottomBar: Bool
    var extraBlockedDomains: [String]
    var customCSS: String
    var customJS: String
    var autoOpenNativePlayer: Bool

    @Binding var reloadToken: Int
    @Binding var tabCommand: TabNavigationCommand?
    @Binding var directURLCommand: DirectURLCommand?
    @Binding var isLoading: Bool
    @Binding var errorText: String?
    @Binding var blockedCount: Int
    @Binding var detectedStream: StreamRequest?
    @Binding var activeStream: StreamRequest?

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIView(context: Context) -> WKWebView {
        let cfg = WKWebViewConfiguration()
        cfg.allowsInlineMediaPlayback = true
        cfg.allowsPictureInPictureMediaPlayback = true
        cfg.mediaTypesRequiringUserActionForPlayback = []
        cfg.defaultWebpagePreferences.allowsContentJavaScript = true
        cfg.preferences.javaScriptCanOpenWindowsAutomatically = false
        if #available(iOS 15.4, *) {
            cfg.preferences.isElementFullscreenEnabled = true
        }

        let ucc = WKUserContentController()
        if adBlockEnabled {
            ucc.addUserScript(WKUserScript(source: AdBlocker.cleanupScriptSource,
                                           injectionTime: .atDocumentStart,
                                           forMainFrameOnly: false))
        }
        ucc.addUserScript(WKUserScript(source: Coordinator.videoSnifferJS,
                                       injectionTime: .atDocumentStart,
                                       forMainFrameOnly: false))

        let weakHandler = WeakScriptMessageHandler(context.coordinator)
        ucc.add(weakHandler, name: "adBlockStats")
        ucc.add(weakHandler, name: "nativePlayer")
        cfg.userContentController = ucc

        let wv = WKWebView(frame: .zero, configuration: cfg)
        wv.navigationDelegate = context.coordinator
        wv.uiDelegate = context.coordinator
        wv.allowsBackForwardNavigationGestures = true
        wv.allowsLinkPreview = false
        wv.scrollView.contentInsetAdjustmentBehavior = .never
        wv.isOpaque = false
        wv.backgroundColor = UIColor(red: 0.024, green: 0.055, blue: 0.039, alpha: 1)

        context.coordinator.lastReloadToken = reloadToken
        context.coordinator.lastTabToken = tabCommand?.token ?? 0
        context.coordinator.lastDirectToken = directURLCommand?.token ?? 0
        context.coordinator.webView = wv

        let startURL = URL(string: homeURLString) ?? kDefaultHomeURL
        if adBlockEnabled {
            AdBlocker.compileRuleList { ruleList in
                if let ruleList = ruleList {
                    wv.configuration.userContentController.add(ruleList)
                }
                wv.load(URLRequest(url: startURL))
            }
        } else {
            wv.load(URLRequest(url: startURL))
        }

        return wv
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {
        context.coordinator.parent = self

        if context.coordinator.lastReloadToken != reloadToken {
            context.coordinator.lastReloadToken = reloadToken
            let homeURL = URL(string: homeURLString) ?? kDefaultHomeURL
            if uiView.url == nil {
                uiView.load(URLRequest(url: homeURL))
            } else {
                uiView.reload()
            }
        }

        if let cmd = tabCommand, context.coordinator.lastTabToken != cmd.token {
            context.coordinator.lastTabToken = cmd.token
            context.coordinator.navigate(to: cmd.tab, in: uiView)
        }

        if let dCmd = directURLCommand, context.coordinator.lastDirectToken != dCmd.token {
            context.coordinator.lastDirectToken = dCmd.token
            if let url = URL(string: dCmd.urlString), !dCmd.urlString.isEmpty {
                uiView.load(URLRequest(url: url))
            } else if let home = URL(string: homeURLString) {
                uiView.load(URLRequest(url: home))
            }
        }
    }

    final class Coordinator: NSObject, WKNavigationDelegate, WKUIDelegate, WKScriptMessageHandler {
        var parent: WebView
        weak var webView: WKWebView?
        var lastReloadToken: Int = 0
        var lastTabToken: Int = 0
        var lastDirectToken: Int = 0
        private var lastOpenedURL: String = ""
        private var lastOpenedTime: Date = .distantPast

        init(_ parent: WebView) {
            self.parent = parent
        }

        func isBlocked(_ url: URL) -> Bool {
            guard parent.adBlockEnabled else { return false }
            if AdBlocker.isBlockedURL(url) { return true }
            let host = (url.host ?? "").lowercased()
            for domain in parent.extraBlockedDomains {
                let d = domain.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
                if !d.isEmpty && (host == d || host.hasSuffix("." + d)) {
                    return true
                }
            }
            return false
        }

        func navigate(to tab: RemoteTabConfig, in webView: WKWebView) {
            if let customURL = tab.url, !customURL.isEmpty, let url = URL(string: customURL) {
                webView.load(URLRequest(url: url))
                return
            }

            if tab.isSearch == true {
                let js = """
                (function() {
                  var inp = document.querySelector('input[type="search"], input[placeholder*="بحث"], input[placeholder*="Search"]');
                  if (inp) { inp.focus(); inp.click(); return true; }
                  if (window.__vodumaxNavigateTab) return window.__vodumaxNavigateTab(["بحث","ابحث","Search"]);
                  return false;
                })();
                """
                webView.evaluateJavaScript(js, completionHandler: nil)
                return
            }

            guard let data = try? JSONSerialization.data(withJSONObject: tab.labels),
                  let json = String(data: data, encoding: .utf8) else { return }

            let fallbackHome = URL(string: parent.homeURLString) ?? kDefaultHomeURL
            let js = "window.__vodumaxNavigateTab && window.__vodumaxNavigateTab(\(json));"
            webView.evaluateJavaScript(js) { [weak webView] result, _ in
                if tab.id == "home", (result as? Bool) != true {
                    webView?.load(URLRequest(url: fallbackHome))
                }
            }
        }

        func injectRemoteExtras(into webView: WKWebView) {
            if !parent.customCSS.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                if let encoded = try? JSONSerialization.data(withJSONObject: [parent.customCSS]),
                   let json = String(data: encoded, encoding: .utf8) {
                    let cssJS = """
                    (function(){
                      var arr = \(json);
                      var st = document.getElementById('__vx_remote_css') || document.createElement('style');
                      st.id = '__vx_remote_css';
                      st.textContent = arr[0];
                      (document.head || document.documentElement).appendChild(st);
                    })();
                    """
                    webView.evaluateJavaScript(cssJS, completionHandler: nil)
                }
            }

            if !parent.customJS.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                webView.evaluateJavaScript(parent.customJS, completionHandler: nil)
            }
        }

        func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
            if message.name == "adBlockStats" {
                DispatchQueue.main.async {
                    self.parent.blockedCount += 1
                }
                return
            }

            if message.name == "nativePlayer",
               let dict = message.body as? [String: Any],
               let urlStr = dict["url"] as? String,
               AdBlocker.isVideoStreamURL(urlStr),
               let streamURL = URL(string: urlStr) {

                let isPlayEvent = (dict["playEvent"] as? Bool) ?? false
                let referer = (dict["referer"] as? String) ?? webView?.url?.absoluteString
                let title = (dict["title"] as? String)
                let ua = webView?.customUserAgent ?? "Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Mobile/15E148"

                let req = StreamRequest(url: streamURL, referer: referer, userAgent: ua, title: title)

                DispatchQueue.main.async {
                    self.parent.detectedStream = req
                    if isPlayEvent && self.parent.autoOpenNativePlayer {
                        let now = Date()
                        if urlStr != self.lastOpenedURL || now.timeIntervalSince(self.lastOpenedTime) > 3.0 {
                            self.lastOpenedURL = urlStr
                            self.lastOpenedTime = now
                            self.parent.activeStream = req
                        }
                    }
                }
            }
        }

        func webView(_ webView: WKWebView,
                     decidePolicyFor navigationAction: WKNavigationAction,
                     decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
            guard let url = navigationAction.request.url else {
                decisionHandler(.cancel)
                return
            }

            if isBlocked(url) {
                DispatchQueue.main.async { self.parent.blockedCount += 1 }
                decisionHandler(.cancel)
                return
            }

            if parent.adBlockEnabled,
               navigationAction.navigationType == .linkActivated,
               navigationAction.targetFrame == nil {
                let currentHost = (webView.url?.host ?? "").lowercased()
                let nextHost = (url.host ?? "").lowercased()
                if currentHost != nextHost {
                    DispatchQueue.main.async { self.parent.blockedCount += 1 }
                    decisionHandler(.cancel)
                    return
                }
            }

            decisionHandler(.allow)
        }

        func webView(_ webView: WKWebView,
                     createWebViewWith configuration: WKWebViewConfiguration,
                     for navigationAction: WKNavigationAction,
                     windowFeatures: WKWindowFeatures) -> WKWebView? {
            if let url = navigationAction.request.url {
                let currentHost = (webView.url?.host ?? "").lowercased()
                let nextHost = (url.host ?? "").lowercased()
                if !isBlocked(url) && (nextHost == currentHost || nextHost.hasSuffix("." + currentHost)) {
                    webView.load(URLRequest(url: url))
                } else {
                    DispatchQueue.main.async { self.parent.blockedCount += 1 }
                }
            }
            return nil
        }

        func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
            DispatchQueue.main.async {
                self.parent.isLoading = true
                self.parent.errorText = nil
            }
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            injectRemoteExtras(into: webView)
            DispatchQueue.main.async {
                self.parent.isLoading = false
                self.parent.errorText = nil
            }
        }

        func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
            handle(error)
        }

        func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
            handle(error)
        }

        private func handle(_ error: Error) {
            let ns = error as NSError
            if ns.code == NSURLErrorCancelled || ns.code == 102 { return }
            DispatchQueue.main.async {
                self.parent.isLoading = false
                self.parent.errorText = ns.localizedDescription
            }
        }

        func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
            webView.reload()
        }

        func webView(_ webView: WKWebView, runJavaScriptAlertPanelWithMessage message: String,
                     initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping () -> Void) {
            completionHandler()
        }

        func webView(_ webView: WKWebView, runJavaScriptConfirmPanelWithMessage message: String,
                     initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping (Bool) -> Void) {
            completionHandler(false)
        }

        static let videoSnifferJS: String = #"""
        (function() {
          if (window.__vodumaxSniffer) return;
          window.__vodumaxSniffer = true;

          function isVideoUrl(u) {
            if (!u || typeof u !== 'string') return false;
            var l = u.toLowerCase();
            if (l.indexOf('http') !== 0) return false;
            if (l.indexOf('.m3u8') !== -1 || l.indexOf('.mp4') !== -1 || l.indexOf('.mkv') !== -1 || l.indexOf('.webm') !== -1 || l.indexOf('.mov') !== -1) {
              if (l.indexOf('doubleclick') !== -1 || l.indexOf('googlesyndication') !== -1 || l.indexOf('popads') !== -1 || l.indexOf('adsterra') !== -1) return false;
              return true;
            }
            return false;
          }

          function report(url, playEvent) {
            try {
              if (!isVideoUrl(url)) return;
              if (window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.nativePlayer) {
                window.webkit.messageHandlers.nativePlayer.postMessage({
                  url: url,
                  referer: window.location.href,
                  title: document.title || '',
                  playEvent: !!playEvent
                });
              }
            } catch(e) {}
          }

          function inspectVideo(v, playEvent) {
            if (!v) return;
            var src = v.currentSrc || v.src || '';
            if (!src) {
              var s = v.querySelector && v.querySelector('source[src]');
              if (s) src = s.src || s.getAttribute('src') || '';
            }
            if (isVideoUrl(src)) {
              report(src, playEvent);
              if (playEvent) {
                try { v.pause(); } catch(e) {}
              }
            }
          }

          document.addEventListener('play', function(e) {
            if (e.target && e.target.tagName === 'VIDEO') {
              inspectVideo(e.target, true);
            }
          }, true);

          document.addEventListener('loadedmetadata', function(e) {
            if (e.target && e.target.tagName === 'VIDEO') {
              inspectVideo(e.target, false);
            }
          }, true);

          if (window.HTMLMediaElement && window.HTMLMediaElement.prototype.play) {
            var origPlay = window.HTMLMediaElement.prototype.play;
            window.HTMLMediaElement.prototype.play = function() {
              try { inspectVideo(this, true); } catch(e) {}
              return origPlay.apply(this, arguments);
            };
          }

          if (window.fetch) {
            var origFetch = window.fetch;
            window.fetch = function(input) {
              try {
                var u = typeof input === 'string' ? input : (input && input.url);
                if (isVideoUrl(u)) report(u, false);
              } catch(e) {}
              return origFetch.apply(this, arguments);
            };
          }

          if (window.XMLHttpRequest && window.XMLHttpRequest.prototype.open) {
            var origOpen = window.XMLHttpRequest.prototype.open;
            window.XMLHttpRequest.prototype.open = function(method, url) {
              try {
                if (isVideoUrl(url)) report(url, false);
              } catch(e) {}
              return origOpen.apply(this, arguments);
            };
          }
        })();
        """#
    }
}
