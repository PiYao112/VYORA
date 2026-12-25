import UIKit
import WebKit

// MARK: - Coda 插件网页会话管理

@MainActor
final class CodaPluginWebSessionCenter: NSObject {

    static let shared = CodaPluginWebSessionCenter()

    private var activeController: CodaPluginWebSessionViewController?

    private override init() {
        super.init()
    }

    // MARK: 打开网页会话

    func present(
        url: String,
        title: String,
        userAgent: String?,
        finishURLPrefix: String?,
        finishButton: String?,
        completion: @escaping ([String: Any]) -> Void
    ) {
        guard let targetURL = URL(string: url),
              let scheme = targetURL.scheme?.lowercased(),
              scheme == "https" || scheme == "http" else {
            completion([
                "success": false,
                "error": "无效的网页地址"
            ])
            return
        }

        guard activeController == nil else {
            completion([
                "success": false,
                "error": "已有网页会话正在运行"
            ])
            return
        }

        guard let rootController = Self.topViewController() else {
            completion([
                "success": false,
                "error": "无法找到当前页面"
            ])
            return
        }

        let controller = CodaPluginWebSessionViewController(
            url: targetURL,
            pageTitle: title,
            userAgent: userAgent,
            finishURLPrefix: finishURLPrefix,
            finishButton: finishButton
        ) { [weak self] result in
            self?.activeController = nil
            completion(result)
        }

        activeController = controller

        let navigationController = UINavigationController(
            rootViewController: controller
        )

        navigationController.modalPresentationStyle = .pageSheet

        if let sheet = navigationController.sheetPresentationController {
            sheet.detents = [.large()]
            sheet.prefersGrabberVisible = true
            sheet.preferredCornerRadius = 24
        }

        rootController.present(
            navigationController,
            animated: true
        )
    }

    // MARK: 查找当前控制器

    private static func topViewController() -> UIViewController? {
        let scenes = UIApplication.shared.connectedScenes

        let windowScene = scenes
            .compactMap { $0 as? UIWindowScene }
            .first { $0.activationState == .foregroundActive }

        let window = windowScene?.windows.first {
            $0.isKeyWindow
        }

        var controller = window?.rootViewController

        while let presented = controller?.presentedViewController {
            controller = presented
        }

        if let navigation = controller as? UINavigationController {
            controller = navigation.visibleViewController
        }

        if let tab = controller as? UITabBarController {
            controller = tab.selectedViewController
        }

        return controller
    }
}

// MARK: - 插件网页控制器

@MainActor
private final class CodaPluginWebSessionViewController:
    UIViewController,
    WKNavigationDelegate {

    private let initialURL: URL
    private let pageTitle: String
    private let customUserAgent: String?
    private let finishURLPrefix: String?
    private let finishButtonTitle: String?

    private let completion: ([String: Any]) -> Void

    private var hasCompleted = false

    private lazy var webView: WKWebView = {
        let configuration = WKWebViewConfiguration()

        configuration.websiteDataStore = .default()

        let view = WKWebView(
            frame: .zero,
            configuration: configuration
        )

        view.navigationDelegate = self
        view.allowsBackForwardNavigationGestures = true

        if let customUserAgent,
           !customUserAgent.isEmpty {
            view.customUserAgent = customUserAgent
        }

        return view
    }()

    init(
        url: URL,
        pageTitle: String,
        userAgent: String?,
        finishURLPrefix: String?,
        finishButton: String?,
        completion: @escaping ([String: Any]) -> Void
    ) {
        self.initialURL = url
        self.pageTitle = pageTitle
        self.customUserAgent = userAgent
        self.finishURLPrefix = finishURLPrefix
        self.finishButtonTitle = finishButton
        self.completion = completion

        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    // MARK: 页面布局

    override func viewDidLoad() {
        super.viewDidLoad()

        title = pageTitle.isEmpty ? "网页授权" : pageTitle

        view.backgroundColor = .systemBackground

        setupNavigationBar()
        setupWebView()
        loadInitialPage()
    }

    private func setupNavigationBar() {
        navigationItem.leftBarButtonItem = UIBarButtonItem(
            title: "取消",
            style: .plain,
            target: self,
            action: #selector(cancelSession)
        )

        navigationItem.rightBarButtonItem = UIBarButtonItem(
            title: finishButtonTitle?.isEmpty == false
                ? finishButtonTitle
                : "完成",
            style: .prominent,
            target: self,
            action: #selector(finishSession)
        )
    }

    private func setupWebView() {
        view.addSubview(webView)

        webView.translatesAutoresizingMaskIntoConstraints = false

        NSLayoutConstraint.activate([
            webView.topAnchor.constraint(
                equalTo: view.safeAreaLayoutGuide.topAnchor
            ),
            webView.leadingAnchor.constraint(
                equalTo: view.leadingAnchor
            ),
            webView.trailingAnchor.constraint(
                equalTo: view.trailingAnchor
            ),
            webView.bottomAnchor.constraint(
                equalTo: view.bottomAnchor
            )
        ])
    }

    private func loadInitialPage() {
        var request = URLRequest(
            url: initialURL,
            cachePolicy: .useProtocolCachePolicy,
            timeoutInterval: 30
        )

        if let customUserAgent,
           !customUserAgent.isEmpty {
            request.setValue(
                customUserAgent,
                forHTTPHeaderField: "User-Agent"
            )
        }

        webView.load(request)
    }

    // MARK: 网页导航

    func webView(
        _ webView: WKWebView,
        decidePolicyFor navigationAction: WKNavigationAction,
        decisionHandler: @escaping (WKNavigationActionPolicy) -> Void
    ) {
        guard let url = navigationAction.request.url else {
            decisionHandler(.cancel)
            return
        }

        guard let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "https" else {
            decisionHandler(.cancel)
            return
        }

        if let prefix = finishURLPrefix,
           !prefix.isEmpty,
           url.absoluteString.hasPrefix(prefix) {
            decisionHandler(.allow)

            finish(with: [
                "success": true,
                "url": url.absoluteString
            ])

            return
        }

        decisionHandler(.allow)
    }

    func webView(
        _ webView: WKWebView,
        didFinish navigation: WKNavigation!
    ) {
        navigationItem.title = webView.title ?? pageTitle
    }

    func webView(
        _ webView: WKWebView,
        didFail navigation: WKNavigation!,
        withError error: Error
    ) {
        print("[VYORA Coda Web] 页面加载失败：\(error.localizedDescription)")
    }

    func webView(
        _ webView: WKWebView,
        didFailProvisionalNavigation navigation: WKNavigation!,
        withError error: Error
    ) {
        print("[VYORA Coda Web] 网页连接失败：\(error.localizedDescription)")
    }

    // MARK: 用户操作

    @objc private func cancelSession() {
        finish(with: [
            "success": false,
            "cancelled": true,
            "url": webView.url?.absoluteString ?? initialURL.absoluteString
        ])
    }

    @objc private func finishSession() {
        finish(with: [
            "success": true,
            "url": webView.url?.absoluteString ?? initialURL.absoluteString,
            "title": webView.title ?? pageTitle
        ])
    }

    // MARK: 结束会话

    private func finish(with result: [String: Any]) {
        guard !hasCompleted else {
            return
        }

        hasCompleted = true

        webView.stopLoading()
        webView.navigationDelegate = nil

        dismiss(animated: true) { [completion] in
            completion(result)
        }
    }
}
