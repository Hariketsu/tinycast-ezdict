# Optional Tinycast Host Patches

Three small, optional patches against `abue-ammar/tinycast` (`ecfc0e9`). Ezdict works without them; apply them only if you build `Tinycast Dev` locally and want the extra reading and clipboard-image UX refinements.

## Included Patches

1. **`0001-feat-extensions-add-chat-line-spacing-to-MarkdownVie.patch`**
   - Applies `metrics.spacing.chatLine` (`4pt`) line spacing to paragraph blocks in `MarkdownView` so long translations match Tinycast's built-in reading comfort.
2. **`0002-feat-extensions-support-optional-search-and-filter-o.patch`**
   - Adds backward-compatible optional `handlesSearch`, `searchPlaceholder`, and `filter` fields on `ExtensionUI.Detail`, allowing `Detail` views to keep editable source text and a target-language menu in the top bar.
3. **`0003-feat-extensions-route-Cmd-V-image-paste-in-inline-ar.patch`**
   - Prevents Quick AI from intercepting `⌘V` image pastes while focus is inside an extension command's inline argument (`e → Tab`), forwarding raw PNG/TIFF clipboard images to the command via `launchContext: {"clipboardImage": true}` when the extension declares `clipboard-read`.

## Applying & Building

Apply to a clean checkout of `abue-ammar/tinycast`:

```sh
git am /path/to/tinycast-ezdict/patches/tinycast/*.patch
xcodebuild -project Tinycast.xcodeproj -scheme Tinycast -configuration Debug \
  -destination "platform=macOS,arch=arm64" -derivedDataPath build/DerivedData \
  CODE_SIGN_IDENTITY="-" CODE_SIGN_STYLE=Manual DEVELOPMENT_TEAM="" build
```

> [!TIP]
> Ad-hoc signing (`CODE_SIGN_IDENTITY="-"`) resets macOS Accessibility grants on each rebuild. If you rebuild `Tinycast Dev` often, create a local `Tinycast Self-Signed` certificate per Tinycast's `docs/signing.md`.
