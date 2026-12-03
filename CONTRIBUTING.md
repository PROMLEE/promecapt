# Contributing to Promecapt

Thank you for helping improve Promecapt. Small, focused changes and reproducible bug reports are welcome.

## Development

Use macOS 13+, Swift 5.9+ and Xcode Command Line Tools. Run `bash scripts/test-local.sh` before submitting a change. With full Xcode installed, also run `swift test`. Package with `bash scripts/package.sh` and test the resulting `.app`, since screen permissions attach to the app identity.

Keep pull requests focused on one behavior and describe the problem, resulting behavior and verification. GUI changes should be checked in both light and dark appearance, with the Dock icon hidden, and with English labels as well as Korean. Include screenshot fixtures containing synthetic content rather than personal screens.

## Translations

The UI catalog is `Sources/Promecapt/Resources/Translations.json`. Korean source strings are stable lookup keys; the catalog contains `en`, `ja` and `zh-Hans`. Keep every `{0}`, `{1}`, etc. placeholder exactly once wherever the source uses it. Translate the surrounding sentence freely, keeping line breaks and a trailing `…` where the source has them. Run `python3 scripts/check-localization.py`; it also fails on catalog keys that no source file uses any more, and `--prune` removes them.

Persisted `DrawingTool` and `ConcealStyle` raw values are data-format identifiers: do not translate or rename them. Localize their labels at the UI boundary. Keep all four READMEs aligned when changing installation steps, privacy behavior or supported features. Existing editors use their creation-time language; new windows and menus follow the selected language immediately.

## Documentation

Keep the four READMEs aligned and update the installation guides when build or permission steps change. Run `python3 scripts/generate-llms.py` after changing documentation, then `python3 scripts/check-docs.py`. The generated `llms.txt` index must stay in sync with the docs. CI checks its freshness, repository links and anchors, the current version from `.release-version`, the current release's four-language update notes, and that bold menu / button names ending in `…` match the UI catalog.

## Windows prototype

`windows/Promecapt` is a C#/.NET 8 WPF prototype. It captures a region on the monitor under the pointer and opens it for freehand annotation, highlighting, copying or pinning above other windows. Build from the repository root with the .NET 8 SDK:

```sh
dotnet build windows/Promecapt/Promecapt.csproj -c Release
dotnet publish windows/Promecapt/Promecapt.csproj -c Release -r win-x64 --self-contained true -o dist/windows-x64
```

Publish also works from macOS with Windows targeting enabled. On Windows x64, run `Promecapt.exe` from the published folder and keep all its files together. The Windows GitHub Actions workflow produces an equivalent artifact. OCR, GIF recording, capture history and Windows installation or updates are out of scope for now.

Check on Windows: capture on a second monitor with different DPI and a negative origin; copy the annotated image into Paint and confirm its pixel size; pin it above another app. Use Ctrl+Alt+1 to capture, Ctrl+Z to undo a stroke, Ctrl+C to copy and Ctrl+Enter to pin.

## Issues and security

Include app version, macOS version, CPU architecture, steps to reproduce, expected behavior and actual behavior. Screen captures can contain an entire display in their history context; remove private content before sharing files. Do not post credentials or signing keys. For sensitive security reports, see [SECURITY.md](SECURITY.md).

## License and assets

Contributions are provided under the project's MIT license. Only submit code and assets you have permission to contribute. Do not copy proprietary software code, icons or screenshots. The capture-frame mark is shared by `CaptureMark.swift` and the icon generator; keep its app and menu-bar variants visually consistent.
