<p align="center">
  <img src="extension/assets/icon.png" alt="Ezdict for Tinycast" width="96">
</p>

<h1 align="center">Ezdict for Tinycast</h1>

<p align="center">
  <strong>阅读体验优先的 Tinycast 原生翻译与词典扩展</strong>
</p>

<p align="center">
  <img alt="macOS" src="https://img.shields.io/badge/macOS-26%2B-181717">
  <img alt="Swift" src="https://img.shields.io/badge/Swift-6.2%2B-F05138?logo=swift&logoColor=white">
  <img alt="Tinycast" src="https://img.shields.io/badge/Tinycast-Native%20Extension-2563eb">
  <a href="LICENSE"><img alt="License" src="https://img.shields.io/badge/license-MITNC--1.0-red"></a>
</p>

<p align="center">
  <a href="README.md">English</a> | <b>简体中文</b>
</p>

**Ezdict** 是面向 [Tinycast](https://github.com/abue-ammar/tinycast) 的原生 Swift 翻译与词典扩展。

- **长文阅读**：流式呈现在干净的全宽 Markdown 视图中，原文收在顶部栏，没有聊天气泡与冗余卡片。
- **单词查词**：自动切换为 50/50 分栏视图，优先展示 AI 词典释义，并辅以有道词典、Apple 离线翻译和必应翻译。
- **顺手即用**：支持启动器行内输入（`e` → `Tab`）、任意应用全局划词，以及截图与剪贴板图片 OCR 翻译。

## 安装

> [!NOTE]
> Tinycast 的原生扩展宿主目前仍在 `main` 分支开发中，官方 SDK 预计 1 月下旬发布。在此之前 Ezdict 仅运行于 **Tinycast Dev**，官方 SDK 公开后将第一时间迁移。

需要 Apple Silicon 机型、macOS 26+、Swift 6.2+ 以及本地构建的 **Tinycast Dev**。

```sh
swift build && swift test
./scripts/build-bundle.sh
```

随后打开 **Tinycast Dev → Settings › Extensions**，开启 **Enable Extensions** 与 **Run bundles from the developer folder**。

如需构建 Release 优化产物且不自动链接到 Tinycast Dev：

```sh
LINK_DEV=0 ./scripts/build-bundle.sh release
```

## 使用

### 命令

| 命令 | 说明 |
| --- | --- |
| **Translate** | 主入口。根据输入自动切换全宽长文阅读、50/50 分栏查词与本地历史。 |
| **Translate Selection** | 读取前台应用选中文本并打开翻译，建议绑定全局快捷键（如 `⌥A`）。 |
| **Model Settings** | 配置模型服务商、思考档位、Base URL、模型、API Key 与行为开关。 |

### 快捷键

| 操作 | 快捷键 |
| --- | --- |
| 复制译文 | `↵` |
| 朗读 | `⌘R` |
| 粘贴回前台应用 | `⌘⇧P` |
| 复制原文 | `⌘⇧C` |
| 收藏 / 取消收藏 | `⌘S` |
| 对比其他引擎 | `⌘E` |
| 重新翻译 | `⌘⇧R` |
| 截图 OCR 翻译 | `⌘O` |
| 识别剪贴板图片 | `⌘⇧O` |
| 返回历史记录 | `⌘B` |
| 删除历史记录 | `⌃X` |
| 测试连接 | `⌘T` |

### 模型服务商

打开 **Model Settings** 可接入任意 OpenAI 兼容接口：

| 预设 | 默认 Base URL | 默认模型 |
| --- | --- | --- |
| DeepSeek | `https://api.deepseek.com` | `deepseek-flash` |
| 本地代理 | `http://127.0.0.1:3425` | `deepseek-flash` |
| OpenRouter | `https://openrouter.ai/api/v1` | `google/gemini-2.5-flash` |
| Ollama | `http://127.0.0.1:11434/v1` | `qwen2.5:14b` |
| 自定义 | 任意 OpenAI 兼容地址 | 自定义填写 |

默认目标语言、API Key 覆盖项与 Apple 离线翻译开关也可在 **Tinycast Settings › Extensions › Ezdict** 中设置。

## 隐私

Ezdict 没有后端服务器，不收集任何数据。API Key 保存在 macOS 系统钥匙串中，设置与历史记录全部留在本地。

待翻译文本仅发往你配置的模型服务商，以及查词时开启的有道或必应接口。Apple 离线翻译与语音朗读完全在本机运行。

## 常见问题

<details>
<summary>为什么在部分自定义渲染的终端里无法划词翻译？</summary>

Tinycast 目前仅通过 macOS 辅助功能读取选中文本，不暴露辅助功能文本的自绘终端会返回空。原生应用、浏览器和常见编辑器均可正常使用。
</details>

<details>
<summary><code>patches/tinycast/</code> 里的可选补丁有什么用？</summary>

不打补丁即可直接配合 Tinycast `main` 正常运行。[patches/tinycast/README.md](patches/tinycast/README.md) 中的可选补丁面向本地自编译 Tinycast Dev 的体验增强：更舒展的 Markdown 段落行距、长文视图顶部栏编辑与语言切换，以及启动器行内输入时按 `⌘V` 直接识别剪贴板图片。
</details>

<details>
<summary>重新编译 Tinycast Dev 后为什么又要求授权辅助功能？</summary>

临时签名的 Debug 构建每次重编都会变化签名，导致系统重置辅助功能授权。若经常自己编译，可参考 Tinycast 的 `docs/signing.md` 创建本地 `Tinycast Self-Signed` 证书。
</details>

## 致谢与许可证

- 灵感源自 [Raycast-Easydict](https://github.com/tisfeng/Raycast-Easydict)，面向 [Tinycast](https://github.com/abue-ammar/tinycast) 原生扩展宿主重写。
- 社区维护项目，与 Tinycast 或 Easydict 官方无隶属关系。
- 本项目采用 [MITNC-1.0](LICENSE) 协议（对 Anthropic, PBC 以外的所有人适用类 MIT 宽松条款）；同步自 Tinycast 的协议定义文件沿用其上游许可。
