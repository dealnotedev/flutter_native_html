import Foundation
import UIKit
import WebKit

@main
final class AppDelegate: UIResponder, UIApplicationDelegate {
    func application(
        _ application: UIApplication,
        configurationForConnecting session: UISceneSession,
        options: UIScene.ConnectionOptions
    ) -> UISceneConfiguration {
        let configuration = UISceneConfiguration(name: nil, sessionRole: session.role)
        configuration.delegateClass = CaptureSceneDelegate.self
        return configuration
    }
}

final class CaptureSceneDelegate: UIResponder, UIWindowSceneDelegate {
    var window: UIWindow?

    func scene(
        _ scene: UIScene,
        willConnectTo session: UISceneSession,
        options: UIScene.ConnectionOptions
    ) {
        guard let scene = scene as? UIWindowScene else { return }
        let window = UIWindow(windowScene: scene)
        window.rootViewController = CaptureViewController()
        self.window = window
        window.makeKeyAndVisible()
    }
}

private struct CaptureInput: Decodable {
    struct Job: Decodable {
        let id: String
        let key: String
        let width: Int
        let html: String
    }

    let script: String
    let jobs: [Job]
}

private struct CaptureFailure: LocalizedError {
    let errorDescription: String?

    init(_ description: String) {
        errorDescription = description
    }
}

private final class CaptureViewController: UIViewController, WKNavigationDelegate {
    private var started = false
    private var pending: (browser: WKWebView, completion: CheckedContinuation<Void, Error>)?

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        guard !started else { return }
        started = true
        view.backgroundColor = .white
        Task {
            let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            do {
                try FileManager.default.createDirectory(at: documents, withIntermediateDirectories: true)
                let dumps = try await capture()
                let data = try JSONSerialization.data(withJSONObject: dumps, options: [.sortedKeys])
                try data.write(to: documents.appendingPathComponent("dumps.json"), options: .atomic)
            } catch {
                NSLog("WKWebView capture failed: %@", error.localizedDescription)
                try? Data(error.localizedDescription.utf8)
                    .write(to: documents.appendingPathComponent("error.txt"), options: .atomic)
            }
        }
    }

    private func capture() async throws -> [[String: Any]] {
        guard let inputURL = Bundle.main.url(forResource: "jobs", withExtension: "json") else {
            throw CaptureFailure("jobs.json is missing")
        }
        let input = try JSONDecoder().decode(CaptureInput.self, from: Data(contentsOf: inputURL))
        var expression = input.script.trimmingCharacters(in: .whitespacesAndNewlines)
        if expression.hasSuffix(";") { expression.removeLast() }
        guard !expression.isEmpty, !input.jobs.isEmpty else {
            throw CaptureFailure("Capture requires a measurement script and at least one job")
        }

        let rules = try await networkBlocker()
        var dumps: [[String: Any]] = []
        for job in input.jobs {
            do {
                dumps.append(try await capture(job, expression: expression, rules: rules))
            } catch {
                throw CaptureFailure("\(job.id) at \(job.width) CSS px: \(error.localizedDescription)")
            }
        }
        return dumps
    }

    private func capture(
        _ job: CaptureInput.Job,
        expression: String,
        rules: WKContentRuleList
    ) async throws -> [String: Any] {
        guard job.width > 0 else { throw CaptureFailure("Invalid viewport width") }
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        configuration.defaultWebpagePreferences.allowsContentJavaScript = false
        configuration.userContentController.add(rules)

        let browser = WKWebView(
            frame: CGRect(x: 0, y: 0, width: CGFloat(job.width), height: 900),
            configuration: configuration
        )
        browser.scrollView.contentInsetAdjustmentBehavior = .never
        browser.navigationDelegate = self
        view.addSubview(browser)
        defer {
            browser.navigationDelegate = nil
            browser.removeFromSuperview()
        }
        try await load(job.html, in: browser)

        // The caller supplies an expression that returns a layout dump. Run
        // it in an isolated world once the fixture's local images are ready.
        let captureScript = """
            await Promise.allSettled(Array.from(document.images, image => image.decode()));
            await document.fonts.ready;
            return JSON.stringify({
                dump: (\(expression)),
                viewportWidth: window.visualViewport.width,
                scale: window.visualViewport.scale,
                userAgent: navigator.userAgent
            });
            """
        let result = try await browser.callAsyncJavaScript(
            captureScript,
            arguments: [:],
            in: nil,
            contentWorld: .defaultClient
        )
        guard let json = result as? String,
              let capture = try JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any],
              var dump = capture["dump"] as? [String: Any],
              let measured = dump["width"] as? Int,
              let viewport = capture["viewportWidth"] as? Double,
              let scale = capture["scale"] as? Double else {
            throw CaptureFailure("Invalid layout dump")
        }
        guard measured == job.width,
              abs(viewport - Double(job.width)) < 0.5,
              abs(scale - 1) < 0.001 else {
            throw CaptureFailure("WKWebView used width \(measured), viewport \(viewport) and scale \(scale)")
        }
        dump["id"] = job.id
        dump["key"] = job.key
        dump["platform"] = "ios"
        dump["engine"] = "WKWebView"
        dump["platformVersion"] = UIDevice.current.systemVersion
        dump["viewportWidth"] = viewport
        dump["viewportScale"] = scale
        dump["userAgent"] = capture["userAgent"]
        return dump
    }

    private func networkBlocker() async throws -> WKContentRuleList {
        try await withCheckedThrowingContinuation { continuation in
            WKContentRuleListStore.default().compileContentRuleList(
                forIdentifier: "no-network",
                encodedContentRuleList: """
                    [{"trigger":{"url-filter":"^[a-zA-Z][a-zA-Z0-9+.-]*://"},
                      "action":{"type":"block"}}]
                    """
            ) { rules, error in
                if let rules {
                    continuation.resume(returning: rules)
                } else {
                    continuation.resume(throwing: error ?? CaptureFailure("Could not install content rules"))
                }
            }
        }
    }

    private func load(_ html: String, in browser: WKWebView) async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            pending = (browser, continuation)
            if browser.loadHTMLString(html, baseURL: nil) == nil {
                finish(browser, with: .failure(CaptureFailure("Could not load fixture HTML")))
            }
        }
    }

    private func finish(_ browser: WKWebView, with result: Result<Void, Error>) {
        guard let pending, pending.browser === browser else { return }
        self.pending = nil
        pending.completion.resume(with: result)
    }

    func webView(
        _ webView: WKWebView,
        decidePolicyFor action: WKNavigationAction,
        decisionHandler: @escaping (WKNavigationActionPolicy) -> Void
    ) {
        let url = action.request.url
        let fixture = action.targetFrame?.isMainFrame == true &&
            action.navigationType == .other && (url == nil || url?.absoluteString == "about:blank")
        decisionHandler(fixture ? .allow : .cancel)
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        finish(webView, with: .success(()))
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        finish(webView, with: .failure(error))
    }

    func webView(
        _ webView: WKWebView,
        didFailProvisionalNavigation navigation: WKNavigation!,
        withError error: Error
    ) {
        finish(webView, with: .failure(error))
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        finish(webView, with: .failure(CaptureFailure("Web content process terminated")))
    }
}
