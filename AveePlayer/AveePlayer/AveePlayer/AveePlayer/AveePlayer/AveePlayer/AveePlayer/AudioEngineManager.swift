
func importAudio(_ url: URL) async throws {

    let fileManager = FileManager.default

    let hasAccess = url.startAccessingSecurityScopedResource()

    defer {
        if hasAccess {
            url.stopAccessingSecurityScopedResource()
        }
    }

    guard fileManager.fileExists(atPath: url.path) else {
        throw importError(1001, "找不到所选择的音乐文件。")
    }

    let documents = fileManager.urls(
        for: .documentDirectory,
        in: .userDomainMask
    )[0]

    let importDirectory = documents.appendingPathComponent(
        "ImportedAudio",
        isDirectory: true
    )

    try fileManager.createDirectory(
        at: importDirectory,
        withIntermediateDirectories: true
    )

    let fileExtension = url.pathExtension.isEmpty
        ? "m4a"
        : url.pathExtension

    let destination = importDirectory.appendingPathComponent(
        UUID().uuidString + "." + fileExtension
    )

    do {
        // 在后台复制文件，避免阻塞界面
        try await Task.detached(priority: .userInitiated) {
            let backgroundFileManager = FileManager.default

            try backgroundFileManager.copyItem(
                at: url,
                to: destination
            )
        }.value

        // 复制完成后回到主线程加载
        try load(destination)

        title = url.deletingPathExtension().lastPathComponent

    } catch {
        try? fileManager.removeItem(at: destination)

        throw importError(
            1003,
            "音乐导入失败：\(error.localizedDescription)"
        )
    }
}
