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
        if started { run("sleep(\(on))") }
    }

    /// The handler and the page hold on to each other.
    func stop() {
        view.configuration.userContentController.removeScriptMessageHandler(forName: "fight")
        view.navigationDelegate = nil
        view.stopLoading()
        view.loadHTMLString("", baseURL: nil)
        view.removeFromSuperview()
    }

    private func run(_ script: String) { view.evaluateJavaScript(script + "; 0") }

    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        guard let text = message.body as? String else { return }
        if text == "started" {
            started = true
            if asleep { sleep(true) }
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
