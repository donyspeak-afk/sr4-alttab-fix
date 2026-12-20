# Steam Guide — готовый текст

Steam Community → Saints Row IV → **Guides** → **Create your own** (або `Create Guide` у блоці «Your Guides»).

**Поля при створенні:**
- **Title:** `SR4 Alt+Tab + Monitor Hot-Plug Fix (Borderless Fullscreen)`
- **Description (short):** `Flicker-free Alt+Tab, borderless fullscreen, monitor selection and hot-plug fallback for Saints Row IV: Re-Elected (Steam PC, build 10919019).`
- **Category:** `Modding or Configuration`
- **Language:** English (рекомендовано для Steam-спільноти; можна створити й окремий український гайд)
- **Visibility:** Public (після публікації можна редагувати)

Скопіюйте текст нижче в тіло гайда. Якщо редактор Steam показує BBCode-теги як звичайний текст, скористайтеся кнопками форматування або видаліть теги, залишивши заголовки/списки. Зображення додайте через кнопку **Add Image** з папки `SR4_Nexus_Media` (`gallery_1_alttab.png`, `gallery_2_hotplug.png`, `gallery_3_buildlock.png`, `gallery_4_screenshot.png`); одне з них Steam використає як обкладинку. У тексті нижче замініть `<NEXUS_LINK>` на посилання на опубліковану сторінку Nexus Mods.

---

```bbcode
[b]SR4 Alt+Tab + Monitor Hot-Plug Fix[/b]
Version 1.0.2 — borderless fullscreen, flicker-free Alt+Tab, monitor selection and hot-plug fallback for Saints Row IV: Re-Elected.

[url=https://github.com/donyspeak-afk/sr4-alttab-fix]GitHub repository[/url] · [url=https://github.com/donyspeak-afk/sr4-alttab-fix/releases/latest]Download (GitHub Releases)[/url] · [url=<NEXUS_LINK>]Nexus Mods[/url]

[line]

[h2]SUPPORTED GAME VERSION — READ THIS FIRST[/h2]

This fix works [b]only[/b] with this exact Steam build:
[list]
[*][b]Platform:[/b] Steam (PC, Windows x64)
[*][b]Steam app:[/b] 206420 — Saints Row IV (Saints Row IV: Re-Elected, 2022)
[*][b]Steam buildid:[/b] 10919019 (installed manifest, updated 2026-11-30)
[*][b]Executable:[/b] sr_hv.exe, FileVersion 1.0.7.1, 28,780,032 bytes, PE timestamp 0x642AD908 (2023-04-03)
[*][b]sr_hv.exe SHA-256:[/b] 3528A583C78FC6586EF121C15D7A0136B80C1A8C18F7003B68ABAA0F1E3DF20B
[/list]

At startup the loader checks the SHA-256 of sr_hv.exe. On any other build (a Steam update, another store or version) it logs [b]build check: UNSUPPORTED game build[/b] and stays completely inactive — the game runs normally without the fix. It will not patch a different executable.

[line]

[h2]WHAT IT DOES[/h2]

[list]
[*][b]Flicker-free Alt+Tab[/b] — Fullscreen=true becomes a borderless, non-topmost window. The game no longer switches to windowed mode or minimizes on focus loss, and the display mode is not changed.
[*][b]Alt+Enter still works[/b] — toggles borderless fullscreen ↔ normal bordered window.
[*][b]Monitor selection[/b] — Options -> Display -> MONITOR (PRIMARY / SECONDARY) places the fullscreen window on the selected monitor.
[*][b]Monitor hot-plug detection[/b] — the mod watches connected monitors while the game is running:
  [list]
  [*]If the active monitor is disconnected, the game switches to the primary monitor, picks a supported mode (same resolution/refresh if available, otherwise desktop mode, otherwise 1920x1080@60), moves the window there and updates DisplayIndex / ResolutionWidth / ResolutionHeight / RefreshRate in display.ini.
  [*]The in-game monitor/resolution lists are refreshed: with one monitor the MONITOR row disappears from Options -> Display and returns when a second monitor is reconnected. If the Display menu was open during the change, close and reopen it.
  [*]If a second monitor is connected while the active one stays connected, the list is refreshed and the game stays where it is.
  [/list]
[*][b]Clean[/b] — no game files are modified, nothing is installed into Windows, no service, no autostart, no registry changes. Only the running game process memory is patched and a log file is created in the game folder.
[/list]

[line]

[h2]INSTALLATION[/h2]

[list=1]
[*]Close the game completely.
[*]Download [b]SR4_AltTab_Fix.zip[/b] from [url=https://github.com/donyspeak-afk/sr4-alttab-fix/releases/latest]GitHub Releases[/url] (or Nexus Mods) and extract it.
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

[line]

[h2]HOW TO CHECK THAT IT WORKS[/h2]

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

If you see [b]build check: UNSUPPORTED game build[/b], the game was updated or is a different version — the mod is inactive and the game runs normally. After disconnecting/reconnecting a monitor, lines starting with [b]hotplug:[/b] are added to the log.

[line]

[h2]NOTES AND LIMITATIONS[/h2]

[list]
[*]In Fullscreen mode the resolution in display.ini must match the monitor resolution (for example 1920x1080), otherwise the borderless window does not cover the whole screen. Use the game's Windowed mode for other resolutions.
[*]Only one dinput8.dll can be in the game folder. It conflicts with other mods/loaders that use the same dinput8.dll proxy name.
[*]The 32-bit SaintsRowIV.exe launcher does not load this x64 DLL; the actual game process is sr_hv.exe.
[*]Windows x64 only. No DXVK or other wrapper is required; the game uses native Direct3D 11.
[*]The mod is locked to the game version listed at the top. If Steam updates the game, the current DLL safely disables itself; an updated mod version will be needed.
[*]This is not a Steam Workshop item. Workshop only accepts supported game data files (xtbl, str2_pc, lua, textures); this fix is a native dinput8.dll loaded from the game folder.
[/list]

[line]

[h2]UNINSTALL[/h2]

Close the game and delete dinput8.dll (and optionally sr4_display_fix.log) from the game folder. Or drag the game folder onto remove-fix.bat. Steam's "Verify integrity of game files" also removes the mod (dinput8.dll is not part of the game).

[line]

[h2]LINKS[/h2]

[list]
[*][url=https://github.com/donyspeak-afk/sr4-alttab-fix]Source code, development notes and update guide (GitHub)[/url]
[*][url=https://github.com/donyspeak-afk/sr4-alttab-fix/releases/latest]Latest release / download[/url]
[*][url=<NEXUS_LINK>]Nexus Mods page[/url]
[/list]

MIT License. Not affiliated with or endorsed by Deep Silver, Volition, Saints Row, Steam or Valve. No game files are included.
```
