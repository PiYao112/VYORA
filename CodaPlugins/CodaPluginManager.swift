import Foundation
import Combine

// MARK: - 插件状态

enum CodaPluginStatus: String {
    case notInstalled = "未安装"
    case installed = "已安装"
    case loading = "正在加载"
    case running = "运行中"
    case failed = "加载失败"
}

// MARK: - 插件信息

struct CodaPluginInfo: Identifiable {
    let id: String
    let name: String
    let version: String
    var status: CodaPluginStatus
    var errorMessage: String?
    var registeredSources: [CodaRegisteredSource]
}

// MARK: - 插件管理器

@MainActor
final class CodaPluginManager: ObservableObject {

    static let shared = CodaPluginManager()

    @Published private(set) var plugins: [CodaPluginInfo] = []
    @Published private(set) var isBusy = false
    @Published private(set) var lastError: String?

    private var runtimes: [String: CodaPluginRuntime] = [:]

    private let installer = CodaPluginInstaller.shared

    private init() {
        refreshInstalledPlugins()
    }

    // MARK: - 刷新已安装插件

    func refreshInstalledPlugins() {

        let installedURLs = installer.installedPlugins()

        var refreshed: [CodaPluginInfo] = []

        for directory in installedURLs {

            let manifestURL = directory.appendingPathComponent("plugin.json")

            guard let data = try? Data(contentsOf: manifestURL),
                  let manifest = try? JSONDecoder().decode(
                    CodaPluginManifest.self,
                    from: data
                  ) else {
                continue
            }

            let oldInfo = plugins.first { $0.id == manifest.id }

            refreshed.append(
                CodaPluginInfo(
                    id: manifest.id,
                    name: manifest.name,
                    version: manifest.version,
                    status: oldInfo?.status ?? .installed,
                    errorMessage: oldInfo?.errorMessage,
                    registeredSources: oldInfo?.registeredSources ?? []
                )
            )
        }

        plugins = refreshed
    }

    // MARK: - 安装插件

    func installPlugin(
        from packageURL: URL,
        expectedSHA256: String? = nil
    ) async throws {

        isBusy = true
        lastError = nil

        defer {
            isBusy = false
        }

        do {
            let result = try installer.install(
                packageURL: packageURL,
                expectedSHA256: expectedSHA256
            )

            runtimes.removeValue(forKey: result.manifest.id)

            let info = CodaPluginInfo(
                id: result.manifest.id,
                name: result.manifest.name,
                version: result.manifest.version,
                status: .installed,
                errorMessage: nil,
                registeredSources: []
            )

            updatePlugin(info)

        } catch {
            lastError = error.localizedDescription
            throw error
        }
    }

    // MARK: - 加载插件

    func loadPlugin(id: String) throws {

        guard let infoIndex = plugins.firstIndex(where: { $0.id == id }) else {
            throw CodaPluginManagerError.pluginNotFound
        }

        plugins[infoIndex].status = .loading
        plugins[infoIndex].errorMessage = nil

        let directory = pluginDirectory(for: id)

        guard FileManager.default.fileExists(atPath: directory.path) else {
            plugins[infoIndex].status = .failed
            throw CodaPluginManagerError.pluginDirectoryNotFound
        }

        let runtime = CodaPluginRuntime()

        runtime.onLog = { message in
            print("[VYORA Plugin] \(message)")
        }

        do {
            try runtime.loadPlugin(from: directory)

            runtimes[id] = runtime

            plugins[infoIndex].status = .running
            plugins[infoIndex].registeredSources = runtime.registeredSources

            // 插件启动后，在后台恢复此前保存的网页登录凭证。
            Task { @MainActor [weak runtime] in
                await runtime?.restoreSavedSessionIfNeeded()
            }

        } catch {

            plugins[infoIndex].status = .failed
            plugins[infoIndex].errorMessage = error.localizedDescription

            throw error
        }
    }

    // MARK: - 加载全部已安装插件

    func loadAllPlugins() {

        for plugin in plugins {
            do {
                try loadPlugin(id: plugin.id)
            } catch {
                print("[VYORA Plugin] 加载失败：\(plugin.name)")
            }
        }
    }

