import Foundation
import WebKit

enum AdBlocker {
    static let ruleIdentifier = "vodumax.adblocker.rules.v2"

    static let blockedDomains: [String] = [
        "doubleclick.net",
        "googlesyndication.com",
        "googleadservices.com",
        "adservice.google.com",
        "pagead2.googlesyndication.com",
        "googletagmanager.com",
        "googletagservices.com",
        "popads.net",
        "popcash.net",
        "propellerads.com",
        "propellerclick.com",
        "adsterra.com",
        "highperformanceformat.com",
        "effectivegatecpm.com",
        "profitablegate.com",
        "profitabledisplaynetwork.com",
        "topcreativeformat.com",
        "alwingulla.com",
        "monetag.com",
        "hilltopads.net",
        "hilltopads.com",
        "clickadu.com",
        "galaksion.com",
        "richads.com",
        "adcash.com",
        "admaven.com",
        "bidvertiser.com",
        "revenuehits.com",
        "outbrain.com",
        "taboola.com",
        "mgid.com",
        "revcontent.com",
        "zergnet.com",
        "onclickads.net",
        "onclickmax.com",
        "onclickperformance.com",
        "realsrv.com",
        "a-ads.com",
        "adspyglass.com",
        "adkernel.com",
        "pushground.com",
        "pushwelcome.com",
        "notix.io",
        "inpagepush.com",
        "histats.com",
        "amung.us",
        "statcounter.com",
        "scorecardresearch.com",
        "hotjar.com",
        "criteo.com",
        "adnxs.com",
        "rubiconproject.com",
        "pubmatic.com",
        "openx.net",
        "casalemedia.com",
        "smartadserver.com",
        "media.net",
        "mc.yandex.ru",
        "popunder.net",
        "clksite.com",
        "adk2x.com",
        "unityads.unity3d.com",
        "applovin.com",
        "ironsrc.com",
        "vungle.com",
        "adcolony.com",
        "chartboost.com",
        "tapjoy.com"
    ]

    static let blockedURLKeywords: [String] = [
        "popunder",
        "pop_under",
        "adserver",
        "adsense",
        "doubleclick",
        "/pagead/",
        "/ad_banner",
        "/pop.js",
        "invoke.js",
        "atOptions"
    ]

    static func compileRuleList(completion: @escaping (WKContentRuleList?) -> Void) {
        var rules: [[String: Any]] = []

        for domain in Set(blockedDomains) {
            let escaped = domain.replacingOccurrences(of: ".", with: "\\\\.")
            rules.append([
                "trigger": [
                    "url-filter": ".*://([^/]+\\\\.)?\(escaped)(/.*)?$",
                    "load-type": ["third-party"]
                ],
                "action": ["type": "block"]
            ])
        }

        let genericPatterns = [
            ".*/ads/.*",
            ".*/adserver/.*",
            ".*/popunder.*",
            ".*/pagead/.*",
            ".*/invoke\\.js.*",
            ".*doubleclick\\.net.*",
            ".*googlesyndication\\.com.*",
            ".*popads\\.net.*",
            ".*popcash\\.net.*",
            ".*adsterra.*",
            ".*propellerads.*"
        ]

        for pattern in genericPatterns {
            rules.append([
                "trigger": ["url-filter": pattern],
                "action": ["type": "block"]
            ])
        }

        rules.append([
            "trigger": ["url-filter": ".*"],
            "action": [
                "type": "css-display-none",
                "selector": ".adsbygoogle, ins.adsbygoogle, [id^='google_ads_'], .ad-banner, .ad-container, .ads-container, .popunder, .popup-ad, .sticky-ad, .floating-ad, .ad-overlay, iframe[src*='doubleclick'], iframe[src*='googlesyndication'], iframe[src*='popads'], iframe[src*='adsterra'], iframe[src*='propeller']"
            ]
        ])

        guard let jsonData = try? JSONSerialization.data(withJSONObject: rules),
              let jsonString = String(data: jsonData, encoding: .utf8) else {
            completion(nil)
            return
        }

        WKContentRuleListStore.default().compileContentRuleList(
            forIdentifier: ruleIdentifier,
            encodedContentRuleList: jsonString
        ) { ruleList, _ in
            DispatchQueue.main.async {
                completion(ruleList)
            }
        }
    }

