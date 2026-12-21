import SwiftUI
import WebKit
import CoreMotion

@main
struct PocketBreakApp: App {
    var body: some Scene {
        WindowGroup {
            WebView().ignoresSafeArea().statusBarHidden(true).background(Color.black)
        }
    }
}

struct WebView: UIViewRepresentable {
    final class Coordinator {
        let motion = CMMotionManager()
        deinit { motion.stopDeviceMotionUpdates() }
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        let css = "#phone{max-width:none!important;max-height:none!important;border:0!important;border-radius:0!important}"
        let js = "const s=document.createElement('style');s.textContent='\(css)';document.head.append(s);"
        config.userContentController.addUserScript(
            WKUserScript(source: js, injectionTime: .atDocumentEnd, forMainFrameOnly: true))

        let web = WKWebView(frame: .zero, configuration: config)
        web.isOpaque = false
        web.backgroundColor = .black
        web.scrollView.isScrollEnabled = false
        web.scrollView.contentInsetAdjustmentBehavior = .never

        if let url = Bundle.main.url(forResource: "index", withExtension: "html") {
            web.loadFileURL(url, allowingReadAccessTo: url.deletingLastPathComponent())
        }

        let motion = context.coordinator.motion
        if motion.isDeviceMotionAvailable {
            motion.deviceMotionUpdateInterval = 1.0 / 60.0
            motion.startDeviceMotionUpdates(to: .main) { [weak web] data, _ in
                guard let d = data else { return }
                // gravity plus the phone's own movement, so shaking throws the icons
                let x = d.gravity.x + d.userAcceleration.x * 2.5
                let y = d.gravity.y + d.userAcceleration.y * 2.5
                web?.evaluateJavaScript("window.nativeTilt && nativeTilt(\(x), \(-y))", completionHandler: nil)
            }
        }
        return web
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {}
}
