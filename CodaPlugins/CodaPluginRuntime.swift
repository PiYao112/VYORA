import Foundation
import JavaScriptCore
import CryptoKit
import CommonCrypto
import Security
import UIKit

// MARK: - 本地化文本

struct CodaLocalizedText: Decodable {
    let values: [String: String]

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if let value = try? container.decode(String.self) {
            values = ["default": value]
        } else if let dictionary = try? container.decode([String: String].self) {
            values = dictionary
        } else {
            values = [:]
        }
    }

    var displayName: String {
        values["zh-Hans"]
            ?? values["zh-CN"]
            ?? values["zh"]
            ?? values["en"]
            ?? values["en-US"]
            ?? values.values.first
            ?? ""
    }
}

// MARK: - 插件清单

struct CodaPluginManifest: Decodable {
    let id: String
    let name: String
    let version: String
    let main: String
    let permissions: [String]?
    let hosts: [String]?

    enum CodingKeys: String, CodingKey {
        case id, name, version, main, permissions, hosts
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(String.self, forKey: .id)
        version = try container.decode(String.self, forKey: .version)
        main = try container.decode(String.self, forKey: .main)
        permissions = try container.decodeIfPresent([String].self, forKey: .permissions)
        hosts = try container.decodeIfPresent([String].self, forKey: .hosts)
        name = try container.decode(CodaLocalizedText.self, forKey: .name).displayName
    }

    var displayName: String { name }
}

// MARK: - 已注册音乐源

struct CodaRegisteredSource: Identifiable {
    let id: String
    let name: String
    let description: String
}

// MARK: - 插件运行错误

enum PluginError: LocalizedError {
    case manifestNotFound
    case invalidManifest
    case invalidMainPath
    case mainScriptNotFound
    case javascriptUnavailable
    case javascriptExecution(String)
    case networkUnavailable

    var errorDescription: String? {
        switch self {
        case .manifestNotFound: return "找不到 plugin.json"
        case .invalidManifest: return "插件清单格式不正确"
        case .invalidMainPath: return "插件入口路径不合法"
        case .mainScriptNotFound: return "找不到插件入口脚本"
        case .javascriptUnavailable: return "无法创建 JavaScriptCore 环境"
        case .javascriptExecution(let message): return "插件执行失败：\(message)"
        case .networkUnavailable: return "插件网络环境尚未初始化"
        }
    }
}

// MARK: - 插件运行环境

final class CodaPluginRuntime: NSObject {

    static let shared = CodaPluginRuntime()

    private(set) var manifest: CodaPluginManifest?
    private(set) var registeredSources: [CodaRegisteredSource] = []

    private var jsContext: JSContext?
    private var pluginDirectory: URL?
    private var storage: UserDefaults?
    private var network: CodaPluginNetwork?
    private var sourceObjects: [String: JSValue] = [:]

    var onLog: ((String) -> Void)?

    override init() {
        super.init()
    }

    // MARK: 加载插件

    func loadPlugin(from directory: URL) throws {
        unloadPlugin()

        let manifestURL = directory.appendingPathComponent("plugin.json")

        guard FileManager.default.fileExists(atPath: manifestURL.path) else {
            throw PluginError.manifestNotFound
        }

        let manifestData = try Data(contentsOf: manifestURL)

        let decodedManifest: CodaPluginManifest
        do {
            decodedManifest = try JSONDecoder().decode(
                CodaPluginManifest.self,
                from: manifestData
            )
        } catch {
            throw PluginError.invalidManifest
        }

        guard !decodedManifest.id.isEmpty,
              !decodedManifest.name.isEmpty,
              !decodedManifest.version.isEmpty,
              !decodedManifest.main.isEmpty else {
            throw PluginError.invalidManifest
        }

        let rootURL = directory.standardizedFileURL
        let mainURL = directory
            .appendingPathComponent(decodedManifest.main)
            .standardizedFileURL

        guard mainURL.path.hasPrefix(rootURL.path + "/") else {
            throw PluginError.invalidMainPath
        }

        guard FileManager.default.fileExists(atPath: mainURL.path) else {
            throw PluginError.mainScriptNotFound
        }

        let script = try String(contentsOf: mainURL, encoding: .utf8)

        manifest = decodedManifest
        pluginDirectory = directory
        storage = UserDefaults(
            suiteName: "com.vyora.coda.\(decodedManifest.id)"
        )
        network = CodaPluginNetwork(
            allowedHosts: decodedManifest.hosts ?? []
        )

        registeredSources.removeAll()
        sourceObjects.removeAll()

        try executePlugin(script)
        log("插件加载完成：\(decodedManifest.name)")
    }

    // MARK: JavaScript 环境

