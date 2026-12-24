
import Foundation
import JavaScriptCore
import CryptoKit

// MARK: - 本地化文本

struct CodaLocalizedText: Decodable {
    private let values: [String: String]

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()

        if let string = try? container.decode(String.self) {
            values = ["default": string]
            return
        }

        if let dictionary = try? container.decode([String: String].self) {
            values = dictionary
            return
        }

        values = [:]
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
    let coda: Int
    let id: String
    let name: CodaLocalizedText
    let version: String
    let main: String

    let author: CodaLocalizedText?
    let description: CodaLocalizedText?

    let permissions: [String]
    let hosts: [String]
    let secrets: [String]

    var displayName: String {
        name.displayName
    }

    var displayDescription: String {
        description?.displayName ?? ""
    }

    enum CodingKeys: String, CodingKey {
        case coda
        case id
        case name
        case version
        case main
        case author
        case description
        case permissions
        case hosts
        case secrets
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)

        coda = try container.decodeIfPresent(Int.self, forKey: .coda) ?? 1
        id = try container.decode(String.self, forKey: .id)
        name = try container.decode(CodaLocalizedText.self, forKey: .name)
        version = try container.decodeIfPresent(String.self, forKey: .version) ?? "1.0.0"
        main = try container.decodeIfPresent(String.self, forKey: .main) ?? "index.js"

        author = try container.decodeIfPresent(CodaLocalizedText.self, forKey: .author)
        description = try container.decodeIfPresent(CodaLocalizedText.self, forKey: .description)

        permissions = try container.decodeIfPresent([String].self, forKey: .permissions) ?? []
        hosts = try container.decodeIfPresent([String].self, forKey: .hosts) ?? []
        secrets = try container.decodeIfPresent([String].self, forKey: .secrets) ?? []
    }
}

// MARK: - 已注册音源

struct CodaRegisteredSource: Identifiable {
    let id: String
    let name: String
    let description: String
}

// MARK: - 插件运行错误

enum CodaPluginRuntimeError: LocalizedError {
    case invalidPluginDirectory
    case manifestNotFound
    case invalidManifest
    case invalidMainFile
    case mainFileNotFound
    case javascriptContextUnavailable
    case javascriptExecutionFailed(String)

    var errorDescription: String? {
        switch self {
        case .invalidPluginDirectory:
            return "插件目录无效"

        case .manifestNotFound:
            return "找不到 plugin.json"

        case .invalidManifest:
            return "插件清单格式错误"

        case .invalidMainFile:
            return "插件入口文件路径无效"

        case .mainFileNotFound:
            return "找不到插件入口文件"

        case .javascriptContextUnavailable:
            return "无法创建 JavaScript 运行环境"

        case .javascriptExecutionFailed(let message):
            return "JavaScript 执行失败：\(message)"
        }
    }
}

// MARK: - Coda 插件运行时

final class CodaPluginRuntime {

    static let shared = CodaPluginRuntime()

    private(set) var manifest: CodaPluginManifest?
    private(set) var registeredSources: [CodaRegisteredSource] = []

    private var jsContext: JSContext?
    private var pluginDirectory: URL?
    private var storage: UserDefaults?

    var onLog: ((String) -> Void)?

    private init() {}

    // MARK: - 插件加载

    func loadPlugin(from directoryURL: URL) throws {

        unloadPlugin()

        var isDirectory: ObjCBool = false

        guard FileManager.default.fileExists(
            atPath: directoryURL.path,
            isDirectory: &isDirectory
        ), isDirectory.boolValue else {
            throw CodaPluginRuntimeError.invalidPluginDirectory
        }

        let manifestURL = directoryURL.appendingPathComponent("plugin.json")

        guard FileManager.default.fileExists(atPath: manifestURL.path) else {
            throw CodaPluginRuntimeError.manifestNotFound
        }

        let manifestData = try Data(contentsOf: manifestURL)

        let decodedManifest: CodaPluginManifest

        do {
            decodedManifest = try JSONDecoder().decode(
                CodaPluginManifest.self,
                from: manifestData
            )
        } catch {
            throw CodaPluginRuntimeError.invalidManifest
        }

        guard !decodedManifest.id.isEmpty else {
            throw CodaPluginRuntimeError.invalidManifest
        }

        let mainName = decodedManifest.main

        guard !mainName.isEmpty,
              !mainName.hasPrefix("/"),
              !mainName.contains("..") else {
            throw CodaPluginRuntimeError.invalidMainFile
        }

        let mainURL = directoryURL.appendingPathComponent(mainName)

        let rootPath = directoryURL.standardizedFileURL.path
        let mainPath = mainURL.standardizedFileURL.path

        guard mainPath.hasPrefix(rootPath + "/") else {
            throw CodaPluginRuntimeError.invalidMainFile
        }

        guard FileManager.default.fileExists(atPath: mainURL.path) else {
            throw CodaPluginRuntimeError.mainFileNotFound
        }

        manifest = decodedManifest
        pluginDirectory = directoryURL

        let suiteName = "com.vyora.coda.\(decodedManifest.id)"
        storage = UserDefaults(suiteName: suiteName)

        let script = try String(contentsOf: mainURL, encoding: .utf8)

        try executePlugin(script)

        log("插件已加载：\(decodedManifest.displayName)")
    }

