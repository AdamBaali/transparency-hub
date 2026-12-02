// The app window. The page talks to Swift over a WebKit message bridge, so
// there is no local web server and no open port.
import Cocoa
import WebKit

final class AppDelegate: NSObject, NSApplicationDelegate, WKScriptMessageHandler, WKNavigationDelegate {
    var window: NSWindow!
    var web: WKWebView!
    let knowledge = Knowledge.load()
    var timer: Timer?

    func applicationDidFinishLaunching(_ note: Notification) {
        startCollector()

        let config = WKWebViewConfiguration()
        config.userContentController.add(self, name: "hub")
        web = WKWebView(frame: .zero, configuration: config)
        web.navigationDelegate = self

        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1240, height: 820),
                          styleMask: [.titled, .closable, .resizable, .miniaturizable, .fullSizeContentView],
                          backing: .buffered, defer: false)
        window.title = "Transparency Hub"
        window.titlebarAppearsTransparent = true
        window.minSize = NSSize(width: 720, height: 520)
        window.contentView = web
        window.center()
        window.setFrameAutosaveName("main")
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)

        let page = Bundle.main.url(forResource: "index", withExtension: "html")!
        web.loadFileURL(page, allowingReadAccessTo: page.deletingLastPathComponent())
        timer = Timer.scheduledTimer(withTimeInterval: 30, repeats: true) { [weak self] _ in self?.push() }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ app: NSApplication) -> Bool { true }

    /// One admin prompt per launch. The collector exits when this app does.
    func startCollector() {
        let me = Bundle.main.executablePath!
        let user = NSUserName()
        let cmd = [me, "collect", "--out", copyDir().path, "--owner", user, "--loop", String(getpid())]
            .map { "'" + $0.replacingOccurrences(of: "'", with: "'\\''") + "'" }.joined(separator: " ")
        let shell = (cmd + " >/dev/null 2>&1 &").replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"")
        let script = "do shell script \"\(shell)\" with administrator privileges with prompt \"Transparency Hub needs your password to read what monitoring tools are set up on this Mac. It only reads.\""
        DispatchQueue.global().async {
            var err: NSDictionary?
            NSAppleScript(source: script)?.executeAndReturnError(&err)
            // Give the first copy a moment, then show it.
            DispatchQueue.main.asyncAfter(deadline: .now() + 2) { self.push() }
        }
    }

    func push() {
        DispatchQueue.global().async {
            let payload = uiPayload(knowledge: self.knowledge, mode: UserDefaults.standard.string(forKey: "mode") ?? "simple")
            guard let d = try? JSONSerialization.data(withJSONObject: payload) else { return }
            let js = "window.hub && window.hub.setData(\(String(decoding: d, as: UTF8.self)))"
            DispatchQueue.main.async { self.web.evaluateJavaScript(js) }
        }
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) { push() }

    // Links such as a report's GitHub source open in the default browser, not in this window.
    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction, decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        if let url = action.request.url, ["http", "https"].contains(url.scheme ?? "") {
            NSWorkspace.shared.open(url)
            decisionHandler(.cancel)
        } else {
            decisionHandler(.allow)
        }
    }

    func userContentController(_ c: WKUserContentController, didReceive message: WKScriptMessage) {
        guard let m = message.body as? [String: Any], let type = m["type"] as? String else { return }
        switch type {
        case "mode": UserDefaults.standard.set(m["mode"] as? String, forKey: "mode")
        case "refresh": push()
        case "ai": explainWithAppleAI(name: m["name"] as? String ?? "")
        default: break
        }
    }

    /// Optional. Runs only when the user clicks, with Apple's on-device model.
    func explainWithAppleAI(name: String) {
        Task.detached {
            let snap = loadSnapshot(knowledge: self.knowledge)
            var result: [String: Any] = ["name": name]
            if let r = snap.reports.first(where: { $0["name"] as? String == name }) {
                let rows = Array(((r["latest_rows"] as? [[String: Any]]) ?? []).prefix(25))
                let sample = (try? JSONSerialization.data(withJSONObject: rows)).map { String(decoding: $0, as: UTF8.self).prefix(4000) } ?? ""
                let prompt = "Cover what this report looks at, what it found on this Mac, why an organisation runs it, and what it cannot see.\n\nReport: \(str(r["title"])) (\(str(r["interval"])))\nSQL:\n\(str(r["query"]))\nLatest result sample: \(sample)"
                let a = await askAppleAI(prompt)
                if let t = a.text { result["text"] = t } else { result["error"] = a.error ?? "No answer." }
            } else {
                result["error"] = "Report not found."
            }
            let d = try! JSONSerialization.data(withJSONObject: result)
            await MainActor.run { self.web.evaluateJavaScript("window.hub.aiResult(\(String(decoding: d, as: UTF8.self)))") }
        }
    }
}

func runApp() -> Never {
    let app = NSApplication.shared
    let delegate = AppDelegate()
    app.delegate = delegate
    app.setActivationPolicy(.regular)
    app.run()
    exit(0)
}
