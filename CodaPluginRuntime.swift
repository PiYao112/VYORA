
import Foundation
import JavaScriptCore
import CryptoKit

// MARK: - 本地化文本

struct CodaLocalizedText: Decodable {

    private struct DynamicKey: CodingKey {
        var stringValue: String
        var intValue: Int? { nil }

        init?(stringValue: String) {
            self.stringValue = stringValue
        }

        init?(intValue: Int) {
            return nil
        }
    }

    let value: String

    init(from decoder: Decoder) throws {

        if let container = try? decoder.singleValueContainer(),
           let string = try? container.decode(String.self) {
            value = string
            return
        }

        let container = try decoder.container(
            keyedBy: DynamicKey.self
        )

        let preferredKeys = [
            "zh-Hans",
            "zh-CN",
            "zh",
            "en",
            "en-US"
        ]

        for key in preferredKeys {
            if let codingKey = DynamicKey(stringValue: key),
               let text = try? container.decode(
                    String.self,
                    forKey: codingKey
               ),
               !text.isEmpty {
                value = text
                return
            }
        }

        for key in container.allKeys {
            if let text = try? container.decode(
                String.self,
                forKey: key
            ),
            !text.isEmpty {
                value = text
                return
            }
        }

        value = ""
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

    // 兼容 Installer 和 Manager
    var displayName: String {
        name
    }

    enum CodingKeys: String, CodingKey {
        case id
        case name
        case version
        case main
        case permissions
        case hosts
    }

    init(from decoder: Decoder) throws {

        let container = try decoder.container(
            keyedBy: CodingKeys.self
        )

        id = try container.decode(
            String.self,
            forKey: .id
        )

        let localizedName = try container.decode(
            CodaLocalizedText.self,
            forKey: .name
        )

        name = localizedName.value

        version = try container.decode(
            String.self,
            forKey: .version
        )

        main = try container.decode(
            String.self,
            forKey: .main
        )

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

    private(set) var registeredSources: [
        CodaRegisteredSource
    ] = []

    private var jsContext: JSContext?
    private var pluginDirectory: URL?

    var onLog: ((String) -> Void)?

    // MARK: 加载已解压插件

    func loadPlugin(from directory: URL) throws {

        let manifestURL = directory.appendingPathComponent(
            "plugin.json"
        )

        guard FileManager.default.fileExists(
            atPath: manifestURL.path
        ) else {
            throw PluginError.manifestNotFound
        }

        let manifestData = try Data(
            contentsOf: manifestURL
        )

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
        let mainPath = mainURL.path

        guard mainPath.hasPrefix(rootPath + "/") else {
            throw PluginError.invalidMainPath
        }

        guard FileManager.default.fileExists(
            atPath: mainURL.path
        ) else {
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

        log("插件加载完成：\(decodedManifest.displayName)")
    }

    // MARK: 本地化字段处理

    private func localizedValue(_ value: Any?) -> String {

        guard let value = value else {
            return ""
        }

        if let string = value as? String {
            return string
        }

        if let dictionary = value as? [String: Any] {

            let preferredKeys = [
                "zh-Hans",
                "zh-CN",
                "zh",
                "en",
                "en-US"
            ]

            for key in preferredKeys {
                if let text = dictionary[key] as? String,
                   !text.isEmpty {
                    return text
                }
            }

            for item in dictionary.values {
                if let text = item as? String,
                   !text.isEmpty {
                    return text
                }
            }
        }

        return ""
    }

    // MARK: JavaScriptCore

    private func executePlugin(_ script: String) throws {

        guard let context = JSContext() else {
            throw PluginError.javascriptUnavailable
        }

        jsContext = context

        context.exceptionHandler = {
            [weak self] _, exception in

            let message = exception?.toString()
                ?? "未知 JavaScript 错误"

            self?.log("JavaScript 错误：\(message)")
        }

        // 插件注册音乐源的宿主接口

        let registerSource: @convention(block) (JSValue) -> Void = {
            [weak self] value in

            guard let self = self,
                  let dictionary = value.toDictionary()
                    as? [String: Any] else {
                return
            }

            let id = dictionary["id"] as? String
                ?? UUID().uuidString

            let name = self.localizedValue(
                dictionary["name"]
            )

            let description = self.localizedValue(
                dictionary["description"]
            )

            let source = CodaRegisteredSource(
                id: id,
                name: name.isEmpty ? "未命名音乐源" : name,
                description: description
            )

            if !self.registeredSources.contains(
                where: { $0.id == id }
            ) {
                self.registeredSources.append(source)

                self.log("注册音乐源：\(source.name)")
            }
        }

        context.setObject(
            registerSource,
            forKeyedSubscript:
                "__codaRegisterSource" as NSString
        )

        // MARK: 基础 Coda 插件对象

        let bootstrap = """

        var module = {
            exports: {}
        };

        var exports = module.exports;

        var console = {

            log: function(message) {
                // 日志由宿主统一接收
            },

            error: function(message) {
                // 错误由宿主统一接收
            },

            warn: function(message) {
                // 警告由宿主统一接收
            }
        };

        var coda = {

            sources: {

                register: function(source) {

                    if (
                        typeof source !== "object" ||
                        source === null
                    ) {
                        throw new Error(
                            "Invalid music source"
                        );
                    }

                    __codaRegisterSource(source);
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

        // 执行插件脚本

        context.evaluateScript(script)

        if let exception = context.exception {
            throw PluginError.javascriptExecution(
                exception.toString()
            )
        }

        // 执行插件入口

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

        let result = context.evaluateScript(
            activateScript
        )

        if let exception = context.exception {
            throw PluginError.javascriptExecution(
                exception.toString()
            )
        }

        guard result?.toBool() == true else {

            log("提示：插件没有提供 activate 入口")

            return
        }

        log("JavaScript 插件入口执行完成")
    }

    // MARK: SHA-256 文件校验

    static func sha256(of fileURL: URL) throws -> String {

        let data = try Data(contentsOf: fileURL)

        let digest = SHA256.hash(data: data)

        return digest
            .map {
                String(format: "%02x", $0)
            }
            .joined()
    }

    static func verifySHA256(
        fileURL: URL,
        expected: String
    ) throws -> Bool {

        let actual = try sha256(of: fileURL)

        return actual.lowercased()
            == expected.lowercased()
    }

    // MARK: 插件状态

    func unloadPlugin() {

        jsContext = nil
        manifest = nil
        pluginDirectory = nil

        registeredSources.removeAll()

        log("插件已卸载")
    }

    var isLoaded: Bool {

        jsContext != nil &&
        manifest != nil
    }

    // MARK: 日志

    private func log(_ message: String) {

        onLog?(message)

        print("[VYORA Coda] \(message)")
    }
}

// MARK: - 错误类型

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
