# Click

Mouse and keyboard automation for **macOS and Windows**.

Build a sequence, record your actions, repeat it, and keep it inside a selected work area. Click stores your library locally and transfers scenarios and settings through a JSON file.

## Download

[Latest release and all downloads](https://github.com/DonDigidon23/Click/releases/latest)

| Platform | Installer | Application |
| --- | --- | --- |
| macOS 13+ · Apple Silicon and Intel | [PKG installer](https://github.com/DonDigidon23/Click/releases/download/v1.3.0/Click-1.3.0-macOS.pkg) | [Click.app ZIP](https://github.com/DonDigidon23/Click/releases/download/v1.3.0/Click-1.3.0-macOS.zip) |
| Windows x64 | [Setup EXE](https://github.com/DonDigidon23/Click/releases/download/v1.3.0/Click-1.3.0-win-x64-Setup.exe) | [Standalone EXE](https://github.com/DonDigidon23/Click/releases/download/v1.3.0/Click-1.3.0-Windows-x64.exe) |

Checksums are included with the release. Earlier macOS installers are preserved in the installer archive release.

**Validation status:** macOS builds and automated model/playback tests passed. Windows cross-compilation and standalone publishing passed. Windows CI built the installer, passed model self-tests and rendered all six product screens. Real mouse/keyboard input, DPI behavior and visual parity still need acceptance testing on a Windows computer.

The macOS build currently uses an ad-hoc signature. After an update, macOS may require refreshing Click's Accessibility or Input Monitoring permission and restarting the app.

## Preview

Windows interface captured by the automated Windows runner:

![Windows workspace](docs/images/windows-workspace.png)

![Create a scenario from a template](docs/images/windows-templates.png)

## Features

- Built-in templates that create independent editable scenarios.
- Custom names and icons, draggable step ordering, click/move/key/text/wait actions.
- Recording and playback of mouse and keyboard actions, including dragging and scrolling.
- One-shot, counted and continuous loops.
- Optional random timing, movement distance and click-position ranges.
- A work area that bounds playback and stops out-of-bounds actions.
- Configurable function-key shortcuts, launch delays, appearance and onboarding.
- File export/import with validation, preview and backups.
- Typed portable keyboard and recording events shared between the clients.

Some native keys and continuous macOS trackpad events remain platform-specific and are identified during transfer. Coordinates should be reviewed after changing computers, monitors or DPI.

## Quick start

1. Install or extract Click.
2. On macOS, grant Accessibility for playback and Input Monitoring for recording when requested.
3. Create a scenario with **+**, choose a template, name and icon.
4. Add or edit steps, select a work area and run the scenario.

Default shortcuts are **F6** to record, **F7** to play and **F8** to stop. A Mac keyboard may require **Fn**. Settings allow changing these keys. A stop command is also available from the menu-bar or tray icon.

Exported files and recordings can contain entered text. Review their contents before sharing them.

## Build and continue development

### macOS

Install Xcode or Apple Command Line Tools, then run:

~~~sh
./scripts/build.sh
~~~

The script creates a universal application and PKG in **dist/**. Developer ID signing and notarization can be configured through SIGNING_IDENTITY, INSTALLER_SIGNING_IDENTITY and NOTARY_PROFILE.

### Windows

Use Windows with the .NET 10 SDK. Inno Setup 6 is used for the installer:

~~~powershell
./Windows/build.ps1
~~~

The Windows workflow also runs model checks and produces interface screenshots.

- [Development handoff](HANDOFF.md)
- [Detailed handoff and Windows acceptance steps](handoff/HANDOFF.md)
- [Development roadmap](docs/ROADMAP.md)
- [Work log](handoff/WORKLOG.md)
- [Changelog](CHANGELOG.md)
- [Windows build and validation status](docs/WINDOWS.md)
- [Release-tree audit](docs/RELEASE-AUDIT.md)

Generated caches, local QA profiles and binary build directories are excluded from Git. Release binaries are attached to GitHub Releases.

## Developer

[@trust_mor — contact on Telegram](https://t.me/trust_mor)

Third-party runtime licenses are included under [Windows/ThirdParty](Windows/ThirdParty). The project's own license selection is pending.
