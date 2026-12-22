<p align="center">
  <img src="extension/assets/icon.png" alt="Ezdict for Tinycast" width="96">
</p>

<h1 align="center">Ezdict for Tinycast</h1>

<p align="center">
  <strong>阅读体验优先的 Tinycast 原生 Swift 翻译与词典扩展</strong>
</p>

<p align="center">
  <img alt="macOS" src="https://img.shields.io/badge/macOS-26%2B%20(Apple%20Silicon)-181717">
  <img alt="Swift" src="https://img.shields.io/badge/Swift-6.2%2B-F05138?logo=swift&logoColor=white">
  <img alt="Tinycast" src="https://img.shields.io/badge/Tinycast-Native%20Extension-2563eb">
  <img alt="Dependencies" src="https://img.shields.io/badge/dependencies-zero-0f766e">
  <a href="LICENSE"><img alt="License" src="https://img.shields.io/badge/license-MIT-blue"></a>
</p>

<p align="center">
  <a href="README.md">English</a> | <b>简体中文</b>
</p>

> [!NOTE]
> Tinycast 的原生扩展宿主目前仍在 `main` 分支开发中，官方 SDK 预计于明年 1 月下旬发布。在此之前，本项目直接基于 Tinycast `main` 中的协议文件构建，仅用于 **Tinycast Dev** 本地体验；待官方 SDK 公开后将第一时间迁移至官方 SDK。

