# Releasing Promecapt

Release versions come from `.release-version`. Scripts need no per-release edits.

## Checks before release

Run the same checks as CI, then package the app:

```sh
python3 scripts/check-docs.py
python3 scripts/check-localization.py
bash scripts/test-local.sh
swift test  # full Xcode required
bash scripts/package.sh
codesign --verify --strict dist/Promecapt.app
shasum -a 256 -c dist/Promecapt-VERSION-macos-arm64.zip.sha256
```

`scripts/test-local.sh` covers image geometry and pixel output, editable annotations, OCR crop bounds, shortcut normalization, history traversal and context persistence, animated GIF encoding and clipboard bytes, pin restoration, overlay transparency, and UI language lookup. XCTest also runs in CI on both CPU architectures.

Source pull requests and manual runs use one Apple Silicon runner for tests. Release CI runs the full checks and builds on Apple Silicon and Intel; its intermediate artifacts expire after one day. The Release workflow attaches DMGs, ZIPs and SHA-256 files to a **draft** release. If the version already has a release, the workflow skips building and publishing, so publishing a draft never overwrites that release.

## Version files

For each new version, change these together in one commit:

1. `.release-version` (and `.release-attempt`, for example `1.1.4-2`, to retry an unpublished version).
2. `CHANGELOG.md`: add the version entry.
3. The four READMEs, `docs/INSTALL.md` and `docs/INSTALL.ko.md`: version-pinned clone tag (`--branch vVERSION`); in the INSTALL files, also the archive name example.
4. `docs/releases/VERSION.md` (GitHub release notes) and `docs/releases/VERSION.appcast.json` (four-language update-window notes). Delete the previous version's pair; git history keeps it.
5. `python3 scripts/generate-llms.py`, then `python3 scripts/check-docs.py`.

The current feed reads only the current version's appcast notes, so older files are not needed. The release-notes link in the update window opens the GitHub release page, not `docs/releases`.

## Publish a release

Pushing `.release-version` to `main` publishes the release as latest. Only do this for an explicitly approved stable release, in the same commit as its final notes and version changes. That push builds, tests and signs both architectures. Ordinary source commits do not publish. After fixing a failed unpublished release, change `.release-attempt` to retry; already published versions are skipped.

For the draft-review path, run Actions → Release → Run workflow with the version (for example `1.1.1`), or push its tag. Review both builds, download the archives, verify checksums and the notes, and confirm the package version matches the tag before publishing the draft. Never replace a published archive silently; increment the version for changes. The workflow uses the repository-scoped `GITHUB_TOKEN`; its permissions are read-only except the publishing job's `contents: write`.