    // MARK: - JavaScript 环境

    private func executePlugin(_ script: String) throws {

        guard let context = JSContext() else {
            throw CodaPluginRuntimeError.javascriptContextUnavailable
        }

        jsContext = context

        context.exceptionHandler = { [weak self] _, exception in
            let message = exception?.toString() ?? "未知 JavaScript 错误"
            self?.log("JavaScript 异常：\(message)")
        }

        // MARK: 日志桥接

        let logBlock: @convention(block) (String) -> Void = {
            [weak self] message in
            self?.log(message)
        }

        context.setObject(
            logBlock,
            forKeyedSubscript: "__codaLog" as NSString
        )

        // MARK: 本地存储读取

        let storageGet: @convention(block) (String) -> String? = {
            [weak self] key in

            guard let defaults = self?.storage,
                  let data = defaults.data(forKey: key) else {
                return nil
            }

            return String(data: data, encoding: .utf8)
        }

        context.setObject(
            storageGet,
            forKeyedSubscript: "__codaStorageGet" as NSString
        )

        // MARK: 本地存储写入

        let storageSet: @convention(block) (String, String) -> Bool = {
            [weak self] key, json in

            guard let defaults = self?.storage,
                  let data = json.data(using: .utf8) else {
                return false
            }

            do {
                _ = try JSONSerialization.jsonObject(
                    with: data,
                    options: [.fragmentsAllowed]
                )

                defaults.set(data, forKey: key)
                return true

            } catch {
                return false
            }
        }

        context.setObject(
            storageSet,
            forKeyedSubscript: "__codaStorageSet" as NSString
        )

        // MARK: JavaScript 基础环境

        let bootstrap = """
        var module = { exports: {} };
        var exports = module.exports;

        var console = {
            log: function() {
                __codaLog(Array.prototype.slice.call(arguments).join(" "));
            },
            warn: function() {
                __codaLog("[WARN] " + Array.prototype.slice.call(arguments).join(" "));
            },
            error: function() {
                __codaLog("[ERROR] " + Array.prototype.slice.call(arguments).join(" "));
            }
        };

        var coda = {};

        coda.sources = {
            register: function(source) {
                __codaRegisterSource(source);
            },
            error: function(message) {
                throw new Error(String(message));
            }
        };

        // MARK: Storage

        coda.storage = {
            get: function(key) {
                var result = __codaStorageGet(String(key));

                if (result === null || result === undefined) {
                    return null;
                }

                try {
                    return JSON.parse(result);
                } catch (error) {
                    return result;
                }
            },

            set: function(key, value) {
                var json;

                try {
                    json = JSON.stringify(value);
                } catch (error) {
                    throw new Error("Storage value cannot be serialized");
                }

                if (json === undefined) {
                    throw new Error("Storage value is undefined");
                }

                if (!__codaStorageSet(String(key), json)) {
                    throw new Error("Storage write failed");
                }

                return true;
            }
        };

        // MARK: Byte conversion

        function __codaBytes(value) {

            if (value instanceof Uint8Array) {
                return value;
            }

            if (value instanceof ArrayBuffer) {
                return new Uint8Array(value);
            }

            if (Array.isArray(value)) {
                return new Uint8Array(value);
            }

            if (typeof value === "string") {
                var encoded = unescape(encodeURIComponent(value));
                var output = new Uint8Array(encoded.length);

                for (var i = 0; i < encoded.length; i++) {
                    output[i] = encoded.charCodeAt(i);
                }

                return output;
            }

            if (value && value.buffer instanceof ArrayBuffer) {
                return new Uint8Array(
                    value.buffer,
                    value.byteOffset || 0,
                    value.byteLength
                );
            }

            return new Uint8Array(0);
        }

        coda.codec = {};

        // MARK: Base64

        coda.codec.base64 = {

            encode: function(value) {
                var bytes = __codaBytes(value);
                var binary = "";

                for (var i = 0; i < bytes.length; i++) {
                    binary += String.fromCharCode(bytes[i]);
                }

                return btoa(binary);
            },

            decode: function(value) {
                var binary = atob(String(value));
                var output = new Uint8Array(binary.length);

                for (var i = 0; i < binary.length; i++) {
                    output[i] = binary.charCodeAt(i);
                }

                return output;
            }
        };

        // MARK: UTF-8

        coda.codec.utf8 = {

            encode: function(value) {
                var encoded = unescape(
                    encodeURIComponent(String(value))
                );

                var output = new Uint8Array(encoded.length);

                for (var i = 0; i < encoded.length; i++) {
                    output[i] = encoded.charCodeAt(i);
                }

                return output;
            },

            decode: function(value) {
                var bytes = __codaBytes(value);
                var escaped = "";

                for (var i = 0; i < bytes.length; i++) {
                    var hex = bytes[i].toString(16);

                    if (hex.length < 2) {
                        hex = "0" + hex;
                    }

                    escaped += "%" + hex;
                }

                return decodeURIComponent(escaped);
            }
        };

        // MARK: Hex

        coda.codec.hex = {

            encode: function(value) {
                var bytes = __codaBytes(value);
                var output = "";

                for (var i = 0; i < bytes.length; i++) {
                    var hex = bytes[i].toString(16);

                    if (hex.length < 2) {
                        hex = "0" + hex;
                    }

                    output += hex;
                }

                return output;
            },

            decode: function(value) {
                var hex = String(value)
                    .replace(/^0x/i, "")
                    .replace(/\\s/g, "");

                if (hex.length % 2 !== 0) {
                    throw new Error("Invalid hex string");
                }

                if (!/^[0-9a-f]*$/i.test(hex)) {
                    throw new Error("Invalid hex characters");
                }

                var output = new Uint8Array(hex.length / 2);

                for (var i = 0; i < output.length; i++) {
                    output[i] = parseInt(
                        hex.substr(i * 2, 2),
                        16
                    );
                }

                return output;
            }
        };

        // MARK: Byte concatenation

        coda.codec.concat = function() {

            var arrays = [];
            var totalLength = 0;

            for (var i = 0; i < arguments.length; i++) {
                var bytes = __codaBytes(arguments[i]);

                arrays.push(bytes);
                totalLength += bytes.length;
            }

            var output = new Uint8Array(totalLength);
            var offset = 0;

            for (var j = 0; j < arrays.length; j++) {
                output.set(arrays[j], offset);
                offset += arrays[j].length;
            }

            return output;
        };
        """

        context.evaluateScript(bootstrap)

        if let exception = context.exception {
            throw CodaPluginRuntimeError.javascriptExecutionFailed(
                exception.toString()
            )
        }

        // MARK: 音源注册桥接

        let registerBlock: @convention(block) (JSValue) -> Void = {
            [weak self] value in

            guard let dictionary = value.toDictionary() as? [String: Any] else {
                return
            }

            let id = dictionary["id"] as? String ?? UUID().uuidString
            let name = dictionary["name"] as? String ?? id
            let description = dictionary["description"] as? String ?? ""

            let source = CodaRegisteredSource(
                id: id,
                name: name,
                description: description
            )

            DispatchQueue.main.async {
                guard let self else { return }

                self.registeredSources.removeAll {
                    $0.id == source.id
                }

                self.registeredSources.append(source)
                self.log("已注册音源：\(source.name)")
            }
        }

        context.setObject(
            registerBlock,
            forKeyedSubscript: "__codaRegisterSource" as NSString
        )

        // MARK: 执行插件代码

        context.evaluateScript(script)

        if let exception = context.exception {
            throw CodaPluginRuntimeError.javascriptExecutionFailed(
                exception.toString()
            )
        }

        // MARK: 插件激活

        let activationScript = """
        (function() {
            if (
                module &&
                module.exports &&
                typeof module.exports.activate === "function"
            ) {
                module.exports.activate(coda);
                return true;
            }

            if (
                module &&
                module.exports &&
                typeof module.exports.default === "function"
            ) {
                module.exports.default(coda);
                return true;
            }

            return false;
        })();
        """

        let activationResult = context.evaluateScript(activationScript)

        if let exception = context.exception {
            throw CodaPluginRuntimeError.javascriptExecutionFailed(
                exception.toString()
            )
        }

        if activationResult?.toBool() != true {
            log("插件代码已载入，但未发现标准 activate 入口")
        }

        log("JavaScript 运行环境初始化完成")
    }

    // MARK: - 插件卸载

    func unloadPlugin() {

        jsContext?.exceptionHandler = nil
        jsContext = nil

        manifest = nil
        pluginDirectory = nil
        storage = nil

        registeredSources.removeAll()

        log("插件运行环境已卸载")
    }

    // MARK: - 运行状态

    var isLoaded: Bool {
        jsContext != nil && manifest != nil
    }

    // MARK: - SHA256

    func sha256(of data: Data) -> String {

        let digest = SHA256.hash(data: data)

        return digest
            .map { String(format: "%02x", $0) }
            .joined()
    }

    // MARK: - SHA256 校验

    func verifySHA256(
        data: Data,
        expected: String
    ) -> Bool {

        let actual = sha256(of: data)

        return actual.lowercased() == expected.lowercased()
    }

    // MARK: - 日志

    private func log(_ message: String) {

        DispatchQueue.main.async { [weak self] in
            self?.onLog?(message)
        }
    }
}