    private func executePlugin(_ script: String) throws {
        guard let context = JSContext() else {
            throw PluginError.javascriptUnavailable
        }

        jsContext = context

        context.exceptionHandler = { [weak self] _, exception in
            let message = exception?.toString() ?? "未知 JavaScript 错误"
            self?.log("JavaScript 错误：\(message)")
        }

        installLoggingBridge(context)
        installStorageBridge(context)
        installSourceBridge(context)
        installNetworkBridge(context)
        installCodecBridge(context)
        installCryptoBridge(context)
        installUIBridge(context)

        let bootstrap = """
        var module = { exports: {} };
        var exports = module.exports;

        function __codaNormalizeBytes(value) {
            if (value instanceof Uint8Array) return Array.from(value);

            if (typeof ArrayBuffer !== "undefined" &&
                ArrayBuffer.isView &&
                ArrayBuffer.isView(value)) {
                return Array.from(new Uint8Array(
                    value.buffer,
                    value.byteOffset,
                    value.byteLength
                ));
            }

            if (Array.isArray(value)) return value;
            return value;
        }

        var console = {
            log: function(message) {
                __codaLog(String(message));
            },
            error: function(message) {
                __codaLog("ERROR: " + String(message));
            },
            warn: function(message) {
                __codaLog("WARN: " + String(message));
            }
        };

        var coda = {
            plugin: {
                log: function(message) {
                    __codaLog(String(message));
                }
            },

            sources: {
                register: function(source) {
                    if (!source || typeof source !== "object") {
                        throw new Error("Invalid music source");
                    }
                    __codaRegisterSource(source);
                },
                error: function(code, message, details) {
                    var error = new Error(String(message || code || "Source error"));
                    error.code = code;
                    error.details = details;
                    throw error;
                }
            },

            storage: {
                get: function(key) {
                    var value = __codaStorageGet(String(key));
                    try {
                        return JSON.parse(value);
                    } catch (_) {
                        return null;
                    }
                },
                set: function(key, value) {
                    __codaStorageSet(String(key), JSON.stringify(value));
                },
                remove: function(key) {
                    __codaStorageRemove(String(key));
                }
            },

            net: {
                fetch: function(url, options) {
                    return new Promise(function(resolve, reject) {
                        __codaFetch(String(url), options || {}, resolve, reject);
                    });
                },
                cookies: {
                    list: function(url) {
                        return __codaCookieList(String(url));
                    },
                    get: function(url, name) {
                        return __codaCookieGet(String(url), String(name));
                    },
                    clear: function(url) {
                        return __codaCookieClear(String(url));
                    }
                }
            },

            ui: {
                openWebSession: function(options) {
                    return new Promise(function(resolve, reject) {
                        __codaOpenWebSession(
                            options || {},
                            resolve,
                            function(message) {
                                reject(new Error(String(message)));
                            }
                        );
                    });
                }
            },

            codec: {
                base64: {
                    encode: function(value) {
                        return __codaBase64Encode(String(value));
                    },
                    decode: function(value) {
                        return __codaBase64Decode(String(value));
                    }
                },
                utf8: {
                    encode: function(value) {
                        return new Uint8Array(__codaUTF8Encode(String(value)));
                    },
                    decode: function(value) {
                        return __codaUTF8Decode(__codaNormalizeBytes(value));
                    }
                },
                hex: {
                    encode: function(value) {
                        return __codaHexEncode(__codaNormalizeBytes(value));
                    },
                    decode: function(value) {
                        return new Uint8Array(__codaHexDecode(String(value)));
                    }
                },
                concat: function() {
                    var result = [];
                    for (var i = 0; i < arguments.length; i++) {
                        var item = __codaNormalizeBytes(arguments[i]);
                        if (Array.isArray(item)) result = result.concat(item);
                    }
                    return new Uint8Array(result);
                }
            },

            crypto: {
                md5: function(value, output) {
                    output = output || "hex";
                    var result = __codaMD5(__codaNormalizeBytes(value), output);
                    return output === "bytes" ? new Uint8Array(result) : result;
                },
                sha1: function(value, output) {
                    output = output || "hex";
                    var result = __codaSHA1(__codaNormalizeBytes(value), output);
                    return output === "bytes" ? new Uint8Array(result) : result;
                },
                randomBytes: function(count) {
                    return new Uint8Array(__codaRandomBytes(Number(count)));
                },
                uuid: function() {
                    return __codaUUID();
                },
                aes: {
                    encrypt: function(value, key, options) {
                        options = options || {};
                        var normalizedOptions = {};
                        Object.keys(options).forEach(function(name) {
                            normalizedOptions[name] = options[name];
                        });
                        if (normalizedOptions.iv !== undefined) {
                            normalizedOptions.iv =
                                __codaNormalizeBytes(normalizedOptions.iv);
                        }
                        var result = __codaAESEncrypt(
                            __codaNormalizeBytes(value),
                            __codaNormalizeBytes(key),
                            normalizedOptions
                        );
                        return String(options.output || "base64").toLowerCase() === "bytes"
                            ? new Uint8Array(result) : result;
                    }
                },
                rsa: {
                    encrypt: function(value, key, options) {
                        options = options || {};
                        var result = __codaRSAEncrypt(
                            __codaNormalizeBytes(value),
                            key,
                            options
                        );
                        return String(options.output || "base64").toLowerCase() === "bytes"
                            ? new Uint8Array(result) : result;
                    }
                }
            }
        };

        function __codaCreateResponse(status, headers, text, bytes, cookies) {
            var normalizedHeaders = {};
            Object.keys(headers || {}).forEach(function(key) {
                normalizedHeaders[key.toLowerCase()] = String(headers[key]);
            });

            var headerObject = {
                get: function(name) {
                    return normalizedHeaders[String(name).toLowerCase()] || null;
                },
                getSetCookie: function() {
                    return (cookies || []).slice();
                }
            };

            return {
                status: status,
                statusCode: status,
                ok: status >= 200 && status < 300,
                headers: headerObject,
                text: function() {
                    return Promise.resolve(text);
                },
                json: function() {
                    return Promise.resolve().then(function() {
                        return JSON.parse(text);
                    });
                },
                bytes: function() {
                    return Promise.resolve(new Uint8Array(bytes || []));
                }
            };
        }
        """

        context.evaluateScript(bootstrap)

        if let exception = context.exception {
            throw PluginError.javascriptExecution(exception.toString())
        }

        context.evaluateScript(script)

        if let exception = context.exception {
            throw PluginError.javascriptExecution(exception.toString())
        }

        let activateScript = """
        (function() {
            if (module && module.exports &&
                typeof module.exports.activate === "function") {
                module.exports.activate(coda);
                return true;
            }
            return false;
        })();
        """

        let result = context.evaluateScript(activateScript)

        if let exception = context.exception {
            throw PluginError.javascriptExecution(exception.toString())
        }

        guard result?.toBool() == true else {
            log("提示：插件没有提供 activate 入口")
            return
        }

        log("JavaScript 插件入口执行完成")
    }

