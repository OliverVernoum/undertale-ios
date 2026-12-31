import WebKit

/// A fan fight that is a page: its engine (Godot) and its files are in its folder, and nothing comes from the internet. The app's own buttons and pause menu stay around it. The page is tools/cats/shell.html.
/// shortcut: its saves are the page's own, in the app's WebKit store and not in the Saves folder; copy them out once a fight has saves worth keeping.
@MainActor
final class WebFight: NSObject, WKURLSchemeHandler, WKScriptMessageHandler, WKNavigationDelegate {
    private(set) var view: WKWebView!
    private let folder: URL
    /// "started", "ended" or "error: ..."
    private let says: (String) -> Void
    private var asleep = false, started = false

    init(folder: URL, says: @escaping (String) -> Void) {
        self.folder = folder
        self.says = says
        super.init()
        let setup = WKWebViewConfiguration()
        setup.mediaTypesRequiringUserActionForPlayback = []
        setup.allowsInlineMediaPlayback = true
        setup.setURLSchemeHandler(self, forURLScheme: "fight")
        setup.userContentController.add(self, name: "fight")
        setup.userContentController.addUserScript(WKUserScript(source: Self.silentMode, injectionTime: .atDocumentStart, forMainFrameOnly: true))
        #if DEBUG
        if UserDefaults.standard.bool(forKey: "rehearse") { setup.userContentController.addUserScript(WKUserScript(source: Self.watch, injectionTime: .atDocumentStart, forMainFrameOnly: true)) }
        #endif
        view = WKWebView(frame: .zero, configuration: setup)
        view.navigationDelegate = self
        view.isUserInteractionEnabled = false
        view.isOpaque = false
        view.backgroundColor = .black
        view.scrollView.contentInsetAdjustmentBehavior = .never
        view.load(URLRequest(url: URL(string: "fight://localhost/index.html")!)) // of localhost, so WebKit trusts it with sound worklets
    }

    func key(_ code: Int32, _ down: Bool) { if started { run("key(\(code), \(down))") } }

    func sleep(_ on: Bool) {
        asleep = on
        if started { run("\(Self.silentMode); sleep(\(on)); wake()") }
    }

    /// WebKit plays a page's sound in a process and audio session of its own, which is mute in silent mode whatever this app's session says.
    private static var silentMode: String {
        "if (navigator.audioSession) navigator.audioSession.type = '\(UserDefaults.standard.bool(forKey: AppSettings.playInSilentMode) ? "playback" : "auto")'"
    }

    /// The handler and the page hold on to each other.
    func stop() {
        view.configuration.userContentController.removeScriptMessageHandler(forName: "fight")
        view.navigationDelegate = nil
        view.stopLoading()
        view.loadHTMLString("", baseURL: nil)
        view.removeFromSuperview()
    }

    #if DEBUG
    /// `-rehearse YES`: Z every three seconds as from the button, the pause menu for ten seconds after 100, and what the page says about itself in the log.
    func rehearse(pause: @escaping () -> Void, resume: @escaping () -> Void) {
        guard UserDefaults.standard.bool(forKey: "rehearse") else { return }
        var second = 0
        Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] timer in
            MainActor.assumeIsolated {
                guard let self, self.view.superview != nil else { return timer.invalidate() }
                second += 1
                if second % 3 == 0 { InputHub.shared.press(.confirm, source: "rehearsal") } else if second % 3 == 1 { InputHub.shared.release(.confirm, source: "rehearsal") }
                if second == 100 { pause() } else if second == 110 { resume() }
                if second % 5 == 0 { self.view.evaluateJavaScript("watched()") { said, wrong in print("REHEARSAL", second, said ?? wrong ?? "nothing") } }
            }
        }
    }

    private static let watch = """
        const Context_ = window.AudioContext, heard = [], wrong = [];
        window.AudioContext = class extends Context_ { constructor(...a) { super(...a); heard.push(this); } };
        let drawn = 0; const frame_ = window.requestAnimationFrame.bind(window); (function count() { drawn++; frame_(count); })();
        addEventListener('error', e => wrong.push(e.message)); addEventListener('webglcontextlost', e => wrong.push('context lost: ' + e.statusMessage), true); console.error = (...a) => wrong.push(a.join(' ').slice(0, 200));
        window.watched = () => JSON.stringify({ said: window.said, session: [navigator.audioSession?.type, navigator.audioSession?.state], secure: isSecureContext, clock: +(performance.now() / 1000).toFixed(1), sound: heard.map(c => [c.state, +c.currentTime.toFixed(1), c.sampleRate]), drawn, wrong: wrong.slice(-4) });
        """
    #endif

    private func run(_ script: String) { view.evaluateJavaScript(script + "; 0") }

    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        guard let text = message.body as? String else { return }
        if text == "started" {
            started = true
            sleep(asleep)
        }
        says(text)
    }

    func webView(_ webView: WKWebView, start task: WKURLSchemeTask) {
        let url = task.request.url!, name = url.lastPathComponent
        let types = ["html": "text/html", "js": "text/javascript", "wasm": "application/wasm"]
        guard FanFight.isOfPage(name), let data = try? Data(contentsOf: folder.appendingPathComponent(name), options: .mappedIfSafe) else {
            task.didReceive(HTTPURLResponse(url: url, statusCode: 404, httpVersion: nil, headerFields: nil)!)
            task.didFinish()
            return
        }
        task.didReceive(HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: [
            "Content-Type": types[url.pathExtension] ?? "application/octet-stream", "Content-Length": "\(data.count)"])!)
        task.didReceive(data)
        task.didFinish()
    }

    func webView(_ webView: WKWebView, stop task: WKURLSchemeTask) {}

    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction) async -> WKNavigationActionPolicy {
        ["fight", "about"].contains(action.request.url?.scheme) ? .allow : .cancel
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) { says("error: The fight was stopped by iOS, which may have run out of memory.") }
}
