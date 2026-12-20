# Nexus Mods — готовый текст описания

Скопируйте блок ниже в поле **Description** на Nexus Mods (BBCode). Раздел «Supported game version» обязателен — мод работает только с указанной сборкой. Инструкции по сборке на Nexus не нужны; при желании оставьте только ссылку на GitHub в конце.

**Suggested metadata**

- Name: `SR4 Alt+Tab + Monitor Hot-Plug Fix`
- Version: `1.0.2`
- Category: `Utilities` (или ближайшая подходящая для игры)
- Main file: `SR4_AltTab_Fix.zip` (dinput8.dll, README.txt, SUPPORTED_BUILD.txt, remove-fix.bat)
- Supported game: `Saints Row IV` / `Saints Row IV: Re-Elected` — Steam PC, x64 `sr_hv.exe`

---

```bbcode
[b]SR4 Alt+Tab + Monitor Hot-Plug Fix[/b] — version 1.0.2

Makes fullscreen in Saints Row IV: Re-Elected a borderless window, so Alt+Tab works instantly and without flicker, and adds proper monitor selection and monitor hot-plug handling.

[line]

[b]SUPPORTED GAME VERSION — READ THIS FIRST[/b]

This release works [b]only[/b] with this exact Steam build:
[list]
[*][b]Platform:[/b] Steam (PC, Windows x64)
[*][b]Steam app:[/b] 206420 — Saints Row IV (Saints Row IV: Re-Elected, 2022)
[*][b]Steam buildid:[/b] 10919019 (installed manifest, 2026-11-30)
[*][b]Game executable:[/b] sr_hv.exe, FileVersion 1.0.7.1, 28,780,032 bytes, PE timestamp 0x642AD908 (2023-04-03)
[*][b]sr_hv.exe SHA-256:[/b] 3528A583C78FC6586EF121C15D7A0136B80C1A8C18F7003B68ABAA0F1E3DF20B
[/list]
The loader checks the SHA-256 of sr_hv.exe at startup. On any other build (Steam update, another store or version) it logs "build check: UNSUPPORTED game build" and stays completely inactive, so the updated game runs normally without the fix. It will not patch a different executable. A new mod version is required for a new game build.

[line]

[b]FEATURES[/b]

[list]
[*][b]Flicker-free Alt+Tab[/b] — Fullscreen=true becomes a borderless, non-topmost window. The game no longer switches to windowed mode or minimizes on focus loss, and the display mode is not changed.
[*][b]Alt+Enter still works[/b] — toggles borderless fullscreen ↔ normal bordered window.
[*][b]Monitor selection[/b] — Options -> Display -> MONITOR (PRIMARY / SECONDARY) places the fullscreen window on the selected monitor.
[*][b]Monitor hot-plug detection[/b] — the mod watches connected monitors while the game is running (about once per second after changes settle):
  [list]
  [*]If the monitor used by the game is disconnected, the game switches to the primary monitor, picks a supported mode (same resolution/refresh if available, otherwise the desktop mode, otherwise 1920x1080@60), moves the window there and updates DisplayIndex / ResolutionWidth / ResolutionHeight / RefreshRate in display.ini.
  [*]The in-game monitor/resolution lists are refreshed: with one monitor the MONITOR row disappears from Options -> Display, and it comes back when a second monitor is reconnected. If the Display menu was open during the change, close and reopen it.
  [*]If a second monitor is connected while the active monitor stays connected, the list is refreshed and the game stays where it is.
  [/list]
[*][b]Clean[/b] — no game files are modified, nothing is installed into Windows, no service, no autostart, no registry changes. Only the running game process memory is patched and a log file is created in the game folder.
[/list]

[line]

[b]INSTALLATION[/b]

[list=1]
[*]Close the game completely.
[*]Download [b]SR4_AltTab_Fix.zip[/b] from the Files tab and extract it.
[*]Copy [b]dinput8.dll[/b] into the game folder — the folder containing sr_hv.exe. In Steam: Library -> right-click Saints Row IV -> Manage -> Browse local files.
[*]Start the game through Steam.
[/list]

The archive contains:
[list]
[*][b]dinput8.dll[/b] — the fix (version 1.0.2, 122,368 bytes, SHA-256 898BE143724FB9F612350257DEB0CCCEAC2C4BAA239A821DA4D002787CD9120A)
[*][b]README.txt[/b] — installation, verification and uninstall notes
[*][b]SUPPORTED_BUILD.txt[/b] — exact supported build identity and hashes
[*][b]remove-fix.bat[/b] — optional uninstaller (drag the game folder onto it; no need to copy it into the game folder)
[/list]

[b]HOW TO CHECK THAT IT WORKS[/b]

After launching the game, open [b]sr4_display_fix.log[/b] in the game folder. On the supported build it should start with:
[code]
dpi: pmv2_call=0 fallback_call=1
SR4 Alt+Tab display fix loader 1.0.2
build check: OK (Saints Row IV Steam app 206420 build 10919019, sr_hv.exe 1.0.7.1 (28,780,032 B, PE 2023-04-03))
sr_hv.exe sha256=3528a583c78fc6586ef121c15d7a0136b80c1a8c18f7003b68abaa0f1e3df20b size=28780032
...
patches applied: 9/9
hotplug monitor thread: started
[/code]
If you see "build check: UNSUPPORTED game build", the game was updated or is a different version — the mod is inactive and the game runs normally. After disconnecting/reconnecting a monitor, lines starting with "hotplug:" are added to the log.

[line]

[b]UNINSTALL[/b]

Close the game and delete dinput8.dll (and optionally sr4_display_fix.log) from the game folder. Or drag the game folder onto remove-fix.bat. Nothing else is changed. A Steam "Verify integrity of game files" also removes the mod (dinput8.dll is not part of the game).

[line]

[b]NOTES AND LIMITATIONS[/b]

[list]
[*]In Fullscreen mode the resolution in display.ini must match the monitor resolution (for example 1920x1080), otherwise the borderless window does not cover the whole screen. Use the game's Windowed mode for other resolutions.
[*]Only one dinput8.dll can be in the game folder. It conflicts with other mods/loaders that use the same dinput8.dll proxy name.
[*]The 32-bit SaintsRowIV.exe launcher does not load this x64 DLL; the actual game process is sr_hv.exe.
[*]Windows x64 only. No DXVK or other wrapper is required; the game uses native Direct3D 11.
[*]Tested on Windows 11 Pro 10.0.26300 x64 (Acer Nitro AN515-57, internal 1920x1080 display at 125% scaling + external ASUS VZ24EHF 1920x1080): borderless fullscreen, Alt+Tab/focus switch, Alt+Enter, mouse input, starting on secondary monitor, monitor unplug fallback and monitor replug were verified.
[*]The mod is locked to the game version listed at the top. If Steam updates the game, the current DLL will safely disable itself; an updated mod version will be needed.
[/list]

[line]

[b]HOW IT WORKS (SHORT)[/b]

The game loads dinput8.dll for DirectInput; this mod is a small proxy DLL that forwards DirectInput8Create to the system dinput8.dll and applies nine in-memory patches to the game process: it skips the exclusive DXGI SetFullscreenState(TRUE) calls, removes WS_EX_TOPMOST from the fullscreen window, skips the focus-loss windowed/minimize code, and skips the startup fallback that would revert Fullscreen=true to a bordered window. A background thread polls DXGI outputs and rebuilds the game's display tables when monitors change. The executable and display.ini are not modified by the loader (the game itself updates display.ini when it falls back to another monitor).

[line]

[b]CHANGELOG[/b]

[b]1.0.2[/b]
[list]
[*]Added SHA-256 build lock: only the exact supported sr_hv.exe is patched; any other build is left untouched and logged as UNSUPPORTED.
[*]Hot-plug thread is disabled if any of the 9 patches fails to apply.
[*]Reproducible build; documented supported build metadata.
[/list]

[b]1.0.1[/b]
[list]
[*]Added monitor selection placement (PRIMARY / SECONDARY).
[*]Added monitor hot-plug detection, automatic fallback to the primary monitor, display-table rebuild and display.ini update.
[/list]

[b]1.0.0[/b]
[list]
[*]Initial release: borderless fullscreen, flicker-free Alt+Tab, Alt+Enter toggle, no minimize on focus loss.
[/list]

[line]

Source code, development notes and update guide: https://github.com/donyspeak-afk/sr4-alttab-fix

MIT License. Not affiliated with or endorsed by Deep Silver, Volition, Saints Row, Steam or Valve. No game files are included.
```