    // MARK: 日志接口

    private func installLoggingBridge(_ context: JSContext) {
        let block: @convention(block) (String) -> Void = { [weak self] message in
            self?.log(message)
        }

        context.setObject(block, forKeyedSubscript: "__codaLog" as NSString)
    }

    // MARK: 音乐源注册接口

    private func installSourceBridge(_ context: JSContext) {
        let block: @convention(block) (JSValue) -> Void = { [weak self] value in
            guard let self else { return }

            let rawID = value.forProperty("id")?.toString()
            let id = (rawID?.isEmpty == false && rawID != "undefined")
                ? rawID! : UUID().uuidString

            let nameValue = value.forProperty("name")
            let localizedName = nameValue?.forProperty("zh-Hans")?.toString()
                ?? nameValue?.forProperty("zh-CN")?.toString()
                ?? nameValue?.forProperty("zh")?.toString()
                ?? nameValue?.forProperty("en")?.toString()
                ?? nameValue?.forProperty("en-US")?.toString()
            let plainName = nameValue?.toString()
            let name = [localizedName, plainName]
                .compactMap { $0 }
                .first { !$0.isEmpty && $0 != "[object Object]" && $0 != "undefined" }
                ?? self.manifest?.name
                ?? "音乐源"

            let descriptionValue = value.forProperty("description")
            let description = descriptionValue?.forProperty("zh-Hans")?.toString()
                ?? descriptionValue?.forProperty("zh-CN")?.toString()
                ?? descriptionValue?.forProperty("en")?.toString()
                ?? descriptionValue?.toString()
                ?? ""

            let source = CodaRegisteredSource(
                id: id,
                name: name,
                description: description == "[object Object]" ? "" : description
            )

            // 保留原始 JS 对象，里面包含 searchSongs/getAudioSource/getLyrics 等函数。
            self.sourceObjects[id] = value

            let update = {
                if let index = self.registeredSources.firstIndex(where: { $0.id == id }) {
                    self.registeredSources[index] = source
                } else {
                    self.registeredSources.append(source)
                }
                self.log("注册音乐源：\(name)")
            }

            if Thread.isMainThread { update() }
            else { DispatchQueue.main.async(execute: update) }
        }

        context.setObject(block, forKeyedSubscript: "__codaRegisterSource" as NSString)
    }

    // MARK: 插件能力调用

    @MainActor
    func callSourceMethod(
        sourceID: String,
        capability: String,
        method: String,
        arguments: [Any] = []
    ) async throws -> Any {
        guard let context = jsContext,
              let source = sourceObjects[sourceID] else {
            throw PluginError.javascriptExecution("音乐源尚未注册，请先重新运行插件")
        }

        let capabilities = source.forProperty("capabilities")
        let capabilityObject = capabilities?.forProperty(capability)
        guard let function = capabilityObject?.forProperty(method),
              !function.isUndefined,
              !function.isNull,
              function.isObject else {
            throw PluginError.javascriptExecution("插件未提供能力：\(capability).\(method)")
        }

        context.exception = nil
        guard let result = function.call(withArguments: arguments) else {
            if let exception = context.exception {
                throw PluginError.javascriptExecution(exception.toString())
            }
            return NSNull()
        }

        return try await withCheckedThrowingContinuation { continuation in
            let resolveBlock: @convention(block) (String) -> Void = { json in
                guard let data = json.data(using: .utf8) else {
                    continuation.resume(returning: NSNull())
                    return
                }
                do {
                    let object = try JSONSerialization.jsonObject(
                        with: data,
                        options: [.fragmentsAllowed]
                    )
                    continuation.resume(returning: object)
                } catch {
                    continuation.resume(throwing: error)
                }
            }

            let rejectBlock: @convention(block) (String) -> Void = { message in
                continuation.resume(
                    throwing: PluginError.javascriptExecution(message)
                )
            }

            context.setObject(resolveBlock, forKeyedSubscript: "__vyoraPromiseResolve" as NSString)
            context.setObject(rejectBlock, forKeyedSubscript: "__vyoraPromiseReject" as NSString)
            context.setObject(result, forKeyedSubscript: "__vyoraPendingPromiseResult" as NSString)

            let bridge = context.evaluateScript("""
            (function(value) {
                function resolve(result) {
                    var json;
                    try { json = JSON.stringify(result === undefined ? null : result); }
                    catch (error) { __vyoraPromiseReject(String(error)); return; }
                    __vyoraPromiseResolve(json === undefined ? "null" : json);
                }
                function reject(error) {
                    __vyoraPromiseReject(String(error && error.message ? error.message : error));
                }
                if (value && typeof value.then === "function") value.then(resolve, reject);
                else resolve(value);
            })(__vyoraPendingPromiseResult);
            """)

            if let exception = context.exception {
                continuation.resume(throwing: PluginError.javascriptExecution(exception.toString()))
            } else if bridge == nil {
                continuation.resume(throwing: PluginError.javascriptExecution("无法连接插件返回结果"))
            }
        }
    }

