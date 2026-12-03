# Testing Promecapt

## Automated checks

```sh
python3 scripts/check-localization.py
bash scripts/test-local.sh
swift test  # full Xcode required
bash scripts/package.sh
codesign --verify --strict dist/Promecapt.app
shasum -a 256 -c dist/Promecapt-1.0.0-macos-arm64.zip.sha256
```

The local check runner covers image geometry and pixel output, editable annotations, OCR crop bounds, shortcut normalization, history traversal and context persistence, animated GIF encoding and clipboard bytes, pin restoration, overlay transparency, and UI language lookup. Catalog checks require all UI keys and placeholders in English, Japanese and Simplified Chinese. Korean is the source language. The 1.0.0 preparation passed 135 local checks; XCTest additionally runs in CI on both CPU architectures.

## Manual acceptance

- Launch the packaged app. Check its capture-frame app icon and matching monochrome menu-bar icon. Reopen from Applications to reach settings. Repeat with the Dock icon hidden.
- Select each UI language, verify menus and settings, and reopen editors. Confirm persisted tool identifiers and existing history still load. Check long English labels and Asian text for clipping.
- From another app, invoke capture with configured shortcuts, including bare F1 and Fn+F1 as appropriate to the keyboard. Check the actual crosshair before selection and drawing, hand cursor for moving, and resize cursors on handles. Close and confirm the pointer returns to normal.
- Detect windows and exposed app elements; drag a manual region. Check `Tab`, eight handles and arrow-key adjustments. Empty toolbar background must not dismiss capture.
- Draw, add text and numbered badges, redact, scroll to adjust and explicitly reselect annotations. Verify undo/redo, `Enter` text confirmation, `⌘C`, `⌘Enter` and `Esc`.
- OCR only a selected text region and confirm outside text is excluded. Current OCR recognition languages are Korean and English, independently of UI language.
- Save a capture and inspect history with `,` / `.`. New records restore their background and original pixel selection; legacy cropped-only records show the current background. Confirm exported crop pixels are preserved.
- Change GIF frame rate, long edge and time limit. Record changing synthetic content. Check the click-through recording border and shading; controls and app overlays must not appear in the exported GIF.
- Stop manually and at the time limit. Preview, copy, pin and save. Decode multiple frames, compare original GIF bytes after copying/saving, and confirm animated pins restore after app relaunch. Revert temporary test settings afterward.
- Exercise groups, ungrouping, hiding and click-through recovery. Close test pins and keep user-created data untouched.

## Signing and permissions

Ad-hoc rebuilt binaries can lose their existing macOS permission association. Refresh only this app's existing Screen Recording and Accessibility entries in System Settings, then relaunch. Authentication is completed by the user. Do not edit the TCC database, reset unrelated app permissions or disable system protections. Developer ID signing and notarization remain release prerequisites for a smoother trusted installation experience.

## Updater acceptance (1.1.0)

- Manual check found a signed newer version; download / extraction and installation completed in an isolated app under the personal Applications folder.
- Enabling the automatic option downloaded and installed test version 1.1.2 over 1.1.1 without another install click. The relaunched process and About tab both reported 1.1.2, and the option remained on. A subsequent manual check reported up to date and refreshed the latest-version / last-check fields.
- Tampered archive and an archive signed by a different key failed verification against the bundled public key.
- The isolated DEBUG bundle uses its own app identifier, preferences, signing key and TestLibrary. Test feeds / archives are never published as production updates.

## Published DMG installation check (1.1.0)

- Downloaded the arm64 DMG through Safari from the public 1.1.0 release; its SHA-256 matched the published checksum.
- Opened the downloaded DMG in Finder, dragged the app onto Applications and selected Replace. Installed files matched the mounted app, and strict deep code-signature verification passed. Safari quarantine was preserved.
- Ejected the disk and launched `/Applications/Promecapt.app`. macOS blocked the unnotarized app; Done → Privacy & Security → Open Anyway → Open Anyway allowed this app to run. No global security settings or quarantine attributes were changed.
- The installed app reported 1.1.0 / revision 324a5fe, fetched the public update feed and reported up to date.
- Capture was denied despite the existing Screen Recording switch being on after replacing the local build. After user authentication, removed only the existing Promecapt entry, added `/Applications/Promecapt.app` and relaunched. Region capture then displayed its selection / annotation overlay successfully; Escape returned to Settings.

