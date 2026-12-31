// The same page, files and calls as App/Shell/WebFight.swift, in a window on a Mac: WebKit with Metal, but without the simulator's slowness.
// swiftc -O mac.swift -o mac; ./mac folder out seconds
import Cocoa
import WebKit

final class Host: NSObject, NSApplicationDelegate, WKURLSchemeHandler, WKScriptMessageHandler {
    let folder = URL(fileURLWithPath: CommandLine.arguments[1]), out = CommandLine.arguments[2], end = Int(CommandLine.arguments[3])!
    var window: NSWindow!, view: WKWebView!, second = 0
    static let watch = """
        const Context_ = window.AudioContext, heard = [], wrong = [];
        window.AudioContext = class extends Context_ { constructor(...a) { super(...a); heard.push(this); } };
        let drawn = 0; const frame_ = window.requestAnimationFrame.bind(window); (function count() { drawn++; frame_(count); })();
        addEventListener('error', e => wrong.push(e.message)); addEventListener('webglcontextlost', e => wrong.unshift('CONTEXT LOST ' + e.statusMessage), true); console.error = (...a) => wrong.push(a.join(' ').slice(0, 200));
        window.watched = () => { const gl = document.createElement('canvas').getContext('webgl2'), info = gl?.getExtension('WEBGL_debug_renderer_info'); return JSON.stringify({ said: window.said, clock: +(performance.now() / 1000).toFixed(1), sound: heard.map(c => [c.state, +c.currentTime.toFixed(1)]), drawn, gpu: gl && gl.getParameter(info ? info.UNMASKED_RENDERER_WEBGL : gl.RENDERER), wrong: wrong.slice(0, 3) }); };
        """

    func applicationDidFinishLaunching(_ note: Notification) {
        let setup = WKWebViewConfiguration()
        setup.mediaTypesRequiringUserActionForPlayback = []
        setup.setURLSchemeHandler(self, forURLScheme: "fight")
        setup.userContentController.add(self, name: "fight")
        setup.userContentController.addUserScript(WKUserScript(source: Self.watch, injectionTime: .atDocumentStart, forMainFrameOnly: true))
        window = NSWindow(contentRect: NSRect(x: 50, y: 50, width: 640, height: 480), styleMask: [.titled], backing: .buffered, defer: false)
        view = WKWebView(frame: window.contentView!.bounds, configuration: setup)
        window.contentView!.addSubview(view)
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        view.load(URLRequest(url: URL(string: "fight://localhost/index.html")!))
        Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [self] _ in
            second += 1
            view.evaluateJavaScript("key(90, \(second % 3 == 0)); 0")
            if second == end / 2 { view.evaluateJavaScript("sleep(true); 0") } else if second == end / 2 + 8 { view.evaluateJavaScript("sleep(false); 0") }
            if second % 5 == 0 { view.evaluateJavaScript("watched()") { said, wrong in print(self.second, said ?? wrong ?? "nothing"); fflush(stdout) } }
            if second % 10 == 0 { let n = second; view.takeSnapshot(with: nil) { picture, _ in
                guard let data = picture?.tiffRepresentation, let map = NSBitmapImageRep(data: data) else { return }
                try? map.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: "\(self.out)-\(String(format: "%03d", n)).png"))
            } }
            if second >= end { exit(0) }
        }
    }
    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) { print("SAID", message.body); fflush(stdout) }
    func webView(_ webView: WKWebView, start task: WKURLSchemeTask) {
        let url = task.request.url!, types = ["html": "text/html", "js": "text/javascript", "wasm": "application/wasm"]
        guard let data = try? Data(contentsOf: folder.appendingPathComponent(url.lastPathComponent)) else { return task.didFailWithError(URLError(.fileDoesNotExist)) }
        task.didReceive(HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: ["Content-Type": types[url.pathExtension] ?? "application/octet-stream", "Content-Length": "\(data.count)"])!)
        task.didReceive(data)
        task.didFinish()
    }
    func webView(_ webView: WKWebView, stop task: WKURLSchemeTask) {}
}
let app = NSApplication.shared, host = Host()
app.delegate = host
app.setActivationPolicy(.regular)
app.run()