    func saveSessionCredentials(_ credentials: [String: Any]) {
        storage?.set(credentials, forKey: "VYORA.auth.credentials")
    }

    @MainActor
    func restoreSavedSessionIfNeeded() async {
        guard let credentials = storage?.dictionary(forKey: "VYORA.auth.credentials"),
              let sourceID = registeredSources.first?.id else { return }
        do {
            _ = try await callSourceMethod(
                sourceID: sourceID,
                capability: "auth@1",
                method: "restoreSession",
                arguments: [credentials]
            )
            log("已恢复音乐源登录状态")
        } catch {
            log("恢复登录状态失败：\(error.localizedDescription)")
        }
    }

    func isAllowedResourceURL(_ urlString: String) -> Bool {
        guard let url = URL(string: urlString),
              url.scheme?.lowercased() == "https",
              let host = url.host else { return false }
        return CodaPluginNetwork.isHostAllowed(
            host,
            allowedHosts: manifest?.hosts ?? []
        )
    }

    // MARK: 存储接口

    private func installStorageBridge(_ context: JSContext) {
        let getBlock: @convention(block) (String) -> String = { [weak self] key in
            self?.storage?.string(forKey: key) ?? "null"
        }

        let setBlock: @convention(block) (String, String) -> Void = {
            [weak self] key, value in
            self?.storage?.set(value, forKey: key)
        }

        let removeBlock: @convention(block) (String) -> Void = {
            [weak self] key in
            self?.storage?.removeObject(forKey: key)
        }

        context.setObject(getBlock, forKeyedSubscript: "__codaStorageGet" as NSString)
        context.setObject(setBlock, forKeyedSubscript: "__codaStorageSet" as NSString)
        context.setObject(removeBlock, forKeyedSubscript: "__codaStorageRemove" as NSString)
    }

    // MARK: 网络接口

    private func installNetworkBridge(_ context: JSContext) {
        let fetchBlock: @convention(block) (
            String,
            JSValue,
            JSValue,
            JSValue
        ) -> Void = { [weak self] url, options, resolve, reject in

            guard let self, let network = self.network else {
                reject.call(withArguments: ["Network unavailable"])
                return
            }

            let dictionary = options.toDictionary() as? [String: Any] ?? [:]
            let method = dictionary["method"] as? String ?? "GET"
            let headers = dictionary["headers"] as? [String: String] ?? [:]
            let timeout = dictionary["timeout"] as? Double ?? 30

            var bodyData: Data?

            if let body = dictionary["body"] as? String {
                bodyData = body.data(using: .utf8)
            } else if let body = dictionary["body"] as? [NSNumber] {
                bodyData = Data(body.map { UInt8(truncating: $0) })
            }

            // 当前网络层只提供五参数 request。
            // redirect 和 cookies 选项由网络层自身策略处理。

            Task {
                do {
                    let response = try await network.request(
                        urlString: url,
                        method: method,
                        headers: headers,
                        body: bodyData,
                        timeout: timeout
                    )

                    let responseHeaders = response.headers
                    let responseText = response.text
                    let responseBytes = Array(response.data)

                    let cookieValues = response.headers.first {
                        $0.key.caseInsensitiveCompare("Set-Cookie") == .orderedSame
                    }.map {
                        [$0.value]
                    } ?? []

                    DispatchQueue.main.async {
                        guard let jsContext = self.jsContext,
                              let factory = jsContext.objectForKeyedSubscript(
                                "__codaCreateResponse"
                              ) else {
                            reject.call(withArguments: [
                                "JavaScript context unavailable"
                            ])
                            return
                        }

                        let result = factory.call(
                            withArguments: [
                                response.statusCode,
                                responseHeaders,
                                responseText,
                                responseBytes,
                                cookieValues
                            ]
                        )

                        if let result {
                            resolve.call(withArguments: [result])
                        } else {
                            reject.call(withArguments: [
                                "Could not create response"
                            ])
                        }
                    }
                } catch {
                    DispatchQueue.main.async {
                        reject.call(withArguments: [
                            error.localizedDescription
                        ])
                    }
                }
            }
        }

        context.setObject(fetchBlock, forKeyedSubscript: "__codaFetch" as NSString)

        let cookieListBlock: @convention(block) (String) -> [[String: String]] = {
            [weak self] url in

            guard let cookies = self?.network?.cookies(for: url) else {
                return []
            }

            return cookies.map {
                [
                    "name": $0.name,
                    "value": $0.value,
                    "domain": $0.domain,
                    "path": $0.path
                ]
            }
        }

        let cookieGetBlock: @convention(block) (String, String) -> String = {
            [weak self] url, name in

            self?.network?
                .cookies(for: url)
                .first(where: { $0.name == name })?
                .value ?? ""
        }

        let cookieClearBlock: @convention(block) (String) -> Void = {
            [weak self] url in
            self?.network?.clearCookies(for: url)
        }

        context.setObject(cookieListBlock, forKeyedSubscript: "__codaCookieList" as NSString)
        context.setObject(cookieGetBlock, forKeyedSubscript: "__codaCookieGet" as NSString)
        context.setObject(cookieClearBlock, forKeyedSubscript: "__codaCookieClear" as NSString)
    }

