
// 导入外部音乐：兼容 iPhone 文件 App 和云端文件
func importAudio(_ url: URL) throws {
    let hasAccess = url.startAccessingSecurityScopedResource()
    defer {
        if hasAccess {
            url.stopAccessingSecurityScopedResource()
        }
    }

    let fileManager = FileManager.default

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

    let ext = url.pathExtension.isEmpty
        ? "m4a"
        : url.pathExtension

    let destination = importDirectory.appendingPathComponent(
        UUID().uuidString + "." + ext
    )

    let coordinator = NSFileCoordinator(filePresenter: nil)

    var coordinationError: NSError?
    var copyError: Error?

    coordinator.coordinate(
        readingItemAt: url,
        options: [],
        error: &coordinationError
    ) { coordinatedURL in
        do {
            try fileManager.copyItem(
                at: coordinatedURL,
                to: destination
            )
        } catch {
            copyError = error
        }
    }

    if let coordinationError {
        throw coordinationError
    }

    if let copyError {
        throw copyError
    }

    guard fileManager.fileExists(atPath: destination.path) else {
        throw NSError(
            domain: "AveePlayer",
            code: 1003,
            userInfo: [
                NSLocalizedDescriptionKey: "音乐文件复制失败"
            ]
        )
    }

    try load(destination)
}