## Pending 1.1.1 UI acceptance

The Mac is locked and its owner is away. Release compilation, localization validation and the local regression checks are available; native UI acceptance is not complete. The owner explicitly requested publishing 1.1.1 for user testing before native acceptance. Do not label these behaviors as visually verified; the release notes disclose this limitation:

- ZIP fixture: installation offer, Run Here, Applications copy/relaunch, existing-app handling and no repeated prompt after installation.
- Capture: open the color well, change a shape color, confirm the panel remains above capture on each display, then close capture and confirm panel cleanup. Repeat in pinned-image editing.
- Shortcut: begin recording; click blank settings space, another control, another tab and another app. Confirm the prompt disappears and global hotkeys are restored.
- Fresh preferences: startup pin restoration is unchecked. An existing explicit opt-in remains enabled.
- Missing permissions: startup guide appears; request buttons open macOS permission flows for this installed app. Status updates after grant, hotkeys re-register, Done becomes available, and Later closes the guide. Existing stale ad-hoc entries may still require manual refresh.

### Toolbar contrast

The 1.1.1–1.1.2 bar used a custom dark palette. Its sRGB checks tested color constants, not the rendered interface or control geometry; these checks did not establish UI correctness. This approach has been replaced in the pending native-toolbar change below.

### Automatic annotation selection

Settings → Capture → Automatically select newly drawn annotations defaults to on. Verify shape / arrow / conceal / numbered badge creation exposes handles while preserving the drawing tool, Enter-confirmed text becomes selected, immediate move / resize / style editing works, and disabling the option preserves continuous drawing. Automated checks cover default-on, selected object editing, text confirmation and option-off behavior. Native mouse / handle validation remains pending Mac unlock.

## Native toolbar update — 1.1.3

- Capture and pin-edit controls use native AppKit button bezels and SF Symbols, semantic foreground/background colors and explicit 28pt button allocation. The two rows have separate heights and spacing; numeric entry fits the row.
- The standalone editor uses icon-only native segments and action buttons, so translated titles do not stretch or overlap at the 900pt minimum content width. Tooltips and accessibility names retain localized descriptions.
- `scripts/ToolbarLayoutChecks.swift`, called by `test-local.sh`, creates actual AppKit views in windows that are never ordered onscreen. It checks alignment bounds, painted control bounds and pairwise intersections for Korean, English, Japanese and Simplified Chinese in Aqua and Dark Aqua, including long history/OCR status and GIF visibility changes.
- The fixture renders 32 PNGs under `.build/toolbar-layout`. These are real offscreen view renders with synthetic blank editor content, not desktop screenshots or evidence of successful interaction. Inspected capture, OCR and minimum-width editor renders in both appearances. The full local checks pass.
- Remaining acceptance: on an unlocked Mac, open a live capture; select every tool; hover descriptions; edit thickness; open color/style controls; copy/pin/cancel; repeat on a pinned image and in a resized editor. Confirm selected/disabled states, legibility and cursor behavior on the actual screen. Native interaction remains pending because the owner cannot access the locked Mac. The owner explicitly requested publishing 1.1.3 to install and verify these changes personally; release notes disclose that remaining check.

### Contextual options and scroll input

- Show redaction styles only for the redaction tool or a selected redaction annotation. Show color only for colored annotations. Show the numeric parameter only when it applies; black box has no strength input. Hide all three during OCR/region selection and when selection mode has no selected object.
- Apply the same visibility policy in the capture/pin bar and standalone editor. Layout fixtures exercise every tool in all four languages and both appearances.
- Discrete wheel events change annotation width or redaction strength by exactly one unit, irrespective of macOS acceleration. Precise trackpad motion accumulates 24 points per step; each packet changes at most one step. Momentum and zero/horizontal deltas do not edit values. Direction changes and gesture completion clear accumulated distance.
- Pin zoom uses 3% per normalized step; Ctrl-wheel opacity uses two percentage points. Switching between the two resets the accumulator.
- Automated checks cover accelerated wheel packets, reverse direction, zero input, small precise deltas, a large packet, momentum, gesture end, invalid values and parameter bounds. Physical mouse/trackpad feel remains pending an unlocked Mac.

## Compact toolbar follow-up — 1.1.4