    // MARK: 网页会话接口

    private func installUIBridge(_ context: JSContext) {
        let openWebSessionBlock: @convention(block) (
            JSValue,
            JSValue,
            JSValue
        ) -> Void = { [weak self, weak context] optionsValue, resolve, reject in

            guard let self else {
                reject.call(withArguments: ["Plugin runtime unavailable"])
                return
            }

            guard let context else {
                reject.call(withArguments: ["JavaScript context unavailable"])
                return
            }

            guard self.manifest?.permissions?.contains("ui.web") == true else {
                reject.call(withArguments: [
                    "Plugin permission ui.web is required"
                ])
                return
            }

            guard let options = optionsValue.toDictionary() as? [String: Any],
                  let url = options["url"] as? String,
                  !url.isEmpty else {
                reject.call(withArguments: ["Invalid web session URL"])
                return
            }

            let title = options["title"] as? String ?? "网页验证"
            let userAgent = options["userAgent"] as? String
            let finish = options["finish"] as? [String: Any] ?? [:]
            let finishURLPrefix = finish["urlPrefix"] as? String
            let finishButton = finish["button"] as? String

            guard let parsedURL = URL(string: url),
                  let scheme = parsedURL.scheme?.lowercased(),
                  scheme == "https" || scheme == "http" else {
                reject.call(withArguments: ["Invalid web session URL"])
                return
            }

            Task { @MainActor in
                CodaPluginWebSessionCenter.shared.present(
                    url: url,
                    title: title,
                    userAgent: userAgent,
                    finishURLPrefix: finishURLPrefix,
                    finishButton: finishButton
                ) { result in

                    if let error = result["error"] as? String {
                        reject.call(withArguments: [error])
                        return
                    }

                    let resultObject = JSValue(newObjectIn: context)

                    resultObject?.setObject(
                        result["url"] ?? "",
                        forKeyedSubscript: "url" as NSString
                    )

                    if let resultObject {
                        resolve.call(withArguments: [resultObject])
                    } else {
                        reject.call(withArguments: [
                            "Could not create web session result"
                        ])
                    }
                }
            }
        }

        context.setObject(
            openWebSessionBlock,
            forKeyedSubscript: "__codaOpenWebSession" as NSString
        )
    }

    // MARK: 编码接口

    private func installCodecBridge(_ context: JSContext) {
        let base64Encode: @convention(block) (String) -> String = { value in
            Data(value.utf8).base64EncodedString()
        }

        let base64Decode: @convention(block) (String) -> String = { value in
            guard let data = Data(base64Encoded: value) else {
                return ""
            }
            return String(data: data, encoding: .utf8) ?? ""
        }

        let utf8Encode: @convention(block) (String) -> [UInt8] = { value in
            Array(value.utf8)
        }

        let utf8Decode: @convention(block) (JSValue) -> String = { value in
            String(data: Self.data(from: value), encoding: .utf8) ?? ""
        }

        let hexEncode: @convention(block) (JSValue) -> String = { value in
            Self.data(from: value)
                .map { String(format: "%02x", $0) }
                .joined()
        }

        let hexDecode: @convention(block) (String) -> [UInt8] = { value in
            Array(Self.dataFromHex(value))
        }

        context.setObject(base64Encode, forKeyedSubscript: "__codaBase64Encode" as NSString)
        context.setObject(base64Decode, forKeyedSubscript: "__codaBase64Decode" as NSString)
        context.setObject(utf8Encode, forKeyedSubscript: "__codaUTF8Encode" as NSString)
        context.setObject(utf8Decode, forKeyedSubscript: "__codaUTF8Decode" as NSString)
        context.setObject(hexEncode, forKeyedSubscript: "__codaHexEncode" as NSString)
        context.setObject(hexDecode, forKeyedSubscript: "__codaHexDecode" as NSString)
    }

    // MARK: 加密接口

