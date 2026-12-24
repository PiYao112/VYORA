import Foundation
// MARK: - 网络响应
struct CodaNetworkResponse {
    let statusCode: Int
    let headers: [String: String]
    let setCookieHeaders: [String]
    let data: Data
    var text: String {
        String(data: data, encoding: .utf8) ?? ""
    }
    var json: Any? {
        try? JSONSerialization.jsonObject(
            with: data,
            options: [.fragmentsAllowed]
        )
    }
    var isSuccess: Bool {
        (200...299).contains(statusCode)
    }
    func header(_ name: String) -> String? {
        headers.first {
            $0.key.caseInsensitiveCompare(name) == .orderedSame
        }?.value
    }
    func getSetCookie() -> [String] {
        setCookieHeaders
    }
}
// MARK: - 网络错误
enum CodaNetworkError: LocalizedError {
    case invalidURL
    case unsupportedScheme
    case hostNotAllowed(String)
    case invalidMethod
    case invalidResponse
    case httpError(Int)
    case requestFailed(String)
    var errorDescription: String? {
        switch self {
        case .invalidURL:
            return "网络地址无效"
        case .unsupportedScheme:
            return "只允许 HTTP 或 HTTPS 请求"
        case .hostNotAllowed(let host):
            return "插件未获准访问此域名：\(host)"
        case .invalidMethod:
            return "不支持的 HTTP 请求方法"
        case .invalidResponse:
            return "服务器返回了无效响应"
        case .httpError(let code):
            return "HTTP 请求失败，状态码：\(code)"
        case .requestFailed(let message):
            return "网络请求失败：\(message)"
        }
    }
}
// MARK: - 重定向代理
private final class CodaRedirectDelegate:
    NSObject,
    URLSessionTaskDelegate {
    private let allowedHosts: [String]
    init(allowedHosts: [String]) {
        self.allowedHosts = allowedHosts
        super.init()
    }
    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest,
        completionHandler: @escaping (URLRequest?) -> Void
    ) {
        // 插件要求手动重定向时，返回原始 3xx 响应
        if task.taskDescription == "coda.manual.redirect" {
            completionHandler(nil)
            return
        }
        guard let url = request.url,
              let host = url.host?.lowercased(),
              CodaPluginNetwork.isHostAllowed(
                host,
                allowedHosts: allowedHosts
              ) else {
            completionHandler(nil)
            return
        }
        completionHandler(request)
    }
}
// MARK: - 插件网络管理
final class CodaPluginNetwork {
    private let allowedHosts: [String]
    private let cookieStorage: HTTPCookieStorage
    private let session: URLSession
    private let delegate: CodaRedirectDelegate
    init(
        allowedHosts: [String],
        cookieStorage: HTTPCookieStorage = .shared
    ) {
        self.allowedHosts = allowedHosts.map {
            $0.lowercased()
        }
        self.cookieStorage = cookieStorage
        let configuration = URLSessionConfiguration.default
        // Cookie 由插件网络层管理
        configuration.httpCookieStorage = nil
        configuration.httpShouldSetCookies = false
        configuration.httpCookieAcceptPolicy = .never
        configuration.timeoutIntervalForRequest = 30
        configuration.timeoutIntervalForResource = 60
        self.delegate = CodaRedirectDelegate(
            allowedHosts: self.allowedHosts
        )
        self.session = URLSession(
            configuration: configuration,
            delegate: self.delegate,
            delegateQueue: nil
        )
    }
    // MARK: - 通用请求
    func request(
        urlString: String,
        method: String = "GET",
        headers: [String: String] = [:],
        body: Data? = nil,
        timeout: TimeInterval = 30,
        redirect: String = "follow",
        cookies: Bool = true
    ) async throws -> CodaNetworkResponse {
        guard let url = URL(string: urlString),
              let host = url.host?.lowercased() else {
            throw CodaNetworkError.invalidURL
        }
        guard let scheme = url.scheme?.lowercased(),
              scheme == "https" || scheme == "http" else {
            throw CodaNetworkError.unsupportedScheme
        }
        guard Self.isHostAllowed(
            host,
            allowedHosts: allowedHosts
        ) else {
            throw CodaNetworkError.hostNotAllowed(host)
        }
        let normalizedMethod = method.uppercased()
        let allowedMethods = [
            "GET",
            "POST",
            "PUT",
            "PATCH",
            "DELETE",
            "HEAD"
        ]
        guard allowedMethods.contains(normalizedMethod) else {
            throw CodaNetworkError.invalidMethod
        }
        var request = URLRequest(
            url: url,
            timeoutInterval: max(1, min(timeout, 60))
        )
        request.httpMethod = normalizedMethod
        request.httpBody = body
        // 设置请求头
        for (key, value) in headers {
            let normalizedKey = key.lowercased()
            // 禁止插件覆盖传输层关键请求头
            if normalizedKey == "host"
                || normalizedKey == "content-length" {
                continue
            }
            request.setValue(
                value,
                forHTTPHeaderField: key
            )
        }
        // Cookie 自动管理
        // 显式传入的 Cookie 请求头优先保留
        if cookies,
           request.value(forHTTPHeaderField: "Cookie") == nil {
            let storedCookies = cookieStorage.cookies(for: url) ?? []
            if !storedCookies.isEmpty {
                let cookieHeader = HTTPCookie.requestHeaderFields(
                    with: storedCookies
                )
                for (key, value) in cookieHeader {
                    request.setValue(
                        value,
                        forHTTPHeaderField: key
                    )
                }
            }
        }
        let manualRedirect = redirect.lowercased() == "manual"
        return try await withCheckedThrowingContinuation {
            (continuation: CheckedContinuation<CodaNetworkResponse, Error>) in
            let task = session.dataTask(with: request) {
                [weak self] data, response, error in
                guard let self = self else {
                    continuation.resume(
                        throwing: CodaNetworkError.requestFailed(
                            "网络管理器已释放"
                        )
                    )
                    return
                }
                if let error = error {
                    continuation.resume(
                        throwing: CodaNetworkError.requestFailed(
                            error.localizedDescription
                        )
                    )
                    return
                }
                guard let httpResponse = response as? HTTPURLResponse else {
                    continuation.resume(
                        throwing: CodaNetworkError.invalidResponse
                    )
                    return
                }
                let responseData = data ?? Data()
                var responseHeaders: [String: String] = [:]
                for (key, value) in httpResponse.allHeaderFields {
                    responseHeaders[
                        String(describing: key)
                    ] = String(describing: value)
                }
                let setCookieHeaders = Self.extractSetCookieHeaders(
                    from: httpResponse
                )
                // cookies=false 时不保存服务器 Cookie
                if cookies {
                    self.storeResponseCookies(
                        response: httpResponse,
                        url: url
                    )
                }
                let result = CodaNetworkResponse(
                    statusCode: httpResponse.statusCode,
                    headers: responseHeaders,
                    setCookieHeaders: setCookieHeaders,
                    data: responseData
                )
                continuation.resume(returning: result)
            }
            if manualRedirect {
                task.taskDescription = "coda.manual.redirect"
            }
            task.resume()
        }
    }
    // MARK: - JSON POST
    func postJSON(
        urlString: String,
        json: [String: Any],
        headers: [String: String] = [:],
        cookies: Bool = true
    ) async throws -> CodaNetworkResponse {
        let body = try JSONSerialization.data(
            withJSONObject: json,
            options: [.fragmentsAllowed]
        )
        var requestHeaders = headers
        if !requestHeaders.keys.contains(
            where: { $0.caseInsensitiveCompare("Content-Type") == .orderedSame }
        ) {
            requestHeaders["Content-Type"] = "application/json"
        }
        return try await request(
            urlString: urlString,
            method: "POST",
            headers: requestHeaders,
            body: body,
            cookies: cookies
        )
    }
    // MARK: - Cookie 管理
    func cookies(for urlString: String) -> [HTTPCookie] {
        guard let url = URL(string: urlString) else {
            return []
        }
        return cookieStorage.cookies(for: url) ?? []
    }
    func setCookie(
        name: String,
        value: String,
        domain: String,
        path: String = "/",
        secure: Bool = true
    ) {
        let properties: [HTTPCookiePropertyKey: Any] = [
            .domain: domain,
            .path: path,
            .name: name,
            .value: value,
            .secure: secure ? "TRUE" : "FALSE",
            .expires: Date().addingTimeInterval(
                30 * 24 * 60 * 60
            )
        ]
        if let cookie = HTTPCookie(properties: properties) {
            cookieStorage.setCookie(cookie)
        }
    }
    func setCookie(_ cookie: HTTPCookie) {
        cookieStorage.setCookie(cookie)
    }
    func clearCookies(for urlString: String) {
        guard let url = URL(string: urlString) else {
            return
        }
        let existingCookies = cookieStorage.cookies(for: url) ?? []
        for cookie in existingCookies {
            cookieStorage.deleteCookie(cookie)
        }
    }
    func clearAllCookies() {
        let existingCookies = cookieStorage.cookies ?? []
        for cookie in existingCookies {
            cookieStorage.deleteCookie(cookie)
        }
    }
    // MARK: - 保存服务器 Cookie
    private func storeResponseCookies(
        response: HTTPURLResponse,
        url: URL
    ) {
        let fields = response.allHeaderFields.reduce(
            into: [String: String]()
        ) { result, item in
            result[String(describing: item.key)] =
                String(describing: item.value)
        }
        let parsedCookies = HTTPCookie.cookies(
            withResponseHeaderFields: fields,
            for: url
        )
        for cookie in parsedCookies {
            cookieStorage.setCookie(cookie)
        }
    }
    // MARK: - 提取 Set-Cookie
    private static func extractSetCookieHeaders(
        from response: HTTPURLResponse
    ) -> [String] {
        let fields = response.allHeaderFields.reduce(
            into: [String: String]()
        ) { result, item in
            result[String(describing: item.key)] =
                String(describing: item.value)
        }
        let cookies = HTTPCookie.cookies(
            withResponseHeaderFields: fields,
            for: response.url ?? URL(string: "https://localhost")!
        )
        return cookies.map { cookie in
            var value = "\(cookie.name)=\(cookie.value)"
            if cookie.path.isEmpty == false {
                value += "; Path=\(cookie.path)"
            }
            if let domain = cookie.domain as String? {
                value += "; Domain=\(domain)"
            }
            if cookie.isSecure {
                value += "; Secure"
            }
            if let expires = cookie.expiresDate {
                value += "; Expires=\(expires)"
            }
            return value
        }
    }
    // MARK: - 域名白名单
    static func isHostAllowed(
        _ host: String,
        allowedHosts: [String]
    ) -> Bool {
        let normalizedHost = host.lowercased()
        return allowedHosts.contains { entry in
            let normalizedEntry = entry.lowercased()
            if normalizedEntry.hasPrefix("*.") {
                let suffix = String(
                    normalizedEntry.dropFirst(2)
                )
                return normalizedHost == suffix
                    || normalizedHost.hasSuffix("." + suffix)
            }
            return normalizedHost == normalizedEntry
        }
    }
    // MARK: - 关闭网络会话
    func invalidate() {
        session.invalidateAndCancel()
    }
}
