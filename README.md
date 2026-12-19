# KeepMyComputerAwake

KeepAwake is a macOS menu bar utility that prevents idle sleep during long tasks. Start a timed session or keep it running indefinitely. Enable **Allow display to sleep** to let the screen turn off while the computer stays awake.

## Downloads

- [KeepAwake 1.1.0 for macOS](https://github.com/robotwin/KeepMyComputerAwake/raw/refs/heads/main/KeepAwake-1.1.0.dmg) · Apple silicon, macOS 13 or later. Open the disk image and drag KeepAwake into Applications. The app is ad hoc signed, so Gatekeeper may block it.
- [KeepAwake 1.0.0](https://github.com/robotwin/KeepMyComputerAwake/raw/refs/heads/main/KeepAwake-1.0.0.zip) · Earlier macOS build.
- [Windows development handoff](https://github.com/robotwin/KeepMyComputerAwake/raw/refs/heads/main/KeepAwake-Windows-1.1.0-Handoff.zip) · Specifications, icons, help files, Swift reference and draft C# library. No Windows installer is included.

Run `shasum -a 256 -c SHA256SUMS` from the repository root to verify the three original packages.

## Build on macOS

Use a Swift 6 toolchain with the macOS SDK. From the repository root run

```sh
cd KeepAwake-Windows-Handoff/reference-swift
swift test
bash Scripts/make-app.sh
open dist/KeepAwake.app
```

The Swift package separates the power assertions, timer and settings in KeepAwakeKit from the AppKit menu bar interface in keepawake. The checked-in Resources directory restores the icon and four localized help pages from the 1.1.0 DMG. These files were absent from the original handoff archive.

## Windows development

Read the [handoff guide](KeepAwake-Windows-Handoff/README-Handoff.md) and [acceptance checklist](KeepAwake-Windows-Handoff/checklist.md). Build the draft library for .NET Framework 4.8 and .NET 8 from the repository root with the .NET SDK.

```sh
dotnet build KeepAwake-Windows-Handoff/windows-core-draft/KeepAwake.Core/KeepAwake.Core.csproj -c Release
```

## License

[MIT](LICENSE) · Copyright (c) 2026 Louis Yang