    private func installCryptoBridge(_ context: JSContext) {
        let md5Block: @convention(block) (JSValue, String) -> JSValue = {
            value, output in

            let digest = Insecure.MD5.hash(data: Self.data(from: value))
            return Self.makeJSOutput(
                Data(digest),
                format: output,
                context: context
            )
        }

        let sha1Block: @convention(block) (JSValue, String) -> JSValue = {
            value, output in

            let digest = Insecure.SHA1.hash(data: Self.data(from: value))
            return Self.makeJSOutput(
                Data(digest),
                format: output,
                context: context
            )
        }

        let randomBlock: @convention(block) (Int) -> [UInt8] = { count in
            guard count > 0, count <= 1_048_576 else {
                return []
            }

            var bytes = [UInt8](repeating: 0, count: count)
            let status = SecRandomCopyBytes(
                kSecRandomDefault,
                count,
                &bytes
            )

            return status == errSecSuccess ? bytes : []
        }

        let uuidBlock: @convention(block) () -> String = {
            UUID().uuidString.lowercased()
        }

        let aesBlock: @convention(block) (
            JSValue,
            JSValue,
            JSValue
        ) -> JSValue = { [weak self] payload, keyValue, optionsValue in

            guard let self else {
                return JSValue(undefinedIn: context)
            }

            do {
                let options = optionsValue.toDictionary() as? [String: Any] ?? [:]
                let mode = (options["mode"] as? String ?? "cbc").lowercased()
                let output = options["output"] as? String ?? "base64"

                let input = Self.data(from: payload)
                let key = Self.data(from: keyValue)

                let result: Data

                if mode == "gcm" {
                    let nonceData: Data

                    if let ivValue = optionsValue.objectForKeyedSubscript("iv"),
                       !ivValue.isUndefined,
                       !ivValue.isNull {
                        nonceData = Self.data(from: ivValue)
                    } else {
                        nonceData = Data()
                    }

                    let nonce = nonceData.isEmpty
                        ? AES.GCM.Nonce()
                        : try AES.GCM.Nonce(data: nonceData)

                    let symmetricKey = SymmetricKey(data: key)

                    let sealed = try AES.GCM.seal(
                        input,
                        using: symmetricKey,
                        nonce: nonce
                    )

                    result = sealed.ciphertext + sealed.tag
                } else {
                    let iv: Data

                    if let ivValue = optionsValue.objectForKeyedSubscript("iv"),
                       !ivValue.isUndefined,
                       !ivValue.isNull {
                        iv = Self.data(from: ivValue)
                    } else {
                        iv = key
                    }

                    let padding = options["padding"] as? Bool ?? true

                    result = try Self.aesCBCEncrypt(
                        input,
                        key: key,
                        iv: iv,
                        padding: padding
                    )
                }

                return Self.makeJSOutput(
                    result,
                    format: output,
                    context: context
                )
            } catch {
                self.log("AES 加密失败：\(error.localizedDescription)")
                return JSValue(undefinedIn: context)
            }
        }

        let rsaBlock: @convention(block) (
            JSValue,
            JSValue,
            JSValue
        ) -> JSValue = { [weak self] payload, keyValue, optionsValue in

            guard let self else {
                return JSValue(undefinedIn: context)
            }

            do {
                let options = optionsValue.toDictionary() as? [String: Any] ?? [:]
                let output = options["output"] as? String ?? "base64"
                let padding = (options["padding"] as? String ?? "pkcs1").lowercased()

                guard padding == "pkcs1" else {
                    throw NSError(
                        domain: "CodaCrypto",
                        code: -10,
                        userInfo: [
                            NSLocalizedDescriptionKey:
                                "目前仅支持 RSA PKCS#1 v1.5 padding"
                        ]
                    )
                }

                let input = Self.data(from: payload)

                let keyData: Data
                if keyValue.isString {
                    keyData = try Self.decodeRSAKey(
                        keyValue.toString() ?? ""
                    )
                } else {
                    keyData = Self.data(from: keyValue)
                }

                let encrypted = try Self.rsaEncrypt(
                    input,
                    publicKeyData: keyData
                )

                return Self.makeJSOutput(
                    encrypted,
                    format: output,
                    context: context
                )
            } catch {
                self.log("RSA 加密失败：\(error.localizedDescription)")
                return JSValue(undefinedIn: context)
            }
        }

        context.setObject(md5Block, forKeyedSubscript: "__codaMD5" as NSString)
        context.setObject(sha1Block, forKeyedSubscript: "__codaSHA1" as NSString)
        context.setObject(randomBlock, forKeyedSubscript: "__codaRandomBytes" as NSString)
        context.setObject(uuidBlock, forKeyedSubscript: "__codaUUID" as NSString)
        context.setObject(aesBlock, forKeyedSubscript: "__codaAESEncrypt" as NSString)
        context.setObject(rsaBlock, forKeyedSubscript: "__codaRSAEncrypt" as NSString)
    }

    // MARK: 数据转换

    private static func data(from value: JSValue) -> Data {
        if value.isString {
            return Data((value.toString() ?? "").utf8)
        }

        if let array = value.toArray() as? [NSNumber] {
            return Data(array.map { UInt8(truncating: $0) })
        }

        if let dictionary = value.toDictionary() as? [String: Any],
           let bytes = dictionary["data"] as? [NSNumber] {
            return Data(bytes.map { UInt8(truncating: $0) })
        }

        return Data()
    }

