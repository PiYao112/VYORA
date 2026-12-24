import Foundation
import Combine

struct MusicSource: Identifiable, Codable, Equatable {
    var id: UUID
    var name: String
    var url: String
    var isEnabled: Bool
    var statusText: String

    init(
        name: String,
        url: String,
        isEnabled: Bool = true,
        statusText: String = "尚未测试"
    ) {
        self.id = UUID()
        self.name = name
        self.url = url
        self.isEnabled = isEnabled
        self.statusText = statusText
    }
}

// MARK: - Coda 插件模型

struct CodaPlugin: Identifiable, Decodable, Hashable {
    let id: String
    let name: String
    let version: String
    let description: String?
    let author: String?
    let url: String?
    let sha256: String?
}

struct CodaPluginIndex: Decodable {
    let name: String?
    let plugins: [CodaPlugin]
}

// MARK: - Music Source Manager

@MainActor
final class MusicSourceManager: ObservableObject {

    @Published private(set) var sources: [MusicSource] = []

    @Published private(set) var catalogPlugins: [CodaPlugin] = []
    @Published private(set) var catalogSourceName = ""
    @Published private(set) var catalogStatus = ""
    @Published private(set) var isLoadingCatalog = false

    private let storageKey = "VYORA_MUSIC_SOURCES"

    private let defaultSourceName = "Coda 音乐插件源"

    private let defaultSourceURL =
        "https://raw.githubusercontent.com/meizijiu-18/coda-plugins/main/index.json"

    init() {
        loadSources()
        addDefaultSourceIfNeeded()
    }

    // MARK: - 默认音乐源

    private func addDefaultSourceIfNeeded() {
        let exists = sources.contains {
            $0.url.trimmingCharacters(in: .whitespacesAndNewlines)
                .lowercased() == defaultSourceURL.lowercased()
        }

        guard !exists else { return }

        let source = MusicSource(
            name: defaultSourceName,
            url: defaultSourceURL,
            isEnabled: true,
            statusText: "已添加，尚未测试"
        )

        sources.insert(source, at: 0)
        saveSources()
    }

    // MARK: - 添加音乐源

    func addSource(name: String, url: String) throws {
        let cleanName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanURL = url.trimmingCharacters(in: .whitespacesAndNewlines)

        guard !cleanName.isEmpty else {
            throw SourceError.emptyName
        }

        guard
            let parsedURL = URL(string: cleanURL),
            let scheme = parsedURL.scheme?.lowercased(),
            ["http", "https"].contains(scheme),
            parsedURL.host != nil
        else {
            throw SourceError.invalidURL
        }

        guard !sources.contains(where: {
            $0.url.lowercased() == cleanURL.lowercased()
        }) else {
            throw SourceError.duplicateURL
        }

        sources.append(
            MusicSource(name: cleanName, url: cleanURL)
        )

        saveSources()
    }

    // MARK: - 删除音乐源

    func deleteSource(id: UUID) {
        sources.removeAll { $0.id == id }
        saveSources()
    }

    // MARK: - 启用或停用

    func toggleSource(id: UUID) {
        guard let index = sources.firstIndex(where: {
            $0.id == id
        }) else {
            return
        }

        sources[index].isEnabled.toggle()
        saveSources()
    }

    // MARK: - 测试连接

    func testSource(id: UUID) async {
        guard let index = sources.firstIndex(where: {
            $0.id == id
        }) else {
            return
        }

        guard let url = URL(string: sources[index].url) else {
            updateStatus(id: id, text: "网址无效")
            return
        }

        sources[index].statusText = "正在测试..."
        saveSources()

        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.timeoutInterval = 12

        do {
            let (_, response) = try await URLSession.shared.data(
                for: request
            )

            guard let httpResponse = response as? HTTPURLResponse else {
                updateStatus(id: id, text: "无法识别服务器响应")
                return
            }

            if (200...299).contains(httpResponse.statusCode) {
                updateStatus(id: id, text: "连接成功")
            } else {
                updateStatus(
                    id: id,
                    text: "服务器返回：\(httpResponse.statusCode)"
                )
            }

        } catch {
            updateStatus(
                id: id,
                text: "连接失败：\(error.localizedDescription)"
            )
        }
    }

    // MARK: - 读取 Coda 插件目录

    func loadPluginCatalog(sourceID: UUID) async {

        guard let source = sources.first(where: {
            $0.id == sourceID
        }) else {
            catalogStatus = "找不到音乐源"
            return
        }

        guard source.isEnabled else {
            catalogStatus = "请先启用这个音乐源"
            return
        }

        guard let url = URL(string: source.url) else {
            catalogStatus = "音乐源网址无效"
            return
        }

        isLoadingCatalog = true
        catalogStatus = "正在读取插件目录..."

        defer {
            isLoadingCatalog = false
        }

        do {
            var request = URLRequest(url: url)
            request.httpMethod = "GET"
            request.timeoutInterval = 25
            request.setValue(
                "application/json",
                forHTTPHeaderField: "Accept"
            )

            let (data, response) = try await URLSession.shared.data(
                for: request
            )

            guard let httpResponse = response as? HTTPURLResponse else {
                throw CatalogError.invalidResponse
            }

            guard (200...299).contains(httpResponse.statusCode) else {
                throw CatalogError.serverError(httpResponse.statusCode)
            }

            let index = try JSONDecoder().decode(
                CodaPluginIndex.self,
                from: data
            )

            catalogPlugins = index.plugins
            catalogSourceName = index.name ?? source.name

            catalogStatus = "读取成功，共发现 \(index.plugins.count) 个插件"

            updateStatus(
                id: sourceID,
                text: "目录读取成功"
            )

        } catch let error as CatalogError {
            catalogStatus = error.localizedDescription
            catalogPlugins = []

        } catch {
            catalogPlugins = []
            catalogStatus = "读取失败：\(error.localizedDescription)"
        }
    }

    // MARK: - 已启用的音乐源

    var enabledSources: [MusicSource] {
        sources.filter { $0.isEnabled }
    }

    // MARK: - 状态更新

    private func updateStatus(id: UUID, text: String) {
        guard let index = sources.firstIndex(where: {
            $0.id == id
        }) else {
            return
        }

        sources[index].statusText = text
        saveSources()
    }

    // MARK: - 保存

    private func saveSources() {
        do {
            let data = try JSONEncoder().encode(sources)
            UserDefaults.standard.set(data, forKey: storageKey)
        } catch {
            print("VYORA 音乐源保存失败：\(error)")
        }
    }

    // MARK: - 读取

    private func loadSources() {
        guard
            let data = UserDefaults.standard.data(forKey: storageKey),
            let savedSources = try? JSONDecoder().decode(
                [MusicSource].self,
                from: data
            )
        else {
            return
        }

        sources = savedSources
    }

    // MARK: - 错误

    enum SourceError: LocalizedError {
        case emptyName
        case invalidURL
        case duplicateURL

        var errorDescription: String? {
            switch self {
            case .emptyName:
                return "请输入音乐源名称"
            case .invalidURL:
                return "请输入有效的 HTTP 或 HTTPS 网址"
            case .duplicateURL:
                return "这个音乐源已经添加过了"
            }
        }
    }

    enum CatalogError: LocalizedError {
        case invalidResponse
        case serverError(Int)

        var errorDescription: String? {
            switch self {
            case .invalidResponse:
                return "服务器响应无效"
            case .serverError(let code):
                return "服务器返回错误：\(code)"
            }
        }
    }
}
