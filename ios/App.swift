import SwiftUI
import WebKit
import CoreMotion
import Compression

func gunzip(_ d: Data) -> Data? {
    let b = [UInt8](d)
    guard b.count > 18, b[0] == 0x1f, b[1] == 0x8b else { return nil }
    var i = 10
    let f = b[3]
    if f & 4 != 0 { guard i + 2 <= b.count else { return nil }; i += 2 + Int(b[i]) + (Int(b[i + 1]) << 8) }
    if f & 8 != 0 { while i < b.count && b[i] != 0 { i += 1 }; i += 1 }
    if f & 16 != 0 { while i < b.count && b[i] != 0 { i += 1 }; i += 1 }
    if f & 2 != 0 { i += 2 }
    guard i < b.count - 8 else { return nil }
    let body = Data(b[i..<(b.count - 8)])
    let cap = min(max(body.count * 20, 1 << 20), 256 << 20)
    let dst = UnsafeMutablePointer<UInt8>.allocate(capacity: cap)
    defer { dst.deallocate() }
    let n = body.withUnsafeBytes { src -> Int in
        guard let p = src.bindMemory(to: UInt8.self).baseAddress else { return 0 }
        return compression_decode_buffer(dst, cap, p, body.count, nil, COMPRESSION_ZLIB)
    }
    return n > 0 ? Data(bytes: dst, count: n) : nil
}

final class Bridge: NSObject, WKScriptMessageHandler {
    weak var web: WKWebView?
    func handleIPA(_ op: String, _ d: [String: Any]) {
        let name = (d["name"] as? String ?? "").filter { $0.isLetter || $0.isNumber || $0 == "." || $0 == "-" || $0 == "_" }
        guard !name.isEmpty else { return }
        let f = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("IPAs").appendingPathComponent(name + ".ipa")
        if op == "rmipa" { try? FileManager.default.removeItem(at: f); return }
        guard FileManager.default.fileExists(atPath: f.path) else { return }
        DispatchQueue.main.async {
            guard let root = UIApplication.shared.connectedScenes
                .compactMap({ ($0 as? UIWindowScene)?.keyWindow }).first?.rootViewController else { return }
            let vc = UIActivityViewController(activityItems: [f], applicationActivities: nil)
            vc.popoverPresentationController?.sourceView = root.view
            root.present(vc, animated: true)
        }
    }

    func userContentController(_ c: WKUserContentController, didReceive m: WKScriptMessage) {
        guard let d = m.body as? [String: Any], let op = d["op"] as? String else { return }
        if op == "share" || op == "rmipa" { handleIPA(op, d); return }
        guard let s = d["url"] as? String,
              let u = URL(string: s) ?? s.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed).flatMap({ URL(string: $0) }),
              ["https", "http", "livecontainer"].contains(u.scheme ?? "") else { return }
        if op != "open" && u.scheme == "livecontainer" { return }
        if op == "open" {
            UIApplication.shared.open(u)
        } else if op == "download", let id = d["id"] as? Int {
            let name = (d["name"] as? String ?? "package").filter { $0.isLetter || $0.isNumber || $0 == "." || $0 == "-" || $0 == "_" }
            let isIpa = (d["dir"] as? String) == "IPAs"
            var req = URLRequest(url: u)
            req.timeoutInterval = isIpa ? 300 : 60
            req.setValue("Telesphoreo APT-HTTP/1.0.592", forHTTPHeaderField: "User-Agent")
            URLSession.shared.downloadTask(with: req) { [weak self] tmp, resp, _ in
                var size = -1
                if let code = (resp as? HTTPURLResponse)?.statusCode, code != 200 { size = -code }
                if let tmp = tmp, (resp as? HTTPURLResponse)?.statusCode == 200 {
                    let fm = FileManager.default
                    let dir = fm.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent(isIpa ? "IPAs" : "Tweaks")
                    try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
                    let dest = dir.appendingPathComponent(name + (isIpa ? ".ipa" : ".deb"))
                    try? fm.removeItem(at: dest)
                    if (try? fm.moveItem(at: tmp, to: dest)) != nil {
                        size = (try? dest.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0
                    }
                }
                DispatchQueue.main.async {
                    self?.web?.evaluateJavaScript("nativeDl(\(id),\(size))", completionHandler: nil)
                }
            }.resume()
        } else if op == "fetch", let id = d["id"] as? Int {
            var r = URLRequest(url: u)
            r.timeoutInterval = 25
            r.setValue("Telesphoreo APT-HTTP/1.0.592", forHTTPHeaderField: "User-Agent")
            URLSession.shared.dataTask(with: r) { [weak self] data, resp, _ in
                var b64 = "null"
                if let data = data, (resp as? HTTPURLResponse)?.statusCode == 200 {
                    let out = s.hasSuffix(".gz") ? gunzip(data) : data
                    if let out = out { b64 = "\"" + out.base64EncodedString() + "\"" }
                }
                DispatchQueue.main.async {
                    self?.web?.evaluateJavaScript("nativeNet(\(id),\(b64))", completionHandler: nil)
                }
            }.resume()
        }
    }
}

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
        let bridge = Bridge()
        deinit { motion.stopDeviceMotionUpdates() }
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        let css = "#phone{max-width:none!important;max-height:none!important;border:0!important;border-radius:0!important}"
        let js = "const s=document.createElement('style');s.textContent='\(css)';document.head.append(s);"
        config.userContentController.addUserScript(
            WKUserScript(source: js, injectionTime: .atDocumentEnd, forMainFrameOnly: true))

        config.userContentController.add(context.coordinator.bridge, name: "net")
        let web = WKWebView(frame: .zero, configuration: config)
        context.coordinator.bridge.web = web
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
