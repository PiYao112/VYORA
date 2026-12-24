import Foundation
import CryptoKit
import ZIPFoundation

// MARK: - 插件安装结果

struct CodaPluginInstallation {
    let manifest: CodaPluginManifest
    let directoryURL: URL
}

// MARK: - 插件安装器

final class CodaPluginInstaller {

    static let shared = CodaPluginInstaller()

    private let fileManager = FileManager.default

    private init() {}

    // MARK: 插件安装目录

    private var pluginsDirectory: URL {
        let documents = fileManager.urls(
            for: .documentDirectory,
            in: .userDomainMask
        )[0]

        return documents.appendingPathComponent(
            "VYORA/Plugins",
            isDirectory: true
        )
    }

    // MARK: 安装 .codaplugin

    func install(
        packageURL: URL,
        expectedSHA256: String? = nil
    ) throws -> CodaPluginInstallation {

        let hasAccess = packageURL.startAccessingSecurityScopedResource()
        defer {
            if hasAccess {
                packageURL.stopAccessingSecurityScopedResource()
            }
        }

        guard fileManager.fileExists(atPath: packageURL.path) else {
            throw InstallerError.packageNotFound
        }

        // 可选：校验插件包 SHA-256
        if let expectedSHA256,
           !expectedSHA256.isEmpty {

            let actual = try Self.sha256(of: packageURL)

            guard actual.lowercased() == expectedSHA256.lowercased() else {
                throw InstallerError.checksumMismatch
            }
        }

        try fileManager.createDirectory(
            at: pluginsDirectory,
            withIntermediateDirectories: true
        )

        let stagingURL = pluginsDirectory.appendingPathComponent(
            "Installing-\(UUID().uuidString)",
            isDirectory: true
        )

        try fileManager.createDirectory(
            at: stagingURL,
            withIntermediateDirectories: true
        )

        defer {
            try? fileManager.removeItem(at: stagingURL)
        }

        // 解压 ZIP 插件包
        try extractArchive(
            packageURL: packageURL,
            to: stagingURL
        )

        // 查找 plugin.json
        guard let pluginRoot = findPluginRoot(in: stagingURL) else {
            throw InstallerError.manifestNotFound
        }

        let manifestURL = pluginRoot.appendingPathComponent("plugin.json")
        let data = try Data(contentsOf: manifestURL)

        let manifest = try JSONDecoder().decode(
            CodaPluginManifest.self,
            from: data
        )

        guard !manifest.id.isEmpty,
              !manifest.displayName.isEmpty,
              !manifest.version.isEmpty,
              !manifest.main.isEmpty else {
            throw InstallerError.invalidManifest
        }

        // 检查入口文件路径
        let mainURL = pluginRoot
            .appendingPathComponent(manifest.main)
            .standardizedFileURL

        let rootPath = pluginRoot.standardizedFileURL.path

        guard mainURL.path.hasPrefix(rootPath + "/") else {
            throw InstallerError.invalidMainPath
        }

        guard fileManager.fileExists(atPath: mainURL.path) else {
            throw InstallerError.mainScriptNotFound
        }

        // 检查插件 ID，防止路径注入
        guard isSafePluginID(manifest.id) else {
            throw InstallerError.invalidPluginID
        }

        let destinationURL = pluginsDirectory.appendingPathComponent(
            manifest.id,
            isDirectory: true
        )

        let finalStagingURL = pluginsDirectory.appendingPathComponent(
            "Ready-\(UUID().uuidString)",
            isDirectory: true
        )

        // 将插件目录复制到正式安装位置之前先准备好临时目录
        try fileManager.copyItem(
            at: pluginRoot,
            to: finalStagingURL
        )

        // 替换旧版本
        if fileManager.fileExists(atPath: destinationURL.path) {
            try fileManager.removeItem(at: destinationURL)
        }

        do {
            try fileManager.moveItem(
                at: finalStagingURL,
                to: destinationURL
            )
        } catch {
            try? fileManager.removeItem(at: finalStagingURL)
            throw error
        }

        return CodaPluginInstallation(
            manifest: manifest,
            directoryURL: destinationURL
        )
    }

    // MARK: ZIP 解压

