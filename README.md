<p align="center">
  <img src="extension/assets/icon.png" alt="Ezdict for Tinycast" width="96">
</p>

<h1 align="center">Ezdict for Tinycast</h1>

<p align="center">
  <strong>Clean, reading-first LLM translation and dictionary extension for Tinycast</strong>
</p>

<p align="center">
  <img alt="macOS" src="https://img.shields.io/badge/macOS-26%2B%20(Apple%20Silicon)-181717">
  <img alt="Swift" src="https://img.shields.io/badge/Swift-6.2%2B-F05138?logo=swift&logoColor=white">
  <img alt="Tinycast" src="https://img.shields.io/badge/Tinycast-Native%20Extension-2563eb">
  <img alt="Dependencies" src="https://img.shields.io/badge/dependencies-zero-0f766e">
  <a href="LICENSE"><img alt="License" src="https://img.shields.io/badge/license-MIT-blue"></a>
</p>

<p align="center">
  <b>English</b> | <a href="README.zh-CN.md">简体中文</a>
</p>

> [!NOTE]
> Tinycast's native extension host is currently under development on `main`, and the official Tinycast SDK is planned for late January. Until then, this project builds directly against the vendored protocol files from Tinycast `main` for local use in **Tinycast Dev**, and will migrate to the official SDK once it ships.

