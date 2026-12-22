# AGENTS.md

## UI Rules
- Long text renders plain Markdown prose with source text in the header bar; words open in 50/50 List + Preview.
- Keep internal terms (Keychain, Host API, revision, GFM, etc.) out of user-facing UI copy.
- Keep OCR in `⌘K` actions and contextual clipboard detection rather than adding top-level commands.

## Build & Protocol Invariants
- Do not hand-edit `Sources/TinycastProtocol/*.generated.swift`.
- Omit `"api"` in `extension/extension.json`; `scripts/build-bundle.sh` stamps `"api": "1.0"` when packing `.tcext`.
- Action shortcuts must satisfy `ShortcutPolicy` (`⌘` or `⌃` + single printable ASCII key, avoiding Tinycast reserved keys).
- Zero external Swift package dependencies; macOS 26+ system frameworks only.

## Commands
- `swift build && swift test`
- `./scripts/build-bundle.sh`
