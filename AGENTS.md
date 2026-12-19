# AGENTS.md — tinycast-ezdict

Native Swift translation & dictionary extension for Tinycast (`TinycastProtocol v1.0.0`).

## Product Principles
- **Reading-first, calm prose**: For long text, the source sits in the header input bar (never a giant chat bubble in the body). The body shows clean Markdown translation prose with minimal metadata.
- **Word lookup**: Split 50/50 List + Preview with AI dictionary card first, Youdao dict, Apple offline Translation, and Bing fallback.
- **No engineering copy in user-facing UI**: Never render internal names (`revision`, `Keychain`, `Host API`, `GFM`, etc.) inside Tinycast UI titles, placeholders, or labels.
- **One primary entry**: `translate` (`e` → `Tab` or type), plus `translate-selection` (`⌥A`) and `model-settings` (`Form`). Screenshot OCR and clipboard-image translation appear contextually (when clipboard has an image) and in `⌘K` Actions—not as a noisy standalone command.

## Protocol & Build Invariants
- Never hand-edit `Sources/TinycastProtocol/*.generated.swift`.
- Never add `"api"` to authored `extension/extension.json`; `scripts/build-bundle.sh` stamps `"api": "1.0"` into the packed `.tcext`.
- Tinycast action shortcuts MUST include `⌘` or `⌃`, single printable ASCII char, and avoid reserved keys (`⌘K`, `⌘P`, `⌃N`, `⌃P`, `⌘ACHMQVWXZ,.`, `⌘⇧Z`, `⌃ABDEFHKTUW`).
- Zero external Swift package dependencies; macOS 26+ Foundation / NaturalLanguage / Translation / AVFoundation / Security only.
- Never write secrets/API keys into repo files or logs.

## Commands
- Build & test: `swift build && swift test`
- Pack `.tcext` & symlink into Tinycast Dev: `./scripts/build-bundle.sh`