    private func extractArchive(
        packageURL: URL,
        to destinationURL: URL
    ) throws {

        guard let archive = Archive(
            url: packageURL,
            accessMode: .read
        ) else {
            throw InstallerError.invalidArchive
        }

        let rootPath = destinationURL.standardizedFileURL.path

        for entry in archive {

            let relativePath = entry.path

            // 禁止绝对路径和目录穿越
            guard !relativePath.hasPrefix("/"),
                  !relativePath.contains("\\") else {
                throw InstallerError.invalidArchivePath
            }

            let components = relativePath
                .split(separator: "/", omittingEmptySubsequences: true)

            guard !components.contains(".."),
                  !components.contains(".") else {
                throw InstallerError.invalidArchivePath
            }

            // 不允许 ZIP 符号链接
            if entry.type == .symlink {
                throw InstallerError.symbolicLinkNotAllowed
            }

            let outputURL = destinationURL
                .appendingPathComponent(relativePath)
                .standardizedFileURL

            guard outputURL.path.hasPrefix(rootPath + "/") else {
                throw InstallerError.invalidArchivePath
            }

            switch entry.type {

            case .directory:
                try fileManager.createDirectory(
                    at: outputURL,
                    withIntermediateDirectories: true
                )

            case .file:
                let parentURL = outputURL.deletingLastPathComponent()

                try fileManager.createDirectory(
                    at: parentURL,
                    withIntermediateDirectories: true
                )

                _ = try archive.extract(
                    entry,
                    to: outputURL
                )

            case .symlink:
                throw InstallerError.symbolicLinkNotAllowed

            @unknown default:
                throw InstallerError.invalidArchive
            }
        }
    }

    // MARK: 查找插件根目录

    private func findPluginRoot(in directory: URL) -> URL? {

        let directManifest = directory.appendingPathComponent("plugin.json")

        if fileManager.fileExists(atPath: directManifest.path) {
            return directory
        }

        guard let enumerator = fileManager.enumerator(
            at: directory,
            includingPropertiesForKeys: [.isDirectoryKey],
            options: [.skipsHiddenFiles]
        ) else {
            return nil
        }

        while let url = enumerator.nextObject() as? URL {

            if url.lastPathComponent == "plugin.json" {
                return url.deletingLastPathComponent()
            }
        }

        return nil
    }

    // MARK: 插件 ID 安全检查

    private func isSafePluginID(_ id: String) -> Bool {

        guard !id.isEmpty,
              id.count <= 128 else {
            return false
        }

        let allowed = CharacterSet(
            charactersIn:
                "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789._-"
        )

        return id.unicodeScalars.allSatisfy {
            allowed.contains($0)
        }
    }

    // MARK: SHA-256

    static func sha256(of fileURL: URL) throws -> String {

        let data = try Data(contentsOf: fileURL)
        let digest = SHA256.hash(data: data)

        return digest
            .map { String(format: "%02x", $0) }
            .joined()
    }

    // MARK: 已安装插件

    func installedPlugins() -> [URL] {

        guard let contents = try? fileManager.contentsOfDirectory(
            at: pluginsDirectory,
            includingPropertiesForKeys: [.isDirectoryKey],
            options: [.skipsHiddenFiles]
        ) else {
            return []
        }

        return contents.filter { url in
            let manifest = url.appendingPathComponent("plugin.json")
            return fileManager.fileExists(atPath: manifest.path)
        }
    }

    // MARK: 删除插件

    func removePlugin(id: String) throws {

        guard isSafePluginID(id) else {
            throw InstallerError.invalidPluginID
        }

        let pluginURL = pluginsDirectory.appendingPathComponent(
            id,
            isDirectory: true
        )

        guard fileManager.fileExists(atPath: pluginURL.path) else {
            throw InstallerError.pluginNotFound
        }

        try fileManager.removeItem(at: pluginURL)
    }
}

// MARK: - 安装错误

enum InstallerError: LocalizedError {

    case packageNotFound
    case invalidArchive
    case invalidArchivePath
    case symbolicLinkNotAllowed
    case checksumMismatch
    case manifestNotFound
    case invalidManifest
    case invalidMainPath
    case mainScriptNotFound
    case invalidPluginID
    case pluginNotFound

    var errorDescription: String? {

        switch self {

        case .packageNotFound:
            return "找不到插件文件"

        case .invalidArchive:
            return "插件压缩包无法读取"

        case .invalidArchivePath:
            return "插件压缩包包含不安全的文件路径"

        case .symbolicLinkNotAllowed:
            return "插件压缩包包含不允许的符号链接"

        case .checksumMismatch:
            return "插件 SHA-256 校验失败"

        case .manifestNotFound:
            return "插件中找不到 plugin.json"

        case .invalidManifest:
            return "插件清单内容不正确"

        case .invalidMainPath:
            return "插件入口路径不安全"

        case .mainScriptNotFound:
            return "找不到插件入口脚本"

        case .invalidPluginID:
            return "插件 ID 不合法"

        case .pluginNotFound:
            return "找不到要删除的插件"
        }
    }
}