    private static func dataFromHex(_ value: String) -> Data {
        let cleaned = value
            .replacingOccurrences(of: " ", with: "")
            .replacingOccurrences(of: "\n", with: "")
            .replacingOccurrences(of: "0x", with: "")
            .replacingOccurrences(of: "0X", with: "")

        guard cleaned.count.isMultiple(of: 2) else {
            return Data()
        }

        var result = Data()
        var index = cleaned.startIndex

        while index < cleaned.endIndex {
            let next = cleaned.index(index, offsetBy: 2)
            guard let byte = UInt8(cleaned[index..<next], radix: 16) else {
                return Data()
            }
            result.append(byte)
            index = next
        }

        return result
    }

    // MARK: 加密输出格式

    private static func makeJSOutput(
        _ data: Data,
        format: String,
        context: JSContext
    ) -> JSValue {
        switch format.lowercased() {
        case "hex":
            let value = data.map { String(format: "%02x", $0) }.joined()
            return JSValue(object: value, in: context)

        case "bytes":
            let bytes = data.map { NSNumber(value: $0) }
            return JSValue(object: bytes, in: context)

        case "base64":
            return JSValue(
                object: data.base64EncodedString(),
                in: context
            )

        default:
            return JSValue(
                object: data.base64EncodedString(),
                in: context
            )
        }
    }

    // MARK: RSA Base64 / DER 公钥解析

    private static func decodeRSAKey(_ value: String) throws -> Data {
        var cleaned = value
            .replacingOccurrences(of: "-----BEGIN PUBLIC KEY-----", with: "")
            .replacingOccurrences(of: "-----END PUBLIC KEY-----", with: "")
            .replacingOccurrences(of: "-----BEGIN RSA PUBLIC KEY-----", with: "")
            .replacingOccurrences(of: "-----END RSA PUBLIC KEY-----", with: "")

        cleaned = cleaned
            .components(separatedBy: .whitespacesAndNewlines)
            .joined()

        guard let decoded = Data(base64Encoded: cleaned) else {
            throw NSError(
                domain: "CodaCrypto",
                code: -11,
                userInfo: [
                    NSLocalizedDescriptionKey:
                        "RSA 公钥不是有效的 Base64 数据"
                ]
            )
        }

        return decoded
    }

    private static func rsaPublicKeyComponents(
        from data: Data
    ) -> (keyData: Data, bitCount: Int?) {
        let bytes = [UInt8](data)

        guard !bytes.isEmpty else {
            return (data, nil)
        }

        if let outer = readDERElement(bytes, at: 0),
           outer.tag == 0x30,
           let algorithm = readDERElement(bytes, at: outer.contentStart),
           algorithm.tag == 0x30,
           let bitString = readDERElement(bytes, at: algorithm.end),
           bitString.tag == 0x03,
           bitString.contentStart < bitString.end,
           bytes[bitString.contentStart] == 0 {

            let keyStart = bitString.contentStart + 1

            if keyStart < bitString.end {
                let keyBytes = Array(bytes[keyStart..<bitString.end])
                return (
                    Data(keyBytes),
                    rsaModulusBitCount(fromPKCS1: keyBytes)
                )
            }
        }

        return (
            data,
            rsaModulusBitCount(fromPKCS1: bytes)
        )
    }

    private static func readDERElement(
        _ bytes: [UInt8],
        at offset: Int
    ) -> (tag: UInt8, contentStart: Int, end: Int)? {
        guard offset >= 0, offset + 2 <= bytes.count else {
            return nil
        }

        let tag = bytes[offset]
        let firstLength = bytes[offset + 1]
        var contentStart = offset + 2
        var length = 0

        if firstLength & 0x80 == 0 {
            length = Int(firstLength)
        } else {
            let lengthBytes = Int(firstLength & 0x7F)

            guard lengthBytes > 0,
                  lengthBytes <= 4,
                  contentStart + lengthBytes <= bytes.count else {
                return nil
            }

            for index in 0..<lengthBytes {
                length = (length << 8) | Int(bytes[contentStart + index])
            }

            contentStart += lengthBytes
        }

        guard length >= 0,
              contentStart + length <= bytes.count else {
            return nil
        }

        return (tag, contentStart, contentStart + length)
    }

    private static func rsaModulusBitCount(
        fromPKCS1 bytes: [UInt8]
    ) -> Int? {
        guard let sequence = readDERElement(bytes, at: 0),
              sequence.tag == 0x30,
              let modulus = readDERElement(bytes, at: sequence.contentStart),
              modulus.tag == 0x02,
              modulus.contentStart < modulus.end else {
            return nil
        }

        var start = modulus.contentStart

        while start < modulus.end && bytes[start] == 0 {
            start += 1
        }

        guard start < modulus.end else {
            return nil
        }

        let firstByteBits = 8 - bytes[start].leadingZeroBitCount
        let remainingBytes = modulus.end - start - 1

        return remainingBytes * 8 + firstByteBits
    }

    // MARK: AES-CBC

