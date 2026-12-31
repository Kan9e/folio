// Folio iOS • GPL-3.0
import UIKit
import WebKit

@main
final class AppDelegate: UIResponder, UIApplicationDelegate {
    func application(_ app: UIApplication, configurationForConnecting session: UISceneSession,
                     options: UIScene.ConnectionOptions) -> UISceneConfiguration {
        let config = UISceneConfiguration(name: "Reader", sessionRole: session.role)
        config.delegateClass = SceneDelegate.self
        return config
    }
}

@objc(FolioSceneDelegate)
final class SceneDelegate: UIResponder, UIWindowSceneDelegate {
    var window: UIWindow?
    func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options: UIScene.ConnectionOptions) {
        guard let scene = scene as? UIWindowScene else { return }
        let window = UIWindow(windowScene: scene)
        window.rootViewController = Reader()
        self.window = window
        window.makeKeyAndVisible()
    }
}

final class Reader: UIViewController, WKNavigationDelegate, WKDownloadDelegate, WKUIDelegate {
    let server = LocalAssets()
    private let browser = WKWebView(frame: .zero, configuration: WKWebViewConfiguration())
    private var home: URL?
    private var downloads: [ObjectIdentifier: URL] = [:]
    override var prefersStatusBarHidden: Bool { true }
    override var prefersHomeIndicatorAutoHidden: Bool { true }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = UIColor(red: 0.9, green: 0.89, blue: 0.86, alpha: 1)
        browser.navigationDelegate = self
        browser.uiDelegate = self
        browser.scrollView.contentInsetAdjustmentBehavior = .never
        browser.scrollView.bounces = false
        browser.isOpaque = false
        browser.frame = view.bounds
        browser.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        browser.configuration.userContentController.addUserScript(
            WKUserScript(source: Self.observer, injectionTime: .atDocumentStart, forMainFrameOnly: true))
        view.addSubview(browser)
        // Also allow a report if WebGL reports a frame but the display is blank.
        let inspect = UILongPressGestureRecognizer(target: self, action: #selector(inspectLaunch(_:)))
        inspect.numberOfTouchesRequired = 3
        inspect.minimumPressDuration = 1.2
        inspect.cancelsTouchesInView = false
        view.addGestureRecognizer(inspect)
        installPanel()
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        if sequence == 0 { boot() }
    }

    private let panel = UIStackView()
    private let status = UILabel()
    private let details = UILabel()
    private let actions = UIStackView()
    private var sequence = 0
    private var monitoring = false
    private var stage = ""
    private var page = ""
    private var network = ""
    private var reason = ""
    private var restarts = 0
    private var began = Date()