**Ezdict** 是面向 [Tinycast](https://github.com/abue-ammar/tinycast) 的原生 Swift 翻译与词典扩展，零第三方依赖，仅基于 macOS 系统框架（`Foundation`、`NaturalLanguage`、`Translation`、`AVFoundation`、`Security`）构建。

围绕两个日常高频入口设计：

- **启动器行内输入（`e` → `Tab`）**：直接输入单词、粘贴段落，或在应用可选补丁后直接 `⌘V` 粘贴剪贴板截图翻译。
- **全局划词快捷键**：在任意应用中选中文本，按下 `Translate Selection` 快捷键（例如 `⌥A`）即可翻译。

长文本以干净的全宽 Markdown 视图流式呈现，原文收在顶部输入栏，正文不堆气泡与冗余卡片；单词与短语则自动切换为 50/50 分栏查词视图，优先展示 AI 词典释义，并辅以有道词典、Apple 离线翻译与必应翻译。

## 能力范围

| 能力 | 状态 | 说明 |
| --- | --- | --- |
| 长文流式翻译 | 支持 | 全宽 Markdown 阅读视图，原文保留在顶部栏，专注正文阅读 |
| 多引擎单词查词 | 支持 | 50/50 分栏视图：AI 词典卡片、有道词典、Apple 离线翻译、必应翻译 |
| 全局划词翻译（`no-view`） | 支持 | 读取当前前台应用选中文本并直接打开 `Translate` |
| 截图与剪贴板图片 OCR | 支持 | 收纳在 `⌘K` 操作菜单中；剪贴板有图片时自动在历史页浮现快捷入口 |
| 本地语音朗读（TTS） | 支持 | 基于系统 `AVSpeechSynthesizer` 本机发音（`⌘R`） |
| 本地历史与收藏 | 支持 | 本地原子存储，最多保留 500 条，去重时自动保留已收藏条目 |
| OpenAI 兼容模型接入 | 支持 | 内置 DeepSeek、OpenRouter、Ollama、本地代理预设，支持任意自定义接口 |
| 欧路词典联动 | 支持 | 一键通过 `eudic://` 跳转到欧路词典查词 |
| 自定义渲染终端划词（如 Herdr） | 等待上游 | Tinycast 的划词接口目前仅通过辅助功能读取，原生应用与浏览器均可正常使用 |

## 系统要求

- **macOS**：26 及以上（Apple Silicon）
- **开发工具链**：Swift 6.2+ / Xcode 27+
- **Tinycast**：从 `abue-ammar/tinycast` `main` 构建的 **Tinycast Dev（`Debug`）**（本地开发者扩展加载目前仅在 Debug 版开放）

## 构建与安装（Tinycast Dev）

### 1. 编译、测试并链接到 Tinycast Dev

```sh
swift build && swift test
./scripts/build-bundle.sh
```

`scripts/build-bundle.sh` 会编译 `ezdict` 可执行文件、生成打包后的 `.build/ezdict.tcext`（自动写入运行时 manifest 字段），并将其软链接到 Tinycast Dev 的开发者扩展目录：

```text
~/Library/Application Support/com.abueammar.tinycast.dev/DeveloperExtensions/ezdict.tcext
```

### 2. 在 Tinycast Dev 中启用

打开 **Tinycast Dev → Settings › Extensions**，开启 **Enable Extensions** 与 **Run bundles from the developer folder**。

修改扩展代码后重新执行 `./scripts/build-bundle.sh`（约 1 秒）即可生效，无需重新编译 Tinycast。若只需构建 Release 优化产物而不建立软链接：

```sh
LINK_DEV=0 ./scripts/build-bundle.sh release
```

## 命令与快捷键

### 命令

| 命令 | 模式 | 说明 |
| --- | --- | --- |
| `Translate`（`translate`） | `view` | 主入口（支持行内参数 `query`）。根据输入自动切换全宽长文阅读、50/50 查词分栏或历史记录。 |
| `Translate Selection`（`translate-selection`） | `no-view` | 读取前台应用选中文本并打开 `Translate`，建议绑定全局快捷键（如 `⌥A`）。 |
| `Model Settings`（`model-settings`） | `view` | 原生表单界面，用于切换模型服务商、思考档位、Base URL、模型 ID、API Key 及行为开关。 |

截图 OCR 与剪贴板图片识别刻意收纳在 `⌘K` 操作与剪贴板上下文检测中，不额外占用启动器顶层命令列表。

### 快捷键

所有快捷键均遵循 Tinycast 扩展快捷键规范（需包含 `⌘` 或 `⌃`，避开宿主保留按键）：

| 操作 | 快捷键 |
| --- | --- |
| 复制译文 | `↵` |
| 朗读（`AVSpeechSynthesizer`） | `⌘R` |
| 粘贴回前台应用 | `⌘⇧P` |
| 复制原文 | `⌘⇧C` |
| 收藏 / 取消收藏 | `⌘S` |
| 对比其他翻译引擎 | `⌘E` |
| 重新翻译 | `⌘⇧R` |
| 截图 OCR 翻译 | `⌘O` |
| 识别剪贴板图片 | `⌘⇧O` |
| 返回历史记录 | `⌘B` |
| 删除历史记录 | `⌃X` |
| 测试模型连接（在 `Model Settings` 中） | `⌘T` |

## 模型与服务商配置

在 Tinycast 中打开 **Model Settings**，可配置任意 OpenAI 兼容接口：

| 预设 | 默认 Base URL | 默认模型 |
| --- | --- | --- |
| DeepSeek | `https://api.deepseek.com` | `deepseek-flash` |
| 本地代理 | `http://127.0.0.1:3425` | `deepseek-flash` |
| OpenRouter | `https://openrouter.ai/api/v1` | `google/gemini-2.5-flash` |
| Ollama | `http://127.0.0.1:11434/v1` | `qwen2.5:14b` |
| 自定义 | 任意 OpenAI 兼容地址 | 自定义填写 |

你也可以在 **Tinycast Settings › Extensions › Ezdict** 中直接设置 `API Key`、`Target Language`、`Second Language` 与 `Apple Offline Translate`。

## 隐私与数据存储

- **无服务端、零遥测**：本项目没有后端服务器，不收集任何使用数据，也不依赖任何第三方 Swift 包。
- **API Key 存于系统钥匙串**：各服务商的 API Key 分别保存在 macOS 登录钥匙串中（服务名 `com.hariketsu.tinycast-ezdict.provider-keys`，仅限本机访问），绝不写入 `config.json`。若在 Tinycast 设置里填写了 `API Key` 密钥项，将优先覆盖当前服务商的 Key。
- **配置与历史全本地保存**：非敏感配置（`config.json`）和查询历史（`history.json`）均以原子写入方式保存在 Tinycast 的本地扩展数据目录中。
- **网络请求去向**：仅向你配置的模型服务商发送待翻译文本；查词时如启用了有道词典或必应翻译，才会请求对应接口。Apple 离线翻译与语音朗读完全在本地运行。

## 常见问题

<details>
<summary>为什么目前必须用 Tinycast Dev 而不是正式版？</summary>

当前公开发布的 Tinycast 正式版（`v0.22.0`）尚未包含原生扩展宿主，且从 `DeveloperExtensions/` 加载本地 `.tcext` 包目前仅在 Debug 构建中开放。待原生扩展与官方 SDK 正式发布后，本项目会切换到标准分发方式。
</details>

<details>
<summary>为什么在部分自定义渲染的终端里无法划词翻译？</summary>

Tinycast 的划词宿主调用目前仅通过 macOS 辅助功能（Accessibility）读取选中文本，不暴露 `AXSelectedText` 的自绘终端会返回空。原生 AppKit 应用、浏览器与常见编辑器均可正常触发。
</details>

<details>
<summary>一定要打 <code>patches/tinycast/</code> 里的补丁吗？</summary>

不需要，不打补丁也能直接配合 Tinycast `main` 正常运行。位于 [patches/tinycast/README.md](patches/tinycast/README.md) 的 3 个可选小补丁用于进一步优化体验：增加 Markdown 段落行距、在长文翻译视图支持顶部栏编辑与语言筛选，以及在 `e → Tab` 行内输入时按 `⌘V` 直接触发剪贴板图片翻译。
</details>

<details>
<summary>重新编译 Tinycast Dev 后为什么系统又要求授权辅助功能？</summary>

使用临时签名（`CODE_SIGN_IDENTITY="-"`）每次重新编译都会改变二进制哈希，导致 macOS 重置 TCC 权限。如果经常自己编译 Tinycast Dev，可参考 Tinycast 的 `docs/signing.md` 创建一个本地 `Tinycast Self-Signed` 证书。
</details>

## 目录结构与可选宿主补丁

```text
extension/
  extension.json           扩展清单（打包时自动写入运行时 api 字段）
  assets/icon.png          扩展图标
Sources/
  TinycastProtocol/        同步自 Tinycast 的协议定义与管道分帧封装
  EzdictCore/              配置、语种识别、Prompt、翻译引擎、历史、朗读与视图构建
  ezdict/                  IPC 运行时与可执行入口
Tests/
  EzdictCoreTests/         Swift Testing 测试套件
patches/tinycast/          可选的 Tinycast 宿主体验增强补丁
scripts/build-bundle.sh    编译、打包 .tcext 并软链接到 Tinycast Dev
```

可选宿主补丁的详细说明与应用方式见 [patches/tinycast/README.md](patches/tinycast/README.md)。

## 声明与许可证

- 本项目由社区维护，与 Tinycast 官方无隶属关系。
- 本项目基于 [MIT License](LICENSE) 开源。