**Ezdict** is a native Swift translation and dictionary extension for [Tinycast](https://github.com/abue-ammar/tinycast), built with zero external dependencies on macOS system frameworks (`Foundation`, `NaturalLanguage`, `Translation`, `AVFoundation`, `Security`).

It is designed around two everyday workflows:

- **Inline input (`e` → `Tab`)**: Type a word, paste a paragraph, or paste a screenshot directly from the launcher bar.
- **Global selection hotkey**: Select text in any app and trigger `Translate Selection` (e.g. `⌥A`).

Long passages open in a calm, full-width Markdown reading view with the source text kept in the top bar—no chat bubbles or cluttered metadata cards. Single words and short phrases switch automatically to a 50/50 split lookup view with an AI dictionary card first, followed by Youdao Dictionary, offline Apple Translation, and Bing.

## Capabilities

| Capability | Status | Details |
| --- | --- | --- |
| Streaming paragraph translation | Supported | Full-width Markdown reading view with source text kept in the header bar |
| Multi-engine word lookup | Supported | 50/50 split view: AI dictionary entry, Youdao Dictionary, offline Apple Translation, and Bing |
| Selection translation (`no-view`) | Supported | Reads selected text from the frontmost app and launches `Translate` |
| Screenshot & clipboard image OCR | Supported | Available in `⌘K` actions, plus a contextual row when the clipboard holds an image |
| On-device speech (TTS) | Supported | Native pronunciation via `AVSpeechSynthesizer` (`⌘R`) |
| Local history & favorites | Supported | Stored locally (capped at 500 items; favorites survive deduplication) |
| OpenAI-compatible providers | Supported | Presets for DeepSeek, OpenRouter, Ollama, and local proxies, plus any custom endpoint |
| Open in Eudic | Supported | Jumps straight to the active word via `eudic://` |
| Non-AX custom terminals (e.g. Herdr) | Pending upstream | Tinycast's selection API currently reads Accessibility only; works in native apps and browsers |

## Requirements

- **macOS**: 26 or later (Apple silicon)
- **Toolchain**: Swift 6.2+ / Xcode 27+
- **Tinycast**: A **Tinycast Dev (`Debug`)** build from `abue-ammar/tinycast` `main` (local developer bundles are currently loaded in Debug builds only)

## Build & Install (Tinycast Dev)

### 1. Build, test, and link

```sh
swift build && swift test
./scripts/build-bundle.sh
```

`scripts/build-bundle.sh` compiles the `ezdict` binary, packages `.build/ezdict.tcext` with the runtime manifest fields, and symlinks it into Tinycast Dev's developer extensions folder:

```text
~/Library/Application Support/com.abueammar.tinycast.dev/DeveloperExtensions/ezdict.tcext
```

### 2. Enable in Tinycast Dev

Open **Tinycast Dev → Settings › Extensions** and turn on **Enable Extensions** and **Run bundles from the developer folder**.

After editing code, rerun `./scripts/build-bundle.sh` (about 1 second)—no Tinycast rebuild is needed. To build a release-optimized bundle without symlinking:

```sh
LINK_DEV=0 ./scripts/build-bundle.sh release
```

## Commands & Shortcuts

### Commands

| Command | Mode | Description |
| --- | --- | --- |
| `Translate` (`translate`) | `view` | Main entry with inline `query` argument. Switches automatically between full-width reading view, 50/50 word lookup, and local history. |
| `Translate Selection` (`translate-selection`) | `no-view` | Reads selected text from the frontmost app and opens `Translate`. Recommended on a global hotkey such as `⌥A`. |
| `Model Settings` (`model-settings`) | `view` | Native settings form for providers, thinking level, base URL, model, API key, and behavior toggles. |

Screenshot OCR and clipboard-image recognition stay inside `⌘K` actions and contextual clipboard detection rather than cluttering the launcher with extra commands.

### Shortcuts

All shortcuts follow Tinycast's extension shortcut rules (`⌘` or `⌃` modifier, avoiding host-reserved keys):

| Action | Shortcut |
| --- | --- |
| Copy translation | `↵` |
| Speak (`AVSpeechSynthesizer`) | `⌘R` |
| Paste back to frontmost app | `⌘⇧P` |
| Copy source text | `⌘⇧C` |
| Toggle favorite | `⌘S` |
| Compare other engines | `⌘E` |
| Retranslate | `⌘⇧R` |
| Screenshot OCR | `⌘O` |
| Recognize clipboard image | `⌘⇧O` |
| Back to history | `⌘B` |
| Delete history item | `⌃X` |
| Test LLM connection (in `Model Settings`) | `⌘T` |

## Model & Provider Configuration

Open **Model Settings** in Tinycast to configure any OpenAI-compatible provider:

| Preset | Default Base URL | Default Model |
| --- | --- | --- |
| DeepSeek | `https://api.deepseek.com` | `deepseek-flash` |
| Local Proxy | `http://127.0.0.1:3425` | `deepseek-flash` |
| OpenRouter | `https://openrouter.ai/api/v1` | `google/gemini-2.5-flash` |
| Ollama | `http://127.0.0.1:11434/v1` | `qwen2.5:14b` |
| Custom | Any OpenAI-compatible endpoint | User-defined |

You can also adjust `API Key`, `Target Language`, `Second Language`, and `Apple Offline Translate` directly in **Tinycast Settings › Extensions › Ezdict**.

## Privacy & Data Storage

- **No server, no telemetry**: Ezdict has no backend of its own and collects no usage data.
- **API keys in Keychain**: Per-provider keys are stored in the macOS login Keychain (`com.hariketsu.tinycast-ezdict.provider-keys`, device-only) and are never written to `config.json`. If you set the `API Key` secret preference in Tinycast Settings, it takes precedence for the active provider.
- **Local configuration & history**: Non-secret settings (`config.json`) and lookup history (`history.json`) are saved atomically inside Tinycast's extension data directory.
- **Outbound requests**: Text is sent only to the LLM provider you configure, plus Youdao / Bing when enabled for word lookups. Apple Translation and speech synthesis run locally on your Mac.

## FAQ

<details>
<summary>Why do I need Tinycast Dev instead of the stable release?</summary>

Stable Tinycast releases (`v0.22.0`) do not ship the native extension host yet, and loading local `.tcext` bundles from `DeveloperExtensions/` is currently enabled in Debug builds only. Once Tinycast releases native extensions and the official SDK, this extension will move to the standard distribution path.
</details>

<details>
<summary>Why doesn't Translate Selection work in some custom-rendered terminals?</summary>

Tinycast's `selected-text` host call currently reads through macOS Accessibility only. Apps that draw their own text buffer without exposing `AXSelectedText` (such as custom GPU terminals) return empty. Native AppKit views, browsers, and standard editors work normally.
</details>

<details>
<summary>Do I need to apply the host patches in <code>patches/tinycast/</code>?</summary>

No—Ezdict works out of the box against unpatched Tinycast `main`. The three small optional patches in [patches/tinycast/README.md](patches/tinycast/README.md) add extra polish: comfortable paragraph line spacing in Markdown views, top-bar editing/filtering on translation `Detail` screens, and `⌘V` clipboard-image pasting directly from the `e → Tab` inline input.
</details>

<details>
<summary>Why does macOS ask for Accessibility permission again after rebuilding Tinycast Dev?</summary>

Ad-hoc builds (`CODE_SIGN_IDENTITY="-"`) change the binary's CDHash on every rebuild, which resets macOS TCC grants. Create a local `Tinycast Self-Signed` certificate following Tinycast's `docs/signing.md` if you rebuild Tinycast Dev frequently.
</details>

## Development & Optional Host Patches

```text
extension/
  extension.json           Authored manifest ("api" stamped at pack time)
  assets/icon.png          Extension icon
Sources/
  TinycastProtocol/        Vendored TinycastProtocol + length-prefixed pipe framing
  EzdictCore/              Config, language detection, prompts, providers, history, speech, UI
  ezdict/                  IPC runtime and executable entry point
Tests/
  EzdictCoreTests/         Swift Testing suite
patches/tinycast/          Optional Tinycast host UI/UX patches
scripts/build-bundle.sh    Build, stamp manifest, pack .tcext, and link to Tinycast Dev
```

For details on the optional host patches, see [patches/tinycast/README.md](patches/tinycast/README.md).

## Disclaimer & License

- Community-maintained project; not affiliated with or endorsed by Tinycast.
- Released under the [MIT License](LICENSE).
