# LukMusic iPhone 自用版

LukMusic 的 iPhone 入口为 `lib/main_ios.dart`，最低系统为 iOS 17.0，构建架构为 arm64。沿用现有音乐目录、音源管理、播放队列和本地音乐界面；使用 iOS 音频会话与锁屏控制，系统“文件”中导入的音乐及歌词复制到应用文档目录。

目前按个人签名安装路线交付。模拟器验收与 arm64 编译通过后，工作流才生成无签名 IPA。IPA 需要本人使用 Apple 账户重新签名才能安装；构建成功不代表真机播放和锁屏场景已经通过。

## 构建与安装

1. 独立开发分支 `codex/ios-personal` 的相关源码更新会自动触发“LukMusic iPhone 构建与验收”。工作流合入默认分支后，也可在 GitHub Actions 手动选择分支运行；仅修改 iOS 说明文档不会自动打包。
2. 下载 `LukMusic-iPhone-unsigned` 产物，核对 `SHA256SUMS` 和 `LukMusic-iPhone-build.json`。版本来自仓库根目录的 `lukmusic-version.json`；`LukMusic-iPhone-network.json` 记录本次全部音源的实际联网结果。
3. 按 [AltStore Classic Windows 官方指南](https://faq.altstore.io/altstore-classic/how-to-install-altstore-windows) 准备 AltServer、Apple 官方要求的组件，连接并信任自己的 iPhone，再安装 AltStore Classic。
4. 在手机上按提示启用开发者模式，通过 AltStore 导入 IPA，使用本人的 Apple 账户签名。账户和验证码仅由本人在安装工具中输入，不提交到源码或 GitHub。
5. 免费个人签名通常七天到期，需要在有效期内通过 AltStore 和 AltServer 刷新。续签现有应用无需重新编译源码。采用同一安装工具与 Apple 账户覆盖更新，以保留应用数据。

修改应用代码或打包资源后，需要为需要更新的平台重新构建；只改说明文档无需打包。正常使用中下载歌曲、导入音源和调整设置，也无需重新构建。

本地构建需要 macOS、Xcode 和 Flutter 3.47.5。仓库锁定依赖不升级。iOS 模拟器验收使用 Intel macOS 15 与 Xcode 26.2，因为当前扫码依赖的 ML Kit CocoaPods 排除了 arm64 模拟器架构。最终 iPhone arm64 产品在 `xcode-27` Apple Silicon runner、Xcode 27.2 与 iOS SDK 27.2 上编译，并复核同一提交的模拟器验收报告。这样 WidgetKit 可使用 iOS 27 新 API，模拟器验收仍覆盖现有场景。

```sh
flutter pub get --enforce-lockfile
flutter test --no-pub --dart-define-from-file=ios/lukmusic-defines.json ios/acceptance/ios_audio_gate.dart ios/acceptance/ios_wiring_test.dart ios/acceptance/ios_effects_test.dart ios/acceptance/ios_ui_test.dart ios/acceptance/ios_source_diagnostics_test.dart
flutter build ios --release --no-codesign --no-pub --target lib/main_ios.dart --dart-define-from-file=ios/lukmusic-defines.json --build-name <版本> --build-number <构建号>
```

上面的编译命令仅生成应用目录。完整 IPA 交付必须执行工作流中的原生沙箱与 PCM 门、Dart 音源运行时门、正式入口启动与设置门，以及全部目录联网报告；`scripts/package_ios.py` 检查本次验收状态、应用身份、版本、后台音频声明和架构后才整理安装包。iOS 界面、逐字歌词和封面优化开关集中在 `ios/lukmusic-defines.json`，验收与交付采用同一配置。

联网报告区分 `passed`、`degraded` 和 `incomplete`：全部可准备源成功才记为 `passed`；完整检查后部分上游不可用记为 `degraded`，交付记录保留每项结果；目录没有完整执行则为 `incomplete`，停止打包。仅提供元数据的条目不计入准备成功。模拟器网络结果不能代替手机网络环境下的实际结果。

## 验收范围

`ios/acceptance` 与 `ios/RunnerTests` 是正式工程验收源码，长期保留；它们不属于临时测试产物。

| 验收入口 | 场景 |
| --- | --- |
| `ios_audio_gate.dart` | 媒体信息更新、队列与锁屏命令、播放状态和错误、后端重新绑定 |
| `ios_wiring_test.dart` | 原构造器兼容、新音频注入、取消、本地文件导入与歌词重名配对 |
| `ios_effects_test.dart` | iOS 不支持音效的提示与禁用、禁用后无设置写入、Android 系统音效入口保持可用 |
| `ios_ui_test.dart` | 字体和背景选择、预览、持久化与取消，窄屏大字号、播放快捷栏，以及源重试和编辑草稿保护 |
| `ios_source_diagnostics_test.dart` | 下载与初始化阶段、DNS/TLS/HTTP 分类、摘要与大小校验、取消及诊断不包含敏感数据 |
| `RunnerTests/LxSandboxTests.swift` | 真实 WebKit 的变量和 Promise、执行顺序、数量与大小上限、关闭、超时和重建、网络与导航限制 |
| `RunnerTests/LukMusicPcmTapTests.swift` | 本地和 HTTP 的 WAV/MP3/AAC/FLAC、44.1/48 kHz 共 16 项真实解码，以及暂停、seek、切歌和播放器重建 |
| `runtime_host.dart` | 实际音源运行时及内置加密/压缩资源、固定解析结果、乱序响应、脚本错误、超时、取消和恢复 |
| `app_host.dart` | 调用正式启动入口，真实导航首页、搜索、设置外观、音源维护目录和返回，检查能力接线与退出编辑 |
| `network_host.dart` | 完整报告目录 20 项，逐项准备其中允许准备的 16 项；失败不截断后续项目 |

工作流记录实际使用的模拟器型号与系统，不将用户期望的机型列表当作已测设备。iPhone 15、16、17、18 系列需要根据实际设备及系统记录兼容结果。

首次在真机安装后，还需要验证：冷启动和重启后数据保留；音源导入、实际有声和拖动；断网失败及恢复；至少五分钟锁屏播放并自动切换到尚未解析的新歌；锁屏控制、耳机断开和音频中断；文件导入后重启仍可读取。只有这些场景实际通过后，才确认该设备上的自用体验可用。

## 能力边界

- iOS 使用 just_audio、audio_service 和 audio_session 处理播放与音频中断。Android、Windows 的入口、签名及用户数据身份保持兼容。
- iOS 提供移动版播放快捷栏、字体导入和背景设置；音源管理展示准备进度、失败原因、重试与待生效状态。字体列表包含实际随包字体及用户导入字体。
- 系统音效面板、EQ、空间音效、SRS、脉冲、VPF 和跨应用悬浮歌词当前不受 iOS 适配支持，相关界面按能力显示不可用；不把普通音量调整视为这些效果已经生效。
- 文件导入会报告不支持的扩展名、空文件或不可读取的文件。损坏音频容器是否能解码以播放器返回为准，导入成功不等于音频解码成功。
- 音源脚本在独立 WKWebView 会话中运行，网络由既有 Dart 运行时代理。沙箱有会话、队列、代码与输出大小限制及执行超时；WebKit 进程的硬内存限额和后台长时间解析能力不能由这些限制保证，必须结合真机场景验证。

参考：[Flutter iOS 发布](https://docs.flutter.dev/deployment/ios)、[Apple 会员能力比较](https://developer.apple.com/support/compare-memberships/)。
