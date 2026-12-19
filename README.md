# tinycast-ezdict

LLM-first native Swift translation and dictionary extension for [Tinycast](https://github.com/abue-ammar/tinycast) (`TinycastProtocol v1.0.0`, zero external dependencies).

Built around two everyday flows:

- **`e → Tab → input`**: Type text, paste a paragraph, or paste a clipboard screenshot (`⌘V` with the host patch) directly into the launcher inline input.
- **Global selection hotkey**: Select text in any app and trigger `Translate Selection`.

Long text opens in a calm, full-width reading view with the source kept in the top bar (no chat bubble clutter in the body). Short words and phrases open in a 50/50 split lookup view with AI dictionary entries first, followed by Youdao Dictionary, offline Apple Translation, and Bing.

## Commands

| Command | Mode | Purpose |
| --- | --- | --- |
| `translate` | `view` | Main entry (`query` inline argument). Long text renders in a full-width Markdown `Detail`; words render in a split `List + Preview`; empty input shows history and (only when the clipboard holds an image) a contextual clipboard-image row. |
| `translate-selection` | `no-view` | Reads selected text from the frontmost app and launches `translate`. Bind to a global hotkey (e.g. `⌥A`). |
| `model-settings` | `view` | Native `Form` for switching providers, thinking level, base URL, model, API key, and behavior toggles. |

Screenshot OCR and clipboard-image translation are intentionally kept inside `⌘K` actions and contextual clipboard detection rather than taking up separate launcher commands.

## Shortcuts

All shortcuts follow Tinycast's extension shortcut rules (must include `⌘` or `⌃`, avoiding reserved keys).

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
| Test LLM connection (in `model-settings`) | `⌘T` |

## Requirements

- macOS 26+ (Apple silicon)
- Swift 6.2+ / Xcode 27+ (tested on Swift 6.4.2 / Xcode 27.2)
- **Tinycast Dev (`Debug`) build**: As of `abue-ammar/tinycast` `ecfc0e9`, Release builds do not yet load local `.tcext` bundles (`DeveloperExtensions/` is `#if DEBUG` only).

## Quick Start

### 1. Build, test, and link into Tinycast Dev

```sh
swift build && swift test
./scripts/build-bundle.sh
```

`scripts/build-bundle.sh` builds `ezdict`, stamps `"api": "1.0"` into the packaged `extension.json` (the authored `extension/extension.json` must omit `api`), assembles `.build/ezdict.tcext`, and symlinks it to:

```text
~/Library/Application Support/com.abueammar.tinycast.dev/DeveloperExtensions/ezdict.tcext
```

In **Tinycast Dev**, open **Settings › Extensions** and enable **Enable Extensions** and **Developer Mode**. After code changes, rerun `./scripts/build-bundle.sh` (about 1s); no Tinycast rebuild is needed.

Set `LINK_DEV=0` to build `.build/ezdict.tcext` without linking, or pass `release` for a release-optimized executable:

```sh
LINK_DEV=0 ./scripts/build-bundle.sh release
```

### 2. Optional (recommended): Apply the 3 Tinycast host patches

`patches/tinycast/` contains three small patches against `abue-ammar/tinycast` (`ecfc0e9`) that align the host with this extension's reading-first UX:

1. `0001`: Adds `4pt` (`metrics.spacing.chatLine`) line spacing to `MarkdownView` paragraphs.
2. `0002`: Adds optional, backward-compatible `handlesSearch`, `searchPlaceholder`, and `filter` fields to `ExtensionUI.Detail`.
3. `0003`: Tracks `focusedExtensionEntryID` in `PaletteState` so pressing `⌘V` with a clipboard image inside `e → Tab` launches the extension with `launchContext: {"clipboardImage": true}` instead of redirecting to Quick AI.

Apply them to a clean checkout of `abue-ammar/tinycast` and build `Tinycast Dev.app`:

```sh
git am /path/to/tinycast-ezdict/patches/tinycast/*.patch
xcodebuild -project Tinycast.xcodeproj -scheme Tinycast -configuration Debug \
  -destination "platform=macOS,arch=arm64" -derivedDataPath build/DerivedData \
  CODE_SIGN_IDENTITY="-" CODE_SIGN_STYLE=Manual DEVELOPMENT_TEAM="" build
```

See [patches/tinycast/README.md](patches/tinycast/README.md) for patch details.

## Configuration

Open **`Model Settings`** in Tinycast to configure OpenAI-compatible providers:

- **Presets**: DeepSeek (`https://api.deepseek.com`), Local Proxy (`http://127.0.0.1:3425`), OpenRouter (`https://openrouter.ai/api/v1`), Ollama (`http://127.0.0.1:11434/v1`), or Custom.
- **API Keys**: Saved per provider in the macOS login Keychain (`com.hariketsu.tinycast-ezdict.provider-keys`), never written into `config.json`. Setting the `API Key` secret preference in Tinycast Settings overrides the active provider key when non-empty.
- **Non-secret config & history**: Stored atomically under Tinycast's `ExtensionData/ezdict/` folder (`config.json`, `history.json`, capped at 500 items with favorites preserved across deduplication).
- **Preferences in Tinycast Settings**: `API Key`, `Target Language`, `Second Language`, and `Apple Offline Translate`.

## Project Layout

```text
extension/
  extension.json           Authored manifest (no "api" field)
  assets/icon.png          Extension icon
Sources/
  TinycastProtocol/        Vendored TinycastProtocol v1.0.0 + PipeFraming (plus patch 0002 optional Detail fields)
  EzdictCore/
    Config/                ConfigStore (JSON + Keychain)
    Language/              NLLanguageRecognizer + script heuristics + isWordQuery
    Prompts/               Translation & word-entry prompts + streaming JSON parser
    Providers/             OpenAI-compatible SSE client, Apple Translation, Youdao Dict, Bing
    Storage/               Atomic HistoryStore
    Speech/                AVSpeechSynthesizer wrapper
    UI/                    ScreenBuilders + ShortcutPolicy
  ezdict/                  IPC stdin/stdout runtime, LiveEzdictServices, @main entrypoint
Tests/
  EzdictCoreTests/         Swift Testing suite (manifest, framing, core logic, UI guards)
patches/tinycast/          Optional Route B host patches against abue-ammar/tinycast
scripts/build-bundle.sh    Builds, stamps api 1.0, packs .tcext, links to Tinycast Dev
```

## Known Limitations

- **Selection reading in non-AX apps**: Tinycast's `selectedText` host call currently reads Accessibility only (no `⌘C` fallback), so custom-drawn terminals such as Herdr may return no selection (see upstream `abue-ammar/tinycast` discussion #1955).
- **No `dict://` links in Markdown**: Tinycast extension Markdown only allows `https` links; Eudic opening goes through the `open-eudic` action (`eudic://dict/...`).
- **Release distribution**: Native local `.tcext` loading is currently gated behind `#if DEBUG` in Tinycast.
- **Ad-hoc signing**: Rebuilding `Tinycast Dev.app` with `CODE_SIGN_IDENTITY="-"` resets macOS Accessibility grants; create a `Tinycast Self-Signed` identity (per Tinycast's `docs/signing.md`) if you rebuild it regularly.
