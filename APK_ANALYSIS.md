# APK 静态检查记录

对象：`Avee Player_1.2.227.apk`（用户上传）

## 已直接检查到的内容
- 文件是 ZIP 格式 Android APK，大小约 11 MB。
- APK 包含 1,883 个归档条目。
- 包含 `classes.dex`（约 7.2 MB）和 `classes2.dex`（约 5.3 MB）。
- DEX 中出现 `com/daaw/avee/comp/Visualizer/VisualizerViewCore` 等 Avee 命名空间/类名。
- 检测到 `GLSurfaceView`、`GLES20`、`fftSize`、`Spectrum`、`Waveform`、`Beat` 等标识，说明有 OpenGL 与音频可视化相关实现。
- 检测到 Android `android.media.audiofx.Equalizer` 标识。
- 检测到 ExoPlayer、MediaCodec 等媒体播放相关标识。
- APK 中包含 9 个字体文件、jQuery 和 CSS 资源。
- APK 包含 `arm64-v8a` 下的 `libconscrypt_jni.so` 与 `libstub.so`。

## 分析边界
本次是对 APK 容器、资源目录和 DEX 可见字符串/类型标识的静态检查，并非完整反编译或运行时测试。没有据此确认每一个菜单、设置、模板格式或在线功能。要逐项复刻全部功能，还需要运行原 App 的界面录屏、功能操作清单，以及用户合法拥有的示例模板/工程文件。

## 移植策略
不直接复制 APK 中的代码、字体或其他受版权保护资源。iOS 版本以 AVFoundation、AVAudioEngine、AVAudioUnitEQ、Accelerate、Metal/SwiftUI 等苹果框架独立实现同类功能。
