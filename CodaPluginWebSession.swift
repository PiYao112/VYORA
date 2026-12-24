import SwiftUI
import WebKit
import UIKit
// MARK: - Web Session Request
struct CodaPluginWebSessionRequest: Identifiable {
    let id = UUID()
    let url: URL
    let title: String
    let userAgent: String?
    let finishURLPrefix: String?
    let finishButton: String?
}
// MARK: - Web Session Center
@MainActor
final class CodaPluginWebSessionCenter: ObservableObject {
    static let shared = CodaPluginWebSessionCenter()
    @Published private(set) var request: CodaPluginWebSessionRequest?
    private var completion: (([String: Any]) -> Void)?
    private weak var presentedController: UIViewController?
    private init() {}
    func present(
        url: String,
        title: String?,
        userAgent: String?,
        finishURLPrefix: String?,
        finishButton: String?,
        completion: @escaping ([String: Any]) -> Void
    ) {
        guard let webURL = URL(string: url),
              let scheme = webURL.scheme?.lowercased(),
              scheme == "https" || scheme == "http" else {
            completion(["error": "无效的网页地址"])
            return
        }
        guard presentedController == nil,
              request == nil else {
            completion(["error": "已有网页验证窗口正在打开"])
            return
        }
        let sessionRequest = CodaPluginWebSessionRequest(
            url: webURL,
            title: title ?? "网页验证",
            userAgent: userAgent,
            finishURLPrefix: finishURLPrefix,
            finishButton: finishButton
        )
        request = sessionRequest
        self.completion = completion
        DispatchQueue.main.async { [weak self] in
            self?.show(sessionRequest)
        }
    }
    private func show(_ sessionRequest: CodaPluginWebSessionRequest) {
        guard let presenter = Self.topViewController() else {
            finishWithError("无法打开网页窗口")
            return
        }
        let webView = CodaPluginWebSessionView(
            request: sessionRequest,
            onFinish: { [weak self] url in
                self?.finish(url: url)
            },
            onCancel: { [weak self] in
                self?.cancel()
            }
        )
        let controller = UIHostingController(rootView: webView)
        controller.modalPresentationStyle = .pageSheet
        if let sheet = controller.sheetPresentationController {
            sheet.detents = [.large()]
            sheet.prefersGrabberVisible = true
            sheet.preferredCornerRadius = 22
        }
        presentedController = controller
        presenter.present(controller, animated: true)
    }
    private static func topViewController() -> UIViewController? {
        let scenes = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
        let window = scenes
            .flatMap { $0.windows }
            .first { $0.isKeyWindow }
        var controller = window?.rootViewController
        while let presented = controller?.presentedViewController {
            controller = presented
        }
        return controller
    }
    // MARK: Finish
    func finish(url: String?) {
        let controller = presentedController
        let callback = completion
        let resultURL = url
            ?? request?.url.absoluteString
            ?? ""
        completion = nil
        request = nil
        presentedController = nil
        controller?.dismiss(animated: true)
        callback?(["url": resultURL])
    }
    // MARK: Cancel
    func cancel() {
        let controller = presentedController
        let callback = completion
        completion = nil
        request = nil
        presentedController = nil
        controller?.dismiss(animated: true)
        callback?(["error": "用户取消了网页验证"])
    }
    // MARK: Error
    private func finishWithError(_ message: String) {
        let callback = completion
        completion = nil
        request = nil
        presentedController = nil
        callback?(["error": message])
    }
}
// MARK: - Web Session View
struct CodaPluginWebSessionView: View {
    let request: CodaPluginWebSessionRequest
    let onFinish: (String?) -> Void
    let onCancel: () -> Void
    @State private var currentURL = ""
    @State private var isLoading = false
    @State private var pageTitle = ""
    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                if isLoading {
                    ProgressView()
                        .tint(.purple)
                        .padding(.vertical, 5)
                }
                CodaPluginWKWebView(
                    request: request,
                    currentURL: $currentURL,
                    isLoading: $isLoading,
                    pageTitle: $pageTitle,
                    onMatchedFinishURL: { url in
                        onFinish(url)
                    }
                )
                .ignoresSafeArea(edges: .bottom)
            }
            .background(Color.black)
            .navigationTitle(
                pageTitle.isEmpty ? request.title : pageTitle
            )
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("关闭", action: onCancel)
                        .foregroundStyle(.white)
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button {
                        onFinish(
                            currentURL.isEmpty
                                ? request.url.absoluteString
                                : currentURL
                        )
                    } label: {
                        Text(request.finishButton ?? "完成")
                            .fontWeight(.semibold)
                            .foregroundStyle(.purple)
                    }
                }
            }
        }
        .preferredColorScheme(.dark)
    }
}
// MARK: - WKWebView
struct CodaPluginWKWebView: UIViewRepresentable {
    let request: CodaPluginWebSessionRequest
    @Binding var currentURL: String
    @Binding var isLoading: Bool
    @Binding var pageTitle: String
    let onMatchedFinishURL: (String) -> Void
    func makeCoordinator() -> Coordinator {
        Coordinator(
            request: request,
            currentURL: $currentURL,
            isLoading: $isLoading,
            pageTitle: $pageTitle,
            onMatchedFinishURL: onMatchedFinishURL
        )
    }
    func makeUIView(context: Context) -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .default()
        let webView = WKWebView(
            frame: .zero,
            configuration: configuration
        )
        webView.navigationDelegate = context.coordinator
        webView.allowsBackForwardNavigationGestures = true
        if let userAgent = request.userAgent,
           !userAgent.isEmpty {
            webView.customUserAgent = userAgent
        }
        webView.isOpaque = false
        webView.backgroundColor = .black
        webView.scrollView.backgroundColor = .black
        webView.load(URLRequest(url: request.url))
        return webView
    }
    func updateUIView(
        _ webView: WKWebView,
        context: Context
    ) {}
    // MARK: Coordinator
    final class Coordinator: NSObject, WKNavigationDelegate {
        let request: CodaPluginWebSessionRequest
        @Binding var currentURL: String
        @Binding var isLoading: Bool
        @Binding var pageTitle: String
        let onMatchedFinishURL: (String) -> Void
        private var didFinish = false
        init(
            request: CodaPluginWebSessionRequest,
            currentURL: Binding<String>,
            isLoading: Binding<Bool>,
            pageTitle: Binding<String>,
            onMatchedFinishURL: @escaping (String) -> Void
        ) {
            self.request = request
            self._currentURL = currentURL
            self._isLoading = isLoading
            self._pageTitle = pageTitle
            self.onMatchedFinishURL = onMatchedFinishURL
        }
        func webView(
            _ webView: WKWebView,
            didStartProvisionalNavigation navigation: WKNavigation!
        ) {
            DispatchQueue.main.async {
                self.isLoading = true
            }
        }
        func webView(
            _ webView: WKWebView,
            didFinish navigation: WKNavigation!
        ) {
            DispatchQueue.main.async {
                self.isLoading = false
                self.currentURL = webView.url?.absoluteString ?? ""
                self.pageTitle = webView.title ?? self.request.title
            }
            checkFinishURL(webView.url)
        }
        func webView(
            _ webView: WKWebView,
            didFail navigation: WKNavigation!,
            withError error: Error
        ) {
            DispatchQueue.main.async {
                self.isLoading = false
                self.currentURL = webView.url?.absoluteString ?? ""
            }
        }
        func webView(
            _ webView: WKWebView,
            didFailProvisionalNavigation navigation: WKNavigation!,
            withError error: Error
        ) {
            DispatchQueue.main.async {
                self.isLoading = false
            }
        }
        private func checkFinishURL(_ url: URL?) {
            guard !didFinish,
                  let url,
                  let prefix = request.finishURLPrefix,
                  !prefix.isEmpty else {
                return
            }
            guard url.absoluteString.hasPrefix(prefix) else {
                return
            }
            didFinish = true
            DispatchQueue.main.async {
                self.onMatchedFinishURL(url.absoluteString)
            }
        }
        func webView(
            _ webView: WKWebView,
            decidePolicyFor navigationAction: WKNavigationAction,
            decisionHandler: @escaping (WKNavigationActionPolicy) -> Void
        ) {
            guard let url = navigationAction.request.url else {
                decisionHandler(.cancel)
                return
            }
            let scheme = url.scheme?.lowercased() ?? ""
            if scheme == "https" || scheme == "http" {
                decisionHandler(.allow)
            } else {
                decisionHandler(.cancel)
            }
        }
    }
}
