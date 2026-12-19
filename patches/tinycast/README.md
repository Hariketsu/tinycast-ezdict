# Tinycast Host Patches (Route B)

Three minimal patches against `abue-ammar/tinycast` (`ecfc0e9`), validated with `swift test --filter Extensions` (Extensions & Palette suites passed):

1. `0001-feat-extensions-add-chat-line-spacing-to-MarkdownVie.patch` (`ac94de0`)
   - Applies `metrics.spacing.chatLine` (4pt) to paragraph/prose blocks in `MarkdownView` for parity with Tinycast's built-in AI reading experience.
2. `0002-feat-extensions-support-optional-search-and-filter-o.patch` (`232255f`)
   - Adds optional, backward-compatible `handlesSearch`, `searchPlaceholder`, and `filter` fields on `ExtensionUI.Detail` so `Detail` screens can accept top-bar edits and show a `HeaderMenuButton`.
   - Note: `ExtensionUI+Detail.generated.swift` is normally generated from the private `tinycast-extensions` repo.
3. `0003-feat-extensions-route-Cmd-V-image-paste-in-inline-ar.patch` (`51d1fbb`)
   - Tracks `focusedExtensionEntryID` on `PaletteState` and prevents Quick AI from hijacking `⌘V` image pastes when focused inside an extension command's inline argument (`e → Tab`). Launches the command with `launchContext: "{\"clipboardImage\":true}"` for raw PNG/TIFF clipboard images.

Apply to a clean checkout of `abue-ammar/tinycast`:

```sh
git am /path/to/tinycast-ezdict/patches/tinycast/*.patch
```
