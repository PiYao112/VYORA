
import Foundation

// MARK: - 网络响应

struct CodaNetworkResponse {
    let statusCode: Int
    let headers: [String: String]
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

// MARK: - 重定向安全检查

private final class CodaRedirectDelegate: NSObject, URLSessionTaskDelegate {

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

    init(
        allowedHosts: [String],
        cookieStorage: HTTPCookieStorage = .shared
    ) {

        self.allowedHosts = allowedHosts.map {
            $0.lowercased()
        }

        self.cookieStorage = cookieStorage

        let configuration = URLSessionConfiguration.default
        configuration.httpCookieStorage = cookieStorage
        configuration.httpShouldSetCookies = true
        configuration.httpCookieAcceptPolicy = .always
        configuration.timeoutIntervalForRequest = 30
        configuration.timeoutIntervalForResource = 60

        let delegate = CodaRedirectDelegate(
            allowedHosts: self.allowedHosts
        )

        self.session = URLSession(
            configuration: configuration,
            delegate: delegate,
            delegateQueue: nil
        )
    }

    // MARK: - GET / POST / 通用请求

    func request(
        urlString: String,
        method: String = "GET",
        headers: [String: String] = [:],
        body: Data? = nil,
        timeout: TimeInterval = 30
    ) async throws -> CodaNetworkResponse {

        guard let url = URL(string: urlString),
              let host = url.host?.lowercased() else {
            throw CodaNetworkError.invalidURL
        }

        guard url.scheme?.lowercased() == "https"
                || url.scheme?.lowercased() == "http" else {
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
            "GET", "POST", "PUT", "PATCH", "DELETE", "HEAD"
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

        for (key, value) in headers {

            let normalizedKey = key.lowercased()

            // 禁止覆盖关键传输层请求头
            if normalizedKey == "host"
                || normalizedKey == "content-length"
                || normalizedKey == "cookie" {
                continue
            }

            request.setValue(
                value,
                forHTTPHeaderField: key
            )
        }

        do {

            let (data, response) = try await session.data(
                for: request
            )

            guard let httpResponse = response as? HTTPURLResponse else {
                throw CodaNetworkError.invalidResponse
            }

            var responseHeaders: [String: String] = [:]

            for (key, value) in httpResponse.allHeaderFields {
                responseHeaders[String(describing: key)] =
                    String(describing: value)
            }

            return CodaNetworkResponse(
                statusCode: httpResponse.statusCode,
                headers: responseHeaders,
                data: data
            )

        } catch let error as CodaNetworkError {
            throw error

        } catch {
            throw CodaNetworkError.requestFailed(
                error.localizedDescription
            )
        }
    }

    // MARK: - JSON POST

    func postJSON(
        urlString: String,
        json: [String: Any],
        headers: [String: String] = [:]
    ) async throws -> CodaNetworkResponse {

        let body = try JSONSerialization.data(
            withJSONObject: json,
            options: [.fragmentsAllowed]
        )

        var requestHeaders = headers

        if requestHeaders["Content-Type"] == nil {
            requestHeaders["Content-Type"] = "application/json"
        }

        return try await request(
            urlString: urlString,
            method: "POST",
            headers: requestHeaders,
            body: body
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
            .expires: Date().addingTimeInterval(30 * 24 * 60 * 60)
        ]

        if let cookie = HTTPCookie(properties: properties) {
            cookieStorage.setCookie(cookie)
        }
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

    // MARK: - 域名白名单

    static func isHostAllowed(
        _ host: String,
        allowedHosts: [String]
    ) -> Bool {

        let normalizedHost = host.lowercased()

        return allowedHosts.contains { entry in

            let normalizedEntry = entry.lowercased()

            if normalizedEntry.hasPrefix("*.") {
                let suffix = String(normalizedEntry.dropFirst(2))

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