    static func isBlockedURL(_ url: URL) -> Bool {
        let host = (url.host ?? "").lowercased()
        let full = url.absoluteString.lowercased()

        if let scheme = url.scheme?.lowercased(),
           scheme != "http", scheme != "https", scheme != "about", scheme != "blob", scheme != "data" {
            return true
        }

        for domain in blockedDomains {
            if host == domain || host.hasSuffix("." + domain) {
                return true
            }
        }

        for kw in blockedURLKeywords {
            if full.contains(kw) {
                return true
            }
        }

        return false
    }

    static func isVideoStreamURL(_ urlString: String) -> Bool {
        let lower = urlString.lowercased()
        guard lower.hasPrefix("http") else { return false }
        let blockedHints = ["doubleclick", "googlesyndication", "popads", "adsterra", "analytics", "pixel", "beacon", "preview.mp4", "blank.mp4"]
        if blockedHints.contains(where: { lower.contains($0) }) { return false }

        return lower.contains(".m3u8")
            || lower.contains(".mp4")
            || lower.contains(".mkv")
            || lower.contains(".webm")
            || lower.contains(".mov")
    }

    static let cleanupScriptSource: String = #"""
    (function() {
      if (window.__vodumaxAdShield) return;
      window.__vodumaxAdShield = true;

      function notifyBlock() {
        try {
          if (window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.adBlockStats) {
            window.webkit.messageHandlers.adBlockStats.postMessage(1);
          }
        } catch(e) {}
      }

      try {
        Object.defineProperty(window, 'open', {
          value: function() { notifyBlock(); return null; },
          writable: false,
          configurable: true
        });
      } catch(e) {
        window.open = function() { notifyBlock(); return null; };
      }

      function injectStyle() {
        if (document.getElementById('__vodumax_ad_css')) return;
        var st = document.createElement('style');
        st.id = '__vodumax_ad_css';
        st.textContent = `
          .adsbygoogle, ins.adsbygoogle, [id^="google_ads_"], [id^="div-gpt-ad"],
          .ad-banner, .ad-container, .ads-container, .ad-box, .ad-wrap, .ad-wrapper,
          .popup-ad, .popunder, .sticky-ad, .floating-ad, .ad-overlay, .bottom-ad,
          [class*="popunder"], [id*="popunder"],
          iframe[src*="doubleclick"], iframe[src*="googlesyndication"],
          iframe[src*="popads"], iframe[src*="popcash"], iframe[src*="adsterra"],
          iframe[src*="propeller"], iframe[src*="monetag"],
          iframe[src*="highperformanceformat"], iframe[src*="effectivegatecpm"] {
            display: none !important;
            visibility: hidden !important;
            pointer-events: none !important;
            height: 0 !important;
            width: 0 !important;
            max-height: 0 !important;
            overflow: hidden !important;
          }
          body {
            padding-bottom: 92px !important;
            -webkit-touch-callout: none !important;
          }
        `;
        (document.head || document.documentElement).appendChild(st);
      }

      // إخفاء شريط التنقل السفلي الخاص بالموقع ليظهر شريط Liquid Glass الأصلي بدلاً منه
      function hideWebBottomBars() {
        if (window.self !== window.top) return;
        try {
          var vh = window.innerHeight || 844;
          var vw = window.innerWidth || 390;
          var candidates = document.querySelectorAll('nav, footer, [role="navigation"], [role="tablist"], div');
          for (var i = 0; i < candidates.length; i++) {
            var el = candidates[i];
            if (el.__vxHiddenBar) continue;
            var cs = window.getComputedStyle(el);
            if (cs.position !== 'fixed' && cs.position !== 'sticky') continue;
            var r = el.getBoundingClientRect();
            var isBottom = r.bottom >= vh - 8 && r.height >= 40 && r.height <= 110 && r.width >= vw * 0.85;
            if (!isBottom) continue;
            var txt = (el.innerText || '');
            var isNavBar = (el.tagName === 'NAV') || el.querySelectorAll('a, button').length >= 3 ||
              txt.indexOf('الرئيسية') !== -1 || txt.indexOf('أفلام') !== -1 || txt.indexOf('مسلسلات') !== -1;
            if (isNavBar) {
              el.style.setProperty('display', 'none', 'important');
              el.style.setProperty('visibility', 'hidden', 'important');
              el.style.setProperty('pointer-events', 'none', 'important');
              el.__vxHiddenBar = true;
            }
          }
        } catch(e) {}
      }

      function cleanOverlays() {
        try {
          var vw = window.innerWidth || 390;
          var vh = window.innerHeight || 844;
          var els = document.querySelectorAll('div, a, section, aside');
          for (var i = 0; i < els.length; i++) {
            var el = els[i];
            if (el.querySelector && el.querySelector('video, iframe')) continue;
            var cs = window.getComputedStyle(el);
            if (cs.position === 'fixed' || cs.position === 'absolute') {
              var z = parseInt(cs.zIndex, 10);
              if (!isNaN(z) && z >= 9999) {
                var r = el.getBoundingClientRect();
                var text = (el.innerText || '').trim();
                var op = parseFloat(cs.opacity);
                var isHuge = r.width >= vw * 0.7 && r.height >= vh * 0.5;
                var isTransparent = op < 0.08 || cs.backgroundColor === 'rgba(0, 0, 0, 0)' || cs.backgroundColor === 'transparent';
                if (isHuge && isTransparent && text.length === 0) {
                  el.remove();
                  notifyBlock();
                }
              }
            }
          }
        } catch(e) {}
      }

      document.addEventListener('click', function(e) {
        var a = e.target && e.target.closest ? e.target.closest('a[target="_blank"]') : null;
        if (!a || !a.href) return;
        var h = a.href.toLowerCase();
        var bad = ['popads','popcash','adsterra','propeller','doubleclick','googlesyndication','monetag','effectivegatecpm','highperformanceformat','clickadu','hilltopads','galaksion','adcash'];
        for (var i = 0; i < bad.length; i++) {
          if (h.indexOf(bad[i]) !== -1) {
            e.preventDefault();
            e.stopPropagation();
            notifyBlock();
            return false;
          }
        }
      }, true);

      // دالة التنقل من شريط Liquid Glass الأصلي
      window.__vodumaxNavigateTab = function(labels) {
        try {
          var items = document.querySelectorAll('nav a, nav button, [role="navigation"] a, [role="navigation"] button, a, button');
          for (var j = 0; j < labels.length; j++) {
            var target = labels[j];
            for (var i = 0; i < items.length; i++) {
              var el = items[i];
              var txt = (el.innerText || el.textContent || el.getAttribute('aria-label') || '').trim();
              if (txt === target) {
                el.click();
                return true;
              }
            }
          }
          // بحث احتياطي
          for (var j2 = 0; j2 < labels.length; j2++) {
            var t2 = labels[j2];
            for (var i2 = 0; i2 < items.length; i2++) {
              var el2 = items[i2];
              var txt2 = (el2.innerText || el2.textContent || '').trim();
              if (txt2.length > 0 && txt2.length <= 20 && txt2.indexOf(t2) !== -1) {
                el2.click();
                return true;
              }
            }
          }
        } catch(e) {}
        return false;
      };

      function runAll() {
        injectStyle();
        hideWebBottomBars();
        cleanOverlays();
      }

      if (document.readyState === 'loading') {
        document.addEventListener('DOMContentLoaded', runAll);
      } else {
        runAll();
      }

      var timer = null;
      var obs = new MutationObserver(function() {
        if (timer) return;
        timer = setTimeout(function() {
          timer = null;
          runAll();
        }, 400);
      });
      obs.observe(document.documentElement, { childList: true, subtree: true });
    })();
    """#
}
