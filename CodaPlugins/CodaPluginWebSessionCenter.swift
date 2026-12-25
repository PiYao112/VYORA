import UIKit
import WebKit

@MainActor
final class CodaPluginWebSessionCenter: NSObject {

    static let shared = CodaPluginWebSessionCenter()

    private var activeController: CodaPluginWebSessionViewController?

    private override init() {
        super.init()
    }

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
            completion(["error": "网页地址无效"])
            return
        }

        guard activeController == nil else {
            completion(["error": "已有网页验证窗口正在显示"])
            return
        }

        guard let root = UIApplication.shared.connectedScenes
            .compactMap({ $0 as? UIWindowScene })
            .flatMap({ $0.windows })
            .first(where: { $0.isKeyWindow })?
            .rootViewController else {
            completion(["error": "无法找到应用窗口"])
            return
        }

        var top = root
        while let presented = top.presentedViewController {
            top = presented
        }

        let controller = CodaPluginWebSessionViewController(
            url: targetURL,
            titleText: title,
            userAgent: userAgent,
            finishURLPrefix: finishURLPrefix,
            finishButton: finishButton
        ) { [weak self] result in
            self?.activeController = nil
            completion(result)
        }

        let navigation = UINavigationController(
            rootViewController: controller
        )
        navigation.modalPresentationStyle = .pageSheet
        navigation.isModalInPresentation = true

        activeController = controller
        top.present(navigation, animated: true)
    }
}

@MainActor
private final class CodaPluginWebSessionViewController:
    UIViewController,
    WKNavigationDelegate {

    private let initialURL: URL
    private let titleText: String
    private let customUserAgent: String?
    private let finishURLPrefix: String?
    private let finishButton: String?

    private var completion: (([String: Any]) -> Void)?

    private lazy var webView: WKWebView = {
        let configuration = WKWebViewConfiguration()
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
        titleText: String,
        userAgent: String?,
        finishURLPrefix: String?,
        finishButton: String?,
        completion: @escaping ([String: Any]) -> Void
    ) {
        self.initialURL = url
        self.titleText = titleText
        self.customUserAgent = userAgent
        self.finishURLPrefix = finishURLPrefix
        self.finishButton = finishButton
        self.completion = completion
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func viewDidLoad() {
        super.viewDidLoad()

        title = titleText
        view.backgroundColor = .systemBackground

        navigationItem.leftBarButtonItem = UIBarButtonItem(
            title: "取消",
            style: .plain,
            target: self,
            action: #selector(cancelSession)
        )

        navigationItem.rightBarButtonItem = UIBarButtonItem(
            title: finishButton ?? "完成",
            style: .done,
            target: self,
            action: #selector(finishSession)
        )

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

        var request = URLRequest(
            url: initialURL,
            timeoutInterval: 60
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

    @objc private func cancelSession() {
        finish(["error": "用户取消网页验证"])
    }

    @objc private func finishSession() {
        finish([
            "url": webView.url?.absoluteString
                ?? initialURL.absoluteString
        ])
    }

    private func finish(_ result: [String: Any]) {
        guard let callback = completion else {
            return
        }

        completion = nil
        webView.stopLoading()
        callback(result)

        navigationController?.dismiss(animated: true)
    }

    func webView(
        _ webView: WKWebView,
        decidePolicyFor navigationAction: WKNavigationAction,
        decisionHandler: @escaping (WKNavigationActionPolicy) -> Void
    ) {
        guard let prefix = finishURLPrefix,
              !prefix.isEmpty,
              let destination = navigationAction.request.url?.absoluteString,
              destination.hasPrefix(prefix) else {
            decisionHandler(.allow)
            return
        }

        decisionHandler(.cancel)
        finish(["url": destination])
    }

    deinit {
        webView.stopLoading()
        webView.navigationDelegate = nil
    }
}