Native toolbar bezels in 1.1.3 were shorter than the allocated button frame, while native inactive-window tint faded symbols. The follow-up uses flexible-height native bezels and a button-cell image renderer constrained to 14pt inside 28pt controls, with white enabled symbols in dark appearance. Native bezel drawing and interaction remain AppKit's responsibility.

The bar is 68pt high, uses 4pt vertical padding and sizes its width to visible controls; the second-row expanding spacer is removed. Capture repositions the resized bar; pin editing resizes its tool panel. The standalone editor uses the same buttons.

Offscreen AppKit checks cover four languages and both appearances, every contextual tool state, window resizing and control intersections. A bitmap assertion verifies an enabled symbol contains white pixels in a non-key dark window. Color-panel footer checks confirm a localized Apply button with Return activation and a fitting frame. The Apply action sends the color, closes/deactivates the well and returns focus; accessory/level/behavior are restored. Actual panel interaction remains pending because the Mac is inaccessible; the owner is testing successive published fixes.

## Drawing-tool continuity and live help — 1.1.5

New annotations are selected without assigning the `.select` tool. The selected object's handles/body can be adjusted, while a new background stroke continues with the retained tool. Explicit selection mode still permits selecting older objects. Undo/redo and OCR cancellation retain the tool. Space target switching is restricted to before region selection.

Local AppKit input checks exercise two consecutive rectangle strokes, immediate handle resizing, undo/redo and OCR cancellation. Shape and text selection preferences are covered by both the local checks and XCTest assertions. Tooltip checks hit-test actual controls after every contextual tool/width change in all four languages and both appearances. Help uses one live tracking area, resolves the current target when its delay expires and cancels stale work on layout/hover changes; native duplicate tooltips are suppressed while accessibility help remains available.

Button spacing is 2pt, with explicit extra clearance around native popup and color-well bezels. Full physical capture/mouse interaction remains pending owner verification on an accessible Mac.

## Movable toolbars — 1.1.6

- Automated: background mouse down/drag/up reports movement and ends on release; top/right and bottom/left constraints on a display with negative coordinates.
- Live owner Mac: capture toolbar moved by dragging its empty space, stopped below the menu bar when dragged to the top edge, retained its position when rectangle options expanded the bar.
- Same installed development build: screen capture and accessibility both remained granted after quitting and reopening. This does not prove retention across an update.

## Capture usability changes — 1.1.7

- Automated: square selection in both directions and at display edges, all eight aspect-preserving resize handles, releasing a modifier, moving without resizing, four detection detail levels and tiny full-region OCR extraction.
- Live Mac: capture setting defaults to Balanced; H collapses/expands the shortcut card; selecting a region shows one size field; OCR button and O open recognition directly; Shift-O enters partial OCR and Esc exits it without dismissing capture. Recognized text was returned from the selected frozen-screen region.
- Modifier-held physical drag and browser target filtering feel still require owner verification. The computer-use API does not support holding a modifier across a drag.

## One-row toolbar — 1.1.8

- Test exact one-row, zero-gap, borderless controls across four languages and both appearances, including contextual options and the separate editor at 900pt width.
- Test editable capture dimensions, invalid/overflow input, Retina conversion, upper-left anchoring and display limits.
- Test live preference visibility, hidden-tool action availability and the permanent All tools menu when all optional buttons are hidden.
- Sample the rendered shortcut-card background alpha rather than checking only a configured color.

Live Mac checks for this build confirmed: translucent shortcut-card background, hiding the pencil button via Settings → Tools, opening the hidden pencil from All tools, and changing the capture rectangle from 500 × 300 to 640 × 480 through the width/height fields. The test-only pencil visibility change was restored. Separate-editor rendering passed offscreen checks; live file-chooser navigation was blocked by the computer-use tool in the nested Go to Folder sheet.

The one-row toolbar normalizes NSColorWell/NSStepper alignment bounds so native controls do not extend into adjacent controls on macOS 15. Stepper arrows retain a 20pt frame.

## Reorderable tools and contextual second row — 1.1.9

- Verify saved order sanitization, immediate reordering of existing controls, hidden-action availability and native ordering-view layouts in four languages and both appearances.
- Compare rendered digit/unit vertical centers, not only control frames. Verify dimensions appear only in region mode, annotation options on a second row and automatic collapse for selection without an annotation.
- Instantiate successive capture views with synthetic images: restore a remembered rectangle, explicitly select pencil, restore pencil in the next capture, and ensure a default capture with remembering disabled does not overwrite that choice.