    // MARK: - 卸载插件

    func unloadPlugin(id: String) {

        runtimes[id]?.unloadPlugin()
        runtimes.removeValue(forKey: id)

        if let index = plugins.firstIndex(where: { $0.id == id }) {
            plugins[index].status = .installed
            plugins[index].registeredSources = []
            plugins[index].errorMessage = nil
        }
    }

    // MARK: - 删除插件

    func removePlugin(id: String) throws {

        unloadPlugin(id: id)

        try installer.removePlugin(id: id)

        plugins.removeAll { $0.id == id }
    }

    // MARK: - 查询插件

    func plugin(id: String) -> CodaPluginInfo? {
        plugins.first { $0.id == id }
    }

    func isPluginRunning(id: String) -> Bool {
        runtimes[id]?.isLoaded == true
    }

    // MARK: - 获取插件音乐源

    func registeredSources(for pluginID: String) -> [CodaRegisteredSource] {
        runtimes[pluginID]?.registeredSources ?? []
    }

    // MARK: - 调用插件能力

    func callSourceMethod(
        pluginID: String,
        sourceID: String? = nil,
        capability: String,
        method: String,
        arguments: [Any] = []
    ) async throws -> Any {
        guard let runtime = runtimes[pluginID], runtime.isLoaded else {
            throw CodaPluginManagerError.pluginNotRunning
        }
        let resolvedSourceID = sourceID
            ?? runtime.registeredSources.first?.id
            ?? pluginID
        return try await runtime.callSourceMethod(
            sourceID: resolvedSourceID,
            capability: capability,
            method: method,
            arguments: arguments
        )
    }

    // MARK: - 音乐源网页登录

    func login(pluginID: String, sourceID: String? = nil) async throws -> String {
        guard let runtime = runtimes[pluginID], runtime.isLoaded else {
            throw CodaPluginManagerError.pluginNotRunning
        }
        let resolvedSourceID = sourceID
            ?? runtime.registeredSources.first?.id
            ?? pluginID
        let result = try await runtime.callSourceMethod(
            sourceID: resolvedSourceID,
            capability: "auth@1",
            method: "webLogin",
            arguments: []
        )
        guard let dictionary = result as? [String: Any],
              let credentials = dictionary["credentials"] as? [String: Any] else {
            throw CodaPluginManagerError.invalidLoginResponse
        }
        runtime.saveSessionCredentials(credentials)
        _ = try await runtime.callSourceMethod(
            sourceID: resolvedSourceID,
            capability: "auth@1",
            method: "restoreSession",
            arguments: [credentials]
        )
        return dictionary["nickname"] as? String ?? "登录成功"
    }

    func isAllowedResourceURL(pluginID: String, url: String) -> Bool {
        runtimes[pluginID]?.isAllowedResourceURL(url) == true
    }

    // MARK: - 内部方法

    private func pluginDirectory(for id: String) -> URL {

        let documents = FileManager.default.urls(
            for: .documentDirectory,
            in: .userDomainMask
        )[0]

        return documents
            .appendingPathComponent("VYORA/Plugins", isDirectory: true)
            .appendingPathComponent(id, isDirectory: true)
    }

    private func updatePlugin(_ info: CodaPluginInfo) {

        if let index = plugins.firstIndex(where: { $0.id == info.id }) {
            plugins[index] = info
        } else {
            plugins.append(info)
        }
    }
}

// MARK: - 管理器错误

enum CodaPluginManagerError: LocalizedError {

    case pluginNotFound
    case pluginDirectoryNotFound
    case pluginNotRunning
    case invalidLoginResponse

    var errorDescription: String? {

        switch self {

        case .pluginNotFound:
            return "找不到指定插件"

        case .pluginDirectoryNotFound:
            return "插件安装目录不存在"
        case .pluginNotRunning:
            return "音乐源尚未运行，请先启动后重试"
        case .invalidLoginResponse:
            return "音乐源没有返回有效的登录凭证"
        }
    }
}
