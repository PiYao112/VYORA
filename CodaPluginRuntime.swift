
import Foundation
import JavaScriptCore
import CryptoKit

// MARK: - 多语言文本

struct CodaLocalizedText: Decodable {
    let value: String

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()

        if let string = try? container.decode(String.self) {
            value = string
            return
        }

        let dictionary = try container.decode([String: String].self)

        value = dictionary["zh-Hans"]
            ?? dictionary["zh"]
            ?? dictionary["en"]
            ?? dictionary.values.first
            ?? "未命名插件"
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
        case id
        case name
        case version
        case main
        case permissions
        case hosts
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)

        id = try container.decode(String.self, forKey: .id)

        let localizedName = try container.decode(
            CodaLocalizedText.self,
            forKey: .name
        )
        name = localizedName.value

        version = try container.decode(String.self, forKey: .version)
        main = try container.decode(String.self, forKey: .main)

        permissions = try container.decodeIfPresent(
            [String].self,
            forKey: .permissions
        )

        hosts = try container.decodeIfPresent(
            [String].self,
            forKey: .hosts
        )
    }
}

// MARK: - 已注册音乐源

struct CodaRegisteredSource: Identifiable {
    let id: String
    let name: String
    let description: String
}

// MARK: - 插件运行环境

final class CodaPluginRuntime: NSObject {

    private(set) var manifest: CodaPluginManifest?
    private(set) var registeredSources: [CodaRegisteredSource] = []

    private var jsContext: JSContext?
    private var pluginDirectory: URL?

    var onLog: ((String) -> Void)?

    // MARK: 加载插件

    func loadPlugin(from directory: URL) throws {

        let manifestURL = directory.appendingPathComponent("plugin.json")

        guard FileManager.default.fileExists(atPath: manifestURL.path) else {
            throw PluginError.manifestNotFound
        }

        let manifestData = try Data(contentsOf: manifestURL)

        let decodedManifest = try JSONDecoder().decode(
            CodaPluginManifest.self,
            from: manifestData
        )

        guard !decodedManifest.id.isEmpty,
              !decodedManifest.name.isEmpty,
              !decodedManifest.main.isEmpty else {
            throw PluginError.invalidManifest
        }

        let mainURL = directory
            .appendingPathComponent(decodedManifest.main)
            .standardizedFileURL

        let rootPath = directory.standardizedFileURL.path

        guard mainURL.path.hasPrefix(rootPath + "/") else {
            throw PluginError.invalidMainPath
        }

        guard FileManager.default.fileExists(atPath: mainURL.path) else {
            throw PluginError.mainScriptNotFound
        }

        let script = try String(
            contentsOf: mainURL,
            encoding: .utf8
        )

        manifest = decodedManifest
        pluginDirectory = directory
        registeredSources.removeAll()

        try executePlugin(script)

        log("插件加载完成：\(decodedManifest.name)")
    }

    // MARK: JavaScriptCore

    private func executePlugin(_ script: String) throws {

        guard let context = JSContext() else {
            throw PluginError.javascriptUnavailable
        }

        jsContext = context

        context.exceptionHandler = { [weak self] _, exception in
            let message = exception?.toString() ?? "未知 JavaScript 错误"
            self?.log("JavaScript 错误：\(message)")
        }

        // 注册音乐源

        let registerSource: @convention(block) (JSValue) -> Void = {
            [weak self] value in

            guard let self = self,
                  let dictionary = value.toDictionary() as? [String: Any] else {
                return
            }

            let id = dictionary["id"] as? String
                ?? UUID().uuidString

            let name = Self.localizedValue(
                dictionary["name"]
            ) ?? "未命名音乐源"

            let description = Self.localizedValue(
                dictionary["description"]
            ) ?? ""

            let source = CodaRegisteredSource(
                id: id,
                name: name,
                description: description
            )

            if !self.registeredSources.contains(where: {
                $0.id == id
            }) {
                self.registeredSources.append(source)
                self.log("注册音乐源：\(name)")
            }
        }

        context.setObject(
            registerSource,
            forKeyedSubscript: "__codaRegisterSource" as NSString
        )

        // 基础 Coda 对象

        let bootstrap = """
        var module = { exports: {} };
        var exports = module.exports;

        var console = {
            log: function(message) {
                // 日志由宿主接收
            },
            error: function(message) {
                // 错误由宿主接收
            },
            warn: function(message) {},
            info: function(message) {}
        };

        var coda = {
            sources: {
                register: function(source) {
                    if (
                        typeof source !== "object" ||
                        source === null
                    ) {
                        throw new Error("Invalid music source");
                    }

                    __codaRegisterSource(source);
                },

                error: function(code, message, details) {
                    var error = new Error(String(message || code));
                    error.code = code;
                    error.details = details;
                    return error;
                }
            },

            plugin: {
                log: function(message) {
                    console.log(String(message));
                }
            }
        };
        """

        context.evaluateScript(bootstrap)

        if let exception = context.exception {
            throw PluginError.javascriptExecution(
                exception.toString()
            )
        }

        // 执行插件代码

        context.evaluateScript(script)

        if let exception = context.exception {
            throw PluginError.javascriptExecution(
                exception.toString()
            )
        }

        // 执行 activate

        let activateScript = """
        (function() {
            if (
                module &&
                module.exports &&
                typeof module.exports.activate === "function"
            ) {
                module.exports.activate(coda);
                return true;
            }

            return false;
        })();
        """

        let result = context.evaluateScript(activateScript)

        if let exception = context.exception {
            throw PluginError.javascriptExecution(
                exception.toString()
            )
        }

        guard result?.toBool() == true else {
            log("插件没有提供 activate 入口")
            return
        }

        log("JavaScript 插件入口执行完成")
    }

    // MARK: 多语言字段解析

    private static func localizedValue(
        _ value: Any?
    ) -> String? {

        if let string = value as? String {
            return string
        }

        if let dictionary = value as? [String: Any] {
            return dictionary["zh-Hans"] as? String
                ?? dictionary["zh"] as? String
                ?? dictionary["en"] as? String
                ?? dictionary.values.first as? String
        }

        return nil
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

        jsContext = nil
        manifest = nil
        pluginDirectory = nil
        registeredSources.removeAll()

        log("插件已卸载")
    }

    var isLoaded: Bool {
        jsContext != nil && manifest != nil
    }

    // MARK: 日志

    private func log(_ message: String) {
        onLog?(message)
        print("[VYORA Coda] \(message)")
    }
}

// MARK: - 插件错误

enum PluginError: LocalizedError {

    case manifestNotFound
    case invalidManifest
    case invalidMainPath
    case mainScriptNotFound
    case javascriptUnavailable
    case javascriptExecution(String)

    var errorDescription: String? {

        switch self {

        case .manifestNotFound:
            return "找不到 plugin.json"

        case .invalidManifest:
            return "插件清单格式不正确"

        case .invalidMainPath:
            return "插件入口路径不合法"

        case .mainScriptNotFound:
            return "找不到插件入口脚本"

        case .javascriptUnavailable:
            return "无法创建 JavaScriptCore 环境"

        case .javascriptExecution(let message):
            return "插件执行失败：\(message)"
        }
    }
}