Live Mac validation for the adaptive-toolbar build: the Move down button reordered region/select, dragging the region row restored the original order, region adjustment exposed dimensions, selection with no annotation collapsed to one row, rectangle exposed only color/width in the second row, and a fresh capture restored rectangle while Remember last capture tool was enabled. Temporary order changes were reversed and the remember option was restored to its original off state. The old nested file chooser was closed by gracefully terminating only the test Promecapt process through Activity Monitor before installing the development build.

## OCR copy and GIF controls — 1.1.10

- Check Command-C with selected text, no selection and edited OCR results; successful copy closes the result window. Empty results must preserve the clipboard.
- Start GIF recording on left/right/above/below external displays and near display edges. The stop window must remain inside that display’s visible area without stealing focus. Live multi-monitor verification is pending; synthetic coordinate cases are covered by local checks.

## GitHub Sponsors — 1.1.11

- Automated: `scripts/check-localization.py` requires the **Support Development…** menu title in English, Japanese and Simplified Chinese. No local check opens the Sponsors URL.
- Pending live Mac verification: **Support Development…** in the menu bar and the Settings → About entry each open the GitHub Sponsors page in the default browser.

## History recovery and previous pins — 1.1.12

- Automated: `scripts/Checks.swift` covers a damaged history index being rebuilt from saved captures and kept beside the library (`history.corrupt-`), the history thumbnail fitting the menu preview box, a damaged pin index being rebuilt without discarding pin images, moving a pin not rewriting its image, and changed pin content being written again.
- Not automated: background history saving does not pause capture, the **Restore previous pins** and **Delete previous pins…** menu entries, and the one-time Accessibility offer at startup.
- Pending live Mac verification: all three behaviors above, on an installed build.

## Retina pin size and menu wording — 1.1.13

- Automated: `scripts/Checks.swift` checks that a Retina bitmap pin opens at its on-screen point size, that original size restores that size, that point-sized cards keep one pixel per point, and that the English quit item reads "Quit Promecapt".
- Pending live Mac verification: pin a Retina capture from the clipboard, history and a file; each pin should match the captured area on screen, and Actual size should return to that size.

## Shortcut panel dodge — 1.1.14

- Automated: `CaptureHelpPlacement` checks in `scripts/Checks.swift` cover jumping to the corner farthest from the pointer, staying put while the pointer is elsewhere, moving before the pointer reaches its edge, preferring a corner clear of the selection, collapsed-panel dodging, no jump when no corner is clear, and the visible area with negative coordinates and above the Dock.
- Pending live Mac verification: during region selection the panel leaves the pointer's path; after a region is chosen it stays put; **H** still hides it. The 12pt trigger distance is not checked by feel.

## Save panel format and capture toolbar layering — 1.1.15

- Save format (#1) automated: `scripts/Checks.swift` covers the readable local date-and-time name, changing only a known image extension, and save format following the file extension. `Tests/PromecaptTests/SaveOptionsTests.swift` (XCTest, full Xcode) covers `testSuggestedNameIsReadableAndSortable`, `testReplacingExtensionKeepsTypedName`, `testFormatMatchingAndPreference` and `testPanelControllerKeepsFormatAndNameInStep`.
- Save format (#1) pending live Mac verification: the native save panel's Format menu, extension changes, and the remembered format on the next save.
- Toolbar above shortcut panel (#2) automated: `scripts/Checks.swift` covers the panel keeping its header in place when collapsed or expanded in a top corner, and growing downward from there.
- Toolbar above shortcut panel (#2) not automated: the toolbar's drawing order and hit testing over a panel that sits in a corner. Pending live Mac verification.

## OCR window pointer and capture end — 1.1.16

- Automated: `scripts/Checks.swift` covers Copy all writing the whole text and closing the OCR window, the Close button closing only the OCR window without ending a capture, and Command-C reporting the copy so a live capture can end. The cursor rule over the OCR result window is not automated.
- Pending live Mac verification: the arrow and I-beam show over the OCR result window during capture; Copy all and Command-C end the capture; Close keeps the capture; OCR copy from the editor keeps the editor open.

## Manual check list

Open items from every section above, one line each. Mark each as checked here only after it passes on a real Mac.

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