    private static func aesCBCEncrypt(
        _ input: Data,
        key: Data,
        iv: Data,
        padding: Bool
    ) throws -> Data {
        guard [16, 24, 32].contains(key.count) else {
            throw NSError(
                domain: "CodaCrypto",
                code: -1,
                userInfo: [
                    NSLocalizedDescriptionKey:
                        "AES 密钥长度必须为 16、24 或 32 字节"
                ]
            )
        }

        guard iv.count == kCCBlockSizeAES128 else {
            throw NSError(
                domain: "CodaCrypto",
                code: -2,
                userInfo: [
                    NSLocalizedDescriptionKey:
                        "AES-CBC IV 必须为 16 字节"
                ]
            )
        }

        if !padding && input.count % kCCBlockSizeAES128 != 0 {
            throw NSError(
                domain: "CodaCrypto",
                code: -6,
                userInfo: [
                    NSLocalizedDescriptionKey:
                        "关闭 Padding 时，AES-CBC 输入长度必须是 16 字节的整数倍"
                ]
            )
        }

        let outputLength = input.count + (padding ? kCCBlockSizeAES128 : 0)
        var output = Data(count: max(outputLength, 1))
        var movedBytes = 0

        let options = padding
            ? CCOptions(kCCOptionPKCS7Padding)
            : CCOptions(0)

        let status = output.withUnsafeMutableBytes { outputBuffer in
            input.withUnsafeBytes { inputBuffer in
                key.withUnsafeBytes { keyBuffer in
                    iv.withUnsafeBytes { ivBuffer in
                        CCCrypt(
                            CCOperation(kCCEncrypt),
                            CCAlgorithm(kCCAlgorithmAES),
                            options,
                            keyBuffer.baseAddress,
                            key.count,
                            ivBuffer.baseAddress,
                            inputBuffer.baseAddress,
                            input.count,
                            outputBuffer.baseAddress,
                            outputLength,
                            &movedBytes
                        )
                    }
                }
            }
        }

        guard status == kCCSuccess else {
            throw NSError(
                domain: "CodaCrypto",
                code: Int(status),
                userInfo: [
                    NSLocalizedDescriptionKey: "AES-CBC 加密失败"
                ]
            )
        }

        output.count = movedBytes
        return output
    }

    // MARK: RSA 公钥加密

    private static func rsaEncrypt(
        _ input: Data,
        publicKeyData: Data
    ) throws -> Data {
        let components = rsaPublicKeyComponents(from: publicKeyData)

        var attributes: [String: Any] = [
            kSecAttrKeyType as String: kSecAttrKeyTypeRSA,
            kSecAttrKeyClass as String: kSecAttrKeyClassPublic
        ]

        if let bitCount = components.bitCount {
            attributes[kSecAttrKeySizeInBits as String] = bitCount
        }

        var creationError: Unmanaged<CFError>?

        guard let publicKey = SecKeyCreateWithData(
            components.keyData as CFData,
            attributes as CFDictionary,
            &creationError
        ) else {
            let message = creationError?.takeRetainedValue().localizedDescription
                ?? "无法读取 RSA 公钥"

            throw NSError(
                domain: "CodaCrypto",
                code: -3,
                userInfo: [NSLocalizedDescriptionKey: message]
            )
        }

        let algorithm = SecKeyAlgorithm.rsaEncryptionPKCS1

        guard SecKeyIsAlgorithmSupported(
            publicKey,
            .encrypt,
            algorithm
        ) else {
            throw NSError(
                domain: "CodaCrypto",
                code: -4,
                userInfo: [
                    NSLocalizedDescriptionKey:
                        "当前 RSA 公钥不支持 PKCS#1 加密"
                ]
            )
        }

        var encryptionError: Unmanaged<CFError>?

        guard let encrypted = SecKeyCreateEncryptedData(
            publicKey,
            algorithm,
            input as CFData,
            &encryptionError
        ) else {
            let message = encryptionError?.takeRetainedValue().localizedDescription
                ?? "RSA 加密失败"

            throw NSError(
                domain: "CodaCrypto",
                code: -5,
                userInfo: [NSLocalizedDescriptionKey: message]
            )
        }

        return encrypted as Data
    }

    // MARK: SHA-256

    static func sha256(of fileURL: URL) throws -> String {
        let data = try Data(contentsOf: fileURL)
        let digest = SHA256.hash(data: data)

        return digest
            .map { String(format: "%02x", $0) }
            .joined()
    }

    static func verifySHA256(
        fileURL: URL,
        expected: String
    ) throws -> Bool {
        let actual = try sha256(of: fileURL)
        return actual.lowercased() == expected.lowercased()
    }

    // MARK: 卸载插件

    func unloadPlugin() {
        network?.invalidate()
        network = nil
        jsContext = nil
        storage = nil
        manifest = nil
        pluginDirectory = nil
        registeredSources.removeAll()
        sourceObjects.removeAll()
        log("插件已卸载")
    }

    // MARK: 状态

    var isLoaded: Bool {
        jsContext != nil && manifest != nil
    }

    // MARK: 日志

    private func log(_ message: String) {
        onLog?(message)
        print("[VYORA Coda] \(message)")
    }

    deinit {
        network?.invalidate()
    }
}
