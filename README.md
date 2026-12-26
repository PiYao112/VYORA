# Avee Player iOS — Starter Project

这个就是是根据用户提供的 Avee Player Android APK（1.2.227）进行功能分析后，独立编写的 iOS 原生重实现起步工程。它不包含、也不复制 Android APK 的源代码或受版权保护的素材。

## 当前 APK 静态检查发现

- APK 是 ZIP 格式 Android 安装包，包含 1,883 个归档条目。
- 包含 `classes.dex` 与 `classes2.dex` 两个 DEX 文件。
- DEX 字符串/类型信息显示应用使用 `com/daaw/avee` 代码命名空间。
- 检测到 `VisualizerViewCore`、`GLSurfaceView`、`GLES20`、`fftSize`、`Spectrum`、`Waveform`、`Beat` 等可视化相关标识。
- 检测到 Android `Equalizer` 音效接口。
- 检测到 ExoPlayer / MediaCodec 相关播放组件标识。
- APK 内有 9 个字体文件，以及 `assets/style.css` 和 jQuery 资源。
- APK 含 `arm64-v8a` 原生库。
- 以上是 APK 静态结构检查，不等于完整反编译，也不能证明每个功能在此 APK 版本中都可用。

## 当前 iOS 起步版已实现

- SwiftUI 深色播放器界面
- 从 iOS「文件」App 导入音频文件
- AVAudioEngine / AVAudioPlayerNode 播放管线
- 5 段 AVAudioUnitEQ 均衡器
- 基于输出 RMS 的实时音量柱可视化
- 播放、暂停、停止、进度显示和拖动

## 尚未实现

- Avee 原版可视化模板格式解析/编辑器
- 与 Android 完全一致的 OpenGL shader / renderer
- 多轨时间线和关键帧编辑
- 视频导出与编码参数
- 播放列表持久化、媒体库扫描、网络流/电台
- 完整效果器链、预设、插件与全部设置
- 后台播放细节、耳机/车载控制和完整媒体会话
- iOS IPA 签名、构建与实机验证

## 如何打开

1. 将本目录上传到 GitHub 仓库，或下载到 Mac。
2. 使用 Xcode 创建一个 iOS App 项目，Product Name 可设为 `AveePlayer`，Interface 选 SwiftUI，Language 选 Swift。
3. 将 `AveePlayer` 文件夹中的三个 Swift 文件加入 Xcode 项目，并确保 `AveePlayerApp.swift` 是唯一 `@main` 入口。
4. Deployment Target 建议 iOS 16.0 或更高。
5. 在 iPhone 真机运行，允许从「文件」导入音频。

当前交付是源代码起步工程，不是已经签名的 IPA。只有 Mac/Xcode 或兼容的云端 macOS 构建服务才能生成 iOS 安装包。该工程尚未在 Apple Xcode 环境编译验证。

## 下一阶段建议

先在真机验证本地音频播放、均衡器与可视化；之后逐项开发模板系统、渲染引擎与视频导出。若需要兼容原版 Avee 的模板/项目文件，需进一步取得用户合法拥有的示例项目文件，并分析其数据格式。