    // Record only startup milestones. Never export document text, URLs, or book names.
    private static let observer = #"""
    (() => {
      const events = [];
      const record = (tag, src, line) => {
        if (events.length >= 3) return;
        const file = String(src || '').split('?')[0].split('/').pop();
        const name = /^[a-zA-Z0-9_.-]+\.(m?js|css|woff2)$/.test(file) ? file : 'page';
        events.push(tag + ' ' + name + (line ? ':' + line : ''));
      };
      window.addEventListener('error', e => record(
        e.target === window ? (e.error?.name || 'JS') : 'load',
        e.filename || e.target?.src || e.target?.href, e.lineno), true);
      window.addEventListener('unhandledrejection', e => record(e.reason?.name || 'Promise'), true);
      window.__folioReport = () => {
        const app = window.folio;
        const frames = app?.renderer?.info?.render?.frame || 0;
        const step = !app ? 'modules' : !app.renderer ? 'fonts / WebGL' :
            !app.reader ? 'scene' : !app.marks ? 'database' : frames ? 'ready' : 'first frame';
        const bootError = [...document.querySelectorAll('body > p')].some(p => p.textContent.startsWith('Could not start:'));
        return [step, document.readyState, performance.getEntriesByType('resource').length,
                events.join(', '), bootError, frames];
      };
    })();
    """#

    private func installPanel() {
        panel.axis = .vertical
        panel.spacing = 14
        panel.alignment = .center
        panel.translatesAutoresizingMaskIntoConstraints = false
        let title = UILabel()
        title.text = "Folio"
        title.font = UIFont(name: "Georgia", size: 36) ?? .systemFont(ofSize: 36)
        title.textColor = .black
        status.font = .systemFont(ofSize: 16, weight: .medium)
        details.font = .monospacedSystemFont(ofSize: 13, weight: .regular)
        for label in [status, details] {
            label.textColor = .darkGray
            label.numberOfLines = 0
            label.textAlignment = .center
        }
        actions.spacing = 22
        for (title, selector) in [("复制诊断", #selector(copyReport)), ("重试", #selector(retryLaunch))] {
            let button = UIButton(type: .system)
            button.setTitle(title, for: .normal)
            button.tintColor = .systemBlue
            button.addTarget(self, action: selector, for: .touchUpInside)
            actions.addArrangedSubview(button)
        }
        [title,status,details,actions].forEach { panel.addArrangedSubview($0) }
        view.addSubview(panel)
        NSLayoutConstraint.activate([
            panel.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            panel.centerYAnchor.constraint(equalTo: view.safeAreaLayoutGuide.centerYAnchor),
            panel.widthAnchor.constraint(equalTo: view.safeAreaLayoutGuide.widthAnchor, constant: -40),
            details.widthAnchor.constraint(equalTo: panel.widthAnchor)
        ])
    }

    @objc private func copyReport() {
        UIPasteboard.general.setItems([[ "public.utf8-plain-text": details.text ?? "" ]],
                                     options: [.localOnly: true, .expirationDate: Date().addingTimeInterval(600)])
        status.text = "已复制，可直接粘贴到聊天里"
    }

    @objc private func inspectLaunch(_ gesture: UILongPressGestureRecognizer) {
        guard gesture.state == .began, panel.isHidden, presentedViewController == nil else { return }
        let report = ["Folio b2 · iOS \(UIDevice.current.systemVersion)", stage, network, page, reason]
            .filter { !$0.isEmpty }.joined(separator: "\n")
        let alert = UIAlertController(title: "Folio", message: report, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "复制诊断", style: .default) { _ in
            UIPasteboard.general.setItems([["public.utf8-plain-text": report]],
                                         options: [.localOnly: true, .expirationDate: Date().addingTimeInterval(600)])
        })
        alert.addAction(UIAlertAction(title: "关闭", style: .cancel))
        present(alert, animated: true)
    }

    @objc private func retryLaunch() {
        restarts = 0
        boot()
    }

    private func boot() {
        sequence += 1
        let attempt = sequence
        browser.stopLoading()
        home = nil
        began = Date()
        stage = "启动本机服务"
        page = ""
        network = ""
        reason = ""
        monitoring = true
        probing = false
        browser.alpha = 0.01
        panel.isHidden = false
        details.isHidden = true
        actions.isHidden = true
        status.text = "正在打开书架…"
        server.start { [weak self] outcome in
            guard let self, attempt == self.sequence else { return }
            switch outcome {
            case .success(let url):
                self.home = url
                self.stage = "连接本机服务"
                self.browser.load(URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 20))
            case .failure(let error): self.failed(error)
            }
        }
        tick(attempt)
    }

    private var probing = false
    private func tick(_ attempt: Int) {
        guard attempt == sequence, monitoring else { return }
        let elapsed = Date().timeIntervalSince(began)
        server.snapshot { [weak self] state in
            guard let self, self.sequence == attempt else { return }
            self.network = state
        }
        if let home, browser.url == home, !probing {
            probing = true
            browser.evaluateJavaScript("window.__folioReport?.()") { [weak self] value, error in
                guard let self, self.sequence == attempt, self.monitoring else { return }
                self.probing = false
                guard let parts = value as? [Any], parts.count == 6 else {
                    if let e = error as NSError? { self.page = "WebKit \(e.domain) \(e.code)" }
                    return
                }
                let phase = parts[0] as? String ?? "?"
                self.page = "\(phase) · \(parts[1]) · \(parts[2]) resources\n\(parts[3])"
                if parts[4] as? Bool == true { self.reason = "初始化失败" }
                if phase == "ready" && self.reason.isEmpty {
                    self.monitoring = false
                    self.restarts = 0
                    self.browser.alpha = 1
                    self.panel.isHidden = true
                }
            }
        }
        if elapsed >= 8 || !reason.isEmpty {
            status.text = reason.isEmpty ? "书架还没打开" : "书架启动遇到问题"
            let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "?"
            details.text = [
                "Folio b\(build) · iOS \(UIDevice.current.systemVersion)",
                "\(stage) · \(Int(browser.estimatedProgress * 100))% · \(Int(elapsed))s",
                network, page, reason, restarts == 0 ? "" : "WebKit restarted \(restarts)"
            ].filter { !$0.isEmpty }.joined(separator: "\n")
            details.isHidden = false
            actions.isHidden = false
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + (elapsed < 3 ? 0.25 : elapsed < 15 ? 1 : 3)) { [weak self] in
            self?.tick(attempt)
        }
    }

    private func failed(_ error: Error) {
        let e = error as NSError
        if e.domain == NSURLErrorDomain && e.code == NSURLErrorCancelled { return }
        reason = "\(e.domain) \(e.code)"
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        restarts += 1
        if restarts == 1 { boot() }
        else {
            monitoring = true
            panel.isHidden = false
            reason = "WebKit 进程退出"
            sequence += 1
            tick(sequence)
        }
    }
    func webView(_ webView: WKWebView, didCommit navigation: WKNavigation!) { stage = "收到入口页" }
    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) { stage = "页面已加载" }
    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) { failed(error) }
    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        failed(error)
    }

    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction,
                 decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        guard let url = action.request.url else { decisionHandler(.cancel); return }
        if action.shouldPerformDownload || url.scheme == "blob" {
            decisionHandler(.download)
        } else if url.scheme == "http", url.host == home?.host, url.port == home?.port {
            decisionHandler(.allow)
        } else {
            decisionHandler(.cancel)
            if url.scheme == "https", action.navigationType == .linkActivated { UIApplication.shared.open(url) }
        }
    }

    func webView(_ webView: WKWebView, navigationAction: WKNavigationAction, didBecome download: WKDownload) {
        download.delegate = self
    }
    func download(_ download: WKDownload, decideDestinationUsing response: URLResponse,
                  suggestedFilename: String, completionHandler: @escaping (URL?) -> Void) {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        let name = (suggestedFilename as NSString).lastPathComponent
        guard !["", ".", "..", "/"].contains(name),
              (try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: false)) != nil
        else { completionHandler(nil); return }
        let dest = dir.appendingPathComponent(name)
        downloads[ObjectIdentifier(download)] = dest
        completionHandler(dest)
    }
    func downloadDidFinish(_ download: WKDownload) {
        guard let file = downloads.removeValue(forKey: ObjectIdentifier(download)) else { return }
        let controller = UIActivityViewController(activityItems: [file], applicationActivities: nil)
        controller.popoverPresentationController?.sourceView = view
        controller.popoverPresentationController?.sourceRect = CGRect(x: view.bounds.midX, y: view.bounds.midY, width: 1, height: 1)
        controller.completionWithItemsHandler = { _, _, _, _ in try? FileManager.default.removeItem(at: file.deletingLastPathComponent()) }
        present(controller, animated: true)
    }
    func download(_ download: WKDownload, didFailWithError error: Error, resumeData: Data?) {
        if let file = downloads.removeValue(forKey: ObjectIdentifier(download)) {
            try? FileManager.default.removeItem(at: file.deletingLastPathComponent())
        }
        let alert = UIAlertController(title: "Export failed", message: error.localizedDescription, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "OK", style: .default))
        present(alert, animated: true)
    }
}
