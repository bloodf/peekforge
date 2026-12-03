import AppKit
import SceneKit
import WebKit

/// Builds the preview view for a file. Used by the Quick Look extension and the host app.
public enum PreviewFactory {
    @MainActor
    public static func makeView(for url: URL) async throws -> NSView {
        let ext = url.pathExtension.lowercased()
        if ModelLoader.markdownExtensions.contains(ext) {
            let data = try Data(contentsOf: url)
            let text = String(data: data, encoding: .utf8) ?? String(decoding: data, as: UTF8.self)
            let view = MarkdownPreviewView()
            try await view.render(text)
            return view
        }
        let scene = try await Task.detached(priority: .userInitiated) { try ModelLoader.load(url) }.value
        let stage = SceneStage(scene: scene, zUp: ModelLoader.zUpExtensions.contains(ext))
        return ModelPreviewView(stage: stage, title: url.lastPathComponent)
    }
}

final class ModelPreviewView: NSView {
    private let scnView = SCNView()

    init(stage: SceneStage, title: String) {
        super.init(frame: NSRect(x: 0, y: 0, width: 800, height: 600))
        scnView.scene = stage.scene
        scnView.pointOfView = stage.camera
        scnView.allowsCameraControl = true
        scnView.defaultCameraController.interactionMode = .orbitTurntable
        scnView.defaultCameraController.inertiaEnabled = true
        scnView.defaultCameraController.target = SCNVector3Zero
        scnView.antialiasingMode = .multisampling4X
        scnView.backgroundColor = .underPageBackgroundColor
        scnView.autoresizingMask = [.width, .height]
        scnView.frame = bounds
        addSubview(scnView)

        let label = NSTextField(labelWithString: "\(title)  ·  \(stage.summary)")
        label.font = .monospacedDigitSystemFont(ofSize: 11, weight: .regular)
        label.textColor = .secondaryLabelColor
        label.translatesAutoresizingMaskIntoConstraints = false
        addSubview(label)
        NSLayoutConstraint.activate([
            label.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 12),
            label.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -10),
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }
}

final class MarkdownPreviewView: NSView, WKNavigationDelegate {
    private let webView: WKWebView
    private var loaded: CheckedContinuation<Void, Error>?

    init() {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        webView = WKWebView(frame: NSRect(x: 0, y: 0, width: 800, height: 600), configuration: config)
        super.init(frame: webView.frame)
        webView.navigationDelegate = self
        webView.autoresizingMask = [.width, .height]
        addSubview(webView)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    @MainActor
    func render(_ markdown: String) async throws {
        guard let web = Bundle(for: MarkdownPreviewView.self).url(forResource: "Web", withExtension: nil) else {
            throw CocoaError(.fileNoSuchFile)
        }
        try await withCheckedThrowingContinuation { continuation in
            loaded = continuation
            webView.loadFileURL(web.appendingPathComponent("index.html"), allowingReadAccessTo: web)
        }
        _ = try await webView.callAsyncJavaScript("return await window.render(text)",
                                                  arguments: ["text": markdown], contentWorld: .page)
    }

    /// Test hook: evaluates JS in the rendered page.
    func evaluate(_ script: String) async throws -> Any? {
        try await webView.evaluateJavaScript(script)
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        loaded?.resume()
        loaded = nil
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        loaded?.resume(throwing: CocoaError(.executableLoad))
        loaded = nil
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        loaded?.resume(throwing: error)
        loaded = nil
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        loaded?.resume(throwing: error)
        loaded = nil
    }

    /// Only the bundled page and in-page anchors; external links open in the default browser.
    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction,
                 decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        guard let url = action.request.url else { return decisionHandler(.cancel) }
        if url.isFileURL, url.path.hasPrefix(Bundle(for: MarkdownPreviewView.self).bundlePath) { return decisionHandler(.allow) }
        if action.navigationType == .linkActivated, ["http", "https", "mailto"].contains(url.scheme ?? "") {
            NSWorkspace.shared.open(url)
        }
        decisionHandler(.cancel)
    }
}