Packages open [PROMLEE’s GitHub Sponsors page](https://github.com/sponsors/PROMLEE) from the support menu. To change it for a local package, pass `PROMECAPT_SUPPORT_URL` to `scripts/package.sh`, using an HTTPS page or an empty value to hide the menu.

## Signing

Official releases use one persistent self-signed code-signing certificate. Its public certificate and SHA-1 identity pin are in `updates/code-signing-certificate.pem` and `updates/code-signing-sha1.txt`. The SHA-1 identifies the certificate for macOS; it is not the archive integrity hash. Official packages are **not notarized**, and no Developer ID identity is configured. Local source packages use ad-hoc signing by default and do not share the release identity. Do not tell users to disable Gatekeeper globally, reset unrelated permissions or edit the TCC database.

Repository Actions secrets:

| Secret | Value |
| --- | --- |
| `MACOS_SIGNING_P12` | Base64 of the production PKCS#12 archive |
| `MACOS_SIGNING_PASSWORD` | Its export password |
| `SPARKLE_ED_PRIVATE_KEY` | Sparkle update signing key (Ed25519) |

`with-release-signing.py` imports the identity into a temporary keychain, adds it to the search list during packaging, restores the previous list and deletes the keychain. It makes no trust changes. Packaging verifies the embedded certificate against the pin. The release workflow refuses to package without the signing secrets; a missing secret or a mismatched identity fails the job. Pull-request CI artifacts are ad-hoc test builds.

Never regenerate this identity for routine releases; replacing it breaks permission continuity. Back up the private key, certificate, PKCS#12 archive and password securely outside the repository. Never commit private material or put it in release artifacts.

Release CI signs architecture-specific archives and feeds with `SPARKLE_ED_PRIVATE_KEY`. Local feed signing: `generate-appcast.py --version VERSION --arch CPU --key-file PRIVATE_FILE`. Archives and feeds go to the same draft release and are published together. Version 1.0.0 has no updater.

Ad-hoc rebuilds can invalidate the app's Screen Recording or Accessibility association. Refresh only this app's entries in System Settings and relaunch; the user completes OS authentication. Preserve the user's library and shortcut choices.

Developer ID packaging, when an identity is available:

```sh
SIGNING_MODE=developer-id SIGNING_IDENTITY='Developer ID Application: NAME (TEAMID)' VERSION=1.1.0 bash scripts/package.sh
xcrun notarytool submit dist/Promecapt-1.1.0-macos-arm64.zip --keychain-profile promecapt-notary --wait
xcrun stapler staple dist/Promecapt.app
codesign --verify --strict dist/Promecapt.app
spctl --assess --type execute --verbose dist/Promecapt.app
```

Configure the notarization profile in the owner's Keychain first; do not commit credentials. After stapling, rebuild the ZIP and checksum, then verify the final downloaded archive. Repeat for each architecture.

## Drag-to-install DMG

After packaging, run `bash scripts/package-dmg.sh`. It creates a Finder window with the app, an Applications link and a directional arrow. Python packaging tools are pinned in `scripts/dmg-requirements.txt` and installed only in `.build/dmg-venv`. `APP_PATH=/path/to/Promecapt.app` packages an already signed app without rebuilding it.

The script verifies the DMG checksum, mounts it read-only, checks the app signature and Applications link, and compares app files with the input. Finder metadata must not be written onto the signed app. For notarized releases, staple the app before creating either container.

## Update-window release notes

`docs/releases/VERSION.appcast.json` gives concise English, Korean, Japanese and Simplified Chinese changes for the update window. `scripts/appcast_notes.py` renders light/dark HTML embedded in the signed appcast. GitHub Markdown release notes stay separate.

After editing these notes on main, run **Refresh signed update notes** for the currently published release. It checks the existing archives, signs new feeds and replaces only `appcast-arm64.xml` and `appcast-x86_64.xml`. Archives and their checksums are never replaced. Future releases need their own notes JSON.

## Manual checks on a real Mac

Automated checks do not prove the UI. Run these on the packaged app before publishing:

- Launch the packaged app. Check the capture-frame app icon and matching monochrome menu-bar icon. Reopen from Applications to reach settings. Repeat with the Dock icon hidden.
- Select each UI language, verify menus and settings, and reopen editors. Confirm persisted tool identifiers and existing history still load. Check long English labels and Asian text for clipping.
- From another app, invoke capture with configured shortcuts, including bare F1 and Fn+F1 as appropriate to the keyboard. Check the crosshair before selection and drawing, the hand cursor for moving, and resize cursors on handles. Close and confirm the pointer returns to normal.
- Detect windows and exposed app elements; drag a manual region. Check `Tab`, eight handles and arrow-key adjustments. Empty toolbar background must not dismiss capture.
- Draw, add text and numbered badges, redact, pick colors, scroll to adjust and explicitly reselect annotations. Verify undo/redo, `Enter` text confirmation, `⌘C`, `⌘Enter` and `Esc`.
- OCR only a selected text region and confirm outside text is excluded. OCR recognition languages are Korean and English, independent of UI language.
- Save a capture and inspect history with `,` / `.`. New records restore their background and original pixel selection; legacy cropped-only records show the current background. Confirm exported crop pixels are preserved.
- Change GIF frame rate, long edge and time limit. Record changing synthetic content. Check the click-through recording border and shading; controls and app overlays must not appear in the exported GIF.
- Stop manually and at the time limit. Preview, copy, pin and save. Decode multiple frames, compare the original GIF bytes after copying or saving, and confirm animated pins restore after relaunch. Revert temporary test settings afterward.
- Exercise groups, ungrouping, hiding and click-through recovery. Close test pins and leave user-created data untouched.

### Open items

Open items from earlier releases, one line each. Remove a line once it passes on a real Mac.

- **1.1.1 Installation offer:** open the ZIP fixture, choose Run Here and the Applications copy, relaunch; expect no repeated install prompt.
- **1.1.1 Color well:** change a shape color in capture and in pinned-image editing; expect the color panel above capture on every display and removed when capture closes.
- **1.1.1 Shortcut recording:** start recording, then click blank settings space, another control, another tab and another app; expect the prompt to end and global hotkeys to work again.
- **1.1.1 Fresh preferences:** on new preferences, startup pin restoration is unchecked; an existing opt-in remains on.
- **1.1.1 Missing permissions:** launch without permissions; expect the startup guide, request buttons that open macOS flows, status updates after granting, and Later closing the guide.
- **1.1.1 Automatic selection:** draw a shape, arrow, conceal and numbered badge; expect handles while the tool stays active, Enter-confirmed text selected, immediate move, resize and restyle, and continuous drawing when the option is off.
- **1.1.3 Tool states:** in live capture, select every tool, hover each description, edit thickness and open color/style; repeat on a pinned image and a resized editor; expect legible selected and disabled states.
- **1.1.3 Cursors:** before selection expect a crosshair; over the move area a hand; over the eight handles resize cursors; after closing, the pointer returns to normal.
- **1.1.3 Wheel and trackpad:** with a mouse wheel, each notch changes annotation width or redaction strength by one unit; a trackpad swipe changes one step per 24 points; momentum changes nothing.
- **1.1.4 Inactive window:** in Dark Aqua, make the capture window inactive; expect enabled symbols to stay white and legible.
- **1.1.4 Color panel:** change a color and press Apply (Return); expect the color applied, the panel closed and focus returned.
- **1.1.5 Drawing continuity:** draw two rectangles in a row, resize the first immediately by its handles, then undo and redo; expect the rectangle tool to stay active.
- **1.1.5 Tooltips:** hover each control; expect one help text after the delay and no duplicate native tooltip.
- **1.1.7 Modifier drag:** during a region adjustment, Shift-drag gives a square and Command-drag keeps the aspect ratio, including at display edges; releasing the modifier mid-drag returns free resizing.
- **1.1.7 Browser targets:** hover browser windows with the Space target switch; expect only targets under the pointer to be offered.
- **1.1.8 File chooser:** save a capture, use Go to Folder (⇧⌘G) to reach a nested folder and save there; expect the chosen path to be used.
- **1.1.8 Dimension limits:** on a Retina display, enter invalid, zero and oversized width and height; expect clamping within the display and upper-left anchoring.
- **1.1.9 Reorder list:** in Settings → Tools, reorder rows in each UI language and in dark appearance; expect no clipping or overlap in the list or the capture bar.
- **1.1.10 OCR copy:** press Command-C with selected text, with no selection and after editing the result; expect the window to close after a successful copy and an empty result to keep the clipboard.
- **1.1.10 GIF stop window:** start GIF recording on left, right, above and below external displays and near display edges; expect the stop window inside that display without stealing focus.
- **1.1.11 Sponsors:** open **Support Development…** from the menu bar and from Settings → About; expect the GitHub Sponsors page to open.
- **1.1.12 Previous pins:** with startup restoration off, keep pins, quit and relaunch; expect **Restore previous pins** and **Delete previous pins…** to appear and to work after confirmation.
- **1.1.12 Background history:** capture several times in a row; expect no pause and aspect-correct history thumbnails.
- **1.1.12 Permission order:** on a clean profile without permissions, expect only Screen Recording at startup, the Accessibility offer once, and later access through **Permissions…**.
- **1.1.13 Retina pins:** pin Retina captures from the clipboard, history and a file; expect on-screen size and **Actual size** restoring it.
- **1.1.13 Quit wording:** with English selected, expect the menu to read **Quit Promecapt**; check the Japanese and Chinese order.
- **1.1.14 Shortcut panel:** while dragging a region, move the pointer toward the panel; expect it to jump to the farthest corner and avoid the selection; after the region is chosen it stays, and **H** hides it.
- **1.1.15 Save format:** open the save panel, choose PNG, JPEG and TIFF from the Format menu; expect the extension to follow, a readable default name, and the next save to start with the last format.
- **1.1.15 Toolbar layering:** move the shortcut panel into a corner overlapping the toolbar; expect the toolbar buttons to stay clickable, and collapsing it in a top corner to keep its header under the pointer.
- **1.1.16 OCR window:** capture, run OCR and move over the result window; expect the normal arrow or I-beam, not the crosshair. Then press Copy all and, in another capture, Command-C; expect the OCR window to close and the capture to end. Close should keep the capture, and OCR copy from the editor should keep the editor open.
- **1.1.17 Color picker:** in capture, pin-edit and editor, activate **Pick color** with a known colored screen region; expect a magnified 13×13-pixel loupe with swatch and #RRGGBB under the pointer, click copies the exact hex and shows Copied, Esc cancels only picking (capture stays), choosing a drawing tool leaves picking, and the button honors Settings → Tools visibility/order.
- **1.1.18 Color picker feedback:** in the capture overlay, click a color with Pick color and expect `Copied #RRGGBB` in the toolbar for 1.5 seconds, then the capture dimensions control restored; in pin editing, the first canvas click after activating Pick color must copy the sampled color.
