# Windows client — Click 1.3.1

The Windows client now has an entry point, main window, scenario editor and self-contained x64 executable. It targets the same 1.3.1 release and portable file format as macOS. This is a Windows build, not a Windows runtime acceptance result: native launch, recording/playback, exact visual parity, display scaling and installer upgrades still require verification on Windows.

## Implemented

- Sidebar and editable scenarios, immutable built-in templates copied into new scenarios, names and icon selection.
- Direct drag-and-drop step reordering; click, move, keyboard shortcut, text, wait, mouse movement and recorded input steps.
- Repeat counts or continuous playback; optional bounded randomness; work-area selection and playback boundary checks.
- Global record/play/stop shortcuts, emergency Ctrl+Alt+Win+K stop, tray stop action, release of held input after cancellation or failure.
- Mouse/keyboard recording with input hooks; injected input and control hotkeys excluded. Recordings are bounded by the remaining library capacity and a one-hour limit. Saving failure preserves a recovery export where possible.
- First-launch onboarding and restart from settings, global preferences, About with @trust_mor and Telegram link.
- Local JSON storage with atomic writes and backup, file export/import, strict validation and preservation of old macOS-specific data with compatibility warnings.

The native Windows Forms implementation follows the Mac layout and flows. It has not yet been compared side by side on Windows; identical appearance and behavior are acceptance requirements, not verified claims.

## Build and artifacts

Requires the .NET 10 SDK. On Windows, install Inno Setup 6 for the installer, then run:

```powershell
./Windows/build.ps1
```

This publishes a self-contained executable, waits for model self-checks and compiles the per-user installer. No separate .NET runtime installation is needed for the published application. Use `-SkipInstaller` to publish without Inno Setup, or `-Runtime win-arm64` for an ARM64 build; ARM64 has not been built or tested here.

Outputs:

- `Windows/artifacts/win-x64/publish/Click.exe`
- `Windows/artifacts/installer/Click-1.3.1-win-x64-Setup.exe` (generated on Windows only)

The installer uses a stable AppId and installs into `%LOCALAPPDATA%\Programs\Click`, so future releases update the same installation. Settings live separately in `%LOCALAPPDATA%\Click`. Uninstall does not remove that library. The current artifacts are unsigned; code signing remains a release task.

The GitHub workflow `.github/workflows/windows.yml` builds the EXE and installer, runs model checks and captures product screens in an isolated profile. It uploads build artifacts and screenshots; it does not publish a release. The GitHub Windows runner successfully built the EXE and installer, passed the model self-tests and rendered all six product screens. Physical input, DPI and upgrade testing remain pending.

Cross-compile on macOS, with network access for official Microsoft targeting/runtime packages:

```sh
dotnet publish Windows/Click.Windows.csproj -c Release -r win-x64 --self-contained true -p:PublishSingleFile=true -o Windows/artifacts/win-x64/publish
```

## Portable files

Exports use the `click-library` envelope, schema version 2; versions 1 and 2 can be imported. Both platforms share portable key names (`KeyA`, `Enter`, `ControlLeft`), modifiers (`control`, `alt`, `shift`, `meta`) and typed input events. Scroll deltas use logical wheel detents, with one Windows detent equal to 120 native wheel units.

Existing opaque macOS input is retained and marked incompatible for Windows execution until macOS exports portable equivalents. Unknown keys and malformed input are rejected rather than silently executed. Import can replace or add scenarios and also applies shared preferences; template copies receive independent identifiers.

Coordinates are absolute desktop coordinates. Reselect work areas and review points after changing displays, OS, resolution or DPI. Playback refuses targets outside the selected area or connected displays. System permission and protected-window behavior differ between operating systems: Windows normal-user input cannot control higher-integrity elevated applications.

Exports contain recorded typed keys and text. Treat them as private files and review them before sharing. The application does not send recordings or settings to a server and has no Google authentication.

## Verification on the development Mac

The x64 Release project was restored and semantically compiled, then published as a Windows PE single-file EXE. The final publish output is recorded in `Windows/artifacts/build-win-x64.log`. Windows model self-checks cover schema compatibility, typed event validation, template independence, transfer round trips, duplicate identifiers and hotkeys, size limits and atomic backup writes. These checks subsequently passed on the GitHub Windows runner. The same runner rendered workspace, creator, settings, onboarding, About and step editor screens.

Outstanding Windows acceptance checks:

1. Download the release or run the build script on Windows; automated model and screen-rendering checks passed in GitHub CI.
2. Compare layout and flows with Mac at normal and increased display scaling.
3. Exercise physical recording, global stop, held-key cleanup, work-area boundaries, random bounds and repeat playback in a disposable target window.
4. Exchange recordings in both directions with Mac, including keyboard modifiers and horizontal/vertical scrolling.
5. Install, upgrade and uninstall without losing the user library; check recovery after malformed imports and interrupted writes.
