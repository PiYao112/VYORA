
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

@MainActor
final class MusicSourceManager: ObservableObject {

    @Published private(set) var sources: [MusicSource] = []

    private let storageKey = "VYORA_MUSIC_SOURCES"

    // 默认音乐源
    private let defaultSourceName = "Coda 音乐插件源"

    private let defaultSourceURL =
        "https://raw.githubusercontent.com/meizijiu-18/coda-plugins/main/index.json"

    init() {
        loadSources()
        addDefaultSourceIfNeeded()
    }

    // 自动添加默认音乐源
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

    // 添加音乐源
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

    // 删除音乐源
    func deleteSource(id: UUID) {
        sources.removeAll { $0.id == id }
        saveSources()
    }

    // 启用或停用音乐源
    func toggleSource(id: UUID) {
        guard let index = sources.firstIndex(where: {
            $0.id == id
        }) else {
            return
        }

        sources[index].isEnabled.toggle()
        saveSources()
    }

    // 测试音乐源连接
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

    // 获取已启用的音乐源
    var enabledSources: [MusicSource] {
        sources.filter { $0.isEnabled }
    }

    private func updateStatus(id: UUID, text: String) {
        guard let index = sources.firstIndex(where: {
            $0.id == id
        }) else {
            return
        }

        sources[index].statusText = text
        saveSources()
    }

    // 保存
    private func saveSources() {
        do {
            let data = try JSONEncoder().encode(sources)
            UserDefaults.standard.set(data, forKey: storageKey)
        } catch {
            print("VYORA 音乐源保存失败：\(error)")
        }
    }

    // 读取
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
}
