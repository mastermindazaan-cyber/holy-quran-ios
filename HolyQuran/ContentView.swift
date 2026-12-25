import SwiftUI
import WebKit

struct ContentView: View {
    var body: some View {
        QuranWebView()
            .ignoresSafeArea(.container, edges: .bottom)
            .background(Color(red: 0.992, green: 0.965, blue: 0.890))
    }
}

struct QuranWebView: UIViewRepresentable {
    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.allowsInlineMediaPlayback = true
        config.mediaTypesRequiringUserActionForPlayback = []
        // Bridge so the web update-checker / external links work on iOS too.
        config.userContentController.add(context.coordinator, name: "iosBridge")
        let shim = """
        window.Android = {
          fetchText: function(url, cb) {
            window.__iosFetchCallback = cb;
            window.webkit.messageHandlers.iosBridge.postMessage({type:'fetchText', url:url});
          },
          openExternal: function(url) {
            window.webkit.messageHandlers.iosBridge.postMessage({type:'openExternal', url:url});
          }
        };
        """
        config.userContentController.addUserScript(
            WKUserScript(source: shim, injectionTime: .atDocumentStart, forMainFrameOnly: true))

        let webView = WKWebView(frame: .zero, configuration: config)
        webView.navigationDelegate = context.coordinator
        webView.allowsBackForwardNavigationGestures = true
        webView.scrollView.bounces = true
        webView.isOpaque = false
        webView.backgroundColor = UIColor(red: 0.992, green: 0.965, blue: 0.890, alpha: 1)
        context.coordinator.webView = webView

        if let indexURL = Bundle.main.url(forResource: "index", withExtension: "html", subdirectory: "web") {
            webView.loadFileURL(indexURL, allowingReadAccessTo: indexURL.deletingLastPathComponent())
        }
        return webView
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {}

    final class Coordinator: NSObject, WKNavigationDelegate, WKScriptMessageHandler {
        weak var webView: WKWebView?

        func userContentController(_ userContentController: WKUserContentController,
                                   didReceive message: WKScriptMessage) {
            guard let body = message.body as? [String: Any],
                  let type = body["type"] as? String,
                  let urlString = body["url"] as? String,
                  let url = URL(string: urlString) else { return }
            if type == "openExternal" {
                UIApplication.shared.open(url)
            } else if type == "fetchText" {
                var request = URLRequest(url: url)
                request.cachePolicy = .reloadIgnoringLocalCacheData
                request.timeoutInterval = 10
                URLSession.shared.dataTask(with: request) { [weak self] data, _, error in
                    let text = data.flatMap { String(data: $0, encoding: .utf8) } ?? ""
                    let ok = error == nil && !text.isEmpty
                    let payload: [String: Any] = ["ok": ok, "text": text]
                    let json = (try? JSONSerialization.data(withJSONObject: payload))
                        .flatMap { String(data: $0, encoding: .utf8) } ?? "{\"ok\":false,\"text\":\"\"}"
                    DispatchQueue.main.async {
                        self?.webView?.evaluateJavaScript(
                            "window.__iosFetchCallback && window.__iosFetchCallback(\(json));")
                    }
                }.resume()
            }
        }

        // Keep the app inside the bundled pages; open other links in Safari.
        func webView(_ webView: WKWebView,
                     decidePolicyFor navigationAction: WKNavigationAction,
                     decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
            if let url = navigationAction.request.url,
               url.scheme == "http" || url.scheme == "https",
               navigationAction.navigationType == .linkActivated {
                UIApplication.shared.open(url)
                decisionHandler(.cancel)
                return
            }
            decisionHandler(.allow)
        }
    }
}
