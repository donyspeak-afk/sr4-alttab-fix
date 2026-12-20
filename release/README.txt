SR4 Alt+Tab + Monitor Hot-Plug Fix 1.0.2
========================================
Saints Row IV (Re-Elected, 2022) — Steam PC, x64 sr_hv.exe
Project page / updates: https://github.com/donyspeak-afk/sr4-alttab-fix

WHAT THIS IS
------------
A small dinput8.dll proxy that makes the game's Fullscreen=true mode a borderless
fullscreen window instead of an exclusive DXGI fullscreen mode. sr_hv.exe loads
it automatically (the game imports DirectInput8Create from dinput8.dll; the proxy
forwards the call to the system DLL). It only changes the running process memory
and creates a log file. No game files are modified; nothing is installed into the
system, no service, no autostart, no registry changes.

WHAT IT DOES
------------
1. Alt+Tab works instantly and without the display/window flicker: fullscreen is
   borderless, not topmost, and is not switched to windowed/minimized on focus loss.
2. Options -> Display -> MONITOR (PRIMARY / SECONDARY) places the fullscreen window
   on the selected monitor.
3. Monitor hot-plug is detected while the game is running (~350 ms polling, ~1 s
   debounce):
   - if the monitor used by the game is disconnected, the game switches to the
     primary monitor with a supported mode (prefers the same width/height/refresh,
     then the desktop mode, then 1920x1080@60), moves the window there and updates
     DisplayIndex / ResolutionWidth / ResolutionHeight / RefreshRate in display.ini;
   - the monitor and resolution lists are refreshed: with one monitor the MONITOR
     row disappears from Options -> Display, and it returns when a second monitor is
     reconnected (reopen the Display menu if it was open during the change).
4. Alt+Enter still toggles between borderless fullscreen and a normal bordered
   window (1938x1127 with client 1920x1080 on a 1920x1080 display with 100% scaling).

SUPPORTED GAME VERSION
----------------------
This release is locked to exactly this Steam build:
  Steam app 206420 "Saints Row IV" (Saints Row IV: Re-Elected)
  Steam buildid 10919019 (appmanifest_206420.acf LastUpdated 2026-11-30T07:49:56Z)
  sr_hv.exe: FileVersion 1.0.7.1, 28,780,032 bytes, PE timestamp 0x642AD908
             (2023-04-03), SHA-256
             3528A583C78FC6586EF121C15D7A0136B80C1A8C18F7003B68ABAA0F1E3DF20B
Full build details (depot manifests, launcher, display.ini, tested hardware) are in
SUPPORTED_BUILD.txt next to this file.

At startup dinput8.dll computes SHA-256 of sr_hv.exe:
  - if it matches, the log gets "build check: OK ...", the 9 patches are applied
    ("patches applied: 9/9") and the monitor hot-plug thread starts;
  - if it does NOT match (Steam updated the game, another store/version), the log
    gets "build check: UNSUPPORTED game build, sr_hv.exe sha256=..." and
    "loader disabled: no patches applied, no hotplug thread; game runs unmodified".
    The game then runs normally without the fix — nothing is patched in memory.
If the build matches but a patch signature is not found or not unique, that patch
fails and "patches applied: X/9" (< 9) is logged; the hot-plug thread is disabled.

INSTALLATION
------------
1. Close the game completely.
2. Copy dinput8.dll from this archive into the game folder (the folder that
   contains sr_hv.exe). In Steam: Library -> right-click Saints Row IV ->
   Manage -> Browse local files.
   The folder should contain:
     dinput8.dll        (fix 1.0.2, 122,368 bytes, SHA-256
                         898BE143724FB9F612350257DEB0CCCEAC2C4BAA239A821DA4D002787CD9120A)
     sr4_display_fix.log  (created/appended when the game starts)
3. Start the game through Steam. Open sr4_display_fix.log and check for:
     SR4 Alt+Tab display fix loader 1.0.2
     build check: OK (Saints Row IV Steam app 206420 build 10919019, sr_hv.exe 1.0.7.1 ...)
     ...
     patches applied: 9/9
     hotplug monitor thread: started
   After disconnecting/reconnecting a monitor, lines starting with "hotplug:" appear.

The archive also contains SUPPORTED_BUILD.txt and remove-fix.bat. remove-fix.bat
does not need to be copied into the game folder: drag-and-drop the game folder onto
it (or run it with the game folder path as an argument) to remove the fix.

UNINSTALL
---------
Close the game and delete dinput8.dll (and optionally sr4_display_fix.log) from the
game folder. Or drag the game folder onto remove-fix.bat. Nothing else is changed.

NOTES / LIMITATIONS
-------------------
- In Fullscreen mode the resolution in display.ini must match the monitor resolution
  (for example 1920x1080); otherwise the borderless window does not cover the whole
  screen. Use Windowed for other resolutions.
- Only one dinput8.dll can exist in the game folder. If another mod/ASI loader already
  provides dinput8.dll, they conflict with each other.
- The 32-bit SaintsRowIV.exe launcher does not load this x64 DLL; the real game
  sr_hv.exe does.
- After a monitor hot-plug the game picks a mode supported by the new monitor. If the
  Display menu is open at that moment, close and reopen it to refresh its list.
- Game updates that change sr_hv.exe disable the fix safely (see above). A new loader
  release is required for a new game build.
- Windows PC (x64) only. No DXVK or other wrapper is needed; the game uses native D3D11.

SOURCE / LICENSE
----------------
Source code, build instructions, reverse-engineering notes and update guide:
https://github.com/donyspeak-afk/sr4-alttab-fix
MIT License. Not affiliated with Deep Silver, Volition, Saints Row, Steam or Valve.
