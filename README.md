<p align="center">
  <img src="extension/assets/icon.png" alt="Ezdict for Tinycast" width="96">
</p>

<h1 align="center">Ezdict for Tinycast</h1>

<p align="center">
  <strong>Reading-first LLM translation and dictionary extension for Tinycast</strong>
</p>

<p align="center">
  <img alt="macOS" src="https://img.shields.io/badge/macOS-26%2B-181717">
  <img alt="Swift" src="https://img.shields.io/badge/Swift-6.2%2B-F05138?logo=swift&logoColor=white">
  <img alt="Tinycast" src="https://img.shields.io/badge/Tinycast-Native%20Extension-2563eb">
  <a href="LICENSE"><img alt="License" src="https://img.shields.io/badge/license-MITNC--1.0-red"></a>
</p>

<p align="center">
  <b>English</b> | <a href="README.zh-CN.md">简体中文</a>
</p>

**Ezdict** is a native Swift translation and dictionary extension for [Tinycast](https://github.com/abue-ammar/tinycast).

- **Long text**: Streams into a full-width Markdown reading view with the source text kept in the top bar—no chat bubbles or cluttered cards.
- **Words & phrases**: Switches automatically to a 50/50 split view with an AI dictionary entry first, alongside Youdao Dictionary, offline Apple Translation, and Bing.
- **Built for speed**: Type or paste directly from the launcher (`e` → `Tab`), translate selected text anywhere with a global hotkey, or run OCR on a screenshot or clipboard image.

## Install

> [!NOTE]
> Tinycast's native extension host is currently on `main`, and the official SDK is planned for late January. Until then, Ezdict runs in **Tinycast Dev** and will migrate to the official SDK once it ships.

Requires macOS 26+ on Apple silicon, Swift 6.2+, and a **Tinycast Dev** build.

```sh
swift build && swift test
./scripts/build-bundle.sh
```

Then open **Tinycast Dev → Settings › Extensions** and turn on **Enable Extensions** and **Run bundles from the developer folder**.

To build a release bundle without linking to Tinycast Dev:

```sh
LINK_DEV=0 ./scripts/build-bundle.sh release
```

## Usage

### Commands

| Command | What it does |
| --- | --- |
| **Translate** | Main entry. Switches automatically between full-width reading view, 50/50 word lookup, and local history. |
| **Translate Selection** | Reads selected text from the frontmost app and opens Translate. Bind to a global hotkey such as `⌥A`. |
| **Model Settings** | Configure your model provider, thinking level, base URL, model, API key, and behavior toggles. |

### Shortcuts

| Action | Shortcut |
| --- | --- |
| Copy translation | `↵` |
| Speak | `⌘R` |
| Paste back to frontmost app | `⌘⇧P` |
| Copy source text | `⌘⇧C` |
| Toggle favorite | `⌘S` |
| Compare other engines | `⌘E` |
| Retranslate | `⌘⇧R` |
| Screenshot OCR | `⌘O` |
| Recognize clipboard image | `⌘⇧O` |
| Back to history | `⌘B` |
| Delete history item | `⌃X` |
| Test connection | `⌘T` |

### Model Providers

Open **Model Settings** to connect any OpenAI-compatible endpoint:

| Preset | Default Base URL | Default Model |
| --- | --- | --- |
| DeepSeek | `https://api.deepseek.com` | `deepseek-flash` |
| Local Proxy | `http://127.0.0.1:3425` | `deepseek-flash` |
| OpenRouter | `https://openrouter.ai/api/v1` | `google/gemini-2.5-flash` |
| Ollama | `http://127.0.0.1:11434/v1` | `qwen2.5:14b` |
| Custom | Any OpenAI-compatible URL | Custom |

Default target languages, API key override, and offline Apple Translation can also be adjusted in **Tinycast Settings › Extensions › Ezdict**.

## Privacy

Ezdict has no backend and collects no telemetry. API keys are stored in your macOS Keychain, and settings and lookup history stay locally on your Mac.

Text is sent only to the model provider you configure, plus Youdao or Bing if enabled for word lookup. Apple Translation and speech run locally on-device.

## FAQ

<details>
<summary>Why doesn't Translate Selection work in some custom-rendered terminals?</summary>

Tinycast currently reads selected text through macOS Accessibility only, so custom-drawn terminals that don't expose Accessibility text return empty. Native apps, browsers, and standard editors work normally.
</details>

<details>
<summary>What are the optional patches in <code>patches/tinycast/</code>?</summary>

Ezdict works out of the box on unpatched Tinycast `main`. The optional patches in [patches/tinycast/README.md](patches/tinycast/README.md) add extra polish for local Tinycast Dev builds: roomier Markdown line spacing, top-bar editing and language switching on long translations, and `⌘V` clipboard-image paste from the launcher bar.
</details>

<details>
<summary>Why does macOS ask for Accessibility permission again after rebuilding Tinycast Dev?</summary>

Ad-hoc debug builds change signature on each rebuild, which resets macOS Accessibility grants. Create a local `Tinycast Self-Signed` certificate following Tinycast's `docs/signing.md` if you rebuild frequently.
</details>

## Acknowledgments & License

- Inspired by [Raycast-Easydict](https://github.com/tisfeng/Raycast-Easydict) and built for [Tinycast](https://github.com/abue-ammar/tinycast).
- Community-maintained project; not affiliated with Tinycast or Easydict.
- Licensed under [MITNC-1.0](LICENSE) (MIT-style terms for everyone except Anthropic, PBC). Vendored Tinycast protocol files remain under their upstream license.
